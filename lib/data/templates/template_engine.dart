import 'dart:convert';

import 'package:flutter/services.dart';

import '../../core/geo/geo_utils.dart';
import '../../core/geo/turkish_cities.dart';
import '../../core/validators/turkish_validators.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_record.dart';
import '../../domain/models/complaint_template.dart';
import '../history/history_matcher.dart';

/// Deterministic Turkish pedestrian complaint template loader & renderer.
class TemplateEngine {
  static const String templatesAssetPath =
      'assets/templates/pedestrian_templates.json';
  static const String besiktasGeoAssetPath =
      'assets/geo/besiktas_districts.json';

  /// Key of the text without the legal basis in [renderAllPortals].
  static const shortText = 'kisa';

  static final _legalBasis = RegExp(
    r'HUKUKİ DAYANAK:.*?\n\n|3071 s\. K\. m\. 7 (gereğince|uyarınca) ',
    dotAll: true,
  );

  Future<List<ComplaintTemplate>> loadTemplates() async {
    final raw = await rootBundle.loadString(templatesAssetPath);
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .map((e) => ComplaintTemplate.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<List<String>> loadBesiktasNeighborhoods() async {
    final raw = await rootBundle.loadString(besiktasGeoAssetPath);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return List<String>.from(decoded['neighborhoods'] as List<dynamic>);
  }

  /// Renders a clean, formal Turkish description with zero leftover placeholders.
  /// When [portalId] matches an entry in [ComplaintTemplate.portalBodyTemplates]
  /// (e.g. `ihbar_112`), renders that portal's dedicated concise template.
  /// [isShort] is for forms with little room, which ask for city and district
  /// themselves: it leaves out those, the coordinates and the legal basis.
  String render({
    required ComplaintTemplate template,
    required ComplaintDraft draft,
    List<ComplaintRecord> referencedRecords = const [],
    String? portalId,
    bool isShort = false,
    bool plateOnlyMatch = false,
    String? matchedPlate,
  }) {
    final konumParts = <String>[];
    final hasStreetLevel = draft.neighborhood.trim().isNotEmpty ||
        draft.street.trim().isNotEmpty;
    if (isShort && hasStreetLevel) {
      // The form has fields for the rest.
    } else if (draft.district.trim().isNotEmpty && draft.city.trim().isNotEmpty) {
      konumParts.add('${draft.city.trim()} / ${draft.district.trim()}');
    } else if (draft.district.trim().isNotEmpty) {
      konumParts.add(draft.district.trim());
    }
    if (draft.neighborhood.trim().isNotEmpty) {
      konumParts.add(GeoUtils.formatNeighborhoodDisplay(draft.neighborhood));
    }
    if (draft.street.trim().isNotEmpty) {
      konumParts.add(draft.street.trim());
    }
    if (draft.doorNo.trim().isNotEmpty) {
      konumParts.add('No: ${draft.doorNo.trim()}');
    }
    if (draft.extraAddress.trim().isNotEmpty) {
      konumParts.add(draft.extraAddress.trim());
    }
    final hasCoords = draft.latitude != null && draft.longitude != null;
    final koordinat = hasCoords
        ? '${draft.latitude!.toStringAsFixed(5)}, ${draft.longitude!.toStringAsFixed(5)}'
        : '';

    String konumSatiri;
    if (konumParts.isEmpty) {
      konumSatiri = (hasCoords && draft.includeCoordinatesInText)
          ? 'GPS: $koordinat'
          : 'Belirtilen konum';
    } else {
      konumSatiri = konumParts.join(', ');
      if (hasCoords && draft.includeCoordinatesInText && !isShort) {
        konumSatiri = '$konumSatiri (GPS: $koordinat)';
      }
    }

    final dt = draft.observedAt;
    final tarihSaat =
        '${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')}.${dt.year} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

    final cleanPlates = draft.detectedPlates
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    final cleanVehicle = draft.vehicleDescription.trim();

    final String plakalarSatiri;
    if (cleanPlates.isNotEmpty && cleanVehicle.isNotEmpty) {
      plakalarSatiri =
          'Tespit Edilen Araç/Plaka: ${cleanPlates.join(', ')} ($cleanVehicle)\n\n';
    } else if (cleanPlates.isNotEmpty) {
      plakalarSatiri = 'Tespit Edilen Plaka(lar): ${cleanPlates.join(', ')}\n\n';
    } else if (cleanVehicle.isNotEmpty) {
      plakalarSatiri = 'Araç Bilgisi: $cleanVehicle\n\n';
    } else {
      plakalarSatiri = '';
    }

    // "… aracın park ettiğini gördüm".
    final String aracinIfadesi;
    if (cleanPlates.isNotEmpty && cleanVehicle.isNotEmpty) {
      aracinIfadesi = '${cleanPlates.join(', ')} plakalı $cleanVehicle aracın';
    } else if (cleanPlates.isNotEmpty) {
      aracinIfadesi = '${cleanPlates.join(', ')} plakalı aracın';
    } else if (cleanVehicle.isNotEmpty) {
      aracinIfadesi = '$cleanVehicle aracın';
    } else {
      aracinIfadesi = 'bir aracın';
    }

    final resolvedSub = template.resolveSubOption(draft.selectedSubOptionId);
    final altSecenek = resolvedSub == null
        ? ''
        : (portalId == 'ihbar_112' && resolvedSub.shortText.isNotEmpty
            ? resolvedSub.shortText
            : resolvedSub.text);

    final cleanNote = draft.userNote.trim();
    final kullaniciNotuSatiri =
        cleanNote.isEmpty ? '' : 'Ek Açıklama: $cleanNote\n\n';
    final kullaniciNotuInline = cleanNote.isEmpty
        ? ''
        : (cleanNote.endsWith('.') ||
                cleanNote.endsWith('!') ||
                cleanNote.endsWith('?')
            ? '$cleanNote '
            : '$cleanNote. ');

    final platesHere = cleanPlates.map(TurkishValidators.canonicalPlate).toSet();
    bool isSameProblem(ComplaintRecord r) =>
        r.templateId == template.id ||
        r.plates.map(TurkishValidators.canonicalPlate).any(platesHere.contains);
    final citation = [
      CitationFormatter.formatPriorCitations(
        referencedRecords.where(isSameProblem).toList(),
        plateOnlyMatch: plateOnlyMatch,
        matchedPlate: matchedPlate,
      ),
      CitationFormatter.formatOtherTopics(
        referencedRecords.where((r) => !isSameProblem(r)).toList(),
      ),
    ].where((note) => note.isNotEmpty).join('\n');
    final oncekiSatiri = citation.isEmpty ? '' : '$citation\n\n';

    var rawTemplate = template.templateForPortal(portalId);
    if (isShort) rawTemplate = rawTemplate.replaceAll(_legalBasis, '');
    if (!hasMetropolitanMunicipality(draft.city)) {
      template.elsewhere.forEach((metropolitan, local) {
        rawTemplate = rawTemplate.replaceAll(metropolitan, local);
      });
    }

    var text = rawTemplate
        .replaceAll('{konum_satiri}', konumSatiri)
        .replaceAll('{il}', draft.city.trim())
        .replaceAll('{ilce}', draft.district.trim())
        .replaceAll('{mahalle}', draft.neighborhood.trim())
        .replaceAll('{sokak}', draft.street.trim())
        .replaceAll('{adres_detay}', draft.extraAddress.trim())
        .replaceAll('{koordinat}', koordinat)
        .replaceAll('{tarih_saat}', tarihSaat)
        .replaceAll('{plakalar}', cleanPlates.join(', '))
        .replaceAll('{plakalar_satiri}', plakalarSatiri)
        .replaceAll('{arac_bilgisi}', cleanVehicle)
        .replaceAll('{aracin_ifadesi}', aracinIfadesi)
        .replaceAll('{alt_secenek}', altSecenek)
        .replaceAll('{talep_aksiyonu}', resolvedSub?.actionText ?? '')
        .replaceAll('{kullanici_notu}', cleanNote)
        .replaceAll('{kullanici_notu_satiri}', kullaniciNotuSatiri)
        .replaceAll('{kullanici_notu_inline}', kullaniciNotuInline)
        .replaceAll('{onceki_sikayetler}', citation)
        .replaceAll('{onceki_sikayetler_satiri}', oncekiSatiri);

    // Strip any unrecognised placeholders defensively and collapse extra blank lines.
    text = text.replaceAll(RegExp(r'\{[a-zA-Z0-9_]+\}'), '');
    text = text.replaceAll(RegExp(r'[ \t]{2,}'), ' ');
    text = text.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return text.trim();
  }

  /// Renders both the primary municipal text and any portal-specific overrides.
  Map<String, String> renderAllPortals({
    required ComplaintTemplate template,
    required ComplaintDraft draft,
    List<ComplaintRecord> referencedRecords = const [],
    bool plateOnlyMatch = false,
    String? matchedPlate,
  }) {
    final result = <String, String>{
      'besiktas_bel': render(
        template: template,
        draft: draft,
        referencedRecords: referencedRecords,
        plateOnlyMatch: plateOnlyMatch,
        matchedPlate: matchedPlate,
      ),
      shortText: render(
        template: template,
        draft: draft,
        referencedRecords: referencedRecords,
        isShort: true,
        plateOnlyMatch: plateOnlyMatch,
        matchedPlate: matchedPlate,
      ),
    };
    for (final portalId in template.portalBodyTemplates.keys) {
      result[portalId] = render(
        template: template,
        draft: draft,
        referencedRecords: referencedRecords,
        portalId: portalId,
        plateOnlyMatch: plateOnlyMatch,
        matchedPlate: matchedPlate,
      );
    }
    return result;
  }
}
