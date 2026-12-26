import '../domain/models/complaint_draft.dart';
import '../domain/models/complaint_template.dart';
import '../domain/models/user_profile.dart';
import 'portal_adapter.dart';

/// Zero-login, zero-CAPTCHA WhatsApp handoff adapter for municipalities that
/// offer official WhatsApp complaint/tip lines (e.g. İBB 153 WhatsApp).
class WhatsAppPortalAdapter extends PortalAdapter {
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

  Uri buildLaunchUri({
    required UserProfile profile,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
    bool includePrefilledText = true,
  }) {
    if (!includePrefilledText) {
      return Uri.parse('https://wa.me/$whatsappPhone');
    }
    var summary = buildClipboardSummary(
      profile: profile,
      draft: draft,
      template: template,
    );
    if (summary.length > 1500) {
      summary = summary.substring(0, 1500).trimRight();
    }
    return Uri.https('wa.me', '/$whatsappPhone', {'text': summary});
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
