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

- **S-10 · Elle düzeltme ile konum birbirini siliyor 📖** Mahalle/sokak düzeltilince koordinat siliniyor; sonraki fotoğrafın konumu elle yazılan adresi ezebiliyor (`lib/features/composer/composer_screen.dart:415`, `:1636`, `:1684`).
- **S-12 · Kaydedilen profil açık taslağa yansımıyor 🔬** İlk kullanımda ilçe Beşiktaş kalıyor. Yalnızca dokunulmamış taslak güncellenmeli.
- **S-17 · WebView bağlantı hatası ekranı yok 📖** Ağ/HTTP hatasında yeniden dene seçeneği gösterilmeli, doldurma çalışmamalı.
- **S-18 · Portal fotoğraf aktarımı 📖📱** HEIC, 112 için JPG/PNG'ye çevrilmiyor. Taslakta fotoğraf varsa dosya seçici hep onları veriyor, başka dosya seçilemiyor; tek dosya kabul eden alanlar dikkate alınmıyor (`lib/features/submission/portal_webview_mobile.dart:155`).
- **S-19 · Elle yazılan metin uyarısız siliniyor 📖** Konu, durum seçeneği veya atıf değişince iki metin de yenileniyor. "Yenile" yalnızca belediye metni için onay istiyor.
- **S-20 · Kurtarılabilir taslak ezilebiliyor 📖** "Devam Et / Temizle" seçilmeden yeni fotoğraf eklenince eski taslağın kaydı üzerine yazılıyor.
- **S-21 · İstanbul dışı konumda il düzeltilemiyor 📖** GPS başka il bulursa ekranda ili değiştirecek alan yok, ilçe listesi yalnızca İstanbul.

## P2 — Yayın hazırlığı ve bakım

- **S-25 · Android yayını 📖** Release derlemesi debug anahtarıyla imzalı, simge Flutter varsayılanı, `pubspec.yaml` açıklaması şablon metni, uygulama içinde gizlilik metni yok.
- **S-28 · Bellek 📖** Fotoğraflar tam boyutta bellekte tutuluyor, 76 px önizleme küçültülmeden çözülüyor.
- **S-30 · Yerelleştirme ve atıf 📖** `flutter_localizations` yok; Nominatim kullanıldığında OpenStreetMap atfı gösterilmiyor.
- **S-31 · Bakım 📖** `composer_screen.dart` 2.070 satır, bölünmeli. `matchOfficialStreet`, `allowedPortalIds` ve `buildLaunchUri` yalnızca testlerde kullanılıyor. Sokak eşleştirme Dart ve iki JS dosyasında ayrı ayrı duruyor.

## Kullanıcının karar vereceği konular (ajan kendiliğinden yapmaz)

- Üst klasördeki `personal_info.json` dosyasını kaldırmak ve OneDrive paylaşım ayarını kontrol etmek.
- Uygulama başkalarına açılmadan önce S-33 akışını ve gizlilik metnini bir KVKK uzmanına kontrol ettirmek.
- Lisans seçimi ve yaklaşık 84 MB'lık mevzuat PDF'lerinin depoda kalıp kalmayacağı.
