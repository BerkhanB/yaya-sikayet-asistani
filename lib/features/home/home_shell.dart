import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../core/platform/file_bytes_factory.dart';
import '../../core/platform/platform_capabilities.dart';
import '../../data/storage/local_draft_repository.dart';
import '../../domain/models/complaint_record.dart';
import '../../domain/models/complaint_template.dart';
import '../history/history_backup.dart';
import '../history/history_screen.dart';
import '../quick/quick_capture_factory.dart';
import '../quick/quick_complaint_screen.dart';
import '../quick/quick_photo.dart';
import '../shared/app_widgets.dart';
import '../settings/identity_page.dart';
import '../settings/settings_screen.dart';
import '../shared/dialogs.dart';
import 'start_view.dart';
import 'unfinished_card.dart';

class HomeShell extends StatefulWidget {
  final AppController controller;

  const HomeShell({super.key, required this.controller});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _start = 0;
  static const _history = 1;
  static const _settings = 2;

  int _tabIndex = _start;

  /// Page the settings were opened from; their back button returns there.
  int _settingsOrigin = _start;
  bool _isOpeningDraft = false;
  DateTime? _lastBackPressedAt;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    _checkPendingSharedPhotos();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    _checkPendingSharedPhotos();
    if (mounted) setState(() {});
  }

  /// Every share starts its own complaint, so a second car never lands in the
  /// first car's report. The user can still add it to an unfinished one.
  void _checkPendingSharedPhotos() {
    if (!widget.controller.isInitialized ||
        widget.controller.pendingSharedPhotos.isEmpty) {
      return;
    }
    final paths = widget.controller.consumePendingSharedPhotos();
    WidgetsBinding.instance.addPostFrameCallback((_) => _openShared(paths));
  }

  Future<void> _openShared(List<String> paths) async {
    final photos = await _readPhotos(paths);
    if (!mounted) return;
    if (photos.length < paths.length) {
      showMessage(
        context,
        '${paths.length - photos.length} fotoğraf okunamadı. Lütfen yeniden paylaşın.',
      );
    }
    if (photos.isNotEmpty) await _startComplaint(photos: photos);
  }

  Future<List<QuickPhoto>> _readPhotos(List<String> paths) async {
    final photos = <QuickPhoto>[];
    for (final path in paths) {
      final bytes = await readLocalFileBytes(path);
      if (bytes != null) photos.add(QuickPhoto(path: path, bytes: bytes));
    }
    return photos;
  }

  Future<void> _startWith(Future<QuickPhoto?> photo) async {
    try {
      final chosen = await photo;
      if (chosen != null && mounted) await _startComplaint(photos: [chosen]);
    } catch (_) {
      if (!mounted) return;
      showMessage(context, 'Fotoğraf alınamadı. Lütfen tekrar deneyin.');
    }
  }

  Future<void> _deleteUnfinished() async {
    final delete = await askYesNo(
      context,
      title: 'Yarım kalan başvuru silinsin mi?',
      message: 'Fotoğrafları ve yazdıklarınız silinir, geri alınamaz.',
      yes: 'Sil',
      no: 'Vazgeç',
    );
    if (delete != true || !mounted) return;
    final photos =
        widget.controller.pendingRecoveredDraft?.draft.photoPaths ?? const [];
    await widget.controller.clearSavedDraft();
    await widget.controller.discardWorkingPhotos(photos);
  }

  // Not while a saved complaint is about to open on top.
  void _takePhoto() {
    if (!_isOpeningDraft) _startWith(captureQuickPhoto(context));
  }

  void _pickPhoto() {
    if (!_isOpeningDraft) _startWith(pickQuickPhoto());
  }

  void _openSettings() => setState(() {
        _settingsOrigin = _tabIndex;
        _tabIndex = _settings;
      });

  void _openIdentity() => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => IdentityPage(controller: widget.controller),
        ),
      );

  Future<void> _startComplaint({
    List<QuickPhoto> photos = const [],
    SavedDraftEntry? resume,
    ComplaintRecord? reuse,
    int lostPhotos = 0,
    ComplaintTemplate? topic,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => QuickComplaintScreen(
          controller: widget.controller,
          photos: photos,
          resume: resume,
          reuse: reuse,
          lostPhotos: lostPhotos,
          topic: topic,
          onAddToUnfinished: photos.isEmpty || resume != null || reuse != null
              ? null
              : () => _continueUnfinished(adding: photos),
        ),
      ),
    );
  }

  /// A complaint like an earlier one, with its photos as far as they exist.
  Future<void> _reuseRecord(ComplaintRecord record) async {
    if (_isOpeningDraft) return;
    _isOpeningDraft = true;
    try {
      final paths = <String>[];
      for (final stored in record.photoPaths) {
        try {
          final path =
              await widget.controller.photoStore.workingCopyOf(stored);
          if (path != null) paths.add(path);
        } catch (_) {
          // Counted with the lost ones.
        }
      }
      final photos = await _readPhotos(paths);
      if (!mounted) return;
      _startComplaint(
        photos: photos,
        reuse: record,
        lostPhotos: record.photoPaths.length - photos.length,
      );
    } finally {
      _isOpeningDraft = false;
    }
  }

  Future<void> _continueUnfinished({
    List<QuickPhoto> adding = const [],
  }) async {
    final entry = widget.controller.pendingRecoveredDraft;
    if (entry == null || _isOpeningDraft) return;
    _isOpeningDraft = true;
    try {
      final paths = entry.draft.photoPaths;
      final saved = await _readPhotos(paths);
      if (!mounted) return;
      if (saved.length < paths.length) {
        showMessage(
        context,
          '${paths.length - saved.length} fotoğraf artık telefonda bulunamıyor.',
        );
      }
      widget.controller.dismissRecoveredDraftBanner();
      _startComplaint(photos: [...saved, ...adding], resume: entry);
    } finally {
      _isOpeningDraft = false;
    }
  }

  Future<void> _handleBackButton() async {
    if (_tabIndex == _settings) {
      setState(() => _tabIndex = _settingsOrigin);
      return;
    }

    // History returns to the start screen instead of closing the app.
    if (_tabIndex != _start) {
      setState(() => _tabIndex = _start);
      return;
    }

    // On the start screen: require double-back within 2.5 seconds to exit.
    final now = DateTime.now();
    if (_lastBackPressedAt == null ||
        now.difference(_lastBackPressedAt!) > const Duration(milliseconds: 2500)) {
      _lastBackPressedAt = now;
      showMessage(context, 'Uygulamadan çıkmak için tekrar geri basın.');
      return;
    }
    await SystemNavigator.pop();
  }

  Widget? _buildUnfinished() {
    final entry = widget.controller.pendingRecoveredDraft;
    if (entry == null) return null;
    return UnfinishedCard(
      entry: entry,
      topic: widget.controller.topicLabel(entry.draft.templateId),
      onContinue: _continueUnfinished,
      onDelete: _deleteUnfinished,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.controller.isInitialized) {
      final err = widget.controller.initError;
      if (err != null) {
        return Scaffold(
          body: SafeArea(
            child: AppPageBody(
              children: [
                NoticeCard(
                  tone: NoticeTone.error,
                  title: 'Uygulama açılamadı',
                  text: err,
                  actions: [
                    FilledButton(
                      onPressed: widget.controller.initialize,
                      child: const Text('Yeniden dene'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      }
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final titles = [
      PlatformCapabilities.isWeb
          ? 'Kaldırımlar (Web Modu)'
          : 'Kaldırımlar',
      'Başvurularım',
      'Ayarlar',
    ];
    final isInSettings = _tabIndex == _settings;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleBackButton();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(titles[_tabIndex]),
          leading: _tabIndex != _start
              ? IconButton(
                  tooltip: 'Geri',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _handleBackButton,
                )
              : null,
          actions: [
            if (!isInSettings)
              IconButton(
                tooltip: 'Ayarlar',
                onPressed: _openSettings,
                icon: const Icon(Icons.settings_outlined),
              ),
            if (_tabIndex == _history)
              PopupMenuButton<VoidCallback>(
                tooltip: 'Diğer işlemler',
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: () => backUpHistory(context, widget.controller),
                    child: const Text('Geçmişi yedekle'),
                  ),
                  PopupMenuItem(
                    value: () => restoreHistory(context, widget.controller),
                    child: const Text('Yedekten geri yükle'),
                  ),
                ],
              ),
          ],
        ),
        // Only the open page exists; the others are built when they are opened.
        body: switch (_tabIndex) {
          _start => StartView(
              storageWarning: widget.controller.storageWarning,
              unfinished: _buildUnfinished(),
              isProfileMissing: !widget.controller.profile.hasValidTc &&
                  PlatformCapabilities.supportsWebViewAutofill,
              frequentTopics: widget.controller.mostUsedTemplates(limit: 3),
              onIntroDone: widget.controller.showsIntro &&
                      widget.controller.pendingRecoveredDraft == null
                  ? widget.controller.closeIntro
                  : null,
              onTakePhoto: _takePhoto,
              onPickPhoto: PlatformCapabilities.isWeb ? null : _pickPhoto,
              onOpenIdentity: _openIdentity,
              onStartWithoutPhoto: _startComplaint,
              onStartWithTopic: (topic) => _startComplaint(topic: topic),
            ),
          _history => HistoryScreen(
              controller: widget.controller,
              unfinished: _buildUnfinished(),
              onReuseRecord: _reuseRecord,
            ),
          _ => SettingsScreen(controller: widget.controller),
        },
        floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
        floatingActionButton: MediaQuery.viewInsetsOf(context).bottom > 0
            ? null
            : SizedBox.square(
                dimension: 76,
                child: FloatingActionButton(
                  tooltip: 'Fotoğraf çekerek bildir',
                  shape: const CircleBorder(),
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  onPressed: _takePhoto,
                  child: const Icon(Icons.photo_camera_outlined, size: 34),
                ),
              ),
        bottomNavigationBar: NavigationBar(
          // The settings are neither of the two pages, so none is marked.
          indicatorColor: isInSettings ? Colors.transparent : null,
          selectedIndex: _tabIndex == _history ? 2 : 0,
          onDestinationSelected: (idx) {
            if (idx == 1) {
              _takePhoto();
            } else {
              setState(
                () => _tabIndex = idx == 0 ? _start : _history,
              );
            }
          },
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.home_outlined),
              selectedIcon:
                  Icon(isInSettings ? Icons.home_outlined : Icons.home),
              label: 'Ana Sayfa',
            ),
            const NavigationDestination(
              // The round button above covers this spot.
              icon: SizedBox(height: 24),
              label: 'Fotoğrafla bildir',
            ),
            const NavigationDestination(
              icon: Icon(Icons.history),
              label: 'Geçmiş',
            ),
          ],
        ),
      ),
    );
  }
}
