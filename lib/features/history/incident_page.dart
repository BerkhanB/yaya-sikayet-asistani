import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_controller.dart';
import '../../domain/models/complaint_record.dart';
import '../shared/app_widgets.dart';
import '../shared/dialogs.dart';
import '../shared/saved_photos.dart';
import 'status_label.dart';

/// Everything about one earlier complaint and what can be done with it.
class IncidentPage extends StatelessWidget {
  final AppController controller;
  final String recordId;
  final ValueChanged<ComplaintRecord> onReuse;

  const IncidentPage({
    super.key,
    required this.controller,
    required this.recordId,
    required this.onReuse,
  });

  String _portalName(PortalSubmission sub) =>
      controller.portalRegistry.byId(sub.portalId)?.shortName ?? sub.portalId;

  Future<void> _editTracking(
    BuildContext context,
    ComplaintRecord record,
    PortalSubmission sub,
  ) async {
    final saved = await askText(
      context,
      title: '${_portalName(sub)} takip numarası',
      label: 'Takip numarası',
      confirm: 'Kaydet',
      initial: sub.trackingNumber,
    );
    if (saved == null) return;
    await controller.updateHistoryRecord(
      record.upsertSubmission(sub.copyWith(trackingNumber: saved)),
    );
  }

  Future<void> _toggleResolved(ComplaintRecord record, PortalSubmission sub) =>
      controller.updateHistoryRecord(
        record.upsertSubmission(
          sub.copyWith(
            status: sub.status == ComplaintStatus.resolved
                ? ComplaintStatus.submitted
                : ComplaintStatus.resolved,
          ),
        ),
      );

  void _lookUp(BuildContext context, PortalSubmission sub, String url) {
    final trackingNo = sub.trackingNumber.trim();
    if (trackingNo.isNotEmpty) {
      copyText(context, trackingNo, message: 'Takip no kopyalandı: $trackingNo');
    }
    launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  Future<void> _delete(BuildContext context, ComplaintRecord record) async {
    final confirmed = await askYesNo(
      context,
      title: 'Bu kayıt silinsin mi?',
      message:
          'Kayıt ve uygulamadaki fotoğrafları bu telefondan kalıcı olarak silinir. Kuruma yaptığınız başvuru silinmez.',
      yes: 'Sil',
      no: 'Vazgeç',
    );
    if (confirmed != true || !context.mounted) return;
    Navigator.of(context).pop();
    await controller.deleteHistoryRecord(record.id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final record =
              controller.history.where((r) => r.id == recordId).firstOrNull;
          return AppPage(
            title: 'Başvuru detayı',
            children: [if (record != null) ..._buildRecord(context, record)],
          );
        },
      );

  List<Widget> _buildRecord(BuildContext context, ComplaintRecord record) {
    final text = Theme.of(context).textTheme;
    return [
      AppPanel(
        children: [
          Text(
            controller.topicLabel(record.templateId) ?? record.templateTitle,
            style: text.titleLarge,
          ),
          Text('${record.formattedDate} • ${record.shortLocation}'),
          if (record.plates.isNotEmpty)
            Text('Plaka: ${record.plates.join(", ")}'),
          if (record.photoPaths.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SavedPhotos(
                paths: record.photoPaths,
                load: controller.photoStore.loadPhoto,
              ),
            ),
        ],
      ),
      for (final sub in record.submissions)
        _buildSubmission(context, record, sub),
      AppPanel(
        children: [
          const PartHeader('Başvuru metni'),
          ExpandableText(record.description),
        ],
      ),
      Wrap(
        spacing: 8,
        children: [
          for (final (icon, label, onPressed) in [
            (
              Icons.replay,
              'Yeniden kullan',
              () {
                Navigator.of(context).pop();
                onReuse(record);
              },
            ),
            (
              Icons.copy,
              'Metni kopyala',
              () => copyText(
                    context,
                    record.description,
                    message: 'Metin kopyalandı.',
                  ),
            ),
            (Icons.delete_outline, 'Sil', () => _delete(context, record)),
          ])
            ActionChip(
              avatar: Icon(icon, size: 18),
              label: Text(label),
              onPressed: onPressed,
            ),
        ],
      ),
    ];
  }

  /// One institution this incident was sent to.
  Widget _buildSubmission(
    BuildContext context,
    ComplaintRecord record,
    PortalSubmission sub,
  ) {
    final isResolved = sub.status == ComplaintStatus.resolved;
    final trackingUrl =
        controller.portalRegistry.byId(sub.portalId)?.trackingUrl?.trim() ?? '';
    return AppPanel(
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              _portalName(sub),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            StatusLabel(sub.status),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          sub.trackingNumber.isEmpty
              ? 'Takip numarası girilmedi'
              : 'Takip no: ${sub.trackingNumber}',
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (icon, label, onPressed) in [
              (
                isResolved ? Icons.hourglass_bottom : Icons.check_circle_outline,
                isResolved ? 'Açık yap' : 'Çözüldü işaretle',
                () => _toggleResolved(record, sub),
              ),
              (
                Icons.tag,
                'Takip numarası',
                () => _editTracking(context, record, sub),
              ),
              if (trackingUrl.isNotEmpty)
                (
                  Icons.search,
                  'Sorgula',
                  () => _lookUp(context, sub, trackingUrl),
                ),
              (
                Icons.copy_outlined,
                'Gönderilen metin',
                () => copyText(
                      context,
                      sub.submittedDescription.trim().isNotEmpty
                          ? sub.submittedDescription.trim()
                          : record.description,
                      message: '${_portalName(sub)} metni kopyalandı.',
                    ),
              ),
            ])
              ActionChip(
                avatar: Icon(icon, size: 18),
                label: Text(label),
                onPressed: onPressed,
              ),
          ],
        ),
      ],
    );
  }
}
