import '../core/geo/geo_utils.dart';
import '../core/validators/turkish_validators.dart';
import '../domain/models/complaint_draft.dart';
import '../domain/models/complaint_template.dart';
import '../domain/models/user_profile.dart';
import 'portal_adapter.dart';

/// Immutable configuration for any municipality using Aphel Bridge 360
/// (`web-ticket.html` v1 or `web-ticket-v2.html` v2).
class Bridge360PortalConfig {
  final String id;
  final String displayName;
  final String shortName;
  final String city;
  final String district;
  final String entryUrl;
  final String trackingUrl;
  final String hostname;
  final bool isV2;
  final bool requiresSmsOtp;

  const Bridge360PortalConfig({
    required this.id,
    required this.displayName,
    required this.shortName,
    this.city = 'İSTANBUL',
    required this.district,
    required this.entryUrl,
    String? trackingUrl,
    required this.hostname,
    this.isV2 = false,
    this.requiresSmsOtp = false,
  }) : trackingUrl = trackingUrl ?? entryUrl;
}

/// Shared parameterized adapter for all Bridge 360 municipalities (v1 & v2).
class Bridge360PortalAdapter extends PortalAdapter {
  final Bridge360PortalConfig config;

  const Bridge360PortalAdapter(this.config);

  @override
  String get id => config.id;

  @override
  String get displayName => config.displayName;

  @override
  String get shortName => config.shortName;

  @override
  String get entryUrl => config.entryUrl;

  @override
  String? get trackingUrl => config.trackingUrl;

  @override
  Set<String> get allowedHostnames => {config.hostname};

  @override
  PortalRole get role => PortalRole.districtMunicipality;

  @override
  PortalCoverage get coverage =>
      PortalCoverage(city: config.city, district: config.district);

  @override
  PortalAuthMode get authMode => PortalAuthMode.none;

  @override
  PortalVerificationMode get verificationMode => config.requiresSmsOtp
      ? PortalVerificationMode.recaptchaAndSmsOtp
      : PortalVerificationMode.recaptchaV2;

  @override
  PortalFillCapability get fillCapability =>
      PortalFillCapability.webViewAutofill;

  @override
  String get autofillScriptAsset => 'assets/adapters/bridge360.js';

  @override
  int get minDescriptionLength => 10;

  @override
  int get maxDescriptionLength => 2000;

  @override
  String get humanStepNote => config.requiresSmsOtp
      ? 'Alanlar doldurulduktan sonra fotoğrafı ekleyip SMS doğrulama kodunu ve reCAPTCHA doğrulamasını tamamlayın, ardından "Gönder" butonuna basın.'
      : 'Alanlar doldurulduktan sonra fotoğrafı ekleyip reCAPTCHA doğrulamasını yapın ve "Gönder" butonuna basın.';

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
      'isV2': config.isV2,
      'requiresSmsOtp': config.requiresSmsOtp,
      'contentType': template.municipalContentType,
      'identityNumber': profile.identityNumber.trim(),
      'birthDay': profile.birthDay.trim(),
      'birthMonth': profile.birthMonth.trim(),
      'birthYear': profile.birthYear.trim(),
      'fullName': profile.fullName,
      'phone': phone,
      'email': profile.email.trim(),
      'neighborhood': neighborhood,
      'street': street,
      'doorNo': draft.doorNo.trim(),
      'extraAddress': draft.extraAddress.trim(),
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
