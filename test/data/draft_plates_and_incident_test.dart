import 'package:flutter_test/flutter_test.dart';
import 'package:sikayet_uygulamasi/data/history/history_matcher.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_draft.dart';
import 'package:sikayet_uygulamasi/domain/models/complaint_record.dart';

void main() {
  group('ComplaintDraft photo-linked plate verification', () {
    test('OCR plates stay unverified until user confirms and delete with photo',
        () {
      var draft = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        photoPaths: const ['/tmp/p1.jpg', '/tmp/p2.jpg'],
      );

      draft = draft.addDetectedPlatesFromPhoto(
        const ['34 ABC 123'],
        '/tmp/p1.jpg',
      );
      draft = draft.addDetectedPlatesFromPhoto(
        const ['06 XYZ 456'],
        '/tmp/p2.jpg',
      );

      // Neither plate enters official detectedPlates before confirmation!
      expect(draft.detectedPlates, isEmpty);
      expect(draft.unverifiedPlates, hasLength(2));

      // User verifies plate from p1
      draft = draft.verifyPlate('34ABC123');
      expect(draft.detectedPlates, ['34 ABC 123']);

      // Removing p1 must also remove 34 ABC 123 while keeping p2's candidate
      draft = draft.removePhotoPath('/tmp/p1.jpg');
      expect(draft.photoPaths, ['/tmp/p2.jpg']);
      expect(draft.detectedPlates, isEmpty);
      expect(draft.unverifiedPlates.map((c) => c.plate), ['06 XYZ 456']);
    });
  });

  group('Incident + Multi-Portal Submission & HistoryMatcher rules', () {
    final openIncident = ComplaintRecord(
      id: 'inc_open',
      createdAt: DateTime(2026, 10, 14, 12, 0),
      templateId: 'sidewalk_parking_vehicle',
      templateTitle: 'Kaldırım İşgali (Hatalı Park / Araç)',
      category: 'yaya_guvenligi',
      latitude: 41.0420,
      longitude: 29.0060,
      neighborhood: 'ABBASAĞA',
      street: 'BARBAROS BULVARI',
      plates: const ['34 ABC 123'],
      description: 'Açık olay',
      submissions: [
        PortalSubmission(
          portalId: 'besiktas_bel',
          trackingNumber: '45120',
          status: ComplaintStatus.submitted,
          submittedAt: DateTime(2026, 10, 14, 12, 5),
        ),
        PortalSubmission(
          portalId: 'ihbar_112',
          trackingNumber: '112-900',
          status: ComplaintStatus.submitted,
          submittedAt: DateTime(2026, 10, 14, 12, 6),
        ),
      ],
    );

    final resolvedIncident = openIncident.copyWith(
      submissions: openIncident.submissions
          .map((s) => s.copyWith(status: ComplaintStatus.resolved))
          .toList(),
    );

    test('excludes resolved and draft incidents from citation matches', () {
      final draft = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        latitude: 41.0421,
        longitude: 29.0060,
        detectedPlates: const ['34 ABC 123'],
      );
      final matches = HistoryMatcher.findRelated(
        draft: draft,
        templateCategory: 'yaya_guvenligi',
        history: [resolvedIncident],
      );
      expect(matches, isEmpty);
    });

    test('does NOT fall back to street matching when GPS is available and far',
        () {
      // 500 m north on the exact same Barbaros Bulvarı!
      final farSameStreet = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        latitude: 41.0795,
        longitude: 29.0060,
        neighborhood: 'ABBASAĞA',
        street: 'BARBAROS BULVARI',
      );
      final matches = HistoryMatcher.findRelated(
        draft: farSameStreet,
        templateCategory: 'yaya_guvenligi',
        history: [openIncident],
      );
      expect(matches, isEmpty);
    });

    test('detects recent duplicate submission within 2-hour window', () {
      final draft = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        latitude: 41.0420,
        longitude: 29.0060,
      );
      final dup = HistoryMatcher.findRecentDuplicate(
        draft: draft,
        portalId: 'besiktas_bel',
        history: [openIncident],
        now: DateTime(2026, 10, 14, 13, 0),
      );
      expect(dup, isNotNull);
      expect(dup!.id, 'inc_open');

      final notDupLater = HistoryMatcher.findRecentDuplicate(
        draft: draft,
        portalId: 'besiktas_bel',
        history: [openIncident],
        now: DateTime(2026, 10, 14, 16, 0),
      );
      expect(notDupLater, isNull);
    });

    test('CitationFormatter includes portal names and counts 1 incident once',
        () {
      final text = CitationFormatter.formatPriorCitations([openIncident]);
      expect(text, contains('14.10.2026'));
      expect(text, contains('Beşiktaş Belediyesi Takip No: 45120'));
      expect(text, contains('112 İhbar Web Takip No: 112-900'));
    });

    test(
        'findRecentDuplicate ignores draft/resolved submissions and distant GPS on same street',
        () {
      final draftIncident = openIncident.copyWith(
        submissions: [
          PortalSubmission(
            portalId: 'besiktas_bel',
            status: ComplaintStatus.draft,
            submittedAt: DateTime(2026, 10, 14, 12, 5),
          ),
        ],
      );
      final draft = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        latitude: 41.0420,
        longitude: 29.0060,
        neighborhood: 'ABBASAĞA',
        street: 'BARBAROS BULVARI',
      );
      expect(
        HistoryMatcher.findRecentDuplicate(
          draft: draft,
          portalId: 'besiktas_bel',
          history: [draftIncident, resolvedIncident],
          now: DateTime(2026, 10, 14, 12, 30),
        ),
        isNull,
      );

      // 400m away on the exact same street -> NOT a duplicate!
      final farDraft = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        latitude: 41.0786,
        longitude: 29.0060,
        neighborhood: 'ABBASAĞA',
        street: 'BARBAROS BULVARI',
      );
      expect(
        HistoryMatcher.findRecentDuplicate(
          draft: farDraft,
          portalId: 'besiktas_bel',
          history: [openIncident],
          now: DateTime(2026, 10, 14, 12, 30),
        ),
        isNull,
      );
    });

    test('PortalSubmission round-trips per-portal submittedDescription', () {
      final rec = ComplaintRecord(
        id: 'inc_dual',
        createdAt: DateTime(2026, 10, 14, 12, 0),
        templateId: 'sidewalk_parking_vehicle',
        templateTitle: 'Hatalı Park',
        category: 'yaya_guvenligi',
        description: 'Genel belediye metni',
        submissions: [
          PortalSubmission(
            portalId: 'ihbar_112',
            submittedAt: DateTime(2026, 10, 14, 12, 1),
            submittedDescription: '112 acil kısa ihbar metni',
          ),
          PortalSubmission(
            portalId: 'besiktas_bel',
            submittedAt: DateTime(2026, 10, 14, 12, 2),
            submittedDescription: 'Belediye resmi dilekçe metni',
          ),
        ],
      );
      final decoded = ComplaintRecord.fromJson(rec.toJson());
      expect(
        decoded.submissionFor('ihbar_112')?.submittedDescription,
        '112 acil kısa ihbar metni',
      );
      expect(
        decoded.submissionFor('besiktas_bel')?.submittedDescription,
        'Belediye resmi dilekçe metni',
      );
    });

    test(
        'HistoryMatcher distinguishes different districts and different street types (Caddesi vs Sokak)',
        () {
      final sisliMerkezCad = ComplaintRecord(
        id: 'inc_sisli_cad',
        createdAt: DateTime(2026, 10, 14, 12, 0),
        templateId: 'sidewalk_parking_vehicle',
        templateTitle: 'Hatalı Park',
        category: 'yaya_guvenligi',
        district: 'ŞİŞLİ',
        neighborhood: 'MERKEZ',
        street: 'BÜYÜKDERE CADDESİ',
        description: 'Şişli Büyükdere Caddesi',
        submissions: [
          PortalSubmission(
            portalId: 'ihbar_112',
            status: ComplaintStatus.submitted,
            submittedAt: DateTime(2026, 10, 14, 12, 5),
          ),
        ],
      );

      // Different district, identical neighborhood & street -> MUST NOT match!
      final kagithaneSameStreet = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        district: 'KAĞITHANE',
        neighborhood: 'MERKEZ',
        street: 'BÜYÜKDERE CADDESİ',
      );
      expect(
        HistoryMatcher.findRelated(
          draft: kagithaneSameStreet,
          templateCategory: 'yaya_guvenligi',
          history: [sisliMerkezCad],
        ),
        isEmpty,
      );
      expect(
        HistoryMatcher.findRecentDuplicate(
          draft: kagithaneSameStreet,
          portalId: 'ihbar_112',
          history: [sisliMerkezCad],
          now: DateTime(2026, 10, 14, 12, 30),
        ),
        isNull,
      );

      // Same district & neighborhood, different street type (Sokak vs Caddesi) -> MUST NOT match!
      final sisliSokak = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        district: 'ŞİŞLİ',
        neighborhood: 'MERKEZ',
        street: 'BÜYÜKDERE SOKAK',
      );
      expect(
        HistoryMatcher.findRelated(
          draft: sisliSokak,
          templateCategory: 'yaya_guvenligi',
          history: [sisliMerkezCad],
        ),
        isEmpty,
      );
      expect(
        HistoryMatcher.findRecentDuplicate(
          draft: sisliSokak,
          portalId: 'ihbar_112',
          history: [sisliMerkezCad],
          now: DateTime(2026, 10, 14, 12, 30),
        ),
        isNull,
      );

      // Same district, neighborhood, and abbreviated matching street type (Cd == Caddesi) -> MUST match!
      final sisliCdAbbrev = ComplaintDraft(
        templateId: 'sidewalk_parking_vehicle',
        district: 'Şişli',
        neighborhood: 'Merkez',
        street: 'Büyükdere Cd',
      );
      expect(
        HistoryMatcher.findRelated(
          draft: sisliCdAbbrev,
          templateCategory: 'yaya_guvenligi',
          history: [sisliMerkezCad],
        ),
        hasLength(1),
      );
      expect(
        HistoryMatcher.findRecentDuplicate(
          draft: sisliCdAbbrev,
          portalId: 'ihbar_112',
          history: [sisliMerkezCad],
          now: DateTime(2026, 10, 14, 12, 30),
        )?.id,
        'inc_sisli_cad',
      );
    });
  });
}
