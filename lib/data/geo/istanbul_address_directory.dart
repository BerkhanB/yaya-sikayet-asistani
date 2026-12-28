import 'dart:convert';

import 'package:flutter/services.dart';

import '../../core/geo/geo_utils.dart';
import '../../core/validators/turkish_validators.dart';
import '../../domain/models/address_alias.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/services/service_interfaces.dart';
import '../../portals/istanbul_portals.dart';

/// Offline Istanbul neighborhood and lazy-loaded per-district street directory
/// backed by bundled NVİ UAVT JSON assets (zero network calls, Web-safe).
class IstanbulAddressDirectory {
  static const String neighborhoodsAssetPath =
      'assets/geo/istanbul_neighborhoods.json';
  static const String streetsAssetDir = 'assets/geo/istanbul_streets';
  static const String knownNamesAssetPath = 'assets/geo/address_names.json';
  static const String mainRoadsAssetPath = 'assets/geo/istanbul_main_roads.json';

  final Map<String, List<String>> _neighborhoodsByDistrict = {};
  final Map<String, Map<String, List<String>>> _streetsByDistrict = {};
  bool _neighborhoodsLoaded = false;

  /// Short forms inside names, e.g. DR for DOKTOR; ASCII uppercase.
  Map<String, String> nameAbbreviations = const {};

  /// Differences between official lists that the app knows from the start.
  List<AddressAlias> knownNames = const [];

  /// District -> neighbourhood -> the UKOME main roads (ana arter) running
  /// through it; built by `scripts/build_main_roads.py`.
  Map<String, Map<String, List<String>>> _mainRoads = const {};

  static const String streetPointsAssetDir = 'assets/geo/istanbul_street_points';

  /// District slug -> neighbourhood -> its middle and where its streets lie on
  /// the map; built by `scripts/build_street_points.py`.
  final Map<String, Map<String, _AreaPlaces>> _placesByDistrict = {};

  bool get isLoaded => _neighborhoodsLoaded;

  /// Deterministic ASCII slug matching bundled `assets/geo/istanbul_streets/<slug>.json`.
  static String districtSlug(String district) {
    final folded = TurkishValidators.foldToAsciiUpper(district).toLowerCase();
    return folded.replaceAll(RegExp(r'[^a-z0-9]+'), '');
  }

  /// Turkish-insensitive search & prioritization over official options.
  /// Handles abbreviated street queries (e.g. `büyükdere cd` -> `BÜYÜKDERE CADDESİ`).
  static List<String> filterOptions(
    List<String> options,
    String query, {
    List<String> prioritize = const [],
    int limit = 120,
  }) {
    final qRaw = TurkishValidators.foldToAsciiUpper(query);
    final qExpanded = TurkishValidators.foldToAsciiUpper(
      GeoUtils.expandTurkishStreetAbbreviations(query),
    );
    final qTokens = qExpanded
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    bool matches(String item) {
      if (qRaw.isEmpty) return true;
      final f = TurkishValidators.foldToAsciiUpper(item);
      if (f.contains(qRaw) || f.contains(qExpanded)) return true;
      return qTokens.isNotEmpty && qTokens.every(f.contains);
    }

    final seen = <String>{};
    final priorityHits = <String>[];
    final prefixHits = <String>[];
    final otherHits = <String>[];

    for (final p in prioritize) {
      final clean = p.trim();
      if (clean.isEmpty || !matches(clean)) continue;
      final key = TurkishValidators.foldToAsciiUpper(clean);
      if (seen.add(key)) {
        priorityHits.add(clean);
      }
    }

    for (final opt in options) {
      final key = TurkishValidators.foldToAsciiUpper(opt);
      if (seen.contains(key) || !matches(opt)) continue;
      seen.add(key);
      if (qRaw.isNotEmpty && (key.startsWith(qRaw) || key.startsWith(qExpanded))) {
        prefixHits.add(opt);
      } else {
        otherHits.add(opt);
      }
    }

    final combined = <String>[
      ...priorityHits,
      ...prefixHits,
      ...otherHits,
    ];
    if (combined.length > limit) {
      return combined.sublist(0, limit);
    }
    return combined;
  }

  /// Loads the 39-district Istanbul neighborhood index once.
  Future<void> loadNeighborhoods() async {
    if (_neighborhoodsLoaded) return;
    final raw = await rootBundle.loadString(neighborhoodsAssetPath);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final districts = decoded['districts'] as Map<String, dynamic>? ?? const {};
    _neighborhoodsByDistrict.clear();
    for (final entry in districts.entries) {
      final key = TurkishValidators.foldToAsciiUpper(entry.key);
      _neighborhoodsByDistrict[key] =
          List<String>.unmodifiable(List<String>.from(entry.value as List));
    }
    _neighborhoodsLoaded = true;
  }

  Future<void> loadKnownNames() async {
    final decoded = jsonDecode(await rootBundle.loadString(knownNamesAssetPath))
        as Map<String, dynamic>;
    nameAbbreviations = Map<String, String>.from(decoded['abbreviations'] as Map);
    knownNames = [
      for (final entry in decoded['sameNames'] as List)
        AddressAlias.fromJson(entry as Map<String, dynamic>),
    ];
  }

  Future<void> loadMainRoads() async {
    final decoded = jsonDecode(await rootBundle.loadString(mainRoadsAssetPath))
        as Map<String, dynamic>;
    String fold(String name) => TurkishValidators.foldToAsciiUpper(name);
    _mainRoads = {
      for (final MapEntry(key: district, :value)
          in (decoded['districts'] as Map<String, dynamic>).entries)
        fold(district): {
          for (final MapEntry(key: neighborhood, value: roads)
              in (value as Map<String, dynamic>).entries)
            fold(neighborhood): List<String>.from(roads as List),
        },
    };
  }

  /// Whether the metropolitan municipality looks after this street. The
  /// neighbourhood decides as well: many streets share a name.
  bool isMainRoad({
    required String city,
    required String district,
    required String neighborhood,
    required String street,
  }) {
    if (TurkishValidators.foldToAsciiUpper(city) != 'ISTANBUL') return false;
    final inDistrict = _mainRoads[TurkishValidators.foldToAsciiUpper(district)];
    if (inDistrict == null) return false;
    final official = GeoUtils.matchOfficialNeighborhood(
      neighborhood,
      neighborhoodsForDistrict(district),
    );
    final roads =
        inDistrict[TurkishValidators.foldToAsciiUpper(official ?? neighborhood)] ??
            const <String>[];
    return roads.any((road) => GeoUtils.isSameStreet(road, street));
  }

  Future<Map<String, _AreaPlaces>> _placesOf(String district) async {
    final slug = districtSlug(district);
    if (slug.isEmpty) return const {};
    final cached = _placesByDistrict[slug];
    if (cached != null) return cached;
    try {
      // Kept once, as places, and not a second time as text.
      final raw = await rootBundle.loadString(
        '$streetPointsAssetDir/$slug.json',
        cache: false,
      );
      return _placesByDistrict[slug] = {
        for (final MapEntry(:key, :value)
            in (jsonDecode(raw) as Map<String, dynamic>).entries)
          key: _AreaPlaces.fromJson(value as Map<String, dynamic>),
      };
    } catch (_) {
      return const {};
    }
  }

  Future<_AreaPlaces?> _areaOf(String district, String neighborhood) async {
    final areas = await _placesOf(district);
    return areas[GeoUtils.matchOfficialNeighborhood(
      neighborhood,
      areas.keys.toList(),
    )];
  }

  ResolvedAddress _place(
    (double, double) at,
    String district,
    String neighborhood, [
    String street = '',
  ]) =>
      ResolvedAddress(
        latitude: at.$1,
        longitude: at.$2,
        city: 'İSTANBUL',
        district: district,
        neighborhood: neighborhood,
        street: street,
        displayAddress: [street, neighborhood, district]
            .where((part) => part.isNotEmpty)
            .join(', '),
        source: LocationSource.manual,
      );

  /// Where a street of an İstanbul neighbourhood lies, however the map spells
  /// it. Null when the map does not have it.
  Future<ResolvedAddress?> placeOfStreet({
    required String district,
    required String neighborhood,
    required String street,
  }) async {
    final streets = (await _areaOf(district, neighborhood))?.streets ??
        const <String, (double, double)>{};
    final type = GeoUtils.parseStreetCanonical(street).type;
    final same =
        streets.keys.where((s) => GeoUtils.isSameStreet(s, street)).toList();
    final exact = [
      for (final s in same)
        if (GeoUtils.parseStreetCanonical(s).type == type) s,
    ];
    // "Çınar" alone may be a street and an avenue.
    final match = exact.isNotEmpty ? exact : same;
    return match.length == 1
        ? _place(streets[match.single]!, district, neighborhood, match.single)
        : null;
  }

  Future<ResolvedAddress?> placeOfNeighborhood({
    required String district,
    required String neighborhood,
  }) async {
    final area = await _areaOf(district, neighborhood);
    return area == null ? null : _place(area.middle, district, neighborhood);
  }

  /// Streets whose name starts with [query], spaces aside; the ones with exactly
  /// that name come first. Without a [district], all of İstanbul.
  Future<List<ResolvedAddress>> searchStreets(
    String query, {
    String? district,
    int limit = 20,
  }) async {
    final wanted = GeoUtils.joinedStreetName(query);
    final type = GeoUtils.parseStreetCanonical(query).type;
    if (wanted.length < 3) return const [];
    final exact = <ResolvedAddress>[];
    final longer = <ResolvedAddress>[];
    for (final name in district == null ? kIstanbulDistricts : [district]) {
      for (final MapEntry(key: neighborhood, value: area)
          in (await _placesOf(name)).entries) {
        for (final MapEntry(key: street, value: at) in area.streets.entries) {
          final joined = GeoUtils.joinedStreetName(street);
          if (!joined.startsWith(wanted)) continue;
          final sameType =
              type == null || GeoUtils.parseStreetCanonical(street).type == type;
          if (sameType) {
            (joined == wanted ? exact : longer)
                .add(_place(at, name, neighborhood, street));
          }
        }
      }
    }
    return [...exact, ...longer].take(limit).toList();
  }

  /// Returns official neighborhoods for any Istanbul district (empty outside Istanbul).
  List<String> neighborhoodsForDistrict(String district) {
    final key = TurkishValidators.foldToAsciiUpper(district);
    if (key.isEmpty) return const [];
    return _neighborhoodsByDistrict[key] ?? const [];
  }

  /// Lazy-loads and caches street lists for a single Istanbul district.
  Future<Map<String, List<String>>> loadDistrictStreets(String district) async {
    final slug = districtSlug(district);
    if (slug.isEmpty) return const {};
    final cached = _streetsByDistrict[slug];
    if (cached != null) return cached;

    try {
      final raw = await rootBundle.loadString('$streetsAssetDir/$slug.json');
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final mapped = <String, List<String>>{};
      for (final entry in decoded.entries) {
        mapped[entry.key] =
            List<String>.unmodifiable(List<String>.from(entry.value as List));
      }
      _streetsByDistrict[slug] = mapped;
      return mapped;
    } catch (_) {
      return const {};
    }
  }

  /// Synchronously returns cached streets when the district JSON is already loaded.
  List<String> cachedStreetsFor({
    required String district,
    required String neighborhood,
  }) {
    final slug = districtSlug(district);
    final map = _streetsByDistrict[slug];
    if (map == null || map.isEmpty) return const [];
    return _lookupInDistrictMap(map, neighborhood);
  }

  /// Returns streets for [district] and [neighborhood].
  /// When [neighborhood] is empty, returns the deduplicated district-wide union.
  Future<List<String>> streetsFor({
    required String district,
    required String neighborhood,
  }) async {
    final map = await loadDistrictStreets(district);
    if (map.isEmpty) return const [];
    return _lookupInDistrictMap(map, neighborhood);
  }

  List<String> _lookupInDistrictMap(
    Map<String, List<String>> map,
    String neighborhood,
  ) {
    final trimmedMah = neighborhood.trim();
    if (trimmedMah.isEmpty) {
      final all = <String>{};
      for (final list in map.values) {
        all.addAll(list);
      }
      final sorted = all.toList()
        ..sort(
          (a, b) => TurkishValidators.foldToAsciiUpper(a)
              .compareTo(TurkishValidators.foldToAsciiUpper(b)),
        );
      return sorted;
    }

    final foldedMah = TurkishValidators.foldToAsciiUpper(trimmedMah);
    for (final entry in map.entries) {
      if (TurkishValidators.foldToAsciiUpper(entry.key) == foldedMah) {
        return entry.value;
      }
    }

    final matchedKey = GeoUtils.matchOfficialNeighborhood(
      trimmedMah,
      map.keys.toList(growable: false),
    );
    if (matchedKey != null) {
      return map[matchedKey] ?? const [];
    }
    return const [];
  }
}

class _AreaPlaces {
  final (double, double) middle;
  final Map<String, (double, double)> streets;

  const _AreaPlaces(this.middle, this.streets);

  /// Whole numbers of 1/100000 degree; streets count from the middle.
  factory _AreaPlaces.fromJson(Map<String, dynamic> json) {
    final [lat, lon] = List<int>.from(json['at'] as List);
    return _AreaPlaces((lat / 1e5, lon / 1e5), {
      for (final MapEntry(:key, :value)
          in (json['streets'] as Map<String, dynamic>).entries)
        key: (
          (lat + (value as List)[0] as int) / 1e5,
          (lon + value[1] as int) / 1e5,
        ),
    });
  }
}
