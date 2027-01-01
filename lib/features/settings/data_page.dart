import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../history/history_backup.dart';
import '../shared/app_widgets.dart';
import '../shared/dialogs.dart';

/// Backup, restore and deletion of everything saved on this phone.
class DataPage extends StatelessWidget {
  final AppController controller;

  const DataPage({super.key, required this.controller});

  Future<void> _wipe(BuildContext context) async {
    final confirmed = await askYesNo(
      context,
      title: 'Tüm yerel veriler silinsin mi?',
      message:
          'Kişisel profiliniz, şifreleme anahtarınız, tüm şikayet geçmişiniz ve uygulamadaki fotoğraf kopyaları bu cihazdan kalıcı olarak silinecek. Galerinizdeki fotoğraflar silinmez.',
      yes: 'Hepsini sil',
      no: 'İptal',
    );
    if (confirmed != true) return;
    final result = await controller.wipeAllLocalData();
    if (!context.mounted) return;
    if (result.isComplete) {
      showMessage(context, 'Tüm yerel veriler kalıcı olarak silindi.');
    } else {
      await tell(
        context,
        title: 'Silme kısmen tamamlandı',
        message:
            'Aşağıdaki adımlar silinemedi:\n${result.failedSteps.map((s) => '• $s').join('\n')}',
      );
    }
  }

  @override
  Widget build(BuildContext context) => AppPage(
        title: 'Veri yönetimi',
        children: [
          ChoiceTile(
            icon: Icons.download_outlined,
            title: 'Geçmişi yedekle',
            subtitle: 'Şikayet geçmişi panoya kopyalanır',
            onTap: () => backUpHistory(context, controller),
          ),
          ChoiceTile(
            icon: Icons.upload_outlined,
            title: 'Yedekten geri yükle',
            onTap: () => restoreHistory(context, controller),
          ),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => _wipe(context),
            child: const Text('Tüm yerel verileri sil'),
          ),
        ],
      );
}
