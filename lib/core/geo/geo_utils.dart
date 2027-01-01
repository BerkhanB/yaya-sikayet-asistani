import 'dart:math' as math;

import '../validators/turkish_validators.dart';

class StreetMatchResult {
  final String? matched;
  final bool isAmbiguous;
  final List<String> candidates;

  const StreetMatchResult({
    this.matched,
    this.isAmbiguous = false,
    this.candidates = const [],
  });
}

/// Pure geographic distance, Turkish neighborhood, and Turkish street abbreviation helpers.
class GeoUtils {
  static const double _earthRadiusMeters = 6371000.0;

  static const Map<String, String> _streetTypeAliases = {
    'CD': 'CADDESI',
    'CAD': 'CADDESI',
    'CADDE': 'CADDESI',
    'CADDESI': 'CADDESI',
    'SK': 'SOKAK',
    'SOK': 'SOKAK',
    'SOKAK': 'SOKAK',
    'SOKAGI': 'SOKAK',
    'BLV': 'BULVARI',
    'BUL': 'BULVARI',
    'BULVAR': 'BULVARI',
    'BULVARI': 'BULVARI',
    'MEY': 'MEYDANI',
    'MEYDAN': 'MEYDANI',
    'MEYDANI': 'MEYDANI',
    'CKM': 'CIKMAZI',
    'CIKM': 'CIKMAZI',
    'CIKMAZ': 'CIKMAZI',
    'CIKMAZI': 'CIKMAZI',
    'YOL': 'YOLU',
    'YOLU': 'YOLU',
    'GEC': 'GECIDI',
    'GECIT': 'GECIDI',
    'GECIDI': 'GECIDI',
    'YKS': 'YOKUSU',
    'YOKUS': 'YOKUSU',
    'YOKUSU': 'YOKUSU',
  };

  /// False without a position, and for 0, 0: Android blanks out the position in
  /// photos it hands to apps.
  static bool isRealPosition(double? latitude, double? longitude) =>
      latitude != null &&
      longitude != null &&
      (latitude != 0 || longitude != 0);

  /// Calculates great-circle distance in meters using the Haversine formula.
  static double haversineDistanceMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    final dLat = _degToRad(lat2 - lat1);
    final dLon = _degToRad(lon2 - lon1);
    final rLat1 = _degToRad(lat1);
    final rLat2 = _degToRad(lat2);

    final sinHalfLat = math.sin(dLat / 2);
    final sinHalfLon = math.sin(dLon / 2);
    final a = (sinHalfLat * sinHalfLat) +
        math.cos(rLat1) * math.cos(rLat2) * (sinHalfLon * sinHalfLon);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return _earthRadiusMeters * c;
  }

  static double _degToRad(double deg) => deg * (math.pi / 180.0);

  /// Formats a neighborhood name for official prose without duplicating
  /// `"Mahallesi"` (e.g. `CAFERAĞA MAHALLESİ` -> `CAFERAĞA MAHALLESİ`).
  static String formatNeighborhoodDisplay(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return '';
    final folded = TurkishValidators.foldToAsciiUpper(clean);
    if (RegExp(r'\b(MAHALLESI|MAHALLE|MAH|MH)\.?$').hasMatch(folded)) {
      return clean;
    }
    return '$clean Mahallesi';
  }

  /// Expands common Turkish street abbreviations (`büyükdere cd` -> `BÜYÜKDERE CADDESİ`).
  static String expandTurkishStreetAbbreviations(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final tokens = trimmed
        .replaceAll(RegExp(r'[.,/]+'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return '';

    const displayExpansion = {
      'CD': 'CADDESİ',
      'CAD': 'CADDESİ',
      'CADDE': 'CADDESİ',
      'CADDESI': 'CADDESİ',
      'SK': 'SOKAK',
      'SOK': 'SOKAK',
      'SOKAK': 'SOKAK',
      'SOKAGI': 'SOKAĞI',
      'BLV': 'BULVARI',
      'BUL': 'BULVARI',
      'BULVAR': 'BULVARI',
      'BULVARI': 'BULVARI',
      'MEY': 'MEYDANI',
      'MEYDAN': 'MEYDANI',
      'MEYDANI': 'MEYDANI',
      'CKM': 'ÇIKMAZI',
      'CIKM': 'ÇIKMAZI',
      'CIKMAZ': 'ÇIKMAZI',
      'CIKMAZI': 'ÇIKMAZI',
      'YKS': 'YOKUŞU',
      'YOKUS': 'YOKUŞU',
      'YOKUSU': 'YOKUŞU',
    };

    final expanded = tokens.map((tok) {
      final fold = TurkishValidators.foldToAsciiUpper(tok);
      return displayExpansion[fold] ?? TurkishValidators.toTurkishUpper(tok);
    }).toList();
    return expanded.join(' ');
  }

  /// Name and type of a street. The last type word is the type: "Çınar Meydanı
  /// Sokak" is a street called "Çınar Meydanı", not a square called "Çınar".
  /// S-31 cross-runtime note: mirrors `parseStreetCanonical` in
  /// `assets/adapters/form_guide.js` (verified in parallel by
  /// `test/core/geo_utils_test.dart` and `test/adapters/js_adapters_test.mjs`).
  static ({String core, String? type}) parseStreetCanonical(String raw) {
    final tokens = TurkishValidators.foldToAsciiUpper(raw)
        .replaceAll(RegExp(r'[^A-Z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final typeAt = tokens.lastIndexWhere(_streetTypeAliases.containsKey);
    // A name is never empty: "Meydan" alone is a name.
    final type = typeAt > 0 ? _streetTypeAliases[tokens[typeAt]] : null;
    return (
      core: [
        for (final (i, t) in tokens.indexed)
          if (type == null || i != typeAt) _streetTypeAliases[t] ?? t,
      ].join(' '),
      type: type,
    );
  }

  /// Without spaces; two numbers stay apart: "16/1" and "161" are two streets.
  static String _joinLetters(String core) => core
      .replaceAllMapped(RegExp(r'(\d) (?=\d)'), (m) => '${m[1]}/')
      .replaceAll(' ', '');

  /// Name of a street without its type and spaces, for comparing spellings.
  static String joinedStreetName(String raw) =>
      _joinLetters(parseStreetCanonical(raw).core);

  /// Two spellings of one street. A name without a type ("Barbaros") fits every
  /// type.
  static bool isSameStreet(String a, String b) {
    final x = parseStreetCanonical(a);
    final y = parseStreetCanonical(b);
    return x.core.isNotEmpty &&
        _joinLetters(x.core) == _joinLetters(y.core) &&
        (x.type == null || y.type == null || x.type == y.type);
  }

  /// One letter differs: "Nisbetiye" and "Nispetiye". Never for short names or
  /// numbers, where one letter makes another street.
  static bool isAlmostSameStreet(String a, String b) {
    final x = joinedStreetName(a);
    final y = joinedStreetName(b);
    return x.length > 6 &&
        !RegExp(r'\d').hasMatch('$x$y') &&
        parseStreetCanonical(a).type == parseStreetCanonical(b).type &&
        _levenshtein(x, y) == 1;
  }

  /// Matches a user/GPS street string (e.g. `büyükdere cd`) against official portal
  /// street options without silently picking an ambiguous first row.
  static StreetMatchResult matchOfficialStreet(
    String rawQuery,
    List<String> officialOptions,
  ) {
    final q = parseStreetCanonical(rawQuery);
    if (q.core.isEmpty || officialOptions.isEmpty) {
      return const StreetMatchResult();
    }

    final scored = <(String option, int score)>[];
    for (final opt in officialOptions) {
      final o = parseStreetCanonical(opt);
      if (o.core.isEmpty) continue;

      var score = 0;
      // The official lists write some names as one word: "ÇINARMEYDANI SOKAK".
      if (_joinLetters(o.core) == _joinLetters(q.core)) {
        if (q.type != null && o.type == q.type) {
          score = 100;
        } else if (q.type == null) {
          score = 80;
        } else {
          // Same core name, different street type (e.g. asked CADDE, option is SOKAK)
          score = 40;
        }
      } else if (o.core.contains(q.core) || q.core.contains(o.core)) {
        if (q.type != null && o.type == q.type) {
          score = 70;
        } else if (q.type == null) {
          score = 55;
        }
      } else if (_levenshtein(o.core, q.core) <= 1 && q.core.length >= 5) {
        score = (q.type == null || o.type == q.type) ? 65 : 35;
      }

      if (score >= 55) {
        scored.add((opt, score));
      }
    }

    if (scored.isEmpty) return const StreetMatchResult();
    scored.sort((a, b) => b.$2.compareTo(a.$2));

    final topScore = scored.first.$2;
    final tied = scored.where((e) => e.$2 == topScore).map((e) => e.$1).toList();
    if (tied.length > 1) {
      return StreetMatchResult(isAmbiguous: true, candidates: tied);
    }
    return StreetMatchResult(
      matched: scored.first.$1,
      candidates: scored.map((e) => e.$1).toList(),
    );
  }

  /// Cleans common Turkish neighborhood suffixes (`Mahallesi`, `Mah.`, `Mh.`)
  /// and matches against an official list (e.g., Beşiktaş's 23 neighborhoods).
  static String? matchOfficialNeighborhood(
    String? rawNeighborhood,
    List<String> officialList,
  ) {
    if (rawNeighborhood == null || rawNeighborhood.trim().isEmpty) return null;

    // Both sides alike: the list writes "YENİ MAHALLE", others only "Yeni".
    String clean(String name) => TurkishValidators.foldToAsciiUpper(name)
        .replaceAll(RegExp(r'\b(MAHALLESI|MAHALLE|MAH\.?|MH\.?)\b'), '')
        .replaceAll(RegExp(r'[^A-Z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final cleaned = clean(rawNeighborhood);

    if (cleaned.isEmpty) return null;

    for (final official in officialList) {
      if (clean(official) == cleaned) {
        return official;
      }
    }

    for (final official in officialList) {
      final offFold = clean(official);
      if (cleaned.contains(offFold) || offFold.contains(cleaned)) {
        return official;
      }
    }

    String? bestMatch;
    var bestDistance = 3;
    for (final official in officialList) {
      final offFold = clean(official);
      final dist = _levenshtein(cleaned, offFold);
      if (dist < bestDistance) {
        bestDistance = dist;
        bestMatch = official;
      }
    }
    return bestMatch;
  }

  static int _levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;

    final prev = List<int>.generate(b.length + 1, (i) => i);
    final curr = List<int>.filled(b.length + 1, 0);

    for (var i = 1; i <= a.length; i++) {
      curr[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        curr[j] = math.min(
          math.min(curr[j - 1] + 1, prev[j] + 1),
          prev[j - 1] + cost,
        );
      }
      for (var j = 0; j <= b.length; j++) {
        prev[j] = curr[j];
      }
    }
    return prev[b.length];
  }
}
