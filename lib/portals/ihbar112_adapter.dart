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
    final city = draft.city.trim();
    final district = draft.district.trim();
    final neighborhood = draft.neighborhood.trim();

    final expandedStreet =
        GeoUtils.expandTurkishStreetAbbreviations(draft.street.trim());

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

    final fallbackCity = profile.defaultCity.trim().isNotEmpty
        ? profile.defaultCity.trim()
        : city;
    final fallbackDistrict = profile.defaultDistrict.trim().isNotEmpty
        ? profile.defaultDistrict.trim()
        : district;
    final shortLocationParts = <String>[
      if (fallbackCity.isNotEmpty) fallbackCity,
      if (fallbackDistrict.isNotEmpty &&
          fallbackDistrict.toUpperCase() != fallbackCity.toUpperCase())
        fallbackDistrict,
    ];
    final shortLocation = shortLocationParts.join(' ');

    String rawPersonalAddress;
    if (profile.shareFullAddressWith112 &&
        profile.defaultAddress.trim().isNotEmpty) {
      rawPersonalAddress = profile.defaultAddress.trim();
      final cleanedFull = rawPersonalAddress
          .replaceAll(RegExp(r'[,;.]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (cleanedFull.length < 10 && shortLocation.isNotEmpty) {
        final upperFull = cleanedFull.toUpperCase();
        final extraParts = shortLocationParts
            .where((p) => !upperFull.contains(p.toUpperCase()))
            .toList();
        if (extraParts.isNotEmpty) {
          rawPersonalAddress = '$cleanedFull ${extraParts.join(' ')}';
        }
      }
    } else {
      rawPersonalAddress = shortLocation;
    }

    var cleanPersonalAddress = rawPersonalAddress
        .replaceAll(RegExp(r'[,;.]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleanPersonalAddress.isNotEmpty && cleanPersonalAddress.length < 10) {
      cleanPersonalAddress = '$cleanPersonalAddress İLÇESİ';
    }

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
      'address': cleanIncidentAddress,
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
