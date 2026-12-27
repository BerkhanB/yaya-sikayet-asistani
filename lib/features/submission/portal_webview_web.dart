import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_controller.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_record.dart';
import '../../domain/models/complaint_template.dart';
import '../../portals/portal_adapter.dart';
import '../../portals/whatsapp_adapter.dart';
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

  Future<void> _copyDescription() async {
    final summary = _currentPortal.buildClipboardSummary(
      profile: widget.controller.profile,
      draft: widget.draft,
      template: widget.template,
    );
    await Clipboard.setData(ClipboardData(text: summary));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Şikayet metni panoya kopyalandı.')),
    );
  }

  Future<void> _openPortal({bool includePrefilledText = true}) async {
    final portal = _currentPortal;
    if (portal is WhatsAppPortalAdapter) {
      final plan = portal.prepareLaunch(
        profile: widget.controller.profile,
        draft: widget.draft,
        template: widget.template,
        includePrefilledText: includePrefilledText,
      );
      await Clipboard.setData(ClipboardData(text: plan.fullMessage));
      await launchUrl(plan.uri, mode: LaunchMode.externalApplication);
      if (mounted && plan.omittedPrefillDueToLength) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Metin ${WhatsAppPortalAdapter.maxPrefillLength} karakterden uzun olduğu için kesilmedi: tam metin panoya kopyalandı, sohbete yapıştırın.',
            ),
          ),
        );
      }
      return;
    }
    await launchUrl(
      Uri.parse(portal.entryUrl),
      mode: LaunchMode.externalApplication,
    );
  }

  Future<void> _confirmExit() async {
    final hasPartial =
        _completedPortalIds.isNotEmpty && _remainingPortalIds.isNotEmpty;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          hasPartial
              ? 'Gönderimden Çıkılsın mı?'
              : 'Portal Ekranından Çıkılsın mı?',
        ),
        content: Text(
          hasPartial
              ? 'Kalan kurum(lar) henüz kaydedilmedi. Çıkarsanız taslağınız ve fotoğraflarınız kalan kurum(lar) için korunacak ve aynı olayla devam edebileceksiniz.'
              : 'Bu başvuru henüz geçmişe kaydedilmedi. Çıkmak istediğinize emin misiniz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Kal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(hasPartial ? 'Taslağı Koruyarak Çık' : 'Çık'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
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
    final photoWarn = widget.controller.lastPhotoPersistWarning;
    if (photoWarn != null && photoWarn.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(photoWarn)),
      );
      widget.controller.lastPhotoPersistWarning = null;
    }
    if (_index + 1 < widget.portals.length) {
      setState(() => _index++);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Geçmişe kaydedildi. Sıradaki kurum: ${_currentPortal.displayName}',
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Olay ve başvuru geçmişinize kaydedildi.')),
      );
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
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            '${portal.displayName} (${_index + 1}/${widget.portals.length})',
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_saveError != null)
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _saveError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            Card(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  portal.isWhatsAppChannel
                      ? portal.humanStepNote
                      : 'Web Hafif Modu: Tarayıcı güvenlik kısıtı nedeniyle resmi formlara otomatik doldurma yalnızca Android/iOS uygulamasında çalışır. Metni tek tıkla kopyalayıp resmi portalı yeni sekmede açabilirsiniz.',
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (copySnippets.isNotEmpty) ...[
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: copySnippets
                    .map(
                      (snippet) => ActionChip(
                        avatar: const Icon(Icons.copy, size: 16),
                        label: Text(snippet.label),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: snippet.text),
                          );
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                '${snippet.label} panoya kopyalandı.',
                              ),
                            ),
                          );
                        },
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),
            ],
            Text(
              'Hazırlanan Şikayet Metni',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).dividerColor),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                portal.buildClipboardSummary(
                  profile: widget.controller.profile,
                  draft: widget.draft,
                  template: widget.template,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _copyDescription,
                    icon: const Icon(Icons.copy),
                    label: const Text('Metni Kopyala'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _openPortal(includePrefilledText: true),
                    icon: Icon(
                      portal.isWhatsAppChannel
                          ? Icons.chat_outlined
                          : Icons.open_in_new,
                    ),
                    label: Text(
                      portal.isWhatsAppChannel
                          ? "WhatsApp'ı Aç"
                          : '${portal.shortName} Aç',
                    ),
                  ),
                ),
              ],
            ),
            if (portal.isWhatsAppChannel) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _openPortal(includePrefilledText: false),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Sohbeti Boş Aç (Bot Menüsü)'),
              ),
            ],
            const SizedBox(height: 24),
            TextField(
              controller: _trackingCtrl,
              decoration: const InputDecoration(
                labelText: 'Takip Numarası (Opsiyonel)',
                hintText: 'Gönderim sonrası verilen numarayı girebilirsiniz',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => _saveToHistory(ComplaintStatus.submitted),
              icon: const Icon(Icons.check_circle_outline),
              label: Text(
                _index + 1 < widget.portals.length
                    ? 'Gönderdim — Sıradaki Kuruma Geç'
                    : 'Gönderdim — Geçmişe Kaydet',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
