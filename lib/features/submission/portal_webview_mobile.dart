import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../app/app_controller.dart';
import '../../core/platform/biometric_auth_factory.dart';
import '../../core/validators/safe_path_validator.dart';
import '../../data/storage/consent_memory_repository.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_record.dart';
import '../../domain/models/complaint_template.dart';
import '../../portals/bridge360_adapter.dart';
import '../../portals/portal_adapter.dart';
import '../../portals/portal_security_guard.dart';
import '../../portals/ulakbel_adapter.dart';
import '../../portals/whatsapp_adapter.dart';
import 'portal_submission_result.dart';
import 'profile_capture_helper.dart';

/// Native Android/iOS embedded WebView screen with strict HTTPS origin guard
/// and per-field autofill verification panel.
/// Always leaves CAPTCHA verification and final "Gönder" click to the user.
class PortalSubmissionScreen extends StatefulWidget {
  final AppController controller;
  final List<PortalAdapter> portals;
  final ComplaintDraft draft;
  final ComplaintTemplate template;
  final String? existingIncidentId;

  const PortalSubmissionScreen({
    super.key,
    required this.controller,
    required this.portals,
    required this.draft,
    required this.template,
    this.existingIncidentId,
  });

  @override
  State<PortalSubmissionScreen> createState() => _PortalSubmissionScreenState();
}

class _PortalSubmissionScreenState extends State<PortalSubmissionScreen> {
  final _picker = ImagePicker();
  WebViewController? _webController;
  late final String _incidentId;

  final List<String> _completedPortalIds = [];
  int _portalIndex = 0;
  int _navigationEpoch = 0;
  String _bridgeToken = PortalSecurityGuard.newBridgeToken();
  bool _isLoading = true;
  bool _isOnAuthOrigin = false;
  bool _sawLoginOriginForCurrent = false;
  bool _returnedToEntryAfterAuth = false;
  bool _hasAutoFilledForCurrent = false;
  bool _photosAttachedForCurrentPortal = false;
  bool _draftPhotosSentForCurrentPortal = false;
  bool _showFieldDetails = false;
  bool _sensitiveUnlockedForSession = false;
  bool _biometricAttemptedThisSession = false;
  bool _offeredIdSerialCaptureThisSession = false;
  bool _isShowingCaptureDialog = false;
  String? _currentAuthHost;
  String _pendingTrackingNumber = '';
  String? _saveError;
  String? _loadError;
  String? _statusMessage;
  String? _securityError;
  AutofillExecutionReport? _lastReport;
  CapturedProfileFields _capturedProfile = const CapturedProfileFields();

  PortalAdapter get _currentPortal => widget.portals[_portalIndex];

  List<String> get _remainingPortalIds => widget.portals
      .map((p) => p.id)
      .where((id) => !_completedPortalIds.contains(id))
      .toList(growable: false);

  String _formTypeFor(PortalAdapter portal) {
    if (portal is Bridge360PortalAdapter) {
      return portal.config.isV2 ? 'bridge360_v2' : 'bridge360_v1';
    }
    if (portal is UlakbelPortalAdapter) {
      return portal.config.isWebForm ? 'ulakbel_webform' : 'ulakbel_webbasvuru';
    }
    if (portal.autofillScriptAsset.contains('universal_ebelediye')) {
      return 'universal_ebelediye';
    }
    return portal.id;
  }

  Future<void> _handleBridgeMessage(
    String rawMessage,
    PortalAdapter expectedPortal,
  ) async {
    try {
      final decoded = jsonDecode(rawMessage);
      if (decoded is Map<String, dynamic> &&
          decoded['type'] == 'profileCapture') {
        final rawFields = decoded['fields'];
        if (rawFields is Map<String, dynamic>) {
          _capturedProfile = _capturedProfile.merge(
            CapturedProfileFields.fromRawMap(rawFields),
          );
          if (!widget.controller.profile.hasValidIdSerial &&
              _capturedProfile.idSerialNumber.isNotEmpty &&
              !_offeredIdSerialCaptureThisSession &&
              !_isShowingCaptureDialog) {
            _offeredIdSerialCaptureThisSession = true;
            await _promptSaveIdSerialNow(_capturedProfile.idSerialNumber);
          }
        }
        return;
      }
      if (decoded is Map<String, dynamic> &&
          decoded['type'] == 'consentEvent') {
        final portalId = (decoded['portalId'] ?? '').toString();
        final formType = (decoded['formType'] ?? '').toString();
        final checkboxKey = (decoded['checkboxKey'] ?? '').toString();
        final textHash = (decoded['textHash'] ?? '').toString();
        final action = (decoded['action'] ?? '').toString();
        final labelPreview = (decoded['labelPreview'] ?? '').toString();
        if (portalId != expectedPortal.id ||
            formType != _formTypeFor(expectedPortal) ||
            checkboxKey.isEmpty ||
            textHash.isEmpty) {
          return;
        }
        if (action == 'approve' && widget.controller.profile.autoCheckConsents) {
          await widget.controller.recordConsentApproval(
            ConsentApprovalRecord(
              portalId: portalId,
              formType: formType,
              checkboxKey: checkboxKey,
              textHash: textHash,
              approvedAt: DateTime.now(),
              labelPreview: labelPreview,
            ),
          );
        } else if (action == 'revoke') {
          await widget.controller.revokeConsentApproval(
            '$portalId|$formType|$checkboxKey',
          );
        }
        return;
      }
    } catch (_) {
      // Fall through to report parser
    }
    _handleAutofillResult(rawMessage);
  }

  @override
  void initState() {
    super.initState();
    _incidentId = widget.existingIncidentId ??
        'inc_${DateTime.now().millisecondsSinceEpoch}';

    if (!_currentPortal.isWhatsAppChannel) {
      final ctrl = _ensureWebController();
      ctrl.loadRequest(Uri.parse(_currentPortal.entryUrl));
    } else {
      _isLoading = false;
    }
  }

  WebViewController _ensureWebController() {
    final existing = _webController;
    if (existing != null) return existing;

    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'SikayetBridge',
        onMessageReceived: (JavaScriptMessage msg) async {
          final expectedPortal = _currentPortal;
          final expectedEpoch = _navigationEpoch;
          final token = _bridgeToken;
          final message = PortalSecurityGuard.unwrapBridgeMessage(msg.message, token);
          if (message == null) return;
          final currentUrl = await _webController?.currentUrl();
          if (!mounted ||
              expectedEpoch != _navigationEpoch || token != _bridgeToken ||
              _currentPortal.id != expectedPortal.id) {
            return;
          }
          if (!PortalSecurityGuard.isAllowedUrlString(
            currentUrl,
            expectedPortal,
          )) {
            if (mounted) {
              setState(() {
                _securityError =
                    'Güvenlik engeli: Yetkisiz alan adından gelen köprü mesajı reddedildi.';
              });
            }
            return;
          }
          await _handleBridgeMessage(message, expectedPortal);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) {
            final uri = Uri.tryParse(request.url);
            final allowed = PortalSecurityGuard.isAllowedNavigation(
              uri,
              _currentPortal,
              isMainFrame: request.isMainFrame,
            );
            if (!allowed) {
              if (request.isMainFrame && mounted) {
                _navigationEpoch++;
            _bridgeToken = PortalSecurityGuard.newBridgeToken();
                setState(() {
                  _securityError =
                      'Güvenlik engeli: İzin verilmeyen adrese yönlendirme durduruldu (${request.url}).';
                });
              }
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageStarted: (url) {
            if (!mounted) return;
            _navigationEpoch++;
            _bridgeToken = PortalSecurityGuard.newBridgeToken();
            _photosAttachedForCurrentPortal = false;
            final uri = Uri.tryParse(url);
            final allowed =
                PortalSecurityGuard.isAllowedOrigin(uri, _currentPortal);
            final onAuth = !allowed &&
                PortalSecurityGuard.isAllowedAuthOrigin(uri, _currentPortal);
            final authHost = uri?.host.toLowerCase();
            final isLoginHost = authHost == 'giris.turkiye.gov.tr' ||
                authHost == 'kimlik.turkiye.gov.tr';
            setState(() {
              _isLoading = true;
              _loadError = null;
              _isOnAuthOrigin = onAuth;
              _currentAuthHost = onAuth ? authHost : null;
              if (isLoginHost) _sawLoginOriginForCurrent = true;
              _securityError = (allowed || onAuth)
                  ? null
                  : (_currentPortal.supportsAssistedJsFill
                      ? 'Güvenlik uyarısı: Sayfa beklenen resmi alan adı dışına yönlendi ($url). Otomatik doldurma durduruldu.'
                      : 'Güvenlik engeli: Beklenen resmi alan adı doğrulanamadı ($url).');
            });
          },
          onWebResourceError: (WebResourceError error) {
            if (!mounted || error.isForMainFrame == false) return;
            setState(() {
              _isLoading = false;
              _loadError =
                  'Bağlantı hatası: ${error.description} (${error.errorCode})';
            });
          },
          onHttpError: (HttpResponseError error) {
            if (!mounted) return;
            final status = error.response?.statusCode ?? 0;
            final reqUri = error.request?.uri.toString() ?? '';
            if (status >= 400 &&
                (reqUri.isEmpty || reqUri == _currentPortal.entryUrl)) {
              setState(() {
                _isLoading = false;
                _loadError = 'Portal HTTP hatası ($status). Lütfen tekrar deneyin.';
              });
            }
          },
          onPageFinished: (url) async {
            if (!mounted) return;
            if (_currentPortal.isWhatsAppChannel) return;
            final uri = Uri.tryParse(url);
            final allowed =
                PortalSecurityGuard.isAllowedOrigin(uri, _currentPortal);
            final onAuth = !allowed &&
                PortalSecurityGuard.isAllowedAuthOrigin(uri, _currentPortal);
            final finHost = uri?.host.toLowerCase();
            final isFinLoginHost = finHost == 'giris.turkiye.gov.tr' ||
                finHost == 'kimlik.turkiye.gov.tr';
            setState(() {
              _isLoading = false;
              _isOnAuthOrigin = onAuth;
              _currentAuthHost = onAuth ? finHost : null;
              if (isFinLoginHost) _sawLoginOriginForCurrent = true;
              if (!allowed && !onAuth) {
                _securityError = _currentPortal.supportsAssistedJsFill
                    ? 'Güvenlik engeli: Beklenen resmi alan adı (${_currentPortal.allowedHostnames.join(", ")}) doğrulanamadı. Otomatik doldurma engellendi.'
                    : 'Güvenlik engeli: Beklenen resmi alan adı doğrulanamadı ($url).';
              }
            });
            // If e-Devlet redirects to its root homepage right after login,
            // navigate back to the -4696 e-Belediye service page automatically.
            if (_currentPortal.id == 'edevlet_ebelediye' &&
                _sawLoginOriginForCurrent &&
                !_returnedToEntryAfterAuth &&
                uri != null &&
                (finHost == 'www.turkiye.gov.tr' || finHost == 'turkiye.gov.tr') &&
                (uri.path.isEmpty || uri.path == '/')) {
              _returnedToEntryAfterAuth = true;
              await _webController
                  ?.loadRequest(Uri.parse(_currentPortal.entryUrl));
              return;
            }
            final shouldAutoFill = _currentPortal.id == 'cimer' ||
                !_hasAutoFilledForCurrent;
            if (allowed &&
                _loadError == null &&
                shouldAutoFill &&
                _currentPortal.autoRunAutofillOnLoad) {
              _hasAutoFilledForCurrent = true;
              await _runAutofill();
            }
          },
        ),
      );

    _webController = ctrl;
    _configureAndroidFileSelector(ctrl);
    return ctrl;
  }

  void _configureAndroidFileSelector(WebViewController controller) {
    final platform = controller.platform;
    if (platform is AndroidWebViewController) {
      platform.setOnShowFileSelector((FileSelectorParams params) async {
        final expectedPortal = _currentPortal;
        final preEpoch = _navigationEpoch;

        // Pre-pick security check: only open/attach photos on verified official origin.
        final preUrl = await controller.currentUrl();
        if (!mounted ||
            preEpoch != _navigationEpoch ||
            _currentPortal.id != expectedPortal.id ||
            !PortalSecurityGuard.isAllowedUrlString(preUrl, expectedPortal)) {
          if (mounted) {
            setState(() {
              _securityError =
                  'Güvenlik engeli: Yetkisiz alan adında dosya paylaşımı engellendi.';
            });
          }
          return const [];
        }

        final existing = <String>[];
        for (final p in widget.draft.photoPaths) {
          final resolved = await widget.controller.photoStore.resolvePhotoPath(p);
          if (resolved != null &&
              SafePathValidator.isSafeImageFilePath(resolved) &&
              File(resolved).existsSync()) {
            existing.add(resolved);
          }
        }

        // Direct 1-tap draft photo upload on first file-selector click;
        // subsequent taps open the system gallery directly so draft photos are never duplicated.
        final allowMultiple = params.mode == FileSelectorMode.openMultiple;
        List<String> candidatePaths = const [];
        var usedDraftPhotos = false;
        if (existing.isNotEmpty && !_draftPhotosSentForCurrentPortal) {
          usedDraftPhotos = true;
          candidatePaths = allowMultiple ? existing : [existing.first];
        } else if (allowMultiple) {
          final picked = await _picker.pickMultiImage(imageQuality: 88);
          candidatePaths = picked
              .map((x) => x.path)
              .where(SafePathValidator.isSafeImageFilePath)
              .toList();
        } else {
          final picked = await _picker.pickImage(
            source: ImageSource.gallery,
            imageQuality: 88,
          );
          if (picked != null &&
              SafePathValidator.isSafeImageFilePath(picked.path)) {
            candidatePaths = [picked.path];
          }
        }

        // S-18: 112 İhbar accepts JPG/PNG only; warn and exclude HEIC/HEIF files.
        if (expectedPortal.id == 'ihbar_112' && candidatePaths.isNotEmpty) {
          final filtered = candidatePaths.where((p) {
            final lower = p.toLowerCase();
            try {
              return (lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.png')) && File(p).lengthSync() <= 15 * 1024 * 1024;
            } catch (_) { return false; }
          }).toList();
          if (filtered.length < candidatePaths.length && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  '112 İhbar için JPG/JPEG/PNG ve en fazla 15 MB dosya seçin.',
                ),
              ),
            );
          }
          candidatePaths = filtered;
        }
        if (candidatePaths.isEmpty) return const [];

        // Post-pick security check: re-verify live URL & navigation epoch AFTER
        // gallery selection completes so a background redirect cannot steal files.
        final postUrl = await controller.currentUrl();
        final stillValid = mounted &&
            _currentPortal.id == expectedPortal.id &&
            PortalSecurityGuard.isFileSelectorOriginStillValid(
              preUrl: preUrl,
              postUrl: postUrl,
              preEpoch: preEpoch,
              postEpoch: _navigationEpoch,
              portal: expectedPortal,
            );
        if (!stillValid) {
          if (mounted) {
            setState(() {
              _securityError =
                  'Güvenlik engeli: Dosya seçimi sırasında sayfa/alan adı değişti; fotoğraf aktarımı iptal edildi.';
            });
          }
          return const [];
        }

        if (usedDraftPhotos && mounted) {
          setState(() {
            _draftPhotosSentForCurrentPortal = true;
            _photosAttachedForCurrentPortal = true;
          });
        }
        return candidatePaths.map((p) => Uri.file(p).toString()).toList();
      });
    }
  }

  Future<void> _focusFieldInWebView(String fieldKey) async {
    final webController = _webController;
    if (webController == null ||
        _loadError != null ||
        !_currentPortal.supportsAssistedJsFill) {
      return;
    }
    try {
      final currentUrl = await webController.currentUrl();
      if (!mounted ||
          !PortalSecurityGuard.isAllowedUrlString(currentUrl, _currentPortal)) {
        return;
      }
      final encodedKey = jsonEncode(fieldKey);
      await webController.runJavaScript(
        'if (window.__sikayetFocusField) window.__sikayetFocusField($encodedKey);',
      );
    } catch (_) {}
  }

  void _handleAutofillResult(String resultStr) {
    if (!mounted) return;
    final report = AutofillExecutionReport.parse(resultStr);
    final summary = report.ok
        ? '${report.filledCount} alan dolduruldu'
            '${report.attentionCount > 0 ? ' • ${report.attentionCount} alan kontrol bekliyor' : ''}.'
        : (report.error ??
            'Zorunlu alanlarda eksiklik var (${report.warnings.take(2).join("; ")}).');
    AutofillFieldReport? photoField;
    AutofillFieldReport? firstProblem;
    for (final f in report.fields) {
      if (f.key == 'photo') {
        photoField = f;
      }
      if (firstProblem == null &&
          (f.status == 'missing' || f.status == 'ambiguous')) {
        firstProblem = f;
      }
    }
    setState(() {
      _lastReport = report;
      _statusMessage = summary;
      if (photoField != null) {
        if (photoField.status == 'filled') {
          _photosAttachedForCurrentPortal = true;
        } else if (photoField.status == 'missing') {
          _photosAttachedForCurrentPortal = false;
        }
      }
      if (!report.ok || report.attentionCount > 0) {
        _showFieldDetails = true;
      }
    });
    if (firstProblem != null) {
      final targetKey = firstProblem.key;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _focusFieldInWebView(targetKey);
        }
      });
    }
  }

  Future<void> _runAutofill({bool isManualTrigger = false}) async {
    final portal = _currentPortal;
    final webController = _webController;
    if (!portal.supportsAssistedJsFill ||
        webController == null ||
        _loadError != null) {
      return;
    }
    final navEpoch = _navigationEpoch;

    if (mounted) {
      setState(() {
        _securityError = null;
        _statusMessage = 'Form hazır olması bekleniyor ve dolduruluyor...';
      });
    }

    try {
      // Load adapter asset BEFORE checking live URL so there is zero asset-I/O
      // race window between URL verification and JavaScript execution.
      final script = await rootBundle.loadString(portal.autofillScriptAsset);
      if (!mounted ||
          navEpoch != _navigationEpoch ||
          _currentPortal.id != portal.id) {
        return;
      }

      final currentUrl = await webController.currentUrl();
      if (!mounted ||
          navEpoch != _navigationEpoch ||
          _currentPortal.id != portal.id) {
        return;
      }
      if (!PortalSecurityGuard.isAllowedUrlString(currentUrl, portal)) {
        setState(() {
          _securityError =
              'Güvenlik engeli: Mevcut URL (${currentUrl ?? "bilinmiyor"}) izin verilen resmi HTTPS alan adı listesinde değil. Kişisel bilgi aktarımı durduruldu.';
          _statusMessage = null;
        });
        return;
      }

      final payload = Map<String, dynamic>.from(
        portal.buildFillPayload(
          profile: widget.controller.profile,
          draft: widget.draft,
          template: widget.template,
        ),
      );
      final formType = _formTypeFor(portal);
      payload['portalId'] = portal.id;
      payload['formType'] = formType;
      payload['rememberedConsents'] = widget.controller.rememberedConsentsFor(
        portalId: portal.id,
        formType: formType,
      );
      payload['photosAlreadyUploaded'] = _photosAttachedForCurrentPortal;

      // Biometric / device-lock gate for sensitive Kimlik Seri No on CİMER.
      if (portal.id == 'cimer' && widget.controller.profile.hasValidIdSerial) {
        if (widget.controller.profile.requireBiometricForSensitive &&
            !_sensitiveUnlockedForSession &&
            (isManualTrigger || !_biometricAttemptedThisSession)) {
          _biometricAttemptedThisSession = true;
          final unlocked = await PlatformBiometricAuth().authenticate(
            reason:
                'Kimlik Seri No bilgisini CİMER formuna doldurmak için kimliğinizi doğrulayın',
          );
          if (unlocked) {
            _sensitiveUnlockedForSession = true;
          }
        }
        if (!widget.controller.profile.requireBiometricForSensitive ||
            _sensitiveUnlockedForSession) {
          payload['idSerial'] =
              widget.controller.profile.idSerialNumber.trim().toUpperCase();
        }
      }

      // Single atomic JS invocation that re-verifies window.location protocol
      // & hostname inside the WebView tick before touching the DOM or payload.
      if (!mounted || navEpoch != _navigationEpoch || _currentPortal.id != portal.id) return;
      final guardedInvocation = PortalSecurityGuard.buildGuardedAutofillScript(
        bridgeToken: _bridgeToken,
        adapterScript: '${ProfileCaptureHelper.buildPassiveCaptureScript(portal)}\n$script',
        payload: payload,
        portal: portal,
      );
      await webController.runJavaScript(guardedInvocation);
    } catch (e) {
      if (mounted) {
        setState(() => _statusMessage = 'Doldurma sırasında hata: $e');
      }
    }
  }

  Future<void> _copyDescription() async {
    final summary = _currentPortal.buildClipboardSummary(
      profile: widget.controller.profile,
      draft: widget.draft,
      template: widget.template,
    );
    await Clipboard.setData(ClipboardData(text: summary));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Şikayet metni panoya kopyalandı.')),
    );
  }

  Future<void> _confirmExit() async {
    final hasPartial =
        _completedPortalIds.isNotEmpty && _remainingPortalIds.isNotEmpty;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          hasPartial
              ? 'Gönderimden Çıkılsın mı?'
              : 'Portal Ekranından Çıkılsın mı?',
        ),
        content: Text(
          hasPartial
              ? 'Kalan kurum(lar) henüz kaydedilmedi. Çıkarsanız taslağınız ve fotoğraflarınız kalan kurum(lar) için korunacak ve aynı olayla devam edebileceksiniz.'
              : 'Bu başvuru henüz geçmişe kaydedilmedi. Çıkmak istediğinize emin misiniz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Kal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(hasPartial ? 'Taslağı Koruyarak Çık' : 'Çık'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _syncAndOfferSaveCapturedProfile();
    if (!mounted) return;
    Navigator.of(context).pop(
      PortalSubmissionResult(
        incidentId: _incidentId,
        completedPortalIds: List.unmodifiable(_completedPortalIds),
        remainingPortalIds: _remainingPortalIds,
      ),
    );
  }

  Future<void> _promptSaveIdSerialNow(String serial) async {
    if (!mounted) return;
    _isShowingCaptureDialog = true;
    try {
      final masked = CapturedProfileFields.maskIdSerial(serial);
      final save = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Kimlik Seri No Kaydedilsin mi?'),
          content: Text(
            'Girdiğiniz Kimlik Seri No ($masked) bundan sonraki CİMER başvurularında otomatik doldurulsun mu?\n\n'
            'Bu bilgi yalnızca sizin cihazınızda AES-256-GCM şifreli ve biyometrik/ekran kilidi korumalı olarak saklanır; hiçbir sunucuya gönderilmez.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Hayır'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Evet, Şifreli Kaydet'),
            ),
          ],
        ),
      );
      if (save == true && mounted) {
        await widget.controller.saveProfile(
          widget.controller.profile.copyWith(
            idSerialNumber: serial,
            requireBiometricForSensitive: true,
          ),
        );
        _sensitiveUnlockedForSession = true;
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Kimlik Seri No şifreli olarak cihazınıza kaydedildi.'),
          ),
        );
      }
    } finally {
      _isShowingCaptureDialog = false;
    }
  }

  Future<void> _syncAndOfferSaveCapturedProfile() async {
    final webController = _webController;
    final portal = _currentPortal;
    if (webController != null &&
        _loadError == null &&
        portal.supportsAssistedJsFill) {
      try {
        final currentUrl = await webController.currentUrl();
        if (PortalSecurityGuard.isAllowedUrlString(currentUrl, portal)) {
          final raw = await webController.runJavaScriptReturningResult(
            'window.__sikayetReadProfileCapture ? JSON.stringify(window.__sikayetReadProfileCapture()) : ""',
          );
          var text = raw.toString().trim();
          if (text.startsWith('"') && text.endsWith('"')) {
            try {
              final unquoted = jsonDecode(text);
              if (unquoted is String) text = unquoted;
            } catch (_) {}
          }
          if (text.isNotEmpty && text != 'null') {
            final decoded = jsonDecode(text);
            if (decoded is Map<String, dynamic>) {
              _capturedProfile = _capturedProfile.merge(
                CapturedProfileFields.fromRawMap(decoded),
              );
            }
          }
        }
      } catch (_) {}
    }

    final diff = _capturedProfile.diffMissingFrom(widget.controller.profile);
    _capturedProfile = const CapturedProfileFields();
    if (diff.isEmpty || !mounted) return;

    final lines = diff.summaryLines().join('\n');
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Bilgilerinizi Cihazınıza Kaydetmek İster misiniz?'),
        content: Text(
          '$lines\n\nBu bilgiler yalnızca sizin cihazınızda şifreli (AES-256-GCM) olarak saklanır; biz kesinlikle toplamıyoruz ve hiçbir sunucuya gönderilmez. Sonraki başvurularda formları otomatik doldurmak için kullanılır.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Hayır, Kaydetme'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Evet, Cihazıma Kaydet'),
          ),
        ],
      ),
    );
    if (save == true && mounted) {
      await widget.controller.saveProfile(
        diff.applyTo(widget.controller.profile),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bilgileriniz şifreli olarak cihazınıza kaydedildi.'),
        ),
      );
    }
  }

  Widget _buildSaveErrorBanner() {
    final error = _saveError;
    if (error == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.errorContainer,
      padding: const EdgeInsets.all(10),
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            error,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onErrorContainer,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (_pendingTrackingNumber.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: SelectableText(
                    'Takip Numarası: $_pendingTrackingNumber',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Takip Numarasını Kopyala',
                  icon: Icon(
                    Icons.copy,
                    size: 18,
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: _pendingTrackingNumber),
                    );
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Takip numarası panoya kopyalandı.'),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _promptSaveAndContinue() async {
    final result = await showDialog<({String choice, String tracking})>(
      context: context,
      builder: (ctx) => _SaveSubmissionDialog(
        portalShortName: _currentPortal.shortName,
        initialTrackingNumber: _pendingTrackingNumber,
      ),
    );

    if (result == null || result.choice == 'cancel') {
      return;
    }

    final status = result.choice == 'submitted'
        ? ComplaintStatus.submitted
        : ComplaintStatus.draft;
    _pendingTrackingNumber = result.tracking;
    try {
      await widget.controller.recordIncidentSubmission(
        incidentId: _incidentId,
        draft: widget.draft,
        template: widget.template,
        portalId: _currentPortal.id,
        trackingNumber: result.tracking,
        status: status,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saveError = 'Başvuru geçmişe kaydedilemedi: $e';
      });
      return;
    }

    _pendingTrackingNumber = '';
    _saveError = null;
    if (!_completedPortalIds.contains(_currentPortal.id)) {
      _completedPortalIds.add(_currentPortal.id);
    }

    await _syncAndOfferSaveCapturedProfile();
    if (!mounted) return;
    final photoWarn = widget.controller.lastPhotoPersistWarning;
    if (photoWarn != null && photoWarn.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(photoWarn)),
      );
      widget.controller.lastPhotoPersistWarning = null;
    }
    if (_portalIndex + 1 < widget.portals.length) {
      _navigationEpoch++;
            _bridgeToken = PortalSecurityGuard.newBridgeToken();
      setState(() {
        _portalIndex++;
        _hasAutoFilledForCurrent = false;
        _biometricAttemptedThisSession = false;
        _isOnAuthOrigin = false;
        _sawLoginOriginForCurrent = false;
        _returnedToEntryAfterAuth = false;
        _currentAuthHost = null;
        _photosAttachedForCurrentPortal = false;
        _draftPhotosSentForCurrentPortal = false;
        _isLoading = !_currentPortal.isWhatsAppChannel;
        _statusMessage = null;
        _securityError = null;
        _lastReport = null;
        _showFieldDetails = false;
      });
      if (!_currentPortal.isWhatsAppChannel) {
        final ctrl = _ensureWebController();
        await ctrl.loadRequest(Uri.parse(_currentPortal.entryUrl));
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Olay ve başvuru geçmişinize kaydedildi.')),
      );
      Navigator.of(context).pop(
        PortalSubmissionResult(
          incidentId: _incidentId,
          completedPortalIds: List.unmodifiable(_completedPortalIds),
          remainingPortalIds: const [],
        ),
      );
    }
  }

  Future<void> _launchWhatsApp({required bool includePrefilledText}) async {
    final portal = _currentPortal;
    if (portal is! WhatsAppPortalAdapter) return;
    final plan = portal.prepareLaunch(
      profile: widget.controller.profile,
      draft: widget.draft,
      template: widget.template,
      includePrefilledText: includePrefilledText,
    );
    await Clipboard.setData(ClipboardData(text: plan.fullMessage));
    final launched =
        await launchUrl(plan.uri, mode: LaunchMode.externalApplication);
    if (!mounted) return;
    final message = !launched
        ? 'WhatsApp açılamadı; tam metin panoya kopyalandı.'
        : (plan.omittedPrefillDueToLength
            ? 'Metin ${WhatsAppPortalAdapter.maxPrefillLength} karakterden uzun olduğu için kesilmedi: tam metin panoya kopyalandı, WhatsApp sohbetine yapıştırın.'
            : 'Metin panoya kopyalandı, WhatsApp açılıyor.');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Widget _buildWhatsAppHandoffBody(WhatsAppPortalAdapter portal) {
    final summary = portal.buildClipboardSummary(
      profile: widget.controller.profile,
      draft: widget.draft,
      template: widget.template,
    );
    final exceedsPrefillLimit =
        summary.length > WhatsAppPortalAdapter.maxPrefillLength;
    final photoCount = widget.draft.photoPaths.length;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildSaveErrorBanner(),
        Card(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  portal.displayName,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 6),
                Text(portal.humanStepNote),
                if (exceedsPrefillLimit) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Not: Mesajınız ${summary.length} karakter (WhatsApp URL ön doldurma sınırı ${WhatsAppPortalAdapter.maxPrefillLength}). Metnin kesilmemesi için sohbet boş açılacak ve tam metin eksiksiz panoya kopyalanacaktır — sohbete yapıştırıp gönderebilirsiniz.',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
                if (photoCount > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    '📷 $photoCount fotoğrafınız hazır — WhatsApp sohbetinde ataç simgesinden ekleyebilirsiniz.',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Gönderilecek Mesaj',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: Theme.of(context).dividerColor),
            borderRadius: BorderRadius.circular(8),
          ),
          child: SelectableText(summary),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => _launchWhatsApp(includePrefilledText: true),
          icon: const Icon(Icons.chat_outlined),
          label: const Text("Metni Kopyala & WhatsApp'ı Aç"),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => _launchWhatsApp(includePrefilledText: false),
          icon: const Icon(Icons.open_in_new),
          label: const Text('Sohbeti Boş Aç (Bot Menüsü)'),
        ),
        const SizedBox(height: 16),
        FilledButton.tonalIcon(
          onPressed: _promptSaveAndContinue,
          icon: const Icon(Icons.check_circle_outline),
          label: Text(
            _portalIndex + 1 < widget.portals.length
                ? 'Gönderdim — Sıradaki Kuruma Geç'
                : 'Gönderdim / Kaydet',
          ),
        ),
      ],
    );
  }

  Widget _buildFieldChip(AutofillFieldReport f) {
    IconData icon;
    Color bg;
    switch (f.status) {
      case 'filled':
        icon = Icons.check_circle_outline;
        bg = Colors.green.withValues(alpha: 0.14);
        break;
      case 'ambiguous':
      case 'missing':
        icon = Icons.warning_amber_rounded;
        bg = Colors.orange.withValues(alpha: 0.20);
        break;
      default:
        icon = Icons.touch_app_outlined;
        bg = Colors.blue.withValues(alpha: 0.12);
    }
    final text = f.detail.isNotEmpty && f.status != 'filled'
        ? '${f.label}: ${f.detail}'
        : f.label;
    final isInteractive = f.status == 'missing' ||
        f.status == 'ambiguous' ||
        f.status == 'manual';
    final chipBody = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              style: const TextStyle(fontSize: 11),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    if (!isInteractive) return chipBody;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _focusFieldInWebView(f.key),
        child: chipBody,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final portal = _currentPortal;
    final report = _lastReport;
    final copySnippets = portal.buildCopySnippets(
      profile: widget.controller.profile,
      draft: widget.draft,
      template: widget.template,
    );
    final showFillButton =
        portal.supportsAssistedJsFill && !_isOnAuthOrigin;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) await _confirmExit();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            '${portal.shortName} (${_portalIndex + 1}/${widget.portals.length})',
          ),
          actions: [
            IconButton(
              tooltip: 'Metni Kopyala',
              onPressed: _copyDescription,
              icon: const Icon(Icons.copy),
            ),
            if (showFillButton)
              IconButton(
                tooltip: portal.authMode == PortalAuthMode.edevletManual
                    ? 'Metni Doldur'
                    : 'Tekrar Doldur',
                onPressed: () => _runAutofill(isManualTrigger: true),
                icon: const Icon(Icons.auto_fix_high),
              ),
          ],
        ),
        body: portal is WhatsAppPortalAdapter
            ? _buildWhatsAppHandoffBody(portal)
            : Column(
          children: [
            _buildSaveErrorBanner(),
            if (_securityError != null)
              Container(
                width: double.infinity,
                color: Theme.of(context).colorScheme.errorContainer,
                padding: const EdgeInsets.all(10),
                child: Text(
                  _securityError!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (_isOnAuthOrigin)
              Container(
                width: double.infinity,
                color: Colors.amber.withValues(alpha: 0.22),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Text(
                  (_currentPortal.id == 'edevlet_ebelediye' &&
                          _currentAuthHost != 'giris.turkiye.gov.tr' &&
                          _currentAuthHost != 'kimlik.turkiye.gov.tr')
                      ? '➡️ e-Devlet hizmet sayfasındasınız: alttaki "Uygulamaya Git" butonuna dokunun; e-Belediye açılınca "Yeni Kayıt" ve form otomatik yönlendirilecek.'
                      : '🔒 Resmi giriş ekranındasınız — uygulama bu sayfaya erişmez. Girişi tamamladıktan sonra hızlı kopyala / doldur aktif olur.',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.primaryContainer,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _statusMessage ?? portal.humanStepNote,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      if (report != null && report.fields.isNotEmpty)
                        TextButton(
                          onPressed: () => setState(
                            () => _showFieldDetails = !_showFieldDetails,
                          ),
                          child: Text(
                            _showFieldDetails ? 'Gizle' : 'Alanlar',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                  if (copySnippets.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: copySnippets
                            .map(
                              (snippet) => Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ActionChip(
                                  visualDensity: VisualDensity.compact,
                                  avatar: const Icon(Icons.copy, size: 14),
                                  label: Text(
                                    snippet.label,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  onPressed: () async {
                                    await Clipboard.setData(
                                      ClipboardData(text: snippet.text),
                                    );
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          '${snippet.label} panoya kopyalandı.',
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ],
                  if (_showFieldDetails &&
                      report != null &&
                      report.fields.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: report.fields.map(_buildFieldChip).toList(),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (showFillButton)
                        FilledButton.tonalIcon(
                          onPressed: () => _runAutofill(isManualTrigger: true),
                          icon: const Icon(Icons.auto_fix_high, size: 18),
                          label: Text(
                            portal.authMode == PortalAuthMode.edevletManual
                                ? 'Metni Doldur'
                                : 'Doldur',
                          ),
                        ),
                      if (showFillButton &&
                          widget.draft.photoPaths.isNotEmpty &&
                          !_photosAttachedForCurrentPortal &&
                          (!const {'cimer', 'ihbar_112', 'edevlet_ebelediye'}
                                  .contains(portal.id) ||
                              (report?.fields.any(
                                    (f) =>
                                        f.key == 'photo' &&
                                        f.status != 'skipped',
                                  ) ??
                                  false))) ...[
                        const SizedBox(width: 6),
                        FilledButton.tonalIcon(
                          onPressed: () async {
                            final webController = _webController;
                            if (webController == null) return;
                            final currentUrl = await webController.currentUrl();
                            if (!PortalSecurityGuard.isAllowedUrlString(
                              currentUrl,
                              _currentPortal,
                            )) {
                              return;
                            }
                            await webController.runJavaScript(
                              'if (window.__sikayetScrollToPhoto) window.__sikayetScrollToPhoto();',
                            );
                          },
                          icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                          label: Text('Foto (${widget.draft.photoPaths.length})'),
                        ),
                      ],
                      if (showFillButton) const SizedBox(width: 6),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _promptSaveAndContinue,
                          icon: const Icon(Icons.check, size: 18),
                          label: Text(
                            _portalIndex + 1 < widget.portals.length
                                ? 'Kaydet & Sonraki'
                                : 'Gönderdim / Kaydet',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (_isLoading) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: _loadError != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.wifi_off_outlined, size: 48),
                            const SizedBox(height: 12),
                            Text(
                              _loadError!,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () {
                                setState(() {
                                  _loadError = null;
                                  _isLoading = true;
                                  _hasAutoFilledForCurrent = false;
                                });
                                _ensureWebController().loadRequest(
                                  Uri.parse(portal.entryUrl),
                                );
                              },
                              icon: const Icon(Icons.refresh),
                              label: const Text('Yeniden Dene'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : WebViewWidget(controller: _ensureWebController()),
            ),
          ],
        ),
      ),
    );
  }
}

class _SaveSubmissionDialog extends StatefulWidget {
  final String portalShortName;
  final String initialTrackingNumber;

  const _SaveSubmissionDialog({
    required this.portalShortName,
    required this.initialTrackingNumber,
  });

  @override
  State<_SaveSubmissionDialog> createState() => _SaveSubmissionDialogState();
}

class _SaveSubmissionDialogState extends State<_SaveSubmissionDialog> {
  late final TextEditingController _trackingCtrl;

  @override
  void initState() {
    super.initState();
    _trackingCtrl = TextEditingController(text: widget.initialTrackingNumber);
  }

  @override
  void dispose() {
    _trackingCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${widget.portalShortName} — Başvuru Kaydı'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Formu resmi sitede başarıyla gönderdiyseniz takip numarasını (varsa) girip kaydedin:',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _trackingCtrl,
            decoration: const InputDecoration(
              labelText: 'Takip Numarası (Opsiyonel)',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Navigator.of(context).pop((choice: 'cancel', tracking: '')),
          child: const Text('Geri Dön'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context)
              .pop((choice: 'draft', tracking: _trackingCtrl.text.trim())),
          child: const Text('Taslak Olarak Kaydet'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context)
              .pop((choice: 'submitted', tracking: _trackingCtrl.text.trim())),
          child: const Text('Gönderdim / Kaydet'),
        ),
      ],
    );
  }
}
