import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../core/platform/biometric_auth_factory.dart';
import '../../core/validators/turkish_validators.dart';
import '../../domain/models/user_profile.dart';
import '../shared/app_widgets.dart';
import '../shared/dialogs.dart';
import 'unsaved_changes.dart';

/// Name, identity and contact, which the official forms ask for.
class IdentityPage extends StatefulWidget {
  final AppController controller;

  const IdentityPage({super.key, required this.controller});

  @override
  State<IdentityPage> createState() => _IdentityPageState();
}

class _IdentityPageState extends State<IdentityPage> {
  final _formKey = GlobalKey<FormState>();
  late final UserProfile _saved = widget.controller.profile;
  late final _firstName = TextEditingController(text: _saved.firstName);
  late final _lastName = TextEditingController(text: _saved.lastName);
  late final _tc = TextEditingController(text: _saved.identityNumber);
  late final _idSerial = TextEditingController(text: _saved.idSerialNumber);
  late final _phone = TextEditingController(text: _saved.phoneNumber);
  late final _email = TextEditingController(text: _saved.email);
  late String _birthDay = _saved.birthDay;
  late String _birthMonth = _saved.birthMonth;
  late String _birthYear = _saved.birthYear;
  bool _hidesIdSerial = true;

  static final List<String> _days = List.generate(31, (i) => '${i + 1}');
  static final List<String> _years = List.generate(95, (i) => '${2020 - i}');

  @override
  void dispose() {
    for (final field in [
      _firstName,
      _lastName,
      _tc,
      _idSerial,
      _phone,
      _email,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  UserProfile _edited() => widget.controller.profile.copyWith(
        firstName: _firstName.text.trim(),
        lastName: _lastName.text.trim(),
        identityNumber: _tc.text.trim(),
        idSerialNumber:
            TurkishValidators.normalizeTurkishIdSerial(_idSerial.text),
        birthDay: _birthDay,
        birthMonth: _birthMonth,
        birthYear: _birthYear,
        phoneNumber: _phone.text.trim(),
        email: _email.text.trim(),
      );

  bool _hasChanges() {
    final edited = _edited();
    return edited.firstName != _saved.firstName ||
        edited.lastName != _saved.lastName ||
        edited.identityNumber != _saved.identityNumber ||
        edited.idSerialNumber !=
            TurkishValidators.normalizeTurkishIdSerial(_saved.idSerialNumber) ||
        edited.birthDay != _saved.birthDay ||
        edited.birthMonth != _saved.birthMonth ||
        edited.birthYear != _saved.birthYear ||
        edited.phoneNumber != _saved.phoneNumber ||
        edited.email != _saved.email;
  }

  Future<bool> _save() async {
    final invalid = _formKey.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      double top(FormFieldState<Object?> field) =>
          (field.context.findRenderObject()! as RenderBox)
              .localToGlobal(Offset.zero)
              .dy;
      scrollToPart(
        invalid.reduce((a, b) => top(a) <= top(b) ? a : b).context,
      );
      showMessage(context, 'Kırmızı işaretli bilgileri düzeltin.');
      return false;
    }
    return saveProfileOf(context, widget.controller, _edited());
  }

  static String? _required(String? value) =>
      (value == null || value.trim().isEmpty) ? 'Zorunlu' : null;

  Future<void> _toggleIdSerial() async {
    if (_hidesIdSerial &&
        widget.controller.profile.requireBiometricForSensitive &&
        _idSerial.text.trim().isNotEmpty) {
      final ok = await PlatformBiometricAuth().authenticate(
        reason: 'Kimlik Seri No bilgisini görmek için kimliğinizi doğrulayın',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _hidesIdSerial = !_hidesIdSerial);
  }

  Widget _buildBirthDate() => Row(
        spacing: 8,
        children: [
          for (final (flex, label, value, options, onChanged) in [
            (5, 'Gün', _birthDay, _days, (String v) => _birthDay = v),
            (
              6,
              'Ay',
              _birthMonth,
              TurkishValidators.turkishMonths,
              (String v) => _birthMonth = v,
            ),
            (6, 'Yıl', _birthYear, _years, (String v) => _birthYear = v),
          ])
            Expanded(
              flex: flex,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: options.contains(value) ? value : null,
                decoration: InputDecoration(labelText: label),
                items: [
                  for (final o in options)
                    DropdownMenuItem(value: o, child: Text(o)),
                ],
                onChanged: (v) => setState(() => onChanged(v ?? '')),
              ),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) => UnsavedChangesGuard(
        hasChanges: _hasChanges,
        save: _save,
        child: Form(
          key: _formKey,
          child: AppPage(
            title: 'Kişisel bilgiler',
            bottom: FilledButton(
              onPressed: () async {
                if (await _save() && context.mounted) {
                  Navigator.of(context).pop();
                }
              },
              child: const Text('Kaydet'),
            ),
            children: [
              const NoticeCard(
                title: 'Bilgileriniz yalnızca bu telefonda',
                text:
                    'AES-256-GCM + Android Keystore ile şifreli saklanır; bulut yedeklemesine dahil edilmez.',
              ),
              TextFormField(
                controller: _firstName,
                decoration: const InputDecoration(labelText: 'Ad *'),
                validator: _required,
              ),
              TextFormField(
                controller: _lastName,
                decoration: const InputDecoration(labelText: 'Soyad *'),
                validator: _required,
              ),
              TextFormField(
                controller: _tc,
                keyboardType: TextInputType.number,
                maxLength: 11,
                decoration: const InputDecoration(labelText: 'T.C. Kimlik No *'),
                validator: (v) =>
                    _required(v) ??
                    (TurkishValidators.isValidTcKimlik(v!)
                        ? null
                        : 'Geçerli 11 haneli T.C. Kimlik No giriniz'),
              ),
              const PartHeader('Doğum tarihi (belediye formları için)'),
              _buildBirthDate(),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Cep telefonu *',
                  hintText: '5XXXXXXXXX',
                ),
                validator: (v) =>
                    _required(v) ??
                    (TurkishValidators.normalizeTurkishPhone(v!) == null
                        ? 'Geçerli bir cep telefonu (5XX...) giriniz'
                        : null),
              ),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'E-posta',
                  helperText: '112 İhbar için zorunlu',
                ),
              ),
              TextFormField(
                key: const ValueKey('profile_id_serial_field'),
                controller: _idSerial,
                obscureText: _hidesIdSerial,
                textCapitalization: TextCapitalization.characters,
                maxLength: 9,
                decoration: InputDecoration(
                  labelText: 'Kimlik Seri No',
                  helperText: 'Yalnızca CİMER için, isteğe bağlı',
                  hintText: 'Örn: A12B34567',
                  suffixIcon: IconButton(
                    tooltip: _hidesIdSerial ? 'Göster' : 'Gizle',
                    icon: Icon(
                      _hidesIdSerial
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: _toggleIdSerial,
                  ),
                ),
                validator: (v) => v == null ||
                        v.trim().isEmpty ||
                        TurkishValidators.isValidTurkishIdSerial(v)
                    ? null
                    : '9 haneli harf+rakam seri no giriniz (örn. A12B34567)',
              ),
            ],
          ),
        ),
      );
}

/// Saves and says how it went; the earlier profile stays when it fails.
Future<bool> saveProfileOf(
  BuildContext context,
  AppController controller,
  UserProfile profile, {
  String? message = 'Bilgileriniz şifreli olarak bu cihaza kaydedildi.',
}) async {
  try {
    await controller.saveProfile(profile);
  } catch (e) {
    if (context.mounted) showMessage(context, 'Profil kaydedilemedi: $e');
    return false;
  }
  if (context.mounted && message != null) showMessage(context, message);
  return true;
}
