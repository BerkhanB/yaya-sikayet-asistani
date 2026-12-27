import 'package:material_ui/material_ui.dart';

import '../../data/history/history_matcher.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_template.dart';
import '../../domain/services/photo_triage.dart';
import '../../portals/portal_adapter.dart';
import 'quick_address.dart';
import 'quick_photo.dart';

/// Last screen of a complaint: everything that will be sent, on one
/// page. Each part has its own button that changes only that part.
class QuickCheckView extends StatelessWidget {
  final ComplaintDraft draft;
  final ComplaintTemplate template;
  final List<PortalAdapter> portals;
  final List<QuickPhoto> photos;
  final bool isLocating;
  final bool addressLookupAllowed;
  final PhotoLocationPolicy locationPolicy;
  final QuickAddress? address;
  final bool addressConfirmed;

  /// Open earlier complaints that the text can refer to.
  final List<PriorComplaintMatch> related;
  final bool opensAutofill;

  /// False once an institution received this incident: only what is still to
  /// be sent can change then.
  final bool canEditIncident;
  final ValueChanged<PlateCandidate> onEditPlate;
  final VoidCallback onAddPlate;
  final ValueChanged<PlateCandidate> onConfirmPlate;
  final ValueChanged<PlateCandidate> onRemovePlate;
  final VoidCallback onEditVehicle;
  final VoidCallback onEditNote;
  final VoidCallback onEditTime;
  final VoidCallback onAddPhoto;
  final ValueChanged<QuickPhoto> onRemovePhoto;
  final VoidCallback onEditTopic;
  final VoidCallback onEditAddress;

  /// Null when no institution is known for the address yet.
  final VoidCallback? onEditPortals;
  final VoidCallback onEditTexts;
  final ValueChanged<String> onSelectSubOption;
  final VoidCallback onAllowAddressLookup;
  final VoidCallback onRetryLocation;
  final ValueChanged<bool> onConfirmAddress;
  final void Function(String recordId, bool cite) onCite;
  final VoidCallback onSubmit;

  const QuickCheckView({
    super.key,
    required this.draft,
    required this.template,
    required this.portals,
    required this.photos,
    required this.isLocating,
    required this.addressLookupAllowed,
    required this.locationPolicy,
    required this.address,
    required this.addressConfirmed,
    required this.related,
    required this.opensAutofill,
    required this.canEditIncident,
    required this.onEditPlate,
    required this.onAddPlate,
    required this.onConfirmPlate,
    required this.onRemovePlate,
    required this.onEditVehicle,
    required this.onEditNote,
    required this.onEditTime,
    required this.onAddPhoto,
    required this.onRemovePhoto,
    required this.onEditTopic,
    required this.onEditAddress,
    required this.onEditPortals,
    required this.onEditTexts,
    required this.onSelectSubOption,
    required this.onAllowAddressLookup,
    required this.onRetryLocation,
    required this.onConfirmAddress,
    required this.onCite,
    required this.onSubmit,
  });

  bool get _hasAddress => address?.isComplete ?? false;

  bool get _mustConfirmAddress =>
      _hasAddress &&
      address!.origin == AddressOrigin.found &&
      locationPolicy == PhotoLocationPolicy.currentNeedsConfirmation;

  bool get _canSubmit =>
      !isLocating &&
      _hasAddress &&
      portals.isNotEmpty &&
      (!_mustConfirmAddress || addressConfirmed);

  String get _observedAtText {
    String two(int v) => v.toString().padLeft(2, '0');
    final t = draft.observedAt;
    return '${two(t.day)}.${two(t.month)}.${t.year} ${two(t.hour)}:${two(t.minute)}';
  }

  String get _submitLabel {
    if (portals.isNotEmpty && portals.every((p) => p.isWhatsAppChannel)) {
      return 'WhatsApp ile gönder';
    }
    final name = portals.isEmpty ? 'Portal' : portals.first.shortName;
    return opensAutofill
        ? '$name formunu aç ve doldur'
        : 'Metni kopyala ve $name sitesini aç';
  }

  /// The bottom button leads to whatever is still missing.
  (String, VoidCallback?) get _nextStep {
    if (isLocating) return (_submitLabel, null);
    if (!_hasAddress) return ('Adresi yaz', onEditAddress);
    if (portals.isEmpty) return ('Kurum seç', onEditPortals);
    return (_submitLabel, _canSubmit ? onSubmit : null);
  }

  @override
  Widget build(BuildContext context) {
    final (nextLabel, onNext) = _nextStep;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            children: [
              _buildIncident(context),
              const SizedBox(height: 14),
              _buildAddress(context),
              const SizedBox(height: 14),
              _buildTopic(context),
              if (related.isNotEmpty) ...[
                const SizedBox(height: 14),
                _buildRelated(context),
              ],
              const SizedBox(height: 14),
              _buildDestination(context),
              if (portals.isNotEmpty) ...[
                const SizedBox(height: 14),
                _buildTexts(context),
              ],
            ],
          ),
        ),
        Material(
          elevation: 3,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                ),
                onPressed: onNext,
                child: Text(
                  nextLabel,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildIncident(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final error = Theme.of(context).colorScheme.error;
    final confirmed =
        draft.plateCandidates.where((p) => p.isVerified).toList();
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final photo in photos)
                _PhotoThumbnail(
                  photo: photo,
                  onRemove:
                      canEditIncident ? () => onRemovePhoto(photo) : null,
                ),
              if (canEditIncident)
                SizedBox.square(
                  dimension: _PhotoThumbnail.size,
                  child: IconButton.outlined(
                    tooltip: 'Fotoğraf ekle',
                    style: IconButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: onAddPhoto,
                    icon: const Icon(Icons.add_a_photo_outlined),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (photos.isEmpty && template.requiresPlate)
            const Text(
              'Hatalı park şikayetinde fotoğraf işlem yapılmasını kolaylaştırır.',
            ),
          if (template.requiresPlate) ...[
            for (final plate in confirmed)
              _EditableLine(
                title: Text(
                  plate.plate,
                  style:
                      text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
                action: 'Değiştir',
                semanticAction: 'Plakayı değiştir',
                onPressed: () => onEditPlate(plate),
              ),
            if (confirmed.isEmpty)
              _EditableLine(
                title: Text(
                  'Plaka girilmedi',
                  style: text.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: error,
                  ),
                ),
                action: 'Ekle',
                semanticAction: 'Plaka ekle',
                onPressed: onAddPlate,
              ),
            for (final plate in draft.unverifiedPlates)
              InputChip(
                avatar: const Icon(Icons.help_outline, size: 18),
                label: Text('Onayla: ${plate.plate}'),
                onPressed: () => onConfirmPlate(plate),
                onDeleted: () => onRemovePlate(plate),
              ),
            if (draft.vehicleDescription.isNotEmpty)
              _EditableLine(
                title: Text(draft.vehicleDescription, style: text.bodyLarge),
                action: 'Değiştir',
                semanticAction: 'Marka ve rengi değiştir',
                onPressed: onEditVehicle,
              ),
          ],
          _EditableLine(
            title: Text(_observedAtText, style: text.bodyLarge),
            action: 'Değiştir',
            semanticAction: 'Zamanı değiştir',
            onPressed: canEditIncident ? onEditTime : null,
          ),
          if (draft.userNote.isNotEmpty)
            _EditableLine(
              title: Text(draft.userNote, style: text.bodyLarge),
              action: 'Değiştir',
              semanticAction: 'Notu değiştir',
              onPressed: onEditNote,
            ),
          // Optional parts share one row, so the address stays in view.
          Wrap(
            spacing: 12,
            children: [
              if (confirmed.isNotEmpty)
                TextButton(
                  style: _inlineButton,
                  onPressed: onAddPlate,
                  child: const Text('Başka plaka ekle'),
                ),
              if (template.requiresPlate && draft.vehicleDescription.isEmpty)
                TextButton(
                  style: _inlineButton,
                  onPressed: onEditVehicle,
                  child: const Text('Marka / renk ekle'),
                ),
              if (draft.userNote.isEmpty)
                TextButton(
                  style: _inlineButton,
                  onPressed: onEditNote,
                  child: const Text('Not ekle'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTopic(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _EditableLine(
            title: Text(
              template.shortTitle,
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            action: 'Değiştir',
            semanticAction: 'Konuyu değiştir',
            onPressed: canEditIncident ? onEditTopic : null,
          ),
          if (template.subOptions.length > 1) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final option in template.subOptions)
                  ChoiceChip(
                    label: Text(option.label),
                    selected: option.id == draft.selectedSubOptionId,
                    onSelected: (_) => onSelectSubOption(option.id),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRelated(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'İlgili açık kayıtlarınız',
            style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          Text(
            'Seçili olanlardan metinde söz edilir.',
            style: text.bodySmall,
          ),
          for (final match in related)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: draft.referencedRecordIds.contains(match.record.id),
              onChanged: (v) => onCite(match.record.id, v ?? false),
              title: Text(
                '${match.record.formattedDate}, ${match.record.templateTitle}',
              ),
              subtitle: Text(
                [
                  match.reasonLabel,
                  if (match.record.trackingNumber.isNotEmpty)
                    'Takip: ${match.record.trackingNumber}',
                ].join(', '),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAddress(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (isLocating) {
      return _Panel(
        child: Row(
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 14),
            const Expanded(child: Text('Adres bulunuyor…')),
            TextButton(
              onPressed: onEditAddress,
              child: const Text('Elle yaz'),
            ),
          ],
        ),
      );
    }

    if (_hasAddress) {
      final place = [
        if (draft.street.isNotEmpty) draft.street,
        if (draft.doorNo.isNotEmpty) 'No: ${draft.doorNo}',
      ].join(' ');
      return _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _EditableLine(
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    place.isEmpty ? draft.neighborhood : place,
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    [
                      if (place.isNotEmpty) draft.neighborhood,
                      draft.district,
                      draft.city,
                    ].join(', '),
                    style: text.bodyMedium,
                  ),
                  if (draft.extraAddress.isNotEmpty)
                    Text(draft.extraAddress, style: text.bodyMedium),
                  Text(
                    switch (address!.origin) {
                      AddressOrigin.user => 'Adresi siz kaydettiniz',
                      AddressOrigin.previousRecord =>
                        'Önceki kaydınızdan alındı',
                      AddressOrigin.found =>
                        locationPolicy == PhotoLocationPolicy.photo
                            ? 'Fotoğrafın konumundan bulundu'
                            : 'Telefonunuzun konumundan bulundu',
                    },
                    style: text.bodySmall,
                  ),
                ],
              ),
              action: 'Değiştir',
              semanticAction: 'Adresi değiştir',
              onPressed: canEditIncident ? onEditAddress : null,
            ),
            if (_mustConfirmAddress)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: addressConfirmed,
                onChanged: (v) => onConfirmAddress(v ?? false),
                title: Text(
                  photos.isEmpty
                      ? 'Sorun bu adreste'
                      : 'Fotoğraf bu adreste çekildi',
                ),
                subtitle: Text(
                  photos.isEmpty
                      ? 'Sorun başka yerdeyse adresi değiştirin.'
                      : 'Fotoğrafta konum yok. Başka yerdeyseniz adresi değiştirin.',
                ),
              ),
          ],
        ),
      );
    }

    if (address?.latitude != null && !addressLookupAllowed) {
      return _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Adresi sizin için bulalım mı?',
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Yalnızca koordinatlar telefonunuzun adres servisine veya OpenStreetMap\'e gönderilir. Bu izni Profil\'den kapatabilirsiniz.',
            ),
            const SizedBox(height: 10),
            FilledButton.tonal(
              onPressed: onAllowAddressLookup,
              child: const Text('İzin ver ve adresi bul'),
            ),
          ],
        ),
      );
    }

    final tooOld = locationPolicy == PhotoLocationPolicy.none;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Adres bulunamadı',
            style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          Text(
            tooOld
                ? 'Fotoğraf 6 saatten eski ve içinde konum yok. Adresi yazın.'
                : 'Konum açıksa tekrar deneyin veya adresi yazın.',
          ),
          if (!tooOld)
            TextButton(
              onPressed: onRetryLocation,
              child: const Text('Tekrar dene'),
            ),
        ],
      ),
    );
  }

  Widget _buildDestination(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _EditableLine(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  portals.isNotEmpty
                      ? portals.map((p) => p.displayName).join(', ')
                      : (!_hasAddress
                          ? 'Kurum adresle belirlenecek'
                          : (onEditPortals == null
                              ? 'Bu adres için tanımlı kurum yok'
                              : 'Kurum seçilmedi')),
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (portals.any((p) => p.id == 'ihbar_112'))
                  Text(
                    'Park ihbarlarını 112 işler; belediye ceza kesmez.',
                    style: text.bodySmall,
                  ),
              ],
            ),
            action: 'Değiştir',
            semanticAction: 'Kurumu değiştir',
            onPressed: onEditPortals,
          ),
        ],
      ),
    );
  }

  Widget _buildTexts(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _EditableLine(
            title: Text(
              'Şikayet metni',
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            action: 'Değiştir',
            semanticAction: 'Metni değiştir',
            onPressed: onEditTexts,
          ),
          for (final portal in portals)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 12),
              shape: const Border(),
              title: Text(
                portals.length == 1
                    ? 'Gönderilecek metni oku'
                    : '${portal.shortName} metnini oku',
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(draft.descriptionForPortal(portal.id)),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  final Widget child;

  const _Panel({required this.child});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}

final _inlineButton = TextButton.styleFrom(padding: EdgeInsets.zero);

/// A value with the button that changes only this value.
class _EditableLine extends StatelessWidget {
  final Widget title;
  final String action;

  /// Full wording for screen readers, where "Değiştir" alone says too little.
  final String semanticAction;
  final VoidCallback? onPressed;

  const _EditableLine({
    required this.title,
    required this.action,
    required this.semanticAction,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: title),
        if (onPressed != null)
          TextButton(
            onPressed: onPressed,
            child: Text(action, semanticsLabel: semanticAction),
          ),
      ],
    );
  }
}

class _PhotoThumbnail extends StatelessWidget {
  static const double size = 80;

  final QuickPhoto photo;
  final VoidCallback? onRemove;

  const _PhotoThumbnail({required this.photo, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(
            photo.bytes,
            width: size,
            height: size,
            cacheHeight: 240,
            fit: BoxFit.cover,
            semanticLabel: 'Eklenen fotoğraf',
            errorBuilder: (_, _, _) => const SizedBox(
              width: size,
              height: size,
              child: Icon(Icons.image_not_supported_outlined),
            ),
          ),
        ),
        if (onRemove != null)
          Positioned(
            top: 0,
            right: 0,
            child: IconButton.filledTonal(
              tooltip: 'Fotoğrafı çıkar',
              iconSize: 18,
              onPressed: onRemove,
              icon: const Icon(Icons.close),
            ),
          ),
      ],
    );
  }
}
