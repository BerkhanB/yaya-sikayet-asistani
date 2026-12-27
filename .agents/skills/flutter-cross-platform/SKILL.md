---
name: flutter-cross-platform
description: >-
  Use this skill when adding Flutter dependencies, implementing platform-specific
  services (Android/iOS WebView, ML Kit, Share Intent, Geocoder, storage) while
  keeping Flutter Web compatible, or running analyze, test, and Android/Web builds.
---

# Flutter Cross-Platform (Android / iOS / Web) Runbook

Bu skill, tek Flutter kod tabanının **Android (tam özellikli PoC)**, **iOS (Faz 2)** ve **Web (indirmeden hafif mod)** üzerinde çakışmadan derlenmesini garanti eder.

## Platform Soyutlama Kuralları

1. **UI'da doğrudan native import yasak:** `dart:io`, `webview_flutter`, `google_mlkit_text_recognition`, `receive_sharing_intent`, `camera` ve `geocoding` yalnızca `*_mobile.dart` dosyalarında import edilir (ör. `lib/features/submission/portal_webview_mobile.dart`); diğer dosyalar `*_factory.dart` üzerinden erişir.
2. **Servis Arayüzü + Conditional Export:**
   - Arayüz `lib/domain/services/` içinde tanımlanır.
   - Mobil ve Web implementasyonları ayrı dosyalarda yazılır ve Dart conditional import ile bağlanır:
     ```dart
     export 'plate_recognition_stub.dart'
         if (dart.library.io) 'plate_recognition_mobile.dart';
     ```
     Varsayılan (stub) dosya Web'de de kullanılır; ayrı Web davranışı gerekiyorsa `*_web.dart` varsayılan yapılır.
3. **Yetenek Bayrakları (`PlatformCapabilities`):**
   - `supportsWebViewAutofill` (Android/iOS: `true`, Web: `false`)
   - `supportsOnDeviceAlpr` (Android/iOS: `true`, Web: `false`)
   - `supportsNativeShareIntake` (Android/iOS: `true`, Web: `false`)
   - UI, bu bayraklara bakarak Web'de temiz fallback (ör. *"Metni Kopyala & Portalı Aç"* butonu, manuel plaka alanı) gösterir; hata fırlatmaz.

## Kişisel Veri ve Bağımlılık Disiplini

- Yeni paket eklemeden önce Android, iOS ve Web uyumluluğunu kontrol et.
- Yeni izin gerekiyorsa `AndroidManifest.xml` ve `Info.plist` dosyalarını aynı değişiklikte güncelle; iOS'ta eksik açıklama uygulamayı çökertir.
- Ücretli API anahtarı gerektiren harita/OCR/AI paketlerini varsayılan bağımlılık yapma.
- `sikayet_uygulamasi` dizin ve paket adını daima ASCII tut.

## Standart Doğrulama Komutları

Kod değişikliğinden sonra `sikayet_uygulamasi/` içinde çalıştır:

```powershell
pwsh -NoProfile -File scripts/verify.ps1
```

Platform derleme kontrolleri (ilgili fazda):

```powershell
# Android debug APK
flutter build apk --debug

# Flutter Web hafif mod kontrolü
flutter build web --no-tree-shake-icons

# Bağlı Android telefona kurulum (adb mevcutsa)
adb devices
flutter install
```
