import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../../core/platform/file_bytes_factory.dart';
import '../../data/storage/local_draft_repository.dart';
import '../../domain/models/complaint_record.dart';
import '../history/status_label.dart';
import '../shared/app_widgets.dart';
import '../shared/saved_photos.dart';

/// The complaint that waits to be finished.
class UnfinishedCard extends StatelessWidget {
  final SavedDraftEntry entry;

  /// Null while no topic has been chosen.
  final String? topic;
  final VoidCallback onContinue;
  final VoidCallback onDelete;

  const UnfinishedCard({
    super.key,
    required this.entry,
    required this.topic,
    required this.onContinue,
    required this.onDelete,
  });

  static String _age(DateTime savedAt) {
    final minutes = DateTime.now().difference(savedAt).inMinutes;
    if (minutes < 1) return 'az önce';
    if (minutes < 60) return '$minutes dk önce';
    return '${minutes ~/ 60} saat önce';
  }

  @override
  Widget build(BuildContext context) {
    final draft = entry.draft;
    final photo = draft.photoPaths.firstOrNull;
    final place = [
      draft.neighborhood,
      draft.district,
    ].where((part) => part.isNotEmpty).join(', ');
    return AppPanel(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (photo != null) ...[
              CoverPhoto(
                path: photo,
                load: (path, {required maxSide}) => readLocalFileBytes(path),
              ),
              const SizedBox(width: AppSpacing.gap),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    topic ?? 'Konu henüz seçilmedi',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (place.isNotEmpty) Text(place),
                  Text('Son değişiklik: ${_age(entry.savedAt)}'),
                  const SizedBox(height: 6),
                  const StatusLabel(ComplaintStatus.draft),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.gap),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(onPressed: onContinue, child: const Text('Devam et')),
            OutlinedButton(onPressed: onDelete, child: const Text('Sil')),
          ],
        ),
      ],
    );
  }
}
