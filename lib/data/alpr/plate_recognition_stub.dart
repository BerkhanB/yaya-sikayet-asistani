import '../../domain/services/service_interfaces.dart';

class PlatformPlateRecognitionService implements PlateRecognitionService {
  @override
  bool get isSupported => false;

  @override
  Future<List<String>> recognizePlatesFromPath(String imagePath) async =>
      const [];

  @override
  Future<List<DetectedPlateBox>> recognizePlateBoxesFromPath(
    String imagePath,
  ) async =>
      const [];
}
