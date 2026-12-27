import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../core/platform/platform_capabilities.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_template.dart';
import '../../portals/portal_adapter.dart';
import '../../portals/portal_security_guard.dart';
import 'portal_submission_factory.dart';
import 'portal_submission_result.dart';

/// Runs every pre-submission check (photo, plate, missing data, text length,
/// district, duplicates) and then opens the official portal screen.
/// Shared by the form and the photo-first flow so both follow the same rules.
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
    final cont = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.add_a_photo_outlined),
        title: const Text('Fotoğraf Eklemeniz Tavsiye Edilir'),
        content: const Text(
          'Hatalı park şikayetlerinde aracın ve ihlalin fotoğrafını eklemek işlem yapılması için çok daha faydalıdır.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Geri Dön ve Fotoğraf Ekle'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Fotoğrafsız Devam Et'),
          ),
        ],
      ),
    );
    if (cont != true || !context.mounted) return null;
  }

  // Warn if user has unverified OCR plates still pending approval.
  if (draft.unverifiedPlates.isNotEmpty) {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Onaylanmamış Plaka Var'),
        content: Text(
          'OCR ile okunan ${draft.unverifiedPlates.map((p) => p.plate).join(", ")} plakası henüz onaylanmadı ve metne eklenmedi. Yine de devam edilsin mi?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Geri Dön'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Plakasız Devam Et'),
          ),
        ],
      ),
    );
    if (proceed != true || !context.mounted) return null;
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
    final hasNeighborhoodGap = missingFields.contains('Olay Mahallesi');
    if (hasNeighborhoodGap) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Eksik Zorunlu Bilgiler'),
          content: Text(
            'Portal açılmadan önce aşağıdaki bilgileri tamamlayın:\n${missingFields.map((m) => '• $m').join('\n')}',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Tamam'),
            ),
          ],
        ),
      );
      return null;
    }
    final openAnyway = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Profil Bilgileri Eksik'),
        content: Text(
          'Aşağıdaki bilgiler profilinizde henüz kayıtlı değil:\n${missingFields.map((m) => '• $m').join('\n')}\n\nİsterseniz portalda kendiniz doldurup sonrasında cihazınıza şifreli kaydedebilirsiniz.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Geri Dön'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Yine de Portalı Aç'),
          ),
        ],
      ),
    );
    if (openAnyway != true || !context.mounted) return null;
  }

  // Enforce per-portal final min/max character limits before opening WebView.
  final lengthIssues =
      PortalSecurityGuard.validateDescriptions(draft, portals);
  if (lengthIssues.isNotEmpty) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Açıklama Karakter Sınırı'),
        content: Text(lengthIssues.map((i) => '• ${i.message}').join('\n')),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Düzenle'),
          ),
        ],
      ),
    );
    return null;
  }

  // Warn explicitly if location is outside any selected district municipality's boundary.
  final mismatchedDistrictPortals = portals
      .where(
        (p) =>
            p.role == PortalRole.districtMunicipality &&
            !p.coverage.matchesLocation(
              city: draft.city,
              district: draft.district,
            ),
      )
      .toList();
  if (mismatchedDistrictPortals.isNotEmpty) {
    final names = mismatchedDistrictPortals.map((p) => p.displayName).join(', ');
    final cont = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('İlçe Dışı Konum Uyarısı'),
        content: Text(
          'Konum bilgisi "${draft.district}" ilçesini gösteriyor. $names yalnızca kendi ilçe sınırındaki başvuruları işler. Yine de devam etmek istiyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Geri Dön'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Yine de Devam Et'),
          ),
        ],
      ),
    );
    if (cont != true || !context.mounted) return null;
  }

  // Duplicate submission check (within last 2 hours for same portal & location/plate).
  final duplicatePortals = <String>[];
  for (final p in portals) {
    final dup = controller.findRecentDuplicate(draft, p.id);
    if (dup != null) {
      duplicatePortals.add('${p.displayName} (${dup.formattedDate})');
    }
  }
  if (duplicatePortals.isNotEmpty) {
    final cont = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mükerrer Başvuru Uyarısı'),
        content: Text(
          'Son 2 saat içinde aynı konum/plakada gönderilmiş başvurunuz bulunuyor:\n• ${duplicatePortals.join('\n• ')}\n\nYine de devam etmek istiyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Yine de Devam Et'),
          ),
        ],
      ),
    );
    if (cont != true || !context.mounted) return null;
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
