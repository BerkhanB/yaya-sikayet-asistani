import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../core/platform/file_bytes_factory.dart';
import '../../core/platform/platform_capabilities.dart';
import '../../data/storage/local_draft_repository.dart';
import '../../domain/models/complaint_record.dart';
import '../composer/composer_section_widgets.dart';
import '../history/history_screen.dart';
import '../profile/profile_screen.dart';
import '../quick/quick_capture_factory.dart';
import '../quick/quick_complaint_screen.dart';
import '../quick/quick_photo.dart';
import 'start_view.dart';

class HomeShell extends StatefulWidget {
  final AppController controller;

  const HomeShell({super.key, required this.controller});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _start = 0;
  static const _history = 1;
  static const _profile = 2;

  final _profileKey = GlobalKey<ProfileScreenState>();
  int _tabIndex = _start;

  /// Page the profile was opened from; its back button returns there.
  int _profileOrigin = _start;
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
      _showMessage(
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

  void _showMessage(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> _takePhoto() async {
    try {
      final photo = await captureQuickPhoto(context);
      if (photo != null && mounted) {
        await _startComplaint(photos: [photo]);
      }
    } catch (_) {
      if (!mounted) return;
      _showMessage('Fotoğraf alınamadı. Lütfen tekrar deneyin.');
    }
  }

  Future<void> _startComplaint({
    List<QuickPhoto> photos = const [],
    SavedDraftEntry? resume,
    ComplaintRecord? reuse,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => QuickComplaintScreen(
          controller: widget.controller,
          photos: photos,
          resume: resume,
          reuse: reuse,
          onAddToUnfinished: photos.isEmpty || resume != null
              ? null
              : () => _continueUnfinished(adding: photos),
        ),
      ),
    );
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
        _showMessage(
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
    // On Profile tab: warn if there are unsaved changes, then return to where it was opened.
    if (_tabIndex == _profile) {
      final profileState = _profileKey.currentState;
      if (profileState != null && profileState.hasUnsavedChanges) {
        final action = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Kaydedilmemiş Profil Değişiklikleri'),
            content: const Text(
              'Profilde yaptığınız değişiklikleri kaydetmeden geri dönmek istiyor musunuz?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('stay'),
                child: const Text('İptal'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('discard'),
                child: const Text('Kaydetmeden Dön'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop('save'),
                child: const Text('Kaydet ve Dön'),
              ),
            ],
          ),
        );
        if (!mounted) return;
        if (action == 'save') {
          final ok = await profileState.saveProfileFromExternal();
          if (ok && mounted) setState(() => _tabIndex = _profileOrigin);
        } else if (action == 'discard') {
          setState(() => _tabIndex = _profileOrigin);
        }
        return;
      }
      setState(() => _tabIndex = _profileOrigin);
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          content: Text(
            'Uygulamadan çıkmak için tekrar geri basın.',
          ),
        ),
      );
      return;
    }
    await SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.controller.isInitialized) {
      final err = widget.controller.initError;
      if (err != null) {
        return Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 48),
                  const SizedBox(height: 12),
                  Text(err, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => widget.controller.initialize(),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Yeniden Dene'),
                  ),
                ],
              ),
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
          ? 'Yaya Şikayet (Web Modu)'
          : 'Yaya Şikayet Asistanı',
      'Şikayet Geçmişi',
      'Kişisel Profil',
    ];
    final showsBottomBar = _tabIndex != _profile;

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
          centerTitle: false,
          leading: _tabIndex != _start
              ? IconButton(
                  tooltip: 'Geri',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _handleBackButton,
                )
              : null,
          actions: [
            if (_tabIndex != _profile)
              TextButton.icon(
                onPressed: () => setState(() {
                  _profileOrigin = _tabIndex;
                  _tabIndex = _profile;
                }),
                icon: const Icon(Icons.person_outline),
                label: const Text('Profil'),
              ),
          ],
        ),
        body: IndexedStack(
          index: _tabIndex,
          children: [
            StartView(
              banners: ComposerStatusBanners(
                storageWarning: widget.controller.storageWarning,
                recoveredDraft: widget.controller.pendingRecoveredDraft,
                showMissingProfileBanner:
                    !widget.controller.profile.hasValidTc &&
                        PlatformCapabilities.supportsWebViewAutofill,
                onRestoreRecovered: _continueUnfinished,
                onClearRecovered: widget.controller.clearSavedDraft,
              ),
              onStartWithoutPhoto: _startComplaint,
            ),
            HistoryScreen(
              controller: widget.controller,
              onReuseRecord: (record) => _startComplaint(reuse: record),
            ),
            ProfileScreen(
              key: _profileKey,
              controller: widget.controller,
            ),
          ],
        ),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
        floatingActionButton: !showsBottomBar ||
                MediaQuery.viewInsetsOf(context).bottom > 0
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
        // Profil is a side page with its own back button.
        bottomNavigationBar: !showsBottomBar
            ? null
            : NavigationBar(
                selectedIndex: _tabIndex == _start ? 0 : 2,
                onDestinationSelected: (idx) {
                  if (idx == 1) {
                    _takePhoto();
                  } else {
                    setState(
                      () => _tabIndex = idx == 0 ? _start : _history,
                    );
                  }
                },
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home),
                    label: 'Ana Sayfa',
                  ),
                  NavigationDestination(
                    // The round button above covers this spot.
                    icon: SizedBox(height: 24),
                    label: 'Fotoğrafla bildir',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.history),
                    label: 'Geçmiş',
                  ),
                ],
              ),
      ),
    );
  }
}
