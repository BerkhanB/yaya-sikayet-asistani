import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'photo_crop_page.dart';
import 'quick_photo.dart';

/// Lets the user choose one photo; null when cancelled.
Future<QuickPhoto?> pickQuickPhoto() async {
  final file = await ImagePicker().pickImage(source: ImageSource.gallery);
  if (file == null) return null;
  return QuickPhoto(path: file.path, bytes: await file.readAsBytes());
}

const canCropPhotos = false;

Future<QuickPhoto> cropQuickPhoto(QuickPhoto photo, CropFrame frame) =>
    throw UnsupportedError('Cropping needs the Android app');

/// Web light mode has no in-app camera screen. The browser's own chooser offers
/// the camera and the gallery; asking for the camera would hide the gallery.
Future<QuickPhoto?> captureQuickPhoto(BuildContext context) => pickQuickPhoto();
