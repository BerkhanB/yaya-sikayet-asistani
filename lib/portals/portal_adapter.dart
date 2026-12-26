import '../core/validators/turkish_validators.dart';
import '../domain/models/complaint_draft.dart';
import '../domain/models/complaint_template.dart';
import '../domain/models/user_profile.dart';

enum PortalRole {
  districtMunicipality,
  metropolitanMunicipality,
  nationalEmergency,
  nationalPortal,
}

enum PortalAuthMode { none, edevletManual, smsManual }

enum PortalVerificationMode {
  none,
  recaptchaV2,
  hcaptcha,
  turnstile,
  smsOtp,
  recaptchaAndSmsOtp,
  imageCaptcha,
  imageCaptchaAndSmsOtp,
}

enum PortalFillCapability { webViewAutofill, guidedCopyPaste, whatsappHandoff }

class PortalCopySnippet {
  final String label;
  final String text;

  const PortalCopySnippet({required this.label, required this.text});
}

class PortalCoverage {
  /// null = national coverage (e.g. 112 İhbar Web, CİMER)
  final String? city;

  /// null = city-wide coverage (e.g. İBB 153)
  final String? district;

  const PortalCoverage({this.city, this.district});

  bool matchesLocation({String? city, String? district}) {
    if (this.city == null) return true;
    if (city == null || city.trim().isEmpty) return true;
    if (TurkishValidators.foldToAsciiUpper(this.city!) !=
        TurkishValidators.foldToAsciiUpper(city)) {
      return false;
    }
    if (this.district == null) return true;
    if (district == null || district.trim().isEmpty) return true;
    return TurkishValidators.foldToAsciiUpper(this.district!) ==
        TurkishValidators.foldToAsciiUpper(district);
  }
}

/// Unified contract for all municipal, 112, CIMER, and official portal adapters.
abstract class PortalAdapter {
  const PortalAdapter();

  String get id;
  String get displayName;
  String get shortName;
  String get entryUrl;
  String? get trackingUrl;

  /// Strict HTTPS hostnames where autofill JS and file selection are permitted.
  Set<String> get allowedHostnames;

  /// HTTPS hostnames allowed for main-frame navigation ONLY during manual
  /// authentication flows (e.g. İBB Hesabım, e-Devlet). JS autofill, bridge
  /// messages, and file selection remain strictly blocked on these hosts.
  Set<String> get authHostnames => const {};

  PortalRole get role;
  PortalCoverage get coverage;
  PortalAuthMode get authMode;
  PortalVerificationMode get verificationMode;
  PortalFillCapability get fillCapability;

  /// Optional digits-only WhatsApp number with country code (e.g. `905521530034`).
  String? get whatsappPhone => null;

  bool get isWhatsAppChannel =>
      fillCapability == PortalFillCapability.whatsappHandoff;

  /// Asset path of the JS autofill script exposing `window.__sikayetAutofill(payload)`.
  String get autofillScriptAsset;

  bool get supportsAssistedJsFill =>
      autofillScriptAsset.trim().isNotEmpty && !isWhatsAppChannel;

  bool get autoRunAutofillOnLoad =>
      supportsAssistedJsFill && authMode == PortalAuthMode.none;

  /// Optional 1-tap clipboard snippets for manual-auth / guided copy-paste portals.
  List<PortalCopySnippet> buildCopySnippets({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
  }) =>
      const [];

  /// Portal-enforced final description length limits.
  int get minDescriptionLength;
  int get maxDescriptionLength;

  /// Human-readable instruction shown to the user above the WebView.
  String get humanStepNote;

  Map<String, dynamic> buildFillPayload({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
  });

  String buildClipboardSummary({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
  });
}
