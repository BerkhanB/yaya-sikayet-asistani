import 'dart:convert';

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

  static bool _matchesHostPattern(String host, String pattern) {
    final p = pattern.toLowerCase();
    if (p.startsWith('*.')) {
      final suffix = p.substring(2);
      if (suffix.isEmpty) return false;
      return host == suffix || host.endsWith('.$suffix');
    }
    return host == p;
  }

  static bool isAllowedOrigin(Uri? uri, PortalAdapter portal) {
    if (uri == null) return false;
    if (uri.scheme.toLowerCase() != 'https') return false;
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return false;
    return portal.allowedHostnames
        .any((allowed) => _matchesHostPattern(host, allowed));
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
    return isAllowedUrlString(preUrl, portal) &&
        isAllowedUrlString(postUrl, portal);
  }

  /// Returns true only for HTTPS hosts declared in [portal.authHostnames].
  /// These hosts are strictly navigation-only (no JS autofill or file upload).
  static bool isAllowedAuthOrigin(Uri? uri, PortalAdapter portal) {
    if (uri == null) return false;
    if (uri.scheme.toLowerCase() != 'https') return false;
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return false;
    return portal.authHostnames
        .any((allowed) => _matchesHostPattern(host, allowed));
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
    if (!isMainFrame && captchaSubframeHosts.contains(host)) return true;
    return false;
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
  }) {
    final allowedHostsJson = jsonEncode(
      portal.allowedHostnames.map((h) => h.toLowerCase()).toList(),
    );
    final payloadJson = jsonEncode(payload);
    return '''
(async function() {
  try {
    const __allowedHosts = $allowedHostsJson;
    const __proto = String((window.location && window.location.protocol) || '').toLowerCase();
    const __host = String((window.location && window.location.hostname) || '').toLowerCase();
    const __hostOk = __allowedHosts.some((p) => p.startsWith('*.') ? (__host === p.slice(2) || __host.endsWith('.' + p.slice(2))) : __host === p);
    if (__proto !== 'https:' || !__hostOk) {
      if (typeof SikayetBridge !== 'undefined' && SikayetBridge.postMessage) {
        SikayetBridge.postMessage(JSON.stringify({
          ok: false,
          error: 'Güvenlik engeli: Sayfa alan adı (' + __host + ') doğrulanamadığı için veri enjeksiyonu durduruldu.',
          fields: [],
          warnings: ['Yetkisiz alan adı engellendi']
        }));
      }
      return;
    }
    $adapterScript
    if (typeof window.__sikayetAutofill === 'function') {
      const __res = await window.__sikayetAutofill($payloadJson);
      if (typeof SikayetBridge !== 'undefined' && SikayetBridge.postMessage) {
        SikayetBridge.postMessage(typeof __res === 'string' ? __res : JSON.stringify(__res));
      }
    } else if (typeof SikayetBridge !== 'undefined' && SikayetBridge.postMessage) {
      SikayetBridge.postMessage(JSON.stringify({ ok: false, error: 'Doldurma giriş noktası bulunamadı', fields: [], warnings: [] }));
    }
  } catch (e) {
    if (typeof SikayetBridge !== 'undefined' && SikayetBridge.postMessage) {
      SikayetBridge.postMessage(JSON.stringify({ ok: false, error: String(e), fields: [], warnings: [String(e)] }));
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

  int get filledCount => fields.where((f) => f.status == 'filled').length;

  int get attentionCount => fields
      .where((f) => f.status == 'missing' || f.status == 'ambiguous')
      .length;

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
