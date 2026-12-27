import '../core/geo/geo_utils.dart';
import '../core/validators/turkish_validators.dart';
import '../domain/models/complaint_draft.dart';
import '../domain/models/complaint_template.dart';
import '../domain/models/user_profile.dart';
import 'portal_adapter.dart';

/// CİMER adapter with manual e-Devlet login (`authHostnames` navigation-only,
/// zero password storage, zero JS on e-Devlet) + post-login assisted text fill
/// and 1-tap guided copy-paste snippets.
class CimerPortalAdapter extends PortalAdapter {
  const CimerPortalAdapter();

  @override
  String get id => 'cimer';

  @override
  String get displayName => 'CİMER (e-Devlet)';

  @override
  String get shortName => 'CİMER';

  @override
  String get entryUrl => 'https://www.cimer.gov.tr/';

  @override
  String? get trackingUrl => 'https://www.cimer.gov.tr/BasvuruSorgula';

  @override
  Set<String> get allowedHostnames => const {
        'www.cimer.gov.tr',
        'cimer.gov.tr',
        'basvuru.cimer.gov.tr',
      };

  @override
  Set<String> get authHostnames => const {
        'giris.turkiye.gov.tr',
        'www.turkiye.gov.tr',
        'turkiye.gov.tr',
      };

  @override
  PortalRole get role => PortalRole.nationalPortal;

  @override
  PortalCoverage get coverage => const PortalCoverage();

  @override
  PortalAuthMode get authMode => PortalAuthMode.edevletManual;

  @override
  PortalVerificationMode get verificationMode => PortalVerificationMode.none;

  @override
  PortalFillCapability get fillCapability =>
      PortalFillCapability.guidedCopyPaste;

  @override
  String get autofillScriptAsset => 'assets/adapters/cimer_guided.js';

  @override
  int get minDescriptionLength => 20;

  @override
  int get maxDescriptionLength => 4000;

  @override
  String get humanStepNote =>
      '1) CİMER\'de "e-Devlet ile Giriş" yapın (uygulama e-Devlet ekranına erişmez). 2) Başvuru ekranında üstteki 1-dokunuş kopyala çiplerini veya "Doldur" butonunu kullanıp başvuruyu onaylayın.';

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
    final cityFold = TurkishValidators.foldToAsciiUpper(draft.city);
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
          label: 'Kurum Adı',
          text:
              '${TurkishValidators.toTurkishUpper(district)} BELEDİYE BAŞKANLIĞI',
        ),
      if (cityFold == 'ISTANBUL')
        const PortalCopySnippet(
          label: 'İBB',
          text: 'İSTANBUL BÜYÜKŞEHİR BELEDİYE BAŞKANLIĞI',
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
    return {
      'portalName': displayName,
      'contentType': template.municipalContentType,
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
