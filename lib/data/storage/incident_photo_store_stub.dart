import 'dart:typed_data';

class PhotoPersistResult {
  final List<String> savedPaths;
  final int failedCount;
  final String? error;

  const PhotoPersistResult({
    this.savedPaths = const [],
    this.failedCount = 0,
    this.error,
  });
}

/// Web stub: browser files are ephemeral; no private app directory exists.
class PlatformIncidentPhotoStore {
  Future<List<String>> persistPhotos({
    required String incidentId,
    required List<String> sourcePaths,
  }) async =>
      const [];

  Future<PhotoPersistResult> persistPhotosWithReport({
    required String incidentId,
    required List<String> sourcePaths,
  }) async =>
      const PhotoPersistResult();

  Future<String?> resolvePhotoPath(String storedPath) async =>
      storedPath.isNotEmpty ? storedPath : null;

  Future<void> deleteIncidentPhotos(String incidentId) async {}

  Future<Uint8List?> loadPhoto(String storedPath, {required int maxSide}) async =>
      null;

  Future<String?> workingCopyOf(String storedPath) async => null;

  Future<void> releaseLinksExcept(Iterable<String> stored) async {}

  List<String> linksOf(Iterable<String> paths) => const [];

  Future<void> deleteTemporary(Iterable<String> paths) async {}

  Future<void> clearAll() async {}

  Future<void> clearTemporaryPhotos() async {}
}
