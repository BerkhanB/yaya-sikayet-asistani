import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../app/project_links.dart';
import '../../core/platform/biometric_auth_factory.dart';
import '../../core/platform/platform_capabilities.dart';
import '../../domain/models/user_profile.dart';
import '../shared/app_widgets.dart';
import '../shared/dialogs.dart';
import 'identity_page.dart';

/// Permissions and what the app remembers. Every switch counts at once.
class PrivacyPage extends StatelessWidget {
  final AppController controller;

  const PrivacyPage({super.key, required this.controller});

  Future<void> _apply(BuildContext context, UserProfile profile) =>
      saveProfileOf(context, controller, profile, message: null);

  Future<void> _changeBiometric(BuildContext context, bool on) async {
    if (!on && controller.profile.idSerialNumber.trim().isNotEmpty) {
      final authorized = await PlatformBiometricAuth().authenticate(
        reason:
            'Kimlik Seri No korumasını kapatmak için kimliğinizi doğrulayın',
      );
      if (!context.mounted || !authorized) return;
    }
    await _apply(
      context,
      controller.profile.copyWith(requireBiometricForSensitive: on),
    );
  }

  void _showPolicy(BuildContext context) => tell(
        context,
        title: 'Gizlilik ve veri politikası',
        message:
            '• Bu uygulama resmi bir devlet uygulaması değildir ve hiçbir kurumla bağlantısı yoktur.\n'
            '• Kişisel bilgileriniz, şikayet geçmişiniz, KVKK onay kayıtlarınız, onayladığınız adres adları ve formlardan öğrenilen sokaklar yalnızca cihazınızda AES-256-GCM ile şifreli olarak saklanır.\n'
            '• Fotoğraflar telefonunuzun galerisinde durur, uygulama yalnızca bağlantısını saklar: uygulamanın kamerasıyla çekilen fotoğraf galeriye kaydedilir, başka uygulamadan paylaşılan veya kırptığınız fotoğraf başvuru kaydedilirken galeriye yeni bir fotoğraf olarak eklenir; asıl fotoğraf değişmez. Galerinizi yedekliyorsanız bu fotoğraflar da diğerleri gibi yedeklenir. Galeriden sildiğiniz fotoğraf geçmişte de görünmez. Galeriye kaydedilemeyen fotoğrafın (Android 10\'dan eski telefonlar ve eski sürümlerdeki kayıtlar dahil) tek bir kopyası uygulamada saklanır.\n'
            '• Uygulamanın kendi verileri buluta yedeklenmez; reklam veya kullanım ölçümü yoktur.\n'
            '• Plaka telefonda okunur; bunun için hiçbir yere veri gönderilmez.\n'
            '• Veriler yalnızca sizin açık onayınızla seçtiğiniz resmi forma (belediye, 112 İhbar, CİMER veya e-Belediye) ya da WhatsApp hattına aktarılır. Uygulama bazı konularda ve ana arterlerde büyükşehirin WhatsApp hattını önerir; kurumu değiştirebilirsiniz.\n'
            '• Resmi formda kendiniz yazdığınız ad, T.C. kimlik no, kimlik seri no, doğum tarihi, telefon ve e-posta, sonraki başvuruda hazır olması için uygulamaca okunur. Kaydetmeden önce size sorulur; "Hayır" derseniz saklanmaz. e-Devlet giriş sayfası, parola ve doğrulama kodları okunmaz.\n'
            '• Doldurduğunuz belediye veya 112 formunun seçilen mahalle için gösterdiği sokak adları, sonraki şikayette önerilmek üzere yalnızca telefonunuzda saklanır. Bu sayfadan silebilirsiniz.\n'
            '• Harita ve adres bulma varsayılan olarak kapalıdır. Açtığınızda koordinat telefonunuzun adres servisine (çoğu telefonda Google) ve OpenStreetMap\'e gönderilir; haritada baktığınız yer ve aradığınız adres yalnızca OpenStreetMap\'e gider (© OpenStreetMap katkıda bulunanlar). Google adres servisini bu sayfadan kapatabilirsiniz.\n'
            '• "Tüm yerel verileri sil" düğmesiyle tüm kayıtları, uygulamadaki fotoğraf kopyalarını, şifreleme anahtarını, harita önbelleğini ve WebView çerezlerini tek seferde kalıcı olarak silebilirsiniz. Galerinizdeki fotoğraflar silinmez.',
        button: 'Kapat',
      );

  Widget _buildRemembered({
    required String title,
    required String subtitle,
    required String forgetLabel,
    required VoidCallback onForget,
  }) =>
      ListTile(
        title: Text(title),
        subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: IconButton(
          tooltip: forgetLabel,
          icon: const Icon(Icons.delete_outline),
          onPressed: onForget,
        ),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) => _build(context),
      );

  Widget _build(BuildContext context) {
    final profile = controller.profile;
    final approvals = controller.consentApprovals;
    final aliases = controller.addressAliases;
    final streets = controller.learnedStreets;
    return AppPage(
      title: 'Gizlilik ve izinler',
      children: [
        RowsCard(
          rows: [
            for (final (title, subtitle, value, onChanged) in [
              (
                'Harita ve adres bulma',
                'Koordinat telefonunuzun adres servisine (çoğu telefonda Google) ve OpenStreetMap\'e, haritada baktığınız yer ve aradığınız adres OpenStreetMap\'e gönderilir. © OpenStreetMap katkıda bulunanlar',
                profile.allowExternalGeocoding,
                (bool on) => _apply(
                      context,
                      controller.profile.copyWith(allowExternalGeocoding: on),
                    ),
              ),
              if (profile.allowExternalGeocoding)
                (
                  'Google adres servisini kapat',
                  'Açarsanız adres yalnızca OpenStreetMap\'te aranır. Kapı numarası çoğu yerde bulunmaz.',
                  !profile.usePhoneAddressService,
                  (bool off) => _apply(
                        context,
                        controller.profile
                            .copyWith(usePhoneAddressService: !off),
                      ),
                ),
              (
                'Onayladığım KVKK kutularını hatırla',
                'İlk başvuruda kutuyu kendiniz işaretlersiniz; aynı belediyede metin değişmedikçe sonrakilerde kendiliğinden işaretlenir.',
                profile.autoCheckConsents,
                (bool on) => _apply(
                      context,
                      controller.profile.copyWith(autoCheckConsents: on),
                    ),
              ),
              (
                '112 ile tam adresi paylaş',
                'Kapalıyken 112 formuna yalnızca ilçeniz yazılır; açıkken varsayılan adresinizdeki açık adres paylaşılır.',
                profile.shareFullAddressWith112,
                (bool on) => _apply(
                      context,
                      controller.profile.copyWith(shareFullAddressWith112: on),
                    ),
              ),
              if (!PlatformCapabilities.isWeb)
                (
                  'Seri No için parmak izi / ekran kilidi iste',
                  'Seri No gösterilmeden veya CİMER formuna yazılmadan önce sorulur.',
                  profile.requireBiometricForSensitive,
                  (bool on) => _changeBiometric(context, on),
                ),
            ])
              SwitchListTile(
                title: Text(title),
                subtitle: Text(subtitle),
                value: value,
                onChanged: onChanged,
              ),
          ],
        ),
        if (approvals.isNotEmpty) ...[
          PartHeader('Hatırlanan KVKK onayları (${approvals.length})'),
          RowsCard(
            rows: [
              for (final rec in approvals)
                _buildRemembered(
                  title:
                      '${controller.portalRegistry.displayNameFor(rec.portalId)} • ${rec.formattedDate}',
                  subtitle: rec.labelPreview.isNotEmpty
                      ? rec.labelPreview
                      : rec.checkboxKey,
                  forgetLabel: 'Onayı unut',
                  onForget: () =>
                      controller.revokeConsentApproval(rec.compositeKey),
                ),
            ],
          ),
        ],
        if (aliases.isNotEmpty) ...[
          PartHeader('Hatırlanan adres adları (${aliases.length})'),
          RowsCard(
            rows: [
              for (final alias in aliases)
                _buildRemembered(
                  title: alias.official,
                  subtitle: [alias.name, alias.area]
                      .where((part) => part.isNotEmpty)
                      .join(' • '),
                  forgetLabel: 'Adres adını unut',
                  onForget: () => controller.forgetAddressAlias(alias.key),
                ),
            ],
          ),
        ],
        if (streets.isNotEmpty) ...[
          PartHeader('Formlardan öğrenilen sokaklar (${streets.length} mahalle)'),
          RowsCard(
            rows: [
              for (final list in streets)
                _buildRemembered(
                  title: '${list.neighborhood}, ${list.district}',
                  subtitle:
                      '${list.streets.length} sokak • Doldurduğunuz resmi formdan; yalnızca bu telefonda',
                  forgetLabel: 'Sokakları unut',
                  onForget: () => controller.forgetStreets(list.key),
                ),
            ],
          ),
        ],
        OutlinedButton(
          key: const ValueKey('privacy_policy_btn'),
          onPressed: () => _showPolicy(context),
          child: const Text('Gizlilik ve veri politikası'),
        ),
        OutlinedButton.icon(
          onPressed: () => openWebPage(context, kPrivacyPolicyUrl),
          icon: const Icon(Icons.open_in_new),
          label: const Text('Politikanın tamamı ve iletişim'),
        ),
      ],
    );
  }
}
