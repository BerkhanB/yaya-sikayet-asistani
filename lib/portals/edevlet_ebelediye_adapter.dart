import '../core/geo/geo_utils.dart';
import '../core/validators/turkish_validators.dart';
import '../domain/models/complaint_draft.dart';
import '../domain/models/complaint_template.dart';
import '../domain/models/user_profile.dart';
import 'portal_adapter.dart';

/// İçişleri Bakanlığı e-Belediye Bilgi Sistemi (İstek Şikayet Talebi).
/// Strictly zero-JS on `turkiye.gov.tr`: manual e-Devlet login + 1-tap guided
/// copy-paste snippets. Covers the 6 Istanbul districts without direct public
/// web forms as well as all other municipalities in Turkey.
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

  @override
  Set<String> get allowedHostnames => const {
        'www.turkiye.gov.tr',
        'turkiye.gov.tr',
        'm.turkiye.gov.tr',
        '*.belediye.gov.tr',
        '*.ebelediye.gov.tr',
        '*.icisleri.gov.tr',
      };

  @override
  Set<String> get authHostnames => const {
        'giris.turkiye.gov.tr',
        'kimlik.turkiye.gov.tr',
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

  /// Intentionally empty: zero JavaScript is ever injected on turkiye.gov.tr.
  @override
  String get autofillScriptAsset => '';

  @override
  int get minDescriptionLength => 10;

  @override
  int get maxDescriptionLength => 2000;

  @override
  String get humanStepNote =>
      'e-Devlet girişini kendiniz tamamlayın (uygulama bu sayfaya erişmez). Üstteki 1-dokunuş kopyala çipleriyle belediye, adres ve metni hızlıca yapıştırabilirsiniz.';

  @override
  List<PortalCopySnippet> buildCopySnippets({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
  }) {
    final desc = draft.descriptionForPortal(id).trim();
    final district = draft.district.trim();
    final street = GeoUtils.expandTurkishStreetAbbreviations(draft.street);
    final addrParts = [
      if (draft.city.trim().isNotEmpty && district.isNotEmpty)
        '${draft.city.trim()} / $district'
      else if (district.isNotEmpty)
        district,
      if (draft.neighborhood.trim().isNotEmpty)
        GeoUtils.formatNeighborhoodDisplay(draft.neighborhood),
      if (street.isNotEmpty) street,
      if (draft.doorNo.trim().isNotEmpty) 'No: ${draft.doorNo.trim()}',
      if (draft.extraAddress.trim().isNotEmpty) draft.extraAddress.trim(),
    ];
    final addr = addrParts.join(', ');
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
  }) =>
      const {};

  @override
  String buildClipboardSummary({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
  }) {
    return draft.descriptionForPortal(id).trim();
  }
}
