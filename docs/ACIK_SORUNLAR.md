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

Açık P1 maddesi yok (S-09 – S-24, S-33 kapatıldı).

## P2 — Yayın hazırlığı ve bakım

- **S-25 · Android yayını 📖** Release derlemesi debug anahtarıyla imzalı, simge Flutter varsayılanı, `pubspec.yaml` açıklaması şablon metni, uygulama içinde gizlilik metni yok.
- **S-30 · Yerelleştirme ve atıf 📖** `flutter_localizations` yok; Nominatim kullanıldığında OpenStreetMap atfı gösterilmiyor.
- **S-31 · Bakım 📖** `composer_screen.dart` 2.070 satır, bölünmeli. `matchOfficialStreet`, `allowedPortalIds` ve `buildLaunchUri` yalnızca testlerde kullanılıyor. Sokak eşleştirme Dart ve iki JS dosyasında ayrı ayrı duruyor.

## Kullanıcının karar vereceği konular (ajan kendiliğinden yapmaz)

- Üst klasördeki `personal_info.json` dosyasını kaldırmak ve OneDrive paylaşım ayarını kontrol etmek.
- Uygulama başkalarına açılmadan önce S-33 akışını ve gizlilik metnini bir KVKK uzmanına kontrol ettirmek.
- Lisans seçimi ve yaklaşık 84 MB'lık mevzuat PDF'lerinin depoda kalıp kalmayacağı.
