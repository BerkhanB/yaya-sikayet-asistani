import 'dart:async';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../core/geo/geo_utils.dart';
import '../../core/geo/turkish_cities.dart';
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
import '../shared/searchable_option_field.dart';
import '../submission/portal_submission_factory.dart';
import '../submission/portal_submission_result.dart';
import 'plate_verification_dialog.dart';

class _AttachedPhoto {
  final String path;
  final Uint8List? bytes;

  const _AttachedPhoto({required this.path, this.bytes});
}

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
  final List<_AttachedPhoto> _photos = [];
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
    final loadedPhotos = <_AttachedPhoto>[];
    for (final p in saved.photoPaths) {
      final bytes = await readLocalFileBytes(p);
      if (bytes != null) {
        loadedPhotos.add(_AttachedPhoto(path: p, bytes: bytes));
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
      _photos.add(_AttachedPhoto(path: path, bytes: bytes));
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

    final hasResolvedText =
        addr.neighborhood.trim().isNotEmpty || addr.street.trim().isNotEmpty;
    final clearProfileHomeAddress =
        !hasResolvedText && _addressFromProfileDefault;
    final nextCity =
        hasResolvedText && addr.city.isNotEmpty ? addr.city : _draft.city;
    final nextIsIstanbul =
        TurkishValidators.foldToAsciiUpper(nextCity) == 'ISTANBUL';
    final nextDistrict = hasResolvedText && addr.district.isNotEmpty
        ? (nextIsIstanbul
            ? (_resolveIstanbulDistrict(addr.district) ?? addr.district)
            : addr.district)
        : _draft.district;
    final tpl = _activeTemplate;
    final nextPortals = (hasResolvedText &&
            tpl != null &&
            (TurkishValidators.foldToAsciiUpper(nextCity) !=
                    TurkishValidators.foldToAsciiUpper(_draft.city) ||
                TurkishValidators.foldToAsciiUpper(nextDistrict) !=
                    TurkishValidators.foldToAsciiUpper(_draft.district)))
        ? widget.controller.portalRegistry.resolveDefaultPortalIds(
            template: tpl,
            city: nextCity,
            district: nextDistrict,
          )
        : _draft.selectedPortals;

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
      if (hasResolvedText || clearProfileHomeAddress) {
        _cityCtrl.text = _draft.city;
        _districtCtrl.text = _draft.district;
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

    // S-16: Validate mandatory profile & location fields before launching portals.
    final missingFields = widget.controller.profile.missingFieldsFor(
      portals: portals,
      draft: finalDraft,
      isWeb: PlatformCapabilities.isWeb,
    );
    if (missingFields.isNotEmpty) {
      if (!mounted) return;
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
    String recoveredAgeText = '';
    if (recovered != null) {
      final mins = DateTime.now().difference(recovered.savedAt).inMinutes;
      if (mins < 1) {
        recoveredAgeText = 'az önce';
      } else if (mins < 60) {
        recoveredAgeText = '$mins dk önce';
      } else {
        recoveredAgeText = '${(mins / 60).floor()} saat önce';
      }
    }

    final storageWarning = widget.controller.storageWarning;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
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
                    'Yarım kalan şikayete devam etmek ister misiniz? ($recoveredAgeText)',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: () => _restoreSavedDraft(recovered),
                        icon: const Icon(Icons.restore, size: 18),
                        label: const Text('Devam Et'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () {
                          _autosaveTimer?.cancel();
                          _draftEpoch++;
                          widget.controller.clearSavedDraft();
                        },
                        child: const Text('Temizle'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (!widget.controller.profile.hasValidTc &&
            PlatformCapabilities.supportsWebViewAutofill)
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

        // 1. Kategori & Yaya Şablonu (Net Ana Kategori -> Alt Kategori Dropdown Hiyerarşisi)
        _SectionCard(
          title: '1. Kategori & Şikayet Konusu',
          trailing: TextButton(
            onPressed: _initFreshDraft,
            child: const Text('Temizle'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Hızlı tek satır yatay kısayol
              Text(
                'Hızlı Seçim (Sık Kullanılanlar)',
                style: Theme.of(context).textTheme.labelSmall,
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: widget.controller
                      .mostUsedTemplates(limit: 4)
                      .map((t) {
                    final selected = t.id == _draft.templateId;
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
                        onPressed: () => _selectTemplate(t),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 14),

              // Ana Kategori Dropdown
              DropdownButtonFormField<String>(
                key: ValueKey('grp_$_selectedGroupId'),
                initialValue: kTemplateGroups.any((g) => g.id == _selectedGroupId)
                    ? _selectedGroupId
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
                        child: Text(
                          g.title,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (groupId) async {
                  if (groupId == null) return;
                  final groupTemplates = widget.controller.templates
                      .where(
                        (t) =>
                            t.groupIds.isEmpty || t.groupIds.contains(groupId),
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
              ),
              const SizedBox(height: 10),

              // Alt Kategori (Şikayet Konusu) Dropdown — girintili ve görsel olarak bağlı
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Builder(
                  builder: (_) {
                    final filtered = widget.controller.templates
                        .where(
                          (t) =>
                              t.groupIds.isEmpty ||
                              t.groupIds.contains(_selectedGroupId),
                        )
                        .toList();
                    final currentSubId =
                        filtered.any((t) => t.id == _draft.templateId)
                            ? _draft.templateId
                            : (filtered.isNotEmpty ? filtered.first.id : null);
                    return DropdownButtonFormField<String>(
                      key: ValueKey('tpl_${_selectedGroupId}_$currentSubId'),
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
                              child: Text(
                                t.title,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (tplId) {
                        if (tplId == null) return;
                        final found = widget.controller.templateById(tplId);
                        if (found != null) _selectTemplate(found);
                      },
                    );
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
                          final activeOpt = tpl
                                  .resolveSubOption(_draft.selectedSubOptionId)
                                  ?.id ==
                              opt.id;
                          return ChoiceChip(
                            label: Text(opt.label),
                            selected: activeOpt,
                            onSelected: (_) async {
                              if (activeOpt) return;
                              if (!await _confirmOverwriteManualTextIfNeeded()) {
                                return;
                              }
                              setState(() {
                                _draft = _draft.copyWith(
                                  selectedSubOptionId: opt.id,
                                );
                                _manualDescriptionEdited = false;
                                _manual112Edited = false;
                              });
                              _refreshDerivedState(
                                forceMunicipal: true,
                                force112: true,
                              );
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
                controller: _noteCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Kısa notunuz (opsiyonel — otomatik konu önerir)',
                  hintText:
                      'Örn: Kaldırıma araç park etmiş, yaya geçişi kapanmış',
                  border: OutlineInputBorder(),
                ),
                onChanged: (val) {
                  _draft = _draft.copyWith(userNote: val);
                  _updateTemplateSuggestion();
                  _refreshDerivedState();
                },
              ),
              if (_suggestedTemplate != null) ...[
                const SizedBox(height: 8),
                ActionChip(
                  avatar: const Icon(Icons.lightbulb_outline, size: 18),
                  label: Text(
                    'Önerilen konu: ${_suggestedTemplate!.template.shortTitle} (Uygula)',
                  ),
                  onPressed: () =>
                      _selectTemplate(_suggestedTemplate!.template),
                ),
              ],
            ],
          ),
        ),

        // 2. Fotoğraf ve Plaka (Hatalı parkta araç/plaka zoom doğrulaması açılır)
        _SectionCard(
          title: '2. Fotoğraf & Plaka',
          trailing: _isBusyPlate
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (tpl?.requiresPlate == true && _photos.isEmpty)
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
                      onPressed: () => _pickPhoto(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: const Text('Fotoğraf Çek'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickPhoto(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Galeriden Seç'),
                    ),
                  ),
                ],
              ),
              if (_photos.isNotEmpty) ...[
                const SizedBox(height: 10),
                SizedBox(
                  height: 76,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _photos.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final p = _photos[idx];
                      return Stack(
                        children: [
                          InkWell(
                            onTap: p.bytes == null
                                ? null
                                : () async {
                                    final epoch = _draftEpoch;
                                    final boxes = PlatformCapabilities
                                            .supportsOnDeviceAlpr
                                        ? await widget.controller
                                            .detectPlateBoxesFromPath(p.path)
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
                              onTap: () {
                                setState(() {
                                  final removedPath = _photos[idx].path;
                                  _photos.removeAt(idx);
                                  _draft = _draft.removePhotoPath(removedPath);
                                });
                                _refreshDerivedState();
                              },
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
                  ..._draft.unverifiedPlates.map(
                    (cand) => InputChip(
                      avatar: const Icon(Icons.help_outline, size: 16),
                      backgroundColor: Colors.amber.withValues(alpha: 0.25),
                      label: Text('Onayla: ${cand.plate}'),
                      onPressed: () {
                        setState(() {
                          _draft = _draft.verifyPlate(cand.canonical);
                        });
                        _refreshDerivedState();
                      },
                      onDeleted: () {
                        setState(() {
                          _draft = _draft.removePlate(cand.canonical);
                        });
                      },
                    ),
                  ),
                  ..._draft.plateCandidates
                      .where((c) => c.isVerified)
                      .map(
                        (cand) => InputChip(
                          avatar: const Icon(Icons.verified_outlined, size: 16),
                          label: Text(cand.plate),
                          onDeleted: () {
                            setState(() {
                              _draft = _draft.removePlate(cand.canonical);
                            });
                            _refreshDerivedState();
                          },
                        ),
                      ),
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 16),
                    label: const Text('Plaka Ekle'),
                    onPressed: _addManualPlateDialog,
                  ),
                ],
              ),
              if (tpl?.requiresPlate == true) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _vehicleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Araç marka / renk (opsiyonel — 112 ihbarı için)',
                    hintText: 'Örn: Beyaz Renault Megane',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (val) {
                    _draft = _draft.copyWith(vehicleDescription: val);
                    _refreshDerivedState();
                  },
                ),
              ],
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Olay zamanı: $obsText (${_observedAtManuallyEdited ? 'Elle seçildi' : (_observedAtFromExif ? 'EXIF' : (_observedAtFromPhotoAdd ? 'Fotoğraf ekleme anı' : 'Taslak açılışı'))})'
                        '${!PlatformCapabilities.supportsOnDeviceAlpr ? ' • Web modunda plaka manuel eklenir' : ''}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    TextButton.icon(
                      key: const ValueKey('edit_observed_at_btn'),
                      onPressed: _pickObservedAt,
                      icon: const Icon(Icons.edit_calendar_outlined, size: 16),
                      label: const Text('Değiştir'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // 3. Konum Bilgileri
        _SectionCard(
          title: isIstanbul
              ? '3. Konum (${_draft.district.trim().isNotEmpty ? _draft.district.trim() : 'İstanbul'})'
              : '3. Konum (${_draft.city.trim()}${_draft.district.trim().isNotEmpty ? ' / ${_draft.district.trim()}' : ''})',
          trailing: _isBusyLocation
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : TextButton.icon(
                  onPressed: () => _detectGpsLocation(),
                  icon: const Icon(Icons.my_location, size: 18),
                  label: const Text('GPS Bul'),
                ),
          child: Column(
            children: [
              if (isOutsideBesiktas)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Uyarı: Konum "${_draft.district}" ilçesini gösteriyor; seçili ilçe belediyesi bu sınırların dışında kalıyor.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              SearchableOptionField(
                controller: _cityCtrl,
                dropdownButtonKey:
                    const ValueKey('composer_city_dropdown_btn'),
                labelText: 'İl *',
                hintText: 'İl seçin veya yazın',
                options: kTurkishCities,
                pickerTitle: 'İl Seç',
                pickerSearchHint: 'İl ara...',
                onChanged: (val) {
                  final cityChanged =
                      TurkishValidators.foldToAsciiUpper(_draft.city) !=
                          TurkishValidators.foldToAsciiUpper(val);
                  final nextIsIstanbul =
                      TurkishValidators.foldToAsciiUpper(val) == 'ISTANBUL';
                  final nextDistrict = cityChanged
                      ? (nextIsIstanbul ? 'BEŞİKTAŞ' : '')
                      : _draft.district;
                  final nextPortals = tpl != null
                      ? widget.controller.portalRegistry
                          .resolveDefaultPortalIds(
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
                      clearCoordinates: cityChanged,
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
              ),
              const SizedBox(height: 10),
              if (isIstanbul)
                DropdownButtonFormField<String>(
                  key: ValueKey('dist_${_draft.district}'),
                  initialValue: _resolveIstanbulDistrict(_draft.district),
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'İlçe *',
                    border: OutlineInputBorder(),
                  ),
                  items: kIstanbulDistricts
                      .map(
                        (d) => DropdownMenuItem(value: d, child: Text(d)),
                      )
                      .toList(),
                  onChanged: (val) {
                    if (val == null) return;
                    final districtChanged =
                        TurkishValidators.foldToAsciiUpper(_draft.district) !=
                            TurkishValidators.foldToAsciiUpper(val);
                    final nextPortals = tpl != null
                        ? widget.controller.portalRegistry
                            .resolveDefaultPortalIds(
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
                        neighborhood:
                            districtChanged ? '' : _draft.neighborhood,
                        street: districtChanged ? '' : _draft.street,
                        selectedPortals: nextPortals,
                        clearCoordinates: true,
                        locationSource: LocationSource.manual,
                      );
                    });
                    if (districtChanged) {
                      _reloadStreetsFor(val, '');
                    }
                    _refreshDerivedState();
                  },
                )
              else
                TextField(
                  key: const ValueKey('composer_district_text_field'),
                  controller: _districtCtrl,
                  decoration: const InputDecoration(
                    labelText: 'İlçe *',
                    hintText: 'Örn: Çankaya',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (val) {
                    setState(() {
                      _userEditedAddress = true;
                      _addressFromProfileDefault = false;
                      _draft = _draft.copyWith(
                        district: val,
                        locationSource: LocationSource.manual,
                      );
                    });
                    _refreshDerivedState();
                  },
                ),
              const SizedBox(height: 10),
              SearchableOptionField(
                controller: _neighborhoodCtrl,
                dropdownButtonKey:
                    const ValueKey('composer_neighborhood_dropdown_btn'),
                labelText: 'Mahalle *',
                hintText: neighborhoods.isNotEmpty
                    ? 'Listeden seçin veya yazın'
                    : 'Örn: Caferağa veya Moda',
                options: neighborhoods,
                pickerTitle: _draft.district.trim().isNotEmpty
                    ? '${_draft.district.trim()} — Mahalle Seç'
                    : 'Mahalle Seç',
                pickerSearchHint: 'Mahalle ara veya yaz...',
                onChanged: (val) {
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
              ),
              const SizedBox(height: 10),
              SearchableOptionField(
                controller: _streetCtrl,
                dropdownButtonKey:
                    const ValueKey('composer_street_dropdown_btn'),
                labelText: 'Cadde / Sokak',
                hintText: 'Örn: Büyükdere Cd veya Bağdat Cd',
                helperText: streetHelperText,
                options: isIstanbul ? _availableStreets : const [],
                prioritizedOptions: isIstanbul
                    ? widget.controller.recentStreetsFor(
                        district: _draft.district,
                        neighborhood: _draft.neighborhood,
                      )
                    : const [],
                isLoadingOptions: isIstanbul && _isLoadingStreets,
                pickerTitle: _draft.neighborhood.trim().isNotEmpty
                    ? '${_draft.neighborhood.trim()} — Cadde / Sokak'
                    : '${_draft.district.trim()} — Cadde / Sokak',
                pickerSearchHint: 'Cadde / sokak ara (örn. büyükdere cd)...',
                onChanged: (val) {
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
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 1,
                    child: TextField(
                      controller: _doorCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Kapı No',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (val) {
                        _userEditedAddress = true;
                        _addressFromProfileDefault = false;
                        _draft = _draft.copyWith(doorNo: val);
                        _refreshDerivedState();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _extraAddressCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Ek Adres / Tarif',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (val) {
                        _userEditedAddress = true;
                        _addressFromProfileDefault = false;
                        _draft = _draft.copyWith(extraAddress: val);
                        _refreshDerivedState();
                      },
                    ),
                  ),
                ],
              ),
              if (_draft.latitude != null && _draft.longitude != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Koordinat (${_draft.locationSource.name.toUpperCase()}): '
                        '${_draft.latitude!.toStringAsFixed(5)}, ${_draft.longitude!.toStringAsFixed(5)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(width: 4),
                    FilterChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('Metne GPS ekle'),
                      selected: _draft.includeCoordinatesInText,
                      onSelected: (val) {
                        setState(() {
                          _draft = _draft.copyWith(
                            includeCoordinatesInText: val,
                          );
                        });
                        _refreshDerivedState();
                      },
                    ),
                    IconButton(
                      key: const ValueKey('clear_coords_btn'),
                      tooltip: 'Koordinatı temizle',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.location_off_outlined, size: 18),
                      onPressed: () {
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
                  ],
                ),
              ],
            ],
          ),
        ),

        // 4. Önceki Şikayetlere Atıf (yalnızca açık/devam eden kayıtlar)
        if (_relatedHistory.isNotEmpty)
          _SectionCard(
            title: '4. İlgili Açık Geçmiş Şikayetler (${_relatedHistory.length})',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Seçtiğiniz açık kayıtlar kurum ve takip numarasıyla dilekçeye eklenir:',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                ..._relatedHistory.map((m) {
                  final checked =
                      _draft.referencedRecordIds.contains(m.record.id);
                  final track = m.record.trackingNumber.isNotEmpty
                      ? ' • Takip: ${m.record.trackingNumber}'
                      : '';
                  return CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: checked,
                    title:
                        Text('${m.record.formattedDate} — ${m.reasonLabel}$track'),
                    subtitle: Text(
                      '${m.record.templateTitle} (${m.record.shortLocation})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onChanged: (val) async {
                      if (!await _confirmOverwriteManualTextIfNeeded()) return;
                      final next = List<String>.from(_draft.referencedRecordIds);
                      if (val == true) {
                        if (!next.contains(m.record.id)) next.add(m.record.id);
                      } else {
                        next.remove(m.record.id);
                      }
                      setState(() {
                        _draft = _draft.copyWith(referencedRecordIds: next);
                        _manualDescriptionEdited = false;
                      });
                      _refreshDerivedState(forceMunicipal: true);
                    },
                  );
                }),
              ],
            ),
          ),

        // 5. Dilekçe Metni & Hedef Kurumlar
        _SectionCard(
          title: '5. Dilekçe Metni & Hedef Kurumlar',
          trailing: TextButton.icon(
            onPressed: () async {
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
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Yenile'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_draft.selectedPortals.contains('ihbar_112') &&
                  (tpl?.portalBodyTemplates.containsKey('ihbar_112') ??
                      false)) ...[
                TextField(
                  controller: _ihbar112Ctrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText:
                        '112 İhbar Web Metni (${_ihbar112Ctrl.text.trim().length}/3000 karakter)',
                    helperText: _ihbar112Ctrl.text.trim().length < 50
                        ? '112 için en az 50 karakter gerekir'
                        : (_ihbar112Ctrl.text.trim().length > 3000
                            ? '112 için en fazla 3000 karakter olabilir'
                            : null),
                  ),
                  onChanged: (val) {
                    setState(() {
                      _manual112Edited = true;
                      final nextMap =
                          Map<String, String>.from(_draft.portalDescriptions)
                            ..['ihbar_112'] = val;
                      _draft = _draft.copyWith(portalDescriptions: nextMap);
                    });
                    _scheduleAutosave();
                  },
                ),
                if (_draft.selectedPortals.any((id) => id != 'ihbar_112'))
                  const SizedBox(height: 12),
              ],
              if (_draft.selectedPortals.any((id) => id != 'ihbar_112') ||
                  !_draft.selectedPortals.contains('ihbar_112'))
                TextField(
                  controller: _descriptionCtrl,
                  maxLines: 7,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText:
                        'Belediye Açıklaması (${_descriptionCtrl.text.trim().length}/2000 karakter)',
                    helperText: _descriptionCtrl.text.trim().length < 10
                        ? 'En az 10 karakter gerekir'
                        : (_descriptionCtrl.text.trim().length > 2000
                            ? 'En fazla 2000 karakter olabilir'
                            : null),
                  ),
                  onChanged: (val) {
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
                ),
              const SizedBox(height: 12),
              Text(
                'Hedef Kurumlar (${tpl?.municipalContentType ?? 'ŞİKAYET'}):',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: (tpl == null
                        ? widget.controller.portalRegistry
                            .forLocation(city: _draft.city, district: _draft.district)
                        : widget.controller.portalRegistry.availablePortalsFor(
                            template: tpl,
                            city: _draft.city,
                            district: _draft.district,
                          ))
                    .map((portal) {
                  final selected = _draft.selectedPortals.contains(portal.id);
                  final hasSms = portal.verificationMode ==
                          PortalVerificationMode.recaptchaAndSmsOtp ||
                      portal.verificationMode ==
                          PortalVerificationMode.imageCaptchaAndSmsOtp ||
                      portal.verificationMode == PortalVerificationMode.smsOtp;
                  return FilterChip(
                    avatar: portal.isWhatsAppChannel
                        ? const Icon(Icons.chat_outlined, size: 16)
                        : (portal.authMode == PortalAuthMode.edevletManual
                            ? const Icon(
                                Icons.account_balance_outlined,
                                size: 16,
                              )
                            : (hasSms
                                ? const Icon(Icons.sms_outlined, size: 16)
                                : null)),
                    label: Text(portal.displayName),
                    selected: selected,
                    onSelected: (val) {
                      final next = List<String>.from(_draft.selectedPortals);
                      if (val) {
                        if (!next.contains(portal.id)) next.add(portal.id);
                      } else {
                        next.remove(portal.id);
                      }
                      setState(() {
                        _draft = _draft.copyWith(selectedPortals: next);
                      });
                    },
                  );
                }).toList(),
              ),
              if (tpl?.isParkingTemplate == true &&
                  _draft.selectedPortals.any((id) {
                    final p = widget.controller.portalRegistry.byId(id);
                    return p != null &&
                        (p.role == PortalRole.districtMunicipality ||
                            p.role == PortalRole.metropolitanMunicipality);
                  })) ...[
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
              Builder(
                builder: (_) {
                  final selectedAdapters = _draft.selectedPortals
                      .map(widget.controller.portalRegistry.byId)
                      .whereType<PortalAdapter>()
                      .toList();
                  final onlyWhatsApp = selectedAdapters.isNotEmpty &&
                      selectedAdapters.every((p) => p.isWhatsAppChannel);
                  return SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _openSubmission,
                      icon: Icon(
                        onlyWhatsApp
                            ? Icons.chat_outlined
                            : (PlatformCapabilities.supportsWebViewAutofill
                                ? Icons.send_to_mobile
                                : Icons.open_in_new),
                      ),
                      label: Text(
                        onlyWhatsApp
                            ? 'WhatsApp ile Gönder'
                            : (PlatformCapabilities.supportsWebViewAutofill
                                ? 'Portalı Aç ve Otomatik Doldur'
                                : 'Kopyala ve Portalı Aç (Web Modu)'),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final Widget child;

  const _SectionCard({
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
