import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../app/app_controller.dart';
import '../../core/platform/biometric_auth_factory.dart';
import '../../core/validators/safe_path_validator.dart';
import '../../core/validators/turkish_validators.dart';
import '../../data/storage/consent_memory_repository.dart';
import '../../domain/models/address_alias.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_record.dart';
import '../../domain/models/complaint_template.dart';
import '../../domain/models/street_list.dart';
import '../../portals/bridge360_adapter.dart';
import '../../portals/istanbul_portals.dart';
import '../../portals/portal_adapter.dart';
import '../../portals/portal_description.dart';
import '../../portals/portal_security_guard.dart';
import '../../portals/ulakbel_adapter.dart';
import '../../portals/whatsapp_adapter.dart';
import '../shared/app_widgets.dart';
import '../shared/dialogs.dart';
import '../shared/keyboard.dart';
import 'portal_submission_parts.dart';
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
      if (decoded is Map<String, dynamic> && decoded['type'] == 'addressAlias') {
        await _rememberAddressAlias(decoded);
        return;
      }
      if (decoded is Map<String, dynamic> && decoded['type'] == 'streetList') {
        await _learnStreets(decoded, expectedPortal);
        return;
      }
    } catch (_) {
      // Fall through to report parser
    }
    _handleAutofillResult(rawMessage);
  }

  Future<void> _learnStreets(
    Map<String, dynamic> message,
    PortalAdapter portal,
  ) async {
    if (TurkishValidators.foldToAsciiUpper(widget.draft.city) != 'ISTANBUL') {
      return;
    }
    // A municipality's own form knows no other district.
    final district = portal.coverage.district ?? '${message['district']}';
    final seen = StreetList.fromPage(
      message,
      district: resolveIstanbulDistrict(district),
      at: DateTime.now(),
    );
    if (seen == null) return;
    try {
      await widget.controller.learnStreets(seen);
    } catch (_) {
      // The next complaint only has fewer suggestions.
    }
  }

  Future<void> _rememberAddressAlias(Map<String, dynamic> message) async {
    final alias = AddressAlias.approvedFor(
      widget.draft,
      level: '${message['level']}',
      name: '${message['name']}',
      official: '${message['official']}',
      at: DateTime.now(),
    );
    if (alias == null) return;
    try {
      await widget.controller.rememberAddressAlias(alias);
    } catch (_) {
      if (mounted) showMessage(context, 'Adres onayınız kaydedilemedi, bir daha sorulabilir.');
    }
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
            showMessage(
              context,
              '112 İhbar için JPG/JPEG/PNG ve en fazla 15 MB dosya seçin.',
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

  /// Brings the box that needs the user back into view on the official page.
  Future<void> _showProblem() async {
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
      await webController.runJavaScript(
        'if (window.__sikayetFocusField) window.__sikayetFocusField();',
      );
    } catch (_) {}
  }

  void _handleAutofillResult(String resultStr) {
    if (!mounted) return;
    final update = AutofillExecutionReport.parse(resultStr);
    // A photo upload reports only the photo. Replacing the whole list would
    // also resize the official page in the middle of the upload.
    final report = update.fields.length == 1
        ? _lastReport?.updatedBy(update) ?? update
        : update;
    AutofillFieldReport? photoField;
    for (final f in update.fields) {
      if (f.key == 'photo') {
        photoField = f;
      }
    }
    setState(() {
      _lastReport = report;
      _statusMessage = report.guidance;
      if (photoField != null) {
        if (photoField.status == 'filled') {
          _photosAttachedForCurrentPortal = true;
        } else if (photoField.status == 'missing') {
          _photosAttachedForCurrentPortal = false;
        }
      }
    });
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
        _statusMessage = 'Form dolduruluyor…';
      });
    }

    try {
      // Load adapter asset BEFORE checking live URL so there is zero asset-I/O
      // race window between URL verification and JavaScript execution.
      final [guide, script] = await Future.wait([
        rootBundle.loadString(PortalSecurityGuard.formGuideAsset),
        rootBundle.loadString(portal.autofillScriptAsset),
      ]);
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
      payload['addressNames'] = widget.controller.addressNamesFor(widget.draft);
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
        adapterScript: '${ProfileCaptureHelper.buildPassiveCaptureScript(portal)}\n$guide\n$script',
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
    await copyText(
      context,
      summary,
      message: 'Şikayet metni panoya kopyalandı.',
    );
  }

  Future<void> _confirmExit() async {
    final confirmed = await confirmPortalExit(
      context,
      unsent: _completedPortalIds.isEmpty ? 0 : _remainingPortalIds.length,
    );
    if (!confirmed || !mounted) return;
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
      final save = await askYesNo(
        context,
        title: 'Kimlik Seri No kaydedilsin mi?',
        message:
            'Girdiğiniz Kimlik Seri No ($masked) bundan sonraki CİMER başvurularında otomatik doldurulsun mu?\n\n'
            'Bu bilgi yalnızca sizin cihazınızda AES-256-GCM şifreli ve biyometrik/ekran kilidi korumalı olarak saklanır; hiçbir sunucuya gönderilmez.',
        yes: 'Evet, şifreli kaydet',
        no: 'Hayır',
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
        showMessage(
          context,
          'Kimlik Seri No şifreli olarak cihazınıza kaydedildi.',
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
    final save = await askYesNo(
      context,
      title: 'Bilgileriniz bu telefona kaydedilsin mi?',
      message:
          '$lines\n\nBu bilgiler yalnızca sizin cihazınızda şifreli (AES-256-GCM) olarak saklanır; biz kesinlikle toplamıyoruz ve hiçbir sunucuya gönderilmez. Sonraki başvurularda formları otomatik doldurmak için kullanılır.',
      yes: 'Evet, kaydet',
      no: 'Hayır',
    );
    if (save == true && mounted) {
      await widget.controller.saveProfile(
        diff.applyTo(widget.controller.profile),
      );
      if (!mounted) return;
      showMessage(
        context,
        'Bilgileriniz şifreli olarak cihazınıza kaydedildi.',
      );
    }
  }

  Widget _buildSaveError(String error) => NoticeCard(
        tone: NoticeTone.error,
        title: error,
        text: _pendingTrackingNumber.isEmpty
            ? null
            : 'Takip numarası: $_pendingTrackingNumber',
        actions: [
          if (_pendingTrackingNumber.isNotEmpty)
            OutlinedButton(
              onPressed: () => copyText(
                context,
                _pendingTrackingNumber,
                message: 'Takip numarası panoya kopyalandı.',
              ),
              child: const Text('Takip numarasını kopyala'),
            ),
        ],
      );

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
    showPhotoSaveWarning(context, widget.controller);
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
      });
      if (!_currentPortal.isWhatsAppChannel) {
        final ctrl = _ensureWebController();
        await ctrl.loadRequest(Uri.parse(_currentPortal.entryUrl));
      }
    } else {
      showMessage(context, 'Olay ve başvuru geçmişinize kaydedildi.');
      Navigator.of(context).pop(
        PortalSubmissionResult(
          incidentId: _incidentId,
          completedPortalIds: List.unmodifiable(_completedPortalIds),
          remainingPortalIds: const [],
        ),
      );
    }
  }

  Future<void> _launchWhatsApp(
    WhatsAppPortalAdapter portal, {
    required bool includePrefilledText,
  }) =>
      openWhatsAppChat(
        context,
        portal: portal,
        controller: widget.controller,
        draft: widget.draft,
        template: widget.template,
        includePrefilledText: includePrefilledText,
      );

  bool get _isLastPortal => _portalIndex + 1 >= widget.portals.length;

  Widget _buildWhatsAppHandoffBody(WhatsAppPortalAdapter portal) {
    final summary = portal.buildClipboardSummary(
      profile: widget.controller.profile,
      draft: widget.draft,
      template: widget.template,
    );
    final exceedsPrefillLimit =
        summary.length > WhatsAppPortalAdapter.maxPrefillLength;
    final photoCount = widget.draft.photoPaths.length;
    final error = _saveError;

    return AppPageBody(
      bottom: FilledButton(
        onPressed: _promptSaveAndContinue,
        child: Text(
          _isLastPortal
              ? 'Gönderdim / Kaydet'
              : 'Gönderdim — Sıradaki kuruma geç',
        ),
      ),
      children: [
        if (widget.portals.length > 1)
          PortalProgress(portals: widget.portals, current: _portalIndex),
        if (error != null) _buildSaveError(error),
        NoticeCard(
          title: portal.displayName,
          text: [
            portal.humanStepNote,
            if (exceedsPrefillLimit)
              'Not: Mesajınız ${summary.length} karakter (WhatsApp URL ön doldurma sınırı ${WhatsAppPortalAdapter.maxPrefillLength}). Metnin kesilmemesi için sohbet boş açılacak ve tam metin eksiksiz panoya kopyalanacaktır — sohbete yapıştırıp gönderebilirsiniz.',
            if (photoCount > 0)
              '$photoCount fotoğrafınız hazır — WhatsApp sohbetinde ataç simgesinden ekleyebilirsiniz.',
          ].join('\n\n'),
        ),
        const PageQuestion('Gönderilecek mesaj'),
        TextFrame(summary),
        FilledButton.icon(
          onPressed: () => _launchWhatsApp(portal, includePrefilledText: true),
          icon: const Icon(Icons.chat_outlined),
          label: const Text("Metni kopyala ve WhatsApp'ı aç"),
        ),
        OutlinedButton.icon(
          onPressed: () => _launchWhatsApp(portal, includePrefilledText: false),
          icon: const Icon(Icons.open_in_new),
          label: const Text('Sohbeti boş aç (bot menüsü)'),
        ),
      ],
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
      child: MessagePlace(
        hasButton: portal is WhatsAppPortalAdapter,
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          appBar: AppBar(
            title: Text(
              '${portal.shortName} (${_portalIndex + 1}/${widget.portals.length})',
            ),
            actions: [
              IconButton(
                tooltip: 'Metni kopyala',
                onPressed: _copyDescription,
                icon: const Icon(Icons.copy),
              ),
              if (showFillButton)
                IconButton(
                  tooltip: portal.authMode == PortalAuthMode.edevletManual
                      ? 'Metni doldur'
                      : 'Tekrar doldur',
                  onPressed: () => _runAutofill(isManualTrigger: true),
                  icon: const Icon(Icons.auto_fix_high),
                ),
            ],
          ),
          body: portal is WhatsAppPortalAdapter
              ? _buildWhatsAppHandoffBody(portal)
              : SettledKeyboardSpace(
                  child: Column(
            children: [
              for (final notice in <Widget>[
                if (_saveError case final error?) _buildSaveError(error),
                if (_securityError case final error?)
                  NoticeCard(tone: NoticeTone.error, text: error),
                if (_isOnAuthOrigin)
                  NoticeCard(
                    tone: NoticeTone.attention,
                    text: (_currentPortal.id == 'edevlet_ebelediye' &&
                            _currentAuthHost != 'giris.turkiye.gov.tr' &&
                            _currentAuthHost != 'kimlik.turkiye.gov.tr')
                        ? 'e-Devlet hizmet sayfasındasınız: alttaki "Uygulamaya Git" butonuna dokunun; e-Belediye açılınca "Yeni Kayıt" ve form otomatik yönlendirilecek.'
                        : 'Resmi giriş ekranındasınız — uygulama bu sayfaya erişmez. Girişi tamamladıktan sonra hızlı kopyala / doldur aktif olur.',
                  ),
              ])
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: notice,
                ),
              Container(
                width: double.infinity,
                color: Theme.of(context).colorScheme.surfaceContainer,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.portals.length > 1)
                      PortalProgress(
                        portals: widget.portals,
                        current: _portalIndex,
                      ),
                    if (portal.warning case final warning?)
                      Text(
                        warning,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              color: Theme.of(context).colorScheme.error,
                            ),
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _statusMessage ?? portal.humanStepNote,
                          ),
                        ),
                        if (report?.problem != null)
                          TextButton(
                            onPressed: _showProblem,
                            child: const Text('Göster'),
                          ),
                      ],
                    ),
                    if (copySnippets.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      CopySnippetChips(copySnippets),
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
                                  ? 'Metni doldur'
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
                              _isLastPortal
                                  ? 'Gönderdim / Kaydet'
                                  : 'Kaydet ve sonraki',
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
                    ? AppPageBody(
                        children: [
                          NoticeCard(
                            tone: NoticeTone.error,
                            title: 'Sayfa açılamadı',
                            text: _loadError,
                            actions: [
                              FilledButton(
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
                                child: const Text('Yeniden dene'),
                              ),
                            ],
                          ),
                        ],
                      )
                    : WebViewWidget(controller: _ensureWebController()),
              ),
            ],
          ),
                ),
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
      title: Text('${widget.portalShortName}: başvuru kaydı'),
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
              labelText: 'Takip numarası (isteğe bağlı)',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Navigator.of(context).pop((choice: 'cancel', tracking: '')),
          child: const Text('Geri dön'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context)
              .pop((choice: 'draft', tracking: _trackingCtrl.text.trim())),
          child: const Text('Taslak olarak kaydet'),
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
