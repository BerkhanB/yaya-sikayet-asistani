/// Validates local file paths and incident IDs against traversal, scheme
/// spoofing, and sensitive sandbox path injection (e.g. via imported JSON).
class SafePathValidator {
  static final RegExp _safeIdRe = RegExp(r'^[a-zA-Z0-9_-]{1,64}$');
  static const Set<String> _allowedImageExts = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'heic',
    'heif',
  };

  static const List<String> _blockedPathSegments = [
    '/shared_prefs/',
    '\\shared_prefs\\',
    '/databases/',
    '\\databases\\',
    '/etc/',
    '/proc/',
    '/sys/',
    '/system/',
    '\\.ssh\\',
    '/.ssh/',
  ];

  static bool isSafeIncidentId(String? id) {
    if (id == null) return false;
    return _safeIdRe.hasMatch(id);
  }

  /// Returns true only for safe local image file paths (no `..`, no null bytes,
  /// no URI schemes, no sensitive system/prefs folders, allowed image extension).
  static bool isSafeImageFilePath(String? rawPath) {
    if (rawPath == null) return false;
    final path = rawPath.trim();
    if (path.isEmpty) return false;
    if (path.contains('\u0000')) return false;

    final lower = path.toLowerCase();
    // Reject URI schemes such as file://, http://, javascript:, content://
    if (RegExp(r'^[a-z][a-z0-9+\-.]*://').hasMatch(lower)) {
      return false;
    }

    // Reject any path traversal segment ("..")
    final segments = path.split(RegExp(r'[/\\]'));
    if (segments.any((s) => s == '..')) {
      return false;
    }

    for (final blocked in _blockedPathSegments) {
      if (lower.contains(blocked)) return false;
    }

    final fileName = segments.isNotEmpty ? segments.last : '';
    final dotIdx = fileName.lastIndexOf('.');
    if (dotIdx <= 0 || dotIdx == fileName.length - 1) return false;
    final ext = fileName.substring(dotIdx + 1).toLowerCase();
    return _allowedImageExts.contains(ext);
  }

  /// Link to a photo that stays in the Android gallery; only for showing it.
  static bool isGalleryLink(String path) =>
      RegExp(r'^content://[A-Za-z0-9._-]+/[^\s\u0000]+$').hasMatch(path) &&
      !path.contains('/../');

  /// What a history record may keep: a private copy or a gallery link.
  static List<String> filterStoredPhotos(Iterable<String> paths) => paths
      .where((p) => isSafeImageFilePath(p) || isGalleryLink(p))
      .toList(growable: false);

  static List<String> filterSafeImagePaths(Iterable<String> paths) {
    return paths.where(isSafeImageFilePath).toList(growable: false);
  }
}
