import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../domain/services/service_interfaces.dart';

/// Shows the photo zoomed around the detected plate so the user can compare the
/// recognised text with the real plate at a glance.
class PlatePhotoView extends StatelessWidget {
  final Uint8List imageBytes;
  final DetectedPlateBox box;

  const PlatePhotoView({super.key, required this.imageBytes, required this.box});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: LayoutBuilder(
        builder: (_, constraints) {
          final view = constraints.biggest;
          // Cover the view, or zoom further until the plate fills 45% of it.
          final cover = math.max(
            view.width / box.imageWidth,
            view.height / box.imageHeight,
          );
          final scale = math.max(cover, view.width * 0.45 / box.width);
          final w = box.imageWidth * scale;
          final h = box.imageHeight * scale;
          final left = (view.width / 2 - (box.left + box.width / 2) * scale)
              .clamp(view.width - w, 0.0);
          final top = (view.height / 2 - (box.top + box.height / 2) * scale)
              .clamp(view.height - h, 0.0);
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned(
                left: left,
                top: top,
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
                left: left + box.left * scale - 6,
                top: top + box.top * scale - 6,
                width: box.width * scale + 12,
                height: box.height * scale + 12,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFFFFC107), width: 4),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
