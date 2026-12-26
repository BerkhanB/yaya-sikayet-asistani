---
name: flutter-cross-platform
description: >-
  Use this skill when adding Flutter dependencies, implementing platform-specific
  services (Android/iOS WebView, ML Kit, Share Intent, Geocoder, SQLite) while
  keeping Flutter Web compatible, or running analyze, test, and Android/Web builds.
---

# Flutter Cross-Platform (Android / iOS / Web) Runbook

Bu skill, tek Flutter kod tabanının **Android (tam özellikli PoC)**, **iOS (Faz 2)** ve **Web (indirmeden hafif mod)** üzerinde çakışmadan derlenmesini garanti eder.

## Platform Soyutlama Kuralları

1. **UI'da doğrudan native import yasak:** `lib/features/**` altındaki hiçbir dosya doğrudan `dart:io`, `webview_flutter`, `google_mlkit_text_recognition`, `receive_sharing_intent`, `sqflite` veya `geocoding` import etmez.
2. **Servis Arayüzü + Conditional Export:**
   - Arayüz `lib/domain/services/` içinde tanımlanır.
   - Mobil ve Web implementasyonları ayrı dosyalarda yazılır ve Dart conditional import ile bağlanır:
     ```dart
     export 'plate_recognition_stub.dart'
         if (dart.library.io) 'plate_recognition_mobile.dart'
         if (dart.library.html) 'plate_recognition_web.dart';
     ```
3. **Yetenek Bayrakları (`PlatformCapabilities`):**
   - `supportsWebViewAutofill` (Android/iOS: `true`, Web: `false`)
   - `supportsOnDeviceAlpr` (Android/iOS: `true`, Web: `false`)
   - `supportsNativeShareIntake` (Android/iOS: `true`, Web: `false`)
   - UI, bu bayraklara bakarak Web'de temiz fallback (ör. *"Metni Kopyala & Portalı Aç"* butonu, manuel plaka alanı) gösterir; hata fırlatmaz.

## Kişisel Veri ve Bağımlılık Disiplini

- Yeni paket eklemeden önce Android, iOS ve Web uyumluluğunu kontrol et.
- Ücretli API anahtarı gerektiren harita/OCR/AI paketlerini varsayılan bağımlılık yapma.
- `sikayet_uygulamasi` dizin ve paket adını daima ASCII tut.

## Standart Doğrulama Komutları

Kod değişikliğinden sonra `sikayet_uygulamasi/` içinde çalıştır:

```powershell
flutter analyze
flutter test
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
