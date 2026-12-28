import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/app_theme.dart';
import '../../data/history/history_search.dart';
import '../../domain/models/complaint_record.dart';
import '../shared/app_widgets.dart';
import '../shared/saved_photos.dart';
import 'incident_page.dart';
import 'status_label.dart';

/// Earlier complaints as short cards; everything else is on [IncidentPage].
class HistoryScreen extends StatefulWidget {
  final AppController controller;

  /// Card of the complaint that is not sent yet; null when there is none.
  final Widget? unfinished;
  final ValueChanged<ComplaintRecord> onReuseRecord;

  const HistoryScreen({
    super.key,
    required this.controller,
    required this.onReuseRecord,
    this.unfinished,
  });

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  String _query = '';

  /// Null shows every state.
  ComplaintStatus? _status;

  AppController get _controller => widget.controller;

  String _topic(ComplaintRecord record) =>
      _controller.topicLabel(record.templateId) ?? record.templateTitle;

  void _open(ComplaintRecord record) => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => IncidentPage(
            controller: _controller,
            recordId: record.id,
            onReuse: widget.onReuseRecord,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final records = [
      for (final r in _controller.history)
        if ((_status == null || r.status == _status) &&
            HistorySearch.matches(r, _query, topicLabel: _topic(r)))
          r,
    ];
    final unfinished = _query.isEmpty &&
            (_status == null || _status == ComplaintStatus.draft)
        ? widget.unfinished
        : null;
    final hasNothing =
        _controller.history.isEmpty && widget.unfinished == null;
    return AppPageBody(
      isLongList: true,
      isUnderCameraButton: true,
      children: [
        TextField(
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            labelText: 'Konu, adres, plaka veya takip no ara',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (text) => setState(() => _query = text.trim()),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final status in [
              null,
              ComplaintStatus.submitted,
              ComplaintStatus.resolved,
              ComplaintStatus.draft,
            ])
              ChoiceChip(
                showCheckmark: false,
                label: Text(
                  status == null ? 'Tümü' : StatusLabel.textOf(status),
                ),
                selected: status == _status,
                onSelected: (_) => setState(() => _status = status),
              ),
          ],
        ),
        if (hasNothing)
          const NoticeCard(
            title: 'Henüz kaydınız yok',
            text:
                'Gönderdiğiniz başvurular bu telefonda şifreli saklanır. Aynı sorunu yeniden bildirirken açık kayıtlarınızdan söz edilir.',
          )
        else if (records.isEmpty && unfinished == null)
          const NoticeCard(
            title: 'Uygun kayıt yok',
            text: 'Aramayı veya seçtiğiniz durumu değiştirin.',
          ),
        ?unfinished,
        for (final record in records) _buildRecord(record),
      ],
    );
  }

  Widget _buildRecord(ComplaintRecord record) {
    final text = Theme.of(context).textTheme;
    final portals = [
      for (final sub in record.submissions)
        _controller.portalRegistry.byId(sub.portalId)?.shortName ??
            sub.portalId,
    ].join(', ');
    return Card(
      // A changed filter must not show another record's picture.
      key: ValueKey(record.id),
      child: InkWell(
        onTap: () => _open(record),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.gap),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CoverPhoto(
                path: record.photoPaths.firstOrNull,
                load: _controller.photoStore.loadPhoto,
              ),
              const SizedBox(width: AppSpacing.gap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_topic(record), style: text.titleMedium),
                    Text('${record.district} • ${record.formattedDate}'),
                    if (portals.isNotEmpty) Text(portals),
                    const SizedBox(height: 6),
                    StatusLabel(record.status),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, semanticLabel: 'Detay'),
            ],
          ),
        ),
      ),
    );
  }
}
