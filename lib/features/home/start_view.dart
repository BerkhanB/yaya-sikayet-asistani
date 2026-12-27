import 'package:material_ui/material_ui.dart';

/// First screen: the camera button in the bottom bar is the one main way to
/// start; starting without a photo is the second choice.
class StartView extends StatelessWidget {
  /// Warnings and the unfinished-complaint question, shown above the rest.
  final Widget banners;
  final VoidCallback onStartWithoutPhoto;

  const StartView({
    super.key,
    required this.banners,
    required this.onStartWithoutPhoto,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        // Keeps the last button clear of the round camera button.
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (constraints.maxHeight - 60).clamp(0, double.infinity),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              banners,
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Column(
                  children: [
                    Text(
                      'Sorunun fotoğrafını çekin',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Aşağıdaki kamera düğmesine dokunun. Yeni fotoğraf çekebilir veya galerinizden seçebilirsiniz.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
              Column(
                children: [
                  Text(
                    'Fotoğrafınız yok mu?',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: onStartWithoutPhoto,
                    child: const Text('Fotoğrafsız bildir'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
