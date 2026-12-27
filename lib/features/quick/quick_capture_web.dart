import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'quick_photo.dart';

/// Web light mode has no in-app camera screen. The browser's own chooser offers
/// the camera and the gallery; asking for the camera would hide the gallery.
Future<QuickPhoto?> captureQuickPhoto(BuildContext context) async {
  final file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    imageQuality: 88,
  );
  if (file == null) return null;
  return QuickPhoto(path: file.path, bytes: await file.readAsBytes());
}
