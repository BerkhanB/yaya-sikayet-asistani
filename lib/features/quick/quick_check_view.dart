import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';
import '../../data/history/history_matcher.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_template.dart';
import '../../domain/services/photo_triage.dart';
import '../../portals/portal_adapter.dart';
import '../../portals/portal_security_guard.dart';
import '../shared/app_widgets.dart';
import 'quick_address.dart';
import 'quick_parking_steps.dart';
import 'photo_crop_page.dart';
import 'quick_photo.dart';

/// Last screen of a complaint: everything that will be sent, one short row for
/// each part. Its button changes only that part; a row opens by itself only
/// when it needs the user.
class QuickCheckView extends StatefulWidget {
  final ComplaintDraft draft;
  final ComplaintTemplate template;
  final List<PortalAdapter> portals;
  final List<QuickPhoto> photos;

  /// Still looking for plates in the photos.
  final bool isReadingPlates;

  /// False until the user has picked the topic's detail.
  final bool subOptionChosen;

  /// The user wrote the text; the app no longer changes it by itself.
  final bool isOwnText;
  final bool isLocating;
  final bool addressLookupAllowed;
  final PhotoLocationPolicy locationPolicy;
  final QuickAddress? address;
  final bool addressConfirmed;

  /// Open earlier complaints that the text can refer to.
  final List<PriorComplaintMatch> related;

  /// The metropolitan municipality looks after this street.
  final bool onMainRoad;
  final bool opensAutofill;

  /// False once an institution received this incident: only what is still to
  /// be sent can change then.
  final bool canEditIncident;

  /// Institutions this incident was already saved for.
  final List<PortalAdapter> sentPortals;

  /// What the official forms ask for and the user has not saved in the app.
  final List<String> missingProfile;
  final VoidCallback onEditProfile;
  final ValueChanged<PlateCandidate> onEditPlate;
  final VoidCallback onAddPlate;
  final ValueChanged<PlateCandidate> onConfirmPlate;
  final ValueChanged<PlateCandidate> onRemovePlate;
  final VoidCallback onEditVehicle;
  final VoidCallback onEditNote;
  final VoidCallback onEditTime;
  final VoidCallback onAddPhoto;
  final ValueChanged<QuickPhoto> onRemovePhoto;

  /// Null where photos cannot be cropped.
  final Future<void> Function(QuickPhoto, CropFrame)? onCropPhoto;
  final VoidCallback onEditTopic;
  final VoidCallback onEditAddress;

  /// Null when no institution is known for the address yet.
  final VoidCallback? onEditPortals;

  /// Answers true when the user saved the text.
  final Future<bool> Function() onEditTexts;
  final ValueChanged<String> onSelectSubOption;
  final VoidCallback onAllowAddressLookup;
  final VoidCallback onRetryLocation;
  final VoidCallback onConfirmAddress;
  final void Function(String recordId, bool cite) onCite;
  final VoidCallback onSubmit;

  const QuickCheckView({
    super.key,
    required this.draft,
    required this.template,
    required this.portals,
    required this.photos,
    required this.isReadingPlates,
    required this.subOptionChosen,
    required this.isOwnText,
    required this.isLocating,
    required this.addressLookupAllowed,
    required this.locationPolicy,
    required this.address,
    required this.addressConfirmed,
    required this.related,
    required this.onMainRoad,
    required this.opensAutofill,
    required this.canEditIncident,
    required this.sentPortals,
    required this.missingProfile,
    required this.onEditProfile,
    required this.onEditPlate,
    required this.onAddPlate,
    required this.onConfirmPlate,
    required this.onRemovePlate,
    required this.onEditVehicle,
    required this.onEditNote,
    required this.onEditTime,
    required this.onAddPhoto,
    required this.onRemovePhoto,
    required this.onCropPhoto,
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

  @override
  State<QuickCheckView> createState() => _QuickCheckViewState();
}

class _QuickCheckViewState extends State<QuickCheckView> {
  final _topicPart = GlobalKey();
  final _platePart = GlobalKey();
  final _addressPart = GlobalKey();
  final _destinationPart = GlobalKey();
  final _textPart = GlobalKey();

  /// The answers the next part waits for; the arrow points to them.
  final _answers = GlobalKey();

  /// The part the page has led to; null when nothing waited for the user.
  GlobalKey? _ledTo;

  /// The user wanted to go on, so what is missing is now shown as an error.
  bool _triedToSend = false;

  /// Once the user approved the address, the page leads on to the text and then
  /// to the bottom button. It only shows the way; nothing is locked.
  bool _isGuiding = false;

  bool _showsDetails = false;
  bool _showsText = false;
  bool _showsRelated = false;
  bool _showsExtras = false;

  /// The text the user found right. Another text has to be read again.
  String? _approvedText;

  @override
  void initState() {
    super.initState();
    _leadOn();
  }

  @override
  void didUpdateWidget(QuickCheckView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wroteAddress = !identical(widget.address, oldWidget.address) &&
        widget.address?.origin == AddressOrigin.user;
    if (wroteAddress || widget.addressConfirmed && !oldWidget.addressConfirmed) {
      _isGuiding = true;
      _approvedText = null;
      _ledTo = null;
    }
    _leadOn();
  }

  String get _allTexts => widget.portals
      .map((p) => widget.draft.descriptionForPortal(p.id))
      .join('\n');

  List<PortalDescriptionIssue> get _lengthIssues =>
      PortalSecurityGuard.validateDescriptions(widget.draft, widget.portals);

  /// What still needs the user before the official page can be opened, in the
  /// order of the page. Optional parts are never in here.
  List<({GlobalKey part, String name})> get _missing => [
        if (!widget.subOptionChosen) (part: _topicPart, name: 'Konu ayrıntısı'),
        if (widget.template.requiresPlate &&
            widget.draft.unverifiedPlates.isNotEmpty)
          (part: _platePart, name: 'Plaka'),
        if (widget.isLocating || !_hasAddress || _mustConfirmAddress)
          (part: _addressPart, name: 'Olay konumu')
        else if (widget.portals.isEmpty)
          (part: _destinationPart, name: 'Kurum'),
        if (_showsTexts && _lengthIssues.isNotEmpty)
          (part: _textPart, name: 'Başvuru metni'),
      ];

  /// The text says what happened, so it waits for the topic's detail.
  bool get _showsTexts => widget.portals.isNotEmpty && widget.subOptionChosen;

  /// Where the user has to look now; null when only the button is left.
  GlobalKey? get _nextPart {
    for (final (:part, name: _) in _missing) {
      // While the address is looked up, there is nothing to answer.
      if (part != _addressPart || !widget.isLocating) return part;
    }
    return _guidesToText ? _textPart : null;
  }

  /// A part without answers of its own is shown as a whole.
  GlobalKey? get _nextStepKey {
    final next = _nextPart;
    final hasAnswers = next == _topicPart ||
        next == _platePart ||
        next == _addressPart && _mustConfirmAddress ||
        next == _textPart && _guidesToText;
    return hasAnswers ? _answers : next;
  }

  /// Goes to the next part by itself, but never back up while the user is busy
  /// further down: there the arrow shows the way.
  void _leadOn() {
    final parts = [
      _topicPart,
      _platePart,
      _addressPart,
      _destinationPart,
      _textPart,
    ];
    final next = _nextPart;
    final before = _ledTo;
    if (next == before) return;
    _ledTo = next;
    if (next == null) return;
    if (before == null || parts.indexOf(next) > parts.indexOf(before)) {
      _scrollTo(next);
    }
  }

  bool get _canGuide => _isGuiding && _missing.isEmpty;

  bool get _guidesToText => _canGuide && _approvedText != _allTexts;

  bool get _guidesToSend => _canGuide && _approvedText == _allTexts;

  Future<void> _editTexts() async {
    if (!await widget.onEditTexts()) return;
    // The saved text arrives with the next build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _approvedText = _allTexts);
    });
  }

  void _scrollTo(GlobalKey part) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) scrollToPart(part.currentContext);
      });

  void _showMissing(GlobalKey part) {
    setState(() => _triedToSend = true);
    _scrollTo(part);
  }

  bool get _hasAddress => widget.address?.isComplete ?? false;

  bool get _mustConfirmAddress =>
      _hasAddress &&
      widget.address!.origin == AddressOrigin.found &&
      widget.locationPolicy == PhotoLocationPolicy.currentNeedsConfirmation &&
      !widget.addressConfirmed;

  String get _observedAtText {
    String two(int v) => v.toString().padLeft(2, '0');
    final t = widget.draft.observedAt;
    return '${two(t.day)}.${two(t.month)}.${t.year} ${two(t.hour)}:${two(t.minute)}';
  }

  String get _submitLabel {
    if (widget.portals.every((p) => p.isWhatsAppChannel)) {
      return 'WhatsApp ile gönder';
    }
    final name = widget.portals.first.shortName;
    if (widget.sentPortals.isNotEmpty) return 'Sıradaki başvuruyu aç: $name';
    if (widget.portals.length > 1) return 'İlk başvuruyu aç: $name';
    return widget.opensAutofill
        ? '$name formunu aç ve doldur'
        : 'Metni kopyala ve $name sitesini aç';
  }

  /// The bottom button leads to whatever is still missing.
  (String, VoidCallback) get _nextStep {
    final missing = _missing;
    if (missing.isEmpty) return (_submitLabel, widget.onSubmit);
    final part = missing.first.part;
    if (part == _addressPart && !widget.isLocating && !_hasAddress) {
      return ('Adresi yaz', widget.onEditAddress);
    }
    final onEditPortals = widget.onEditPortals;
    if (part == _destinationPart && onEditPortals != null) {
      return ('Kurum seç', onEditPortals);
    }
    return ('Eksik bilgileri kontrol et', () => _showMissing(part));
  }

  /// What the user still has to do with the address.
  (NoticeTone, String)? get _addressNotice {
    if (widget.isLocating) {
      return _triedToSend
          ? (
              NoticeTone.error,
              'Adres hâlâ bulunuyor. Bekleyin veya adresi elle yazın.',
            )
          : null;
    }
    if (!_hasAddress) return (NoticeTone.attention, 'Adres gerekli');
    if (!_mustConfirmAddress) return null;
    return _triedToSend
        ? (
            NoticeTone.error,
            'Devam etmek için adresin doğru olup olmadığını seçin.',
          )
        : (NoticeTone.attention, 'Adresi kontrol edin');
  }

  /// What is still open, or that everything is ready but not sent.
  String get _status {
    final missing = _missing;
    if (missing.isNotEmpty) {
      return 'Eksik: ${missing.map((m) => m.name).join(', ')}';
    }
    return widget.missingProfile.isEmpty
        ? 'Hazır, henüz gönderilmedi'
        : 'Kişisel bilgileriniz eksik, formda siz yazarsınız';
  }

  @override
  Widget build(BuildContext context) {
    final (nextLabel, onNext) = _nextStep;
    return AppPageBody(
      nextStep: _nextStepKey,
      bottom: MarkedAnswer(
        isMarked: _guidesToSend,
        text: _guidesToSend ? 'Metin tamam, sıradaki adım' : _status,
        textAlign: TextAlign.center,
        radius: AppSpacing.controlRadius,
        child: FilledButton(
          onPressed: onNext,
          child: Text(nextLabel, textAlign: TextAlign.center),
        ),
      ),
      children: [
        _buildIncident(context),
        RowsCard(
          rows: [
            KeyedSubtree(key: _topicPart, child: _buildTopic()),
            if (widget.template.requiresPlate) ..._buildPlates(),
            KeyedSubtree(key: _addressPart, child: _buildAddress()),
            KeyedSubtree(key: _destinationPart, child: _buildDestination()),
            if (_showsTexts)
              KeyedSubtree(key: _textPart, child: _buildTexts(context)),
            if (widget.missingProfile.isNotEmpty)
              SummaryRow(
                state: PartState.attention,
                title: 'Kişisel bilgileriniz',
                value: '${widget.missingProfile.length} bilgi eksik',
                detail:
                    '${widget.missingProfile.join(', ')}. Kaydederseniz form kendiliğinden dolar.',
                action: 'Tamamla',
                semanticAction: 'Kişisel bilgileri tamamla',
                onPressed: widget.onEditProfile,
              ),
            if (widget.related.isNotEmpty) _buildRelated(),
            if (widget.draft.vehicleDescription.isNotEmpty)
              SummaryRow(
                state: PartState.done,
                title: 'Marka / renk',
                value: widget.draft.vehicleDescription,
                action: 'Değiştir',
                semanticAction: 'Marka ve rengi değiştir',
                onPressed: widget.onEditVehicle,
              ),
            if (widget.draft.userNote.isNotEmpty)
              SummaryRow(
                state: PartState.done,
                title: 'Notunuz',
                value: widget.draft.userNote,
                action: 'Değiştir',
                semanticAction: 'Notu değiştir',
                onPressed: widget.onEditNote,
              ),
          ],
        ),
        _buildExtras(),
      ],
    );
  }

  Widget _buildIncident(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final photos = widget.photos;
    final onEditTime = widget.canEditIncident ? widget.onEditTime : null;
    final crop = widget.canEditIncident ? widget.onCropPhoto : null;
    Widget thumbnail(QuickPhoto photo) => _PhotoThumbnail(
          photo: photo,
          onOpen: () => openQuickPhoto(
            context,
            photo.bytes,
            crop: crop == null ? null : (frame) => crop(photo, frame),
          ),
          onRemove: widget.canEditIncident
              ? () => widget.onRemovePhoto(photo)
              : null,
        );
    return AppPanel(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (photos.isNotEmpty) ...[
              thumbnail(photos.first),
              const SizedBox(width: AppSpacing.gap),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.template.label, style: text.titleMedium),
                  Text(
                    photos.isEmpty
                        ? 'Fotoğraf eklenmedi'
                        : '${photos.length} fotoğraf',
                    style: text.bodyMedium,
                  ),
                ],
              ),
            ),
          ],
        ),
        PartHeader(
          _observedAtText,
          action: 'Değiştir',
          semanticAction: 'Zamanı değiştir',
          onPressed: onEditTime,
        ),
        if (photos.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [for (final photo in photos.skip(1)) thumbnail(photo)],
            ),
          ),
        if (photos.isEmpty && widget.template.requiresPlate)
          const Text(
            'Hatalı park şikayetinde fotoğraf işlem yapılmasını kolaylaştırır.',
          ),
        if (widget.canEditIncident)
          TextButton.icon(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.only(right: 16),
            ),
            onPressed: widget.onAddPhoto,
            icon: const Icon(Icons.add_a_photo_outlined),
            label: const Text('Fotoğraf ekle'),
          ),
      ],
    );
  }

  Widget _buildTopic() {
    final template = widget.template;
    final options = template.subOptions;
    final isChosen = widget.subOptionChosen;
    final chosen = template.resolveSubOption(widget.draft.selectedSubOptionId);
    return SummaryRow(
      state: isChosen ? PartState.done : PartState.attention,
      notice: isChosen
          ? null
          : _triedToSend
              ? (NoticeTone.error, 'Devam etmek için sorunun hangisi olduğunu seçin.')
              : (NoticeTone.attention, 'Hangisi? Birini seçin'),
      title: 'Konu',
      value: template.label,
      detail: template.mainGroup?.title,
      action: 'Değiştir',
      semanticAction: 'Konuyu değiştir',
      onPressed: widget.canEditIncident ? widget.onEditTopic : null,
      children: [
        if (options.length > 1 && isChosen)
          MoreButton(
            isOpen: _showsDetails,
            open: chosen!.label,
            close: 'Hangisi?',
            onPressed: () => setState(() => _showsDetails = !_showsDetails),
          ),
        if (!isChosen || options.length > 1 && _showsDetails)
          Wrap(
            key: isChosen ? null : _answers,
            spacing: 8,
            children: [
              for (final option in options)
                ChoiceChip(
                  // A chip cuts its label after one line by default.
                  label: Text(
                    option.label,
                    softWrap: true,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                  ),
                  selected: isChosen && option.id == chosen!.id,
                  onSelected: (_) {
                    setState(() => _showsDetails = false);
                    widget.onSelectSubOption(option.id);
                  },
                ),
            ],
          ),
        if (isChosen && chosen!.safetyAlert.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.gap),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.controlRadius),
              child: NoticeBar(
                tone: NoticeTone.error,
                icon: Icons.warning_amber_rounded,
                text: chosen.safetyAlert,
              ),
            ),
          ),
      ],
    );
  }

  List<Widget> _buildPlates() {
    final plates = widget.draft.plateCandidates;
    if (plates.isEmpty) {
      return [
        SummaryRow(
          state: widget.isReadingPlates ? PartState.busy : PartState.add,
          title: 'Plaka',
          detail:
              widget.isReadingPlates ? 'Plaka aranıyor…' : 'Plaka eklenmedi',
          action: 'Plaka ekle',
          semanticAction: 'Plaka ekle',
          onPressed: widget.onAddPlate,
        ),
      ];
    }
    final firstOpen = widget.draft.unverifiedPlates.firstOrNull;
    return [
      for (final (index, plate) in plates.indexed)
        SummaryRow(
          key: plate == firstOpen ? _platePart : null,
          state: plate.isVerified ? PartState.done : PartState.attention,
          title: index == 0 ? 'Plaka' : '${index + 1}. plaka',
          value: plate.plate,
          detail: plate.isVerified
              ? 'Doğrulandı'
              : 'Siz onaylamadan metne yazılmaz.',
          notice: plate.isVerified
              ? null
              : _triedToSend
                  ? (
                      NoticeTone.error,
                      'Devam etmek için plakanın doğru olup olmadığını seçin.',
                    )
                  : (NoticeTone.attention, 'Plakayı kontrol edin'),
          action: plate.isVerified ? 'Değiştir' : null,
          semanticAction: 'Plakayı değiştir',
          onPressed: () => widget.onEditPlate(plate),
          children: [
            if (!plate.isVerified)
              PlateAnswers(
                key: plate == firstOpen && _nextPart == _platePart
                    ? _answers
                    : null,
                onCorrect: () => widget.onConfirmPlate(plate),
                onEdit: () => widget.onEditPlate(plate),
                onUnknown: () => widget.onRemovePlate(plate),
              ),
          ],
        ),
    ];
  }

  /// Optional parts stay behind one button until they are wanted.
  Widget _buildExtras() {
    final hasPlate = widget.draft.plateCandidates.isNotEmpty;
    final extras = [
      if (widget.template.requiresPlate && hasPlate)
        ('Başka plaka ekle', widget.onAddPlate),
      if (widget.template.requiresPlate &&
          widget.draft.vehicleDescription.isEmpty)
        ('Marka / renk ekle', widget.onEditVehicle),
      if (widget.draft.userNote.isEmpty) ('Not ekle', widget.onEditNote),
    ];
    if (extras.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MoreButton(
          isOpen: _showsExtras,
          open: 'Ek bilgi ekle',
          close: 'Ek bilgiyi gizle',
          onPressed: () => setState(() => _showsExtras = !_showsExtras),
        ),
        if (_showsExtras)
          Wrap(
            spacing: 8,
            children: [
              for (final (label, onAdd) in extras)
                ActionChip(
                  avatar: const Icon(Icons.add, size: 18),
                  label: Text(label),
                  onPressed: onAdd,
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildRelated() {
    final related = widget.related;
    final cited = widget.draft.referencedRecordIds.length;
    return SummaryRow(
      state: PartState.done,
      title: 'İlgili başvurular',
      value: '${related.length} ilgili kayıt',
      detail: cited == 0
          ? 'Metinde söz edilmiyor.'
          : 'Metinde $cited kayıttan söz ediliyor.',
      children: [
        MoreButton(
          isOpen: _showsRelated,
          open: 'Kayıtları göster',
          close: 'Kayıtları gizle',
          onPressed: () => setState(() => _showsRelated = !_showsRelated),
        ),
        if (_showsRelated)
          for (final match in related)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: widget.draft.referencedRecordIds.contains(match.record.id),
              onChanged: (v) => widget.onCite(match.record.id, v ?? false),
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
    );
  }

  Widget _buildAddress() {
    final address = widget.address;
    Widget row({
      required PartState state,
      String? value,
      String? detail,
      List<Widget> children = const [],
    }) =>
        SummaryRow(
          state: state,
          title: 'Olay konumu',
          value: value,
          detail: detail,
          notice: _addressNotice,
          action: widget.isLocating
              ? 'Elle yaz'
              : (_hasAddress ? 'Değiştir' : 'Adres ekle'),
          semanticAction: 'Adresi değiştir',
          onPressed: widget.canEditIncident ? widget.onEditAddress : null,
          children: [
            if (children.isNotEmpty) const SizedBox(height: AppSpacing.gap),
            ...children,
          ],
        );

    if (widget.isLocating) {
      return row(state: PartState.busy, detail: 'Adres bulunuyor…');
    }

    if (_hasAddress) {
      final place = address!.place;
      final area = [
        if (place.isNotEmpty) address.neighborhood,
        address.district,
        address.city,
        if (address.extraAddress.isNotEmpty) address.extraAddress,
      ].join(', ');
      final origin = switch (address.origin) {
        AddressOrigin.user => 'Adresi siz onayladınız',
        AddressOrigin.previousRecord => 'Önceki kaydınızdan alındı',
        AddressOrigin.found
            when widget.locationPolicy == PhotoLocationPolicy.photo =>
          'Fotoğrafın konumundan bulundu',
        AddressOrigin.found
            when _mustConfirmAddress && widget.photos.isNotEmpty =>
          'Fotoğrafta konum yok. Telefonunuzun şu anki konumu kullanıldı.',
        AddressOrigin.found => 'Telefonunuzun konumundan bulundu',
      };
      return row(
        state: _mustConfirmAddress ? PartState.attention : PartState.done,
        value: place.isEmpty ? address.neighborhood : place,
        detail: [
          area,
          origin,
          if (address.doorNo.isEmpty)
            'Kapı no yok. Birçok kurum zorunlu tutar, biliyorsanız ekleyin.',
        ].join('\n'),
        children: [
          if (_mustConfirmAddress)
            Wrap(
              key: _nextPart == _addressPart ? _answers : null,
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: widget.onConfirmAddress,
                  child: const Text('Adres doğru'),
                ),
                OutlinedButton(
                  onPressed: widget.onEditAddress,
                  child: const Text('Yanlış, düzelt'),
                ),
              ],
            ),
        ],
      );
    }

    if (address?.latitude != null && !widget.addressLookupAllowed) {
      return row(
        state: PartState.attention,
        value: 'Adresi sizin için bulalım mı?',
        detail:
            'Yalnızca koordinatlar telefonunuzun adres servisine (çoğu telefonda Google) ve OpenStreetMap\'e gönderilir. İkisini de Ayarlar\'dan kapatabilirsiniz.',
        children: [
          FilledButton.tonal(
            onPressed: widget.onAllowAddressLookup,
            child: const Text('İzin ver ve adresi bul'),
          ),
        ],
      );
    }

    final tooOld = widget.locationPolicy == PhotoLocationPolicy.none;
    return row(
      state: PartState.attention,
      value: 'Adres bulunamadı',
      detail: tooOld
          ? 'Fotoğraf 6 saatten eski ve içinde konum yok. Adresi yazın.'
          : 'Konum açıksa tekrar deneyin veya adresi yazın.',
      children: [
        if (!tooOld)
          OutlinedButton(
            onPressed: widget.onRetryLocation,
            child: const Text('Tekrar dene'),
          ),
      ],
    );
  }

  Widget _buildDestination() {
    final portals = widget.portals;
    final noneExists =
        _hasAddress && portals.isEmpty && widget.onEditPortals == null;
    return SummaryRow(
      state: portals.isNotEmpty
          ? PartState.done
          : _hasAddress
              ? PartState.attention
              : (widget.isLocating ? PartState.busy : PartState.add),
      title: 'Kurum',
      value: portals.isNotEmpty
          ? (portals.length == 1
              ? portals.first.displayName
              : [
                  for (final (index, portal) in portals.indexed)
                    '${index + 1}. ${portal.displayName}',
                ].join('\n'))
          : (!_hasAddress
              ? null
              : (noneExists
                  ? 'Bu adres için tanımlı kurum yok'
                  : 'Kurum seçilmedi')),
      detail: [
        if (widget.sentPortals.isNotEmpty)
          'Kaydedildi: ${widget.sentPortals.map((p) => p.displayName).join(', ')}',
        if (portals.length > 1)
          '${portals.length} ayrı başvuru, sırayla açılır.',
        if (widget.onMainRoad &&
            portals.any((p) => p.role == PortalRole.metropolitanMunicipality))
          widget.template.isDistrictMatter(widget.draft.selectedSubOptionId)
              ? 'Ana arter: büyükşehir belediyesi de yetkili olabilir'
              : 'Ana arter: büyükşehir belediyesi sorumlu',
        if (!_hasAddress) 'Kurum adresle belirlenecek',
      ].join('\n'),
      action: 'Değiştir',
      semanticAction: 'Kurumu değiştir',
      onPressed: widget.onEditPortals,
      notice: _triedToSend && noneExists
          ? (
              NoticeTone.error,
              'Bu konuyu bu adreste alan kurum yok. Konuyu veya adresi değiştirin.',
            )
          : null,
    );
  }

  Widget _buildTexts(BuildContext context) {
    final isOpen = _showsText || _guidesToText;
    final lengthIssue = _lengthIssues.firstOrNull;
    return SummaryRow(
      state: lengthIssue == null ? PartState.done : PartState.attention,
      title: 'Başvuru metni',
      detail: widget.isOwnText ? 'Sizin metniniz' : 'Otomatik hazırlandı',
      action: 'Değiştir',
      semanticAction: 'Metni değiştir',
      onPressed: _editTexts,
      notice: lengthIssue != null
          ? (NoticeTone.error, lengthIssue.message)
          : _guidesToText
          ? (
              NoticeTone.attention,
              'Metni okuyun, isterseniz değiştirebilirsiniz.',
            )
          : null,
      children: [
        if (isOpen)
          for (final portal in widget.portals) ...[
            const SizedBox(height: 8),
            if (widget.portals.length > 1)
              Text(
                portal.shortName,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            Text(widget.draft.descriptionForPortal(portal.id)),
          ],
        if (_guidesToText)
          Padding(
            key: _answers,
            padding: const EdgeInsets.only(top: AppSpacing.gap),
            child: FilledButton(
              onPressed: () => setState(() {
                _approvedText = _allTexts;
                _leadOn();
              }),
              child: const Text('Metin uygun'),
            ),
          )
        else
          MoreButton(
            isOpen: isOpen,
            open: 'Metni oku',
            close: 'Metni gizle',
            onPressed: () => setState(() => _showsText = !_showsText),
          ),
      ],
    );
  }
}

class _PhotoThumbnail extends StatelessWidget {
  final QuickPhoto photo;
  final VoidCallback onOpen;
  final VoidCallback? onRemove;

  const _PhotoThumbnail({
    required this.photo,
    required this.onOpen,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Padding(
          // The button to remove it must leave the middle free for opening.
          padding: onRemove == null
              ? EdgeInsets.zero
              : const EdgeInsets.only(top: 12, right: 12),
          child: Semantics(
            container: true,
            button: true,
            hint: 'Büyütmek için dokunun',
            child: InkWell(
              onTap: onOpen,
              child: PhotoThumb(bytes: photo.bytes, label: 'Eklenen fotoğraf'),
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
