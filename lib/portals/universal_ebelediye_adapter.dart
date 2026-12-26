import '../core/geo/geo_utils.dart';
import '../core/validators/turkish_validators.dart';
import '../domain/models/complaint_draft.dart';
import '../domain/models/complaint_template.dart';
import '../domain/models/user_profile.dart';
import 'portal_adapter.dart';

/// Immutable configuration for Istanbul municipalities using Universal Yazılım
/// e-Belediye (`/SikayetOneri/DilekSikayetOlustur`).
class UniversalPortalConfig {
  final String id;
  final String displayName;
  final String shortName;
  final String city;
  final String district;
  final String entryUrl;
  final String trackingUrl;
  final String hostname;
  final bool requiresSmsOtp;

  const UniversalPortalConfig({
    required this.id,
    required this.displayName,
    required this.shortName,
    this.city = 'İSTANBUL',
    required this.district,
    required this.entryUrl,
    String? trackingUrl,
    required this.hostname,
    this.requiresSmsOtp = false,
  }) : trackingUrl = trackingUrl ?? entryUrl;
}

/// Shared parameterized adapter for Universal Yazılım e-Belediye portals.
class UniversalEbelediyeAdapter extends PortalAdapter {
  final UniversalPortalConfig config;

  const UniversalEbelediyeAdapter(this.config);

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
  String get autofillScriptAsset => 'assets/adapters/universal_ebelediye.js';

  @override
  int get minDescriptionLength => 10;

  @override
  int get maxDescriptionLength => 2000;

  @override
  String get humanStepNote => config.requiresSmsOtp
      ? 'Alanlar doldurulduktan sonra fotoğrafı ekleyip SMS doğrulama kodunu ve reCAPTCHA doğrulamasını tamamlayın, ardından "Gönder" butonuna basın.'
      : 'Alanlar doldurulduktan sonra fotoğrafı ekleyip reCAPTCHA doğrulamasını yapın ve "Gönder" butonuna basın.';

  static String formatBirthDateDdMmYyyy(UserProfile profile) {
    final dayNum = int.tryParse(profile.birthDay.trim());
    final yearRaw = profile.birthYear.trim();
    final monthFold = TurkishValidators.foldToAsciiUpper(profile.birthMonth);
    var monthIdx = -1;
    for (var i = 0; i < TurkishValidators.turkishMonths.length; i++) {
      if (TurkishValidators.foldToAsciiUpper(
            TurkishValidators.turkishMonths[i],
          ) ==
          monthFold) {
        monthIdx = i;
        break;
      }
    }
    if (monthIdx < 0) {
      final parsedMonth = int.tryParse(profile.birthMonth.trim());
      if (parsedMonth != null && parsedMonth >= 1 && parsedMonth <= 12) {
        monthIdx = parsedMonth - 1;
      }
    }
    if (dayNum == null ||
        dayNum < 1 ||
        dayNum > 31 ||
        monthIdx < 0 ||
        yearRaw.length != 4) {
      return '';
    }
    final dd = dayNum.toString().padLeft(2, '0');
    final mm = (monthIdx + 1).toString().padLeft(2, '0');
    return '$dd.$mm.$yearRaw';
  }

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
      'requiresSmsOtp': config.requiresSmsOtp,
      'firstName': profile.firstName.trim(),
      'lastName': profile.lastName.trim(),
      'identityNumber': profile.identityNumber.trim(),
      'birthDate': formatBirthDateDdMmYyyy(profile),
      'phone': phone,
      'email': profile.email.trim(),
      'district': config.district,
      'neighborhood': neighborhood,
      'street': street,
      'doorNo': draft.doorNo.trim(),
      'extraAddress': draft.extraAddress.trim(),
      'subject': template.title,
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
