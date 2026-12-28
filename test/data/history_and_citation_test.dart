import 'package:flutter_test/flutter_test.dart';
import 'package:sikayet_uygulamasi/data/history/history_matcher.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';

void main() {
  final baseRecord = ComplaintRecord(
    id: 'r1',
    createdAt: DateTime(2026, 10, 14),
    portalId: 'besiktas_bel',
    trackingNumber: '45120',
    templateId: 'sidewalk_parking_vehicle',
    templateTitle: 'Kaldırım İşgali (Hatalı Park / Araç)',
    category: 'yaya_guvenligi',
    latitude: 41.0420,
    longitude: 29.0060,
    neighborhood: 'ABBASAĞA',
    street: 'BAĞDAT CADDESİ',
    plates: const ['34 ABC 123'],
    description: 'Önceki şikayet',
  );

  group('HistoryMatcher.findRelated', () {
    test('matches same canonical plate even from a far location', () {
      final draft = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        latitude: 41.0800,
        longitude: 29.0500,
        detectedPlates: const ['34abc123'],
      );
      final matches = HistoryMatcher.findRelated(
        draft: draft,
        templateCategory: 'yaya_guvenligi',
        history: [baseRecord],
      );
      expect(matches, hasLength(1));
      expect(matches.first.reason, MatchReason.samePlate);
    });

    test('matches within 75 m radius and excludes 222 m', () {
      // ~55.6 m north of baseRecord
      final nearDraft = ComplaintDraft(
        templateId: 'sidewalk_bollard_request',
        latitude: 41.0425,
        longitude: 29.0060,
      );
      final nearMatches = HistoryMatcher.findRelated(
        draft: nearDraft,
        templateCategory: 'yaya_guvenligi',
        history: [baseRecord],
      );
      expect(nearMatches, hasLength(1));
      // Changed by the user's decision: another topic nearby is offered, but
      // it is not the same problem.
      expect(nearMatches.first.reason, MatchReason.nearbyOtherTopic);
      expect(nearMatches.first.isSameProblem, isFalse);
      final sameTopic = HistoryMatcher.findRelated(
        draft: nearDraft.copyWith(templateId: 'sidewalk_parking_vehicle'),
        templateCategory: 'yaya_guvenligi',
        history: [baseRecord],
      );
      expect(sameTopic.single.reason, MatchReason.nearbySameTopic);
      expect(sameTopic.single.isSameProblem, isTrue);

      // ~222.4 m north of baseRecord
      final farDraft = ComplaintDraft(
        templateId: 'sidewalk_bollard_request',
        latitude: 41.0440,
        longitude: 29.0060,
      );
      final farMatches = HistoryMatcher.findRelated(
        draft: farDraft,
        templateCategory: 'yaya_guvenligi',
        history: [baseRecord],
      );
      expect(farMatches, isEmpty);
    });

    test('falls back to same neighborhood + street + template when no GPS', () {
      final noGpsDraft = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        neighborhood: 'abbasaga',
        street: 'Bagdat Cd',
      );
      final matches = HistoryMatcher.findRelated(
        draft: noGpsDraft,
        templateCategory: 'yaya_guvenligi',
        history: [baseRecord],
      );
      expect(matches, hasLength(1));
      expect(matches.first.reason, MatchReason.sameStreetSameTemplate);
    });
  });

  group('CitationFormatter.formatPriorCitations', () {
    test('returns empty string for 0 records', () {
      expect(CitationFormatter.formatPriorCitations(const []), isEmpty);
    });

    test('formats single record with portal name and without tracking number',
        () {
      expect(
        CitationFormatter.formatPriorCitations([baseRecord]),
        'Not: Bu konu/konum hakkında daha önce 14.10.2026 tarihinde (Beşiktaş Belediyesi Takip No: 45120) bildirim yapılmış olup sorun devam etmektedir.',
      );

      final noTrack = baseRecord.copyWith(trackingNumber: '');
      expect(
        CitationFormatter.formatPriorCitations([noTrack]),
        'Not: Bu konu/konum hakkında daha önce 14.10.2026 tarihinde bildirim yapılmış olup sorun devam etmektedir.',
      );
    });

    test('formats multiple records chronologically with total count', () {
      final second = ComplaintRecord(
        id: 'r2',
        createdAt: DateTime(2026, 11, 2),
        portalId: 'besiktas_bel',
        trackingNumber: '48902',
        templateId: 'sidewalk_parking_vehicle',
        templateTitle: 'Hatalı Park',
        category: 'yaya_guvenligi',
        description: 'İkinci',
      );
      expect(
        CitationFormatter.formatPriorCitations([second, baseRecord]),
        'Not: Bu konu/konum hakkında daha önce 14.10.2026 (Beşiktaş Belediyesi Takip No: 45120) ve 02.11.2026 (Beşiktaş Belediyesi Takip No: 48902) tarihlerinde toplam 2 kez daha bildirim yapılmış olup sorunun kalıcı olarak çözülmesini rica ederim.',
      );
    });
  });
}
