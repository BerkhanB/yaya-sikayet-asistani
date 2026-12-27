import 'package:webview_flutter/webview_flutter.dart';

/// Clears embedded WebView cookies, cache, and localStorage on mobile platforms.
/// No-ops cleanly on headless desktop/test runtimes without a WebView platform.
class PlatformWebViewDataCleaner {
  Future<void> clearAll() async {
    if (WebViewPlatform.instance == null) return;
    final cookieManager = WebViewCookieManager();
    await cookieManager.clearCookies();
    final controller = WebViewController();
    await controller.clearCache();
    await controller.clearLocalStorage();
  }
}
