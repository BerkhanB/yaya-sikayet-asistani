import 'package:material_ui/material_ui.dart';

import '../../core/geo/geo_utils.dart';
import '../../core/geo/turkish_cities.dart';
import '../../core/validators/turkish_validators.dart';
import '../../data/storage/local_draft_repository.dart';
import '../../domain/models/complaint_draft.dart';
import '../../portals/istanbul_portals.dart';
import '../shared/searchable_option_field.dart';

/// Tells which official street name the typed one will be matched to.
String? streetMatchHint(String typed, List<String> officialStreets) {
  if (typed.trim().isEmpty) return null;
  final typedFold = TurkishValidators.foldToAsciiUpper(typed);
  if (officialStreets.isNotEmpty) {
    final match = GeoUtils.matchOfficialStreet(typed, officialStreets);
    final matched = match.matched;
    if (matched != null &&
        TurkishValidators.foldToAsciiUpper(matched) != typedFold) {
      return 'Resmi eşleşme: $matched';
    }
    if (match.isAmbiguous) {
      return 'Birden fazla sokak eşleşti: ${match.candidates.take(2).join(', ')}';
    }
  }
  final expanded = GeoUtils.expandTurkishStreetAbbreviations(typed);
  return typedFold != TurkishValidators.foldToAsciiUpper(expanded)
      ? 'Form eşleştirmesi: $expanded'
      : null;
}

/// Reusable section card frame for ComposerScreen (S-31).
class ComposerSectionCard extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final Widget child;

  const ComposerSectionCard({
    super.key,
    required this.title,
    this.trailing,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}

/// Top storage warning, recovered-draft banner, and missing-profile prompt (S-31).
class ComposerStatusBanners extends StatelessWidget {
  final String? storageWarning;
  final SavedDraftEntry? recoveredDraft;
  final bool showMissingProfileBanner;
  final VoidCallback onRestoreRecovered;
  final VoidCallback onClearRecovered;

  const ComposerStatusBanners({
    super.key,
    required this.storageWarning,
    required this.recoveredDraft,
    required this.showMissingProfileBanner,
    required this.onRestoreRecovered,
    required this.onClearRecovered,
  });

  String _recoveredAgeText(DateTime savedAt) {
    final mins = DateTime.now().difference(savedAt).inMinutes;
    if (mins < 1) return 'az önce';
    if (mins < 60) return '$mins dk önce';
    return '${(mins / 60).floor()} saat önce';
  }

  @override
  Widget build(BuildContext context) {
    final recovered = recoveredDraft;
    return Column(
      children: [
        if (storageWarning != null)
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              leading: Icon(
                Icons.lock_outline,
                color: Theme.of(context).colorScheme.onErrorContainer,
              ),
              title: Text(
                'Şifreli Depolama Uyarısı',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                '$storageWarning\nVeri kaybını önlemek için mevcut şifreli kayıtlar korunuyor.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
            ),
          ),
        if (recovered != null)
          Card(
            color: Theme.of(context).colorScheme.primaryContainer,
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Yarım kalan şikayete devam etmek ister misiniz? (${_recoveredAgeText(recovered.savedAt)})',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: onRestoreRecovered,
                        icon: const Icon(Icons.restore, size: 18),
                        label: const Text('Devam Et'),
                      ),
                      OutlinedButton(
                        onPressed: onClearRecovered,
                        child: const Text('Temizle'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (showMissingProfileBanner)
          Card(
            color: Theme.of(context).colorScheme.tertiaryContainer,
            child: const ListTile(
              leading: Icon(Icons.person_outline),
              title: Text('Profil bilgileri eksik'),
              subtitle: Text(
                'Otomatik form doldurma için sağ üstteki "Profil" düğmesinden bilgilerinizi bir kez kaydedin (şifreli olarak yalnızca cihazınızda saklanır).',
              ),
            ),
          ),
      ],
    );
  }
}

/// City, district, neighborhood, street, door, GPS coordinates, and OSM attribution (S-31).
class ComposerLocationSection extends StatelessWidget {
  final String title;
  final bool isIstanbul;
  final bool isBusyLocation;
  final bool showOutsideDistrictWarning;
  final bool showOsmAttribution;
  final String district;
  final String? resolvedIstanbulDistrict;
  final String neighborhood;
  final List<String> neighborhoods;
  final List<String> availableStreets;
  final List<String> prioritizedStreets;
  final bool isLoadingStreets;
  final String? streetHelperText;
  final double? latitude;
  final double? longitude;
  final LocationSource locationSource;
  final bool includeCoordinatesInText;
  final TextEditingController cityController;
  final TextEditingController districtController;
  final TextEditingController neighborhoodController;
  final TextEditingController streetController;
  final TextEditingController doorController;
  final TextEditingController extraAddressController;
  final VoidCallback onDetectGps;
  final ValueChanged<String> onCityChanged;
  final ValueChanged<String> onIstanbulDistrictChanged;
  final ValueChanged<String> onFreeTextDistrictChanged;
  final ValueChanged<String> onNeighborhoodChanged;
  final ValueChanged<String> onStreetChanged;
  final ValueChanged<String> onDoorChanged;
  final ValueChanged<String> onExtraAddressChanged;
  final ValueChanged<bool> onToggleIncludeCoordinates;
  final VoidCallback onClearCoordinates;

  const ComposerLocationSection({
    super.key,
    required this.title,
    required this.isIstanbul,
    required this.isBusyLocation,
    required this.showOutsideDistrictWarning,
    required this.showOsmAttribution,
    required this.district,
    required this.resolvedIstanbulDistrict,
    required this.neighborhood,
    required this.neighborhoods,
    required this.availableStreets,
    required this.prioritizedStreets,
    required this.isLoadingStreets,
    required this.streetHelperText,
    required this.latitude,
    required this.longitude,
    required this.locationSource,
    required this.includeCoordinatesInText,
    required this.cityController,
    required this.districtController,
    required this.neighborhoodController,
    required this.streetController,
    required this.doorController,
    required this.extraAddressController,
    required this.onDetectGps,
    required this.onCityChanged,
    required this.onIstanbulDistrictChanged,
    required this.onFreeTextDistrictChanged,
    required this.onNeighborhoodChanged,
    required this.onStreetChanged,
    required this.onDoorChanged,
    required this.onExtraAddressChanged,
    required this.onToggleIncludeCoordinates,
    required this.onClearCoordinates,
  });

  @override
  Widget build(BuildContext context) {
    return ComposerSectionCard(
      title: title,
      trailing: isBusyLocation
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : TextButton.icon(
              onPressed: onDetectGps,
              icon: const Icon(Icons.my_location, size: 18),
              label: const Text('GPS Bul'),
            ),
      child: Column(
        children: [
          if (showOutsideDistrictWarning)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Uyarı: Konum "$district" ilçesini gösteriyor; seçili ilçe belediyesi bu sınırların dışında kalıyor.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          SearchableOptionField(
            controller: cityController,
            dropdownButtonKey: const ValueKey('composer_city_dropdown_btn'),
            labelText: 'İl *',
            hintText: 'İl seçin veya yazın',
            options: kTurkishCities,
            pickerTitle: 'İl Seç',
            pickerSearchHint: 'İl ara...',
            onChanged: onCityChanged,
          ),
          const SizedBox(height: 10),
          if (isIstanbul)
            DropdownButtonFormField<String>(
              key: ValueKey('dist_$district'),
              initialValue: resolvedIstanbulDistrict,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'İlçe *',
                border: OutlineInputBorder(),
              ),
              items: kIstanbulDistricts
                  .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                  .toList(),
              onChanged: (val) {
                if (val != null) onIstanbulDistrictChanged(val);
              },
            )
          else
            TextField(
              key: const ValueKey('composer_district_text_field'),
              controller: districtController,
              decoration: const InputDecoration(
                labelText: 'İlçe *',
                hintText: 'Örn: Çankaya',
                border: OutlineInputBorder(),
              ),
              onChanged: onFreeTextDistrictChanged,
            ),
          const SizedBox(height: 10),
          SearchableOptionField(
            controller: neighborhoodController,
            dropdownButtonKey:
                const ValueKey('composer_neighborhood_dropdown_btn'),
            labelText: 'Mahalle *',
            hintText: neighborhoods.isNotEmpty
                ? 'Listeden seçin veya yazın'
                : 'Örn: Caferağa veya Moda',
            options: neighborhoods,
            pickerTitle: district.trim().isNotEmpty
                ? '${district.trim()} — Mahalle Seç'
                : 'Mahalle Seç',
            pickerSearchHint: 'Mahalle ara veya yaz...',
            onChanged: onNeighborhoodChanged,
          ),
          const SizedBox(height: 10),
          SearchableOptionField(
            controller: streetController,
            dropdownButtonKey: const ValueKey('composer_street_dropdown_btn'),
            labelText: 'Cadde / Sokak',
            hintText: 'Örn: Büyükdere Cd veya Bağdat Cd',
            helperText: streetHelperText,
            options: isIstanbul ? availableStreets : const [],
            prioritizedOptions: isIstanbul ? prioritizedStreets : const [],
            isLoadingOptions: isIstanbul && isLoadingStreets,
            pickerTitle: neighborhood.trim().isNotEmpty
                ? '${neighborhood.trim()} — Cadde / Sokak'
                : '${district.trim()} — Cadde / Sokak',
            pickerSearchHint: 'Cadde / sokak ara (örn. büyükdere cd)...',
            onChanged: onStreetChanged,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                flex: 1,
                child: TextField(
                  controller: doorController,
                  decoration: const InputDecoration(
                    labelText: 'Kapı No',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: onDoorChanged,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: extraAddressController,
                  decoration: const InputDecoration(
                    labelText: 'Ek Adres / Tarif',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: onExtraAddressChanged,
                ),
              ),
            ],
          ),
          if (latitude != null && longitude != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Koordinat (${locationSource.name.toUpperCase()}): '
                '${latitude!.toStringAsFixed(5)}, ${longitude!.toStringAsFixed(5)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            Row(
              children: [
                Flexible(
                  child: FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('Metne GPS ekle'),
                    selected: includeCoordinatesInText,
                    onSelected: onToggleIncludeCoordinates,
                  ),
                ),
                IconButton(
                  key: const ValueKey('clear_coords_btn'),
                  tooltip: 'Koordinatı temizle',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.location_off_outlined, size: 18),
                  onPressed: onClearCoordinates,
                ),
              ],
            ),
          ],
          if (showOsmAttribution) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Adres çözümleme: © OpenStreetMap katkıda bulunanlar (Nominatim)',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

