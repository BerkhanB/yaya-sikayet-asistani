import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../../core/validators/turkish_validators.dart';
import '../../domain/services/service_interfaces.dart';

/// On-device, zero-cost Turkish license plate OCR via Google ML Kit.
/// Performs line merging across blocks, OCR-aware Turkish plate repair,
/// and a multi-crop high-resolution fallback when full-frame OCR finds nothing.
/// Returns plates with pixel bounding boxes sorted from largest (closest) to smallest.
class PlatformPlateRecognitionService implements PlateRecognitionService {
  static bool get _isMobileOs => Platform.isAndroid || Platform.isIOS;

  static const List<({double x, double y, double w, double h})> _fallbackCrops =
      [
    (x: 0.15, y: 0.05, w: 0.70, h: 0.45), // upper-center
    (x: 0.10, y: 0.25, w: 0.80, h: 0.45), // center
    (x: 0.00, y: 0.08, w: 0.55, h: 0.48), // upper-left
    (x: 0.45, y: 0.08, w: 0.55, h: 0.48), // upper-right
  ];

  @override
  bool get isSupported => _isMobileOs;

  Future<ui.Image> _decodeImage(Uint8List bytes) {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromList(bytes, completer.complete);
    return completer.future;
  }

  Future<ui.Image> _renderCroppedImage(
    ui.Image source,
    ui.Rect srcRect,
    double scale,
  ) async {
    final dstW = math.max(1, (srcRect.width * scale).round());
    final dstH = math.max(1, (srcRect.height * scale).round());
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final dstRect = ui.Rect.fromLTWH(0, 0, dstW.toDouble(), dstH.toDouble());
    canvas.drawImageRect(source, srcRect, dstRect, ui.Paint());
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(dstW, dstH);
    } finally {
      picture.dispose();
    }
  }

  void _extractBoxesFromRecognized(
    RecognizedText recognized,
    ui.Size imgSize,
    Map<String, DetectedPlateBox> bestByCanonical, {
    double offsetX = 0,
    double offsetY = 0,
    double scale = 1.0,
  }) {
    void registerCandidate(String rawText, ui.Rect rect) {
      final plates = TurkishValidators.extractTurkishPlatesFromOcr(rawText);
      for (final p in plates) {
        final key = TurkishValidators.canonicalPlate(p);
        final mappedLeft = (rect.left / scale) + offsetX;
        final mappedTop = (rect.top / scale) + offsetY;
        final mappedWidth = rect.width / scale;
        final mappedHeight = rect.height / scale;
        final box = DetectedPlateBox(
          plate: p,
          left: mappedLeft.clamp(0.0, imgSize.width),
          top: mappedTop.clamp(0.0, imgSize.height),
          width: mappedWidth.clamp(1.0, imgSize.width),
          height: mappedHeight.clamp(1.0, imgSize.height),
          imageWidth: imgSize.width,
          imageHeight: imgSize.height,
        );
        final prev = bestByCanonical[key];
        if (prev == null || box.area > prev.area) {
          bestByCanonical[key] = box;
        }
      }
    }

    final allLines = <TextLine>[];
    for (final block in recognized.blocks) {
      for (final line in block.lines) {
        allLines.add(line);
        registerCandidate(line.text, line.boundingBox);
      }
      registerCandidate(
        block.text.replaceAll('\n', ' '),
        block.boundingBox,
      );
    }

    // Merge horizontally adjacent TextLines across blocks on the same plate row.
    allLines.sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left));
    for (var i = 0; i < allLines.length; i++) {
      final l1 = allLines[i];
      var mergedText = l1.text;
      var mergedRect = l1.boundingBox;
      var lastRect = l1.boundingBox;
      var mergedCount = 1;

      for (var j = i + 1; j < allLines.length && mergedCount < 3; j++) {
        final l2 = allLines[j];
        final r2 = l2.boundingBox;
        final h1 = lastRect.height;
        final h2 = r2.height;
        final maxH = math.max(h1, h2);
        final minH = math.min(h1, h2);
        if (maxH <= 0) continue;

        final yCenterDiff = (lastRect.center.dy - r2.center.dy).abs();
        final xGap = r2.left - lastRect.right;
        if (yCenterDiff <= maxH * 0.85 &&
            xGap >= -minH * 0.35 &&
            xGap <= maxH * 2.5) {
          mergedText = '$mergedText ${l2.text}';
          mergedRect = mergedRect.expandToInclude(r2);
          lastRect = r2;
          mergedCount++;
          registerCandidate(mergedText, mergedRect);
        }
      }
    }
  }

  @override
  Future<List<DetectedPlateBox>> recognizePlateBoxesFromPath(
    String imagePath,
  ) async {
    if (!_isMobileOs || imagePath.trim().isEmpty) return const [];
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    ui.Image? fullImg;
    try {
      final bytes = await File(imagePath).readAsBytes();
      fullImg = await _decodeImage(bytes);
      final imgSize =
          ui.Size(fullImg.width.toDouble(), fullImg.height.toDouble());

      final bestByCanonical = <String, DetectedPlateBox>{};

      // Pass 1: Full-frame OCR.
      final inputImage = InputImage.fromFilePath(imagePath);
      final recognized = await recognizer.processImage(inputImage);
      _extractBoxesFromRecognized(recognized, imgSize, bestByCanonical);

      // Pass 2: High-res overlapping crop fallback when full-frame misses.
      if (bestByCanonical.isEmpty &&
          imgSize.width >= 200 &&
          imgSize.height >= 200) {
        final stamp = DateTime.now().microsecondsSinceEpoch;
        for (var idx = 0; idx < _fallbackCrops.length; idx++) {
          final crop = _fallbackCrops[idx];
          final srcLeft = (crop.x * imgSize.width).clamp(0.0, imgSize.width);
          final srcTop = (crop.y * imgSize.height).clamp(0.0, imgSize.height);
          final srcW =
              (crop.w * imgSize.width).clamp(1.0, imgSize.width - srcLeft);
          final srcH =
              (crop.h * imgSize.height).clamp(1.0, imgSize.height - srcTop);
          final srcRect = ui.Rect.fromLTWH(srcLeft, srcTop, srcW, srcH);
          final scale =
              srcW < 900 ? (900.0 / srcW).clamp(1.0, 2.0) : 1.0;

          final tempPath =
              '${Directory.systemTemp.path}${Platform.pathSeparator}plate_crop_${stamp}_$idx.png';
          final tempFile = File(tempPath);
          ui.Image? croppedImg;
          try {
            croppedImg = await _renderCroppedImage(fullImg, srcRect, scale);
            final byteData =
                await croppedImg.toByteData(format: ui.ImageByteFormat.png);
            if (byteData == null) continue;
            await tempFile.writeAsBytes(
              byteData.buffer.asUint8List(),
              flush: true,
            );
            final cropRecognized =
                await recognizer.processImage(InputImage.fromFilePath(tempPath));
            _extractBoxesFromRecognized(
              cropRecognized,
              imgSize,
              bestByCanonical,
              offsetX: srcLeft,
              offsetY: srcTop,
              scale: scale,
            );
            if (bestByCanonical.isNotEmpty) break;
          } finally {
            croppedImg?.dispose();
            if (tempFile.existsSync()) {
              try {
                tempFile.deleteSync();
              } catch (_) {}
            }
          }
        }
      }

      final sorted = bestByCanonical.values.toList()
        ..sort((a, b) => b.area.compareTo(a.area));
      return sorted;
    } catch (_) {
      return const [];
    } finally {
      fullImg?.dispose();
      await recognizer.close();
    }
  }

  @override
  Future<List<String>> recognizePlatesFromPath(String imagePath) async {
    final boxes = await recognizePlateBoxesFromPath(imagePath);
    return boxes.map((b) => b.plate).toList(growable: false);
  }
}
