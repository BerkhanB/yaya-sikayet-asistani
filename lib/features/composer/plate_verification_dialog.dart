import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/validators/turkish_validators.dart';
import '../../domain/services/service_interfaces.dart';

class PlateVerificationResult {
  final String? confirmedPlate;
  final bool markedUnknown;

  const PlateVerificationResult({
    this.confirmedPlate,
    this.markedUnknown = false,
  });
}

enum _VerifyStage { confirmVehicle, confirmPlate, manualPanZoom }

/// Full-screen interactive vehicle & license plate verification dialog:
/// 1. Highlights vehicles from LARGEST plate to SMALLEST ("Şikayet etmek istediğiniz araç bu mu?")
/// 2. Zooms tightly onto the plate with Doğru / Yanlış (inline edit while still zoomed!)
/// 3. If undetected or rejected, opens 2-finger pan/zoom + manual plate input
/// 4. "Plakayı Bilmiyorum" explains why plate helps enforcement before continuing.
class PlateVerificationDialog extends StatefulWidget {
  final Uint8List imageBytes;
  final List<DetectedPlateBox> detectedBoxes;

  const PlateVerificationDialog({
    super.key,
    required this.imageBytes,
    required this.detectedBoxes,
  });

  static Future<PlateVerificationResult?> show(
    BuildContext context, {
    required Uint8List imageBytes,
    required List<DetectedPlateBox> detectedBoxes,
  }) {
    return showDialog<PlateVerificationResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PlateVerificationDialog(
        imageBytes: imageBytes,
        detectedBoxes: detectedBoxes,
      ),
    );
  }

  @override
  State<PlateVerificationDialog> createState() =>
      _PlateVerificationDialogState();
}

class _PlateVerificationDialogState extends State<PlateVerificationDialog> {
  late _VerifyStage _stage;
  int _boxIndex = 0;
  bool _isEditingZoomedPlate = false;
  final _plateCtrl = TextEditingController();
  final _zoomCtrl = TransformationController();
  Size? _lastViewportSize;

  DetectedPlateBox? get _currentBox =>
      widget.detectedBoxes.isNotEmpty && _boxIndex < widget.detectedBoxes.length
          ? widget.detectedBoxes[_boxIndex]
          : null;

  @override
  void initState() {
    super.initState();
    _stage = widget.detectedBoxes.isNotEmpty
        ? _VerifyStage.confirmVehicle
        : _VerifyStage.manualPanZoom;
  }

  @override
  void dispose() {
    _plateCtrl.dispose();
    _zoomCtrl.dispose();
    super.dispose();
  }

  void _applyZoomToPlate(DetectedPlateBox box, Size viewport) {
    if (box.imageWidth <= 0 || box.imageHeight <= 0) return;
    final imgRect = _computeContainedRect(
      Size(box.imageWidth, box.imageHeight),
      viewport,
    );
    final scaleX = imgRect.width / box.imageWidth;
    final scaleY = imgRect.height / box.imageHeight;

    final plateWInView = box.width * scaleX;
    final plateCenterX = imgRect.left + (box.left + box.width / 2) * scaleX;
    final plateCenterY = imgRect.top + (box.top + box.height / 2) * scaleY;

    // Magnify so the plate fills ~58% of the viewport width (clamped 1.6x .. 8x).
    final desiredScale = plateWInView > 1
        ? (viewport.width * 0.58 / plateWInView).clamp(1.6, 8.0)
        : 3.0;

    final tx = (viewport.width / 2) - (plateCenterX * desiredScale);
    final ty = (viewport.height / 2) - (plateCenterY * desiredScale);

    _zoomCtrl.value = Matrix4.identity()
      ..translateByDouble(tx, ty, 0.0, 1.0)
      ..scaleByDouble(desiredScale, desiredScale, 1.0, 1.0);
  }

  Future<void> _confirmUnknownPlate() async {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.info_outline),
        title: const Text('Plakasız Devam Edilsin mi?'),
        content: const Text(
          'Plaka bilgisi eklemek, hatalı park şikayetlerinde cezai işlem yazılabilmesi için çok daha faydalıdır.\n\nPlaka fotoğrafta görünmüyor veya okunamıyorsa plakasız devam edebilirsiniz.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Geri Dön'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Plakasız Devam Et'),
          ),
        ],
      ),
    );
    if (proceed == true && mounted) {
      Navigator.of(context).pop(
        const PlateVerificationResult(markedUnknown: true),
      );
    }
  }

  Future<void> _submitPlateText(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lütfen plaka girin veya "Plakayı Bilmiyorum" seçin.'),
        ),
      );
      return;
    }
    final formatted = TurkishValidators.formatTurkishPlate(trimmed);
    if (formatted != null) {
      Navigator.of(context).pop(
        PlateVerificationResult(confirmedPlate: formatted),
      );
      return;
    }
    if (!TurkishValidators.isPlausibleForeignOrSpecialPlate(trimmed)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Geçersiz plaka biçimi (ör. 34 ABC 123 veya 34 A 12345).',
          ),
        ),
      );
      return;
    }
    final upper = trimmed.toUpperCase();
    final confirmForeign = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Yabancı / Özel Plaka Olarak Ekle'),
        content: Text(
          '"$upper" standart Türkiye plaka biçimine uymuyor. Yabancı veya özel plaka olarak eklemek istiyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Düzenle'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Evet, Ekle'),
          ),
        ],
      ),
    );
    if (confirmForeign == true && mounted) {
      Navigator.of(context).pop(
        PlateVerificationResult(confirmedPlate: upper),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final box = _currentBox;
    final hasNextBox = _boxIndex + 1 < widget.detectedBoxes.length;

    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _stage == _VerifyStage.confirmVehicle
                ? 'Araç Doğrulama (${_boxIndex + 1}/${widget.detectedBoxes.length})'
                : _stage == _VerifyStage.confirmPlate
                    ? 'Plaka Doğrulama'
                    : 'Plaka Girişi',
          ),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: Column(
          children: [
            // Top visual photo viewport (stays visible even while keyboard is open!)
            Expanded(
              child: Container(
                color: Colors.black,
                width: double.infinity,
                child: LayoutBuilder(
                  builder: (ctx, constraints) {
                    final viewport = constraints.biggest;
                    if (_stage == _VerifyStage.confirmPlate &&
                        box != null &&
                        _lastViewportSize != viewport) {
                      _lastViewportSize = viewport;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _applyZoomToPlate(box, viewport);
                      });
                    }

                    if (_stage == _VerifyStage.confirmVehicle && box != null) {
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.memory(widget.imageBytes, fit: BoxFit.contain),
                          CustomPaint(
                            painter: _VehicleBoxPainter(
                              box: box,
                              viewport: viewport,
                            ),
                          ),
                        ],
                      );
                    }

                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        InteractiveViewer(
                          transformationController: _zoomCtrl,
                          minScale: 1.0,
                          maxScale: 10.0,
                          boundaryMargin: const EdgeInsets.all(200),
                          child: Center(
                            child: Image.memory(
                              widget.imageBytes,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                        Positioned(
                          top: 10,
                          left: 12,
                          right: 12,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Text(
                                _stage == _VerifyStage.confirmPlate
                                    ? 'Plaka yakınlaştırıldı • İki parmakla ayarlayabilirsiniz'
                                    : 'İki parmakla yakınlaştırıp plakayı okuyabilirsiniz',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),

            // Bottom control panel
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: _buildBottomControls(context, box, hasNextBox),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomControls(
    BuildContext context,
    DetectedPlateBox? box,
    bool hasNextBox,
  ) {
    if (_stage == _VerifyStage.confirmVehicle && box != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Şikayet etmek istediğiniz araç kutu içindeki araç mı?',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    if (hasNextBox) {
                      setState(() => _boxIndex++);
                    } else {
                      _zoomCtrl.value = Matrix4.identity();
                      setState(() => _stage = _VerifyStage.manualPanZoom);
                    }
                  },
                  child: Text(hasNextBox ? 'Hayır, Sonraki' : 'Hayır, Elle Gir'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    _plateCtrl.text = box.plate;
                    _lastViewportSize = null;
                    setState(() {
                      _isEditingZoomedPlate = false;
                      _stage = _VerifyStage.confirmPlate;
                    });
                  },
                  icon: const Icon(Icons.zoom_in),
                  label: const Text('Evet, Plakaya Bak'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: _confirmUnknownPlate,
            child: const Text('Plakayı Bilmiyorum'),
          ),
        ],
      );
    }

    if (_stage == _VerifyStage.confirmPlate && box != null) {
      if (_isEditingZoomedPlate) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _plateCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Plakayı düzeltin (fotoğraf yukarıda yakınlaştırılmış)',
                hintText: 'Örn: 34 ABC 123',
                border: OutlineInputBorder(),
              ),
              onSubmitted: _submitPlateText,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                TextButton(
                  onPressed: _confirmUnknownPlate,
                  child: const Text('Bilmiyorum'),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: () => _submitPlateText(_plateCtrl.text),
                  icon: const Icon(Icons.check),
                  label: const Text('Plakayı Kaydet'),
                ),
              ],
            ),
          ],
        );
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Önerilen Plaka',
            style: Theme.of(context).textTheme.labelMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: Theme.of(context).colorScheme.primary,
                width: 1.5,
              ),
            ),
            child: Text(
              box.plate,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.5,
                  ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    setState(() => _isEditingZoomedPlate = true);
                  },
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Yanlış (Düzenle)'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _submitPlateText(box.plate),
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Doğru'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: _confirmUnknownPlate,
            child: const Text('Plakayı Bilmiyorum'),
          ),
        ],
      );
    }

    // Manual pan-zoom fallback (no plate detected or rejected all candidates)
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.detectedBoxes.isEmpty
              ? 'Plaka otomatik tespit edilemedi — fotoğrafı yakınlaştırıp girebilirsiniz'
              : 'İstediğiniz aracın plakasını yakınlaştırıp girebilirsiniz',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _plateCtrl,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Plaka',
            hintText: 'Örn: 34 ABC 123',
            border: OutlineInputBorder(),
          ),
          onSubmitted: _submitPlateText,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _confirmUnknownPlate,
                child: const Text('Plakayı Bilmiyorum'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _submitPlateText(_plateCtrl.text),
                icon: const Icon(Icons.check),
                label: const Text('Plakayı Ekle'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

Rect _computeContainedRect(Size imageSize, Size viewport) {
  if (imageSize.width <= 0 || imageSize.height <= 0) {
    return Rect.fromLTWH(0, 0, viewport.width, viewport.height);
  }
  final scale = math.min(
    viewport.width / imageSize.width,
    viewport.height / imageSize.height,
  );
  final w = imageSize.width * scale;
  final h = imageSize.height * scale;
  final dx = (viewport.width - w) / 2;
  final dy = (viewport.height - h) / 2;
  return Rect.fromLTWH(dx, dy, w, h);
}

class _VehicleBoxPainter extends CustomPainter {
  final DetectedPlateBox box;
  final Size viewport;

  const _VehicleBoxPainter({required this.box, required this.viewport});

  @override
  void paint(Canvas canvas, Size size) {
    if (box.imageWidth <= 0 || box.imageHeight <= 0) return;
    final imgRect = _computeContainedRect(
      Size(box.imageWidth, box.imageHeight),
      size,
    );
    final sx = imgRect.width / box.imageWidth;
    final sy = imgRect.height / box.imageHeight;

    // Estimate the vehicle area around the license plate (clamped to image bounds).
    final vLeft = (box.left - box.width * 1.4).clamp(0.0, box.imageWidth);
    final vRight = (box.left + box.width * 2.4).clamp(0.0, box.imageWidth);
    final vTop = (box.top - box.height * 5.0).clamp(0.0, box.imageHeight);
    final vBottom = (box.top + box.height * 2.2).clamp(0.0, box.imageHeight);

    final vehicleRect = Rect.fromLTRB(
      imgRect.left + vLeft * sx,
      imgRect.top + vTop * sy,
      imgRect.left + vRight * sx,
      imgRect.top + vBottom * sy,
    );

    final plateRect = Rect.fromLTWH(
      imgRect.left + box.left * sx,
      imgRect.top + box.top * sy,
      box.width * sx,
      box.height * sy,
    );

    // Dim outside the vehicle box so the target vehicle pops clearly.
    final overlayPath = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(RRect.fromRectAndRadius(vehicleRect, const Radius.circular(10)))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      overlayPath,
      Paint()..color = Colors.black.withValues(alpha: 0.48),
    );

    // Bright green vehicle outline
    canvas.drawRRect(
      RRect.fromRectAndRadius(vehicleRect, const Radius.circular(10)),
      Paint()
        ..color = const Color(0xFF00E676)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2,
    );

    // Crisp amber outline directly on the license plate
    canvas.drawRRect(
      RRect.fromRectAndRadius(plateRect.inflate(3), const Radius.circular(4)),
      Paint()
        ..color = const Color(0xFFFFC107)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
  }

  @override
  bool shouldRepaint(covariant _VehicleBoxPainter oldDelegate) =>
      oldDelegate.box != box || oldDelegate.viewport != viewport;
}
