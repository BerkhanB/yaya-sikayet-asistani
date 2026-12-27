import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../core/platform/biometric_auth_factory.dart';
import '../../core/platform/platform_capabilities.dart';
import '../../core/validators/turkish_validators.dart';
import '../../portals/istanbul_portals.dart';
import '../shared/searchable_option_field.dart';

class ProfileScreen extends StatefulWidget {
  final AppController controller;
  final ValueChanged<bool>? onDirtyChanged;

  const ProfileScreen({
    super.key,
    required this.controller,
    this.onDirtyChanged,
  });

  @override
  State<ProfileScreen> createState() => ProfileScreenState();
}

class ProfileScreenState extends State<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _firstNameCtrl;
  late TextEditingController _lastNameCtrl;
  late TextEditingController _tcCtrl;
  late TextEditingController _idSerialCtrl;
  late TextEditingController _phoneCtrl;
  late TextEditingController _emailCtrl;
  late TextEditingController _neighborhoodCtrl;
  late TextEditingController _streetCtrl;
  late TextEditingController _addressCtrl;

  String _birthDay = '';
  String _birthMonth = '';
  String _birthYear = '';
  String _district = 'BEŞİKTAŞ';
  List<String> _availableStreets = const [];
  bool _isLoadingStreets = false;
  int _streetLoadEpoch = 0;
  bool _autoCheckConsents = true;
  bool _allowExternalGeocoding = false;
  bool _shareFullAddressWith112 = false;
  bool _requireBiometricForSensitive = true;
  bool _obscureIdSerial = true;

  static final List<String> _days =
      List.generate(31, (i) => (i + 1).toString());
  static final List<String> _years =
      List.generate(95, (i) => (2020 - i).toString());

  @override
  void initState() {
    super.initState();
    _syncFromController();
    _reloadStreetsFor(_district, _neighborhoodCtrl.text.trim());
  }

  void _syncFromController() {
    final p = widget.controller.profile;
    _firstNameCtrl = TextEditingController(text: p.firstName);
    _lastNameCtrl = TextEditingController(text: p.lastName);
    _tcCtrl = TextEditingController(text: p.identityNumber);
    _idSerialCtrl = TextEditingController(text: p.idSerialNumber);
    _phoneCtrl = TextEditingController(text: p.phoneNumber);
    _emailCtrl = TextEditingController(text: p.email);
    _neighborhoodCtrl = TextEditingController(text: p.defaultNeighborhood);
    _streetCtrl = TextEditingController(text: p.defaultStreet);
    _addressCtrl = TextEditingController(text: p.defaultAddress);
    _birthDay = p.birthDay;
    _birthMonth = p.birthMonth;
    _birthYear = p.birthYear;
    _district = _resolveIstanbulDistrict(p.defaultDistrict) ?? 'BEŞİKTAŞ';
    _autoCheckConsents = p.autoCheckConsents;
    _allowExternalGeocoding = p.allowExternalGeocoding;
    _shareFullAddressWith112 = p.shareFullAddressWith112;
    _requireBiometricForSensitive = p.requireBiometricForSensitive;

    for (final c in [
      _firstNameCtrl,
      _lastNameCtrl,
      _tcCtrl,
      _idSerialCtrl,
      _phoneCtrl,
      _emailCtrl,
      _neighborhoodCtrl,
      _streetCtrl,
      _addressCtrl,
    ]) {
      c.addListener(_notifyDirty);
    }
  }

  String? _resolveIstanbulDistrict(String raw) {
    final folded = TurkishValidators.foldToAsciiUpper(raw);
    if (folded.isEmpty) return null;
    for (final d in kIstanbulDistricts) {
      if (TurkishValidators.foldToAsciiUpper(d) == folded) return d;
    }
    return null;
  }

  Future<void> _reloadStreetsFor(String district, String neighborhood) async {
    final epoch = ++_streetLoadEpoch;
    final cached = widget.controller.addressDirectory.cachedStreetsFor(
      district: district,
      neighborhood: neighborhood,
    );
    if (cached.isNotEmpty) {
      if (!mounted) return;
      setState(() {
        _availableStreets = cached;
        _isLoadingStreets = false;
      });
      return;
    }
    if (mounted) {
      setState(() => _isLoadingStreets = true);
    }
    final streets = await widget.controller.loadStreetsFor(
      district: district,
      neighborhood: neighborhood,
    );
    if (!mounted || epoch != _streetLoadEpoch) return;
    setState(() {
      _availableStreets = streets;
      _isLoadingStreets = false;
    });
  }

  bool get hasUnsavedChanges {
    final p = widget.controller.profile;
    final currentMah = _neighborhoodCtrl.text.trim();
    return _firstNameCtrl.text.trim() != p.firstName ||
        _lastNameCtrl.text.trim() != p.lastName ||
        _tcCtrl.text.trim() != p.identityNumber ||
        TurkishValidators.normalizeTurkishIdSerial(_idSerialCtrl.text) !=
            TurkishValidators.normalizeTurkishIdSerial(p.idSerialNumber) ||
        _phoneCtrl.text.trim() != p.phoneNumber ||
        _emailCtrl.text.trim() != p.email ||
        _streetCtrl.text.trim() != p.defaultStreet ||
        _addressCtrl.text.trim() != p.defaultAddress ||
        _birthDay != p.birthDay ||
        _birthMonth != p.birthMonth ||
        _birthYear != p.birthYear ||
        TurkishValidators.foldToAsciiUpper(_district) !=
            TurkishValidators.foldToAsciiUpper(p.defaultDistrict) ||
        currentMah != p.defaultNeighborhood ||
        _autoCheckConsents != p.autoCheckConsents ||
        _allowExternalGeocoding != p.allowExternalGeocoding ||
        _shareFullAddressWith112 != p.shareFullAddressWith112 ||
        _requireBiometricForSensitive != p.requireBiometricForSensitive;
  }

  void _notifyDirty() {
    widget.onDirtyChanged?.call(hasUnsavedChanges);
  }

  Future<bool> saveProfileFromExternal() => _save();

  @override
  void dispose() {
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    _tcCtrl.dispose();
    _idSerialCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _neighborhoodCtrl.dispose();
    _streetCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  Future<bool> _save() async {
    if (!_formKey.currentState!.validate()) return false;
    final resolvedMah = _neighborhoodCtrl.text.trim();
    final updated = widget.controller.profile.copyWith(
      firstName: _firstNameCtrl.text.trim(),
      lastName: _lastNameCtrl.text.trim(),
      identityNumber: _tcCtrl.text.trim(),
      idSerialNumber:
          TurkishValidators.normalizeTurkishIdSerial(_idSerialCtrl.text),
      requireBiometricForSensitive: _requireBiometricForSensitive,
      birthDay: _birthDay,
      birthMonth: _birthMonth,
      birthYear: _birthYear,
      phoneNumber: _phoneCtrl.text.trim(),
      email: _emailCtrl.text.trim(),
      defaultDistrict: _district,
      defaultNeighborhood: resolvedMah,
      defaultStreet: _streetCtrl.text.trim(),
      defaultAddress: _addressCtrl.text.trim(),
      autoCheckConsents: _autoCheckConsents,
      allowExternalGeocoding: _allowExternalGeocoding,
      shareFullAddressWith112: _shareFullAddressWith112,
    );
    try {
      await widget.controller.saveProfile(updated);
    } catch (e) {
      _notifyDirty();
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Profil kaydedilemedi: $e')),
      );
      return false;
    }
    _notifyDirty();
    if (!mounted) return true;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Profil bilgileri şifreli olarak bu cihaza kaydedildi.'),
      ),
    );
    return true;
  }

  Future<void> _wipeAllData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tüm Yerel Verileri Sil'),
        content: const Text(
          'Kişisel profiliniz, şifreleme anahtarınız, tüm şikayet geçmişiniz ve kaydedilmiş olay fotoğrafları bu cihazdan kalıcı olarak silinecek. Emin misiniz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Hepsini Sil'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final result = await widget.controller.wipeAllLocalData();
    if (!mounted) return;
    final p = widget.controller.profile;
    setState(() {
      _firstNameCtrl.text = p.firstName;
      _lastNameCtrl.text = p.lastName;
      _tcCtrl.text = p.identityNumber;
      _idSerialCtrl.text = p.idSerialNumber;
      _phoneCtrl.text = p.phoneNumber;
      _emailCtrl.text = p.email;
      _neighborhoodCtrl.text = p.defaultNeighborhood;
      _streetCtrl.text = p.defaultStreet;
      _addressCtrl.text = p.defaultAddress;
      _birthDay = p.birthDay;
      _birthMonth = p.birthMonth;
      _birthYear = p.birthYear;
      _district = _resolveIstanbulDistrict(p.defaultDistrict) ?? 'BEŞİKTAŞ';
      _autoCheckConsents = p.autoCheckConsents;
      _allowExternalGeocoding = p.allowExternalGeocoding;
      _shareFullAddressWith112 = p.shareFullAddressWith112;
      _requireBiometricForSensitive = p.requireBiometricForSensitive;
      _obscureIdSerial = true;
    });
    _reloadStreetsFor(_district, _neighborhoodCtrl.text.trim());
    _notifyDirty();
    if (result.isComplete) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tüm yerel veriler kalıcı olarak silindi.')),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Silme Kısmen Tamamlandı'),
          content: Text(
            'Aşağıdaki adımlar silinemedi:\n${result.failedSteps.map((s) => '• $s').join('\n')}',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Tamam'),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final neighborhoods = widget.controller.neighborhoodsForDistrict(_district);
    final isWeb = PlatformCapabilities.isWeb;

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Card(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: ListTile(
              leading: const Icon(Icons.enhanced_encryption_outlined),
              title: Text(
                isWeb
                    ? 'Web Hafif Modu — Hassas Bilgi Gerekmez'
                    : 'Şifreli Yerel Depolama (Bulut Yedeklemesi Kapalı)',
              ),
              subtitle: Text(
                isWeb
                    ? 'Web modunda otomatik form doldurma yapılamadığından T.C. Kimlik ve telefon girmeniz gerekmez; yalnızca varsayılan mahalle/sokak seçebilirsiniz.'
                    : 'Kişisel bilgileriniz ve şikayet geçmişiniz AES-256-GCM + Android Keystore ile yalnızca bu cihazda şifreli saklanır; bulut yedeklemesine dahil edilmez.',
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (!isWeb) ...[
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _firstNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Ad *',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Zorunlu' : null,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    controller: _lastNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Soyad *',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Zorunlu' : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _tcCtrl,
              keyboardType: TextInputType.number,
              maxLength: 11,
              decoration: const InputDecoration(
                labelText: 'T.C. Kimlik No *',
                border: OutlineInputBorder(),
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return 'Zorunlu';
                if (!TurkishValidators.isValidTcKimlik(v)) {
                  return 'Geçerli 11 haneli T.C. Kimlik No giriniz';
                }
                return null;
              },
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: const ValueKey('profile_id_serial_field'),
              controller: _idSerialCtrl,
              obscureText: _obscureIdSerial,
              textCapitalization: TextCapitalization.characters,
              maxLength: 9,
              decoration: InputDecoration(
                labelText: 'Kimlik Seri No (CİMER için opsiyonel — 9 hane)',
                hintText: 'Örn: A12B34567',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: _obscureIdSerial ? 'Göster' : 'Gizle',
                  icon: Icon(
                    _obscureIdSerial
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () async {
                    if (_obscureIdSerial &&
                        _requireBiometricForSensitive &&
                        _idSerialCtrl.text.trim().isNotEmpty) {
                      final ok = await PlatformBiometricAuth().authenticate(
                        reason:
                            'Kimlik Seri No bilgisini görmek için kimliğinizi doğrulayın',
                      );
                      if (!ok || !mounted) return;
                    }
                    setState(() => _obscureIdSerial = !_obscureIdSerial);
                  },
                ),
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return null;
                if (!TurkishValidators.isValidTurkishIdSerial(v)) {
                  return '9 haneli harf+rakam seri no giriniz (örn. A12B34567)';
                }
                return null;
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Kimlik Seri No için biyometrik / ekran kilidi iste'),
              subtitle: const Text(
                'Açıkken Seri No görüntülemeden veya CİMER formuna doldurmadan önce parmak izi/yüz/PIN istenir.',
              ),
              value: _requireBiometricForSensitive,
              onChanged: (v) async {
                if (!v && _idSerialCtrl.text.trim().isNotEmpty) {
                  final authorized = await PlatformBiometricAuth().authenticate(
                    reason: 'Kimlik Seri No korumasini kapatmak icin kimliginizi dogrulayin',
                  );
                  if (!mounted || !authorized) return;
                }
                setState(() => _requireBiometricForSensitive = v);
                _notifyDirty();
              },
            ),
            const SizedBox(height: 8),
            Text(
              'Doğum Tarihi (Belediye formları için)',
              style: Theme.of(context).textTheme.labelMedium,
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('d_$_birthDay'),
                    initialValue: _days.contains(_birthDay) ? _birthDay : null,
                    decoration: const InputDecoration(
                      labelText: 'Gün',
                      border: OutlineInputBorder(),
                    ),
                    items: _days
                        .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                        .toList(),
                    onChanged: (v) => setState(() => _birthDay = v ?? ''),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('m_$_birthMonth'),
                    initialValue:
                        TurkishValidators.turkishMonths.contains(_birthMonth)
                            ? _birthMonth
                            : null,
                    decoration: const InputDecoration(
                      labelText: 'Ay',
                      border: OutlineInputBorder(),
                    ),
                    items: TurkishValidators.turkishMonths
                        .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                        .toList(),
                    onChanged: (v) => setState(() => _birthMonth = v ?? ''),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('y_$_birthYear'),
                    initialValue:
                        _years.contains(_birthYear) ? _birthYear : null,
                    decoration: const InputDecoration(
                      labelText: 'Yıl',
                      border: OutlineInputBorder(),
                    ),
                    items: _years
                        .map((y) => DropdownMenuItem(value: y, child: Text(y)))
                        .toList(),
                    onChanged: (v) => setState(() => _birthYear = v ?? ''),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Cep Telefonu *',
                hintText: '5XXXXXXXXX',
                border: OutlineInputBorder(),
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return 'Zorunlu';
                if (TurkishValidators.normalizeTurkishPhone(v) == null) {
                  return 'Geçerli bir cep telefonu (5XX...) giriniz';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'E-Posta (112 İhbar için zorunlu)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Text(
            'Varsayılan Adres (GPS kullanılmadığında)',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: ValueKey('dist_$_district'),
            initialValue: _resolveIstanbulDistrict(_district),
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Varsayılan İlçe (İstanbul)',
              border: OutlineInputBorder(),
            ),
            items: kIstanbulDistricts
                .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                .toList(),
            onChanged: (v) {
              if (v == null) return;
              final districtChanged =
                  TurkishValidators.foldToAsciiUpper(_district) !=
                      TurkishValidators.foldToAsciiUpper(v);
              setState(() {
                _district = v;
                if (districtChanged) {
                  _neighborhoodCtrl.clear();
                  _streetCtrl.clear();
                }
              });
              if (districtChanged) {
                _reloadStreetsFor(v, '');
              }
              _notifyDirty();
            },
          ),
          const SizedBox(height: 10),
          SearchableOptionField(
            controller: _neighborhoodCtrl,
            dropdownButtonKey:
                const ValueKey('profile_neighborhood_dropdown_btn'),
            labelText: 'Varsayılan Mahalle',
            hintText: neighborhoods.isNotEmpty
                ? 'Listeden seçin veya yazın'
                : 'Örn: Caferağa veya Moda',
            options: neighborhoods,
            pickerTitle: '$_district — Mahalle Seç',
            pickerSearchHint: 'Mahalle ara veya yaz...',
            onChanged: (v) {
              _reloadStreetsFor(_district, v);
              _notifyDirty();
            },
          ),
          const SizedBox(height: 10),
          SearchableOptionField(
            controller: _streetCtrl,
            dropdownButtonKey: const ValueKey('profile_street_dropdown_btn'),
            labelText: 'Varsayılan Cadde / Sokak',
            hintText: 'Örn: Büyükdere Cd veya Bağdat Cd',
            options: _availableStreets,
            isLoadingOptions: _isLoadingStreets,
            pickerTitle: _neighborhoodCtrl.text.trim().isNotEmpty
                ? '${_neighborhoodCtrl.text.trim()} — Cadde / Sokak'
                : '$_district — Cadde / Sokak',
            pickerSearchHint: 'Cadde / sokak ara...',
            onChanged: (_) => _notifyDirty(),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _addressCtrl,
            decoration: const InputDecoration(
              labelText: 'Açık Adres (112 İhbar için varsayılan)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('112 ile tam adresi paylaş'),
            subtitle: const Text(
              'Kapalıyken 112 "Adresiniz" alanına yalnızca ilçe (örn. BEŞİKTAŞ) yazılır; açıkken yukarıdaki açık adresiniz paylaşılır.',
            ),
            value: _shareFullAddressWith112,
            onChanged: (v) {
              setState(() => _shareFullAddressWith112 = v);
              _notifyDirty();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Onayladığım KVKK kutularını hatırla'),
            subtitle: const Text(
              'İlk başvuruda KVKK kutusunu kendiniz işaretlersiniz; aynı belediyede metin değişmedikçe sonraki başvurularda tarih bilgisiyle otomatik işaretlenir.',
            ),
            value: _autoCheckConsents,
            onChanged: (v) {
              setState(() => _autoCheckConsents = v);
              _notifyDirty();
            },
          ),
          if (widget.controller.consentApprovals.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Hatırlanan KVKK Onayları (${widget.controller.consentApprovals.length})',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            ...widget.controller.consentApprovals.map(
              (rec) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.verified_user_outlined, size: 18),
                title: Text(
                  '${widget.controller.portalRegistry.displayNameFor(rec.portalId)} • ${rec.formattedDate}',
                ),
                subtitle: Text(
                  rec.labelPreview.isNotEmpty ? rec.labelPreview : rec.checkboxKey,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: 'Onayı unut',
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: () async {
                    await widget.controller.revokeConsentApproval(rec.compositeKey);
                    if (mounted) setState(() {});
                  },
                ),
              ),
            ),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('GPS koordinatından otomatik adres çöz'),
            subtitle: const Text(
              'Varsayılan olarak kapalıdır (gizlilik için). Açarsanız GPS koordinatlarınız sokak/mahalle çözümlemek için OS veya OpenStreetMap Nominatim servisine gönderilir. Adres çözümleme açıkken: © OpenStreetMap katkıda bulunanlar (Nominatim).',
            ),
            value: _allowExternalGeocoding,
            onChanged: (v) {
              setState(() => _allowExternalGeocoding = v);
              _notifyDirty();
            },
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Profili Şifreli Kaydet'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const ValueKey('privacy_policy_btn'),
            onPressed: () {
              showDialog<void>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Gizlilik ve Veri Politikası'),
                  content: const SingleChildScrollView(
                    child: Text(
                      '• Kişisel bilgileriniz, şikayet geçmişiniz ve KVKK onay kayıtlarınız yalnızca cihazınızda AES-256-GCM ile şifreli olarak saklanır.\n'
                      '• Bulut yedeklemesi, reklam veya üçüncü taraf analitik aracı kullanılmaz.\n'
                      '• Veriler yalnızca sizin açık onayınızla seçtiğiniz resmi belediye portalına, WhatsApp hattına veya 112 İhbar ekranına aktarılır.\n'
                      '• Harici adres çözümleme (OpenStreetMap Nominatim) varsayılan olarak kapalıdır; açtığınızda yalnızca koordinat gönderilir (© OpenStreetMap katkıda bulunanlar).\n'
                      '• "Tüm Yerel Verileri Sil" düğmesiyle tüm kayıtları, fotoğrafları, şifreleme anahtarını ve WebView çerezlerini tek seferde kalıcı olarak silebilirsiniz.',
                    ),
                  ),
                  actions: [
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Kapat'),
                    ),
                  ],
                ),
              );
            },
            icon: const Icon(Icons.privacy_tip_outlined),
            label: const Text('Gizlilik ve Veri Politikası'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: _wipeAllData,
            icon: const Icon(Icons.delete_forever_outlined),
            label: const Text('Tüm Yerel Verileri Sil'),
          ),
        ],
      ),
    );
  }
}
