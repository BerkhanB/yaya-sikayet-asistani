import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/geo/turkish_cities.dart';
import '../../core/platform/platform_capabilities.dart';
import '../../data/history/history_matcher.dart';
import '../../data/storage/local_draft_repository.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_template.dart';
import '../../portals/istanbul_portals.dart';
import '../../portals/portal_adapter.dart';
import '../shared/searchable_option_field.dart';

/// Photo thumbnail payload shared between ComposerScreen and section widgets.
class ComposerPhotoItem {
  final String path;
  final Uint8List? bytes;

  const ComposerPhotoItem({required this.path, this.bytes});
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
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: onRestoreRecovered,
                        icon: const Icon(Icons.restore, size: 18),
                        label: const Text('Devam Et'),
                      ),
                      const SizedBox(width: 8),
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
                'Otomatik form doldurma için "Profil" sekmesinden bilgilerinizi bir kez kaydedin (şifreli olarak yalnızca cihazınızda saklanır).',
              ),
            ),
          ),
      ],
    );
  }
}

/// Category hierarchy, quick shortcuts, sub-options, and free-text note (S-31).
class ComposerCategorySection extends StatelessWidget {
  final List<ComplaintTemplate> quickTemplates;
  final List<ComplaintTemplate> allTemplates;
  final ComplaintTemplate? activeTemplate;
  final String selectedGroupId;
  final String activeTemplateId;
  final String selectedSubOptionId;
  final TextEditingController noteController;
  final TemplateMatch? suggestedTemplate;
  final VoidCallback onClearDraft;
  final ValueChanged<ComplaintTemplate> onSelectTemplate;
  final ValueChanged<String> onSelectGroup;
  final ValueChanged<String> onSelectSubOption;
  final ValueChanged<String> onNoteChanged;

  const ComposerCategorySection({
    super.key,
    required this.quickTemplates,
    required this.allTemplates,
    required this.activeTemplate,
    required this.selectedGroupId,
    required this.activeTemplateId,
    required this.selectedSubOptionId,
    required this.noteController,
    required this.suggestedTemplate,
    required this.onClearDraft,
    required this.onSelectTemplate,
    required this.onSelectGroup,
    required this.onSelectSubOption,
    required this.onNoteChanged,
  });

  @override
  Widget build(BuildContext context) {
    final tpl = activeTemplate;
    final filtered = allTemplates
        .where(
          (t) => t.groupIds.isEmpty || t.groupIds.contains(selectedGroupId),
        )
        .toList();
    final currentSubId = filtered.any((t) => t.id == activeTemplateId)
        ? activeTemplateId
        : (filtered.isNotEmpty ? filtered.first.id : null);

    return ComposerSectionCard(
      title: '1. Kategori & Şikayet Konusu',
      trailing: TextButton(
        onPressed: onClearDraft,
        child: const Text('Temizle'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Hızlı Seçim (Sık Kullanılanlar)',
            style: Theme.of(context).textTheme.labelSmall,
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: quickTemplates.map((t) {
                final selected = t.id == activeTemplateId;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    avatar: Icon(
                      selected ? Icons.check_circle : Icons.star_outline,
                      size: 16,
                    ),
                    backgroundColor: selected
                        ? Theme.of(context).colorScheme.primaryContainer
                        : null,
                    label: Text(t.shortTitle),
                    onPressed: () => onSelectTemplate(t),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            key: ValueKey('grp_$selectedGroupId'),
            initialValue: kTemplateGroups.any((g) => g.id == selectedGroupId)
                ? selectedGroupId
                : kTemplateGroups.first.id,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Ana Kategori',
              prefixIcon: Icon(Icons.category_outlined),
              border: OutlineInputBorder(),
            ),
            items: kTemplateGroups
                .map(
                  (g) => DropdownMenuItem(
                    value: g.id,
                    child: Text(g.title, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (groupId) {
              if (groupId != null) onSelectGroup(groupId);
            },
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: DropdownButtonFormField<String>(
              key: ValueKey('tpl_${selectedGroupId}_$currentSubId'),
              initialValue: currentSubId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Alt Kategori (Şikayet Konusu)',
                prefixIcon: Icon(Icons.subdirectory_arrow_right),
                border: OutlineInputBorder(),
              ),
              items: filtered
                  .map(
                    (t) => DropdownMenuItem(
                      value: t.id,
                      child: Text(t.title, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (tplId) {
                if (tplId == null) return;
                for (final t in allTemplates) {
                  if (t.id == tplId) {
                    onSelectTemplate(t);
                    return;
                  }
                }
              },
            ),
          ),
          if (tpl != null && tpl.subOptions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .surfaceContainerHighest
                    .withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Durum Detayı (metni otomatik uyarlar):',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: tpl.subOptions.map((opt) {
                      final activeOpt =
                          tpl.resolveSubOption(selectedSubOptionId)?.id ==
                              opt.id;
                      return ChoiceChip(
                        label: Text(opt.label),
                        selected: activeOpt,
                        onSelected: (_) {
                          if (!activeOpt) onSelectSubOption(opt.id);
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: noteController,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Kısa notunuz (opsiyonel — otomatik konu önerir)',
              hintText: 'Örn: Kaldırıma araç park etmiş, yaya geçişi kapanmış',
              border: OutlineInputBorder(),
            ),
            onChanged: onNoteChanged,
          ),
          if (suggestedTemplate != null) ...[
            const SizedBox(height: 8),
            ActionChip(
              avatar: const Icon(Icons.lightbulb_outline, size: 18),
              label: Text(
                'Önerilen konu: ${suggestedTemplate!.template.shortTitle} (Uygula)',
              ),
              onPressed: () => onSelectTemplate(suggestedTemplate!.template),
            ),
          ],
        ],
      ),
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
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Koordinat (${locationSource.name.toUpperCase()}): '
                    '${latitude!.toStringAsFixed(5)}, ${longitude!.toStringAsFixed(5)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(width: 4),
                FilterChip(
                  visualDensity: VisualDensity.compact,
                  label: const Text('Metne GPS ekle'),
                  selected: includeCoordinatesInText,
                  onSelected: onToggleIncludeCoordinates,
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

/// Photo strip, plate verification chips, vehicle info, and observed-at row (S-31).
class ComposerPhotoSection extends StatelessWidget {
  final ComplaintTemplate? template;
  final List<ComposerPhotoItem> photos;
  final List<PlateCandidate> unverifiedPlates;
  final List<PlateCandidate> verifiedPlates;
  final TextEditingController vehicleController;
  final String observedAtLabel;
  final bool isBusyPlate;
  final VoidCallback onPickCamera;
  final VoidCallback onPickGallery;
  final ValueChanged<ComposerPhotoItem> onTapPhoto;
  final ValueChanged<int> onRemovePhoto;
  final ValueChanged<String> onVerifyPlate;
  final ValueChanged<String> onRemovePlate;
  final VoidCallback onAddManualPlate;
  final ValueChanged<String> onVehicleChanged;
  final VoidCallback onEditObservedAt;

  const ComposerPhotoSection({
    super.key,
    required this.template,
    required this.photos,
    required this.unverifiedPlates,
    required this.verifiedPlates,
    required this.vehicleController,
    required this.observedAtLabel,
    required this.isBusyPlate,
    required this.onPickCamera,
    required this.onPickGallery,
    required this.onTapPhoto,
    required this.onRemovePhoto,
    required this.onVerifyPlate,
    required this.onRemovePlate,
    required this.onAddManualPlate,
    required this.onVehicleChanged,
    required this.onEditObservedAt,
  });

  @override
  Widget build(BuildContext context) {
    return ComposerSectionCard(
      title: '2. Fotoğraf & Plaka',
      trailing: isBusyPlate
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (template?.requiresPlate == true && photos.isEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .secondaryContainer
                    .withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Hatalı park şikayetlerinde fotoğraf eklemeniz işlem yapılması için çok daha faydalıdır.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onPickCamera,
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: const Text('Fotoğraf Çek'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onPickGallery,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Galeriden Seç'),
                ),
              ),
            ],
          ),
          if (photos.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 76,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: photos.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final p = photos[idx];
                  return Stack(
                    children: [
                      InkWell(
                        onTap: p.bytes == null ? null : () => onTapPhoto(p),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: p.bytes != null
                              ? Image.memory(
                                  p.bytes!,
                                  width: 76,
                                  height: 76,
                                  cacheWidth: 180,
                                  fit: BoxFit.cover,
                                )
                              : Container(
                                  width: 76,
                                  height: 76,
                                  color: Colors.black12,
                                  child: const Icon(Icons.image),
                                ),
                        ),
                      ),
                      Positioned(
                        top: 2,
                        right: 2,
                        child: InkWell(
                          onTap: () => onRemovePhoto(idx),
                          child: const CircleAvatar(
                            radius: 10,
                            backgroundColor: Colors.black54,
                            child: Icon(
                              Icons.close,
                              size: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Fotoğrafa dokunarak plaka yakınlaştırma ekranını tekrar açabilirsiniz.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ...unverifiedPlates.map(
                (cand) => InputChip(
                  avatar: const Icon(Icons.help_outline, size: 16),
                  backgroundColor: Colors.amber.withValues(alpha: 0.25),
                  label: Text('Onayla: ${cand.plate}'),
                  onPressed: () => onVerifyPlate(cand.canonical),
                  onDeleted: () => onRemovePlate(cand.canonical),
                ),
              ),
              ...verifiedPlates.map(
                (cand) => InputChip(
                  avatar: const Icon(Icons.verified_outlined, size: 16),
                  label: Text(cand.plate),
                  onDeleted: () => onRemovePlate(cand.canonical),
                ),
              ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 16),
                label: const Text('Plaka Ekle'),
                onPressed: onAddManualPlate,
              ),
            ],
          ),
          if (template?.requiresPlate == true) ...[
            const SizedBox(height: 10),
            TextField(
              controller: vehicleController,
              decoration: const InputDecoration(
                labelText: 'Araç marka / renk (opsiyonel — 112 ihbarı için)',
                hintText: 'Örn: Beyaz Renault Megane',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: onVehicleChanged,
            ),
          ],
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    observedAtLabel,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('edit_observed_at_btn'),
                  onPressed: onEditObservedAt,
                  icon: const Icon(Icons.edit_calendar_outlined, size: 16),
                  label: const Text('Değiştir'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Related open prior complaints checklist for citation (S-31).
class ComposerHistoryCitationSection extends StatelessWidget {
  final List<PriorComplaintMatch> relatedHistory;
  final List<String> referencedRecordIds;
  final void Function(String recordId, bool checked) onToggleRecord;

  const ComposerHistoryCitationSection({
    super.key,
    required this.relatedHistory,
    required this.referencedRecordIds,
    required this.onToggleRecord,
  });

  @override
  Widget build(BuildContext context) {
    if (relatedHistory.isEmpty) return const SizedBox.shrink();
    return ComposerSectionCard(
      title: '4. İlgili Açık Geçmiş Şikayetler (${relatedHistory.length})',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Seçtiğiniz açık kayıtlar kurum ve takip numarasıyla dilekçeye eklenir:',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          ...relatedHistory.map((m) {
            final checked = referencedRecordIds.contains(m.record.id);
            final track = m.record.trackingNumber.isNotEmpty
                ? ' • Takip: ${m.record.trackingNumber}'
                : '';
            return CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: checked,
              title: Text('${m.record.formattedDate} — ${m.reasonLabel}$track'),
              subtitle: Text(
                '${m.record.templateTitle} (${m.record.shortLocation})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onChanged: (val) => onToggleRecord(m.record.id, val == true),
            );
          }),
        ],
      ),
    );
  }
}

/// Petition text editors, target portal chips, parking tip, and submit CTA (S-31).
class ComposerSubmissionSection extends StatelessWidget {
  final ComplaintTemplate? template;
  final List<PortalAdapter> availablePortals;
  final List<String> selectedPortalIds;
  final TextEditingController descriptionController;
  final TextEditingController ihbar112Controller;
  final bool show112Editor;
  final bool showMunicipalEditor;
  final bool showParkingMunicipalityHint;
  final bool onlyWhatsAppSelected;
  final VoidCallback onRefreshText;
  final ValueChanged<String> on112TextChanged;
  final ValueChanged<String> onMunicipalTextChanged;
  final void Function(String portalId, bool selected) onTogglePortal;
  final VoidCallback onSubmit;

  const ComposerSubmissionSection({
    super.key,
    required this.template,
    required this.availablePortals,
    required this.selectedPortalIds,
    required this.descriptionController,
    required this.ihbar112Controller,
    required this.show112Editor,
    required this.showMunicipalEditor,
    required this.showParkingMunicipalityHint,
    required this.onlyWhatsAppSelected,
    required this.onRefreshText,
    required this.on112TextChanged,
    required this.onMunicipalTextChanged,
    required this.onTogglePortal,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return ComposerSectionCard(
      title: '5. Dilekçe Metni & Hedef Kurumlar',
      trailing: TextButton.icon(
        onPressed: onRefreshText,
        icon: const Icon(Icons.refresh, size: 18),
        label: const Text('Yenile'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (show112Editor) ...[
            TextField(
              controller: ihbar112Controller,
              maxLines: 3,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText:
                    '112 İhbar Web Metni (${ihbar112Controller.text.trim().length}/3000 karakter)',
                helperText: ihbar112Controller.text.trim().length < 50
                    ? '112 için en az 50 karakter gerekir'
                    : (ihbar112Controller.text.trim().length > 3000
                        ? '112 için en fazla 3000 karakter olabilir'
                        : null),
              ),
              onChanged: on112TextChanged,
            ),
            if (showMunicipalEditor) const SizedBox(height: 12),
          ],
          if (showMunicipalEditor)
            TextField(
              controller: descriptionController,
              maxLines: 7,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText:
                    'Belediye Açıklaması (${descriptionController.text.trim().length}/2000 karakter)',
                helperText: descriptionController.text.trim().length < 10
                    ? 'En az 10 karakter gerekir'
                    : (descriptionController.text.trim().length > 2000
                        ? 'En fazla 2000 karakter olabilir'
                        : null),
              ),
              onChanged: onMunicipalTextChanged,
            ),
          const SizedBox(height: 12),
          Text(
            'Hedef Kurumlar (${template?.municipalContentType ?? 'ŞİKAYET'}):',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: availablePortals.map((portal) {
              final selected = selectedPortalIds.contains(portal.id);
              final hasSms = portal.verificationMode ==
                      PortalVerificationMode.recaptchaAndSmsOtp ||
                  portal.verificationMode ==
                      PortalVerificationMode.imageCaptchaAndSmsOtp ||
                  portal.verificationMode == PortalVerificationMode.smsOtp;
              return FilterChip(
                avatar: portal.isWhatsAppChannel
                    ? const Icon(Icons.chat_outlined, size: 16)
                    : (portal.authMode == PortalAuthMode.edevletManual
                        ? const Icon(Icons.account_balance_outlined, size: 16)
                        : (hasSms
                            ? const Icon(Icons.sms_outlined, size: 16)
                            : null)),
                label: Text(portal.displayName),
                selected: selected,
                onSelected: (val) => onTogglePortal(portal.id, val),
              );
            }).toList(),
          ),
          if (showParkingMunicipalityHint) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline, size: 17),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Not: Belediyeler hatalı park cezası kesmez, bu bildirimleri 112\'ye yönlendirir. Belediyeyi yalnızca duba/engelleyici veya zabıta denetimi de talep ediyorsanız ekleyin.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onSubmit,
              icon: Icon(
                onlyWhatsAppSelected
                    ? Icons.chat_outlined
                    : (PlatformCapabilities.supportsWebViewAutofill
                        ? Icons.send_to_mobile
                        : Icons.open_in_new),
              ),
              label: Text(
                onlyWhatsAppSelected
                    ? 'WhatsApp ile Gönder'
                    : (PlatformCapabilities.supportsWebViewAutofill
                        ? 'Portalı Aç ve Otomatik Doldur'
                        : 'Kopyala ve Portalı Aç (Web Modu)'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
