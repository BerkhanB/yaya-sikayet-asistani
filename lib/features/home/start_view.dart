import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../../domain/models/complaint_template.dart';
import '../quick/quick_topics.dart';
import '../shared/app_widgets.dart';
import 'how_it_works.dart';

/// First screen: one large way to start with a photo, two smaller ones under
/// it, and what the user reports often.
class StartView extends StatelessWidget {
  final String? storageWarning;

  /// Card of the unfinished complaint; null when there is none.
  final Widget? unfinished;
  final bool isProfileMissing;
  final List<ComplaintTemplate> frequentTopics;

  /// Null once the user has seen how the app works.
  final VoidCallback? onIntroDone;
  final VoidCallback onTakePhoto;

  /// Null where the photo button already offers the gallery (web).
  final VoidCallback? onPickPhoto;
  final VoidCallback onStartWithoutPhoto;
  final ValueChanged<ComplaintTemplate> onStartWithTopic;
  final VoidCallback onOpenIdentity;

  const StartView({
    super.key,
    required this.storageWarning,
    required this.unfinished,
    required this.isProfileMissing,
    required this.frequentTopics,
    required this.onIntroDone,
    required this.onTakePhoto,
    required this.onPickPhoto,
    required this.onStartWithoutPhoto,
    required this.onStartWithTopic,
    required this.onOpenIdentity,
  });

  @override
  Widget build(BuildContext context) {
    final onPickPhoto = this.onPickPhoto;
    return AppPageBody(
      isUnderCameraButton: true,
      children: [
        if (storageWarning != null)
          NoticeCard(
            tone: NoticeTone.error,
            title: 'Şifreli depolama uyarısı',
            text:
                '$storageWarning\nVeri kaybını önlemek için mevcut şifreli kayıtlar korunuyor.',
          ),
        _PhotoStart(onTap: onTakePhoto),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.gap,
            children: [
              if (onPickPhoto != null)
                Expanded(
                  child: _SmallStart(
                    icon: Icons.photo_library_outlined,
                    label: 'Galeriden seç',
                    onTap: onPickPhoto,
                  ),
                ),
              Expanded(
                child: _SmallStart(
                  icon: Icons.edit_note,
                  label: 'Fotoğrafsız bildir',
                  onTap: onStartWithoutPhoto,
                ),
              ),
            ],
          ),
        ),
        if (onIntroDone != null) HowItWorks(onDone: onIntroDone),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PartHeader('Sık kullanılan konular'),
            TopicChips(topics: frequentTopics, onTap: onStartWithTopic),
          ],
        ),
        if (unfinished case final card?)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [const PartHeader('Yarım kalan başvuru'), card],
          ),
        if (isProfileMissing)
          NoticeCard(
            tone: NoticeTone.attention,
            title: 'Profil bilgileri eksik',
            text:
                'Resmi formların kendiliğinden dolması için bilgilerinizi bir kez kaydedin. Şifreli olarak yalnızca bu telefonda saklanır.',
            actions: [
              OutlinedButton(
                onPressed: onOpenIdentity,
                child: const Text('Bilgilerimi gir'),
              ),
            ],
          ),
      ],
    );
  }
}

class _PhotoStart extends StatelessWidget {
  final VoidCallback onTap;

  const _PhotoStart({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      button: true,
      child: Card(
        color: colors.primary,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 40,
                  backgroundColor: colors.onPrimary,
                  child: Icon(
                    Icons.photo_camera,
                    size: 42,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Fotoğraf çek',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall
                      ?.copyWith(color: colors.onPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  'Yeni bir sorun bildir',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(color: colors.onPrimary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SmallStart extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SmallStart({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      child: Card(
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.gap),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 6,
              children: [
                Icon(icon, size: 28, color: theme.colorScheme.primary),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
