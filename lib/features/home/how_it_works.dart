import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../shared/app_widgets.dart';

/// What happens in a complaint; shown on the first start and under Yardım.
class HowItWorks extends StatelessWidget {
  static const _steps = [
    'Fotoğrafı çekin',
    'Bulunan bilgileri kontrol edin',
    'Resmi sitede kendiniz gönderin',
  ];

  /// Closes it for good; null where it always stays.
  final VoidCallback? onDone;

  const HowItWorks({super.key, this.onDone});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AppPanel(
      children: [
        const PartHeader('Nasıl çalışır?'),
        const Text('Kaldırımlar herkes için.'),
        for (final (index, step) in _steps.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: colors.secondaryContainer,
                  foregroundColor: colors.onSecondaryContainer,
                  child: Text('${index + 1}'),
                ),
                const SizedBox(width: AppSpacing.gap),
                Expanded(child: Text(step)),
              ],
            ),
          ),
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text(
            'Bu uygulama resmi bir devlet uygulaması değildir. Acil durumda 112\'yi arayın.',
          ),
        ),
        if (onDone != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: onDone, child: const Text('Anladım')),
          ),
      ],
    );
  }
}
