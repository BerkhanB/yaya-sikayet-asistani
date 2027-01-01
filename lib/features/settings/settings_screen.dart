import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/app_icon_settings.dart';
import '../../app/app_theme.dart';
import '../../app/project_links.dart';
import '../../core/platform/platform_capabilities.dart';
import '../home/how_it_works.dart';
import '../shared/app_widgets.dart';
import '../shared/dialogs.dart';
import 'data_page.dart';
import 'home_address_page.dart';
import 'identity_page.dart';
import 'privacy_page.dart';

/// List of the settings; each one has a page of its own.
class SettingsScreen extends StatelessWidget {
  final AppController controller;

  const SettingsScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) => AppPageBody(
        isUnderCameraButton: true,
        children: [
          for (final (icon, title, subtitle, page) in [
            // The web version cannot fill official forms, so it asks nothing.
            if (!PlatformCapabilities.isWeb)
              (
                Icons.person_outline,
                'Kişisel bilgiler',
                'Ad, kimlik, iletişim',
                IdentityPage(controller: controller),
              ),
            (
              Icons.home_outlined,
              'Varsayılan adres',
              'Kendi adresiniz',
              HomeAddressPage(controller: controller),
            ),
            (
              Icons.shield_outlined,
              'Gizlilik ve izinler',
              'Harita, onaylar, hatırlanan bilgiler',
              PrivacyPage(controller: controller),
            ),
            (
              Icons.contrast,
              'Görünüm',
              controller.appIcon.value == null
                  ? 'Açık veya koyu'
                  : 'Açık veya koyu, uygulama simgesi',
              _LookPage(controller: controller),
            ),
            (
              Icons.storage_outlined,
              'Veri yönetimi',
              'Yedekleme ve silme',
              DataPage(controller: controller),
            ),
            (
              Icons.help_outline,
              'Yardım',
              'Uygulama nasıl çalışır',
              const AppPage(
                title: 'Yardım',
                children: [HowItWorks(), _Sources()],
              ),
            ),
          ])
            ChoiceTile(
              icon: icon,
              title: title,
              subtitle: subtitle,
              onTap: () => Navigator.of(context)
                  .push<void>(MaterialPageRoute(builder: (_) => page)),
            ),
        ],
      );
}

class _LookPage extends StatelessWidget {
  final AppController controller;

  const _LookPage({required this.controller});

  @override
  Widget build(BuildContext context) => AppPage(
        title: 'Görünüm',
        children: [
          ValueListenableBuilder(
            valueListenable: controller.theme,
            builder: (_, mode, _) => RowsCard(
              rows: [
                for (final (value, icon, label) in const [
                  (ThemeMode.system, Icons.phone_android, 'Telefonla aynı'),
                  (ThemeMode.light, Icons.light_mode_outlined, 'Açık'),
                  (ThemeMode.dark, Icons.dark_mode_outlined, 'Koyu'),
                ])
                  ListTile(
                    leading: Icon(icon),
                    title: Text(label),
                    selected: value == mode,
                    trailing: value == mode ? const Icon(Icons.check) : null,
                    onTap: () => controller.theme.select(value),
                  ),
              ],
            ),
          ),
          ValueListenableBuilder(
            valueListenable: controller.appIcon,
            builder: (context, chosen, _) => chosen == null
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: AppSpacing.gap),
                      const PartHeader('Uygulama simgesi'),
                      RowsCard(
                        rows: [
                          for (final icon in AppIcon.values)
                            ListTile(
                              leading: Image.asset(icon.asset, width: 48),
                              title: Text(icon.label),
                              selected: icon == chosen,
                              trailing: icon == chosen
                                  ? const Icon(Icons.check)
                                  : null,
                              onTap: () => _selectIcon(context, icon),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Değişiklik birkaç saniye sürebilir. Simge ana ekrandan kaybolursa uygulama listesinden yeniden ekleyin.',
                      ),
                    ],
                  ),
          ),
        ],
      );

  Future<void> _selectIcon(BuildContext context, AppIcon icon) async {
    try {
      await controller.appIcon.select(icon);
    } catch (_) {
      if (context.mounted) showMessage(context, 'Simge değiştirilemedi.');
    }
  }
}

/// The licences of the data, the plate models and the packages ask for this.
class _Sources extends StatelessWidget {
  const _Sources();

  @override
  Widget build(BuildContext context) => AppPanel(
        children: [
          const PartHeader('Kaynaklar'),
          const Text(
            'Harita, adres, mahalle adları, sınırlar ve sokakların yerleri: © OpenStreetMap katkıda bulunanlar (ODbL, openstreetmap.org/copyright).',
          ),
          const SizedBox(height: 8),
          const Text(
            'Ana arter listesi: İstanbul Büyükşehir Belediyesi Açık Veri Portalı, UKOME ana arterler (data.ibb.gov.tr). Atıf 4.0 Uluslararası (CC BY 4.0) kapsamında lisanslanan kamu sektörü bilgilerini içerir. Bu uygulama İBB\'nin onayladığı bir uygulama değildir.',
          ),
          const SizedBox(height: 8),
          const Text(
            'Sokak adları: turkey-geo-api, Onur Usluca (MIT, github.com/onurusluca/turkey-geo-api).',
          ),
          const SizedBox(height: 8),
          const Text(
            'Kadıköy ve Küçükçekmece sokak adları: bu belediyelerin açık veri portalları (acikveri.kadikoy.bel.tr, acikveri.kucukcekmece.bel.tr), CC BY 4.0 (creativecommons.org/licenses/by/4.0); yazımları düzenlendi. Belediyeler bu uygulamayı onaylamış değildir.',
          ),
          const SizedBox(height: 8),
          const Text(
            'Bu uygulama açık kaynaktır (GPL-3.0). Plaka okuma: open-image-models ve fast-plate-ocr.',
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => showLicensePage(
              context: context,
              applicationName: 'Kaldırımlar',
              applicationLegalese: 'GPL-3.0. Kaynak kodu: $kProjectUrl',
            ),
            child: const Text('Açık kaynak lisansları'),
          ),
          OutlinedButton.icon(
            onPressed: () => openWebPage(context, kProjectUrl),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Kaynak kodu'),
          ),
        ],
      );
}
