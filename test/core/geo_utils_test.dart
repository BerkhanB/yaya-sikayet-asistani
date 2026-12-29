import 'package:flutter_test/flutter_test.dart';
import 'package:sikayet_uygulamasi/core/geo/geo_utils.dart';

void main() {
  group('GeoUtils.haversineDistanceMeters', () {
    test('returns 0 for identical coordinates', () {
      expect(
        GeoUtils.haversineDistanceMeters(41.0422, 29.0067, 41.0422, 29.0067),
        closeTo(0.0, 0.001),
      );
    });

    // 1 degree latitude = pi/180 * 6,371,000 ≈ 111,194.9 m
    test('computes short Beşiktaş distances accurately', () {
      final d55 = GeoUtils.haversineDistanceMeters(
        41.0420,
        29.0060,
        41.0425,
        29.0060,
      );
      expect(d55, closeTo(55.6, 0.5));

      final d222 = GeoUtils.haversineDistanceMeters(
        41.0420,
        29.0060,
        41.0440,
        29.0060,
      );
      expect(d222, closeTo(222.4, 1.0));
    });
  });

  group('GeoUtils.matchOfficialNeighborhood', () {
    const official = [
      'ABBASAĞA',
      'CİHANNÜMA',
      'NİSBETİYE',
      'VİŞNEZADE',
      'SİNANPAŞA',
    ];

    test('a neighbourhood called "Yeni" is not taken for a longer name', () {
      const listed = ['BAHÇEKÖY YENİ MAHALLE', 'YENİKÖY', 'YENİ MAHALLE'];
      for (final name in ['Yeni', 'Yeni Mah.', 'Yeni Mahalle Mahallesi']) {
        expect(
          GeoUtils.matchOfficialNeighborhood(name, listed),
          'YENİ MAHALLE',
          reason: name,
        );
      }
      expect(
        GeoUtils.matchOfficialNeighborhood('Bahçeköy Yeni Mahallesi', listed),
        'BAHÇEKÖY YENİ MAHALLE',
      );
    });

    test('a hat on a letter makes no other name', () {
      expect(
        GeoUtils.matchOfficialNeighborhood('Kâzım Mah.', ['KAZIM', 'KAZIMİYE']),
        'KAZIM',
      );
      expect(GeoUtils.isSameStreet('Rûmî Sk.', 'RUMİ SOKAK'), isTrue);
    });

    test('matches Turkish suffixes and ASCII-folded spellings', () {
      expect(
        GeoUtils.matchOfficialNeighborhood('Abbasağa Mahallesi', official),
        'ABBASAĞA',
      );
      expect(
        GeoUtils.matchOfficialNeighborhood('cihannuma mh.', official),
        'CİHANNÜMA',
      );
      expect(
        GeoUtils.matchOfficialNeighborhood('Nisbetiye Mah', official),
        'NİSBETİYE',
      );
      expect(
        GeoUtils.matchOfficialNeighborhood('Vişnezade', official),
        'VİŞNEZADE',
      );
    });
  });

  group('GeoUtils Turkish street abbreviation & robust matching', () {
    test('expands common Turkish street abbreviations', () {
      expect(
        GeoUtils.expandTurkishStreetAbbreviations('büyükdere cd'),
        'BÜYÜKDERE CADDESİ',
      );
      expect(
        GeoUtils.expandTurkishStreetAbbreviations('barbaros blv.'),
        'BARBAROS BULVARI',
      );
      expect(
        GeoUtils.expandTurkishStreetAbbreviations('zafer sk'),
        'ZAFER SOKAK',
      );
    });

    test('matches büyükdere cd to BÜYÜKDERE CADDESİ even with BÜYÜKDERE SOKAK present',
        () {
      const options = [
        'BÜYÜKDERE SOKAK',
        'BÜYÜKDERE CADDESİ',
        'BAĞDAT CADDESİ',
      ];
      final res = GeoUtils.matchOfficialStreet('büyükdere cd', options);
      expect(res.isAmbiguous, isFalse);
      expect(res.matched, 'BÜYÜKDERE CADDESİ');
    });

    test('the last type word is the type, the ones before it are the name', () {
      // Kept in step with test/adapters/js_adapters_test.mjs.
      expect(
        GeoUtils.parseStreetCanonical('Çınar Meydanı Sk'),
        (core: 'CINAR MEYDANI', type: 'SOKAK'),
      );
      expect(
        GeoUtils.parseStreetCanonical('Haraççı Yolu Çıkmazı'),
        (core: 'HARACCI YOLU', type: 'CIKMAZI'),
      );
      expect(
        GeoUtils.parseStreetCanonical('Meydan'),
        (core: 'MEYDANI', type: null),
      );
    });

    test('finds an official name that is written as one word', () {
      final res = GeoUtils.matchOfficialStreet(
        'Çınar Meydanı Sk',
        const ['ÇINARMEYDANI SOKAK', 'BÜYÜKDERE CADDESİ'],
      );
      expect(res.matched, 'ÇINARMEYDANI SOKAK');
    });

    test('one other letter is almost the same, but not in short names', () {
      bool almost(String a, String b) => GeoUtils.isAlmostSameStreet(a, b);
      expect(almost('Nisbetiye Cd', 'NİSPETİYE CADDESİ'), isTrue);
      expect(almost('Nisbetiye Cd', 'NİSBETİYE CADDESİ'), isFalse);
      expect(almost('Nisbetiye Cd', 'NİSPETİYE SOKAK'), isFalse);
      expect(almost('Gül Sokak', 'GÖL SOKAK'), isFalse);
      expect(almost('Örnekler 12 Sokak', 'ÖRNEKLER 13 SOKAK'), isFalse);
    });

    test('16/1 and 161 are two streets', () {
      final res = GeoUtils.matchOfficialStreet('161 Sokak', const [
        '16/1 SOKAK',
        '161 SOKAK',
      ]);
      expect(res.matched, '161 SOKAK');
    });

    test('flags ambiguity instead of picking first option when street type omitted',
        () {
      const options = ['BÜYÜKDERE SOKAK', 'BÜYÜKDERE CADDESİ'];
      final res = GeoUtils.matchOfficialStreet('büyükdere', options);
      expect(res.isAmbiguous, isTrue);
      expect(res.matched, isNull);
      expect(res.candidates, hasLength(2));
    });
  });
}
