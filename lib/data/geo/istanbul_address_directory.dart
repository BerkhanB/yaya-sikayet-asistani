import 'dart:convert';

import 'package:flutter/services.dart';

import '../../core/geo/geo_utils.dart';
import '../../core/validators/turkish_validators.dart';
import '../../domain/models/address_alias.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/street_list.dart';
import '../../domain/services/service_interfaces.dart';
import '../../portals/istanbul_portals.dart';

/// Neighbourhoods and streets of İstanbul, without any network call: from
/// OpenStreetMap, from municipalities with open data, from the turkey-geo-api
/// project, and from the official forms the user has filled in on this phone.
/// Every address field also takes a name that is not listed.
class IstanbulAddressDirectory {
  static const String neighborhoodsAssetPath =
      'assets/geo/istanbul_neighborhoods.json';

  /// The lists of the municipalities stay apart from the OpenStreetMap files,
  /// because their licences differ.
  static const String municipalStreetsAssetDir = 'assets/geo/municipal_streets';
  static const List<String> municipalDistricts = ['KADIKÖY', 'KÜÇÜKÇEKMECE'];
  static const String knownNamesAssetPath = 'assets/geo/address_names.json';
  static const String mainRoadsAssetPath = 'assets/geo/istanbul_main_roads.json';

  final Map<String, List<String>> _neighborhoodsByDistrict = {};
  final Map<String, Map<String, List<String>>> _streetsByDistrict = {};
  bool _neighborhoodsLoaded = false;

  /// The fullest list, from turkey-geo-api (MIT). Kept apart from the others,
  /// so that it can be renewed or removed on its own.
  static const String streetNamesAssetDir = 'assets/geo/street_names';

  /// Streets that official forms have shown on this phone.
  List<StreetList> learned = const [];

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

  /// Deterministic ASCII slug matching bundled `assets/geo/istanbul_street_points/<slug>.json`.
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
    final match = exact.isNotEmpty
        ? exact
        : same.isNotEmpty
            ? same
            : streets.keys
                .where((s) => GeoUtils.isAlmostSameStreet(s, street))
                .toList();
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

  Iterable<StreetList> _learnedIn(String district) {
    final slug = districtSlug(district);
    return learned.where((list) => districtSlug(list.district) == slug);
  }

  /// The neighbourhoods of an İstanbul district; empty outside İstanbul.
  List<String> neighborhoodsForDistrict(String district) {
    final key = TurkishValidators.foldToAsciiUpper(district);
    if (key.isEmpty) return const [];
    final listed = _neighborhoodsByDistrict[key] ?? const <String>[];
    final known = listed.map(TurkishValidators.foldToAsciiUpper).toSet();
    return [
      ...listed,
      for (final list in _learnedIn(district))
        if (known.add(TurkishValidators.foldToAsciiUpper(list.neighborhood)))
          list.neighborhood,
    ];
  }

  /// The app's own streets of a district, by neighbourhood; read once.
  Future<Map<String, List<String>>> loadDistrictStreets(String district) async {
    final slug = districtSlug(district);
    if (slug.isEmpty) return const {};
    final cached = _streetsByDistrict[slug];
    if (cached != null) return cached;
    final places = await _placesOf(district);
    if (places.isEmpty) return const {};
    final streets = {
      for (final MapEntry(:key, :value) in places.entries)
        key: value.streets.keys.toList(),
    };
    final names = jsonDecode(
      await rootBundle.loadString('$streetNamesAssetDir/$slug.json'),
    ) as Map<String, dynamic>;
    for (final MapEntry(key: neighborhood, value: all) in names.entries) {
      // Complete, and spelled as the official forms spell it.
      streets[neighborhood] = List<String>.from(all as List);
    }
    if (municipalDistricts.any((d) => districtSlug(d) == slug)) {
      final decoded = jsonDecode(
        await rootBundle.loadString('$municipalStreetsAssetDir/$slug.json'),
      ) as Map<String, dynamic>;
      for (final MapEntry(key: neighborhood, value: more)
          in (decoded['neighborhoods'] as Map<String, dynamic>).entries) {
        (streets[neighborhood] ??= []).addAll(List<String>.from(more as List));
      }
    }
    streets.updateAll((_, names) => _joinStreets(const [], names));
    return _streetsByDistrict[slug] = streets;
  }

  /// Both lists in order, each street once and as [first] writes it.
  static List<String> _joinStreets(List<String> first, List<String> second) {
    String keyOf(String street) =>
        '${GeoUtils.joinedStreetName(street)}|${GeoUtils.parseStreetCanonical(street).type}';
    final known = first.map(keyOf).toSet();
    return _sorted([...first, ...second.where((s) => known.add(keyOf(s)))]);
  }

  static List<String> _sorted(Iterable<String> names) => names.toList()
    ..sort(
      (a, b) => TurkishValidators.foldToAsciiUpper(a)
          .compareTo(TurkishValidators.foldToAsciiUpper(b)),
    );

  /// Returns streets for [district] and [neighborhood].
  /// When [neighborhood] is empty, returns the deduplicated district-wide union.
  Future<List<String>> streetsFor({
    required String district,
    required String neighborhood,
  }) async {
    final map = {...await loadDistrictStreets(district)};
    for (final list in _learnedIn(district)) {
      // The form's own spelling is the one it will accept.
      map[list.neighborhood] =
          _joinStreets(list.streets, map[list.neighborhood] ?? const []);
    }
    return _lookupInDistrictMap(map, neighborhood);
  }

  List<String> _lookupInDistrictMap(
    Map<String, List<String>> map,
    String neighborhood,
  ) {
    final trimmedMah = neighborhood.trim();
    if (trimmedMah.isEmpty) {
      return _sorted({for (final list in map.values) ...list});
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
