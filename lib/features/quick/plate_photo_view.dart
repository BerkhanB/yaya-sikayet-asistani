import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../domain/services/service_interfaces.dart';

/// Shows the full uncropped photo with the detected plate highlighted so the
/// user can inspect the entire street context and the vehicle at once.
class PlatePhotoView extends StatelessWidget {
  final Uint8List imageBytes;
  final DetectedPlateBox box;

  const PlatePhotoView({super.key, required this.imageBytes, required this.box});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: Colors.black12,
        child: LayoutBuilder(
          builder: (_, constraints) {
            final view = constraints.biggest;
            if (box.imageWidth <= 0 || box.imageHeight <= 0) {
              return Image.memory(
                imageBytes,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                semanticLabel: 'Şikayet fotoğrafı, ${box.plate} plakası',
                errorBuilder: (_, _, _) => const ColoredBox(
                  color: Colors.black26,
                ),
              );
            }
            final scale = math.min(
              view.width / box.imageWidth,
              view.height / box.imageHeight,
            );
            final w = box.imageWidth * scale;
            final h = box.imageHeight * scale;
            final dx = (view.width - w) / 2;
            final dy = (view.height - h) / 2;

            final rawLeft = dx + box.left * scale - 4;
            final rawTop = dy + box.top * scale - 4;
            final boxW = math.max(box.width * scale + 8, 16.0);
            final boxH = math.max(box.height * scale + 8, 12.0);
            final clampedLeft = rawLeft
                .clamp(0.0, math.max(0.0, view.width - boxW))
                .toDouble();
            final clampedTop = rawTop
                .clamp(0.0, math.max(0.0, view.height - boxH))
                .toDouble();

            return Stack(
              children: [
                Positioned(
                  left: dx,
                  top: dy,
                  width: w,
                  height: h,
                  child: Image.memory(
                    imageBytes,
                    fit: BoxFit.fill,
                    gaplessPlayback: true,
                    semanticLabel: 'Şikayet fotoğrafı, ${box.plate} plakası',
                    errorBuilder: (_, _, _) => const ColoredBox(
                      color: Colors.black26,
                    ),
                  ),
                ),
                Positioned(
                  left: clampedLeft,
                  top: clampedTop,
                  width: math.min(boxW, view.width),
                  height: math.min(boxH, view.height),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border:
                          Border.all(color: const Color(0xFFFFC107), width: 3),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
