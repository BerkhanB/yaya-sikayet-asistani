import '../core/geo/geo_utils.dart';
import '../core/validators/turkish_validators.dart';
import '../domain/models/complaint_draft.dart';
import '../domain/models/complaint_template.dart';
import '../domain/models/user_profile.dart';
import 'portal_adapter.dart';

/// İçişleri Bakanlığı e-Belediye Bilgi Sistemi (İstek Şikayet Talebi).
/// Strictly zero-JS on `turkiye.gov.tr` (`authHostnames`, navigation-only).
/// Once the user clicks "Uygulamaya Git" and lands on `*.belediye.gov.tr` /
/// `*.ebelediye.gov.tr` / `*.icisleri.gov.tr`, `edevlet_ebelediye.js` guides
/// the user to "Yeni Kayıt" and autofills Talep Tipi, location, and message.
class EdevletEbelediyeAdapter extends PortalAdapter {
  const EdevletEbelediyeAdapter();

  @override
  String get id => 'edevlet_ebelediye';

  @override
  String get displayName => 'e-Devlet e-Belediye';

  @override
  String get shortName => 'e-Belediye';

  @override
  String get entryUrl =>
      'https://www.turkiye.gov.tr/icisleri-e-devlet-istek-sikayet-talebinde-bulunma-4696';

  @override
  String? get trackingUrl =>
      'https://www.turkiye.gov.tr/icisleri-e-devlet-istek-sikayet-talebinde-bulunma-4696';

  /// Only the actual e-Belediye application domains may receive JS autofill.
  @override
  Set<String> get allowedHostnames => const {
        '*.belediye.gov.tr',
        '*.ebelediye.gov.tr',
        '*.icisleri.gov.tr',
      };

  /// All `turkiye.gov.tr` origins are strictly navigation-only (zero JS).
  @override
  Set<String> get authHostnames => const {
        'giris.turkiye.gov.tr',
        'kimlik.turkiye.gov.tr',
        'www.turkiye.gov.tr',
        'turkiye.gov.tr',
        'm.turkiye.gov.tr',
      };

  @override
  PortalRole get role => PortalRole.nationalPortal;

  @override
  PortalCoverage get coverage => const PortalCoverage();

  @override
  PortalAuthMode get authMode => PortalAuthMode.edevletManual;

  @override
  PortalVerificationMode get verificationMode => PortalVerificationMode.none;

  /// Kept as `guidedCopyPaste` so `PortalRegistry` shows it only as fallback
  /// when no direct district web form exists and `missingFieldsFor` does not block it.
  @override
  PortalFillCapability get fillCapability =>
      PortalFillCapability.guidedCopyPaste;

  @override
  bool get autoRunAutofillOnLoad => true;

  @override
  String get autofillScriptAsset => 'assets/adapters/edevlet_ebelediye.js';

  @override
  int get minDescriptionLength => 10;

  @override
  int get maxDescriptionLength => 500;

  @override
  String get humanStepNote =>
      '1) e-Devlet girişini yapıp alttaki "Uygulamaya Git" butonuna basın (uygulama turkiye.gov.tr\'ye erişmez). 2) e-Belediye açıldığında "Yeni Kayıt" vurgulanır; talep tipi, konum ve metin otomatik doldurulur.';

  String _formatAddress(ComplaintDraft draft) {
    final street = GeoUtils.expandTurkishStreetAbbreviations(draft.street);
    final parts = [
      if (draft.city.trim().isNotEmpty && draft.district.trim().isNotEmpty)
        '${draft.city.trim()} / ${draft.district.trim()}'
      else if (draft.district.trim().isNotEmpty)
        draft.district.trim(),
      if (draft.neighborhood.trim().isNotEmpty)
        GeoUtils.formatNeighborhoodDisplay(draft.neighborhood),
      if (street.isNotEmpty) street,
      if (draft.doorNo.trim().isNotEmpty) 'No: ${draft.doorNo.trim()}',
      if (draft.extraAddress.trim().isNotEmpty) draft.extraAddress.trim(),
    ];
    return parts.join(', ');
  }

  @override
  List<PortalCopySnippet> buildCopySnippets({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
  }) {
    final desc = draft.descriptionForPortal(id).trim();
    final district = draft.district.trim();
    final addr = _formatAddress(draft);
    final plates = draft.detectedPlates
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .join(', ');

    return [
      if (desc.isNotEmpty)
        PortalCopySnippet(label: 'Başvuru Metni', text: desc),
      if (district.isNotEmpty)
        PortalCopySnippet(
          label: 'Belediye',
          text: '${TurkishValidators.toTurkishUpper(district)} BELEDİYESİ',
        ),
      if (addr.isNotEmpty) PortalCopySnippet(label: 'Adres', text: addr),
      if (plates.isNotEmpty) PortalCopySnippet(label: 'Plaka', text: plates),
    ];
  }

  @override
  Map<String, dynamic> buildFillPayload({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
  }) {
    final cityUpper = TurkishValidators.toTurkishUpper(draft.city.trim());
    final districtUpper =
        TurkishValidators.toTurkishUpper(draft.district.trim());
    final street = GeoUtils.expandTurkishStreetAbbreviations(draft.street);
    final municipalityCandidates = <String>[
      if (districtUpper.isNotEmpty) ...[
        '$districtUpper BELEDİYE BAŞKANLIĞI',
        '$districtUpper BELEDİYESİ',
      ],
      if (cityUpper.isNotEmpty) ...[
        '$cityUpper BÜYÜKŞEHİR BELEDİYE BAŞKANLIĞI',
        '$cityUpper BELEDİYE BAŞKANLIĞI',
      ],
    ];
    return {
      'portalName': displayName,
      'contentType': template.municipalContentType,
      'phone': profile.normalizedPhone ?? '',
      'city': cityUpper,
      'district': districtUpper,
      'municipality':
          districtUpper.isNotEmpty ? '$districtUpper BELEDİYE BAŞKANLIĞI' : '',
      'municipalityCandidates': municipalityCandidates,
      'neighborhood': draft.neighborhood.trim(),
      'street': street,
      'doorNo': draft.doorNo.trim(),
      'address': _formatAddress(draft),
      'subject': template.shortTitle,
      'description': draft.descriptionForPortal(id).trim(),
      'photoCount': draft.photoPaths.length,
    };
  }

  @override
  String buildClipboardSummary({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
  }) {
    return draft.descriptionForPortal(id).trim();
  }
}
