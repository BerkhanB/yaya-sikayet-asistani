import '../../domain/services/service_interfaces.dart';

class PlatformShareIntakeService implements ShareIntakeService {
  @override
  bool get isSupported => false;

  @override
  Future<List<String>> getInitialSharedPhotoPaths() async => const [];

  @override
  Stream<List<String>> get sharedPhotoPathsStream => const Stream.empty();

  @override
  void dispose() {}
}
