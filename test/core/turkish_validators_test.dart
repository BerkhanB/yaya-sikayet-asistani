import 'package:flutter_test/flutter_test.dart';
import 'package:sikayet_uygulamasi/core/validators/turkish_validators.dart';

void main() {
  group('TurkishValidators.isValidTcKimlik', () {
    // Derived from T.C. Kimlik checksum rules:
    // digits 1..9 = 1,0,0,0,0,0,0,0,1 -> oddSum=2, evenSum=0
    // d10 = ((2*7) - 0) % 10 = 4; d11 = (1+0+0+0+0+0+0+0+1+4) % 10 = 6 -> 10000000146
    test('accepts algorithmically valid synthetic TC', () {
      expect(TurkishValidators.isValidTcKimlik('10000000146'), isTrue);
    });

    test('rejects invalid checksum, leading zero, short or non-numeric', () {
      expect(TurkishValidators.isValidTcKimlik('10000000145'), isFalse);
      expect(TurkishValidators.isValidTcKimlik('10000000156'), isFalse);
      expect(TurkishValidators.isValidTcKimlik('01234567890'), isFalse);
      expect(TurkishValidators.isValidTcKimlik('11111111111'), isFalse);
      expect(TurkishValidators.isValidTcKimlik('12345'), isFalse);
      expect(TurkishValidators.isValidTcKimlik('1000000014a'), isFalse);
      expect(TurkishValidators.isValidTcKimlik(null), isFalse);
    });
  });

  group('TurkishValidators.normalizeTurkishPhone', () {
    test('normalizes common Turkish mobile formats to 10 digits', () {
      expect(
        TurkishValidators.normalizeTurkishPhone('0532 123 45 67'),
        '5321234567',
      );
      expect(
        TurkishValidators.normalizeTurkishPhone('+90 (532) 123-45-67'),
        '5321234567',
      );
      expect(
        TurkishValidators.normalizeTurkishPhone('00905321234567'),
        '5321234567',
      );
      expect(
        TurkishValidators.normalizeTurkishPhone('5321234567'),
        '5321234567',
      );
    });

    test('rejects landlines and malformed numbers', () {
      expect(TurkishValidators.normalizeTurkishPhone('0212 123 45 67'), isNull);
      expect(TurkishValidators.normalizeTurkishPhone('532123'), isNull);
      expect(TurkishValidators.normalizeTurkishPhone(''), isNull);
    });
  });

  group('TurkishValidators.extractTurkishPlates', () {
    test('extracts and deduplicates valid Turkish plates', () {
      const sample = 'Kaldırımda 34 abc 123 ve 34ABC123 ile 06 K 4567 var.';
      expect(
        TurkishValidators.extractTurkishPlates(sample),
        ['34 ABC 123', '06 K 4567'],
      );
    });

    test('rejects out-of-range province codes (00 and 82)', () {
      expect(
        TurkishValidators.extractTurkishPlates('00 AA 1234 ve 82 BB 123'),
        isEmpty,
      );
    });
  });

  group('TurkishValidators.extractTurkishPlatesFromOcr', () {
    test('handles glued TR/border prefixes', () {
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('TR34 KAE 566'),
        ['34 KAE 566'],
      );
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('IR34 KT 0834'),
        ['34 KT 0834'],
      );
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('|34 KSR 324'),
        ['34 KSR 324'],
      );
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('R34 KAE 566'),
        ['34 KAE 566'],
      );
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('134 KAE 566'),
        ['34 KAE 566'],
      );
    });

    test('repairs positional OCR confusions up to 2 substitutions', () {
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('34 KT O834'),
        ['34 KT 0834'],
      );
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('34 KSR 3Z4'),
        ['34 KSR 324'],
      );
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('34 K5R 324'),
        ['34 KSR 324'],
      );
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('34 KAE S66'),
        ['34 KAE 566'],
      );
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('TR34 KT 0B34'),
        ['34 KT 0834'],
      );
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('34 KT O83A'),
        ['34 KT 0834'],
      );
    });

    test('rejects false positives and invalid Turkish plates', () {
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('34 05 1234'),
        isEmpty,
      );
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('0532 123 45 67'),
        isEmpty,
      );
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('00 AA 1234'),
        isEmpty,
      );
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('82 BB 123'),
        isEmpty,
      );
      expect(
        TurkishValidators.extractTurkishPlatesFromOcr('34 QWX 123'),
        isEmpty,
      );
    });
  });
}
