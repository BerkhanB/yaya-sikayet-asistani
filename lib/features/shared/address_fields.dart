import 'package:material_ui/material_ui.dart';

import '../../portals/istanbul_portals.dart';
import 'searchable_option_field.dart';

/// District, neighbourhood and street fields shared by the address of a
/// complaint and the default address in the profile.
class IstanbulDistrictField extends StatelessWidget {
  final String label;
  final String district;
  final String? errorText;
  final ValueChanged<String> onChanged;

  const IstanbulDistrictField({
    super.key,
    required this.label,
    required this.district,
    required this.onChanged,
    this.errorText,
  });

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        key: ValueKey('dist_$district'),
        initialValue: resolveIstanbulDistrict(district),
        isExpanded: true,
        decoration: InputDecoration(labelText: label, errorText: errorText),
        items: [
          for (final d in kIstanbulDistricts)
            DropdownMenuItem(value: d, child: Text(d)),
        ],
        onChanged: (value) {
          if (value != null) onChanged(value);
        },
      );
}

class NeighborhoodField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String district;
  final List<String> options;
  final Key? buttonKey;
  final String? errorText;
  final ValueChanged<String> onChanged;

  const NeighborhoodField({
    super.key,
    required this.label,
    required this.controller,
    required this.district,
    required this.options,
    required this.onChanged,
    this.buttonKey,
    this.errorText,
  });

  @override
  Widget build(BuildContext context) => SearchableOptionField(
        controller: controller,
        dropdownButtonKey: buttonKey,
        labelText: label,
        errorText: errorText,
        hintText: options.isNotEmpty
            ? 'Listeden seçin veya yazın'
            : 'Örn: Caferağa veya Moda',
        options: options,
        pickerTitle: district.trim().isEmpty
            ? 'Mahalle seçin'
            : '${district.trim()}: mahalle seçin',
        pickerSearchHint: 'Mahalle ara veya yaz...',
        onChanged: onChanged,
      );
}

class StreetField extends StatelessWidget {
  final String label;
  final TextEditingController controller;

  /// Neighbourhood, or the district when it is not known yet.
  final String area;
  final List<String> options;
  final List<String> recent;
  final bool isLoading;
  final String? helperText;
  final Key? buttonKey;
  final ValueChanged<String> onChanged;

  const StreetField({
    super.key,
    required this.label,
    required this.controller,
    required this.area,
    required this.options,
    required this.onChanged,
    this.recent = const [],
    this.isLoading = false,
    this.helperText,
    this.buttonKey,
  });

  @override
  Widget build(BuildContext context) => SearchableOptionField(
        controller: controller,
        dropdownButtonKey: buttonKey,
        labelText: label,
        hintText: 'Örn: Büyükdere Cd veya Bağdat Cd',
        helperText: helperText,
        options: options,
        prioritizedOptions: recent,
        isLoadingOptions: isLoading,
        pickerTitle: area.trim().isEmpty
            ? 'Cadde / sokak seçin'
            : '${area.trim()}: cadde / sokak seçin',
        pickerSearchHint: 'Cadde / sokak ara (örn. büyükdere cd)...',
        onChanged: onChanged,
      );
}
