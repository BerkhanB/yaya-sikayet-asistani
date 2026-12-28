import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'service_interfaces.dart';

/// Decides which part of the photo is the car a plate belongs to.
class VehicleFrame {
  // Usual sizes in metres. The plate's letters are ~46 cm wide and 8 cm high.
  static const double _plateTextWidth = 0.46;
  static const double _plateTextHeight = 0.08;
  static const double _carWidth = 1.9;
  static const double _aboveThePlate = 1.1;
  static const double _belowThePlate = 0.55;

  /// The car's usual size around its [plate], as far as it is in the photo.
  static Rect around(DetectedPlateBox plate) => _usualSize(
        plate,
        Rect.fromLTWH(plate.left, plate.top, plate.width, plate.height),
      ).intersect(Rect.fromLTWH(0, 0, plate.imageWidth, plate.imageHeight));

  static Rect _usualSize(DetectedPlateBox plate, Rect plateRect) {
    // Seen from the side a plate gets narrower but keeps its height. A tilted
    // plate gets a taller box, so the height counts only up to a limit.
    final byWidth = plate.width / _plateTextWidth;
    final byHeight = plate.height / _plateTextHeight;
    final metre = math.max(byWidth, math.min(byHeight, byWidth * 1.6));
    final center = plateRect.center;
    return Rect.fromLTRB(
      center.dx - metre * _carWidth / 2,
      center.dy - metre * _aboveThePlate,
      center.dx + metre * _carWidth / 2,
      center.dy + metre * _belowThePlate,
    );
  }
}
