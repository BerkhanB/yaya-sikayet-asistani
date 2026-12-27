import 'dart:typed_data';

/// Photo that starts a photo-first complaint.
class QuickPhoto {
  final String path;
  final Uint8List bytes;

  /// Taken just now with the in-app camera, so "here and now" is trustworthy.
  final bool fromInAppCamera;

  const QuickPhoto({
    required this.path,
    required this.bytes,
    this.fromInAppCamera = false,
  });
}
