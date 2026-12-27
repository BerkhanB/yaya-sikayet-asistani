import 'dart:async';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../core/geo/geo_utils.dart';
import '../../core/platform/file_bytes_factory.dart';
import '../../core/platform/platform_capabilities.dart';
import '../../core/validators/turkish_validators.dart';
import '../../data/history/history_matcher.dart';
import '../../data/storage/local_draft_repository.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_record.dart';
import '../../domain/models/complaint_template.dart';
import '../../domain/services/service_interfaces.dart';
import '../../portals/istanbul_portals.dart';
import '../../portals/portal_adapter.dart';
import '../../portals/portal_security_guard.dart';
import '../submission/portal_submission_factory.dart';
import '../submission/portal_submission_result.dart';
import 'composer_section_widgets.dart';
import 'plate_verification_dialog.dart';

class ComposerScreen extends StatefulWidget {
  final AppController controller;
  final List<String> incomingPhotoPaths;
  final VoidCallback onIncomingConsumed;
  final ComplaintRecord? reuseRecord;
  final VoidCallback onReuseConsumed;

  const ComposerScreen({
    super.key,
    required this.controller,
    required this.incomingPhotoPaths,
    required this.onIncomingConsumed,
    this.reuseRecord,
    required this.onReuseConsumed,
  });

  @override
  State<ComposerScreen> createState() => _ComposerScreenState();
}

class _ComposerScreenState extends State<ComposerScreen>
    with WidgetsBindingObserver {
  final _picker = ImagePicker();
  final _noteCtrl = TextEditingController();
  final _vehicleCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _districtCtrl = TextEditingController();
  final _neighborhoodCtrl = TextEditingController();
  final _streetCtrl = TextEditingController();
  final _doorCtrl = TextEditingController();
  final _extraAddressCtrl = TextEditingController();
  final _descriptionCtrl = TextEditingController();
  final _ihbar112Ctrl = TextEditingController();

  late ComplaintDraft _draft;
  final List<ComposerPhotoItem> _photos = [];
  TemplateMatch? _suggestedTemplate;
  List<PriorComplaintMatch> _relatedHistory = const [];
  String _selectedGroupId = kTemplateGroups.first.id;
  bool _manualDescriptionEdited = false;
  bool _manual112Edited = false;
  bool _addressFromProfileDefault = false;
  bool _userEditedAddress = false;
  bool _observedAtManuallyEdited = false;
  bool _observedAtFromExif = false;
  bool _observedAtFromPhotoAdd = false;
  String? _activeIncidentId;
  bool _isBusyLocation = false;
  bool _isBusyPlate = false;
  List<String> _availableStreets = const [];
  bool _isLoadingStreets = false;
  int _streetLoadEpoch = 0;
  Timer? _autosaveTimer;
  int _draftEpoch = 0;
  int _lastSeenWipeEpoch = 0;
  int _lastSeenProfileEpoch = 0;

  static const Duration _oldPhotoThreshold = Duration(hours: 6);

  ComplaintTemplate? get _activeTemplate =>
      widget.controller.templateById(_draft.templateId);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastSeenWipeEpoch = widget.controller.dataWipeEpoch;
    _lastSeenProfileEpoch = widget.controller.profileUpdateEpoch;
    widget.controller.addListener(_onControllerUpdated);
    _initFreshDraft(notify: false, clearAutosave: false);
    _reloadStreetsFor(_draft.district, _draft.neighborhood);

    if (widget.incomingPhotoPaths.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _ingestSharedPhotoPaths(widget.incomingPhotoPaths);
        widget.onIncomingConsumed();
      });
    }
    if (widget.reuseRecord != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadFromRecord(widget.reuseRecord!);
        widget.onReuseConsumed();
      });
    }
  }

  @override
  void didUpdateWidget(covariant ComposerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerUpdated);
      _lastSeenWipeEpoch = widget.controller.dataWipeEpoch;
      _lastSeenProfileEpoch = widget.controller.profileUpdateEpoch;
      widget.controller.addListener(_onControllerUpdated);
    }
    if (widget.incomingPhotoPaths.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _ingestSharedPhotoPaths(widget.incomingPhotoPaths);
        widget.onIncomingConsumed();
      });
    }
    if (widget.reuseRecord != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadFromRecord(widget.reuseRecord!);
        widget.onReuseConsumed();
      });
    }
  }

  void _onControllerUpdated() {
    if (!mounted) return;
    if (widget.controller.dataWipeEpoch != _lastSeenWipeEpoch) {
      _lastSeenWipeEpoch = widget.controller.dataWipeEpoch;
      _lastSeenProfileEpoch = widget.controller.profileUpdateEpoch;
      _initFreshDraft(notify: true, clearAutosave: false);
      return;
    }
    if (widget.controller.profileUpdateEpoch != _lastSeenProfileEpoch) {
      _lastSeenProfileEpoch = widget.controller.profileUpdateEpoch;
      final isUntouched = !_userEditedAddress &&
          !_manualDescriptionEdited &&
          !_manual112Edited &&
          _photos.isEmpty &&
          _draft.latitude == null &&
          _noteCtrl.text.trim().isEmpty &&
          _vehicleCtrl.text.trim().isEmpty &&
          _draft.plateCandidates.isEmpty &&
          _draft.referencedRecordIds.isEmpty;
      if (isUntouched) {
        _initFreshDraft(notify: true, clearAutosave: false);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _autosaveTimer?.cancel();
      // S-20: Never overwrite an unacknowledged recoverable draft.
      if (widget.controller.pendingRecoveredDraft != null) {
        return;
      }
      final hasWork = _draft.hasMeaningfulWork(
        defaultNeighborhood: widget.controller.profile.defaultNeighborhood,
        defaultStreet: widget.controller.profile.defaultStreet,
      );
      if (!hasWork) return;
      widget.controller.autosaveDraft(
        _draft,
        manualDescriptionEdited: _manualDescriptionEdited,
        manual112Edited: _manual112Edited,
      );
    }
  }

  void _scheduleAutosave() {
    _autosaveTimer?.cancel();
    // S-20: Keep pending recovered draft intact until user decides.
    if (widget.controller.pendingRecoveredDraft != null) return;
    final epoch = _draftEpoch;
    _autosaveTimer = Timer(const Duration(milliseconds: 500), () {
      if (!mounted ||
          epoch != _draftEpoch ||
          widget.controller.pendingRecoveredDraft != null) {
        return;
      }
      widget.controller.autosaveDraft(
        _draft,
        manualDescriptionEdited: _manualDescriptionEdited,
        manual112Edited: _manual112Edited,
      );
    });
  }

  Future<bool> _resolvePendingRecoveredDraftBeforeNewWork() async {
    final pending = widget.controller.pendingRecoveredDraft;
    if (pending == null) return true;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Yarım Kalan Taslak Var'),
        content: const Text(
          'Önceki yarım kalan taslağınız henüz kurtarılmadı veya temizlenmedi. Yeni fotoğraf eklemeden önce nasıl devam edilsin?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('cancel'),
            child: const Text('İptal'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop('clear'),
            child: const Text('Temizle ve Yeni Başlat'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('restore'),
            child: const Text('Öncekini Kurtar'),
          ),
        ],
      ),
    );
    if (!mounted || choice == null || choice == 'cancel') return false;
    if (choice == 'restore') {
      await _restoreSavedDraft(pending);
      return true;
    }
    if (choice == 'clear') {
      _autosaveTimer?.cancel();
      _draftEpoch++;
      await widget.controller.clearSavedDraft();
      return true;
    }
    return false;
  }

  Future<void> _restoreSavedDraft(SavedDraftEntry entry) async {
    _autosaveTimer?.cancel();
    final epoch = ++_draftEpoch;
    final saved = entry.draft;
    final loadedPhotos = <ComposerPhotoItem>[];
    for (final p in saved.photoPaths) {
      final bytes = await readLocalFileBytes(p);
      if (bytes != null) {
        loadedPhotos.add(ComposerPhotoItem(path: p, bytes: bytes));
      }
    }
    if (!mounted || epoch != _draftEpoch) return;

    final loadedPathSet = loadedPhotos.map((e) => e.path).toSet();
    final validCandidates = saved.plateCandidates
        .where(
          (c) =>
              c.sourcePhotoPath == null ||
              loadedPathSet.contains(c.sourcePhotoPath),
        )
        .toList();

    widget.controller.dismissRecoveredDraftBanner();
    setState(() {
      _photos
        ..clear()
        ..addAll(loadedPhotos);
      _draft = saved.copyWith(
        photoPaths: loadedPhotos.map((e) => e.path).toList(),
        plateCandidates: validCandidates,
      );
      final tpl = widget.controller.templateById(_draft.templateId);
      if (tpl != null && tpl.groupIds.isNotEmpty) {
        _selectedGroupId = tpl.groupIds.first;
      }
      _noteCtrl.text = saved.userNote;
      _vehicleCtrl.text = saved.vehicleDescription;
      _cityCtrl.text = saved.city;
      _districtCtrl.text = saved.district;
      _neighborhoodCtrl.text = saved.neighborhood;
      _streetCtrl.text = saved.street;
      _doorCtrl.text = saved.doorNo;
      _extraAddressCtrl.text = saved.extraAddress;
      _manualDescriptionEdited = entry.manualDescriptionEdited;
      _manual112Edited = entry.manual112Edited;
      _addressFromProfileDefault = false;
      _userEditedAddress = false;
      _observedAtManuallyEdited = false;
      _observedAtFromExif = false;
      _observedAtFromPhotoAdd = false;
      _activeIncidentId = null;
      if (entry.manualDescriptionEdited &&
          saved.renderedDescription.isNotEmpty) {
        _descriptionCtrl.text = saved.renderedDescription;
      }
      final saved112 = saved.portalDescriptions['ihbar_112'] ?? '';
      if (entry.manual112Edited && saved112.isNotEmpty) {
        _ihbar112Ctrl.text = saved112;
      }
    });
    _refreshDerivedState();
    _reloadStreetsFor(_draft.district, _draft.neighborhood);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Yarım kalan şikayet taslağı geri yüklendi.')),
    );
  }

  void _initFreshDraft({bool notify = true, bool clearAutosave = true}) {
    _autosaveTimer?.cancel();
    _draftEpoch++;
    final firstTemplate = widget.controller.templates.isNotEmpty
        ? widget.controller.templates.first
        : null;
    final profile = widget.controller.profile;
    final initialCity = profile.defaultCity.trim().isNotEmpty
        ? profile.defaultCity.trim()
        : 'İSTANBUL';
    final isInitialIstanbul =
        TurkishValidators.foldToAsciiUpper(initialCity) == 'ISTANBUL';
    final initialDistrict = isInitialIstanbul
        ? (_resolveIstanbulDistrict(profile.defaultDistrict) ?? 'BEŞİKTAŞ')
        : profile.defaultDistrict.trim();
    final defaultPortals = firstTemplate != null
        ? widget.controller.portalRegistry.resolveDefaultPortalIds(
            template: firstTemplate,
            city: initialCity,
            district: initialDistrict,
          )
        : const ['besiktas_bel'];
    final fresh = ComplaintDraft(
      templateId: firstTemplate?.id ?? 'sidewalk_parking_vehicle',
      selectedSubOptionId: firstTemplate != null &&
              firstTemplate.subOptions.isNotEmpty
          ? firstTemplate.subOptions.first.id
          : '',
      selectedPortals: defaultPortals,
      city: initialCity,
      district: initialDistrict,
      neighborhood: profile.defaultNeighborhood,
      street: profile.defaultStreet,
      observedAt: DateTime.now(),
    );

    _photos.clear();
    _noteCtrl.clear();
    _vehicleCtrl.clear();
    _cityCtrl.text = fresh.city;
    _districtCtrl.text = fresh.district;
    _neighborhoodCtrl.text = fresh.neighborhood;
    _streetCtrl.text = fresh.street;
    _doorCtrl.clear();
    _extraAddressCtrl.clear();
    _selectedGroupId = firstTemplate != null && firstTemplate.groupIds.isNotEmpty
        ? firstTemplate.groupIds.first
        : kTemplateGroups.first.id;
    _manualDescriptionEdited = false;
    _manual112Edited = false;
    _addressFromProfileDefault = fresh.neighborhood.trim().isNotEmpty ||
        fresh.street.trim().isNotEmpty;
    _userEditedAddress = false;
    _observedAtManuallyEdited = false;
    _observedAtFromExif = false;
    _observedAtFromPhotoAdd = false;
    _activeIncidentId = null;
    _isBusyLocation = false;
    _isBusyPlate = false;
    _suggestedTemplate = null;
    _draft = fresh;
    if (clearAutosave) {
      widget.controller.clearSavedDraft();
    }
    _refreshDerivedState(
      forceMunicipal: true,
      force112: true,
      notify: notify,
      autosave: false,
    );
    if (notify) {
      _reloadStreetsFor(_draft.district, _draft.neighborhood);
    }
  }

  Future<void> _loadFromRecord(ComplaintRecord rec) async {
    _autosaveTimer?.cancel();
    _draftEpoch++;
    final tpl = widget.controller.templateById(rec.templateId);

    if (!mounted) return;
    setState(() {
      // Do NOT reuse old incident photos automatically so stale evidence
      // from a previous day is never accidentally submitted as a new incident.
      _photos.clear();
      _noteCtrl.clear();
      _vehicleCtrl.clear();
      _cityCtrl.text = rec.city;
      _districtCtrl.text = rec.district;
      _neighborhoodCtrl.text = rec.neighborhood;
      _streetCtrl.text = rec.street;
      _doorCtrl.text = rec.doorNo;
      _extraAddressCtrl.text = rec.extraAddress;
      if (tpl != null && tpl.groupIds.isNotEmpty) {
        _selectedGroupId = tpl.groupIds.first;
      }
      _manualDescriptionEdited = false;
      _manual112Edited = false;
      _addressFromProfileDefault = false;
      _userEditedAddress = false;
      _observedAtManuallyEdited = false;
      _observedAtFromExif = false;
      _observedAtFromPhotoAdd = false;
      _activeIncidentId = null;
      _isBusyLocation = false;
      _isBusyPlate = false;
      _suggestedTemplate = null;
      _draft = ComplaintDraft(
        templateId: tpl?.id ?? rec.templateId,
        selectedSubOptionId:
            tpl != null && tpl.subOptions.isNotEmpty ? tpl.subOptions.first.id : '',
        selectedPortals: rec.submissions.isNotEmpty
            ? rec.submissions.map((s) => s.portalId).toList()
            : (tpl?.defaultPortals ?? const ['besiktas_bel']),
        photoPaths: const [],
        latitude: rec.latitude,
        longitude: rec.longitude,
        locationSource:
            rec.latitude != null ? LocationSource.gps : LocationSource.manual,
        city: rec.city,
        district: rec.district,
        neighborhood: rec.neighborhood,
        street: rec.street,
        doorNo: rec.doorNo,
        extraAddress: rec.extraAddress,
        // Carry prior plates as UNVERIFIED candidates so a previous car's plate
        // is never silently inserted into a new incident unless user confirms it.
        plateCandidates: rec.plates
            .map((p) => PlateCandidate(plate: p, isVerified: false))
            .toList(),
        referencedRecordIds: [rec.id],
        observedAt: DateTime.now(),
      );
    });
    _refreshDerivedState(forceMunicipal: true, force112: true);
    _reloadStreetsFor(_draft.district, _draft.neighborhood);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Önceki kayıt konum ve atıf ile yüklendi. Yeni olay için güncel fotoğraf ekleyin; varsa önceki plakayı yeniden onaylayın.',
        ),
      ),
    );
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerUpdated);
    WidgetsBinding.instance.removeObserver(this);
    _autosaveTimer?.cancel();
    _noteCtrl.dispose();
    _vehicleCtrl.dispose();
    _cityCtrl.dispose();
    _districtCtrl.dispose();
    _neighborhoodCtrl.dispose();
    _streetCtrl.dispose();
    _doorCtrl.dispose();
    _extraAddressCtrl.dispose();
    _descriptionCtrl.dispose();
    _ihbar112Ctrl.dispose();
    super.dispose();
  }

  Future<void> _ingestSharedPhotoPaths(List<String> paths) async {
    if (!await _resolvePendingRecoveredDraftBeforeNewWork()) return;
    for (final p in paths) {
      final bytes = await readLocalFileBytes(p);
      await _addPhotoAndAnalyze(path: p, bytes: bytes);
    }
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (!await _resolvePendingRecoveredDraftBeforeNewWork()) return;
    try {
      final xfile = await _picker.pickImage(
        source: source,
        imageQuality: 88,
      );
      if (xfile == null) return;
      final bytes = await xfile.readAsBytes();
      await _addPhotoAndAnalyze(path: xfile.path, bytes: bytes);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Fotoğraf seçilemedi: $e')),
      );
    }
  }

  Future<void> _addPhotoAndAnalyze({
    required String path,
    required Uint8List? bytes,
  }) async {
    final epoch = _draftEpoch;
    final isFirstPhoto = _photos.isEmpty;
    final shouldStampPhotoAddTime =
        isFirstPhoto && !_observedAtManuallyEdited && !_observedAtFromExif;
    setState(() {
      _photos.add(ComposerPhotoItem(path: path, bytes: bytes));
      if (shouldStampPhotoAddTime) {
        _observedAtFromPhotoAdd = true;
      }
      _draft = _draft.copyWith(
        photoPaths: [..._draft.photoPaths, path],
        observedAt: shouldStampPhotoAddTime ? DateTime.now() : _draft.observedAt,
      );
    });
    if (shouldStampPhotoAddTime) {
      _refreshDerivedState();
    } else {
      _scheduleAutosave();
    }

    // 1. Read EXIF timestamp + GPS.
    // Guard against async race conditions (draft cleared/switched or photo removed).
    var foundExifLocation = false;
    var isOldPhoto = false;
    if (bytes != null) {
      setState(() => _isBusyLocation = true);
      final exif = await widget.controller.analyzePhotoExif(bytes);
      if (!mounted || epoch != _draftEpoch || !_draft.photoPaths.contains(path)) {
        if (mounted && epoch == _draftEpoch) {
          setState(() => _isBusyLocation = false);
        }
        return;
      }
      setState(() => _isBusyLocation = false);
      if (exif.takenAt != null) {
        isOldPhoto =
            DateTime.now().difference(exif.takenAt!).abs() > _oldPhotoThreshold;
        if (!_observedAtManuallyEdited && !_observedAtFromExif) {
          setState(() {
            _observedAtFromExif = true;
            _observedAtFromPhotoAdd = false;
            _draft = _draft.copyWith(observedAt: exif.takenAt);
          });
          _refreshDerivedState();
        }
      }
      if (exif.address != null) {
        foundExifLocation = true;
        final preservedManual = _userEditedAddress;
        final hadCoords = _draft.latitude != null;
        final clearedProfileDefault = _applyResolvedAddress(exif.address!);
        final hasAddrText = exif.address!.neighborhood.isNotEmpty ||
            exif.address!.street.isNotEmpty;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              preservedManual
                  ? (hadCoords
                      ? 'Elle girdiğiniz adres korundu.'
                      : 'Elle girdiğiniz adres korundu; yalnızca koordinat kaydedildi.')
                  : (hasAddrText
                      ? 'Fotoğraf EXIF konumundan adres bulundu: ${exif.address!.neighborhood}'
                      : (clearedProfileDefault
                          ? 'Fotoğraf EXIF koordinatı kaydedildi; profilden gelen varsayılan ev adresi temizlendi. Lütfen olayın mahalle/sokağını girin.'
                          : 'Fotoğraf EXIF koordinatı kaydedildi (harici adres çözme kapalı; mahalleyi elle seçebilirsiniz).')),
            ),
          ),
        );
      }
    }

    // Do NOT apply live current GPS for old photos (>6h) or if the user already
    // manually edited neighborhood/street away from profile defaults.
    final profile = widget.controller.profile;
    final userEnteredManualAddress = _userEditedAddress ||
        (_draft.locationSource == LocationSource.manual &&
            ((_draft.neighborhood.trim().isNotEmpty &&
                    _draft.neighborhood.trim() !=
                        profile.defaultNeighborhood.trim()) ||
                (_draft.street.trim().isNotEmpty &&
                    _draft.street.trim() != profile.defaultStreet.trim())));

    if (!foundExifLocation && isOldPhoto && mounted && epoch == _draftEpoch) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Fotoğraf 6 saatten eski ve EXIF konumu yok: mevcut GPS konumunuz yanlışlıkla uygulanmadı, adresi elle doğrulayın.',
          ),
        ),
      );
    } else if (!foundExifLocation &&
        !isOldPhoto &&
        !userEnteredManualAddress &&
        _draft.latitude == null &&
        mounted &&
        epoch == _draftEpoch) {
      await _detectGpsLocation(silentIfUnavailable: true, expectedEpoch: epoch);
    }

    if (!mounted || epoch != _draftEpoch || !_draft.photoPaths.contains(path)) {
      return;
    }

    // 2. Run on-device ML Kit OCR with bounding boxes (sorted largest -> smallest).
    // If active template is a parking/vehicle complaint (requiresPlate), open the
    // interactive vehicle-box + plate-zoom verification flow immediately!
    final tpl = _activeTemplate;
    final wantsInteractivePlate = tpl?.requiresPlate == true && bytes != null;

    if (PlatformCapabilities.supportsOnDeviceAlpr && path.isNotEmpty) {
      setState(() => _isBusyPlate = true);
      final boxes = await widget.controller.detectPlateBoxesFromPath(path);
      if (!mounted || epoch != _draftEpoch || !_draft.photoPaths.contains(path)) {
        if (mounted && epoch == _draftEpoch) {
          setState(() => _isBusyPlate = false);
        }
        return;
      }
      setState(() => _isBusyPlate = false);
      if (wantsInteractivePlate) {
        await _runInteractivePlateDialog(
          path: path,
          bytes: bytes,
          boxes: boxes,
          epoch: epoch,
        );
      } else if (boxes.isNotEmpty) {
        final plates = boxes.map((b) => b.plate).toList();
        setState(() {
          _draft = _draft.addDetectedPlatesFromPhoto(plates, path);
        });
        await _updateTemplateSuggestion();
        if (mounted && epoch == _draftEpoch) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Plaka tespit edildi (${plates.join(", ")}). Metne eklemek için üzerine dokunup onaylayın.',
              ),
            ),
          );
        }
      }
    } else if (wantsInteractivePlate && mounted && epoch == _draftEpoch) {
      // Web / non-ALPR fallback: still let user pan/zoom photo & type plate!
      await _runInteractivePlateDialog(
        path: path,
        bytes: bytes,
        boxes: const [],
        epoch: epoch,
      );
    }
  }

  Future<void> _runInteractivePlateDialog({
    required String path,
    required Uint8List bytes,
    required List<DetectedPlateBox> boxes,
    required int epoch,
  }) async {
    final result = await PlateVerificationDialog.show(
      context,
      imageBytes: bytes,
      detectedBoxes: boxes,
    );
    if (!mounted ||
        result == null ||
        epoch != _draftEpoch ||
        !_draft.photoPaths.contains(path)) {
      return;
    }
    if (result.confirmedPlate != null && result.confirmedPlate!.isNotEmpty) {
      setState(() {
        final cand = PlateCandidate(
          plate: result.confirmedPlate!,
          sourcePhotoPath: path,
          isVerified: true,
        );
        final next = List<PlateCandidate>.from(_draft.plateCandidates)
          ..removeWhere((c) => c.canonical == cand.canonical)
          ..add(cand);
        _draft = _draft.copyWith(plateCandidates: next);
      });
      await _updateTemplateSuggestion();
      _refreshDerivedState();
    }
  }

  Future<void> _pickObservedAt() async {
    final current = _draft.observedAt;
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (pickedDate == null || !mounted) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (pickedTime == null || !mounted) return;
    final combined = DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );
    setState(() {
      _observedAtManuallyEdited = true;
      _observedAtFromExif = false;
      _observedAtFromPhotoAdd = false;
      _draft = _draft.copyWith(observedAt: combined);
    });
    _refreshDerivedState();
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

  bool _applyResolvedAddress(ResolvedAddress addr) {
    final shouldApplyExifTime = addr.takenAt != null &&
        !_observedAtManuallyEdited &&
        !_observedAtFromExif;

    // S-10: Never overwrite user-edited address fields with later EXIF/GPS data.
    if (_userEditedAddress) {
      final fillCoords = _draft.latitude == null;
      if (fillCoords || shouldApplyExifTime) {
        setState(() {
          if (shouldApplyExifTime) {
            _observedAtFromExif = true;
            _observedAtFromPhotoAdd = false;
          }
          _draft = _draft.copyWith(
            latitude: fillCoords ? addr.latitude : _draft.latitude,
            longitude: fillCoords ? addr.longitude : _draft.longitude,
            locationSource: fillCoords ? addr.source : _draft.locationSource,
            observedAt: shouldApplyExifTime ? addr.takenAt : _draft.observedAt,
          );
        });
        _refreshDerivedState();
      }
      return false;
    }

    final hasResolvedText = addr.neighborhood.trim().isNotEmpty || addr.street.trim().isNotEmpty;
    // An offline coordinate has no administrative location. Never retain profile or previous GPS routing.
    final nextCity = addr.city.trim();
    final nextIsIstanbul = TurkishValidators.foldToAsciiUpper(nextCity) == 'ISTANBUL';
    final nextDistrict = nextIsIstanbul
        ? (_resolveIstanbulDistrict(addr.district) ?? addr.district.trim())
        : addr.district.trim();
    final clearProfileHomeAddress = !hasResolvedText && _addressFromProfileDefault;
    final tpl = _activeTemplate;
    final nextPortals = nextCity.isEmpty || nextDistrict.isEmpty
        ? const <String>[]
        : tpl == null ? _draft.selectedPortals : widget.controller.portalRegistry.resolveDefaultPortalIds(
            template: tpl, city: nextCity, district: nextDistrict,
          );

    setState(() {
      if (hasResolvedText || clearProfileHomeAddress) {
        _addressFromProfileDefault = false;
      }
      if (shouldApplyExifTime) {
        _observedAtFromExif = true;
        _observedAtFromPhotoAdd = false;
      }
      _draft = _draft.copyWith(
        latitude: addr.latitude,
        longitude: addr.longitude,
        locationSource: addr.source,
        observedAt: shouldApplyExifTime ? addr.takenAt : _draft.observedAt,
        city: nextCity,
        district: nextDistrict,
        neighborhood: hasResolvedText
            ? addr.neighborhood
            : (clearProfileHomeAddress ? '' : _draft.neighborhood),
        street: hasResolvedText
            ? addr.street
            : (clearProfileHomeAddress ? '' : _draft.street),
        doorNo: hasResolvedText
            ? addr.doorNo
            : (clearProfileHomeAddress ? '' : _draft.doorNo),
        extraAddress:
            clearProfileHomeAddress ? '' : _draft.extraAddress,
        selectedPortals: nextPortals,
      );
      _cityCtrl.text = _draft.city;
      _districtCtrl.text = _draft.district;
      if (hasResolvedText || clearProfileHomeAddress) {
        _neighborhoodCtrl.text = _draft.neighborhood;
        _streetCtrl.text = _draft.street;
        _doorCtrl.text = _draft.doorNo;
        if (clearProfileHomeAddress) {
          _extraAddressCtrl.clear();
        }
      }
    });
    _refreshDerivedState();
    if (hasResolvedText || clearProfileHomeAddress) {
      if (nextIsIstanbul) {
        _reloadStreetsFor(_draft.district, _draft.neighborhood);
      } else {
        setState(() {
          _availableStreets = const [];
          _isLoadingStreets = false;
        });
      }
    }
    return clearProfileHomeAddress;
  }

  Future<void> _detectGpsLocation({
    bool silentIfUnavailable = false,
    int? expectedEpoch,
  }) async {
    final epoch = expectedEpoch ?? _draftEpoch;
    setState(() => _isBusyLocation = true);
    try {
      final addr = await widget.controller.detectCurrentGpsLocation();
      if (!mounted || epoch != _draftEpoch) return;
      if (addr == null) {
        if (!silentIfUnavailable) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Konum alınamadı. Konum servisi ve uygulama iznini kontrol edin.',
              ),
            ),
          );
        }
      } else {
        final preservedManual = _userEditedAddress;
        final hadCoords = _draft.latitude != null;
        final clearedProfileDefault = _applyResolvedAddress(addr);
        if (!silentIfUnavailable) {
          final resolvedText = '${addr.neighborhood} ${addr.street}'.trim();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                preservedManual
                    ? (hadCoords
                        ? 'Elle girdiğiniz adres korundu.'
                        : 'Elle girdiğiniz adres korundu; yalnızca koordinat kaydedildi.')
                    : (resolvedText.isNotEmpty
                        ? 'GPS konumu bulundu: $resolvedText'
                        : (clearedProfileDefault
                            ? 'GPS koordinatı alındı; profilden gelen varsayılan ev adresi temizlendi. Lütfen olayın mahalle/sokağını girin.'
                            : 'GPS koordinatı cihazda kaydedildi (harici adres çözümleme Profil ayarından açılabilir).')),
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (!mounted || epoch != _draftEpoch || silentIfUnavailable) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Konum hatası: $e')),
      );
    } finally {
      if (mounted && epoch == _draftEpoch) {
        setState(() => _isBusyLocation = false);
      }
    }
  }

  Future<void> _updateTemplateSuggestion() async {
    final epoch = _draftEpoch;
    final matches = await widget.controller.suggestTemplates(
      _noteCtrl.text,
      hasPlate: _draft.plateCandidates.isNotEmpty,
    );
    if (!mounted || epoch != _draftEpoch) return;
    final top = matches.isNotEmpty && matches.first.score >= 1.4
        ? matches.first
        : null;
    setState(() {
      _suggestedTemplate =
          (top != null && top.template.id != _draft.templateId) ? top : null;
    });
  }

  Future<bool> _confirmOverwriteManualTextIfNeeded({
    String title = 'Elle Düzenlenen Metin Değiştirilecek',
    String content =
        'Elle yaptığınız düzenlemeler şablon metniyle değiştirilecek. Devam edilsin mi?',
    String confirmLabel = 'Üzerine Yaz',
  }) async {
    if (!_manualDescriptionEdited && !_manual112Edited) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return ok == true && mounted;
  }

  Future<void> _selectTemplate(ComplaintTemplate template) async {
    if (template.id != _draft.templateId &&
        !await _confirmOverwriteManualTextIfNeeded()) {
      return;
    }
    final resolvedPortals =
        widget.controller.portalRegistry.resolveDefaultPortalIds(
      template: template,
      city: _draft.city,
      district: _draft.district,
    );
    setState(() {
      _manualDescriptionEdited = false;
      _manual112Edited = false;
      if (template.groupIds.isNotEmpty &&
          !template.groupIds.contains(_selectedGroupId)) {
        _selectedGroupId = template.groupIds.first;
      }
      _draft = _draft.copyWith(
        templateId: template.id,
        selectedSubOptionId:
            template.subOptions.isNotEmpty ? template.subOptions.first.id : '',
        selectedPortals: resolvedPortals,
        referencedRecordIds: const [],
      );
      _suggestedTemplate = null;
    });
    _refreshDerivedState(forceMunicipal: true, force112: true);
  }

  void _refreshDerivedState({
    bool forceMunicipal = false,
    bool force112 = false,
    bool notify = true,
    bool autosave = true,
  }) {
    final tpl = _activeTemplate;
    if (tpl == null) return;

    final related = widget.controller.findRelatedHistory(_draft, tpl);
    final relatedIds = related.map((m) => m.record.id).toSet();
    final keptRefs =
        _draft.referencedRecordIds.where(relatedIds.contains).toList();

    var nextDraft = _draft.copyWith(referencedRecordIds: keptRefs);
    final renderedMap =
        widget.controller.renderPortalDescriptions(nextDraft, tpl);
    final renderedMunicipal = renderedMap['besiktas_bel'] ??
        widget.controller.renderDescription(nextDraft, tpl);

    final nextPortalDescs = Map<String, String>.from(renderedMap);

    if (forceMunicipal || !_manualDescriptionEdited) {
      nextDraft = nextDraft.copyWith(renderedDescription: renderedMunicipal);
      _descriptionCtrl.text = renderedMunicipal;
      nextPortalDescs['besiktas_bel'] = renderedMunicipal;
    } else {
      nextDraft = nextDraft.copyWith(renderedDescription: _descriptionCtrl.text);
      nextPortalDescs['besiktas_bel'] = _descriptionCtrl.text;
    }

    if (tpl.portalBodyTemplates.containsKey('ihbar_112')) {
      final rendered112 = renderedMap['ihbar_112'] ?? renderedMunicipal;
      if (force112 || !_manual112Edited) {
        _ihbar112Ctrl.text = rendered112;
        nextPortalDescs['ihbar_112'] = rendered112;
      } else {
        nextPortalDescs['ihbar_112'] = _ihbar112Ctrl.text;
      }
    } else {
      _ihbar112Ctrl.clear();
      nextPortalDescs.remove('ihbar_112');
    }

    nextDraft = nextDraft.copyWith(portalDescriptions: nextPortalDescs);

    if (notify && mounted) {
      setState(() {
        _draft = nextDraft;
        _relatedHistory = related;
      });
    } else {
      _draft = nextDraft;
      _relatedHistory = related;
    }

    if (autosave) {
      _scheduleAutosave();
    }
  }

  Future<void> _addManualPlateDialog() async {
    final ctrl = TextEditingController();
    final added = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Plaka Ekle'),
        content: TextField(
          controller: ctrl,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            hintText: 'Örn: 34 ABC 123',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Ekle'),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (added == null || added.isEmpty || !mounted) return;
    String? formatted = TurkishValidators.formatTurkishPlate(added);
    if (formatted == null) {
      if (!TurkishValidators.isPlausibleForeignOrSpecialPlate(added)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Geçersiz plaka biçimi (ör. 34 ABC 123 veya 34 A 12345).',
            ),
          ),
        );
        return;
      }
      final upper = added.toUpperCase();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Yabancı / Özel Plaka Olarak Ekle'),
          content: Text(
            '"$upper" standart Türkiye plaka biçimine uymuyor. Yabancı veya özel plaka olarak eklemek istiyor musunuz?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('İptal'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Evet, Ekle'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      formatted = upper;
    }
    setState(() {
      _draft = _draft.addManualVerifiedPlate(formatted!);
    });
    await _updateTemplateSuggestion();
    _refreshDerivedState();
  }

  Future<void> _openSubmission() async {
    final tpl = _activeTemplate;
    if (tpl == null) return;
    if (_draft.city.trim().isEmpty || _draft.district.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Olay ilini ve ilcesini dogrulayin.')));
      return;
    }

    final portals = _draft.selectedPortals
        .map(widget.controller.portalRegistry.byId)
        .whereType<PortalAdapter>()
        .toList();

    if (portals.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('En az bir hedef kurum seçmelisiniz.')),
      );
      return;
    }

    // Gentle non-blocking reminder when submitting a parking complaint without a photo.
    if (tpl.requiresPlate && _photos.isEmpty) {
      final cont = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.add_a_photo_outlined),
          title: const Text('Fotoğraf Eklemeniz Tavsiye Edilir'),
          content: const Text(
            'Hatalı park şikayetlerinde aracın ve ihlalin fotoğrafını eklemek işlem yapılması için çok daha faydalıdır.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Geri Dön ve Fotoğraf Ekle'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Fotoğrafsız Devam Et'),
            ),
          ],
        ),
      );
      if (cont != true || !mounted) return;
    }

    // Warn if user has unverified OCR plates still pending approval.
    if (_draft.unverifiedPlates.isNotEmpty) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Onaylanmamış Plaka Var'),
          content: Text(
            'OCR ile okunan ${_draft.unverifiedPlates.map((p) => p.plate).join(", ")} plakası henüz onaylanmadı ve metne eklenmedi. Yine de devam edilsin mi?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Geri Dön'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Plakasız Devam Et'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    final portalDescs = <String, String>{};
    final municipalText = _descriptionCtrl.text.trim();
    for (final p in portals) {
      if (p.id == 'ihbar_112') {
        if (tpl.portalBodyTemplates.containsKey('ihbar_112') &&
            _ihbar112Ctrl.text.trim().isNotEmpty) {
          portalDescs['ihbar_112'] = _ihbar112Ctrl.text.trim();
        }
      } else {
        portalDescs[p.id] = municipalText;
      }
    }

    final finalDraft = _draft.copyWith(
      neighborhood: _neighborhoodCtrl.text.trim(),
      street: _streetCtrl.text.trim(),
      doorNo: _doorCtrl.text.trim(),
      extraAddress: _extraAddressCtrl.text.trim(),
      vehicleDescription: _vehicleCtrl.text.trim(),
      userNote: _noteCtrl.text.trim(),
      renderedDescription: municipalText,
      portalDescriptions: portalDescs,
    );

    // S-16 + opt-in profile capture: keep missing event neighborhood blocking,
    // but allow opening the portal when only profile fields are missing so the
    // user can fill them on the portal and optionally save them locally.
    final missingFields = widget.controller.profile.missingFieldsFor(
      portals: portals,
      draft: finalDraft,
      isWeb: PlatformCapabilities.isWeb,
    );
    if (missingFields.isNotEmpty) {
      if (!mounted) return;
      final hasNeighborhoodGap = missingFields.contains('Olay Mahallesi');
      if (hasNeighborhoodGap) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Eksik Zorunlu Bilgiler'),
            content: Text(
              'Portal açılmadan önce aşağıdaki bilgileri tamamlayın:\n${missingFields.map((m) => '• $m').join('\n')}',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Tamam'),
              ),
            ],
          ),
        );
        return;
      }
      final openAnyway = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Profil Bilgileri Eksik'),
          content: Text(
            'Aşağıdaki bilgiler profilinizde henüz kayıtlı değil:\n${missingFields.map((m) => '• $m').join('\n')}\n\nİsterseniz portalda kendiniz doldurup sonrasında cihazınıza şifreli kaydedebilirsiniz.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Geri Dön'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Yine de Portalı Aç'),
            ),
          ],
        ),
      );
      if (openAnyway != true || !mounted) return;
    }

    // Enforce per-portal final min/max character limits before opening WebView.
    final lengthIssues =
        PortalSecurityGuard.validateDescriptions(finalDraft, portals);
    if (lengthIssues.isNotEmpty) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Açıklama Karakter Sınırı'),
          content: Text(lengthIssues.map((i) => '• ${i.message}').join('\n')),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Düzenle'),
            ),
          ],
        ),
      );
      return;
    }

    // Warn explicitly if location is outside any selected district municipality's boundary.
    final mismatchedDistrictPortals = portals
        .where(
          (p) =>
              p.role == PortalRole.districtMunicipality &&
              !p.coverage.matchesLocation(
                city: finalDraft.city,
                district: finalDraft.district,
              ),
        )
        .toList();
    if (mismatchedDistrictPortals.isNotEmpty && mounted) {
      final names = mismatchedDistrictPortals.map((p) => p.displayName).join(', ');
      final cont = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('İlçe Dışı Konum Uyarısı'),
          content: Text(
            'Konum bilgisi "${finalDraft.district}" ilçesini gösteriyor. $names yalnızca kendi ilçe sınırındaki başvuruları işler. Yine de devam etmek istiyor musunuz?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Geri Dön'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Yine de Devam Et'),
            ),
          ],
        ),
      );
      if (cont != true || !mounted) return;
    }

    // Duplicate submission check (within last 2 hours for same portal & location/plate).
    final duplicatePortals = <String>[];
    for (final p in portals) {
      final dup = widget.controller.findRecentDuplicate(finalDraft, p.id);
      if (dup != null) {
        duplicatePortals.add('${p.displayName} (${dup.formattedDate})');
      }
    }
    if (duplicatePortals.isNotEmpty && mounted) {
      final cont = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Mükerrer Başvuru Uyarısı'),
          content: Text(
            'Son 2 saat içinde aynı konum/plakada gönderilmiş başvurunuz bulunuyor:\n• ${duplicatePortals.join('\n• ')}\n\nYine de devam etmek istiyor musunuz?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('İptal'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Yine de Devam Et'),
            ),
          ],
        ),
      );
      if (cont != true) return;
    }

    if (!mounted) return;
    final result = await Navigator.of(context).push<PortalSubmissionResult>(
      MaterialPageRoute(
        builder: (_) => PortalSubmissionScreen(
          controller: widget.controller,
          portals: portals,
          draft: finalDraft,
          template: tpl,
          existingIncidentId: _activeIncidentId,
        ),
      ),
    );

    if (!mounted || result == null) return;
    if (result.allCompleted) {
      _activeIncidentId = null;
      _initFreshDraft();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Yeni şikayet için temiz taslak hazırlandı.'),
        ),
      );
    } else if (result.completedPortalIds.isNotEmpty && result.hasRemaining) {
      setState(() {
        _activeIncidentId = result.incidentId;
        _draft = _draft.copyWith(selectedPortals: result.remainingPortalIds);
      });
      _scheduleAutosave();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'İlk kurum kaydedildi. Kalan kurum(lar) için taslağınız ve fotoğraflarınız korundu — aynı olayla devam edebilirsiniz.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tpl = _activeTemplate;
    final isIstanbul =
        TurkishValidators.foldToAsciiUpper(_draft.city) == 'ISTANBUL';
    final neighborhoods = isIstanbul
        ? widget.controller.neighborhoodsForDistrict(_draft.district)
        : const <String>[];
    final expandedStreetPreview =
        GeoUtils.expandTurkishStreetAbbreviations(_streetCtrl.text);
    final String? streetHelperText;
    if (_streetCtrl.text.trim().isEmpty) {
      streetHelperText = null;
    } else if (_availableStreets.isNotEmpty) {
      final matchRes = GeoUtils.matchOfficialStreet(
        _streetCtrl.text,
        _availableStreets,
      );
      if (matchRes.matched != null &&
          TurkishValidators.foldToAsciiUpper(matchRes.matched!) !=
              TurkishValidators.foldToAsciiUpper(_streetCtrl.text)) {
        streetHelperText = 'Resmi eşleşme: ${matchRes.matched}';
      } else if (matchRes.isAmbiguous) {
        streetHelperText =
            'Birden fazla sokak eşleşti: ${matchRes.candidates.take(2).join(', ')}';
      } else if (TurkishValidators.foldToAsciiUpper(_streetCtrl.text) !=
          TurkishValidators.foldToAsciiUpper(expandedStreetPreview)) {
        streetHelperText = 'Form eşleştirmesi: $expandedStreetPreview';
      } else {
        streetHelperText = null;
      }
    } else if (TurkishValidators.foldToAsciiUpper(_streetCtrl.text) !=
        TurkishValidators.foldToAsciiUpper(expandedStreetPreview)) {
      streetHelperText = 'Form eşleştirmesi: $expandedStreetPreview';
    } else {
      streetHelperText = null;
    }

    final isOutsideSelectedDistrict = _draft.selectedPortals.any((pid) {
      final p = widget.controller.portalRegistry.byId(pid);
      return p != null &&
          p.role == PortalRole.districtMunicipality &&
          !p.coverage.matchesLocation(
            city: _draft.city,
            district: _draft.district,
          );
    });
    final isOutsideBesiktas = isOutsideSelectedDistrict;

    final obs = _draft.observedAt;
    final obsText =
        '${obs.day.toString().padLeft(2, '0')}.${obs.month.toString().padLeft(2, '0')}.${obs.year} '
        '${obs.hour.toString().padLeft(2, '0')}:${obs.minute.toString().padLeft(2, '0')}';

    final recovered = widget.controller.pendingRecoveredDraft;
    final storageWarning = widget.controller.storageWarning;
    final availablePortals = tpl == null
        ? widget.controller.portalRegistry
            .forLocation(city: _draft.city, district: _draft.district)
        : widget.controller.portalRegistry.availablePortalsFor(
            template: tpl,
            city: _draft.city,
            district: _draft.district,
          );
    final selectedAdapters = _draft.selectedPortals
        .map(widget.controller.portalRegistry.byId)
        .whereType<PortalAdapter>()
        .toList();
    final onlyWhatsAppSelected = selectedAdapters.isNotEmpty &&
        selectedAdapters.every((p) => p.isWhatsAppChannel);
    final show112Editor = _draft.selectedPortals.contains('ihbar_112') &&
        (tpl?.portalBodyTemplates.containsKey('ihbar_112') ?? false);
    final showMunicipalEditor =
        _draft.selectedPortals.any((id) => id != 'ihbar_112') ||
            !_draft.selectedPortals.contains('ihbar_112');
    final showParkingMunicipalityHint = tpl?.isParkingTemplate == true &&
        _draft.selectedPortals.any((id) {
          final p = widget.controller.portalRegistry.byId(id);
          return p != null &&
              (p.role == PortalRole.districtMunicipality ||
                  p.role == PortalRole.metropolitanMunicipality);
        });
    final observedAtLabel =
        'Olay zamanı: $obsText (${_observedAtManuallyEdited ? 'Elle seçildi' : (_observedAtFromExif ? 'EXIF' : (_observedAtFromPhotoAdd ? 'Fotoğraf ekleme anı' : 'Taslak açılışı'))})'
        '${!PlatformCapabilities.supportsOnDeviceAlpr ? ' • Web modunda plaka manuel eklenir' : ''}';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        ComposerStatusBanners(
          storageWarning: storageWarning,
          recoveredDraft: recovered,
          showMissingProfileBanner: !widget.controller.profile.hasValidTc &&
              PlatformCapabilities.supportsWebViewAutofill,
          onRestoreRecovered: () {
            if (recovered != null) _restoreSavedDraft(recovered);
          },
          onClearRecovered: () {
            _autosaveTimer?.cancel();
            _draftEpoch++;
            widget.controller.clearSavedDraft();
          },
        ),

        // 1. Kategori & Yaya Şablonu (Net Ana Kategori -> Alt Kategori Dropdown Hiyerarşisi)
        ComposerCategorySection(
          quickTemplates: widget.controller.mostUsedTemplates(limit: 4),
          allTemplates: widget.controller.templates,
          activeTemplate: tpl,
          selectedGroupId: _selectedGroupId,
          activeTemplateId: _draft.templateId,
          selectedSubOptionId: _draft.selectedSubOptionId,
          noteController: _noteCtrl,
          suggestedTemplate: _suggestedTemplate,
          onClearDraft: _initFreshDraft,
          onSelectTemplate: _selectTemplate,
          onSelectGroup: (groupId) async {
            final groupTemplates = widget.controller.templates
                .where(
                  (t) => t.groupIds.isEmpty || t.groupIds.contains(groupId),
                )
                .toList();
            final willSwitchTemplate = groupTemplates.isNotEmpty &&
                !groupTemplates.any((t) => t.id == _draft.templateId);
            if (willSwitchTemplate) {
              if (!await _confirmOverwriteManualTextIfNeeded()) return;
              setState(() => _selectedGroupId = groupId);
              await _selectTemplate(groupTemplates.first);
            } else {
              setState(() => _selectedGroupId = groupId);
            }
          },
          onSelectSubOption: (optId) async {
            if (!await _confirmOverwriteManualTextIfNeeded()) return;
            setState(() {
              _draft = _draft.copyWith(selectedSubOptionId: optId);
              _manualDescriptionEdited = false;
              _manual112Edited = false;
            });
            _refreshDerivedState(forceMunicipal: true, force112: true);
          },
          onNoteChanged: (val) {
            _draft = _draft.copyWith(userNote: val);
            _updateTemplateSuggestion();
            _refreshDerivedState();
          },
        ),

        // 2. Fotoğraf ve Plaka (Hatalı parkta araç/plaka zoom doğrulaması açılır)
        ComposerPhotoSection(
          template: tpl,
          photos: _photos,
          unverifiedPlates: _draft.unverifiedPlates,
          verifiedPlates:
              _draft.plateCandidates.where((c) => c.isVerified).toList(),
          vehicleController: _vehicleCtrl,
          observedAtLabel: observedAtLabel,
          isBusyPlate: _isBusyPlate,
          onPickCamera: () => _pickPhoto(ImageSource.camera),
          onPickGallery: () => _pickPhoto(ImageSource.gallery),
          onTapPhoto: (p) async {
            final epoch = _draftEpoch;
            final boxes = PlatformCapabilities.supportsOnDeviceAlpr
                ? await widget.controller.detectPlateBoxesFromPath(p.path)
                : const <DetectedPlateBox>[];
            if (mounted &&
                epoch == _draftEpoch &&
                _draft.photoPaths.contains(p.path)) {
              await _runInteractivePlateDialog(
                path: p.path,
                bytes: p.bytes!,
                boxes: boxes,
                epoch: epoch,
              );
            }
          },
          onRemovePhoto: (idx) {
            setState(() {
              final removedPath = _photos[idx].path;
              _photos.removeAt(idx);
              _draft = _draft.removePhotoPath(removedPath);
            });
            _refreshDerivedState();
          },
          onVerifyPlate: (canonical) {
            setState(() {
              _draft = _draft.verifyPlate(canonical);
            });
            _refreshDerivedState();
          },
          onRemovePlate: (canonical) {
            setState(() {
              _draft = _draft.removePlate(canonical);
            });
            _refreshDerivedState();
          },
          onAddManualPlate: _addManualPlateDialog,
          onVehicleChanged: (val) {
            _draft = _draft.copyWith(vehicleDescription: val);
            _refreshDerivedState();
          },
          onEditObservedAt: _pickObservedAt,
        ),

        // 3. Konum Bilgileri
        ComposerLocationSection(
          title: isIstanbul
              ? '3. Konum (${_draft.district.trim().isNotEmpty ? _draft.district.trim() : 'İstanbul'})'
              : '3. Konum (${_draft.city.trim()}${_draft.district.trim().isNotEmpty ? ' / ${_draft.district.trim()}' : ''})',
          isIstanbul: isIstanbul,
          isBusyLocation: _isBusyLocation,
          showOutsideDistrictWarning: isOutsideBesiktas,
          showOsmAttribution: widget.controller.profile.allowExternalGeocoding,
          district: _draft.district,
          resolvedIstanbulDistrict: _resolveIstanbulDistrict(_draft.district),
          neighborhood: _draft.neighborhood,
          neighborhoods: neighborhoods,
          availableStreets: _availableStreets,
          prioritizedStreets: isIstanbul
              ? widget.controller.recentStreetsFor(
                  district: _draft.district,
                  neighborhood: _draft.neighborhood,
                )
              : const [],
          isLoadingStreets: _isLoadingStreets,
          streetHelperText: streetHelperText,
          latitude: _draft.latitude,
          longitude: _draft.longitude,
          locationSource: _draft.locationSource,
          includeCoordinatesInText: _draft.includeCoordinatesInText,
          cityController: _cityCtrl,
          districtController: _districtCtrl,
          neighborhoodController: _neighborhoodCtrl,
          streetController: _streetCtrl,
          doorController: _doorCtrl,
          extraAddressController: _extraAddressCtrl,
          onDetectGps: () => _detectGpsLocation(),
          onCityChanged: (val) {
            final cityChanged =
                TurkishValidators.foldToAsciiUpper(_draft.city) !=
                    TurkishValidators.foldToAsciiUpper(val);
            final nextIsIstanbul =
                TurkishValidators.foldToAsciiUpper(val) == 'ISTANBUL';
            final nextDistrict = cityChanged
                ? (nextIsIstanbul ? 'BEŞİKTAŞ' : '')
                : _draft.district;
            final nextPortals = tpl != null
                ? widget.controller.portalRegistry.resolveDefaultPortalIds(
                    template: tpl,
                    city: val,
                    district: nextDistrict,
                  )
                : _draft.selectedPortals;
            setState(() {
              _userEditedAddress = true;
              _addressFromProfileDefault = false;
              if (cityChanged) {
                _districtCtrl.text = nextDistrict;
                _neighborhoodCtrl.clear();
                _streetCtrl.clear();
              }
              _draft = _draft.copyWith(
                city: val,
                district: nextDistrict,
                neighborhood: cityChanged ? '' : _draft.neighborhood,
                street: cityChanged ? '' : _draft.street,
                selectedPortals: nextPortals,
                clearCoordinates: cityChanged && _draft.city.isNotEmpty,
                locationSource: LocationSource.manual,
              );
              if (!nextIsIstanbul) {
                _availableStreets = const [];
                _isLoadingStreets = false;
              }
            });
            if (cityChanged && nextIsIstanbul) {
              _reloadStreetsFor(nextDistrict, '');
            }
            _refreshDerivedState();
          },
          onIstanbulDistrictChanged: (val) {
            final districtChanged =
                TurkishValidators.foldToAsciiUpper(_draft.district) !=
                    TurkishValidators.foldToAsciiUpper(val);
            final nextPortals = tpl != null
                ? widget.controller.portalRegistry.resolveDefaultPortalIds(
                    template: tpl,
                    city: _draft.city,
                    district: val,
                  )
                : _draft.selectedPortals;
            setState(() {
              _userEditedAddress = true;
              _addressFromProfileDefault = false;
              _districtCtrl.text = val;
              if (districtChanged) {
                _neighborhoodCtrl.clear();
                _streetCtrl.clear();
              }
              _draft = _draft.copyWith(
                district: val,
                neighborhood: districtChanged ? '' : _draft.neighborhood,
                street: districtChanged ? '' : _draft.street,
                selectedPortals: nextPortals,
                clearCoordinates: districtChanged && _draft.district.isNotEmpty,
                locationSource: LocationSource.manual,
              );
            });
            if (districtChanged) {
              _reloadStreetsFor(val, '');
            }
            _refreshDerivedState();
          },
          onFreeTextDistrictChanged: (val) {
            setState(() {
              _userEditedAddress = true;
              _addressFromProfileDefault = false;
              _draft = _draft.copyWith(
                district: val,
                selectedPortals: tpl != null && val.trim().isNotEmpty && _draft.city.trim().isNotEmpty
                    ? widget.controller.portalRegistry.resolveDefaultPortalIds(template: tpl, city: _draft.city, district: val)
                    : const <String>[],
                locationSource: LocationSource.manual,
              );
            });
            _refreshDerivedState();
          },
          onNeighborhoodChanged: (val) {
            setState(() {
              _userEditedAddress = true;
              _addressFromProfileDefault = false;
              // S-10: Preserve GPS coordinates & source on manual neighborhood edit.
              _draft = _draft.copyWith(
                neighborhood: val,
                locationSource: _draft.latitude != null
                    ? _draft.locationSource
                    : LocationSource.manual,
              );
            });
            if (isIstanbul) {
              _reloadStreetsFor(_draft.district, val);
            }
            _refreshDerivedState();
          },
          onStreetChanged: (val) {
            setState(() {
              _userEditedAddress = true;
              _addressFromProfileDefault = false;
              // S-10: Preserve GPS coordinates & source on manual street edit.
              _draft = _draft.copyWith(
                street: val,
                locationSource: _draft.latitude != null
                    ? _draft.locationSource
                    : LocationSource.manual,
              );
            });
            _refreshDerivedState();
          },
          onDoorChanged: (val) {
            _userEditedAddress = true;
            _addressFromProfileDefault = false;
            _draft = _draft.copyWith(doorNo: val);
            _refreshDerivedState();
          },
          onExtraAddressChanged: (val) {
            _userEditedAddress = true;
            _addressFromProfileDefault = false;
            _draft = _draft.copyWith(extraAddress: val);
            _refreshDerivedState();
          },
          onToggleIncludeCoordinates: (val) {
            setState(() {
              _draft = _draft.copyWith(includeCoordinatesInText: val);
            });
            _refreshDerivedState();
          },
          onClearCoordinates: () {
            setState(() {
              _draft = _draft.copyWith(
                clearCoordinates: true,
                includeCoordinatesInText: false,
                locationSource: LocationSource.manual,
              );
            });
            _refreshDerivedState();
          },
        ),

        // 4. Önceki Şikayetlere Atıf (yalnızca açık/devam eden kayıtlar)
        ComposerHistoryCitationSection(
          relatedHistory: _relatedHistory,
          referencedRecordIds: _draft.referencedRecordIds,
          onToggleRecord: (recordId, checked) async {
            if (!await _confirmOverwriteManualTextIfNeeded()) return;
            final next = List<String>.from(_draft.referencedRecordIds);
            if (checked) {
              if (!next.contains(recordId)) next.add(recordId);
            } else {
              next.remove(recordId);
            }
            setState(() {
              _draft = _draft.copyWith(referencedRecordIds: next);
              _manualDescriptionEdited = false;
            });
            _refreshDerivedState(forceMunicipal: true);
          },
        ),

        // 5. Dilekçe Metni & Hedef Kurumlar
        ComposerSubmissionSection(
          template: tpl,
          availablePortals: availablePortals,
          selectedPortalIds: _draft.selectedPortals,
          descriptionController: _descriptionCtrl,
          ihbar112Controller: _ihbar112Ctrl,
          show112Editor: show112Editor,
          showMunicipalEditor: showMunicipalEditor,
          showParkingMunicipalityHint: showParkingMunicipalityHint,
          onlyWhatsAppSelected: onlyWhatsAppSelected,
          onRefreshText: () async {
            final ok = await _confirmOverwriteManualTextIfNeeded(
              title: 'Metni Şablondan Yenile',
              confirmLabel: 'Yenile',
            );
            if (!ok) return;
            setState(() {
              _manualDescriptionEdited = false;
              _manual112Edited = false;
            });
            _refreshDerivedState(forceMunicipal: true, force112: true);
          },
          on112TextChanged: (val) {
            setState(() {
              _manual112Edited = true;
              final nextMap =
                  Map<String, String>.from(_draft.portalDescriptions)
                    ..['ihbar_112'] = val;
              _draft = _draft.copyWith(portalDescriptions: nextMap);
            });
            _scheduleAutosave();
          },
          onMunicipalTextChanged: (val) {
            setState(() {
              _manualDescriptionEdited = true;
              final nextMap =
                  Map<String, String>.from(_draft.portalDescriptions);
              for (final id in _draft.selectedPortals) {
                if (id != 'ihbar_112') nextMap[id] = val;
              }
              _draft = _draft.copyWith(
                renderedDescription: val,
                portalDescriptions: nextMap,
              );
            });
            _scheduleAutosave();
          },
          onTogglePortal: (portalId, selected) {
            final next = List<String>.from(_draft.selectedPortals);
            if (selected) {
              if (!next.contains(portalId)) next.add(portalId);
            } else {
              next.remove(portalId);
            }
            setState(() {
              _draft = _draft.copyWith(selectedPortals: next);
            });
          },
          onSubmit: _openSubmission,
        ),
      ],
    );
  }
}
