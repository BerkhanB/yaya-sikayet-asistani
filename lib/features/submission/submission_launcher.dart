import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../core/platform/platform_capabilities.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_template.dart';
import '../../portals/portal_adapter.dart';
import '../../portals/portal_security_guard.dart';
import '../shared/dialogs.dart';
import 'portal_submission_factory.dart';
import 'portal_submission_result.dart';

/// Runs every pre-submission check (photo, plate, missing data, text length,
/// district, duplicates) and then opens the official portal screen.
/// Returns null when the user goes back or something still has to be fixed.
Future<PortalSubmissionResult?> launchPortalSubmission({
  required BuildContext context,
  required AppController controller,
  required ComplaintTemplate template,
  required ComplaintDraft draft,
  required List<PortalAdapter> portals,
  String? existingIncidentId,
}) async {
  // Gentle non-blocking reminder when submitting a parking complaint without a photo.
  if (template.requiresPlate && draft.photoPaths.isEmpty) {
    final go = await askYesNo(
      context,
      title: 'Fotoğraf eklemeniz tavsiye edilir',
      message:
          'Hatalı park şikayetlerinde aracın ve ihlalin fotoğrafını eklemek işlem yapılması için çok daha faydalıdır.',
      yes: 'Fotoğrafsız devam et',
      no: 'Geri dön ve fotoğraf ekle',
    );
    if (go != true || !context.mounted) return null;
  }

  // Warn if user has unverified OCR plates still pending approval.
  if (draft.unverifiedPlates.isNotEmpty) {
    final go = await askYesNo(
      context,
      title: 'Onaylanmamış plaka var',
      message:
          'Fotoğraftan okunan ${draft.unverifiedPlates.map((p) => p.plate).join(", ")} plakası henüz onaylanmadı ve metne eklenmedi. Yine de devam edilsin mi?',
      yes: 'Plakasız devam et',
      no: 'Geri dön',
    );
    if (go != true || !context.mounted) return null;
  }

  // S-16 + opt-in profile capture: keep missing event neighborhood blocking,
  // but allow opening the portal when only profile fields are missing so the
  // user can fill them on the portal and optionally save them locally.
  final missingFields = controller.profile.missingFieldsFor(
    portals: portals,
    draft: draft,
    isWeb: PlatformCapabilities.isWeb,
  );
  if (missingFields.isNotEmpty) {
    final missingList = missingFields.map((m) => '• $m').join('\n');
    if (missingFields.contains('Olay Mahallesi')) {
      await tell(
        context,
        title: 'Eksik zorunlu bilgiler',
        message:
            'Portal açılmadan önce aşağıdaki bilgileri tamamlayın:\n$missingList',
      );
      return null;
    }
    final go = await askYesNo(
      context,
      title: 'Profil bilgileri eksik',
      message:
          'Aşağıdaki bilgiler profilinizde henüz kayıtlı değil:\n$missingList\n\nİsterseniz portalda kendiniz doldurup sonrasında cihazınıza şifreli kaydedebilirsiniz.',
      yes: 'Yine de portalı aç',
      no: 'Geri dön',
    );
    if (go != true || !context.mounted) return null;
  }

  // Enforce per-portal final min/max character limits before opening WebView.
  final lengthIssues =
      PortalSecurityGuard.validateDescriptions(draft, portals);
  if (lengthIssues.isNotEmpty) {
    await tell(
      context,
      title: 'Açıklama karakter sınırı',
      message: lengthIssues.map((i) => '• ${i.message}').join('\n'),
      button: 'Düzenle',
    );
    return null;
  }

  // Warn explicitly if location is outside any selected district municipality's boundary.
  final outside = portals
      .where(
        (p) =>
            p.role == PortalRole.districtMunicipality &&
            !p.coverage.matchesLocation(
              city: draft.city,
              district: draft.district,
            ),
      )
      .map((p) => p.displayName)
      .join(', ');
  if (outside.isNotEmpty) {
    final go = await askYesNo(
      context,
      title: 'Konum ilçe dışında',
      message:
          'Konum bilgisi "${draft.district}" ilçesini gösteriyor. $outside yalnızca kendi ilçe sınırındaki başvuruları işler. Yine de devam etmek istiyor musunuz?',
      yes: 'Yine de devam et',
      no: 'Geri dön',
    );
    if (go != true || !context.mounted) return null;
  }

  // Duplicate submission check (within last 2 hours for same portal & location/plate).
  final duplicates = <String>[];
  for (final p in portals) {
    final dup = controller.findRecentDuplicate(draft, p.id);
    if (dup != null) duplicates.add('${p.displayName} (${dup.formattedDate})');
  }
  if (duplicates.isNotEmpty) {
    final go = await askYesNo(
      context,
      title: 'Aynı başvuru yakında gönderilmiş',
      message:
          'Son 2 saat içinde aynı konum/plakada gönderilmiş başvurunuz bulunuyor:\n• ${duplicates.join('\n• ')}\n\nYine de devam etmek istiyor musunuz?',
      yes: 'Yine de devam et',
      no: 'Geri dön',
    );
    if (go != true || !context.mounted) return null;
  }

  return Navigator.of(context).push<PortalSubmissionResult>(
    MaterialPageRoute(
      builder: (_) => PortalSubmissionScreen(
        controller: controller,
        portals: portals,
        draft: draft,
        template: template,
        existingIncidentId: existingIncidentId,
      ),
    ),
  );
}
