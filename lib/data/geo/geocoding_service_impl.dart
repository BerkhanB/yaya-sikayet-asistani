import 'dart:convert';
import 'dart:typed_data';

import 'package:exif/exif.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import '../../core/geo/geo_utils.dart';
import '../../core/validators/turkish_validators.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/services/service_interfaces.dart';

/// Zero-API-cost GPS + EXIF + Reverse Geocoding service.
/// Respects user's `allowExternalService` privacy preference.
class FreeGeocodingService implements GeocodingService {
  final http.Client _httpClient;

  FreeGeocodingService({http.Client? httpClient})
      : _httpClient = httpClient ?? http.Client();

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
  }) async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return null;

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }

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
  }) async {
    if (!allowExternalService) {
      return ResolvedAddress(
        latitude: latitude,
        longitude: longitude,
        source: source,
        takenAt: takenAt,
      );
    }

    // Never the phone's own address service: on most phones that is Google's.
    final raw = await _reverseGeocodeNominatim(latitude, longitude);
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

  Future<_AddressFields?> _reverseGeocodeNominatim(
    double latitude,
    double longitude,
  ) async {
    try {
      // Round to 5 decimal places (~1.1 m) instead of raw 6+ decimals.
      final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
        'format': 'jsonv2',
        'lat': latitude.toStringAsFixed(5),
        'lon': longitude.toStringAsFixed(5),
        'accept-language': 'tr',
        'addressdetails': '1',
      });
      final resp = await _httpClient.get(
        uri,
        headers: const {
          'User-Agent': 'SikayetUygulamasi/1.0 (civic pedestrian assistant)',
        },
      ).timeout(const Duration(seconds: 10));

      if (resp.statusCode != 200) return null;
      return _nominatimFields(jsonDecode(resp.body) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static _AddressFields _nominatimFields(Map<String, dynamic> data) {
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
    return _AddressFields(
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

/// Parts of an address as OpenStreetMap names them.
class _AddressFields {
  final String city;
  final String district;
  final String neighborhood;
  final String street;
  final String doorNo;
  final String displayAddress;

  const _AddressFields({
    this.city = '',
    this.district = '',
    this.neighborhood = '',
    this.street = '',
    this.doorNo = '',
    this.displayAddress = '',
  });
}
