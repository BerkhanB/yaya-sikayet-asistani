import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../../core/platform/file_bytes_factory.dart';
import '../../core/validators/safe_path_validator.dart';
import 'gallery_photos_mobile.dart';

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

/// Keeps what an earlier complaint needs to show its photos: a link to the
/// photo in the gallery, where one that is not there yet is added. Only where
/// that is impossible (below Android 10, or it failed) the app keeps one copy.
///
/// Persists those copies inside the app's private non-backed-up documents
/// directory using RELATIVE paths (S-26 iOS/Android update safety) and reports
/// copy failures explicitly (S-23).
class PlatformIncidentPhotoStore {
  int _reused = 0;

  Future<Directory> _baseDir() async => getApplicationDocumentsDirectory();

  Future<Directory> _rootDir() async {
    final base = await _baseDir();
    final dir = Directory('${base.path}${Platform.pathSeparator}incident_photos');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Resolves either a stored relative path (`incident_photos/<id>/photo_1.jpg`)
  /// or a legacy absolute path back to an absolute filesystem path.
  Future<String?> resolvePhotoPath(String storedPath) async {
    final trimmed = storedPath.trim();
    if (trimmed.isEmpty || !SafePathValidator.isSafeImageFilePath(trimmed)) {
      return null;
    }
    if (trimmed.startsWith('incident_photos/') ||
        trimmed.startsWith('incident_photos\\')) {
      final base = await _baseDir();
      final normalized =
          trimmed.replaceAll('/', Platform.pathSeparator).replaceAll('\\', Platform.pathSeparator);
      return '${base.path}${Platform.pathSeparator}$normalized';
    }
    return trimmed;
  }

  Future<List<String>> persistPhotos({
    required String incidentId,
    required List<String> sourcePaths,
  }) async {
    final res = await persistPhotosWithReport(
      incidentId: incidentId,
      sourcePaths: sourcePaths,
    );
    return res.savedPaths;
  }

  Future<PhotoPersistResult> persistPhotosWithReport({
    required String incidentId,
    required List<String> sourcePaths,
  }) async {
    if (sourcePaths.isEmpty || !SafePathValidator.isSafeIncidentId(incidentId)) {
      return const PhotoPersistResult();
    }
    try {
      final root = await _rootDir();
      final incDir = Directory('${root.path}${Platform.pathSeparator}$incidentId');
      final saved = <String>[];
      var failedCount = 0;
      String? lastErr;
      for (var i = 0; i < sourcePaths.length; i++) {
        final srcPath = sourcePaths[i];
        if (!SafePathValidator.isSafeImageFilePath(srcPath)) {
          failedCount++;
          lastErr = 'Geçersiz fotoğraf yolu: $srcPath';
          continue;
        }
        try {
          final link = GalleryPhotos.linkOf(srcPath);
          if (link != null && await GalleryPhotos.isReadable(link)) {
            saved.add(link);
            continue;
          }
          final resolvedSrc = await resolvePhotoPath(srcPath) ?? srcPath;
          final srcFile = File(resolvedSrc);
          if (!await srcFile.exists()) {
            failedCount++;
            lastErr = 'Fotoğraf dosyası bulunamadı.';
            continue;
          }
          final added = await _addToGallery(resolvedSrc);
          if (added != null) {
            saved.add(added);
            continue;
          }
          final ext = resolvedSrc.split('.').last.toLowerCase();
          final relPath = 'incident_photos/$incidentId/photo_${i + 1}.$ext';
          final dstPath =
              '${incDir.path}${Platform.pathSeparator}photo_${i + 1}.$ext';
          if (resolvedSrc != dstPath) {
            await incDir.create(recursive: true);
            await srcFile.copy(dstPath);
          }
          saved.add(relPath);
        } catch (e) {
          failedCount++;
          lastErr = e.toString();
        }
      }
      return PhotoPersistResult(
        savedPaths: saved,
        failedCount: failedCount,
        error: lastErr,
      );
    } catch (e) {
      return PhotoPersistResult(
        savedPaths: const [],
        failedCount: sourcePaths.length,
        error: e.toString(),
      );
    }
  }

  /// Link of a new gallery copy, or null when none could be made.
  Future<String?> _addToGallery(String path) async {
    if (!GalleryPhotos.isSupported) return null;
    final String? copy;
    try {
      copy = await GalleryPhotos.save(path);
    } catch (_) {
      return null;
    }
    if (copy == null) return null;
    final link = GalleryPhotos.linkOf(copy);
    try {
      // The complaint goes on with the file it has.
      await deleteTemporary([copy]);
    } catch (_) {
      // Android empties its cache folder by itself, too.
    }
    return link;
  }

  /// A temporary photo of a stored one, for a complaint that uses it again;
  /// null when it no longer exists. The stored one is not touched.
  Future<String?> workingCopyOf(String storedPath) async {
    if (SafePathValidator.isGalleryLink(storedPath)) {
      return GalleryPhotos.isSupported ? GalleryPhotos.open(storedPath) : null;
    }
    final path = await resolvePhotoPath(storedPath);
    if (path == null || !File(path).existsSync()) return null;
    final temp = (await getTemporaryDirectory()).path;
    final ext = path.split('.').last.toLowerCase();
    final name = 'reuse_${DateTime.now().microsecondsSinceEpoch}_${_reused++}';
    final target = '$temp${Platform.pathSeparator}$name.$ext';
    await File(path).copy(target);
    return target;
  }

  Future<void> deleteIncidentPhotos(String incidentId) async {
    if (!SafePathValidator.isSafeIncidentId(incidentId)) return;
    try {
      final root = await _rootDir();
      final incDir = Directory('${root.path}${Platform.pathSeparator}$incidentId');
      if (await incDir.exists()) {
        await incDir.delete(recursive: true);
      }
    } catch (_) {}
  }

  /// The picture of a stored photo, or null when it no longer exists.
  Future<Uint8List?> loadPhoto(String storedPath, {required int maxSide}) async {
    if (SafePathValidator.isGalleryLink(storedPath)) {
      return GalleryPhotos.load(storedPath, maxSide: maxSide);
    }
    final path = await resolvePhotoPath(storedPath);
    return path == null ? null : readLocalFileBytes(path);
  }

  /// Gives up access to gallery photos other than those in [stored].
  Future<void> releaseLinksExcept(Iterable<String> stored) =>
      GalleryPhotos.releaseExcept(stored.where(SafePathValidator.isGalleryLink));

  /// Gallery links behind the temporary copies of an open complaint.
  List<String> linksOf(Iterable<String> paths) =>
      paths.map(GalleryPhotos.linkOf).nonNulls.toList();

  /// Deletes temporary copies of a complaint that is finished or thrown away.
  Future<void> deleteTemporary(Iterable<String> paths) async {
    final temp = (await getTemporaryDirectory()).path;
    for (final path in paths) {
      if (!path.startsWith('$temp${Platform.pathSeparator}') ||
          !SafePathValidator.isSafeImageFilePath(path)) {
        continue;
      }
      final file = File(path);
      if (!await file.exists()) continue;
      await file.delete();
      // The folder's name is the link, so it goes too.
      if (GalleryPhotos.linkOf(path) != null) {
        await file.parent.delete(recursive: true);
      }
    }
  }

  Future<void> clearAll() async {
    await GalleryPhotos.releaseExcept(const []);
    final root = await _rootDir();
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
  }

  /// Removes temporary image copies created by camera/gallery/share intents
  /// inside the mobile app's private temporary cache directory.
  Future<void> clearTemporaryPhotos() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    final tempDir = await getTemporaryDirectory();
    if (!await tempDir.exists()) return;
    final gallery = Directory('${tempDir.path}${Platform.pathSeparator}gallery');
    if (await gallery.exists()) await gallery.delete(recursive: true);
    final entries = await tempDir.list(recursive: true, followLinks: false).toList();
    for (final entity in entries) {
      if (entity is! File) continue;
      final lower = entity.path.toLowerCase();
      final isImage = lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg') ||
          lower.endsWith('.png') ||
          lower.endsWith('.webp') ||
          lower.endsWith('.heic') ||
          lower.endsWith('.heif') ||
          lower.contains('image_picker');
      // Stored map pictures show where the user has been looking.
      final isMapCache = lower.contains('fm_cache');
      if (isImage || isMapCache) {
        await entity.delete();
      }
    }
  }
}
