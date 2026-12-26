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
