import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../app/app_controller.dart';
import '../../core/validators/safe_path_validator.dart';
import '../../domain/models/complaint_draft.dart';
import '../../domain/models/complaint_record.dart';
import '../../domain/models/complaint_template.dart';
import '../../portals/portal_adapter.dart';
import '../../portals/portal_security_guard.dart';
import '../../portals/whatsapp_adapter.dart';

/// Native Android/iOS embedded WebView screen with strict HTTPS origin guard
/// and per-field autofill verification panel.
/// Always leaves CAPTCHA verification and final "Gönder" click to the user.
class PortalSubmissionScreen extends StatefulWidget {
  final AppController controller;
  final List<PortalAdapter> portals;
  final ComplaintDraft draft;
  final ComplaintTemplate template;

  const PortalSubmissionScreen({
    super.key,
    required this.controller,
    required this.portals,
    required this.draft,
    required this.template,
  });

  @override
  State<PortalSubmissionScreen> createState() => _PortalSubmissionScreenState();
}

class _PortalSubmissionScreenState extends State<PortalSubmissionScreen> {
  final _picker = ImagePicker();
  late final WebViewController _webController;
  late final String _incidentId;

  int _portalIndex = 0;
  bool _isLoading = true;
  bool _isOnAuthOrigin = false;
  bool _hasAutoFilledForCurrent = false;
  bool _photosAttachedForCurrentPortal = false;
  bool _savedAnySubmission = false;
  bool _showFieldDetails = false;
  String? _statusMessage;
  String? _securityError;
  AutofillExecutionReport? _lastReport;

  PortalAdapter get _currentPortal => widget.portals[_portalIndex];

  @override
  void initState() {
    super.initState();
    _incidentId = 'inc_${DateTime.now().millisecondsSinceEpoch}';
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'SikayetBridge',
        onMessageReceived: (JavaScriptMessage msg) async {
          final currentUrl = await _webController.currentUrl();
          if (!PortalSecurityGuard.isAllowedUrlString(
            currentUrl,
            _currentPortal,
          )) {
            if (mounted) {
              setState(() {
                _securityError =
                    'Güvenlik engeli: Yetkisiz alan adından gelen köprü mesajı reddedildi.';
              });
            }
            return;
          }
          _handleAutofillResult(msg.message);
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
            final uri = Uri.tryParse(url);
            final allowed =
                PortalSecurityGuard.isAllowedOrigin(uri, _currentPortal);
            final onAuth = !allowed &&
                PortalSecurityGuard.isAllowedAuthOrigin(uri, _currentPortal);
            setState(() {
              _isLoading = true;
              _isOnAuthOrigin = onAuth;
              _securityError = (allowed || onAuth)
                  ? null
                  : 'Güvenlik uyarısı: Sayfa beklenen resmi alan adı dışına yönlendi ($url). Otomatik doldurma durduruldu.';
            });
          },
          onPageFinished: (url) async {
            if (!mounted) return;
            if (_currentPortal.isWhatsAppChannel) return;
            final uri = Uri.tryParse(url);
            final allowed =
                PortalSecurityGuard.isAllowedOrigin(uri, _currentPortal);
            final onAuth = !allowed &&
                PortalSecurityGuard.isAllowedAuthOrigin(uri, _currentPortal);
            setState(() {
              _isLoading = false;
              _isOnAuthOrigin = onAuth;
              if (!allowed && !onAuth) {
                _securityError =
                    'Güvenlik engeli: Beklenen resmi alan adı (${_currentPortal.allowedHostnames.join(", ")}) doğrulanamadı. Otomatik doldurma engellendi.';
              }
            });
            if (allowed &&
                !_hasAutoFilledForCurrent &&
                _currentPortal.autoRunAutofillOnLoad) {
              _hasAutoFilledForCurrent = true;
              await _runAutofill();
            }
          },
        ),
      );

    if (!_currentPortal.isWhatsAppChannel) {
      _webController.loadRequest(Uri.parse(_currentPortal.entryUrl));
    } else {
      _isLoading = false;
    }

    _configureAndroidFileSelector();
  }

  void _configureAndroidFileSelector() {
    final platform = _webController.platform;
    if (platform is AndroidWebViewController) {
      platform.setOnShowFileSelector((FileSelectorParams params) async {
        // Security check: only attach user photos on verified official origin.
        final currentUrl = await _webController.currentUrl();
        if (!PortalSecurityGuard.isAllowedUrlString(
          currentUrl,
          _currentPortal,
        )) {
          if (mounted) {
            setState(() {
              _securityError =
                  'Güvenlik engeli: Yetkisiz alan adında dosya paylaşımı engellendi.';
            });
          }
          return const [];
        }

        final existing = widget.draft.photoPaths
            .where(
              (p) =>
                  SafePathValidator.isSafeImageFilePath(p) &&
                  File(p).existsSync(),
            )
            .toList();
        if (existing.isNotEmpty) {
          return existing.map((p) => Uri.file(p).toString()).toList();
        }
        final picked = await _picker.pickMultiImage(imageQuality: 88);
        return picked
            .where((x) => SafePathValidator.isSafeImageFilePath(x.path))
            .map((x) => Uri.file(x.path).toString())
            .toList();
      });
    }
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
    for (final f in report.fields) {
      if (f.key == 'photo') {
        photoField = f;
        break;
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
  }

  Future<void> _runAutofill() async {
    final currentUrl = await _webController.currentUrl();
    if (!PortalSecurityGuard.isAllowedUrlString(currentUrl, _currentPortal)) {
      if (mounted) {
        setState(() {
          _securityError =
              'Güvenlik engeli: Mevcut URL (${currentUrl ?? "bilinmiyor"}) izin verilen resmi HTTPS alan adı listesinde değil. Kişisel bilgi aktarımı durduruldu.';
          _statusMessage = null;
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _securityError = null;
        _statusMessage = 'Form hazır olması bekleniyor ve dolduruluyor...';
      });
    }

    try {
      final script =
          await rootBundle.loadString(_currentPortal.autofillScriptAsset);
      final payload = Map<String, dynamic>.from(
        _currentPortal.buildFillPayload(
          profile: widget.controller.profile,
          draft: widget.draft,
          template: widget.template,
        ),
      );
      payload['photosAlreadyUploaded'] = _photosAttachedForCurrentPortal;
      final payloadJson = jsonEncode(payload);

      await _webController.runJavaScript(script);
      await _webController.runJavaScript('''
        (async function() {
          try {
            if (typeof window.__sikayetAutofill === 'function') {
              const res = await window.__sikayetAutofill($payloadJson);
              SikayetBridge.postMessage(typeof res === 'string' ? res : JSON.stringify(res));
            } else {
              SikayetBridge.postMessage(JSON.stringify({ ok: false, error: 'Doldurma giriş noktası bulunamadı', fields: [], warnings: [] }));
            }
          } catch (e) {
            SikayetBridge.postMessage(JSON.stringify({ ok: false, error: String(e), fields: [], warnings: [String(e)] }));
          }
        })();
      ''');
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

  Future<void> _promptSaveAndContinue() async {
    final trackingCtrl = TextEditingController();
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${_currentPortal.shortName} — Başvuru Kaydı'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Formu resmi sitede başarıyla gönderdiyseniz takip numarasını (varsa) girip kaydedin:',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: trackingCtrl,
              decoration: const InputDecoration(
                labelText: 'Takip Numarası (Opsiyonel)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('cancel'),
            child: const Text('Geri Dön'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('draft'),
            child: const Text('Taslak Olarak Kaydet'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('submitted'),
            child: const Text('Gönderdim / Kaydet'),
          ),
        ],
      ),
    );

    if (choice == null || choice == 'cancel') {
      trackingCtrl.dispose();
      return;
    }

    final status = choice == 'submitted'
        ? ComplaintStatus.submitted
        : ComplaintStatus.draft;
    await widget.controller.recordIncidentSubmission(
      incidentId: _incidentId,
      draft: widget.draft,
      template: widget.template,
      portalId: _currentPortal.id,
      trackingNumber: trackingCtrl.text.trim(),
      status: status,
    );
    trackingCtrl.dispose();
    _savedAnySubmission = true;

    if (!mounted) return;
    if (_portalIndex + 1 < widget.portals.length) {
      setState(() {
        _portalIndex++;
        _hasAutoFilledForCurrent = false;
        _isOnAuthOrigin = false;
        _photosAttachedForCurrentPortal = false;
        _isLoading = !_currentPortal.isWhatsAppChannel;
        _statusMessage = null;
        _securityError = null;
        _lastReport = null;
        _showFieldDetails = false;
      });
      if (!_currentPortal.isWhatsAppChannel) {
        await _webController.loadRequest(Uri.parse(_currentPortal.entryUrl));
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Olay ve başvuru geçmişinize kaydedildi.')),
      );
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _launchWhatsApp({required bool includePrefilledText}) async {
    final portal = _currentPortal;
    if (portal is! WhatsAppPortalAdapter) return;
    final summary = portal.buildClipboardSummary(
      profile: widget.controller.profile,
      draft: widget.draft,
      template: widget.template,
    );
    await Clipboard.setData(ClipboardData(text: summary));
    final uri = portal.buildLaunchUri(
      profile: widget.controller.profile,
      draft: widget.draft,
      template: widget.template,
      includePrefilledText: includePrefilledText,
    );
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          launched
              ? 'Metin panoya kopyalandı, WhatsApp açılıyor.'
              : 'WhatsApp açılamadı; metin panoya kopyalandı.',
        ),
      ),
    );
  }

  Widget _buildWhatsAppHandoffBody(WhatsAppPortalAdapter portal) {
    final summary = portal.buildClipboardSummary(
      profile: widget.controller.profile,
      draft: widget.draft,
      template: widget.template,
    );
    final photoCount = widget.draft.photoPaths.length;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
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
    return Container(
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
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_savedAnySubmission);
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
                onPressed: _runAutofill,
                icon: const Icon(Icons.auto_fix_high),
              ),
          ],
        ),
        body: portal is WhatsAppPortalAdapter
            ? _buildWhatsAppHandoffBody(portal)
            : Column(
          children: [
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
                child: const Text(
                  '🔒 Resmi giriş ekranındasınız — uygulama bu sayfaya erişmez. Girişi tamamladıktan sonra hızlı kopyala / doldur aktif olur.',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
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
                          onPressed: _runAutofill,
                          icon: const Icon(Icons.auto_fix_high, size: 18),
                          label: Text(
                            portal.authMode == PortalAuthMode.edevletManual
                                ? 'Metni Doldur'
                                : 'Doldur',
                          ),
                        ),
                      if (showFillButton &&
                          widget.draft.photoPaths.isNotEmpty &&
                          !_photosAttachedForCurrentPortal) ...[
                        const SizedBox(width: 6),
                        FilledButton.tonalIcon(
                          onPressed: () async {
                            final currentUrl = await _webController.currentUrl();
                            if (!PortalSecurityGuard.isAllowedUrlString(
                              currentUrl,
                              _currentPortal,
                            )) {
                              return;
                            }
                            await _webController.runJavaScript(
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
              child: WebViewWidget(controller: _webController),
            ),
          ],
        ),
      ),
    );
  }
}
