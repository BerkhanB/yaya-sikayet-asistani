import '../../core/geo/geo_utils.dart';
import '../../core/validators/turkish_validators.dart';
import 'complaint_draft.dart';

enum AddressLevel { city, district, neighborhood, street }

/// Two ways of writing one place, e.g. "ÇINAR MEYDANI SOKAK" and the official
/// "ÇINARMEYDANI SOKAK". The app's own list (`assets/geo/address_names.json`)
/// and the names approved on this phone have the same form.
class AddressAlias {
  final AddressLevel level;

  /// The area the name belongs to; empty from [level] on down.
  final String city;
  final String district;
  final String neighborhood;

  final String name;
  final String official;

  /// Null for a name from the app's own list.
  final DateTime? approvedAt;

  const AddressAlias({
    required this.level,
    this.city = '',
    this.district = '',
    this.neighborhood = '',
    required this.name,
    required this.official,
    this.approvedAt,
  });

  /// What the user approved on an official page for this complaint. Null when
  /// the page speaks of another address than the complaint has.
  static AddressAlias? approvedFor(
    ComplaintDraft draft, {
    required String level,
    required String name,
    required String official,
    required DateTime at,
  }) {
    final place = AddressLevel.values.asNameMap()[level];
    if (place == null || official.trim().isEmpty || official.length > 120) {
      return null;
    }
    final own = switch (place) {
      AddressLevel.city => draft.city,
      AddressLevel.district => draft.district,
      AddressLevel.neighborhood => draft.neighborhood,
      AddressLevel.street => draft.street,
    };
    if (own.trim().isEmpty || _fold(own) != _fold(name)) return null;
    return AddressAlias(
      level: place,
      city: place.index > AddressLevel.city.index ? draft.city.trim() : '',
      district:
          place.index > AddressLevel.district.index ? draft.district.trim() : '',
      neighborhood: place == AddressLevel.street ? draft.neighborhood.trim() : '',
      name: name.trim(),
      official: official.trim(),
      approvedAt: at,
    );
  }

  static String _fold(String raw) => TurkishValidators.foldToAsciiUpper(
        GeoUtils.expandTurkishStreetAbbreviations(raw),
      );

  /// Sites may write one place differently, so every official name counts.
  String get key => [level.name, city, district, neighborhood, name, official]
      .map(TurkishValidators.foldToAsciiUpper)
      .join('|');

  bool get isValid => name.trim().isNotEmpty && official.trim().isNotEmpty;

  /// Two streets of the same name in other areas are other streets.
  bool belongsTo(ComplaintDraft draft) {
    bool same(String area, String own) =>
        area.isEmpty || _fold(area) == _fold(own);
    return same(city, draft.city) &&
        same(district, draft.district) &&
        same(neighborhood, draft.neighborhood);
  }

  String get area =>
      [neighborhood, district, city].where((a) => a.isNotEmpty).join(', ');

  Map<String, dynamic> toJson() => {
        'level': level.name,
        'city': city,
        'district': district,
        'neighborhood': neighborhood,
        'name': name,
        'official': official,
        if (approvedAt case final at?) 'approvedAt': at.toIso8601String(),
      };

  factory AddressAlias.fromJson(Map<String, dynamic> json) => AddressAlias(
        level: AddressLevel.values.byName(json['level'] as String),
        city: (json['city'] ?? '') as String,
        district: (json['district'] ?? '') as String,
        neighborhood: (json['neighborhood'] ?? '') as String,
        name: (json['name'] ?? '') as String,
        official: (json['official'] ?? '') as String,
        approvedAt: DateTime.tryParse((json['approvedAt'] ?? '') as String),
      );
}
