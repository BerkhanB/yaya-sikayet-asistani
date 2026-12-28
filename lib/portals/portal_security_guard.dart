import 'dart:convert';
import 'dart:math';

import '../domain/models/complaint_draft.dart';
import 'portal_adapter.dart';

class PortalDescriptionIssue {
  final String portalId;
  final String portalName;
  final int actualLength;
  final int minLength;
  final int maxLength;
  final String message;

  const PortalDescriptionIssue({
    required this.portalId,
    required this.portalName,
    required this.actualLength,
    required this.minLength,
    required this.maxLength,
    required this.message,
  });
}

/// Strict WebView origin/protocol/navigation validator and final description guard.
/// Prevents autofill JS, bridge messages, or file attachments from ever running
/// on redirected, non-HTTPS, or spoofed origins.
class PortalSecurityGuard {
  /// Loaded before every portal script: address matching and user guidance.
  static const String formGuideAsset = 'assets/adapters/form_guide.js';

  /// Explicitly permitted third-party CAPTCHA hosts for embedded subframes only.
  /// Never permitted for main-frame navigation or autofill JS injection.
  static const Set<String> captchaSubframeHosts = {
    'www.google.com',
    'www.gstatic.com',
    'recaptcha.net',
    'www.recaptcha.net',
    'hcaptcha.com',
    'newassets.hcaptcha.com',
    'js.hcaptcha.com',
    'assets.hcaptcha.com',
    'imgs.hcaptcha.com',
  };

  static bool isAllowedUrlString(String? rawUrl, PortalAdapter portal) {
    if (rawUrl == null || rawUrl.trim().isEmpty) return false;
    final uri = Uri.tryParse(rawUrl.trim());
    return isAllowedOrigin(uri, portal);
  }

  static int _allowedPort(String host, PortalAdapter portal) {
    final entry = Uri.parse(portal.entryUrl);
    return entry.host.toLowerCase() == host ? entry.port : 443;
  }

  static bool isAllowedOrigin(Uri? uri, PortalAdapter portal) {
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty) return false;
    final host = uri.host.toLowerCase();
    return portal.allowedHostnames.contains(host) &&
        uri.port == _allowedPort(host, portal);
  }

  /// Verifies that the WebView remained on the same verified official origin
  /// and navigation epoch both before and after an async file-picker prompt.
  static bool isFileSelectorOriginStillValid({
    required String? preUrl,
    required String? postUrl,
    required int preEpoch,
    required int postEpoch,
    required PortalAdapter portal,
  }) {
    if (preEpoch != postEpoch) return false;
    if (!isAllowedUrlString(preUrl, portal) || !isAllowedUrlString(postUrl, portal)) return false;
    return Uri.parse(preUrl!).origin == Uri.parse(postUrl!).origin;
  }

  /// Returns true only for HTTPS hosts declared in [portal.authHostnames].
  /// These hosts are strictly navigation-only (no JS autofill or file upload).
  static bool isAllowedAuthOrigin(Uri? uri, PortalAdapter portal) {
    if (uri == null) return false;
    if (uri.scheme.toLowerCase() != 'https') return false;
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return false;
    return uri.userInfo.isEmpty && uri.port == 443 && portal.authHostnames.contains(host);
  }

  /// Validates WebView navigation requests for both main-frame and subframes.
  /// - Main frame: HTTPS + exact [portal.allowedHostnames] or [portal.authHostnames].
  /// - Subframe: `about:blank`, HTTPS + [portal.allowedHostnames], or HTTPS +
  ///   [captchaSubframeHosts]. Blocks `http://`, `file://`, `javascript:`,
  ///   `intent://`, and arbitrary redirects.
  static bool isAllowedNavigation(
    Uri? uri,
    PortalAdapter portal, {
    required bool isMainFrame,
  }) {
    if (uri == null) return false;
    final raw = uri.toString().trim().toLowerCase();
    if (!isMainFrame && raw == 'about:blank') return true;
    if (uri.scheme.toLowerCase() != 'https') return false;
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return false;
    if (isAllowedOrigin(uri, portal)) return true;
    if (isMainFrame && isAllowedAuthOrigin(uri, portal)) return true;
    if (!isMainFrame && uri.port == 443 && uri.userInfo.isEmpty && captchaSubframeHosts.contains(host)) return true;
    return false;
  }

  /// A per-navigation capability: cross-origin frames cannot read the top-frame closure.
  static String newBridgeToken() => base64UrlEncode(
      List<int>.generate(32, (_) => Random.secure().nextInt(256)));

  static String? unwrapBridgeMessage(String raw, String token) {
    try {
      final data = jsonDecode(raw);
      if (data is Map && data['token'] == token && data['message'] is String) {
        return data['message'] as String;
      }
    } catch (_) {}
    return null;
  }

  /// Builds a single atomic JavaScript invocation that re-verifies
  /// `window.location.protocol === 'https:'` and exact hostname membership in
  /// [portal.allowedHostnames] inside the WebView JS context on the exact same
  /// execution tick before invoking `__sikayetAutofill(payload)`.
  /// Eliminates TOCTOU races between Dart's `currentUrl()` check and script execution.
  static String buildGuardedAutofillScript({
    required String adapterScript,
    required Map<String, dynamic> payload,
    required PortalAdapter portal,
    String? bridgeToken,
  }) {
    final allowedHostsJson = jsonEncode(
      portal.allowedHostnames.map((h) => h.toLowerCase()).toList(),
    );
    final payloadJson = jsonEncode(payload);
    final allowedOriginsJson = jsonEncode(portal.allowedHostnames.map((h) {
      final port = _allowedPort(h, portal);
      return 'https://$h${port == 443 ? '' : ':$port'}';
    }).toList());
    final tokenJson = jsonEncode(bridgeToken);
    return '''
(async function() {
  try {
    const __allowedHosts = $allowedHostsJson;
    const __proto = String((window.location && window.location.protocol) || '').toLowerCase();
    const __host = String((window.location && window.location.hostname) || '').toLowerCase();
    const __hostOk = __allowedHosts.includes(__host) && $allowedOriginsJson.includes(window.location.origin);
    if (__proto !== 'https:' || !__hostOk || window.top !== window) {
      return;
    }
    if ($tokenJson !== null) {
      const token = $tokenJson;
      const nativeBridge = window.SikayetBridge;
      Object.defineProperty(window, '__sikayetBridge', {
        configurable: true,
        value: Object.freeze({postMessage: function(raw) {
          if (window.top !== window || !$allowedOriginsJson.includes(window.location.origin)) return;
          nativeBridge.postMessage(JSON.stringify({token, message: String(raw)}));
        }})
      });
    }
    $adapterScript
    if (typeof window.__sikayetAutofill === 'function') {
      const __res = await window.__sikayetAutofill($payloadJson);
      if (window.__sikayetBridge) {
        window.__sikayetBridge.postMessage(typeof __res === 'string' ? __res : JSON.stringify(__res));
      }
    } else if (window.__sikayetBridge) {
      window.__sikayetBridge.postMessage(JSON.stringify({ ok: false, error: 'Doldurma giriş noktası bulunamadı', fields: [], warnings: [] }));
    }
  } catch (e) {
    if (window.__sikayetBridge) {
      window.__sikayetBridge.postMessage(JSON.stringify({ ok: false, error: String(e), fields: [], warnings: [String(e)] }));
    }
  }
})();
''';
  }

  /// Validates per-portal final descriptions against each portal's min/max
  /// character limits before opening submission WebView.
  static List<PortalDescriptionIssue> validateDescriptions(
    ComplaintDraft draft,
    List<PortalAdapter> portals,
  ) {
    final issues = <PortalDescriptionIssue>[];
    for (final portal in portals) {
      final text = draft.descriptionForPortal(portal.id).trim();
      final len = text.length;
      if (len == 0) {
        issues.add(
          PortalDescriptionIssue(
            portalId: portal.id,
            portalName: portal.shortName,
            actualLength: 0,
            minLength: portal.minDescriptionLength,
            maxLength: portal.maxDescriptionLength,
            message: '${portal.shortName} açıklama metni boş olamaz.',
          ),
        );
      } else if (len < portal.minDescriptionLength) {
        issues.add(
          PortalDescriptionIssue(
            portalId: portal.id,
            portalName: portal.shortName,
            actualLength: len,
            minLength: portal.minDescriptionLength,
            maxLength: portal.maxDescriptionLength,
            message:
                '${portal.shortName} açıklaması en az ${portal.minDescriptionLength} karakter olmalıdır (şu an: $len).',
          ),
        );
      } else if (len > portal.maxDescriptionLength) {
        issues.add(
          PortalDescriptionIssue(
            portalId: portal.id,
            portalName: portal.shortName,
            actualLength: len,
            minLength: portal.minDescriptionLength,
            maxLength: portal.maxDescriptionLength,
            message:
                '${portal.shortName} açıklaması en fazla ${portal.maxDescriptionLength} karakter olabilir (şu an: $len).',
          ),
        );
      }
    }
    return issues;
  }
}

class AutofillFieldReport {
  final String key;
  final String label;
  final String status; // filled | missing | ambiguous | manual | skipped
  final bool mandatory;
  final String detail;

  const AutofillFieldReport({
    required this.key,
    required this.label,
    required this.status,
    required this.mandatory,
    this.detail = '',
  });

  factory AutofillFieldReport.fromJson(Map<String, dynamic> json) {
    return AutofillFieldReport(
      key: (json['key'] ?? '') as String,
      label: (json['label'] ?? '') as String,
      status: (json['status'] ?? 'missing') as String,
      mandatory: (json['mandatory'] ?? false) as bool,
      detail: (json['detail'] ?? '') as String,
    );
  }
}

class AutofillExecutionReport {
  final bool ok;
  final String? error;
  final List<AutofillFieldReport> fields;
  final List<String> warnings;

  const AutofillExecutionReport({
    required this.ok,
    this.error,
    required this.fields,
    required this.warnings,
  });

  /// First field that waits for the user; the page is showing it.
  AutofillFieldReport? get problem => fields
      .where((f) => f.status == 'missing' || f.status == 'ambiguous')
      .firstOrNull;

  /// The one line above the official page: only what the user has to do next.
  String get guidance {
    if (error case final error?) return error;
    if (problem case final problem?) {
      return '${problem.label}: sayfada işaretli kutuyu tamamlayın.';
    }
    return 'Sayfada işaretli yeri izleyin.';
  }

  /// This report with the newer state of the fields in [update], e.g. of the
  /// photo alone after its upload.
  AutofillExecutionReport updatedBy(AutofillExecutionReport update) {
    final newer = {for (final f in update.fields) f.key: f};
    if (newer.isEmpty || !fields.any((f) => newer.containsKey(f.key))) {
      return update;
    }
    final merged = [
      for (final f in fields) newer.remove(f.key) ?? f,
      ...newer.values,
    ];
    final missing = merged.where((f) => f.status == 'missing');
    return AutofillExecutionReport(
      ok: update.ok && missing.isEmpty,
      error: update.error,
      fields: merged,
      warnings: [for (final f in missing) f.label],
    );
  }

  factory AutofillExecutionReport.parse(String rawJson) {
    try {
      final map = jsonDecode(rawJson) as Map<String, dynamic>;
      final fieldList = (map['fields'] as List<dynamic>? ?? const [])
          .map((e) => AutofillFieldReport.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
      return AutofillExecutionReport(
        ok: (map['ok'] ?? false) as bool,
        error: map['error']?.toString(),
        fields: fieldList,
        warnings: List<String>.from(map['warnings'] as List? ?? const []),
      );
    } catch (e) {
      return AutofillExecutionReport(
        ok: false,
        error: 'Yanıt ayrıştırılamadı: $e',
        fields: const [],
        warnings: const ['Otomatik doldurma yanıtı okunamadı.'],
      );
    }
  }
}
