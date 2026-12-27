import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../core/platform/platform_capabilities.dart';
import '../../domain/models/complaint_record.dart';
import '../composer/composer_screen.dart';
import '../history/history_screen.dart';
import '../profile/profile_screen.dart';

class HomeShell extends StatefulWidget {
  final AppController controller;

  const HomeShell({super.key, required this.controller});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _profileKey = GlobalKey<ProfileScreenState>();
  int _tabIndex = 0;
  List<String> _incomingPhotos = const [];
  ComplaintRecord? _reuseRecord;
  DateTime? _lastBackPressedAt;
  int _lastSeenWipeEpoch = 0;

  @override
  void initState() {
    super.initState();
    _lastSeenWipeEpoch = widget.controller.dataWipeEpoch;
    widget.controller.addListener(_onControllerChanged);
    _checkPendingSharedPhotos();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (widget.controller.dataWipeEpoch != _lastSeenWipeEpoch) {
      _lastSeenWipeEpoch = widget.controller.dataWipeEpoch;
      _incomingPhotos = const [];
      _reuseRecord = null;
    }
    _checkPendingSharedPhotos();
    if (mounted) setState(() {});
  }

  void _checkPendingSharedPhotos() {
    if (widget.controller.pendingSharedPhotos.isNotEmpty) {
      final photos = widget.controller.consumePendingSharedPhotos();
      setState(() {
        _incomingPhotos = photos;
        _tabIndex = 0;
      });
    }
  }

  Future<void> _handleBackButton() async {
    // On Profile tab: warn if there are unsaved changes, then return to Yeni Şikayet tab!
    if (_tabIndex == 2) {
      final profileState = _profileKey.currentState;
      if (profileState != null && profileState.hasUnsavedChanges) {
        final action = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Kaydedilmemiş Profil Değişiklikleri'),
            content: const Text(
              'Profilde yaptığınız değişiklikleri kaydetmeden ana ekrana dönmek istiyor musunuz?',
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
          if (ok && mounted) setState(() => _tabIndex = 0);
        } else if (action == 'discard') {
          setState(() => _tabIndex = 0);
        }
        return;
      }
      setState(() => _tabIndex = 0);
      return;
    }

    // On History tab: return to Yeni Şikayet tab instead of closing the app!
    if (_tabIndex != 0) {
      setState(() => _tabIndex = 0);
      return;
    }

    // On Yeni Şikayet tab: require double-back within 2.5 seconds to exit.
    final now = DateTime.now();
    if (_lastBackPressedAt == null ||
        now.difference(_lastBackPressedAt!) > const Duration(milliseconds: 2500)) {
      _lastBackPressedAt = now;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          content: Text(
            'Uygulamadan çıkmak için tekrar geri basın (taslağınız otomatik kaydedilir).',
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
          leading: _tabIndex != 0
              ? IconButton(
                  tooltip: 'Yeni Şikayete Dön',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _handleBackButton,
                )
              : null,
        ),
        body: IndexedStack(
          index: _tabIndex,
          children: [
            ComposerScreen(
              controller: widget.controller,
              incomingPhotoPaths: _incomingPhotos,
              onIncomingConsumed: () {
                if (_incomingPhotos.isNotEmpty) {
                  setState(() => _incomingPhotos = const []);
                }
              },
              reuseRecord: _reuseRecord,
              onReuseConsumed: () {
                if (_reuseRecord != null) {
                  setState(() => _reuseRecord = null);
                }
              },
            ),
            HistoryScreen(
              controller: widget.controller,
              onReuseRecord: (rec) {
                setState(() {
                  _reuseRecord = rec;
                  _tabIndex = 0;
                });
              },
            ),
            ProfileScreen(
              key: _profileKey,
              controller: widget.controller,
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tabIndex,
          onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.edit_document),
              label: 'Yeni Şikayet',
            ),
            NavigationDestination(
              icon: Badge.count(
                count: widget.controller.history.length,
                isLabelVisible: widget.controller.history.isNotEmpty,
                child: const Icon(Icons.history),
              ),
              label: 'Geçmiş',
            ),
            const NavigationDestination(
              icon: Icon(Icons.person_outline),
              label: 'Profil',
            ),
          ],
        ),
      ),
    );
  }
}
