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
import '../composer/ask_plate.dart';
import '../composer/pick_date_time.dart';
import '../composer/plate_verification_dialog.dart';
import '../submission/submission_launcher.dart';
import 'plate_photo_view.dart';
import 'quick_address.dart';
import 'quick_address_editor.dart';
import 'quick_capture_factory.dart';
import 'quick_check_view.dart';
import 'quick_draft_builder.dart';
import 'quick_part_editors.dart';
import 'quick_photo.dart';

enum _Stage { analyzing, parkingQuestion, parkingObstacle, topics, check }

/// The one screen for every complaint: photo -> "is this bad parking?" or topic
/// -> one check screen -> official portal. Without a photo it starts at the
/// topic; an unfinished or reused complaint starts at the check screen, where
/// each part has its own editor.
class QuickComplaintScreen extends StatefulWidget {
  final AppController controller;
  final List<QuickPhoto> photos;

  /// Unfinished complaint to continue.
  final SavedDraftEntry? resume;

  /// Earlier complaint whose topic and place are used again.
  final ComplaintRecord? reuse;

  /// Adds the photos to the unfinished complaint on the start screen instead.
  final VoidCallback? onAddToUnfinished;

  const QuickComplaintScreen({
    super.key,
    required this.controller,
    this.photos = const [],
    this.resume,
    this.reuse,
    this.onAddToUnfinished,
  });

  @override
  State<QuickComplaintScreen> createState() => _QuickComplaintScreenState();
}

class _QuickComplaintScreenState extends State<QuickComplaintScreen> {
  _Stage _stage = _Stage.analyzing;
  _Stage _stageBeforeCheck = _Stage.topics;
  bool _showAllTopics = false;
  late final List<QuickPhoto> _photos = [...widget.photos];

  /// Every readable plate with the photo it came from.
  final Map<DetectedPlateBox, QuickPhoto> _boxes = {};
  List<DetectedPlateBox> _prominent = const [];
  DetectedPlateBox? _currentBox;

  /// Confirmed plates, and ones from an earlier complaint waiting for it.
  List<PlateCandidate> _plates = [];
  String _vehicle = '';
  String _note = '';
  List<ComplaintTemplate> _suggested = const [];
  int _suggestion = 0;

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
  String _subOptionId = '';
  final Set<String> _uncited = {};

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
      if (_photos.isEmpty) _stage = _Stage.topics;
      _askAboutPhotos();
      _findLocation();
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
    final template = _controller.templateById(templateId);
    _startedAtCheck = template != null;
    _stage = template == null ? _Stage.topics : _Stage.check;
    _template = template;
    _subOptionId = template?.resolveSubOption(subOptionId)?.id ?? '';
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
    _observedAtEdited = true;
    _portalIds = draft.selectedPortals.isEmpty ? null : draft.selectedPortals;
    _editedTexts = {
      if (entry.manualDescriptionEdited && draft.renderedDescription.isNotEmpty)
        QuickDraftBuilder.textOthers: draft.renderedDescription,
      if (entry.manual112Edited)
        QuickDraftBuilder.text112:
            draft.descriptionForPortal(QuickDraftBuilder.text112),
    };
    final template = _template;
    if (template != null) {
      _uncited.addAll(
        _controller
            .findRelatedHistory(draft, template)
            .map((m) => m.record.id)
            .where((id) => !draft.referencedRecordIds.contains(id)),
      );
    }
    _useKnownAddress(QuickAddress.ofDraft(draft));
    _collectPlateBoxes();
    // Photos may have been added to the saved complaint.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _autosave();
    });
  }

  void _reuse(ComplaintRecord record) {
    _startAtCheck(record.templateId, '');
    // An earlier car's plate must be confirmed again before it is used.
    _plates = [for (final p in record.plates) PlateCandidate(plate: p)];
    _portalIds = record.submissions.isEmpty
        ? null
        : record.submissions.map((s) => s.portalId).toList();
    _useKnownAddress(QuickAddress.ofRecord(record));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _autosave();
      _showMessage(
        'Önceki kaydın konusu ve adresi alındı. Yeni olay için güncel fotoğraf ekleyin.',
      );
    });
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

  Future<void> _collectPlateBoxes() async {
    for (final photo in [..._photos]) {
      final boxes = await _controller.detectPlateBoxesFromPath(photo.path);
      for (final box in boxes) {
        _boxes[box] = photo;
      }
    }
    if (mounted) {
      setState(() => _prominent = PhotoTriage.prominentPlates(_boxes.keys));
    }
  }

  Future<void> _askAboutPhotos() async {
    if (_photos.isEmpty) return;
    await _collectPlateBoxes();
    if (!mounted) return;
    setState(() {
      if (_prominent.isEmpty) {
        _stage = _Stage.topics;
      } else {
        _selectBox(_prominent.first);
        _stage = _Stage.parkingQuestion;
      }
    });
  }

  void _selectBox(DetectedPlateBox box) {
    _currentBox = box;
    _plates = [
      PlateCandidate(
        plate: box.plate,
        sourcePhotoPath: _boxes[box]?.path,
        isVerified: true,
      ),
    ];
  }

  Future<void> _suggestTopics(String text) async {
    _note = text.trim();
    final request = ++_suggestion;
    final matches = await _controller.suggestTemplates(text);
    if (!mounted || request != _suggestion) return;
    setState(() {
      _suggested = [
        for (final m in matches)
          if (m.score >= 1.4) m.template,
      ].take(3).toList();
    });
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
      _address = location == null ? null : QuickAddress.found(location);
      _addressConfirmed = false;
      _locationPolicy = policy;
      _isLocating = false;
    });
  }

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
        _address = QuickAddress.found(_location!);
      });
    } catch (e) {
      if (mounted) _showMessage('Adres bulunamadı: $e');
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
    _autosave();
  }

  void _chooseTemplate(ComplaintTemplate template) {
    final previousStage = _stage;
    _change(() {
      if (_stage != _Stage.check) _stageBeforeCheck = _stage;
      _template = template;
      _subOptionId =
          template.subOptions.isNotEmpty ? template.subOptions.first.id : '';
      _portalIds = null;
      if (template.requiresPlate && _plates.isEmpty && _boxes.isNotEmpty) {
        final sorted = _boxes.keys.toList()
          ..sort((a, b) => PhotoTriage.plateWidthRatio(b)
              .compareTo(PhotoTriage.plateWidthRatio(a)));
        final best = sorted.first;
        _plates = [
          PlateCandidate(
            plate: best.plate,
            sourcePhotoPath: _boxes[best]?.path,
            isVerified: false,
          ),
        ];
      } else if (!template.requiresPlate &&
          (previousStage == _Stage.parkingQuestion ||
              previousStage == _Stage.topics)) {
        _plates = [];
      }
      _stage = _Stage.check;
    });
  }

  Map<String, String> _generatedTexts() {
    final draft = _buildDraft(withEditedTexts: false);
    if (draft == null) return const {};
    return {
      QuickDraftBuilder.text112:
          draft.descriptionForPortal(QuickDraftBuilder.text112),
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
    final renew = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Metin de yenilensin mi?'),
        content: const Text(
          'Metni siz değiştirmiştiniz. Yenilerseniz yazdıklarınız silinir ve metin son değişikliğe göre yazılır.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Benim metnim kalsın'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Metni yenile'),
          ),
        ],
      ),
    );
    if (renew != true || !mounted) return;
    setState(() => _editedTexts = {});
    _autosave();
  }

  Future<T?> _open<T>(Widget page) => Navigator.of(context)
      .push<T>(MaterialPageRoute(builder: (_) => page));

  Future<void> _editTopic() async {
    final picked = await _open<ComplaintTemplate>(
      QuickTopicPicker(
        templates: _controller.templates,
        selectedId: _template!.id,
      ),
    );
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
    await _change(() {
      _address = edited;
      _isLocating = false;
      if (edited.city != before?.city || edited.district != before?.district) {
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

  Future<void> _editPortals(ComplaintDraft draft) async {
    final picked = await _open<List<String>>(
      QuickPortalPicker(
        available: _availablePortals(),
        selectedIds: draft.selectedPortals,
        isParking: _template!.isParkingTemplate,
      ),
    );
    if (!mounted || picked == null) return;
    await _change(() => _portalIds = picked);
  }

  Future<void> _editTexts(
    ComplaintDraft draft,
    List<PortalAdapter> portals,
  ) async {
    final generated = _buildDraft(withEditedTexts: false)!;
    final has112Text = QuickDraftBuilder.has112Text(_template!);
    final groups = <String, List<PortalAdapter>>{};
    for (final portal in portals) {
      final key = portal.id == QuickDraftBuilder.text112 && has112Text
          ? QuickDraftBuilder.text112
          : QuickDraftBuilder.textOthers;
      groups.putIfAbsent(key, () => []).add(portal);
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
    if (!mounted || edited == null) return;
    setState(() {
      _editedTexts = {
        for (final MapEntry(:key, :value) in _editedTexts.entries)
          if (!groups.containsKey(key)) key: value,
        ...edited,
      };
    });
    _autosave();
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
      if (mounted) _showMessage('Fotoğraf alınamadı. Lütfen tekrar deneyin.');
      return;
    }
    if (!mounted || photo == null) return;
    final added = photo;
    setState(() => _photos.add(added));
    _autosave();
    // The first photo may know better than the phone where this happened.
    final address = _address;
    if (address == null ||
        (_photos.length == 1 && address.origin == AddressOrigin.found)) {
      _findLocation();
    }
    final boxes = await _controller.detectPlateBoxesFromPath(added.path);
    if (!mounted || !_photos.contains(added)) return;
    await _change(() {
      for (final box in boxes) {
        _boxes[box] = added;
      }
      _prominent = PhotoTriage.prominentPlates(_boxes.keys);
      if (_template?.requiresPlate == true && boxes.isNotEmpty) {
        final sorted = [...boxes]
          ..sort((a, b) => PhotoTriage.plateWidthRatio(b)
              .compareTo(PhotoTriage.plateWidthRatio(a)));
        final existing = _plates.map((p) => p.canonical).toSet();
        final additions = <PlateCandidate>[];
        for (final box in sorted) {
          final key = TurkishValidators.canonicalPlate(box.plate);
          if (existing.add(key)) {
            additions.add(
              PlateCandidate(
                plate: box.plate,
                sourcePhotoPath: added.path,
                isVerified: false,
              ),
            );
          }
        }
        if (additions.isNotEmpty) {
          _plates = [..._plates, ...additions];
        }
      }
    });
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

  /// Changes [current], or adds one more plate when it is null.
  Future<void> _editPlate([PlateCandidate? current]) async {
    final photo =
        _photos.where((p) => p.path == current?.sourcePhotoPath).firstOrNull ??
            _boxes.values.firstOrNull ??
            _photos.firstOrNull;
    final String? plate;
    if (photo == null) {
      plate = await askPlate(context);
      if (plate == null) return;
    } else {
      final used = _plates
          .where((p) => p != current)
          .map((p) => p.canonical)
          .toSet();
      final boxes = [
        for (final box in _boxes.keys)
          if (_boxes[box] == photo &&
              !used.contains(TurkishValidators.canonicalPlate(box.plate)))
            box,
      ]..sort(
          (a, b) => a.plate == current?.plate
              ? -1
              : (b.plate == current?.plate
                  ? 1
                  : PhotoTriage.plateWidthRatio(b)
                      .compareTo(PhotoTriage.plateWidthRatio(a))),
        );
      final result = await PlateVerificationDialog.show(
        context,
        imageBytes: photo.bytes,
        detectedBoxes: boxes,
      );
      if (result == null) return;
      plate = result.confirmedPlate;
    }
    if (!mounted) return;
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
      citeRelatedRecords: cite ?? true,
      uncitedRecordIds: cite == null ? _uncited : const {},
      portalIds: _portalIds,
      editedTexts: withEditedTexts ? _editedTexts : const {},
    );
  }

  SavedDraftEntry? _entry() {
    final draft = _buildDraft();
    if (draft == null) return null;
    return SavedDraftEntry(
      draft: draft,
      savedAt: DateTime.now(),
      manualDescriptionEdited:
          _editedTexts.containsKey(QuickDraftBuilder.textOthers),
      manual112Edited: _editedTexts.containsKey(QuickDraftBuilder.text112),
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
    final keep = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          canKeep ? 'Şikayet saklansın mı?' : 'Bu şikayet silinsin mi?',
        ),
        content: Text(
          canKeep
              ? 'Saklarsanız ana sayfadan devam edebilirsiniz.'
              : 'Ana sayfada yarım kalan başka bir şikayet var. Aynı anda yalnızca biri saklanabilir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Sil'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(canKeep ? true : null),
            child: Text(canKeep ? 'Sakla' : 'Vazgeç'),
          ),
        ],
      ),
    );
    if (keep == null || !mounted) return;
    _leave(keep: keep ? entry : null);
  }

  void _showMessage(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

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
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Kalan kurumlara göndermeden çıkılsın mı?'),
          content: const Text('Gönderdiğiniz başvuru Geçmiş\'te kayıtlı kalır.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Kal'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Çık'),
            ),
          ],
        ),
      );
      if (leave == true && mounted) _leave();
      return;
    }
    if (_stage == _Stage.check && !_startedAtCheck) {
      setState(() {
        _stage = _stageBeforeCheck;
        if (_stage != _Stage.parkingQuestion &&
            _stage != _Stage.parkingObstacle) {
          return;
        }
        if (_prominent.isEmpty) {
          _stage = _Stage.topics;
        } else if (_plates.isEmpty || _currentBox == null) {
          _selectBox(_currentBox ?? _prominent.first);
        }
      });
      return;
    }
    if (_stage == _Stage.parkingObstacle && !_startedAtCheck) {
      setState(() => _stage = _Stage.parkingQuestion);
      return;
    }
    if (_stage == _Stage.topics && _prominent.isNotEmpty && !_startedAtCheck) {
      setState(() {
        if (_plates.isEmpty || _currentBox == null) {
          _selectBox(_currentBox ?? _prominent.first);
        }
        _stage = _Stage.parkingQuestion;
      });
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
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: _back),
          title: Text(
            switch (_stage) {
              _Stage.analyzing => 'Fotoğraf inceleniyor',
              _Stage.parkingQuestion => 'Plakayı kontrol edin',
              _Stage.parkingObstacle => 'Neye engel oluyor?',
              _Stage.topics => 'Konuyu seçin',
              _Stage.check => 'Kontrol edin',
            },
          ),
        ),
        body: SafeArea(
          top: false,
          child: switch (_stage) {
            _Stage.analyzing => const Center(child: CircularProgressIndicator()),
            _Stage.parkingQuestion => _buildParkingQuestion(),
            _Stage.parkingObstacle => _buildParkingObstacle(),
            _Stage.topics => _buildTopics(),
            _Stage.check => _buildCheck(),
          },
        ),
      ),
    );
  }

  Widget _buildAddToUnfinished() {
    final add = widget.onAddToUnfinished;
    if (add == null || _controller.pendingRecoveredDraft == null) {
      return const SizedBox.shrink();
    }
    return TextButton(
      onPressed: () {
        Navigator.of(context).pop();
        add();
      },
      child: const Text('Yarım kalan şikayete ekle'),
    );
  }

  Widget _buildParkingQuestion() {
    final theme = Theme.of(context);
    final box = _currentBox!;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      children: [
        SizedBox(
          height: 260,
          child: PlatePhotoView(imageBytes: _boxes[box]!.bytes, box: box),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: theme.colorScheme.onSurface,
                    width: 2,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _plates.firstOrNull?.plate ?? 'Plaka yok',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => _editPlate(_plates.firstOrNull),
              child: const Text('Düzelt'),
            ),
          ],
        ),
        if (_prominent.length > 1) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Başka araç:'),
              for (final other in _prominent)
                if (other != box)
                  ActionChip(
                    label: Text(other.plate),
                    onPressed: () => setState(() => _selectBox(other)),
                  ),
            ],
          ),
        ],
        const SizedBox(height: 24),
        Text(
          'Bu araç park ihlali mi yapıyor?',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 14),
        _ParkingAnswerButton(
          label: 'Evet, park ihlali',
          note: null,
          isPrimary: true,
          onPressed: () => setState(() => _stage = _Stage.parkingObstacle),
        ),
        const SizedBox(height: 10),
        _ParkingAnswerButton(
          label: 'Hayır, başka bir konu',
          note: null,
          isPrimary: false,
          onPressed: () => setState(() {
            _plates = [];
            _stage = _Stage.topics;
          }),
        ),
        const SizedBox(height: 4),
        _buildAddToUnfinished(),
      ],
    );
  }

  Widget _buildParkingObstacle() {
    final theme = Theme.of(context);
    final lastUsedId = _lastParkingTemplateId();
    final options = _controller.templates
        .where((t) => t.isParkingTemplate)
        .toList()
      ..sort((a, b) => a.id == lastUsedId ? -1 : (b.id == lastUsedId ? 1 : 0));

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: [
        if (_plates.isNotEmpty) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                border: Border.all(
                  color: theme.colorScheme.onSurface,
                  width: 1.5,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _plates.first.plate,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Text(
          'Neye engel oluyor?',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 14),
        for (final (index, template) in options.indexed) ...[
          _ParkingAnswerButton(
            label: _parkingObstacleLabel(template),
            note: template.id == lastUsedId ? 'En son bunu seçtiniz' : null,
            isPrimary: index == 0,
            onPressed: () => _chooseTemplate(template),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  String? _lastParkingTemplateId() {
    final parkingIds = _controller.templates
        .where((t) => t.isParkingTemplate)
        .map((t) => t.id)
        .toSet();
    final past = _controller.history
        .where((r) => parkingIds.contains(r.templateId))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return past.isEmpty ? null : past.first.templateId;
  }

  static String _parkingObstacleLabel(ComplaintTemplate template) =>
      switch (template.id) {
        'sidewalk_parking_vehicle' => 'Kaldırıma',
        'sidewalk_parking_ramp' => 'Engelli rampasına',
        'sidewalk_parking_crosswalk' => 'Yaya geçidine veya durağa',
        _ => template.shortTitle,
      };

  Widget _buildTopics() {
    final theme = Theme.of(context);
    final topics = {
      ..._suggested,
      ...(_showAllTopics
          ? _controller.templates
          : _controller.mostUsedTemplates(limit: 6)),
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      children: [
        if (_photos.isNotEmpty)
          ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.memory(
            _photos.first.bytes,
            height: 180,
            width: double.infinity,
            cacheHeight: 540,
            fit: BoxFit.cover,
            semanticLabel: 'Şikayet fotoğrafı',
            errorBuilder: (_, _, _) => const SizedBox(
              height: 180,
              child: Center(child: Icon(Icons.image_not_supported_outlined)),
            ),
          ),
        ),
        if (_photos.isNotEmpty) const SizedBox(height: 20),
        Text(
          _photos.isEmpty ? 'Sorun nedir?' : 'Fotoğrafta ne var?',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        if (_photos.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: TextFormField(
              initialValue: _note,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Kısaca yazın (isteğe bağlı)',
                helperText: 'Uygun konular yukarı gelir, notunuz metne eklenir.',
                helperMaxLines: 2,
              ),
              onChanged: _suggestTopics,
            ),
          ),
        for (final template in topics)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(template.shortTitle),
            subtitle: Text(template.title),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _chooseTemplate(template),
          ),
        if (!_showAllTopics)
          TextButton(
            onPressed: () => setState(() => _showAllTopics = true),
            child: const Text('Tüm konuları göster'),
          ),
        _buildAddToUnfinished(),
      ],
    );
  }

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
      isLocating: _isLocating,
      addressLookupAllowed: _controller.profile.allowExternalGeocoding,
      locationPolicy: _locationPolicy,
      address: _address,
      addressConfirmed: _addressConfirmed,
      related: related,
      opensAutofill: PlatformCapabilities.supportsWebViewAutofill,
      canEditIncident: canEditIncident,
      onEditPlate: _editPlate,
      onAddPlate: _editPlate,
      onConfirmPlate: (plate) => _change(
        () => _plates = [
          for (final p in _plates)
            p == plate ? p.copyWith(isVerified: true) : p,
        ],
      ),
      onRemovePlate: (plate) =>
          _change(() => _plates = _plates.where((p) => p != plate).toList()),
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
      onEditTopic: _editTopic,
      onEditAddress: _editAddress,
      onEditPortals: available.isEmpty ? null : () => _editPortals(draft),
      onEditTexts: () => _editTexts(draft, portals),
      onSelectSubOption: (id) => _change(() => _subOptionId = id),
      onAllowAddressLookup: _allowAddressLookup,
      onRetryLocation: _findLocation,
      onConfirmAddress: (value) => setState(() => _addressConfirmed = value),
      onCite: (recordId, cite) => _change(
        () => cite ? _uncited.remove(recordId) : _uncited.add(recordId),
      ),
      onSubmit: () => _submit(draft),
    );
  }
}

class _ParkingAnswerButton extends StatelessWidget {
  final String label;
  final String? note;
  final bool isPrimary;
  final VoidCallback onPressed;

  const _ParkingAnswerButton({
    required this.label,
    required this.note,
    required this.isPrimary,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size.fromHeight(isPrimary ? 68 : 56)),
      alignment: Alignment.centerLeft,
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    );
    final child = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        if (note != null) Text(note!, style: const TextStyle(fontSize: 14)),
      ],
    );
    return isPrimary
        ? FilledButton(onPressed: onPressed, style: style, child: child)
        : OutlinedButton(onPressed: onPressed, style: style, child: child);
  }
}
