import 'dart:convert';
import 'dart:typed_data';

import 'package:exif/exif.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import '../../core/geo/geo_utils.dart';
import '../../core/validators/turkish_validators.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/services/service_interfaces.dart';
import 'address_fields.dart';
import 'phone_address_factory.dart';

/// Zero-API-cost GPS + EXIF + Reverse Geocoding service.
/// Respects user's `allowExternalService` privacy preference.
class FreeGeocodingService implements GeocodingService {
  final http.Client _httpClient;

  final PhoneAddressLookup _askPhone;

  FreeGeocodingService({
    http.Client? httpClient,
    this._askPhone = lookUpOnPhone,
  }) : _httpClient = httpClient ?? http.Client();

  @override
  Future<ExifPhotoInfo> readPhotoExif(Uint8List imageBytes) async {
    try {
      final tags = await readExifFromBytes(imageBytes);
      if (tags.isEmpty) return const ExifPhotoInfo();

      final latTag = tags['GPS GPSLatitude'];
      final latRef = tags['GPS GPSLatitudeRef']?.printable.trim().toUpperCase();
      final lonTag = tags['GPS GPSLongitude'];
      final lonRef =
          tags['GPS GPSLongitudeRef']?.printable.trim().toUpperCase();

      double? lat;
      double? lon;
      if (latTag != null && lonTag != null) {
        lat = _ratiosToDecimal(latTag.values.toList());
        lon = _ratiosToDecimal(lonTag.values.toList());
        if (lat != null && latRef == 'S') lat = -lat;
        if (lon != null && lonRef == 'W') lon = -lon;
      }

      DateTime? takenAt;
      final dtStr = tags['EXIF DateTimeOriginal']?.printable ??
          tags['Image DateTime']?.printable;
      if (dtStr != null) {
        takenAt = _parseExifDateTime(dtStr);
      }

      if (!GeoUtils.isRealPosition(lat, lon)) lat = lon = null;
      return ExifPhotoInfo(latitude: lat, longitude: lon, takenAt: takenAt);
    } catch (_) {
      return const ExifPhotoInfo();
    }
  }

  double? _ratiosToDecimal(List<dynamic> values) {
    if (values.length < 3) return null;
    double toDouble(dynamic v) {
      if (v is Ratio) {
        return v.denominator == 0 ? 0.0 : v.numerator / v.denominator;
      }
      if (v is num) return v.toDouble();
      return double.tryParse(v.toString()) ?? 0.0;
    }

    final deg = toDouble(values[0]);
    final min = toDouble(values[1]);
    final sec = toDouble(values[2]);
    return deg + (min / 60.0) + (sec / 3600.0);
  }

  DateTime? _parseExifDateTime(String raw) {
    final m = RegExp(r'(\d{4}):(\d{2}):(\d{2})\s+(\d{2}):(\d{2}):(\d{2})')
        .firstMatch(raw);
    if (m == null) return null;
    return DateTime.tryParse(
      '${m.group(1)}-${m.group(2)}-${m.group(3)}T${m.group(4)}:${m.group(5)}:${m.group(6)}',
    );
  }

  @override
  Future<ResolvedAddress?> resolveCurrentLocation(
    List<String> officialNeighborhoods, {
    bool allowExternalService = false,
    bool usePhoneService = false,
  }) async {
    // First the permission, so that the user is asked as soon as it is needed.
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    if (!await Geolocator.isLocationServiceEnabled()) return null;

    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 12),
      ),
    );

    return reverseGeocode(
      pos.latitude,
      pos.longitude,
      officialNeighborhoods,
      source: LocationSource.gps,
      allowExternalService: allowExternalService,
      usePhoneService: usePhoneService,
    );
  }

  @override
  Future<ResolvedAddress?> reverseGeocode(
    double latitude,
    double longitude,
    List<String> officialNeighborhoods, {
    LocationSource source = LocationSource.gps,
    DateTime? takenAt,
    bool allowExternalService = false,
    bool usePhoneService = false,
  }) async {
    if (!allowExternalService) {
      return ResolvedAddress(
        latitude: latitude,
        longitude: longitude,
        source: source,
        takenAt: takenAt,
      );
    }

    final raw = await _lookUp(latitude, longitude, usePhoneService);
    if (raw == null) {
      return ResolvedAddress(
        latitude: latitude,
        longitude: longitude,
        source: source,
        takenAt: takenAt,
      );
    }

    final city = raw.city.trim().isEmpty
        ? ''
        : TurkishValidators.toTurkishUpper(raw.city.trim());
    final district = raw.district.trim().isEmpty
        ? ''
        : TurkishValidators.toTurkishUpper(raw.district.trim());

    final isBesiktas =
        TurkishValidators.foldToAsciiUpper(district) == 'BESIKTAS';
    final matchedMahalle = isBesiktas
        ? (GeoUtils.matchOfficialNeighborhood(
              raw.neighborhood,
              officialNeighborhoods,
            ) ??
            GeoUtils.matchOfficialNeighborhood(
              raw.displayAddress,
              officialNeighborhoods,
            ) ??
            TurkishValidators.toTurkishUpper(raw.neighborhood.trim()))
        : TurkishValidators.toTurkishUpper(raw.neighborhood.trim());

    final expandedStreet =
        GeoUtils.expandTurkishStreetAbbreviations(raw.street);

    return ResolvedAddress(
      latitude: latitude,
      longitude: longitude,
      city: city,
      district: district,
      neighborhood: matchedMahalle,
      street: expandedStreet,
      doorNo: raw.doorNo.trim(),
      displayAddress: raw.displayAddress.trim(),
      source: source,
      takenAt: takenAt,
    );
  }

  /// The phone's service first, since OpenStreetMap lacks most door numbers in
  /// Türkiye; OpenStreetMap is only asked for what is still missing.
  Future<AddressFields?> _lookUp(
    double latitude,
    double longitude,
    bool usePhoneService,
  ) async {
    // ~1.1 m; no service needs the point more exactly.
    double rounded(double degrees) => double.parse(degrees.toStringAsFixed(5));
    final phone = usePhoneService
        ? await _askPhone(rounded(latitude), rounded(longitude))
        : null;
    if (phone != null &&
        [phone.city, phone.district, phone.neighborhood, phone.street]
            .every((part) => part.isNotEmpty)) {
      return phone;
    }
    final map = await _reverseGeocodeNominatim(latitude, longitude);
    if (phone == null || map == null) return map ?? phone;
    String either(String first, String second) =>
        first.isNotEmpty ? first : second;
    final street = either(phone.street, map.street);
    return AddressFields(
      city: either(phone.city, map.city),
      district: either(phone.district, map.district),
      neighborhood: either(phone.neighborhood, map.neighborhood),
      street: street,
      // A number is worthless in another street.
      doorNo: either(
        phone.doorNo,
        GeoUtils.isSameStreet(map.street, street) ? map.doorNo : '',
      ),
      displayAddress: either(map.displayAddress, phone.displayAddress),
    );
  }

  Future<AddressFields?> _reverseGeocodeNominatim(
    double latitude,
    double longitude,
  ) async {
    // Round to 5 decimal places (~1.1 m) instead of raw 6+ decimals.
    final data = await _askNominatim('/reverse', {
      'lat': latitude.toStringAsFixed(5),
      'lon': longitude.toStringAsFixed(5),
    });
    return data is Map<String, dynamic> ? _nominatimFields(data) : null;
  }

  @override
  Future<List<ResolvedAddress>> searchPlaces(String query) async {
    if (query.trim().isEmpty) return const [];
    final data = await _askNominatim('/search', {
      'q': query.trim(),
      'countrycodes': 'tr',
      'limit': '5',
    });
    if (data is! List) return const [];
    final places = <ResolvedAddress>[];
    for (final item in data.whereType<Map<String, dynamic>>()) {
      final latitude = double.tryParse('${item['lat']}');
      final longitude = double.tryParse('${item['lon']}');
      if (latitude == null || longitude == null) continue;
      places.add(
        ResolvedAddress(
          latitude: latitude,
          longitude: longitude,
          displayAddress: (item['display_name'] ?? '').toString(),
          source: LocationSource.manual,
        ),
      );
    }
    return places;
  }

  final Map<Uri, Object?> _answers = {};
  DateTime _nextRequestAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// OpenStreetMap's rules: at most one request a second, never the same
  /// question twice and only for something the user has just done.
  Future<Object?> _askNominatim(String path, Map<String, String> query) async {
    final uri = Uri.https('nominatim.openstreetmap.org', path, {
      'format': 'jsonv2',
      ...query,
      'accept-language': 'tr',
      'addressdetails': '1',
    });
    if (_answers.containsKey(uri)) return _answers[uri];
    final now = DateTime.now();
    final startAt = _nextRequestAt.isAfter(now) ? _nextRequestAt : now;
    _nextRequestAt = startAt.add(const Duration(seconds: 1));
    if (startAt.isAfter(now)) await Future<void>.delayed(startAt.difference(now));
    try {
      final resp = await _httpClient.get(
        uri,
        headers: const {
          'User-Agent': 'SikayetUygulamasi/1.0 (civic pedestrian assistant)',
        },
      ).timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return null;
      return _answers[uri] = jsonDecode(resp.body) as Object?;
    } catch (_) {
      return null;
    }
  }

  static AddressFields _nominatimFields(Map<String, dynamic> data) {
    final addr = (data['address'] as Map<String, dynamic>?) ?? const {};
    String first(List<String> keys) {
      for (final key in keys) {
        final value = addr[key];
        if (value != null) return value.toString();
      }
      return '';
    }

    // Which name stands where differs by place: Kadıköy is a "city" and
    // Beyoğlu a "town" of İstanbul, and the official neighbourhood ("...
    // Mahallesi") can be in any of four fields.
    final city = first(['province', 'city', 'state']);
    final areas = [
      for (final key in ['suburb', 'neighbourhood', 'quarter', 'city_district'])
        if (addr[key] != null) addr[key].toString(),
    ];
    bool isNeighborhood(String name) => name.endsWith('Mahallesi');
    return AddressFields(
      city: city,
      district: [
        for (final key in [
          'town',
          'city',
          'county',
          'municipality',
          'city_district',
        ])
          if (addr[key] != null) addr[key].toString(),
      ].firstWhere(
        (name) => name != city && !isNeighborhood(name),
        orElse: () => '',
      ),
      neighborhood: areas.firstWhere(
        isNeighborhood,
        orElse: () => areas.firstOrNull ?? '',
      ),
      street: first(['road', 'pedestrian', 'footway']),
      doorNo: first(['house_number']),
      displayAddress: (data['display_name'] ?? '').toString(),
    );
  }
}
