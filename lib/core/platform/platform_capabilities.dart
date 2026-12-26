import 'package:flutter/foundation.dart';

/// Runtime platform capability flags without direct `dart:io` imports.
class PlatformCapabilities {
  static bool get isWeb => kIsWeb;

  /// Android/iOS support embedded WebView JS injection for official portals.
  /// Web falls back to "Copy Text & Open Portal" due to browser SOP.
  static bool get supportsWebViewAutofill => !kIsWeb;

  /// On-device Google ML Kit OCR runs on Android/iOS only.
  static bool get supportsOnDeviceAlpr => !kIsWeb;

  /// Native "Share Photo -> App" intent runs on Android/iOS.
  static bool get supportsNativeShareIntake => !kIsWeb;

  /// Native OS Geocoder (free, no rate limit) runs on Android/iOS.
  static bool get supportsNativeGeocoder => !kIsWeb;
}
