import '../core/geo/geo_utils.dart';
import '../core/validators/turkish_validators.dart';
import '../domain/models/complaint_draft.dart';
import '../domain/models/complaint_template.dart';
import '../domain/models/user_profile.dart';
import 'portal_adapter.dart';

/// Immutable configuration for Istanbul municipalities using ulakBELL
/// (`WebBasvuru` or `WebForm`).
class UlakbelPortalConfig {
  final String id;
  final String displayName;
  final String shortName;
  final String city;
  final String district;
  final String entryUrl;
  final String trackingUrl;
  final String hostname;
  final bool isWebForm;
  final bool requiresSmsOtp;

  const UlakbelPortalConfig({
    required this.id,
    required this.displayName,
    required this.shortName,
    this.city = 'İSTANBUL',
    required this.district,
    required this.entryUrl,
    String? trackingUrl,
    required this.hostname,
    this.isWebForm = false,
    this.requiresSmsOtp = false,
  }) : trackingUrl = trackingUrl ?? entryUrl;
}

/// Shared parameterized adapter for ulakBELL (`WebBasvuru` & `WebForm`) portals.
class UlakbelPortalAdapter extends PortalAdapter {
  final UlakbelPortalConfig config;

  const UlakbelPortalAdapter(this.config);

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
      ? PortalVerificationMode.imageCaptchaAndSmsOtp
      : PortalVerificationMode.imageCaptcha;

  @override
  PortalFillCapability get fillCapability =>
      PortalFillCapability.webViewAutofill;

  @override
  String get autofillScriptAsset => 'assets/adapters/ulakbel.js';

  @override
  int get minDescriptionLength => 10;

  @override
  int get maxDescriptionLength => 2000;

  @override
  String get humanStepNote => config.requiresSmsOtp
      ? 'Alanlar doldurulduktan sonra fotoğrafı ekleyip görseldeki güvenlik kodunu ve SMS doğrulamasını tamamlayın, ardından "Başvuru Oluştur"a basın.'
      : 'Alanlar doldurulduktan sonra fotoğrafı ekleyip görseldeki güvenlik kodunu yazın ve "Başvuru Oluştur"a basın.';

  static String _monthNumberPadded(String rawMonth) {
    final folded = TurkishValidators.foldToAsciiUpper(rawMonth);
    for (var i = 0; i < TurkishValidators.turkishMonths.length; i++) {
      if (TurkishValidators.foldToAsciiUpper(
            TurkishValidators.turkishMonths[i],
          ) ==
          folded) {
        return (i + 1).toString().padLeft(2, '0');
      }
    }
    final parsed = int.tryParse(rawMonth.trim());
    if (parsed != null && parsed >= 1 && parsed <= 12) {
      return parsed.toString().padLeft(2, '0');
    }
    return '';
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
    final expandedStreet =
        GeoUtils.expandTurkishStreetAbbreviations(rawStreet);

    final dayNum = int.tryParse(profile.birthDay.trim());
    final dayPadded = (dayNum != null && dayNum >= 1 && dayNum <= 31)
        ? dayNum.toString().padLeft(2, '0')
        : '';
    final monthNum = _monthNumberPadded(profile.birthMonth);
    final yearRaw = profile.birthYear.trim();
    final birthDate =
        (dayPadded.isNotEmpty && monthNum.isNotEmpty && yearRaw.length == 4)
            ? '$dayPadded.$monthNum.$yearRaw'
            : '';

    final incidentParts = [
      if (neighborhood.isNotEmpty) '$neighborhood Mahallesi',
      expandedStreet,
      if (draft.doorNo.trim().isNotEmpty) 'No: ${draft.doorNo.trim()}',
      draft.extraAddress.trim(),
    ].where((p) => p.isNotEmpty).toList();

    return {
      'portalName': displayName,
      'isWebForm': config.isWebForm,
      'requiresSmsOtp': config.requiresSmsOtp,
      'contentType': template.municipalContentType,
      'firstName': profile.firstName.trim(),
      'lastName': profile.lastName.trim(),
      'identityNumber': profile.identityNumber.trim(),
      'birthDay': profile.birthDay.trim(),
      'birthDayPadded': dayPadded,
      'birthMonth': profile.birthMonth.trim(),
      'birthMonthNumber': monthNum,
      'birthYear': yearRaw,
      'birthDate': birthDate,
      'phone': phone,
      'email': profile.email.trim(),
      'neighborhood': neighborhood,
      'incidentAddress': incidentParts.join(', '),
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
