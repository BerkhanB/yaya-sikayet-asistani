import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import '../../core/validators/turkish_validators.dart';
import '../../domain/services/service_interfaces.dart';

/// Text on one plate as the model read it, before the Turkish plate rules.
class PlateReading {
  final String text;
  final ui.Rect rect;

  const PlateReading(this.text, this.rect);
}

/// Reads Turkish plates on the phone without sending anything anywhere: one
/// model finds the plates (YOLOv9-t, 384 px), another reads them (CCT-XS). Both
/// are the defaults of the open-source FastALPR project.
class PlatformPlateRecognitionService implements PlateRecognitionService {
  static const _detectorSize = 384;
  static const _minScore = 0.4;
  static const _ocrWidth = 128;
  static const _ocrHeight = 64;
  static const _slots = 10;
  static const _alphabet = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_';

  /// Parts looked at more closely when the whole photo shows no plate.
  static const _closerLooks = [
    ui.Rect.fromLTWH(0.15, 0.05, 0.70, 0.45),
    ui.Rect.fromLTWH(0.10, 0.25, 0.80, 0.45),
    ui.Rect.fromLTWH(0.00, 0.08, 0.55, 0.48),
    ui.Rect.fromLTWH(0.45, 0.08, 0.55, 0.48),
  ];

  /// Loaded with the first photo and kept, because loading takes longer than
  /// reading.
  static Future<(OrtSession, OrtSession)>? _models;

  static Future<(OrtSession, OrtSession)> _load() async {
    final runtime = OnnxRuntime();
    return (
      await runtime.createSessionFromAsset('assets/models/plate_detector.onnx'),
      await runtime.createSessionFromAsset('assets/models/plate_ocr.onnx'),
    );
  }

  @override
  bool get isSupported => Platform.isAndroid || Platform.isIOS;

  @override
  Future<List<String>> recognizePlatesFromPath(String imagePath) async =>
      [for (final box in await recognizePlateBoxesFromPath(imagePath)) box.plate];

  @override
  Future<List<DetectedPlateBox>> recognizePlateBoxesFromPath(
    String imagePath,
  ) async {
    if (!isSupported || imagePath.trim().isEmpty) return const [];
    ui.Image? photo;
    try {
      photo = await _decode(imagePath);
      final whole =
          ui.Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble());
      var boxes = turkishPlates(await _read(photo, whole), whole.size);
      if (photo.width >= 200 && photo.height >= 200) {
        for (final part in _closerLooks) {
          if (boxes.isNotEmpty) break;
          final area = ui.Rect.fromLTWH(
            part.left * whole.width,
            part.top * whole.height,
            part.width * whole.width,
            part.height * whole.height,
          );
          boxes = turkishPlates(await _read(photo, area), whole.size);
        }
      }
      return boxes;
    } catch (_) {
      // Without a plate the user types it in.
      return const [];
    } finally {
      photo?.dispose();
    }
  }

  static Future<ui.Image> _decode(String path) async {
    final codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  @visibleForTesting
  static List<DetectedPlateBox> turkishPlates(
    List<PlateReading> readings,
    ui.Size photo,
  ) {
    final largest = <String, DetectedPlateBox>{};
    for (final reading in readings) {
      // The text has no spaces, so the repair of misread letters can also split
      // it another way: 34H8074 is 34 H 8074, not 34 HBO 74. An exact plate
      // comes first, and one plate has one text.
      final plates =
          TurkishValidators.extractTurkishPlatesFromOcr(reading.text);
      for (final plate in plates.take(1)) {
        final box = DetectedPlateBox(
          plate: plate,
          left: reading.rect.left,
          top: reading.rect.top,
          width: reading.rect.width,
          height: reading.rect.height,
          imageWidth: photo.width,
          imageHeight: photo.height,
        );
        final other = largest[plate];
        if (other == null || box.area > other.area) largest[plate] = box;
      }
    }
    return largest.values.toList()..sort((a, b) => b.area.compareTo(a.area));
  }

  static Future<List<PlateReading>> _read(ui.Image photo, ui.Rect area) async {
    final OrtSession detector;
    final OrtSession ocr;
    try {
      (detector, ocr) = await (_models ??= _load());
    } catch (_) {
      _models = null;
      rethrow;
    }
    return [
      for (final rect in await _findPlates(detector, photo, area))
        PlateReading(await _readPlate(ocr, photo, rect), rect),
    ];
  }

  static Future<List<ui.Rect>> _findPlates(
    OrtSession detector,
    ui.Image photo,
    ui.Rect area,
  ) async {
    const size = _detectorSize;
    final scale = math.min(size / area.width, size / area.height);
    final target = ui.Rect.fromCenter(
      center: const ui.Offset(size / 2, size / 2),
      width: (area.width * scale).roundToDouble(),
      height: (area.height * scale).roundToDouble(),
    );
    final pixels = await _draw(photo, area, target, size, size);
    final input = Float32List(3 * size * size);
    for (var i = 0; i < size * size; i++) {
      for (var channel = 0; channel < 3; channel++) {
        input[channel * size * size + i] = pixels[i * 4 + channel] / 255;
      }
    }
    // Each row: photo number, left, top, right, bottom, class, score.
    final rows = await _run(detector, input, [1, 3, size, size]);
    final bounds =
        ui.Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble());
    ui.Offset toPhoto(num x, num y) => ui.Offset(
          (x - target.left) / scale + area.left,
          (y - target.top) / scale + area.top,
        );
    return [
      for (var i = 0; i + 7 <= rows.length; i += 7)
        if (rows[i + 6] >= _minScore)
          if (ui.Rect.fromPoints(
            toPhoto(rows[i + 1], rows[i + 2]),
            toPhoto(rows[i + 3], rows[i + 4]),
          ).intersect(bounds)
              case final rect when rect.width >= 1 && rect.height >= 1)
            rect,
    ];
  }

  static Future<String> _readPlate(
    OrtSession ocr,
    ui.Image photo,
    ui.Rect plate,
  ) async {
    final pixels = await _draw(
      photo,
      plate,
      ui.Rect.fromLTWH(0, 0, _ocrWidth.toDouble(), _ocrHeight.toDouble()),
      _ocrWidth,
      _ocrHeight,
    );
    final input = Uint8List(_ocrWidth * _ocrHeight * 3);
    for (var i = 0; i < _ocrWidth * _ocrHeight; i++) {
      for (var channel = 0; channel < 3; channel++) {
        input[i * 3 + channel] = pixels[i * 4 + channel];
      }
    }
    final scores = await _run(
      ocr,
      input,
      [1, _ocrHeight, _ocrWidth, 3],
      output: 'plate',
    );
    final text = StringBuffer();
    for (var slot = 0; slot < _slots; slot++) {
      final start = slot * _alphabet.length;
      var best = 0;
      for (var i = 1; i < _alphabet.length; i++) {
        if (scores[start + i] > scores[start + best]) best = i;
      }
      text.write(_alphabet[best]);
    }
    return text.toString().replaceAll('_', '');
  }

  static Future<List<num>> _run(
    OrtSession session,
    TypedData input,
    List<int> shape, {
    String? output,
  }) async {
    final tensor = await OrtValue.fromList(input, shape);
    var outputs = const <String, OrtValue>{};
    try {
      outputs = await session.run({session.inputNames.first: tensor});
      final value = outputs[output ?? session.outputNames.first]!;
      return (await value.asFlattenedList()).cast<num>();
    } finally {
      await tensor.dispose();
      for (final value in outputs.values) {
        await value.dispose();
      }
    }
  }

  /// RGBA pixels of a grey [width] x [height] picture with [source] of the
  /// photo drawn into [target].
  static Future<Uint8List> _draw(
    ui.Image photo,
    ui.Rect source,
    ui.Rect target,
    int width,
    int height,
  ) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..drawColor(const ui.Color(0xFF727272), ui.BlendMode.src)
      ..drawImageRect(
        photo,
        source,
        target,
        // Plain linear scaling, as the models were made for: smoother scaling
        // changed the text of 5 out of 27 test photos.
        ui.Paint()..filterQuality = ui.FilterQuality.low,
      );
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    try {
      return (await image.toByteData())!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }
}
