import '../core/geo/geo_utils.dart';
import '../core/validators/turkish_validators.dart';
import '../domain/models/complaint_draft.dart';
import '../domain/models/complaint_template.dart';
import '../domain/models/user_profile.dart';
import 'portal_adapter.dart';

/// CİMER adapter supporting:
/// 1) Assisted autofill on `cimer.gov.tr` (T.C., Ad, Soyad, Doğum Tarihi, Telefon;
///    Kimlik Seri No, KVKK on ilk açılış ve SMS doğrulama kullanıcıda),
/// 2) Manual e-Devlet authentication (`authHostnames` navigation-only, zero password
///    storage, zero JS ever injected on `turkiye.gov.tr`),
/// 3) Post-login/post-verification text fill and 1-tap guided copy-paste snippets.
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
  bool get autoRunAutofillOnLoad => true;

  @override
  String get autofillScriptAsset => 'assets/adapters/cimer_guided.js';

  @override
  int get minDescriptionLength => 20;

  @override
  int get maxDescriptionLength => 3000;

  @override
  String get humanStepNote =>
      'cimer.gov.tr formunda T.C., ad, soyad, doğum tarihi, telefon ve (izin verirseniz) Kimlik Seri No otomatik doldurulur; 1. adımda KVKK onayı hatırlanır; 2. adımda metin, 3. adımda hedef belediye seçilir. e-Devlet girişi seçerseniz uygulama o ekrana dokunmaz.';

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

  static String _formatBirthDateIso(UserProfile profile) {
    final year = int.tryParse(profile.birthYear.trim());
    final day = int.tryParse(profile.birthDay.trim());
    final monthName = profile.birthMonth.trim();
    final monthIdx = TurkishValidators.turkishMonths.indexOf(monthName);
    if (year == null ||
        year < 1900 ||
        year > 2100 ||
        day == null ||
        day < 1 ||
        day > 31 ||
        monthIdx < 0) {
      return '';
    }
    final mm = (monthIdx + 1).toString().padLeft(2, '0');
    final dd = day.toString().padLeft(2, '0');
    return '$year-$mm-$dd';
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
    final cityUpper = TurkishValidators.toTurkishUpper(draft.city.trim());
    final districtUpper =
        TurkishValidators.toTurkishUpper(draft.district.trim());
    final isIstanbul =
        TurkishValidators.foldToAsciiUpper(draft.city) == 'ISTANBUL';
    final targetInstitution = districtUpper.isNotEmpty
        ? '$districtUpper BELEDİYE BAŞKANLIĞI'
        : (isIstanbul ? 'İSTANBUL BÜYÜKŞEHİR BELEDİYE BAŞKANLIĞI' : '');
    final fallbackInstitution =
        isIstanbul ? 'İSTANBUL BÜYÜKŞEHİR BELEDİYE BAŞKANLIĞI' : '';
    // Ordered candidates for CİMER's fixed institution list (district -> metro -> Valilik -> İçişleri).
    final targetInstitutions = <String>[
      if (districtUpper.isNotEmpty) ...[
        '$districtUpper BELEDİYESİ',
        '$districtUpper BELEDİYE BAŞKANLIĞI',
      ],
      if (cityUpper.isNotEmpty) ...[
        '$cityUpper BÜYÜKŞEHİR BELEDİYESİ',
        '$cityUpper BÜYÜKŞEHİR BELEDİYE BAŞKANLIĞI',
        '$cityUpper VALİLİĞİ / $cityUpper BÜYÜKŞEHİR BELEDİYESİ',
        '$cityUpper VALİLİĞİ / $cityUpper BELEDİYESİ',
        '$cityUpper VALİLİĞİ',
      ],
      'İÇİŞLERİ BAKANLIĞI',
    ];

    return {
      'portalName': displayName,
      'tc': profile.identityNumber.trim(),
      'firstName': profile.firstName.trim(),
      'lastName': profile.lastName.trim(),
      'birthDateIso': _formatBirthDateIso(profile),
      'phone': profile.normalizedPhone ?? '',
      'autoCheckConsents': profile.autoCheckConsents,
      'city': cityUpper,
      'district': districtUpper,
      'targetInstitution': targetInstitution,
      'fallbackInstitution': fallbackInstitution,
      'targetInstitutions': targetInstitutions,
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
