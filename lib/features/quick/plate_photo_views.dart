import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../domain/services/service_interfaces.dart';
import '../../domain/services/vehicle_frame.dart';

const _missingPhoto = Center(child: Icon(Icons.image_not_supported_outlined));

/// Where a photo of [photo] size is drawn when it is fitted into [view].
Rect _fittedRect(Size photo, Size view) {
  final size = applyBoxFit(BoxFit.contain, photo, view).destination;
  return Alignment.center.inscribe(size, Offset.zero & view);
}

/// The whole photo with a frame around the car the question is about. Other
/// cars with a readable plate have a thin frame and are chosen with a tap.
class CarPhotoView extends StatelessWidget {
  final Uint8List imageBytes;
  final List<DetectedPlateBox> cars;
  final DetectedPlateBox selected;
  final ValueChanged<DetectedPlateBox> onSelect;

  const CarPhotoView({
    super.key,
    required this.imageBytes,
    required this.cars,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final photo = _fittedRect(
          Size(selected.imageWidth, selected.imageHeight),
          constraints.biggest,
        );
        final scale = photo.width / selected.imageWidth;
        Rect frame(DetectedPlateBox car) {
          final rect = VehicleFrame.around(car);
          return Rect.fromLTRB(
            photo.left + rect.left * scale,
            photo.top + rect.top * scale,
            photo.left + rect.right * scale,
            photo.top + rect.bottom * scale,
          );
        }

        return Stack(
          children: [
            Positioned.fromRect(
              rect: photo,
              child: Image.memory(
                imageBytes,
                cacheWidth: 1440,
                fit: BoxFit.fill,
                gaplessPlayback: true,
                semanticLabel: 'Şikayet fotoğrafı',
                errorBuilder: (_, _, _) => _missingPhoto,
              ),
            ),
            Positioned.fromRect(
              rect: frame(selected),
              child: const IgnorePointer(child: _CarFrame(isSelected: true)),
            ),
            // On top, so a car behind the chosen one can still be tapped.
            for (final car in cars)
              if (car != selected)
                Positioned.fromRect(
                  rect: frame(car),
                  child: Semantics(
                    button: true,
                    label: 'Bu aracı seç, ${car.plate}',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onSelect(car),
                      child: const _CarFrame(isSelected: false),
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }
}

class _CarFrame extends StatelessWidget {
  final bool isSelected;

  const _CarFrame({required this.isSelected});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(
            color: isSelected ? const Color(0xFFFFC107) : Colors.white,
            width: isSelected ? 4 : 2,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
      );
}

/// The photo zoomed in on one plate; two fingers zoom further. Without a
/// readable plate it starts with the whole photo.
class PlateZoomView extends StatefulWidget {
  final Uint8List imageBytes;
  final DetectedPlateBox? plate;

  const PlateZoomView({super.key, required this.imageBytes, this.plate});

  @override
  State<PlateZoomView> createState() => _PlateZoomViewState();
}

class _PlateZoomViewState extends State<PlateZoomView> {
  /// Part of the width the plate fills, so nearby letters stay visible.
  static const double _plateShare = 0.6;

  final _zoom = TransformationController();
  Size? _view;

  @override
  void didUpdateWidget(PlateZoomView old) {
    super.didUpdateWidget(old);
    if (old.plate != widget.plate) _view = null;
  }

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  Matrix4 _zoomFor(Size view) {
    final plate = widget.plate;
    if (plate == null || plate.imageWidth <= 0 || plate.imageHeight <= 0) {
      return Matrix4.identity();
    }
    final photo = _fittedRect(Size(plate.imageWidth, plate.imageHeight), view);
    final fit = photo.width / plate.imageWidth;
    final center = photo.topLeft +
        Offset(plate.left + plate.width / 2, plate.top + plate.height / 2) *
            fit;
    final scale = (view.width * _plateShare / math.max(plate.width * fit, 1))
        .clamp(1.0, 12.0);
    return Matrix4.identity()
      ..translateByDouble(
        view.width / 2 - center.dx * scale,
        view.height / 2 - center.dy * scale,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final view = constraints.biggest;
        if (_view != view) {
          _view = view;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _zoom.value = _zoomFor(view);
          });
        }
        return InteractiveViewer(
          transformationController: _zoom,
          minScale: 1,
          maxScale: 16,
          boundaryMargin: const EdgeInsets.all(200),
          child: SizedBox.fromSize(
            size: view,
            child: Image.memory(
              widget.imageBytes,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              semanticLabel: 'Plaka fotoğrafı',
              errorBuilder: (_, _, _) => _missingPhoto,
            ),
          ),
        );
      },
    );
  }
}

/// Fixed place of the photo above the questions, the same size on every step.
class PhotoStage extends StatelessWidget {
  final Widget child;

  const PhotoStage({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final height =
        (media.size.height - media.viewInsets.bottom) * 0.36;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: ClipRect(child: ColoredBox(color: Colors.black, child: child)),
    );
  }
}

/// A plate written the way it looks on a car.
class PlateSign extends StatelessWidget {
  final String plate;

  const PlateSign(this.plate, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: Colors.black, width: 2),
          borderRadius: BorderRadius.circular(8),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            plate,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: Colors.black,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                ),
          ),
        ),
      );
}
