import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/validators/safe_path_validator.dart';

/// Persists incident photos inside the app's private non-backed-up documents
/// directory with strict incidentId & image-path validation.
class PlatformIncidentPhotoStore {
  Future<Directory> _rootDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}incident_photos');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<List<String>> persistPhotos({
    required String incidentId,
    required List<String> sourcePaths,
  }) async {
    if (sourcePaths.isEmpty || !SafePathValidator.isSafeIncidentId(incidentId)) {
      return const [];
    }
    try {
      final root = await _rootDir();
      final incDir = Directory('${root.path}${Platform.pathSeparator}$incidentId');
      if (!await incDir.exists()) {
        await incDir.create(recursive: true);
      }
      final saved = <String>[];
      for (var i = 0; i < sourcePaths.length; i++) {
        final srcPath = sourcePaths[i];
        if (!SafePathValidator.isSafeImageFilePath(srcPath)) continue;
        final srcFile = File(srcPath);
        if (!await srcFile.exists()) continue;

        if (srcPath.startsWith(incDir.path)) {
          saved.add(srcPath);
          continue;
        }
        final ext = srcPath.split('.').last.toLowerCase();
        final dstPath =
            '${incDir.path}${Platform.pathSeparator}photo_${i + 1}.$ext';
        await srcFile.copy(dstPath);
        saved.add(dstPath);
      }
      return saved;
    } catch (_) {
      return const [];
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
    try {
      final root = await _rootDir();
      if (await root.exists()) {
        await root.delete(recursive: true);
      }
    } catch (_) {}
  }
}
