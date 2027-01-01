import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/validators/turkish_validators.dart';
import '../data/alpr/plate_recognition_factory.dart';
import '../data/enhancers/passthrough_enhancer.dart';
import '../data/geo/geocoding_service_impl.dart';
import '../data/geo/istanbul_address_directory.dart';
import '../data/history/history_matcher.dart';
import '../data/share/share_intake_factory.dart';
import '../data/storage/aes_gcm_cipher.dart';
import '../data/storage/address_alias_repository.dart';
import '../data/storage/consent_memory_repository.dart';
import '../data/storage/incident_photo_store_factory.dart';
import '../data/storage/local_draft_repository.dart';
import '../data/storage/local_history_repository.dart';
import '../data/storage/local_profile_repository.dart';
import '../data/storage/secure_kv_store.dart';
import '../data/storage/street_list_repository.dart';
import '../data/storage/webview_data_cleaner_factory.dart';
import '../data/templates/keyword_template_matcher.dart';
import '../data/templates/template_engine.dart';
import '../domain/models/address_alias.dart';
import '../domain/models/complaint_draft.dart';
import '../domain/models/complaint_record.dart';
import '../domain/models/complaint_template.dart';
import '../domain/models/street_list.dart';
import '../domain/models/user_profile.dart';
import '../domain/services/service_interfaces.dart';
import '../portals/portal_registry.dart';
import 'app_icon_settings.dart';
import 'theme_settings.dart';

class PhotoExifAnalysis {
  final DateTime? takenAt;
  final ResolvedAddress? address;

  const PhotoExifAnalysis({this.takenAt, this.address});
}

class WipeLocalDataResult {
  final List<String> failedSteps;

  const WipeLocalDataResult({this.failedSteps = const []});

  bool get isComplete => failedSteps.isEmpty;
}

class AppController extends ChangeNotifier {
  final SecureKeyValueStore secureStore;
  final AesGcmCipher? cipher;
  final ProfileRepository profileRepo;
  final HistoryRepository historyRepo;
  final LocalDraftRepository draftRepo;
  final ConsentMemoryRepository consentRepo;
  final AddressAliasRepository addressAliasRepo;
  final StreetListRepository streetListRepo;
  final PlatformIncidentPhotoStore photoStore;
  final Future<void> Function() webViewDataCleaner;
  final TemplateEngine templateEngine;
  final TemplateMatcherService templateMatcher;
  final TextEnhancerService textEnhancer;
  final PlateRecognitionService plateService;
  final GeocodingService geocodingService;
  final IstanbulAddressDirectory addressDirectory;
  final ShareIntakeService shareIntakeService;
  final PortalRegistry portalRegistry;
  final ThemeSettings theme = ThemeSettings();
  final AppIconSettings appIcon = AppIconSettings();

  static const _introSeenKey = 'intro_seen';

  bool isInitialized = false;

  /// The user has not yet closed the short explanation on the start screen.
  bool showsIntro = false;
  String? initError;
  String? lastPhotoPersistWarning;
  UserProfile profile = const UserProfile();
  List<ComplaintTemplate> templates = const [];
  List<String> besiktasNeighborhoods = const [];
  List<ComplaintRecord> history = const [];
  List<ConsentApprovalRecord> consentApprovals = const [];

  /// Address names the user has approved on this phone.
  List<AddressAlias> addressAliases = const [];
  SavedDraftEntry? pendingRecoveredDraft;

  List<String> pendingSharedPhotos = const [];
  StreamSubscription<List<String>>? _shareSub;
  int _draftSaveGeneration = 0;
  int _draftClearGeneration = 0;
  int _dataWipeEpoch = 0;
  bool _isWipingLocalData = false;
  bool _draftQueueBusy = false;
  final List<Completer<void>> _draftQueueWaiters = <Completer<void>>[];

  /// Monotonically increments on every [wipeAllLocalData] so mounted screens
  /// (e.g. an open complaint) immediately drop their in-memory state.
  int get dataWipeEpoch => _dataWipeEpoch;

  /// True while [wipeAllLocalData] is running; blocks new autosaves until complete.
  bool get isWipingLocalData => _isWipingLocalData;

  Future<T> _enqueueDraftOp<T>(Future<T> Function() op) async {
    if (_draftQueueBusy) {
      final waiter = Completer<void>();
      _draftQueueWaiters.add(waiter);
      await waiter.future;
    }
    _draftQueueBusy = true;
    try {
      return await op();
    } finally {
      if (_draftQueueWaiters.isNotEmpty) {
        _draftQueueWaiters.removeAt(0).complete();
      } else {
        _draftQueueBusy = false;
      }
    }
  }

  /// Non-null when encrypted storage could not be decrypted on startup or read.
  /// Surfaced to the UI so data loss or keystore failures are never silent.
  String? get storageWarning {
    final warnings = <String>[];
    if (profileRepo is LocalProfileRepository) {
      final err = (profileRepo as LocalProfileRepository).lastError;
      if (err != null && err.isNotEmpty) warnings.add(err);
    }
    if (historyRepo is LocalHistoryRepository) {
      final err = (historyRepo as LocalHistoryRepository).lastError;
      if (err != null && err.isNotEmpty) warnings.add(err);
    }
    final draftErr = draftRepo.lastError;
    if (draftErr != null && draftErr.isNotEmpty) warnings.add(draftErr);
    final consentErr = consentRepo.lastError;
    if (consentErr != null && consentErr.isNotEmpty) warnings.add(consentErr);
    if (addressAliasRepo.lastError case final error?) warnings.add(error);
    if (streetListRepo.lastError case final error?) warnings.add(error);
    if (warnings.isEmpty) return null;
    return warnings.join('\n');
  }

  AppController._internal({
    required this.secureStore,
    this.cipher,
    required this.profileRepo,
    required this.historyRepo,
    required this.draftRepo,
    required this.consentRepo,
    required this.addressAliasRepo,
    required this.streetListRepo,
    required this.photoStore,
    required this.webViewDataCleaner,
    required this.templateEngine,
    required this.templateMatcher,
    required this.textEnhancer,
    required this.plateService,
    required this.geocodingService,
    required this.addressDirectory,
    required this.shareIntakeService,
    required this.portalRegistry,
  });

  factory AppController({
    SecureKeyValueStore? secureStore,
    ProfileRepository? profileRepo,
    HistoryRepository? historyRepo,
    LocalDraftRepository? draftRepo,
    ConsentMemoryRepository? consentRepo,
    AddressAliasRepository? addressAliasRepo,
    StreetListRepository? streetListRepo,
    PlatformIncidentPhotoStore? photoStore,
    Future<void> Function()? webViewDataCleaner,
    TemplateEngine? templateEngine,
    TemplateMatcherService? templateMatcher,
    TextEnhancerService? textEnhancer,
    PlateRecognitionService? plateService,
    GeocodingService? geocodingService,
    IstanbulAddressDirectory? addressDirectory,
    ShareIntakeService? shareIntakeService,
    PortalRegistry? portalRegistry,
  }) {
    final store = secureStore ?? FlutterSecureStorageKvStore();
    final cipher = AesGcmCipher(store);
    return AppController._internal(
      secureStore: store,
      cipher: cipher,
      profileRepo:
          profileRepo ?? LocalProfileRepository(secureStore: store, cipher: cipher),
      historyRepo:
          historyRepo ?? LocalHistoryRepository(secureStore: store, cipher: cipher),
      draftRepo:
          draftRepo ?? LocalDraftRepository(secureStore: store, cipher: cipher),
      consentRepo: consentRepo ??
          ConsentMemoryRepository(secureStore: store, cipher: cipher),
      addressAliasRepo: addressAliasRepo ??
          AddressAliasRepository(secureStore: store, cipher: cipher),
      streetListRepo: streetListRepo ??
          StreetListRepository(secureStore: store, cipher: cipher),
      photoStore: photoStore ?? PlatformIncidentPhotoStore(),
      webViewDataCleaner:
          webViewDataCleaner ?? (() => PlatformWebViewDataCleaner().clearAll()),
      templateEngine: templateEngine ?? TemplateEngine(),
      templateMatcher: templateMatcher ?? KeywordTemplateMatcher(),
      textEnhancer: textEnhancer ?? const PassthroughEnhancer(),
      plateService: plateService ?? PlatformPlateRecognitionService(),
      geocodingService: geocodingService ?? FreeGeocodingService(),
      addressDirectory: addressDirectory ?? IstanbulAddressDirectory(),
      shareIntakeService: shareIntakeService ?? PlatformShareIntakeService(),
      portalRegistry: portalRegistry ?? PortalRegistry(),
    );
  }

  Future<void> initialize() async {
    initError = null;
    try {
      await theme.load();
      await appIcon.load();
      final prefs = await SharedPreferences.getInstance();
      showsIntro = !(prefs.getBool(_introSeenKey) ?? false);
      final results = await Future.wait([
        profileRepo.load(),
        templateEngine.loadTemplates(),
        templateEngine.loadBesiktasNeighborhoods(),
        historyRepo.loadAll(),
        draftRepo.loadIfFresh(),
        addressDirectory.loadNeighborhoods(),
        consentRepo.loadAll(),
        addressAliasRepo.loadAll(),
        addressDirectory.loadKnownNames(),
        addressDirectory.loadMainRoads(),
        streetListRepo.loadAll(),
      ]);

      profile = results[0] as UserProfile;
      templates = results[1] as List<ComplaintTemplate>;
      besiktasNeighborhoods = results[2] as List<String>;
      history = results[3] as List<ComplaintRecord>;
      pendingRecoveredDraft = results[4] as SavedDraftEntry?;
      consentApprovals = results[6] as List<ConsentApprovalRecord>;
      addressAliases = results[7] as List<AddressAlias>;
      addressDirectory.learned = results[10] as List<StreetList>;

      final defaultDist = profile.defaultDistrict.trim().isNotEmpty
          ? profile.defaultDistrict
          : 'BEŞİKTAŞ';
      await addressDirectory.loadDistrictStreets(defaultDist);

      if (shareIntakeService.isSupported) {
        final initialPhotos =
            await shareIntakeService.getInitialSharedPhotoPaths();
        if (initialPhotos.isNotEmpty) {
          pendingSharedPhotos = initialPhotos;
        }
        _shareSub?.cancel();
        _shareSub = shareIntakeService.sharedPhotoPathsStream.listen((paths) {
          if (paths.isNotEmpty) {
            pendingSharedPhotos = paths;
            notifyListeners();
          }
        });
      }

      await _releaseUnusedPhotoLinks();
      isInitialized = true;
      notifyListeners();
    } catch (e) {
      initError = 'Uygulama başlatılamadı: $e';
      notifyListeners();
    }
  }

  /// Keeps access only to gallery photos that a complaint still shows. When
  /// the history could not be read, its links are unknown: then all stay.
  Future<void> _releaseUnusedPhotoLinks() async {
    final repo = historyRepo;
    if ((repo is LocalHistoryRepository && repo.hasUnreadableData) ||
        draftRepo.hasUnreadableData) {
      return;
    }
    try {
      await photoStore.releaseLinksExcept([
        for (final record in history) ...record.photoPaths,
        ...photoStore.linksOf(
          pendingRecoveredDraft?.draft.photoPaths ?? const [],
        ),
      ]);
    } catch (_) {
      // Tried again at the next start.
    }
  }

  /// Cleans up after a complaint that was sent or thrown away.
  Future<void> discardWorkingPhotos(Iterable<String> paths) async {
    // An unfinished complaint may use the same photo.
    final needed = {...?pendingRecoveredDraft?.draft.photoPaths};
    try {
      await photoStore.deleteTemporary(paths.where((p) => !needed.contains(p)));
    } catch (_) {
      // Android empties its cache folder by itself, too.
    }
    await _releaseUnusedPhotoLinks();
  }

  List<String> consumePendingSharedPhotos() {
    final photos = List<String>.from(pendingSharedPhotos);
    pendingSharedPhotos = const [];
    return photos;
  }

  Map<String, Map<String, String>> rememberedConsentsFor({
    required String portalId,
    required String formType,
  }) {
    if (!profile.autoCheckConsents) return const {};
    final result = <String, Map<String, String>>{};
    for (final rec in consentApprovals) {
      if (rec.portalId == portalId && rec.formType == formType) {
        result[rec.checkboxKey] = {
          'textHash': rec.textHash,
          'approvedDate': rec.formattedDate,
        };
      }
    }
    return result;
  }

  Future<T> _mutateLocalData<T>(Future<T> Function() action) {
    if (_isWipingLocalData) return Future<T>.error(StateError('Local data wipe in progress'));
    return _enqueueDraftOp(() async {
      if (_isWipingLocalData) throw StateError('Local data wipe in progress');
      return await action();
    });
  }

  Future<void> recordConsentApproval(ConsentApprovalRecord record) => _mutateLocalData(() async {
    consentApprovals = await consentRepo.record(record);
    notifyListeners();
  });

  Future<void> revokeConsentApproval(String compositeKey) => _mutateLocalData(() async {
    consentApprovals = await consentRepo.remove(compositeKey);
    notifyListeners();
  });

  /// Ways of writing the names in this address: the app's own list and what
  /// the user has approved before. Read by `assets/adapters/form_guide.js`.
  Map<String, dynamic> addressNamesFor(ComplaintDraft draft) => {
        'abbreviations': addressDirectory.nameAbbreviations,
        'same': [
          for (final alias in [
            ...addressAliases,
            ...addressDirectory.knownNames,
          ])
            if (alias.belongsTo(draft))
              {'name': alias.name, 'official': alias.official},
        ],
      };

  Future<void> rememberAddressAlias(AddressAlias alias) => _mutateLocalData(() async {
    addressAliases = await addressAliasRepo.record(alias);
    notifyListeners();
  });

  Future<void> forgetAddressAlias(String key) => _mutateLocalData(() async {
    addressAliases = await addressAliasRepo.remove(key);
    notifyListeners();
  });

  /// Streets that official forms have shown on this phone, newest first.
  List<StreetList> get learnedStreets => addressDirectory.learned;

  /// Keeps what an official form listed, for the next complaint there.
  Future<void> learnStreets(StreetList seen) => _mutateLocalData(() async {
    String fold(String name) => TurkishValidators.foldToAsciiUpper(name);
    final name = fold(seen.neighborhood);
    // The form may know the neighbourhood by a name the user has approved.
    final own = [
      ...addressDirectory
          .neighborhoodsForDistrict(seen.district)
          .where((n) => fold(n) == name),
      for (final alias in addressAliases)
        if (alias.level == AddressLevel.neighborhood &&
            fold(alias.district) == fold(seen.district) &&
            fold(alias.official) == name)
          alias.name,
    ].firstOrNull;
    final named = seen.joined(null, neighborhood: own ?? seen.neighborhood);
    final known =
        learnedStreets.where((list) => list.key == named.key).firstOrNull;
    final updated = seen.joined(known, neighborhood: named.neighborhood);
    if (known != null && setEquals(known.streets.toSet(), updated.streets.toSet())) {
      return;
    }
    addressDirectory.learned = await streetListRepo.record(updated);
    notifyListeners();
  });

  Future<void> forgetStreets(String key) => _mutateLocalData(() async {
    addressDirectory.learned = await streetListRepo.remove(key);
    notifyListeners();
  });

  Future<void> saveProfile(UserProfile updated) => _mutateLocalData(() async {
    await profileRepo.save(updated);
    profile = updated;
    notifyListeners();
  });

  Future<void> autosaveDraft(
    ComplaintDraft draft, {
    bool manualDescriptionEdited = false,
    bool manual112Edited = false,
    bool manualShortEdited = false,
  }) {
    // Reject new autosaves immediately while a full local data wipe is in progress.
    if (_isWipingLocalData) return Future<void>.value();

    final saveGen = ++_draftSaveGeneration;
    final clearGenAtStart = _draftClearGeneration;
    final meaningful = draft.hasMeaningfulWork(
      defaultNeighborhood: profile.defaultNeighborhood,
      defaultStreet: profile.defaultStreet,
    );

    return _enqueueDraftOp(() async {
      // Never overwrite or resurrect if a wipe/clear or newer autosave superseded this one.
      if (_isWipingLocalData) return;
      if (clearGenAtStart != _draftClearGeneration) return;
      if (saveGen != _draftSaveGeneration) return;

      if (meaningful) {
        await draftRepo.save(
          draft,
          manualDescriptionEdited: manualDescriptionEdited,
          manual112Edited: manual112Edited,
          manualShortEdited: manualShortEdited,
        );
      } else {
        await draftRepo.clearSaved();
      }
    });
  }

  Future<void> clearSavedDraft() {
    final clearGen = ++_draftClearGeneration;
    final saveGen = ++_draftSaveGeneration;
    pendingRecoveredDraft = null;
    notifyListeners();

    return _enqueueDraftOp(() async {
      if (_isWipingLocalData) return;
      // Only clear if no newer autosave was intentionally queued after this clear.
      if (clearGen != _draftClearGeneration) return;
      if (saveGen != _draftSaveGeneration) return;
      await draftRepo.clearSaved();
    });
  }

  /// There is one protected draft slot. A complaint may write to it only while
  /// it owns the slot, so it never overwrites an unfinished complaint the user
  /// has not decided about (S-20) or another open one.
  Object? _draftSlotOwner;

  bool claimDraftSlot(Object owner) {
    if (identical(_draftSlotOwner, owner)) return true;
    if (_draftSlotOwner != null || pendingRecoveredDraft != null) return false;
    _draftSlotOwner = owner;
    return true;
  }

  void releaseDraftSlot(Object owner) {
    if (identical(_draftSlotOwner, owner)) _draftSlotOwner = null;
  }

  /// Saves an unfinished complaint and offers it on the start screen.
  Future<void> keepDraftForLater(SavedDraftEntry entry) {
    final saved = autosaveDraft(
      entry.draft,
      manualDescriptionEdited: entry.manualDescriptionEdited,
      manual112Edited: entry.manual112Edited,
      manualShortEdited: entry.manualShortEdited,
    );
    pendingRecoveredDraft = entry;
    notifyListeners();
    return saved;
  }

  void dismissRecoveredDraftBanner() {
    pendingRecoveredDraft = null;
    notifyListeners();
  }

  /// Wipes all encrypted local profile data, incident history, keys, drafts,
  /// saved/temporary photos, and WebView cookies/storage.
  /// Each step runs independently so one failure does not block the rest.
  Future<WipeLocalDataResult>? _wipeInFlight;

  Future<WipeLocalDataResult> wipeAllLocalData() {
    return _wipeInFlight ??= _performWipe().whenComplete(() { _wipeInFlight = null; });
  }

  Future<WipeLocalDataResult> _performWipe() async {
    _isWipingLocalData = true;
    _draftClearGeneration++;
    _draftSaveGeneration++;
    final failedSteps = <String>[];
    var profileCleared = false;
    var historyCleared = false;

    try {
      await _enqueueDraftOp(() async {
        Future<bool> runStep(String label, Future<void> Function() action) async {
          try {
            await action();
            return true;
          } catch (_) {
            failedSteps.add(label);
            return false;
          }
        }

        await runStep('Taslak deposu', draftRepo.clearSaved);
        profileCleared = await runStep('Profil deposu', profileRepo.clear);
        historyCleared = await runStep('Geçmiş deposu', historyRepo.clearAll);
        await runStep('KVKK onay kayıtları', consentRepo.clearAll);
        await runStep('Hatırlanan adres adları', addressAliasRepo.clearAll);
        await runStep('Formlardan öğrenilen sokaklar', streetListRepo.clearAll);
        await runStep('Kayıtlı fotoğraflar', photoStore.clearAll);
        await runStep('Geçici fotoğraflar ve harita önbelleği', photoStore.clearTemporaryPhotos);
        await runStep('WebView oturum ve çerez verileri', webViewDataCleaner);
        await runStep('Görünüm seçimi', theme.clear);
        await runStep('Uygulama simgesi', appIcon.clear);
        await runStep('Güvenli anahtar deposu', secureStore.deleteAll);
        cipher?.clearCachedKey();
      });
      if (profileCleared) {
        profile = const UserProfile();
      }
      if (historyCleared) {
        history = const [];
      }
      consentApprovals = const [];
      addressAliases = const [];
      addressDirectory.learned = const [];
      pendingRecoveredDraft = null;
      pendingSharedPhotos = const [];
      _dataWipeEpoch++;
      notifyListeners();
      return WipeLocalDataResult(failedSteps: failedSteps);
    } finally {
      _isWipingLocalData = false;
    }
  }

  Future<void> closeIntro() async {
    showsIntro = false;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_introSeenKey, true);
  }

  /// Name of a topic on the app's screens; null for one that no longer exists.
  String? topicLabel(String templateId) =>
      templates.where((t) => t.id == templateId).firstOrNull?.label;

  ComplaintTemplate? templateById(String id) {
    for (final t in templates) {
      if (t.id == id) return t;
    }
    return templates.isNotEmpty ? templates.first : null;
  }

  /// Returns the user's most frequently used templates based on local history,
  /// padded with high-frequency defaults when history is sparse.
  List<ComplaintTemplate> mostUsedTemplates({
    int limit = 4,
    String? exceptGroupId,
  }) {
    final templates = [
      for (final t in this.templates)
        if (exceptGroupId == null || t.mainGroup?.id != exceptGroupId) t,
    ];
    final counts = <String, int>{};
    final lastUsed = <String, DateTime>{};
    for (final rec in history) {
      final id = rec.templateId;
      counts[id] = (counts[id] ?? 0) + 1;
      final last = lastUsed[id];
      if (last == null || rec.createdAt.isAfter(last)) {
        lastUsed[id] = rec.createdAt;
      }
    }

    final rankedIds = counts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0
            ? byCount
            : lastUsed[b.key]!.compareTo(lastUsed[a.key]!);
      });

    final result = <ComplaintTemplate>[];
    final added = <String>{};

    void addById(String id) {
      if (result.length >= limit || added.contains(id)) return;
      for (final t in templates) {
        if (t.id == id) {
          result.add(t);
          added.add(id);
          return;
        }
      }
    }

    for (final entry in rankedIds) {
      addById(entry.key);
    }

    const defaults = [
      'sidewalk_parking_vehicle',
      'sidewalk_occupation_business',
      'construction_missing_pedestrian_path',
      'water_pooling_road_repair',
    ];
    for (final id in defaults) {
      addById(id);
    }
    for (final t in templates) {
      if (result.length >= limit) break;
      if (added.add(t.id)) result.add(t);
    }
    return result;
  }

  Future<List<TemplateMatch>> suggestTemplates(
    String text, {
    bool hasPlate = false,
  }) {
    return templateMatcher.rankTemplates(text, templates, hasPlate: hasPlate);
  }

  List<PriorComplaintMatch> findRelatedHistory(
    ComplaintDraft draft,
    ComplaintTemplate template,
  ) {
    return HistoryMatcher.findRelated(
      draft: draft,
      templateCategory: template.category,
      history: history,
    );
  }

  ComplaintRecord? findRecentDuplicate(ComplaintDraft draft, String portalId) {
    return HistoryMatcher.findRecentDuplicate(
      draft: draft,
      portalId: portalId,
      history: history,
    );
  }

  ({bool plateOnly, String? plate}) _citationMatchInfo(
    ComplaintDraft draft,
    ComplaintTemplate template,
    List<ComplaintRecord> refs,
  ) {
    if (refs.isEmpty) return (plateOnly: false, plate: null);
    final matches = HistoryMatcher.findRelated(
      draft: draft,
      templateCategory: template.category,
      history: refs,
    );
    final allPlateOnly = matches.isNotEmpty &&
        matches.every((m) => m.reason == MatchReason.samePlate);
    String? matchedPlate;
    if (allPlateOnly) {
      final draftPlates = draft.detectedPlates
          .map(TurkishValidators.canonicalPlate)
          .toSet();
      for (final r in refs) {
        for (final p in r.plates) {
          if (draftPlates.contains(TurkishValidators.canonicalPlate(p))) {
            matchedPlate = p;
            break;
          }
        }
        if (matchedPlate != null) break;
      }
    }
    return (plateOnly: allPlateOnly, plate: matchedPlate);
  }

  String renderDescription(
    ComplaintDraft draft,
    ComplaintTemplate template, {
    String? portalId,
  }) {
    final refs = history
        .where((r) => draft.referencedRecordIds.contains(r.id))
        .toList();
    final info = _citationMatchInfo(draft, template, refs);
    return templateEngine.render(
      template: template,
      draft: draft,
      referencedRecords: refs,
      portalId: portalId,
      plateOnlyMatch: info.plateOnly,
      matchedPlate: info.plate,
    );
  }

  Map<String, String> renderPortalDescriptions(
    ComplaintDraft draft,
    ComplaintTemplate template,
  ) {
    final refs = history
        .where((r) => draft.referencedRecordIds.contains(r.id))
        .toList();
    final info = _citationMatchInfo(draft, template, refs);
    return templateEngine.renderAllPortals(
      template: template,
      draft: draft,
      referencedRecords: refs,
      plateOnlyMatch: info.plateOnly,
      matchedPlate: info.plate,
    );
  }

  List<String> neighborhoodsForDistrict(String district) {
    final items = addressDirectory.neighborhoodsForDistrict(district);
    if (items.isNotEmpty) return items;
    if (TurkishValidators.foldToAsciiUpper(district) == 'BESIKTAS') {
      return besiktasNeighborhoods;
    }
    return const [];
  }

  Future<List<String>> loadStreetsFor({
    required String district,
    required String neighborhood,
  }) {
    return addressDirectory.streetsFor(
      district: district,
      neighborhood: neighborhood,
    );
  }

  /// Unique streets previously submitted in local history, most recent first.
  List<String> recentStreetsFor({
    required String district,
    String neighborhood = '',
  }) {
    final dFold = TurkishValidators.foldToAsciiUpper(district);
    final mFold = TurkishValidators.foldToAsciiUpper(neighborhood);
    final seen = <String>{};
    final result = <String>[];
    for (final rec in history) {
      final s = rec.street.trim();
      if (s.isEmpty) continue;
      if (dFold.isNotEmpty &&
          TurkishValidators.foldToAsciiUpper(rec.district) != dFold) {
        continue;
      }
      if (mFold.isNotEmpty &&
          TurkishValidators.foldToAsciiUpper(rec.neighborhood) != mFold) {
        continue;
      }
      final key = TurkishValidators.foldToAsciiUpper(s);
      if (seen.add(key)) {
        result.add(s);
      }
    }
    return result;
  }

  Future<PhotoExifAnalysis> analyzePhotoExif(Uint8List bytes) async {
    final exif = await geocodingService.readPhotoExif(bytes);
    ResolvedAddress? addr;
    if (exif.hasCoordinates) {
      addr = await geocodingService.reverseGeocode(
        exif.latitude!,
        exif.longitude!,
        besiktasNeighborhoods,
        source: LocationSource.exif,
        takenAt: exif.takenAt,
        allowExternalService: profile.allowExternalGeocoding,
        usePhoneService: profile.usePhoneAddressService,
      );
    }
    return PhotoExifAnalysis(takenAt: exif.takenAt, address: addr);
  }

  /// Looks up the address of an already known point, e.g. right after the user
  /// allowed address lookup.
  Future<ResolvedAddress?> resolveAddressOf(ResolvedAddress point) {
    return geocodingService.reverseGeocode(
      point.latitude,
      point.longitude,
      besiktasNeighborhoods,
      source: point.source,
      takenAt: point.takenAt,
      allowExternalService: profile.allowExternalGeocoding,
      usePhoneService: profile.usePhoneAddressService,
    );
  }

  /// Empty until the user allows the map and address services. The app's own
  /// street list comes first: OpenStreetMap does not find a name that it spells
  /// with other spaces ("Ethemefendi" / "Ethem Efendi").
  Future<List<ResolvedAddress>> searchPlaces(
    String query, {
    String istanbulDistrict = '',
  }) async {
    if (!profile.allowExternalGeocoding) return const [];
    final found = [
      if (istanbulDistrict.isNotEmpty)
        ...await addressDirectory.searchStreets(
          query,
          district: istanbulDistrict,
          limit: 5,
        ),
      ...await geocodingService.searchPlaces(query),
    ];
    return found.isNotEmpty ? found : addressDirectory.searchStreets(query);
  }

  Future<ResolvedAddress?> detectCurrentGpsLocation() {
    return geocodingService.resolveCurrentLocation(
      besiktasNeighborhoods,
      allowExternalService: profile.allowExternalGeocoding,
      usePhoneService: profile.usePhoneAddressService,
    );
  }

  Future<List<String>> detectPlatesFromPath(String path) {
    if (!plateService.isSupported) return Future.value(const []);
    return plateService.recognizePlatesFromPath(path);
  }

  Future<List<DetectedPlateBox>> detectPlateBoxesFromPath(String path) {
    if (!plateService.isSupported) return Future.value(const []);
    return plateService.recognizePlateBoxesFromPath(path);
  }

  /// Records a portal submission under a shared Incident (`incidentId`), linking
  /// or copying its photos once so multi-portal submissions stay
  /// linked to the same real-world incident.
  Future<ComplaintRecord> recordIncidentSubmission({
    required String incidentId,
    required ComplaintDraft draft,
    required ComplaintTemplate template,
    required String portalId,
    required String trackingNumber,
    ComplaintStatus status = ComplaintStatus.submitted,
  }) => _mutateLocalData(() async {
    final now = DateTime.now();
    final portalSubmittedText = draft.descriptionForPortal(portalId).trim();
    final submission = PortalSubmission(
      portalId: portalId,
      trackingNumber: trackingNumber.trim(),
      status: status,
      submittedAt: now,
      submittedDescription: portalSubmittedText,
    );

    final existingIdx = history.indexWhere((r) => r.id == incidentId);
    if (existingIdx >= 0) {
      final updated = history[existingIdx].upsertSubmission(submission);
      await historyRepo.update(updated);
      history = await historyRepo.loadAll();
      notifyListeners();
      return updated;
    }

    lastPhotoPersistWarning = null;
    final persistRes = await photoStore.persistPhotosWithReport(
      incidentId: incidentId,
      sourcePaths: draft.photoPaths,
    );
    if (persistRes.failedCount > 0) {
      lastPhotoPersistWarning =
          '${persistRes.failedCount} fotoğraf kalıcı depoya kopyalanamadı${persistRes.error != null ? ' (${persistRes.error})' : ''}.';
    }
    final persistedPhotos = persistRes.savedPaths;

    final created = ComplaintRecord(
      id: incidentId,
      createdAt: now,
      observedAt: draft.observedAt,
      submissions: [submission],
      templateId: template.id,
      templateTitle: template.title,
      category: template.category,
      latitude: draft.latitude,
      longitude: draft.longitude,
      city: draft.city,
      district: draft.district,
      neighborhood: draft.neighborhood,
      street: draft.street,
      doorNo: draft.doorNo,
      extraAddress: draft.extraAddress,
      plates: draft.detectedPlates,
      description: draft.renderedDescription.trim().isNotEmpty
          ? draft.renderedDescription.trim()
          : portalSubmittedText,
      photoPaths: persistedPhotos,
      referencedRecordIds: draft.referencedRecordIds,
    );

    await historyRepo.add(created);
    history = await historyRepo.loadAll();
    notifyListeners();
    return created;
  });

  Future<void> updateHistoryRecord(ComplaintRecord record) => _mutateLocalData(() async {
    await historyRepo.update(record);
    history = await historyRepo.loadAll();
    notifyListeners();
  });

  Future<void> deleteHistoryRecord(String id) => _mutateLocalData(() async {
    await historyRepo.delete(id);
    await photoStore.deleteIncidentPhotos(id);
    history = await historyRepo.loadAll();
    await _releaseUnusedPhotoLinks();
    notifyListeners();
  });

  Future<String> exportHistoryJson() => historyRepo.exportJson();

  Future<int> importHistoryJson(String rawJson) => _mutateLocalData(() async {
    final count = await historyRepo.importJson(rawJson);
    history = await historyRepo.loadAll();
    notifyListeners();
    return count;
  });

  @override
  void dispose() {
    _shareSub?.cancel();
    shareIntakeService.dispose();
    theme.dispose();
    appIcon.dispose();
    super.dispose();
  }
}
