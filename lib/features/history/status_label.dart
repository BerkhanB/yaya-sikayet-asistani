import 'package:material_ui/material_ui.dart';

import '../../domain/models/complaint_record.dart';
import '../shared/app_widgets.dart';

/// State of an application, always written and never shown by colour alone.
class StatusLabel extends StatelessWidget {
  final ComplaintStatus status;

  const StatusLabel(this.status, {super.key});

  static String textOf(ComplaintStatus status) => switch (status) {
        ComplaintStatus.draft => 'Taslak',
        ComplaintStatus.submitted => 'Açık',
        ComplaintStatus.resolved => 'Çözüldü',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (background, foreground) = switch (status) {
      ComplaintStatus.draft => NoticeTone.attention,
      ComplaintStatus.submitted => NoticeTone.info,
      ComplaintStatus.resolved => NoticeTone.success,
    }
        .colors(theme.colorScheme);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(
          textOf(status),
          style: theme.textTheme.labelLarge?.copyWith(color: foreground),
        ),
      ),
    );
  }
}
