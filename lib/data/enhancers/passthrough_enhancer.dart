import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_template.dart';
import '../../domain/services/service_interfaces.dart';

/// Phase 1 passive AI hook: keeps the TextEnhancerService contract wired
/// while AI handoff (ChatGPT/Claude/Gemini) remains disabled until Phase 3.
class PassthroughEnhancer implements TextEnhancerService {
  const PassthroughEnhancer();

  @override
  bool get isEnabled => false;

  @override
  String get providerName => 'Devre Dışı (Şablon Modu)';

  @override
  Future<String> enhance({
    required ComplaintTemplate template,
    required ComplaintDraft draft,
    required String baseText,
  }) async {
    return baseText;
  }
}
