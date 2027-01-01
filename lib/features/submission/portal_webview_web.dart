import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_controller.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_record.dart';
import '../../domain/models/complaint_template.dart';
import '../../portals/portal_adapter.dart';
import '../../portals/portal_description.dart';
import '../../portals/whatsapp_adapter.dart';
import '../shared/app_widgets.dart';
import '../shared/dialogs.dart';
import 'portal_submission_parts.dart';
import 'portal_submission_result.dart';

/// Web lightweight mode fallback screen (Copy Text & Open Official Portal).
class PortalSubmissionScreen extends StatefulWidget {
  final AppController controller;
  final List<PortalAdapter> portals;
  final ComplaintDraft draft;
  final ComplaintTemplate template;
  final String? existingIncidentId;

  const PortalSubmissionScreen({
    super.key,
    required this.controller,
    required this.portals,
    required this.draft,
    required this.template,
    this.existingIncidentId,
  });

  @override
  State<PortalSubmissionScreen> createState() => _PortalSubmissionScreenState();
}

class _PortalSubmissionScreenState extends State<PortalSubmissionScreen> {
  late final String _incidentId;
  final List<String> _completedPortalIds = [];
  int _index = 0;
  String? _saveError;
  final _trackingCtrl = TextEditingController();

  PortalAdapter get _currentPortal => widget.portals[_index];

  List<String> get _remainingPortalIds => widget.portals
      .map((p) => p.id)
      .where((id) => !_completedPortalIds.contains(id))
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    _incidentId = widget.existingIncidentId ??
        'inc_${DateTime.now().millisecondsSinceEpoch}';
  }

  @override
  void dispose() {
    _trackingCtrl.dispose();
    super.dispose();
  }

  Future<void> _copyDescription() => copyText(
        context,
        _summary,
        message: 'Şikayet metni panoya kopyalandı.',
      );

  String get _summary => _currentPortal.buildClipboardSummary(
        profile: widget.controller.profile,
        draft: widget.draft,
        template: widget.template,
      );

  Future<void> _openPortal({bool includePrefilledText = true}) async {
    final portal = _currentPortal;
    if (portal is WhatsAppPortalAdapter) {
      return openWhatsAppChat(
        context,
        portal: portal,
        controller: widget.controller,
        draft: widget.draft,
        template: widget.template,
        includePrefilledText: includePrefilledText,
      );
    }
    await launchUrl(
      Uri.parse(portal.entryUrl),
      mode: LaunchMode.externalApplication,
    );
  }

  Future<void> _confirmExit() async {
    final confirmed = await confirmPortalExit(
      context,
      unsent: _completedPortalIds.isEmpty ? 0 : _remainingPortalIds.length,
    );
    if (!confirmed || !mounted) return;
    Navigator.of(context).pop(
      PortalSubmissionResult(
        incidentId: _incidentId,
        completedPortalIds: List.unmodifiable(_completedPortalIds),
        remainingPortalIds: _remainingPortalIds,
      ),
    );
  }

  Future<void> _saveToHistory(ComplaintStatus status) async {
    try {
      await widget.controller.recordIncidentSubmission(
        incidentId: _incidentId,
        draft: widget.draft,
        template: widget.template,
        portalId: _currentPortal.id,
        trackingNumber: _trackingCtrl.text.trim(),
        status: status,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saveError = 'Başvuru geçmişe kaydedilemedi: $e';
      });
      return;
    }

    _saveError = null;
    if (!_completedPortalIds.contains(_currentPortal.id)) {
      _completedPortalIds.add(_currentPortal.id);
    }
    _trackingCtrl.clear();

    if (!mounted) return;
    showPhotoSaveWarning(context, widget.controller);
    if (_index + 1 < widget.portals.length) {
      setState(() => _index++);
      showMessage(
        context,
        'Geçmişe kaydedildi. Sıradaki kurum: ${_currentPortal.displayName}',
      );
    } else {
      showMessage(context, 'Olay ve başvuru geçmişinize kaydedildi.');
      Navigator.of(context).pop(
        PortalSubmissionResult(
          incidentId: _incidentId,
          completedPortalIds: List.unmodifiable(_completedPortalIds),
          remainingPortalIds: const [],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final portal = _currentPortal;
    final copySnippets = portal.buildCopySnippets(
      profile: widget.controller.profile,
      draft: widget.draft,
      template: widget.template,
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) await _confirmExit();
      },
      child: MessagePlace(
        hasButton: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              '${portal.displayName} (${_index + 1}/${widget.portals.length})',
            ),
          ),
          body: AppPageBody(
            bottom: FilledButton(
              onPressed: () => _saveToHistory(ComplaintStatus.submitted),
              child: Text(
                _index + 1 < widget.portals.length
                    ? 'Gönderdim — Sıradaki kuruma geç'
                    : 'Gönderdim — Geçmişe kaydet',
              ),
            ),
            children: [
              if (widget.portals.length > 1)
                PortalProgress(portals: widget.portals, current: _index),
              if (_saveError case final error?)
                NoticeCard(tone: NoticeTone.error, title: error),
              if (portal.warning case final warning?)
                NoticeCard(tone: NoticeTone.attention, title: warning),
              NoticeCard(
                text: portal.isWhatsAppChannel
                    ? portal.humanStepNote
                    : 'Web hafif modu: Tarayıcı güvenlik kısıtı nedeniyle resmi formlara otomatik doldurma yalnızca Android/iOS uygulamasında çalışır. Metni tek tıkla kopyalayıp resmi portalı yeni sekmede açabilirsiniz.',
              ),
              if (copySnippets.isNotEmpty) CopySnippetChips(copySnippets),
              const PageQuestion('Hazırlanan şikayet metni'),
              TextFrame(_summary),
              FilledButton.icon(
                onPressed: _copyDescription,
                icon: const Icon(Icons.copy),
                label: const Text('Metni kopyala'),
              ),
              OutlinedButton.icon(
                onPressed: _openPortal,
                icon: Icon(
                  portal.isWhatsAppChannel
                      ? Icons.chat_outlined
                      : Icons.open_in_new,
                ),
                label: Text(
                  portal.isWhatsAppChannel
                      ? "WhatsApp'ı aç"
                      : '${portal.shortName} sitesini aç',
                ),
              ),
              if (portal.isWhatsAppChannel)
                OutlinedButton.icon(
                  onPressed: () => _openPortal(includePrefilledText: false),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Sohbeti boş aç (bot menüsü)'),
                ),
              TextField(
                controller: _trackingCtrl,
                decoration: const InputDecoration(
                  labelText: 'Takip numarası (isteğe bağlı)',
                  hintText: 'Gönderim sonrası verilen numarayı girebilirsiniz',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
