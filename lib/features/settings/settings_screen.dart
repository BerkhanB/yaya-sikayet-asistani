import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../core/platform/platform_capabilities.dart';
import '../home/how_it_works.dart';
import '../shared/app_widgets.dart';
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
              'Açık veya koyu',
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
        ],
      );
}

/// The licences of the map and road data ask for this.
class _Sources extends StatelessWidget {
  const _Sources();

  @override
  Widget build(BuildContext context) => const AppPanel(
        children: [
          PartHeader('Kaynaklar'),
          Text(
            'Harita, adres, mahalle sınırları ve sokakların yerleri: © OpenStreetMap katkıda bulunanlar (ODbL, openstreetmap.org/copyright).',
          ),
          SizedBox(height: 8),
          Text(
            'Ana arter listesi: İstanbul Büyükşehir Belediyesi Açık Veri Portalı, UKOME ana arterler (data.ibb.gov.tr). Atıf 4.0 Uluslararası (CC BY 4.0) kapsamında lisanslanan kamu sektörü bilgilerini içerir. Bu uygulama İBB\'nin onayladığı bir uygulama değildir.',
          ),
        ],
      );
}
