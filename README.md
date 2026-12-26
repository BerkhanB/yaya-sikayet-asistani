# Yaya Şikayet Asistanı (`sikayet_uygulamasi`)

Yaya güvenliği ve kent düzeni ihlallerini (kaldırım işgali, hatalı park, yaya geçidi / metal duba talebi, inşaat önü yaya yolu eksikliği, su birikintisi vb.) fotoğraf, konum ve doğrulanmış mevzuat şablonlarıyla hızlıca resmi kurumlara iletmeye yardımcı olan **cihaz-öncelikli, sunucusuz, Flutter tabanlı** mobil ve web uygulaması.

## Temel Özellikler

- **Cihaz-Öncelikli Mahremiyet:** Kişisel profil, olay geçmişi ve yarım kalan taslaklar yalnızca cihazda **AES-256-GCM + Android Keystore / iOS Keychain** ile şifreli saklanır (`allowBackup=false`). Harici adres çözümleme varsayılan olarak kapalıdır.
- **İnsan Onaylı Resmi Portal Adaptörleri:**
  - **Beşiktaş Belediyesi** (`bridge360.besiktas.bel.tr`)
  - **112 İhbar Web** (`ihbar.ng112.gov.tr`, 3 adımlı sihirbaz)
  - CAPTCHA doğrulaması ve son gönderim her zaman kullanıcı tarafından tamamlanır; WebView yalnızca resmi HTTPS alan adlarında otomatik doldurma yapar.
- **14 Yaya Öncelikli Mevzuat Şablonu:** `assets/templates/pedestrian_templates.json` içinde belediye dilekçesi ve 112 kısa ihbar metni ayrı üretilir, kurum bazlı nihai karakter sınırları gönderim öncesinde doğrulanır.
- **Cihaz Üzerinde Plaka Tanıma & Doğrulama:** ML Kit OCR + etkileşimli araç/plaka yakınlaştırma ekranı (Web hafif modunda manuel giriş).
- **Olay + Çoklu Kurum Geçmişi & Atıf:** Aynı olay altında 112 ve belediye başvurularının ayrı takip no/metin kaydı ve önceki açık başvurulara tek dokunuşla resmi atıf.

## Geliştirme ve Doğrulama

```powershell
# JS adaptör DOM testleri
node --test test/adapters/js_adapters_test.mjs

# Statik analiz ve Flutter birim/widget testleri
flutter analyze
flutter test

# Proje ajan kiti doğrulaması
pwsh -NoProfile -File scripts/check_agent_kit.ps1

# Android debug APK ve Web derlemesi
flutter build apk --debug
flutter build web --no-tree-shake-icons
```

## Proje Belgeleri

- [AGENTS.md](AGENTS.md) — Mühendislik kuralları, güvenlik ve gizlilik sınırları
- [ROADMAP.md](ROADMAP.md) — Faz bazlı yol haritası ve güncel durum
- [docs/PROJECT_PLAN.md](docs/PROJECT_PLAN.md) — Mimari ve veri modelleri
- [docs/PORTAL_ADAPTERS.md](docs/PORTAL_ADAPTERS.md) — Portal adaptör standardı
- [docs/DECISIONS.md](docs/DECISIONS.md) — Alınan ürün ve mimari kararlar
