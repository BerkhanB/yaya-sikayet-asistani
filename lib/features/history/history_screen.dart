import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_controller.dart';
import '../../domain/models/complaint_record.dart';

class HistoryScreen extends StatelessWidget {
  final AppController controller;
  final ValueChanged<ComplaintRecord> onReuseRecord;

  const HistoryScreen({
    super.key,
    required this.controller,
    required this.onReuseRecord,
  });

  Future<void> _editSubmissionTracking(
    BuildContext context,
    ComplaintRecord record,
    PortalSubmission sub,
  ) async {
    final ctrl = TextEditingController(text: sub.trackingNumber);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          '${controller.portalRegistry.byId(sub.portalId)?.shortName ?? sub.portalId} — Takip No',
        ),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Takip No',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (saved != null) {
      final updated = record.upsertSubmission(
        sub.copyWith(trackingNumber: saved),
      );
      await controller.updateHistoryRecord(updated);
    }
  }

  Future<void> _exportJson(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Yedekleme Uyarısı'),
        content: const Text(
          'Şikayet geçmişi (adres, plaka ve açıklamalar) JSON olarak panoya kopyalanacaktır. Kişisel gizliliğiniz için bu veriyi yalnızca güvenli kişisel yedek alanınıza yapıştırın.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Panoya Kopyala'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final json = await controller.exportHistoryJson();
    await Clipboard.setData(ClipboardData(text: json));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Şikayet geçmişi JSON olarak panoya kopyalandı.'),
      ),
    );
  }

  Future<void> _importJson(BuildContext context) async {
    final ctrl = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Geçmiş İçe Aktar (JSON)'),
        content: TextField(
          controller: ctrl,
          maxLines: 6,
          decoration: const InputDecoration(
            hintText: 'JSON yedeğini buraya yapıştırın...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('İçe Aktar'),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (raw == null || raw.isEmpty) return;
    try {
      final count = await controller.importHistoryJson(raw);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$count yeni olay içe aktarıldı.')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Geçersiz JSON: $e')),
      );
    }
  }

  String _statusLabel(ComplaintStatus status) {
    switch (status) {
      case ComplaintStatus.draft:
        return 'Taslak';
      case ComplaintStatus.submitted:
        return 'Açık';
      case ComplaintStatus.resolved:
        return 'Çözüldü';
    }
  }

  @override
  Widget build(BuildContext context) {
    final records = controller.history;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          // Wraps on narrow phones and with large text.
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(
                  'Kayıtlı Olaylar (${records.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              TextButton.icon(
                onPressed: () => _exportJson(context),
                icon: const Icon(Icons.download_outlined, size: 18),
                label: const Text('Yedekle'),
              ),
              TextButton.icon(
                onPressed: () => _importJson(context),
                icon: const Icon(Icons.upload_outlined, size: 18),
                label: const Text('Al'),
              ),
            ],
          ),
        ),
        Expanded(
          child: records.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Henüz kayıtlı olayınız yok.\nGönderdiğiniz başvurular cihazınızda şifreli saklanır ve açık kayıtlar yeni şikayetlerde otomatik atıf önerir.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                  itemCount: records.length,
                  itemBuilder: (_, idx) {
                    final rec = records[idx];

                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              rec.templateTitle,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${rec.formattedDate} • ${rec.shortLocation}'
                              '${rec.photoPaths.isNotEmpty ? ' • ${rec.photoPaths.length} fotoğraf' : ''}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            if (rec.plates.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  'Plaka: ${rec.plates.join(", ")}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            const SizedBox(height: 6),
                            Text(
                              rec.description,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 8),
                            // Linked portal submissions under this incident
                            ...rec.submissions.map((sub) {
                              final portal =
                                  controller.portalRegistry.byId(sub.portalId);
                              final isResolved =
                                  sub.status == ComplaintStatus.resolved;
                              return Container(
                                margin: const EdgeInsets.only(bottom: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest
                                      .withValues(alpha: 0.5),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${portal?.shortName ?? sub.portalId}'
                                        ' • ${_statusLabel(sub.status)}'
                                        '${sub.trackingNumber.isNotEmpty ? ' • #${sub.trackingNumber}' : ''}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Kuruma Gönderilen Metni Kopyala',
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(Icons.copy_outlined, size: 17),
                                      onPressed: () {
                                        final text = sub
                                                .submittedDescription
                                                .trim()
                                                .isNotEmpty
                                            ? sub.submittedDescription.trim()
                                            : rec.description;
                                        Clipboard.setData(
                                          ClipboardData(text: text),
                                        );
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              '${portal?.shortName ?? sub.portalId} metni kopyalandı.',
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                    IconButton(
                                      tooltip: 'Takip No Düzenle',
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(Icons.tag, size: 18),
                                      onPressed: () => _editSubmissionTracking(
                                        context,
                                        rec,
                                        sub,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: isResolved
                                          ? 'Açık Yap'
                                          : 'Çözüldü İşaretle',
                                      visualDensity: VisualDensity.compact,
                                      icon: Icon(
                                        isResolved
                                            ? Icons.check_circle
                                            : Icons.hourglass_bottom,
                                        size: 18,
                                      ),
                                      onPressed: () {
                                        final updated = rec.upsertSubmission(
                                          sub.copyWith(
                                            status: isResolved
                                                ? ComplaintStatus.submitted
                                                : ComplaintStatus.resolved,
                                          ),
                                        );
                                        controller.updateHistoryRecord(updated);
                                      },
                                    ),
                                    if (portal?.trackingUrl != null &&
                                        portal!.trackingUrl!
                                            .trim()
                                            .isNotEmpty)
                                      IconButton(
                                        tooltip: 'Sorgula',
                                        visualDensity: VisualDensity.compact,
                                        icon: const Icon(Icons.search, size: 18),
                                        onPressed: () {
                                          final trackingNo =
                                              sub.trackingNumber.trim();
                                          if (trackingNo.isNotEmpty) {
                                            Clipboard.setData(
                                              ClipboardData(text: trackingNo),
                                            );
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  'Takip no kopyalandı: $trackingNo',
                                                ),
                                              ),
                                            );
                                          }
                                          launchUrl(
                                            Uri.parse(portal.trackingUrl!),
                                            mode:
                                                LaunchMode.externalApplication,
                                          );
                                        },
                                      ),
                                  ],
                                ),
                              );
                            }),
                            Wrap(
                              spacing: 6,
                              children: [
                                ActionChip(
                                  avatar: const Icon(Icons.replay, size: 16),
                                  label: const Text('Yeniden Kullan'),
                                  onPressed: () => onReuseRecord(rec),
                                ),
                                ActionChip(
                                  avatar: const Icon(Icons.copy, size: 16),
                                  label: const Text('Metni Kopyala'),
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(text: rec.description),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Metin kopyalandı.'),
                                      ),
                                    );
                                  },
                                ),
                                ActionChip(
                                  avatar: const Icon(
                                    Icons.delete_outline,
                                    size: 16,
                                  ),
                                  label: const Text('Sil'),
                                  onPressed: () =>
                                      controller.deleteHistoryRecord(rec.id),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
