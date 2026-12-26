import '../domain/models/complaint_draft.dart';
import '../domain/models/complaint_template.dart';
import '../domain/models/user_profile.dart';
import 'portal_adapter.dart';

class WhatsAppLaunchPlan {
  final Uri uri;
  final String fullMessage;

  /// True when [fullMessage] exceeds WhatsApp's safe URL query prefill length
  /// ([WhatsAppPortalAdapter.maxPrefillLength]); in that case the URI opens the
  /// chat cleanly without silently truncating the message so the user pastes
  /// the complete clipboard text instead.
  final bool omittedPrefillDueToLength;

  const WhatsAppLaunchPlan({
    required this.uri,
    required this.fullMessage,
    required this.omittedPrefillDueToLength,
  });
}

/// Zero-login, zero-CAPTCHA WhatsApp handoff adapter for municipalities that
/// offer official WhatsApp complaint/tip lines (e.g. İBB 153 WhatsApp).
class WhatsAppPortalAdapter extends PortalAdapter {
  static const int maxPrefillLength = 1500;

  @override
  final String id;

  @override
  final String displayName;

  @override
  final String shortName;

  @override
  final String whatsappPhone;

  @override
  final PortalCoverage coverage;

  @override
  final PortalRole role;

  final bool botMenuHint;

  const WhatsAppPortalAdapter({
    required this.id,
    required this.displayName,
    required this.shortName,
    required this.whatsappPhone,
    required this.coverage,
    required this.role,
    this.botMenuHint = false,
  });

  @override
  String get entryUrl => 'https://wa.me/$whatsappPhone';

  @override
  String? get trackingUrl => null;

  @override
  Set<String> get allowedHostnames => const {'wa.me'};

  @override
  PortalAuthMode get authMode => PortalAuthMode.none;

  @override
  PortalVerificationMode get verificationMode => PortalVerificationMode.none;

  @override
  PortalFillCapability get fillCapability =>
      PortalFillCapability.whatsappHandoff;

  @override
  String get autofillScriptAsset => '';

  @override
  int get minDescriptionLength => 10;

  @override
  int get maxDescriptionLength => 4000;

  @override
  String get humanStepNote => botMenuHint
      ? 'Bu hat otomatik bot menüsüyle çalışabilir. Metni kopyalayıp WhatsApp sohbetini açın; menüde "Açıklama" istendiğinde metni yapıştırın ve fotoğrafı ekleyin.'
      : 'Metni kopyalayıp WhatsApp sohbetini açın, mesajı kontrol edip fotoğrafı ekleyerek gönderin.';

  WhatsAppLaunchPlan prepareLaunch({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
    bool includePrefilledText = true,
  }) {
    final summary = buildClipboardSummary(
      profile: profile,
      draft: draft,
      template: template,
    );
    final baseUri = Uri.parse('https://wa.me/$whatsappPhone');
    if (!includePrefilledText || summary.isEmpty) {
      return WhatsAppLaunchPlan(
        uri: baseUri,
        fullMessage: summary,
        omittedPrefillDueToLength: false,
      );
    }
    if (summary.length > maxPrefillLength) {
      // Never silently truncate user text mid-sentence in the URL query.
      return WhatsAppLaunchPlan(
        uri: baseUri,
        fullMessage: summary,
        omittedPrefillDueToLength: true,
      );
    }
    return WhatsAppLaunchPlan(
      uri: Uri.https('wa.me', '/$whatsappPhone', {'text': summary}),
      fullMessage: summary,
      omittedPrefillDueToLength: false,
    );
  }

  Uri buildLaunchUri({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
    bool includePrefilledText = true,
  }) {
    return prepareLaunch(
      profile: profile,
      draft: draft,
      template: template,
      includePrefilledText: includePrefilledText,
    ).uri;
  }

  @override
  Map<String, dynamic> buildFillPayload({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
  }) {
    return {
      'portalName': displayName,
      'whatsappPhone': whatsappPhone,
      'description': buildClipboardSummary(
        profile: profile,
        draft: draft,
        template: template,
      ),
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
