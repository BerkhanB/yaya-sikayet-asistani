import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../core/platform/platform_capabilities.dart';
import '../../core/validators/turkish_validators.dart';
import '../../data/history/history_matcher.dart';
import '../../data/storage/local_draft_repository.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_record.dart';
import '../../domain/models/complaint_template.dart';
import '../../domain/services/photo_triage.dart';
import '../../domain/services/service_interfaces.dart';
import '../../portals/portal_adapter.dart';
import '../shared/app_widgets.dart';
import '../shared/dialogs.dart';
import '../shared/keyboard.dart';
import '../settings/identity_page.dart';
import '../shared/pick_date_time.dart';
import '../submission/submission_launcher.dart';
import 'photo_crop_page.dart';
import 'quick_address.dart';
import 'quick_address_editor.dart';
import 'quick_capture_factory.dart';
import 'quick_check_view.dart';
import 'quick_draft_builder.dart';
import 'quick_parking_steps.dart';
import 'quick_part_editors.dart';
import 'quick_photo.dart';
import 'quick_plate_editor.dart';
import 'quick_topics.dart';

enum _Stage { topics, parking, check }

/// The one screen for every complaint: topic, for a parked car also its plate
/// and place, then one check screen and the official portal. Photos are read
/// meanwhile and only suggest a topic. An unfinished or reused complaint starts
/// at the check screen, where each part has its own editor.
class QuickComplaintScreen extends StatefulWidget {
  final AppController controller;
  final List<QuickPhoto> photos;

  /// Unfinished complaint to continue.
  final SavedDraftEntry? resume;

  /// Earlier complaint whose topic and place are used again; [photos] are then
  /// its photos, and [lostPhotos] of them could not be found any more.
  final ComplaintRecord? reuse;
  final int lostPhotos;

  /// Topic chosen on the start screen.
  final ComplaintTemplate? topic;

  /// Adds the photos to the unfinished complaint on the start screen instead.
  final VoidCallback? onAddToUnfinished;

  const QuickComplaintScreen({
    super.key,
    required this.controller,
    this.photos = const [],
    this.resume,
    this.reuse,
    this.lostPhotos = 0,
    this.topic,
    this.onAddToUnfinished,
  });

  @override
  State<QuickComplaintScreen> createState() => _QuickComplaintScreenState();
}

class _QuickComplaintScreenState extends State<QuickComplaintScreen> {
  _Stage _stage = _Stage.topics;
  _Stage _stageBeforeCheck = _Stage.topics;
  late final List<QuickPhoto> _photos = [...widget.photos];

  /// Photos already searched for plates, and ones the user added at the end.
  final Set<QuickPhoto> _read = {};
  final Set<QuickPhoto> _addedLater = {};

  /// Photos whose plates have already been offered, or need not be.
  final Set<QuickPhoto> _searched = {};

  /// Working copies from before a crop. They go on leaving, not earlier: a
  /// clean-up would give up access to the other photos of this complaint.
  final List<String> _replaced = [];
  bool _isReading = false;

  /// Plates found may be offered; not in a saved complaint, which has its own.
  bool _offersPlates = true;

  /// Every readable plate with the photo it came from.
  final Map<DetectedPlateBox, QuickPhoto> _boxes = {};
  List<DetectedPlateBox> _prominent = const [];
  DetectedPlateBox? _currentBox;

  /// The user has answered the question about the plate.
  bool _plateAnswered = false;

  /// Confirmed plates, and ones from an earlier complaint waiting for it.
  List<PlateCandidate> _plates = [];
  String _vehicle = '';
  String _note = '';

  final DateTime _openedAt = DateTime.now();
  late DateTime _observedAt = _openedAt;
  bool _observedAtEdited = false;

  /// Last point found, kept to look its address up once that is allowed.
  ResolvedAddress? _location;
  QuickAddress? _address;
  PhotoLocationPolicy _locationPolicy = PhotoLocationPolicy.none;
  bool _isLocating = true;
  int _locationSearch = 0;
  bool _addressConfirmed = false;

  ComplaintTemplate? _template;

  /// Detail of the topic; empty until the user has picked it, since it changes
  /// what the official text says.
  String _subOptionId = '';

  /// Records the user ticked or unticked; the others follow the app's choice.
  final Map<String, bool> _citeChoices = {};

  /// Institutions picked by the user; null uses the topic's own choice.
  List<String>? _portalIds;

  /// Texts the user rewrote, by [QuickDraftBuilder] text key.
  Map<String, String> _editedTexts = {};

  /// Set after one of several institutions was saved for this incident. Its
  /// topic, address, time and photos are fixed from then on.
  String? _incidentId;
  final Set<String> _sentPortalIds = {};

  /// Opened directly at the check screen, so back leaves the complaint.
  bool _startedAtCheck = false;
  late final int _wipeEpoch;

  AppController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _wipeEpoch = _controller.dataWipeEpoch;
    _controller.addListener(_leaveAfterWipe);
    final resume = widget.resume;
    final reuse = widget.reuse;
    if (resume != null) {
      _continue(resume);
    } else if (reuse != null) {
      _reuse(reuse);
    } else {
      if (widget.topic case final topic?) {
        _template = topic;
        _stage = _Stage.check;
      }
      _readPlates();
      _findLocation();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _autosave();
      });
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_leaveAfterWipe);
    _controller.releaseDraftSlot(this);
    super.dispose();
  }

  /// Deleted data must not live on in an open complaint.
  void _leaveAfterWipe() {
    if (!mounted || _controller.dataWipeEpoch == _wipeEpoch) return;
    _controller.removeListener(_leaveAfterWipe);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _startAtCheck(String templateId, String subOptionId) {
    // Saved before a topic was chosen: photos only.
    final template =
        templateId.isEmpty ? null : _controller.templateById(templateId);
    _startedAtCheck = template != null;
    _offersPlates = template == null;
    _stage = template == null ? _Stage.topics : _Stage.check;
    _template = template;
    _subOptionId = subOptionId;
  }

  void _continue(SavedDraftEntry entry) {
    final draft = entry.draft;
    _startAtCheck(draft.templateId, draft.selectedSubOptionId);
    final paths = _photos.map((p) => p.path).toSet();
    _plates = draft.plateCandidates
        .where(
          (c) => c.sourcePhotoPath == null || paths.contains(c.sourcePhotoPath),
        )
        .toList();
    _vehicle = draft.vehicleDescription;
    _note = draft.userNote;
    _observedAt = draft.observedAt;
    // Without an address the photo is asked again, for its time as well.
    _observedAtEdited =
        _startedAtCheck || QuickAddress.ofDraft(draft).isComplete;
    _portalIds = draft.selectedPortals.isEmpty ? null : draft.selectedPortals;
    _editedTexts = {
      if (entry.manualDescriptionEdited && draft.renderedDescription.isNotEmpty)
        QuickDraftBuilder.textOthers: draft.renderedDescription,
      if (entry.manual112Edited)
        QuickDraftBuilder.text112:
            draft.descriptionForPortal(QuickDraftBuilder.text112),
      if (entry.manualShortEdited)
        QuickDraftBuilder.textShort: ?_shortTextOf(draft),
    };
    final template = _template;
    if (template != null) {
      for (final match in _controller.findRelatedHistory(draft, template)) {
        final id = match.record.id;
        _citeChoices[id] = draft.referencedRecordIds.contains(id);
      }
    }
    _useKnownAddress(QuickAddress.ofDraft(draft));
    _readPlates();
    // Photos may have been added to the saved complaint.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _autosave();
    });
  }

  String _textKeyOf(String portalId) =>
      QuickDraftBuilder.textKeyOf(_controller, _template!, portalId);

  /// The text for forms with little room, when such a form is chosen.
  String? _shortTextOf(ComplaintDraft draft) {
    for (final id in draft.selectedPortals) {
      if (_template != null && _textKeyOf(id) == QuickDraftBuilder.textShort) {
        return draft.descriptionForPortal(id);
      }
    }
    return null;
  }

  void _reuse(ComplaintRecord record) {
    _startAtCheck(record.templateId, '');
    // The same incident may go to another institution; the user changes the
    // date when it is a new one.
    _observedAt = record.observedAt;
    _observedAtEdited = true;
    // An earlier car's plate must be confirmed again before it is used.
    _plates = [for (final p in record.plates) PlateCandidate(plate: p)];
    _portalIds = record.submissions.isEmpty
        ? null
        : record.submissions.map((s) => s.portalId).toList();
    _useKnownAddress(QuickAddress.ofRecord(record));
    _readPlates();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _autosave();
      showMessage(context, _reuseMessage());
    });
  }

  String _reuseMessage() {
    final photo = _photos.length > 1 ? 'fotoğrafları' : 'fotoğrafı';
    final taken = _photos.isEmpty
        ? 'Önceki kaydın konusu, adresi ve tarihi alındı. Yeni bir olaysa tarihi değiştirin ve fotoğraf ekleyin.'
        : 'Önceki kaydın konusu, adresi, tarihi ve $photo alındı. Yeni bir olaysa tarihi ve $photo değiştirin.';
    final lost = widget.lostPhotos;
    return lost == 0 ? taken : '$taken $lost eski fotoğraf eklenemedi.';
  }

  void _useKnownAddress(QuickAddress address) {
    final latitude = address.latitude;
    final longitude = address.longitude;
    if (!address.isComplete && latitude == null) {
      _findLocation();
      return;
    }
    _address = address;
    _isLocating = false;
    if (latitude != null && longitude != null) {
      _location = ResolvedAddress(
        latitude: latitude,
        longitude: longitude,
        source: address.source,
      );
    }
    _locationPolicy = address.source == LocationSource.exif
        ? PhotoLocationPolicy.photo
        : PhotoLocationPolicy.currentNeedsConfirmation;
  }

  /// Looks for plates in photos not read yet, while the user goes on. Stops as
  /// soon as the topic is not about a car.
  Future<void> _readPlates() async {
    if (_isReading) return;
    _isReading = true;
    final found = <DetectedPlateBox, QuickPhoto>{};
    final searched = <QuickPhoto>[];
    while (_template?.requiresPlate ?? true) {
      final photo = _photos.where((p) => !_read.contains(p)).firstOrNull;
      if (photo == null) break;
      _read.add(photo);
      searched.add(photo);
      try {
        final boxes = await _controller.detectPlateBoxesFromPath(photo.path);
        for (final box in boxes) {
          found[box] = photo;
        }
      } catch (_) {
        // A photo that cannot be read has no plate to offer.
      }
      if (!mounted) return;
    }
    found.removeWhere((_, photo) => !_photos.contains(photo));
    _isReading = false;
    // Without a photo this runs before the first build.
    if (_read.isEmpty) return;
    setState(() {
      _boxes.addAll(found);
      _prominent = PhotoTriage.prominentPlates(_boxes.keys);
      _offerPlate();
      if (_template?.requiresPlate ?? false) _offerAddedPlates(found);
      _searched.addAll(searched);
    });
    _autosave();
  }

  /// The largest plate waits for the user's yes, unless one was chosen already.
  void _offerPlate() {
    if (_offersPlates &&
        _plates.isEmpty &&
        !_plateAnswered &&
        _prominent.isNotEmpty) {
      _selectBox(_currentBox ?? _prominent.first);
    }
  }

  /// Every other car in a photo added at the end is offered as well.
  void _offerAddedPlates(Map<DetectedPlateBox, QuickPhoto> found) {
    final known = _plates.map((p) => p.canonical).toSet();
    _plates = [
      ..._plates,
      for (final box in PhotoTriage.prominentPlates(found.keys))
        if (_addedLater.contains(found[box]) &&
            known.add(TurkishValidators.canonicalPlate(box.plate)))
          PlateCandidate(
            plate: box.plate,
            sourcePhotoPath: found[box]!.path,
            isVerified: false,
          ),
    ];
  }

  void _selectBox(DetectedPlateBox box) {
    _currentBox = box;
    _plates = [
      PlateCandidate(
        plate: box.plate,
        sourcePhotoPath: _boxes[box]?.path,
        // Only the user's own yes makes a plate count.
        isVerified: false,
      ),
    ];
    _plateAnswered = false;
  }

  Future<void> _findLocation() async {
    final search = ++_locationSearch;
    if (!_isLocating) setState(() => _isLocating = true);
    final photos = [..._photos];
    ResolvedAddress? photoAddress;
    DateTime? takenAt;
    for (final photo in photos) {
      try {
        final exif = await _controller.analyzePhotoExif(photo.bytes);
        photoAddress ??= exif.address;
        takenAt ??= exif.takenAt;
      } catch (_) {
        // A photo without readable metadata is handled like an undated photo.
      }
    }
    if (!mounted || search != _locationSearch) return;
    if (!_observedAtEdited) {
      setState(() => _observedAt = takenAt ?? _openedAt);
    }
    final policy = PhotoTriage.locationPolicy(
      hasPhoto: photos.isNotEmpty,
      hasPhotoLocation: photoAddress != null,
      fromInAppCamera: photos.every((p) => p.fromInAppCamera),
      takenAt: takenAt,
      now: DateTime.now(),
    );
    var location = photoAddress;
    if (location == null && policy != PhotoLocationPolicy.none) {
      try {
        location = await _controller.detectCurrentGpsLocation();
      } catch (_) {
        // Shown as "Adres bulunamadı" with a retry button.
      }
    }
    if (!mounted || search != _locationSearch) return;
    await _change(() {
      _location = location;
      _address = location == null ? null : _addressOf(location);
      _addressConfirmed = false;
      _locationPolicy = policy;
      _isLocating = false;
    });
  }

  Future<void> _retryLocation() async {
    await _findLocation();
    if (!mounted || _isLocating || _location != null) return;
    showMessage(
      context,
      'Konum alınamadı. Telefonun konumunu ve uygulamanın konum iznini kontrol edin.',
    );
  }

  QuickAddress _addressOf(ResolvedAddress found) => QuickAddress.found(
        found,
        neighborhoodsOf: _controller.neighborhoodsForDistrict,
      );

  Future<void> _allowAddressLookup() async {
    final point = _location;
    if (point == null) return;
    setState(() => _isLocating = true);
    try {
      await _controller.saveProfile(
        _controller.profile.copyWith(allowExternalGeocoding: true),
      );
      final resolved = await _controller.resolveAddressOf(point);
      if (!mounted) return;
      await _change(() {
        _location = resolved ?? point;
        _address = _addressOf(_location!);
      });
    } catch (e) {
      if (mounted) showMessage(context, 'Adres bulunamadı: $e');
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
    _autosave();
  }

  void _chooseTemplate(
    ComplaintTemplate template, {
    String? subOptionId,
    String? note,
  }) {
    _change(() {
      if (_stage != _Stage.check) _stageBeforeCheck = _stage;
      _template = template;
      _subOptionId = subOptionId ?? '';
      if (note != null) _note = note;
      _portalIds = null;
      if (template.requiresPlate) {
        _offersPlates = true;
        _offerPlate();
      }
      _stage = _Stage.check;
    });
    // Photos may not have been read for a topic without a car.
    if (template.requiresPlate) _readPlates();
  }

  /// "Hatalı park": the car, its plate and its place.
  void _startParking() {
    setState(() {
      _template = null;
      _offersPlates = true;
      _offerPlate();
      _stage = _Stage.parking;
    });
    _readPlates();
  }

  Future<TopicChoice?> _pickTopic({
    String? openGroupId,
    bool isEdit = false,
    bool search = false,
  }) =>
      _open<TopicChoice>(
        TopicPickerPage(
          templates: _controller.templates,
          mostUsed: _controller.mostUsedTemplates(),
          suggest: _controller.suggestTemplates,
          photo: _photos.firstOrNull,
          selectedId: isEdit ? _template?.id : null,
          openGroupId: openGroupId ??
              (isEdit ? _template?.mainGroup?.id : null),
          canAddNote: !isEdit,
          startsWithSearch: search,
        ),
      );

  Map<String, String> _generatedTexts() {
    final draft = _buildDraft(withEditedTexts: false);
    if (draft == null) return const {};
    return {
      QuickDraftBuilder.text112:
          draft.descriptionForPortal(QuickDraftBuilder.text112),
      QuickDraftBuilder.textShort: _shortTextOf(draft) ?? '',
      QuickDraftBuilder.textOthers: draft.renderedDescription,
    };
  }

  /// Applies a change to one part. When the user rewrote the text and the
  /// change makes it out of date, the user decides what happens to it.
  Future<void> _change(VoidCallback update) async {
    final before = _generatedTexts();
    setState(update);
    _autosave();
    if (_editedTexts.isEmpty) return;
    final after = _generatedTexts();
    if (_editedTexts.keys.every((key) => before[key] == after[key])) return;
    final renew = await askYesNo(
      context,
      title: 'Metin de yenilensin mi?',
      message:
          'Metni siz değiştirmiştiniz. Yenilerseniz yazdıklarınız silinir ve metin son değişikliğe göre yazılır.',
      yes: 'Metni yenile',
      no: 'Benim metnim kalsın',
      mustAnswer: true,
    );
    if (renew != true || !mounted) return;
    setState(() => _editedTexts = {});
    _autosave();
  }

  Future<T?> _open<T>(Widget page) => Navigator.of(context)
      .push<T>(MaterialPageRoute(builder: (_) => page));

  Future<void> _editTopic() async {
    final picked = (await _pickTopic(isEdit: true))?.topic;
    if (!mounted || picked == null || picked.id == _template!.id) return;
    _chooseTemplate(picked);
  }

  Future<void> _editAddress() async {
    final before = _address;
    final edited = await _open<QuickAddress>(
      QuickAddressEditor(
        controller: _controller,
        initial: before,
        coordinatesAreUncertain:
            before?.origin == AddressOrigin.previousRecord ||
                (_locationPolicy != PhotoLocationPolicy.photo &&
                    _locationPolicy != PhotoLocationPolicy.current),
      ),
    );
    if (!mounted || edited == null) return;
    // A search still running must not replace what the user wrote.
    _locationSearch++;
    final wasOnMainRoad = _isOnMainRoad;
    await _change(() {
      _address = edited;
      _isLocating = false;
      if (edited.city != before?.city ||
          edited.district != before?.district ||
          _isOnMainRoad != wasOnMainRoad) {
        _portalIds = null;
      }
    });
  }

  List<PortalAdapter> _availablePortals() {
    final address = _address;
    final template = _template;
    if (template == null || address == null || !address.isComplete) {
      return const [];
    }
    return _controller.portalRegistry
        .availablePortalsFor(
          template: template,
          city: address.city,
          district: address.district,
        )
        .where((p) => !_sentPortalIds.contains(p.id))
        .toList();
  }

  bool get _isOnMainRoad =>
      _address?.isOnMainRoad(_controller.addressDirectory) ?? false;

  Future<void> _editPortals(ComplaintDraft draft) async {
    final picked = await _open<List<String>>(
      QuickPortalPicker(
        available: _availablePortals(),
        selectedIds: draft.selectedPortals,
        recommendedIds: _controller.portalRegistry.resolveDefaultPortalIds(
          template: _template!,
          city: draft.city,
          district: draft.district,
          onMainRoad: _isOnMainRoad,
          subOptionId: _subOptionId,
        ),
        onMainRoad: _isOnMainRoad,
        isParking: _template!.isParkingTemplate,
        authorityNote: _template!.authorityNote,
      ),
    );
    if (!mounted || picked == null) return;
    await _change(() => _portalIds = picked);
  }

  /// True when the user saved the text.
  Future<bool> _editTexts(
    ComplaintDraft draft,
    List<PortalAdapter> portals,
  ) async {
    final generated = _buildDraft(withEditedTexts: false)!;
    final groups = <String, List<PortalAdapter>>{};
    for (final portal in portals) {
      groups.putIfAbsent(_textKeyOf(portal.id), () => []).add(portal);
    }
    final edited = await _open<Map<String, String>>(
      QuickTextEditor(
        parts: [
          for (final MapEntry(:key, value: users) in groups.entries)
            QuickTextPart(
              key: key,
              label: users.map((p) => p.shortName).join(', '),
              current: draft.descriptionForPortal(users.first.id),
              generated: generated.descriptionForPortal(users.first.id),
              minLength:
                  users.map((p) => p.minDescriptionLength).reduce(math.max),
              maxLength:
                  users.map((p) => p.maxDescriptionLength).reduce(math.min),
            ),
        ],
      ),
    );
    if (!mounted || edited == null) return false;
    setState(() {
      _editedTexts = {
        for (final MapEntry(:key, :value) in _editedTexts.entries)
          if (!groups.containsKey(key)) key: value,
        ...edited,
      };
    });
    _autosave();
    return true;
  }

  Future<void> _editTime() async {
    final picked = await pickIncidentDateTime(context, _observedAt);
    if (!mounted || picked == null) return;
    await _change(() {
      _observedAt = picked;
      _observedAtEdited = true;
    });
  }

  Future<void> _addPhoto() async {
    final QuickPhoto? photo;
    try {
      photo = await captureQuickPhoto(context);
    } catch (_) {
      if (mounted) showMessage(context, 'Fotoğraf alınamadı. Lütfen tekrar deneyin.');
      return;
    }
    if (!mounted || photo == null) return;
    final added = photo;
    if (_photos.any((p) => p.path == added.path)) {
      showMessage(context, 'Bu fotoğraf zaten ekli.');
      return;
    }
    setState(() {
      _photos.add(added);
      _addedLater.add(added);
    });
    _autosave();
    // The first photo may know better than the phone where this happened.
    final address = _address;
    if (address == null ||
        (_photos.length == 1 && address.origin == AddressOrigin.found)) {
      _findLocation();
    }
    await _readPlates();
  }

  Future<void> _removePhoto(QuickPhoto photo) async {
    await _change(() {
      _photos.remove(photo);
      _boxes.removeWhere((_, source) => source == photo);
      _prominent = PhotoTriage.prominentPlates(_boxes.keys);
      if (!_boxes.containsKey(_currentBox)) _currentBox = null;
      _plates = _plates.where((p) => p.sourcePhotoPath != photo.path).toList();
    });
    // The address may have come from the removed photo.
    if (!mounted) return;
    if (_address == null || _address!.origin == AddressOrigin.found) {
      _findLocation();
    }
  }

  /// Puts the cropped photo where [photo] was. Its plates stay as they are;
  /// address and time do not change.
  Future<void> _cropPhoto(QuickPhoto photo, CropFrame frame) async {
    final cropped = await cropQuickPhoto(photo, frame);
    final index = _photos.indexOf(photo);
    if (!mounted || index < 0) {
      await _controller.discardWorkingPhotos([cropped.path]);
      return;
    }
    _replaced.add(photo.path);
    setState(() {
      _photos[index] = cropped;
      // Plates not offered yet are offered for the new photo instead.
      if (_addedLater.remove(photo) && !_searched.contains(photo)) {
        _addedLater.add(cropped);
      }
      _boxes.removeWhere((_, source) => source == photo);
      _prominent = PhotoTriage.prominentPlates(_boxes.keys);
      if (!_boxes.containsKey(_currentBox)) _currentBox = null;
      _plates = [
        for (final p in _plates)
          p.sourcePhotoPath == photo.path
              ? p.copyWith(sourcePhotoPath: cropped.path)
              : p,
      ];
    });
    _autosave();
    // Not waited for: reading may take longer than the user wants to look.
    unawaited(_readPlates());
  }

  /// Corrects [current], or adds one more plate when it is null.
  Future<void> _editPlate([PlateCandidate? current]) async {
    final photo =
        _photos.where((p) => p.path == current?.sourcePhotoPath).firstOrNull ??
            _boxes.values.firstOrNull ??
            _photos.firstOrNull;
    final used =
        _plates.where((p) => p != current).map((p) => p.canonical).toSet();
    final answer = await _open<PlateAnswer>(
      QuickPlateEditor(
        current: current?.plate,
        photo: photo,
        readPlates: [
          for (final box in _prominent)
            if (_boxes[box] == photo &&
                !used.contains(TurkishValidators.canonicalPlate(box.plate)))
              box,
        ],
      ),
    );
    if (!mounted || answer == null) return;
    final plate = answer.plate;
    final added = plate == null
        ? null
        : PlateCandidate(
            plate: plate,
            sourcePhotoPath: photo?.path,
            isVerified: true,
          );
    await _change(() {
      final next = _plates
          .where((p) => p != current && p.canonical != added?.canonical)
          .toList();
      final position = current == null ? -1 : _plates.indexOf(current);
      if (added != null) {
        next.insert(position < 0 ? next.length : math.min(position, next.length), added);
      }
      _plates = next;
      _plateAnswered = true;
    });
  }

  Future<void> _editLine({
    required String title,
    required String hint,
    required String initial,
    required ValueChanged<String> onSaved,
  }) async {
    final text = await _open<String>(
      QuickLineEditor(title: title, hint: hint, initial: initial),
    );
    if (!mounted || text == null) return;
    await _change(() => onSaved(text));
  }

  /// The reused complaint itself, as long as its date stays: it does not show
  /// that the problem went on.
  bool _isSameIncident(ComplaintRecord record) =>
      record.id == widget.reuse?.id && record.observedAt == _observedAt;

  /// [cite] mentions every related record, or none; by default the chosen ones.
  ComplaintDraft? _buildDraft({bool? cite, bool withEditedTexts = true}) {
    final template = _template;
    if (template == null) return null;
    return QuickDraftBuilder.build(
      controller: _controller,
      template: template,
      subOptionId: _subOptionId,
      photoPaths: _photos.map((p) => p.path).toList(),
      observedAt: _observedAt,
      plates: _plates,
      vehicleDescription: _vehicle,
      userNote: _note,
      address: _address,
      cites: (match) =>
          cite ??
          _citeChoices[match.record.id] ??
          (match.isSameProblem && !_isSameIncident(match.record)),
      portalIds: _portalIds,
      editedTexts: withEditedTexts ? _editedTexts : const {},
    );
  }

  /// Photos of a complaint whose topic is not chosen yet.
  ComplaintDraft? _photosOnly() {
    if (_photos.isEmpty) return null;
    final place = _address ?? const QuickAddress();
    return ComplaintDraft(
      templateId: '',
      selectedPortals: const [],
      photoPaths: _photos.map((p) => p.path).toList(),
      latitude: place.latitude,
      longitude: place.longitude,
      locationSource: place.source,
      city: place.city,
      district: place.district,
      neighborhood: place.neighborhood,
      street: place.street,
      doorNo: place.doorNo,
      observedAt: _observedAt,
    );
  }

  SavedDraftEntry? _entry() {
    final draft = _buildDraft() ?? _photosOnly();
    if (draft == null) return null;
    return SavedDraftEntry(
      draft: draft,
      savedAt: DateTime.now(),
      manualDescriptionEdited:
          _editedTexts.containsKey(QuickDraftBuilder.textOthers),
      manual112Edited: _editedTexts.containsKey(QuickDraftBuilder.text112),
      manualShortEdited: _editedTexts.containsKey(QuickDraftBuilder.textShort),
    );
  }

  /// Protects the prepared complaint if Android closes the app while the
  /// official site is open.
  void _autosave() {
    final entry = _entry();
    if (entry == null || !_controller.claimDraftSlot(this)) return;
    _controller.autosaveDraft(
      entry.draft,
      manualDescriptionEdited: entry.manualDescriptionEdited,
      manual112Edited: entry.manual112Edited,
      manualShortEdited: entry.manualShortEdited,
    );
  }

  /// Leaves for good. A kept complaint waits on the start screen.
  void _leave({SavedDraftEntry? keep}) {
    if (_controller.claimDraftSlot(this)) {
      if (keep != null) {
        _controller.keepDraftForLater(keep);
      } else {
        _controller.clearSavedDraft();
      }
      _controller.releaseDraftSlot(this);
    }
    final unneeded = [
      if (keep == null)
        for (final p in _photos) p.path,
      ..._replaced,
    ];
    if (unneeded.isNotEmpty) _controller.discardWorkingPhotos(unneeded);
    Navigator.of(context).pop();
  }

  Future<void> _askBeforeLeaving() async {
    final entry = _entry();
    final hasWork = entry != null &&
        entry.draft.hasMeaningfulWork(
          defaultNeighborhood: _controller.profile.defaultNeighborhood,
          defaultStreet: _controller.profile.defaultStreet,
        );
    if (!hasWork) return _leave();
    final canKeep = _controller.claimDraftSlot(this);
    if (!canKeep) {
      final delete = await askYesNo(
        context,
        title: 'Bu şikayet silinsin mi?',
        message:
            'Ana sayfada yarım kalan başka bir şikayet var. Aynı anda yalnızca biri saklanabilir.',
        yes: 'Sil',
        no: 'Vazgeç',
      );
      if (delete == true && mounted) _leave();
      return;
    }
    final keep = await askYesNo(
      context,
      title: 'Şikayet saklansın mı?',
      message: 'Saklarsanız ana sayfadan devam edebilirsiniz.',
      yes: 'Sakla',
      no: 'Sil',
    );
    if (keep == null || !mounted) return;
    _leave(keep: keep ? entry : null);
  }

  Future<void> _submit(ComplaintDraft draft) async {
    final portals = draft.selectedPortals
        .map(_controller.portalRegistry.byId)
        .whereType<PortalAdapter>()
        .toList();
    final result = await launchPortalSubmission(
      context: context,
      controller: _controller,
      template: _template!,
      draft: draft,
      portals: portals,
      existingIncidentId: _incidentId,
    );
    if (!mounted || result == null) return;
    if (result.allCompleted) {
      _leave();
      return;
    }
    if (result.completedPortalIds.isNotEmpty) {
      setState(() {
        _incidentId = result.incidentId;
        _portalIds = result.remainingPortalIds;
        _sentPortalIds.addAll(result.completedPortalIds);
      });
      _autosave();
    }
  }

  Future<void> _back() async {
    if (_incidentId != null) {
      final leave = await askYesNo(
        context,
        title: 'Kalan kurumlara göndermeden çıkılsın mı?',
        message: 'Gönderdiğiniz başvuru Geçmiş\'te kayıtlı kalır.',
        yes: 'Çık',
        no: 'Kal',
      );
      if (leave == true && mounted) _leave();
      return;
    }
    if (_stage == _Stage.check && !_startedAtCheck) {
      setState(() => _stage = _stageBeforeCheck);
      return;
    }
    if (_stage == _Stage.parking) {
      setState(() => _stage = _Stage.topics);
      return;
    }
    await _askBeforeLeaving();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: StillWhenCovered(
        child: MessagePlace(
          hasButton: _stage == _Stage.check,
          child: Scaffold(
          appBar: AppBar(
            leading: BackButton(onPressed: _back),
            title: Text(
              switch (_stage) {
                _Stage.topics => 'Yeni şikayet',
                _Stage.parking => 'Hatalı park',
                _Stage.check => 'Başvuruyu kontrol edin',
              },
            ),
          ),
          body: SafeArea(
            top: false,
            child: switch (_stage) {
              _Stage.topics => _buildTopics(),
              _Stage.parking => _buildParking(),
              _Stage.check => _buildCheck(),
            },
          ),
        ),
        ),
      ),
    );
  }

  Widget? _buildAddToUnfinished() {
    final add = widget.onAddToUnfinished;
    if (add == null || _controller.pendingRecoveredDraft == null) return null;
    return TextButton(
      onPressed: () {
        Navigator.of(context).pop();
        add();
      },
      child: const Text('Yarım kalan şikayete ekle'),
    );
  }

  Widget _buildParking() {
    final box = _currentBox;
    final photo = _boxes[box] ?? _photos.firstOrNull;
    final plate = _plates.firstOrNull;
    return ParkingStep(
      photo: photo,
      cars: [
        for (final car in _prominent)
          if (_boxes[car] == photo) car,
      ],
      selected: box,
      onSelect: (car) => setState(() => _selectBox(car)),
      isReading: _isReading,
      plate: plate,
      isPlateSkipped: _plateAnswered,
      onPlateCorrect: () => _confirmPlate(plate!),
      onEditPlate: () => _editPlate(plate),
      onPlateUnknown: () => _skipPlate(plate!),
      otherPlaces: ParkingPlace.othersIn(_controller.templates),
      onPlace: (place) {
        final template = _controller.templateById(place.templateId);
        if (template != null) {
          _chooseTemplate(template, subOptionId: place.subOptionId);
        }
      },
    );
  }

  void _confirmPlate(PlateCandidate plate) => _change(() {
        _plates = [
          for (final p in _plates)
            p == plate ? p.copyWith(isVerified: true) : p,
        ];
        _plateAnswered = true;
      });

  void _skipPlate(PlateCandidate plate) => _change(() {
        _plates = _plates.where((p) => p != plate).toList();
        _plateAnswered = true;
      });

  Widget _buildTopics() {
    final photo = _photos.firstOrNull;
    final extra = _buildAddToUnfinished();
    if (photo == null) {
      return AppPageBody(
        children: [
          const PageQuestion('Neyi bildirmek istiyorsunuz?'),
          TopicBrowser(
            templates: _controller.templates,
            mostUsed: _controller.mostUsedTemplates(),
            suggest: _controller.suggestTemplates,
            onChoose: _useChoice,
          ),
        ],
      );
    }
    return PhotoTopicStep(
      photo: photo,
      suggestsParking: _prominent.isNotEmpty,
      isReading: _isReading,
      mostUsed: _controller.mostUsedTemplates(
        limit: 3,
        exceptGroupId: kParkingGroupId,
      ),
      onTopic: _chooseTemplate,
      onParking: _startParking,
      onBrowse: ({groupId, search = false}) async {
        final choice =
            await _pickTopic(openGroupId: groupId, search: search);
        if (mounted && choice != null) _useChoice(choice);
      },
      extra: extra,
    );
  }

  void _useChoice(TopicChoice choice) =>
      _chooseTemplate(choice.topic, note: choice.note);

  Widget _buildCheck() {
    final draft = _buildDraft()!;
    // The official text of some institutions (112) has no citation sentence;
    // offer the choice only where it changes what is sent.
    final cited = _buildDraft(cite: true)!;
    final plain = _buildDraft(cite: false)!;
    final citationMatters = draft.selectedPortals.any(
      (id) => cited.descriptionForPortal(id) != plain.descriptionForPortal(id),
    );
    final related = citationMatters
        ? _controller.findRelatedHistory(draft, _template!)
        : const <PriorComplaintMatch>[];
    final portals = draft.selectedPortals
        .map(_controller.portalRegistry.byId)
        .whereType<PortalAdapter>()
        .toList();

    final available = _availablePortals();
    final canEditIncident = _incidentId == null;

    return QuickCheckView(
      draft: draft,
      template: _template!,
      portals: portals,
      photos: _photos,
      isReadingPlates: _isReading,
      subOptionChosen:
          _template!.subOptions.length < 2 ||
              _template!.subOptions.any((o) => o.id == _subOptionId),
      sentPortals: _sentPortalIds
          .map(_controller.portalRegistry.byId)
          .whereType<PortalAdapter>()
          .toList(),
      missingProfile: _controller.profile
          .missingFieldsFor(
            portals: portals,
            draft: draft,
            isWeb: PlatformCapabilities.isWeb,
          )
          .where((field) => field != 'Olay Mahallesi')
          // The institution in brackets does not matter here.
          .map((field) => field.split(' (').first.replaceFirst('Geçerli ', ''))
          .toSet()
          .toList(),
      onEditProfile: () async {
        await _open<void>(IdentityPage(controller: _controller));
        if (mounted) setState(() {});
      },
      isOwnText: _editedTexts.isNotEmpty,
      isLocating: _isLocating,
      addressLookupAllowed: _controller.profile.allowExternalGeocoding,
      locationPolicy: _locationPolicy,
      address: _address,
      addressConfirmed: _addressConfirmed,
      onMainRoad: _isOnMainRoad,
      related: related,
      opensAutofill: PlatformCapabilities.supportsWebViewAutofill,
      canEditIncident: canEditIncident,
      onEditPlate: _editPlate,
      onAddPlate: _editPlate,
      onConfirmPlate: _confirmPlate,
      onRemovePlate: _skipPlate,
      onEditVehicle: () => _editLine(
        title: 'Araç marka / renk',
        hint: 'Örn: Beyaz Renault Megane',
        initial: _vehicle,
        onSaved: (text) => _vehicle = text,
      ),
      onEditNote: () => _editLine(
        title: 'Notunuz',
        hint: 'Şikayet metnine eklenir',
        initial: _note,
        onSaved: (text) => _note = text,
      ),
      onEditTime: _editTime,
      onAddPhoto: _addPhoto,
      onRemovePhoto: _removePhoto,
      onCropPhoto: canCropPhotos && !PlatformCapabilities.isWeb
          ? _cropPhoto
          : null,
      onEditTopic: _editTopic,
      onEditAddress: _editAddress,
      onEditPortals: available.isEmpty ? null : () => _editPortals(draft),
      onEditTexts: () => _editTexts(draft, portals),
      onSelectSubOption: (id) => _change(() {
        _subOptionId = id;
      }),
      onAllowAddressLookup: _allowAddressLookup,
      onRetryLocation: _retryLocation,
      onConfirmAddress: () => setState(() => _addressConfirmed = true),
      onCite: (recordId, cite) => _change(
        () => _citeChoices[recordId] = cite,
      ),
      onSubmit: () => _submit(draft),
    );
  }
}
