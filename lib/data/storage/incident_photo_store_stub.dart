/// Web stub: browser files are ephemeral; no private app directory exists.
class PlatformIncidentPhotoStore {
  Future<List<String>> persistPhotos({
    required String incidentId,
    required List<String> sourcePaths,
  }) async =>
      const [];

  Future<void> deleteIncidentPhotos(String incidentId) async {}

  Future<void> clearAll() async {}

  Future<void> clearTemporaryPhotos() async {}
}
