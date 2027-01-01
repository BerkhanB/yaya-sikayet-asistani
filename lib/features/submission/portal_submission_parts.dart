import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_controller.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_template.dart';
import '../../portals/portal_adapter.dart';
import '../../portals/whatsapp_adapter.dart';
import '../shared/dialogs.dart';

// Parts that the Android/iOS and the web version of the portal screen share.

/// True when the user wants to leave the portal screen. [unsent]: institutions
/// still to come after at least one was saved, otherwise 0.
Future<bool> confirmPortalExit(
  BuildContext context, {
  required int unsent,
}) async =>
    await askYesNo(
      context,
      title: unsent > 0
          ? 'Gönderimden çıkılsın mı?'
          : 'Portal ekranından çıkılsın mı?',
      message: unsent > 0
          ? 'Kalan ${unsent == 1 ? 'kurum' : 'kurumlar'} henüz kaydedilmedi. Çıkarsanız taslağınız ve fotoğraflarınız kalan ${unsent == 1 ? 'kurum' : 'kurumlar'} için korunacak ve aynı olayla devam edebileceksiniz.'
          : 'Bu başvuru henüz geçmişe kaydedilmedi. Çıkmak istediğinize emin misiniz?',
      yes: unsent > 0 ? 'Taslağı koruyarak çık' : 'Çık',
      no: 'Kal',
    ) ??
    false;

/// Warns once when a photo could not be copied into the history.
void showPhotoSaveWarning(BuildContext context, AppController controller) {
  final warning = controller.lastPhotoPersistWarning;
  if (warning == null || warning.isEmpty) return;
  showMessage(context, warning);
  controller.lastPhotoPersistWarning = null;
}

/// Copies the whole message and opens the institution's WhatsApp chat.
Future<void> openWhatsAppChat(
  BuildContext context, {
  required WhatsAppPortalAdapter portal,
  required AppController controller,
  required ComplaintDraft draft,
  required ComplaintTemplate template,
  required bool includePrefilledText,
}) async {
  final plan = portal.prepareLaunch(
    profile: controller.profile,
    draft: draft,
    template: template,
    includePrefilledText: includePrefilledText,
  );
  await Clipboard.setData(ClipboardData(text: plan.fullMessage));
  final launched =
      await launchUrl(plan.uri, mode: LaunchMode.externalApplication);
  if (!context.mounted) return;
  showMessage(
    context,
    !launched
        ? 'WhatsApp açılamadı; tam metin panoya kopyalandı.'
        : (plan.omittedPrefillDueToLength
            ? 'Metin ${WhatsAppPortalAdapter.maxPrefillLength} karakterden uzun olduğu için kesilmedi: tam metin panoya kopyalandı, WhatsApp sohbetine yapıştırın.'
            : 'Metin panoya kopyalandı, WhatsApp açılıyor.'),
  );
}

/// Which of several institutions are saved, open now and still to come.
class PortalProgress extends StatelessWidget {
  final List<PortalAdapter> portals;
  final int current;

  const PortalProgress({
    super.key,
    required this.portals,
    required this.current,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        for (final (index, portal) in portals.indexed)
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Icon(
                index < current
                    ? Icons.check_circle
                    : (index == current
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked),
                size: 18,
                color: index > current
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.primary,
                semanticLabel: index < current
                    ? 'Kaydedildi'
                    : (index == current ? 'Şu an açık' : 'Sırada'),
              ),
              Text(
                portal.shortName,
                style: index == current
                    ? theme.textTheme.titleSmall
                    : theme.textTheme.bodySmall,
              ),
            ],
          ),
      ],
    );
  }
}

/// Buttons that copy one value each, for pasting into the official form.
class CopySnippetChips extends StatelessWidget {
  final List<PortalCopySnippet> snippets;

  const CopySnippetChips(this.snippets, {super.key});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: 8,
          children: [
            for (final snippet in snippets)
              ActionChip(
                avatar: const Icon(Icons.copy, size: 18),
                label: Text(snippet.label),
                onPressed: () => copyText(
                  context,
                  snippet.text,
                  message: '${snippet.label} panoya kopyalandı.',
                ),
              ),
          ],
        ),
      );
}
