import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../../core/validators/turkish_validators.dart';
import '../../domain/services/service_interfaces.dart';

/// On-device, zero-cost Turkish license plate OCR via Google ML Kit.
/// Returns plates with pixel bounding boxes sorted from largest (closest) to smallest.
class PlatformPlateRecognitionService implements PlateRecognitionService {
  static bool get _isMobileOs => Platform.isAndroid || Platform.isIOS;

  @override
  bool get isSupported => _isMobileOs;

  Future<ui.Size> _readImageSize(String path) async {
    final bytes = await File(path).readAsBytes();
    final completer = Completer<ui.Image>();
    ui.decodeImageFromList(bytes, completer.complete);
    final img = await completer.future;
    final size = ui.Size(img.width.toDouble(), img.height.toDouble());
    img.dispose();
    return size;
  }

  @override
  Future<List<DetectedPlateBox>> recognizePlateBoxesFromPath(
    String imagePath,
  ) async {
    if (!_isMobileOs || imagePath.trim().isEmpty) return const [];
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final imgSize = await _readImageSize(imagePath);
      final inputImage = InputImage.fromFilePath(imagePath);
      final recognized = await recognizer.processImage(inputImage);

      final bestByCanonical = <String, DetectedPlateBox>{};

      void registerCandidate(String rawText, ui.Rect rect) {
        final plates = TurkishValidators.extractTurkishPlates(rawText);
        for (final p in plates) {
          final key = TurkishValidators.canonicalPlate(p);
          final box = DetectedPlateBox(
            plate: p,
            left: rect.left.clamp(0.0, imgSize.width),
            top: rect.top.clamp(0.0, imgSize.height),
            width: rect.width.clamp(1.0, imgSize.width),
            height: rect.height.clamp(1.0, imgSize.height),
            imageWidth: imgSize.width,
            imageHeight: imgSize.height,
          );
          final prev = bestByCanonical[key];
          if (prev == null || box.area > prev.area) {
            bestByCanonical[key] = box;
          }
        }
      }

      for (final block in recognized.blocks) {
        for (final line in block.lines) {
          registerCandidate(line.text, line.boundingBox);
        }
        registerCandidate(
          block.text.replaceAll('\n', ' '),
          block.boundingBox,
        );
      }

      final sorted = bestByCanonical.values.toList()
        ..sort((a, b) => b.area.compareTo(a.area));
      return sorted;
    } catch (_) {
      return const [];
    } finally {
      await recognizer.close();
    }
  }

  @override
  Future<List<String>> recognizePlatesFromPath(String imagePath) async {
    final boxes = await recognizePlateBoxesFromPath(imagePath);
    return boxes.map((b) => b.plate).toList(growable: false);
  }
}
