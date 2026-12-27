# Açık Sorunlar

Kaynak: 2026-12-27 incelemesi, commit `190709f` (satır numaraları bu commit'e göredir).
Kanıt: 🔬 çalıştırılarak doğrulandı · 📖 kod okumasıyla bulundu · 📱 gerçek cihazda ayrıca doğrulanmalı.

## Düzeltecek ajan için kurallar

1. Önce `AGENTS.md` ve ilgili skill'i oku. Sıra: P0 → P1 → P2. `fix/<konu>` dalında çalış.
2. Her madde için önce hatayı gösteren testi yaz, sonra düzelt. Mevcut testleri zayıflatma.
3. Düzelen maddeyi aynı commit'te bu dosyadan sil. Belgeyi etkileyen değişiklikte ilgili belgeyi de güncelle.
4. Commit öncesi `pwsh -NoProfile -File scripts/verify.ps1` geçmeli. Push ve `main`'e merge için kullanıcı onayı gerekir.

## P0 — Yanlış resmi başvuru veya veri kaybı

Açık P0 maddesi yok (S-01 – S-08 kapatıldı).

## P1 — Önemli işlev sorunları

- **S-09 · Galeri fotoğrafında konum büyük olasılıkla gelmiyor 📖📱** `android/app/src/main/AndroidManifest.xml` içinde `ACCESS_MEDIA_LOCATION` yok; Android bu izin olmadan EXIF konumunu gizler. İzin, fotoğraf seçici ve paylaşım yolu cihazda ayrı ayrı denenmeli.
- **S-10 · Elle düzeltme ile konum birbirini siliyor 📖** Mahalle/sokak düzeltilince koordinat siliniyor; sonraki fotoğrafın konumu elle yazılan adresi ezebiliyor (`lib/features/composer/composer_screen.dart:415`, `:1636`, `:1684`).
- **S-11 · Geçersiz plaka onaylı ekleniyor 🔬** `formatTurkishPlate` "asdf" için `null` dönüyor ama ekranlar ham metni kabul ediyor (`lib/features/composer/composer_screen.dart:780`, `lib/features/composer/plate_verification_dialog.dart:149`). Ekrandaki örnek "34 ABC 1234" ve "34 A 12345" de reddediliyor; geçerli harf/rakam gruplarını resmi kaynaktan doğrula. Yabancı/özel plaka için açık onay iste.
- **S-12 · Kaydedilen profil açık taslağa yansımıyor 🔬** İlk kullanımda ilçe Beşiktaş kalıyor. Yalnızca dokunulmamış taslak güncellenmeli.
- **S-13 · Aynı plaka için yanlış atıf 🔬** Olay başka yerdeyken "bu konu/konum hakkında… sorun devam etmektedir" yazılıyor (`lib/data/history/history_matcher.dart:241`). Plaka eşleşmesi için ayrı cümle gerekir.
- **S-16 · Gönderim öncesi zorunlu alan denetimi yok 📖** Mahalle ve profil eksikken portal açılıyor. `isReadyForBesiktas` ve `isReadyFor112` hiç kullanılmıyor; ikincisi zorunlu e-postayı da denetlemiyor (`lib/domain/models/user_profile.dart:47`).
- **S-17 · WebView bağlantı hatası ekranı yok 📖** Ağ/HTTP hatasında yeniden dene seçeneği gösterilmeli, doldurma çalışmamalı.
- **S-18 · Portal fotoğraf aktarımı 📖📱** HEIC, 112 için JPG/PNG'ye çevrilmiyor. Taslakta fotoğraf varsa dosya seçici hep onları veriyor, başka dosya seçilemiyor; tek dosya kabul eden alanlar dikkate alınmıyor (`lib/features/submission/portal_webview_mobile.dart:155`).
- **S-19 · Elle yazılan metin uyarısız siliniyor 📖** Konu, durum seçeneği veya atıf değişince iki metin de yenileniyor. "Yenile" yalnızca belediye metni için onay istiyor.
- **S-20 · Kurtarılabilir taslak ezilebiliyor 📖** "Devam Et / Temizle" seçilmeden yeni fotoğraf eklenince eski taslağın kaydı üzerine yazılıyor.
- **S-21 · İstanbul dışı konumda il düzeltilemiyor 📖** GPS başka il bulursa ekranda ili değiştirecek alan yok, ilçe listesi yalnızca İstanbul.
- **S-22 · Açılış hatasında sonsuz bekleme 📖** `initialize` içinde hata olursa yükleme simgesi kalıyor (`lib/app/app_controller.dart:158`).
- **S-23 · Fotoğraf kopyalama hatası gizleniyor 📖** Hata olursa olay fotoğrafsız kaydediliyor, kullanıcı bilmiyor (`lib/data/storage/incident_photo_store_mobile.dart:50`).

## P2 — Yayın hazırlığı ve bakım

- **S-25 · Android yayını 📖** Release derlemesi debug anahtarıyla imzalı, simge Flutter varsayılanı, `pubspec.yaml` açıklaması şablon metni, uygulama içinde gizlilik metni yok.
- **S-26 · iOS 📖** Kamera, fotoğraf ve konum izin açıklamaları eksik. Fotoğraf yolları mutlak kaydediliyor; güncelleme sonrası geçersiz kalabilir.
- **S-27 · Mahalle adı çift yazılıyor 📖** "CAFERAĞA MAHALLESİ Mahallesi" (`lib/data/templates/template_engine.dart:47`).
- **S-28 · Bellek 📖** Fotoğraflar tam boyutta bellekte tutuluyor, 76 px önizleme küçültülmeden çözülüyor.
- **S-29 · Web anahtar kaydı 📖** Güvenli depoya yazma hatası yutuluyor; sayfa yenilenince şifreli veri açılamayabilir (`lib/data/storage/secure_kv_store.dart:39`).
- **S-30 · Yerelleştirme ve atıf 📖** `flutter_localizations` yok; Nominatim kullanıldığında OpenStreetMap atfı gösterilmiyor.
- **S-31 · Bakım 📖** `composer_screen.dart` 2.070 satır, bölünmeli. `matchOfficialStreet`, `allowedPortalIds` ve `buildLaunchUri` yalnızca testlerde kullanılıyor. Sokak eşleştirme Dart ve iki JS dosyasında ayrı ayrı duruyor.
- **S-32 · Şablon dili 📖** Hatalı park şablonları, kullanıcının görmediği olayı kesinmiş gibi yazıyor ("…yayaları taşıt yoluna inmeye zorlamıştır"). Kural `pedestrian-templates` skill'inde.

## Kullanıcının karar vereceği konular (ajan kendiliğinden yapmaz)

- Üst klasördeki `personal_info.json` dosyasını kaldırmak ve OneDrive paylaşım ayarını kontrol etmek.
- Uygulama başkalarına açılmadan önce S-33 akışını ve gizlilik metnini bir KVKK uzmanına kontrol ettirmek.
- Lisans seçimi ve yaklaşık 84 MB'lık mevzuat PDF'lerinin depoda kalıp kalmayacağı.
