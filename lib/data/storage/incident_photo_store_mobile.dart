import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/validators/safe_path_validator.dart';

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

/// Persists incident photos inside the app's private non-backed-up documents
/// directory using RELATIVE paths (S-26 iOS/Android update safety) and reports
/// copy failures explicitly (S-23).
class PlatformIncidentPhotoStore {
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
      if (!await incDir.exists()) {
        await incDir.create(recursive: true);
      }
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
          final resolvedSrc = await resolvePhotoPath(srcPath) ?? srcPath;
          final srcFile = File(resolvedSrc);
          if (!await srcFile.exists()) {
            failedCount++;
            lastErr = 'Fotoğraf dosyası bulunamadı.';
            continue;
          }
          final ext = resolvedSrc.split('.').last.toLowerCase();
          final relPath = 'incident_photos/$incidentId/photo_${i + 1}.$ext';
          final dstPath =
              '${incDir.path}${Platform.pathSeparator}photo_${i + 1}.$ext';
          if (resolvedSrc != dstPath) {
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

  Future<void> clearAll() async {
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
      if (isImage) {
        await entity.delete();
      }
    }
  }
}
