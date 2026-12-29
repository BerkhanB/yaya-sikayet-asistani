/// Pure Turkish validation, normalization, and license plate extraction helpers.
class TurkishValidators {
  static const List<String> turkishMonths = [
    'Ocak',
    'Şubat',
    'Mart',
    'Nisan',
    'Mayıs',
    'Haziran',
    'Temmuz',
    'Ağustos',
    'Eylül',
    'Ekim',
    'Kasım',
    'Aralık',
  ];

  /// Validates an 11-digit Turkish Republic Identity Number (T.C. Kimlik No).
  static bool isValidTcKimlik(String? tc) {
    if (tc == null) return false;
    final clean = tc.trim();
    if (clean.length != 11 || !RegExp(r'^\d{11}$').hasMatch(clean)) {
      return false;
    }
    if (clean[0] == '0') return false;

    final digits = clean.split('').map(int.parse).toList(growable: false);
    final sumOdd = digits[0] + digits[2] + digits[4] + digits[6] + digits[8];
    final sumEven = digits[1] + digits[3] + digits[5] + digits[7];

    var check10 = ((sumOdd * 7) - sumEven) % 10;
    if (check10 < 0) check10 += 10;
    if (digits[9] != check10) return false;

    var sumFirst10 = 0;
    for (var i = 0; i < 10; i++) {
      sumFirst10 += digits[i];
    }
    return digits[10] == (sumFirst10 % 10);
  }

  /// Normalizes a Turkish mobile phone number to 10 digits (`5XXXXXXXXX`).
  /// Returns null if invalid.
  static String? normalizeTurkishPhone(String? raw) {
    if (raw == null) return null;
    var clean = raw.replaceAll(RegExp(r'\D'), '');
    if (clean.startsWith('0090')) {
      clean = clean.substring(4);
    } else if (clean.startsWith('90') && clean.length == 12) {
      clean = clean.substring(2);
    } else if (clean.startsWith('0') && clean.length == 11) {
      clean = clean.substring(1);
    }
    if (clean.length == 10 && clean.startsWith('5')) {
      return clean;
    }
    return null;
  }

  /// Uppercase conversion respecting Turkish i/İ and ı/I rules.
  static String toTurkishUpper(String input) {
    return input
        .replaceAll('i', 'İ')
        .replaceAll('ı', 'I')
        .replaceAll('ş', 'Ş')
        .replaceAll('ğ', 'Ğ')
        .replaceAll('ü', 'Ü')
        .replaceAll('ö', 'Ö')
        .replaceAll('ç', 'Ç')
        .toUpperCase();
  }

  /// Lowercase conversion respecting Turkish İ/i and I/ı rules.
  static String toTurkishLower(String input) {
    return input
        .replaceAll('İ', 'i')
        .replaceAll('I', 'ı')
        .replaceAll('Ş', 'ş')
        .replaceAll('Ğ', 'ğ')
        .replaceAll('Ü', 'ü')
        .replaceAll('Ö', 'ö')
        .replaceAll('Ç', 'ç')
        .toLowerCase();
  }

  /// Folds Turkish diacritics to uppercase ASCII for fuzzy search & matching.
  static String foldToAsciiUpper(String input) {
    return toTurkishUpper(input)
        .replaceAll('İ', 'I')
        .replaceAll('Ş', 'S')
        .replaceAll('Ğ', 'G')
        .replaceAll('Ü', 'U')
        .replaceAll('Ö', 'O')
        .replaceAll('Ç', 'C')
        .replaceAll('Â', 'A')
        .replaceAll('Î', 'I')
        .replaceAll('Û', 'U')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Validates a basic email format (`local@domain.tld`).
  static bool isValidEmail(String? raw) {
    if (raw == null) return false;
    final clean = raw.trim();
    if (clean.isEmpty) return false;
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$').hasMatch(clean);
  }

  /// Normalizes a 9-character Turkish new ID card serial number (`A12B34567`).
  static String normalizeTurkishIdSerial(String? raw) {
    if (raw == null) return '';
    return foldToAsciiUpper(raw).replaceAll(RegExp(r'[^A-Z0-9]'), '');
  }

  /// Validates a Turkish new ID card serial number: 9 ASCII alphanumeric chars
  /// containing both letters and digits (e.g. `A12B34567`).
  static bool isValidTurkishIdSerial(String? raw) {
    final norm = normalizeTurkishIdSerial(raw);
    if (norm.length != 9) return false;
    if (!RegExp(r'^[A-Z0-9]{9}$').hasMatch(norm)) return false;
    return RegExp(r'[A-Z]').hasMatch(norm) && RegExp(r'\d').hasMatch(norm);
  }

  static final RegExp _plateRegex = RegExp(
    r'\b(0[1-9]|[1-7][0-9]|8[01])[\s\-]*([A-Z]{1,3})[\s\-]*(\d{2,5})\b',
  );

  /// Canonical compact plate form (`34ABC123`) for deduplication and matching.
  static String canonicalPlate(String plate) {
    return foldToAsciiUpper(plate).replaceAll(RegExp(r'[^A-Z0-9]'), '');
  }

  /// Formats a valid Turkish plate per Karayolları Trafik Yönetmeliği:
  /// - 1 letter  -> 4 or 5 digits (e.g. `34 A 1234`, `34 A 12345`)
  /// - 2 letters -> 3 or 4 digits (e.g. `34 AB 123`, `34 AB 1234`)
  /// - 3 letters -> 2 or 3 digits (e.g. `34 ABC 12`, `34 ABC 123`)
  /// Returns null if invalid.
  static String? formatTurkishPlate(String raw) {
    final folded = foldToAsciiUpper(raw).replaceAll(RegExp(r'[^A-Z0-9\s\-]'), ' ');
    final m = _plateRegex.firstMatch(folded);
    if (m == null) return null;
    // Reject trailing garbage outside the plate pattern (e.g. "34 ABC 123 XYZ").
    if (m.group(0)!.trim() != folded.trim()) return null;
    final city = m.group(1)!;
    final letters = m.group(2)!;
    final numbers = m.group(3)!;
    if (letters.length == 1 && (numbers.length < 4 || numbers.length > 5)) {
      return null;
    }
    if (letters.length == 2 && (numbers.length < 3 || numbers.length > 4)) {
      return null;
    }
    if (letters.length == 3 && (numbers.length < 2 || numbers.length > 3)) {
      return null;
    }
    return '$city $letters $numbers';
  }

  /// Returns true if [raw] looks like a plausible foreign/special plate that
  /// should still require explicit user confirmation before being added.
  static bool isPlausibleForeignOrSpecialPlate(String raw) {
    final compact = canonicalPlate(raw);
    if (compact.length < 4 || compact.length > 12) return false;
    return RegExp(r'[A-Z]').hasMatch(compact) &&
        RegExp(r'\d').hasMatch(compact);
  }

  static final RegExp _ocrPlateRegex = RegExp(
    r'(?:^|[\s\-])(?:(?:TR|IR|FR|[TRI1])[\s\-]*)?([0-9OQDILZSGB]{2})[\s\-]*([A-Z0125684]{1,3})[\s\-]*([0-9OQDILZSGBAT]{2,5})(?=$|[\s\-])',
  );

  static const Map<String, String> _ocrCityDigitMap = {
    'O': '0',
    'Q': '0',
    'D': '0',
    'I': '1',
    'L': '1',
    'Z': '2',
    'S': '5',
    'G': '6',
    'B': '8',
  };

  static const Map<String, String> _ocrLetterMap = {
    '0': 'O',
    '1': 'I',
    '2': 'Z',
    '5': 'S',
    '6': 'G',
    '8': 'B',
    '4': 'A',
  };

  static const Map<String, String> _ocrSuffixDigitMap = {
    'O': '0',
    'Q': '0',
    'D': '0',
    'I': '1',
    'L': '1',
    'Z': '2',
    'S': '5',
    'G': '6',
    'B': '8',
    'A': '4',
    'T': '7',
  };

  static (String, int) _mapChars(String raw, Map<String, String> table) {
    final buf = StringBuffer();
    var subs = 0;
    for (var i = 0; i < raw.length; i++) {
      final ch = raw[i];
      final mapped = table[ch];
      if (mapped != null) {
        buf.write(mapped);
        subs++;
      } else {
        buf.write(ch);
      }
    }
    return (buf.toString(), subs);
  }

  /// Extracts unique, formatted Turkish plates from noisy OCR output.
  /// Handles glued EU/TR blue-band prefixes (e.g. `TR34`, `IR34`, `|34`, `134`)
  /// and up to 2 positional OCR character confusions (e.g. `O<->0`, `S<->5`,
  /// `Z<->2`, `B<->8`, `A<->4`, `T<->7`), while rejecting pure numbers and
  /// non-Turkish letter sets (`Q`, `W`, `X`).
  static List<String> extractTurkishPlatesFromOcr(String rawText) {
    if (rawText.trim().isEmpty) return const [];

    final seen = <String>{};
    final results = <String>[];

    // 1. Keep exact strict matches first (excluding non-Turkish letters Q/W/X).
    for (final p in extractTurkishPlates(rawText)) {
      if (RegExp(r'[QWX]').hasMatch(p)) continue;
      final key = canonicalPlate(p);
      if (seen.add(key)) {
        results.add(p);
      }
    }

    // 2. Normalized OCR scan for glued TR/border prefixes and positional repairs.
    final cleaned = foldToAsciiUpper(rawText)
        .replaceAll(RegExp(r'[^A-Z0-9\s\-\.\|:/\[\]\(\)]'), ' ')
        .replaceAll(RegExp(r'[\.\|:/\[\]\(\)]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return results;

    for (final m in _ocrPlateRegex.allMatches(cleaned)) {
      final rawCity = m.group(1)!;
      final rawLetters = m.group(2)!;
      final rawDigits = m.group(3)!;

      // Require at least one genuine ASCII letter before substitution so pure
      // numeric strings (phone numbers, dates) cannot turn into plates.
      if (!RegExp(r'[A-Z]').hasMatch(rawLetters)) continue;

      final (city, citySubs) = _mapChars(rawCity, _ocrCityDigitMap);
      final (letters, letterSubs) = _mapChars(rawLetters, _ocrLetterMap);
      final (digits, digitSubs) = _mapChars(rawDigits, _ocrSuffixDigitMap);

      if (citySubs + letterSubs + digitSubs > 2) continue;
      if (RegExp(r'[QWX]').hasMatch(letters)) continue;

      final formatted = formatTurkishPlate('$city $letters $digits');
      if (formatted != null) {
        final key = canonicalPlate(formatted);
        if (seen.add(key)) {
          results.add(formatted);
        }
      }
    }

    return results;
  }

  /// Extracts unique, formatted Turkish license plates from raw OCR or free text.
  static List<String> extractTurkishPlates(String rawText) {
    if (rawText.trim().isEmpty) return const [];
    final folded = foldToAsciiUpper(rawText)
        .replaceAll(RegExp(r'[^A-Z0-9\s\-\n]'), ' ');

    final seen = <String>{};
    final results = <String>[];

    // Check full text + line-by-line (also joining accidental single spaces)
    for (final m in _plateRegex.allMatches(folded)) {
      final candidate = '${m.group(1)} ${m.group(2)} ${m.group(3)}';
      final formatted = formatTurkishPlate(candidate);
      if (formatted != null) {
        final key = canonicalPlate(formatted);
        if (seen.add(key)) {
          results.add(formatted);
        }
      }
    }
    return results;
  }
}
