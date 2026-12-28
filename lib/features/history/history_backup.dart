import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../shared/dialogs.dart';

/// Copies the history as JSON, after a warning about what is in it.
Future<void> backUpHistory(
  BuildContext context,
  AppController controller,
) async {
  final confirmed = await askYesNo(
    context,
    title: 'Geçmiş yedeklensin mi?',
    message:
        'Şikayet geçmişi (adres, plaka ve açıklamalar) JSON olarak panoya kopyalanacaktır. Kişisel gizliliğiniz için bu veriyi yalnızca güvenli kişisel yedek alanınıza yapıştırın.',
    yes: 'Panoya kopyala',
    no: 'İptal',
  );
  if (confirmed != true) return;
  final json = await controller.exportHistoryJson();
  if (!context.mounted) return;
  await copyText(
    context,
    json,
    message: 'Şikayet geçmişi JSON olarak panoya kopyalandı.',
  );
}

Future<void> restoreHistory(
  BuildContext context,
  AppController controller,
) async {
  final raw = await askText(
    context,
    title: 'Yedekten geri yükle',
    label: 'JSON yedeğini yapıştırın',
    confirm: 'Geri yükle',
    maxLines: 6,
  );
  if (raw == null || raw.isEmpty) return;
  String message;
  try {
    final count = await controller.importHistoryJson(raw);
    message = '$count yeni olay içe aktarıldı.';
  } catch (e) {
    message = 'Geçersiz JSON: $e';
  }
  if (context.mounted) showMessage(context, message);
}
