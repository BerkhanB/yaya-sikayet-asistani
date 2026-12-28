import '../../core/geo/geo_utils.dart';
import '../../core/validators/turkish_validators.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_record.dart';
import '../../portals/portal_registry.dart';

enum MatchReason {
  samePlate,
  nearbySameTopic,
  sameStreetSameTemplate,

  /// Another kind of problem at the same place.
  nearbyOtherTopic,
}

class PriorComplaintMatch {
  final ComplaintRecord record;
  final MatchReason reason;
  final double? distanceMeters;

  const PriorComplaintMatch({
    required this.record,
    required this.reason,
    this.distanceMeters,
  });

  /// The earlier complaint was about this very problem, so the text may say
  /// that it goes on. Any other one is only mentioned when the user wants it.
  bool get isSameProblem => reason != MatchReason.nearbyOtherTopic;

  String get reasonLabel {
    switch (reason) {
      case MatchReason.samePlate:
        return 'Aynı plaka';
      case MatchReason.nearbySameTopic:
        final m = distanceMeters?.round();
        return m == null ? 'Yakın konum' : 'Yakın konum (${m}m)';
      case MatchReason.sameStreetSameTemplate:
        return 'Aynı mahalle/sokak';
      case MatchReason.nearbyOtherTopic:
        return 'Yakında, başka konu (${distanceMeters!.round()}m)';
    }
  }
}

/// Finds related historical incidents so the user can cite them in one tap,
/// and checks for recent duplicate submissions to the same portal.
class HistoryMatcher {
  static const double defaultRadiusMeters = 75.0;

  /// Compares city, district, neighborhood, AND canonical street core + type
  /// (so e.g. Şişli Merkez != Kağıthane Merkez, and Büyükdere Caddesi != Büyükdere Sokak).
  static bool _sameDistrictAndStreet(
    ComplaintDraft draft,
    ComplaintRecord rec,
  ) {
    final draftCity = TurkishValidators.foldToAsciiUpper(draft.city);
    final recCity = TurkishValidators.foldToAsciiUpper(rec.city);
    if (draftCity.isNotEmpty && recCity.isNotEmpty && draftCity != recCity) {
      return false;
    }

    final draftDist = TurkishValidators.foldToAsciiUpper(draft.district);
    final recDist = TurkishValidators.foldToAsciiUpper(rec.district);
    if (draftDist != recDist) return false;

    final draftMah = TurkishValidators.foldToAsciiUpper(draft.neighborhood);
    final recMah = TurkishValidators.foldToAsciiUpper(rec.neighborhood);
    if (draftMah.isEmpty || draftMah != recMah) return false;

    final draftStreet = GeoUtils.parseStreetCanonical(draft.street);
    final recStreet = GeoUtils.parseStreetCanonical(rec.street);
    if (draftStreet.core.isEmpty || draftStreet.core != recStreet.core) {
      return false;
    }
    return draftStreet.type == recStreet.type;
  }

  static List<PriorComplaintMatch> findRelated({
    required ComplaintDraft draft,
    required String templateCategory,
    required List<ComplaintRecord> history,
    double radiusMeters = defaultRadiusMeters,
  }) {
    final draftPlates = draft.detectedPlates
        .map(TurkishValidators.canonicalPlate)
        .where((p) => p.isNotEmpty)
        .toSet();

    final hasDraftGps = draft.latitude != null && draft.longitude != null;

    final results = <PriorComplaintMatch>[];

    for (final rec in history) {
      // Only cite active open submitted incidents (exclude drafts and resolved ones).
      if (!rec.isActiveForCitation) continue;

      // 1. Same verified license plate (highest priority, distance-independent)
      if (draftPlates.isNotEmpty && rec.plates.isNotEmpty) {
        final recPlates = rec.plates
            .map(TurkishValidators.canonicalPlate)
            .where((p) => p.isNotEmpty)
            .toSet();
        if (draftPlates.intersection(recPlates).isNotEmpty) {
          results.add(
            PriorComplaintMatch(record: rec, reason: MatchReason.samePlate),
          );
          continue;
        }
      }

      final sameTopic = rec.templateId == draft.templateId;

      // 2. Nearby coordinates (<= 75 m) + same template, or at least category
      if ((sameTopic || rec.category == templateCategory) &&
          hasDraftGps &&
          rec.latitude != null &&
          rec.longitude != null) {
        final dist = GeoUtils.haversineDistanceMeters(
          draft.latitude!,
          draft.longitude!,
          rec.latitude!,
          rec.longitude!,
        );
        if (dist <= radiusMeters) {
          results.add(
            PriorComplaintMatch(
              record: rec,
              reason: sameTopic
                  ? MatchReason.nearbySameTopic
                  : MatchReason.nearbyOtherTopic,
              distanceMeters: dist,
            ),
          );
        }
        // When both draft and record have GPS, NEVER fall back to street matching
        // (avoids matching two points 500 m apart on the same long avenue).
        continue;
      }

      // 3. Fallback ONLY when GPS is unavailable on either side: same district + neighborhood + street (core & type) + template
      if (!hasDraftGps &&
          sameTopic &&
          _sameDistrictAndStreet(draft, rec)) {
        results.add(
          PriorComplaintMatch(
            record: rec,
            reason: MatchReason.sameStreetSameTemplate,
          ),
        );
      }
    }

    results.sort((a, b) {
      if (a.reason == MatchReason.samePlate &&
          b.reason != MatchReason.samePlate) {
        return -1;
      }
      if (b.reason == MatchReason.samePlate &&
          a.reason != MatchReason.samePlate) {
        return 1;
      }
      return b.record.createdAt.compareTo(a.record.createdAt);
    });

    return results;
  }

  /// Detects if a very similar incident was already submitted to `portalId`
  /// within [window] (default 2 hours), helping prevent accidental duplicates.
  static ComplaintRecord? findRecentDuplicate({
    required ComplaintDraft draft,
    required String portalId,
    required List<ComplaintRecord> history,
    Duration window = const Duration(hours: 2),
    DateTime? now,
  }) {
    final cutoff = (now ?? DateTime.now()).subtract(window);
    final draftPlates = draft.detectedPlates
        .map(TurkishValidators.canonicalPlate)
        .where((p) => p.isNotEmpty)
        .toSet();

    for (final rec in history) {
      final sub = rec.submissionFor(portalId);
      if (sub == null ||
          sub.status != ComplaintStatus.submitted ||
          sub.submittedAt.isBefore(cutoff)) {
        continue;
      }

      if (draftPlates.isNotEmpty && rec.plates.isNotEmpty) {
        final recPlates =
            rec.plates.map(TurkishValidators.canonicalPlate).toSet();
        if (draftPlates.intersection(recPlates).isNotEmpty) return rec;
      }

      if (rec.templateId == draft.templateId) {
        if (draft.latitude != null &&
            draft.longitude != null &&
            rec.latitude != null &&
            rec.longitude != null) {
          final dist = GeoUtils.haversineDistanceMeters(
            draft.latitude!,
            draft.longitude!,
            rec.latitude!,
            rec.longitude!,
          );
          if (dist <= 50.0) return rec;
        } else if (_sameDistrictAndStreet(draft, rec)) {
          return rec;
        }
      }
    }
    return null;
  }
}

/// Formats formal Turkish prior-complaint citation paragraphs including portal names.
class CitationFormatter {
  static final PortalRegistry _registry = PortalRegistry();

  static String portalDisplayName(String portalId) {
    if (portalId == 'ihbar_112') return '112 İhbar Web';
    return _registry.displayNameFor(portalId);
  }

  static String _formatRecordRef(ComplaintRecord r) {
    final activeSubs = r.submissions
        .where((s) => s.status == ComplaintStatus.submitted)
        .toList();
    final subsToUse = activeSubs.isNotEmpty ? activeSubs : r.submissions;

    final trackParts = <String>[];
    for (final s in subsToUse) {
      if (s.trackingNumber.trim().isNotEmpty) {
        trackParts.add(
          '${portalDisplayName(s.portalId)} Takip No: ${s.trackingNumber.trim()}',
        );
      }
    }
    if (trackParts.isEmpty) return '';
    return ' (${trackParts.join('; ')})';
  }

  /// Mentions complaints about other problems at the same place, without
  /// claiming that this problem was reported before.
  static String formatOtherTopics(List<ComplaintRecord> records) {
    if (records.isEmpty) return '';
    final sorted = [...records]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final items =
        sorted.map((r) => '${r.formattedDate}${_formatRecordRef(r)}').join(', ');
    return 'Not: Bu konum için daha önce başka konuda başvuru yapılmıştır: $items.';
  }

  static String formatPriorCitations(
    List<ComplaintRecord> records, {
    bool plateOnlyMatch = false,
    String? matchedPlate,
  }) {
    if (records.isEmpty) return '';

    final sorted = List<ComplaintRecord>.from(records)
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    if (plateOnlyMatch) {
      final plateLabel = (matchedPlate ?? '').trim().isNotEmpty
          ? '${matchedPlate!.trim()} plakalı araç'
          : 'aynı plakalı araç';
      if (sorted.length == 1) {
        final r = sorted.first;
        final track = _formatRecordRef(r);
        return 'Not: $plateLabel hakkında daha önce ${r.formattedDate} tarihinde$track bildirim yapılmış olup ihlalin tekrarlandığı görülmektedir.';
      }
      final items =
          sorted.map((r) => '${r.formattedDate}${_formatRecordRef(r)}').toList();
      final joined = items.length == 2
          ? '${items[0]} ve ${items[1]}'
          : '${items.sublist(0, items.length - 1).join(', ')} ve ${items.last}';
      return 'Not: $plateLabel hakkında daha önce $joined tarihlerinde toplam ${sorted.length} kez daha bildirim yapılmış olup ihlalin tekrarlanması nedeniyle kalıcı işlem yapılmasını rica ederim.';
    }

    if (sorted.length == 1) {
      final r = sorted.first;
      final track = _formatRecordRef(r);
      return 'Not: Bu konu/konum hakkında daha önce ${r.formattedDate} tarihinde$track bildirim yapılmış olup sorun devam etmektedir.';
    }

    final items = sorted.map((r) => '${r.formattedDate}${_formatRecordRef(r)}').toList();
    final joined = items.length == 2
        ? '${items[0]} ve ${items[1]}'
        : '${items.sublist(0, items.length - 1).join(', ')} ve ${items.last}';

    return 'Not: Bu konu/konum hakkında daha önce $joined tarihlerinde toplam ${sorted.length} kez daha bildirim yapılmış olup sorunun kalıcı olarak çözülmesini rica ederim.';
  }
}
