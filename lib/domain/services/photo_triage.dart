import 'dart:math' as math;

import 'service_interfaces.dart';

/// Which position may be used as the incident address of a photo.
enum PhotoLocationPolicy {
  /// The photo itself carries its location.
  photo,

  /// The photo is fresh, so the phone's current position is the incident.
  current,

  /// Current position is only a guess; the user must confirm the address.
  currentNeedsConfirmation,

  /// Too old: the current position must not be used.
  none,
}

/// Pure rules that decide what the photo-first flow asks next.
class PhotoTriage {
  /// Plate width relative to the shorter photo side. A plate is ~52 cm and a car
  /// ~180 cm wide, so 10% means the car fills roughly a third of the photo.
  /// Starting value; needs tuning with real street photos.
  static const double prominentPlateRatio = 0.10;

  static const Duration freshPhotoAge = Duration(minutes: 10);
  static const Duration oldPhotoAge = Duration(hours: 6);

  static double plateWidthRatio(DetectedPlateBox box) {
    final shorterSide = math.min(box.imageWidth, box.imageHeight);
    return shorterSide <= 0 ? 0 : box.width / shorterSide;
  }

  static bool isProminentPlate(DetectedPlateBox box) =>
      plateWidthRatio(box) >= prominentPlateRatio;

  /// Prominent plates only, relatively largest first.
  static List<DetectedPlateBox> prominentPlates(
    Iterable<DetectedPlateBox> boxes,
  ) =>
      boxes.where(isProminentPlate).toList()
        ..sort((a, b) => plateWidthRatio(b).compareTo(plateWidthRatio(a)));

  static PhotoLocationPolicy locationPolicy({
    required bool hasPhoto,
    required bool hasPhotoLocation,
    required bool fromInAppCamera,
    required DateTime? takenAt,
    required DateTime now,
  }) {
    if (hasPhotoLocation) return PhotoLocationPolicy.photo;
    // Without a photo the user may well be reporting from somewhere else.
    if (!hasPhoto) return PhotoLocationPolicy.currentNeedsConfirmation;
    if (fromInAppCamera) return PhotoLocationPolicy.current;
    if (takenAt == null) return PhotoLocationPolicy.currentNeedsConfirmation;
    final age = now.difference(takenAt).abs();
    if (age <= freshPhotoAge) return PhotoLocationPolicy.current;
    if (age <= oldPhotoAge) return PhotoLocationPolicy.currentNeedsConfirmation;
    return PhotoLocationPolicy.none;
  }
}
