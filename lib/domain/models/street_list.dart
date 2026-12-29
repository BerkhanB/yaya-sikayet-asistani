import '../../core/validators/turkish_validators.dart';

/// The streets an official form showed for one İstanbul neighbourhood while the
/// user filled it in. Kept on this phone only.
class StreetList {
  static const int maxStreets = 3000;

  final String district;
  final String neighborhood;
  final List<String> streets;

  /// False when the page showed only a part of its list, e.g. search results.
  final bool isWhole;
  final DateTime seenAt;

  const StreetList({
    required this.district,
    required this.neighborhood,
    required this.streets,
    this.isWhole = true,
    required this.seenAt,
  });

  /// What `assets/adapters/form_guide.js` read on the page. Null when it is not
  /// the list of a neighbourhood in [district], an İstanbul one.
  static StreetList? fromPage(
    Map<String, dynamic> message, {
    required String? district,
    required DateTime at,
  }) {
    final raw = message['streets'];
    final neighborhood = '${message['neighborhood'] ?? ''}'.trim();
    if (raw is! List ||
        district == null ||
        neighborhood.isEmpty ||
        neighborhood.length > 80) {
      return null;
    }
    final streets = {
      for (final street in raw.take(maxStreets))
        if (street is String &&
            street.length <= 120 &&
            RegExp('[A-Z0-9]').hasMatch(_fold(street)))
          street.trim(),
    };
    if (streets.isEmpty) return null;
    return StreetList(
      district: district,
      neighborhood: neighborhood,
      streets: streets.toList(),
      isWhole: message['isWhole'] == true,
      seenAt: at,
    );
  }

  static String _fold(String raw) => TurkishValidators.foldToAsciiUpper(raw);

  String get key => '${_fold(district)}|${_fold(neighborhood)}';

  bool get isValid =>
      district.isNotEmpty && neighborhood.isNotEmpty && streets.isNotEmpty;

  /// This list under the app's own name for the neighbourhood, together with
  /// what is already known when the page showed only a part.
  StreetList joined(StreetList? known, {required String neighborhood}) =>
      StreetList(
        district: district,
        neighborhood: neighborhood,
        streets: isWhole || known == null
            ? streets
            : {...known.streets, ...streets}.take(maxStreets).toList(),
        seenAt: seenAt,
      );

  Map<String, dynamic> toJson() => {
        'district': district,
        'neighborhood': neighborhood,
        'streets': streets,
        'seenAt': seenAt.toIso8601String(),
      };

  factory StreetList.fromJson(Map<String, dynamic> json) => StreetList(
        district: (json['district'] ?? '') as String,
        neighborhood: (json['neighborhood'] ?? '') as String,
        streets: List<String>.from((json['streets'] ?? const []) as List),
        seenAt: DateTime.tryParse((json['seenAt'] ?? '') as String) ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}
