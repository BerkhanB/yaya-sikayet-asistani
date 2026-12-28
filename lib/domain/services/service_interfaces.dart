import 'dart:typed_data';

import '../models/complaint_draft.dart';
import '../models/complaint_record.dart';
import '../models/complaint_template.dart';
import '../models/user_profile.dart';

class ResolvedAddress {
  final double latitude;
  final double longitude;
  final String city;
  final String district;
  final String neighborhood;
  final String street;
  final String doorNo;
  final String displayAddress;
  final LocationSource source;
  final DateTime? takenAt;

  const ResolvedAddress({
    required this.latitude,
    required this.longitude,
    this.city = '',
    this.district = '',
    this.neighborhood = '',
    this.street = '',
    this.doorNo = '',
    this.displayAddress = '',
    this.source = LocationSource.gps,
    this.takenAt,
  });
}

class ExifPhotoInfo {
  final double? latitude;
  final double? longitude;
  final DateTime? takenAt;

  const ExifPhotoInfo({this.latitude, this.longitude, this.takenAt});

  bool get hasCoordinates => latitude != null && longitude != null;
}

/// OCR-detected Turkish license plate together with its pixel bounding box and
/// source image dimensions, used for largest-first vehicle highlight & zoom UI.
class DetectedPlateBox {
  final String plate;
  final double left;
  final double top;
  final double width;
  final double height;
  final double imageWidth;
  final double imageHeight;

  const DetectedPlateBox({
    required this.plate,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.imageWidth,
    required this.imageHeight,
  });

  double get area => width * height;
}

/// Pluggable template recommendation interface.
/// Phase 1: KeywordTemplateMatcher. Phase 3: on-device small model.
abstract class TemplateMatcherService {
  Future<List<TemplateMatch>> rankTemplates(
    String freeText,
    List<ComplaintTemplate> templates, {
    bool hasPlate = false,
  });
}

/// Pluggable AI text enhancement / handoff interface.
/// Phase 1: PassthroughEnhancer (disabled). Phase 3: ChatGPT/Claude/Gemini handoff.
abstract class TextEnhancerService {
  bool get isEnabled;
  String get providerName;

  Future<String> enhance({
    required ComplaintTemplate template,
    required ComplaintDraft draft,
    required String baseText,
  });
}

/// On-device Turkish license plate OCR abstraction (open-source models on mobile, stub on Web).
abstract class PlateRecognitionService {
  bool get isSupported;

  Future<List<String>> recognizePlatesFromPath(String imagePath);

  /// Returns detected plates with bounding boxes sorted from LARGEST area to SMALLEST.
  Future<List<DetectedPlateBox>> recognizePlateBoxesFromPath(String imagePath);
}

/// Free GPS + EXIF + reverse geocoding service. Asks nobody outside the app
/// unless [allowExternalService]; then the phone's own address service (often
/// Google's) if [usePhoneService], and OpenStreetMap.
abstract class GeocodingService {
  Future<ExifPhotoInfo> readPhotoExif(Uint8List imageBytes);
  Future<ResolvedAddress?> resolveCurrentLocation(
    List<String> officialNeighborhoods, {
    bool allowExternalService = false,
    bool usePhoneService = false,
  });
  Future<ResolvedAddress?> reverseGeocode(
    double latitude,
    double longitude,
    List<String> officialNeighborhoods, {
    LocationSource source = LocationSource.gps,
    DateTime? takenAt,
    bool allowExternalService = false,
    bool usePhoneService = false,
  });

  /// Places matching a text the user submitted, best first. Uses an external
  /// service, so call it only when the user allowed that.
  Future<List<ResolvedAddress>> searchPlaces(String query);
}

/// Local-only encrypted profile storage.
abstract class ProfileRepository {
  Future<UserProfile> load();
  Future<void> save(UserProfile profile);
  Future<void> clear();
}

/// Local-only encrypted incident/history storage.
abstract class HistoryRepository {
  Future<List<ComplaintRecord>> loadAll();
  Future<void> add(ComplaintRecord record);
  Future<void> update(ComplaintRecord record);
  Future<void> delete(String id);
  Future<void> clearAll();
  Future<String> exportJson();
  Future<int> importJson(String rawJson);
}

/// Native "Share Photo -> App" receiver (Android/iOS; no-op on Web).
abstract class ShareIntakeService {
  bool get isSupported;
  Future<List<String>> getInitialSharedPhotoPaths();
  Stream<List<String>> get sharedPhotoPathsStream;
  void dispose();
}
