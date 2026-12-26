import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_controller.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_record.dart';
import '../../domain/models/complaint_template.dart';
import '../../portals/portal_adapter.dart';
import '../../portals/whatsapp_adapter.dart';

/// Web lightweight mode fallback screen (Copy Text & Open Official Portal).
class PortalSubmissionScreen extends StatefulWidget {
  final AppController controller;
  final List<PortalAdapter> portals;
  final ComplaintDraft draft;
  final ComplaintTemplate template;

  const PortalSubmissionScreen({
    super.key,
    required this.controller,
    required this.portals,
    required this.draft,
    required this.template,
  });

  @override
  State<PortalSubmissionScreen> createState() => _PortalSubmissionScreenState();
}

class _PortalSubmissionScreenState extends State<PortalSubmissionScreen> {
  late final String _incidentId;
  int _index = 0;
  bool _savedAny = false;
  final _trackingCtrl = TextEditingController();

  PortalAdapter get _currentPortal => widget.portals[_index];

  @override
  void initState() {
    super.initState();
    _incidentId = 'inc_${DateTime.now().millisecondsSinceEpoch}';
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

  Future<void> _saveToHistory(ComplaintStatus status) async {
    await widget.controller.recordIncidentSubmission(
      incidentId: _incidentId,
      draft: widget.draft,
      template: widget.template,
      portalId: _currentPortal.id,
      trackingNumber: _trackingCtrl.text.trim(),
      status: status,
    );
    _savedAny = true;
    _trackingCtrl.clear();

    if (!mounted) return;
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
      Navigator.of(context).pop(true);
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
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_savedAny);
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
