import '../core/geo/geo_utils.dart';
import '../core/validators/turkish_validators.dart';
import '../domain/models/complaint_draft.dart';
import '../domain/models/complaint_template.dart';
import '../domain/models/user_profile.dart';
import 'portal_adapter.dart';

class Ihbar112PortalAdapter extends PortalAdapter {
  const Ihbar112PortalAdapter();

  @override
  String get id => 'ihbar_112';

  @override
  String get displayName => '112 İhbar Web (Emniyet)';

  @override
  String get shortName => '112 İhbar';

  @override
  String get entryUrl => 'https://ihbar.ng112.gov.tr/ihbar-olustur/olay-vaka-konumu';

  @override
  String? get trackingUrl => null;

  @override
  Set<String> get allowedHostnames => const {'ihbar.ng112.gov.tr'};

  @override
  PortalRole get role => PortalRole.nationalEmergency;

  @override
  PortalCoverage get coverage => const PortalCoverage();

  @override
  PortalAuthMode get authMode => PortalAuthMode.none;

  @override
  PortalVerificationMode get verificationMode =>
      PortalVerificationMode.hcaptcha;

  @override
  PortalFillCapability get fillCapability =>
      PortalFillCapability.webViewAutofill;

  @override
  String get autofillScriptAsset => 'assets/adapters/ihbar_112.js';

  @override
  int get minDescriptionLength => 50;

  @override
  int get maxDescriptionLength => 3000;

  @override
  String get humanStepNote =>
      '112 İhbar 3 adımlıdır: Her adım otomatik dolar, siz "Devam Et"e basın; Adım 2\'de fotoğrafı ekleyin, Adım 3\'te hCaptcha ve "İhbarı Gönder"i tamamlayın.';

  @override
  Map<String, dynamic> buildFillPayload({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
  }) {
    final phone =
        TurkishValidators.normalizeTurkishPhone(profile.phoneNumber) ??
            profile.phoneNumber;
    final city = draft.city.trim().isNotEmpty
        ? draft.city.trim()
        : profile.defaultCity.trim();
    final district = draft.district.trim().isNotEmpty
        ? draft.district.trim()
        : profile.defaultDistrict.trim();
    final neighborhood = draft.neighborhood.trim().isNotEmpty
        ? draft.neighborhood.trim()
        : profile.defaultNeighborhood.trim();

    final rawStreet = draft.street.trim().isNotEmpty
        ? draft.street.trim()
        : profile.defaultStreet.trim();
    final expandedStreet =
        GeoUtils.expandTurkishStreetAbbreviations(rawStreet);

    final incidentAddressParts = [
      neighborhood,
      expandedStreet,
      if (draft.doorNo.trim().isNotEmpty) 'No ${draft.doorNo.trim()}',
      draft.extraAddress.trim(),
    ].where((p) => p.isNotEmpty).toList();

    final cleanIncidentAddress = incidentAddressParts
        .join(' ')
        .replaceAll(RegExp(r'[,;.]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    final fallbackDistrict = profile.defaultDistrict.trim().isNotEmpty
        ? profile.defaultDistrict.trim()
        : district;
    final rawPersonalAddress = profile.shareFullAddressWith112 &&
            profile.defaultAddress.trim().isNotEmpty
        ? profile.defaultAddress.trim()
        : fallbackDistrict;

    final cleanPersonalAddress = rawPersonalAddress
        .replaceAll(RegExp(r'[,;.]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    return {
      'firstName': profile.firstName.trim(),
      'lastName': profile.lastName.trim(),
      'identityNumber': profile.identityNumber.trim(),
      'phone': phone,
      'email': profile.email.trim(),
      'city': city,
      'district': district,
      'neighborhood': neighborhood,
      'street': expandedStreet,
      'doorNo': draft.doorNo.trim(),
      'extraAddress': draft.extraAddress.trim(),
      'address': cleanIncidentAddress.isNotEmpty
          ? cleanIncidentAddress
          : cleanPersonalAddress,
      'personalAddress': cleanPersonalAddress,
      'securityUnit': 'EMNİYET',
      'description': draft.descriptionForPortal(id).trim(),
      'autoCheckConsents': profile.autoCheckConsents,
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
