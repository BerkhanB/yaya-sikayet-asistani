import '../core/geo/geo_utils.dart';
import '../core/validators/turkish_validators.dart';
import '../domain/models/complaint_draft.dart';
import '../domain/models/complaint_template.dart';
import '../domain/models/user_profile.dart';
import 'portal_adapter.dart';

/// Esenler Belediyesi OMIS (Quasar / Vue 2 SPA) adapter.
class EsenlerPortalAdapter extends PortalAdapter {
  const EsenlerPortalAdapter();

  @override
  String get id => 'esenler_bel';

  @override
  String get displayName => 'Esenler Belediyesi';

  @override
  String get shortName => 'Esenler Bel.';

  @override
  String get entryUrl =>
      'https://onlineislemler.esenler.bel.tr/omis/#/cozum-merkezi/basvuru-olusturma';

  @override
  String? get trackingUrl =>
      'https://onlineislemler.esenler.bel.tr/omis/#/cozum-merkezi/basvuru-sorgulama';

  @override
  Set<String> get allowedHostnames => const {'onlineislemler.esenler.bel.tr'};

  @override
  PortalRole get role => PortalRole.districtMunicipality;

  @override
  PortalCoverage get coverage =>
      const PortalCoverage(city: 'İSTANBUL', district: 'ESENLER');

  @override
  PortalAuthMode get authMode => PortalAuthMode.none;

  @override
  PortalVerificationMode get verificationMode =>
      PortalVerificationMode.recaptchaV2;

  @override
  PortalFillCapability get fillCapability =>
      PortalFillCapability.webViewAutofill;

  @override
  String get autofillScriptAsset => 'assets/adapters/esenler_omis.js';

  @override
  int get minDescriptionLength => 10;

  @override
  int get maxDescriptionLength => 2000;

  @override
  String get humanStepNote =>
      'Alanlar doldurulduktan sonra belge/fotoğraf ekleyip reCAPTCHA doğrulamasını yapın ve "Başvuru Yap" butonuna basın.';

  @override
  Map<String, dynamic> buildFillPayload({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
  }) {
    final phone =
        TurkishValidators.normalizeTurkishPhone(profile.phoneNumber) ??
            profile.phoneNumber;
    final neighborhood = draft.neighborhood.trim().isNotEmpty
        ? draft.neighborhood.trim()
        : profile.defaultNeighborhood.trim();
    final rawStreet = draft.street.trim().isNotEmpty
        ? draft.street.trim()
        : profile.defaultStreet.trim();
    final street = GeoUtils.expandTurkishStreetAbbreviations(rawStreet);

    return {
      'portalName': displayName,
      'identityNumber': profile.identityNumber.trim(),
      'email': profile.email.trim(),
      'phone': phone,
      'neighborhood': neighborhood,
      'street': street,
      'doorNo': draft.doorNo.trim(),
      'subject': template.title,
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
