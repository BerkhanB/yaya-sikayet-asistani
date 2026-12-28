import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../core/validators/turkish_validators.dart';
import '../../domain/models/user_profile.dart';
import '../../portals/istanbul_portals.dart';
import '../shared/address_fields.dart';
import '../shared/app_widgets.dart';
import 'identity_page.dart';
import 'unsaved_changes.dart';

/// The user's own address, never the place of a complaint.
class HomeAddressPage extends StatefulWidget {
  final AppController controller;

  const HomeAddressPage({super.key, required this.controller});

  @override
  State<HomeAddressPage> createState() => _HomeAddressPageState();
}

class _HomeAddressPageState extends State<HomeAddressPage> {
  late final UserProfile _saved = widget.controller.profile;
  late final _neighborhood =
      TextEditingController(text: _saved.defaultNeighborhood);
  late final _street = TextEditingController(text: _saved.defaultStreet);
  late final _address = TextEditingController(text: _saved.defaultAddress);
  late String _district =
      resolveIstanbulDistrict(_saved.defaultDistrict) ?? 'BEŞİKTAŞ';
  List<String> _streets = const [];
  bool _isLoadingStreets = false;
  int _streetLoad = 0;

  @override
  void initState() {
    super.initState();
    _loadStreets();
  }

  @override
  void dispose() {
    _neighborhood.dispose();
    _street.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _loadStreets() async {
    final load = ++_streetLoad;
    final neighborhood = _neighborhood.text.trim();
    setState(() => _isLoadingStreets = true);
    // Answers at once for a district that is loaded already.
    final streets = await widget.controller.loadStreetsFor(
      district: _district,
      neighborhood: neighborhood,
    );
    if (!mounted || load != _streetLoad) return;
    setState(() {
      _streets = streets;
      _isLoadingStreets = false;
    });
  }

  bool _isSameDistrict(String a, String b) =>
      TurkishValidators.foldToAsciiUpper(a) ==
      TurkishValidators.foldToAsciiUpper(b);

  void _changeDistrict(String value) {
    if (_isSameDistrict(_district, value)) return;
    setState(() {
      _district = value;
      _neighborhood.clear();
      _street.clear();
    });
    _loadStreets();
  }

  bool _hasChanges() =>
      !_isSameDistrict(_district, _saved.defaultDistrict) ||
      _neighborhood.text.trim() != _saved.defaultNeighborhood ||
      _street.text.trim() != _saved.defaultStreet ||
      _address.text.trim() != _saved.defaultAddress;

  Future<bool> _save() => saveProfileOf(
        context,
        widget.controller,
        widget.controller.profile.copyWith(
          defaultDistrict: _district,
          defaultNeighborhood: _neighborhood.text.trim(),
          defaultStreet: _street.text.trim(),
          defaultAddress: _address.text.trim(),
        ),
      );

  @override
  Widget build(BuildContext context) => UnsavedChangesGuard(
        hasChanges: _hasChanges,
        save: _save,
        child: AppPage(
          title: 'Varsayılan adres',
          bottom: FilledButton(
            onPressed: () async {
              if (await _save() && context.mounted) Navigator.of(context).pop();
            },
            child: const Text('Kaydet'),
          ),
          children: [
            const NoticeCard(
              title: 'Kendi adresiniz',
              text:
                  'Resmi formların "adresiniz" alanı için. Şikayetin yeri olarak kullanılmaz.',
            ),
            IstanbulDistrictField(
              label: 'İlçe (İstanbul)',
              district: _district,
              onChanged: _changeDistrict,
            ),
            NeighborhoodField(
              label: 'Mahalle',
              controller: _neighborhood,
              buttonKey: const ValueKey('profile_neighborhood_dropdown_btn'),
              district: _district,
              options: widget.controller.neighborhoodsForDistrict(_district),
              onChanged: (_) => _loadStreets(),
            ),
            StreetField(
              label: 'Cadde / Sokak',
              controller: _street,
              buttonKey: const ValueKey('profile_street_dropdown_btn'),
              area: _neighborhood.text.trim().isNotEmpty
                  ? _neighborhood.text
                  : _district,
              options: _streets,
              isLoading: _isLoadingStreets,
              onChanged: (_) {},
            ),
            TextField(
              controller: _address,
              decoration: const InputDecoration(labelText: 'Açık adres'),
            ),
          ],
        ),
      );
}
