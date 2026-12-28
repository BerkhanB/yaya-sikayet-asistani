# Yaya Şikayet Asistanı (`sikayet_uygulamasi`)

Yaya güvenliği ve kent düzeni ihlallerini (kaldırım işgali, hatalı park, yaya geçidi / metal duba talebi, inşaat önü yaya yolu eksikliği, su birikintisi vb.) fotoğraf, konum ve doğrulanmış mevzuat şablonlarıyla hızlıca resmi kurumlara iletmeye yardımcı olan **cihaz-öncelikli, sunucusuz, Flutter tabanlı** mobil ve web uygulaması.

> **Durum:** Kişisel PoC. Otomatik testler geçiyor, gerçek cihazda şimdilik yalnızca Beşiktaş denendi ve bilinen hatalar var: [docs/ACIK_SORUNLAR.md](docs/ACIK_SORUNLAR.md). Resmi bir devlet uygulaması değildir.

## Temel Özellikler

- **Cihaz-Öncelikli Mahremiyet:** Kişisel profil, olay geçmişi ve yarım kalan taslaklar yalnızca cihazda **AES-256-GCM + Android Keystore / iOS Keychain** ile şifreli saklanır (`allowBackup=false`). Harici adres çözümleme varsayılan olarak kapalıdır; açılınca telefonun adres servisi (kapatılabilir) ve OpenStreetMap kullanılır.
- **İnsan Onaylı Resmi Portal Adaptörleri:**
  - **Bridge 360 kullanan 21 İstanbul ilçe belediyesi** (Beşiktaş dahil)
  - **112 İhbar Web** (`ihbar.ng112.gov.tr`, 3 adımlı sihirbaz)
  - **WhatsApp hatları:** İBB 153 ve 6 ilçe (metin hazırlanır, kullanıcı gönderir)
  - CAPTCHA doğrulaması ve son gönderim her zaman kullanıcı tarafından tamamlanır; WebView yalnızca resmi HTTPS alan adlarında otomatik doldurma yapar.
- **17 Yaya Öncelikli Mevzuat Şablonu:** `assets/templates/pedestrian_templates.json` içinde belediye dilekçesi ve 112 kısa ihbar metni ayrı üretilir, kurum bazlı nihai karakter sınırları gönderim öncesinde doğrulanır.
- **Fotoğrafla Hızlı Şikayet:** Ana sayfadaki kamera düğmesi veya paylaşılan fotoğraf; büyük plaka görünürse doğrudan "Bu araç hatalı park mı?" sorusu, ardından konu, adres, kurum ve metnin ayrı ayrı değiştirilebildiği tek kontrol ekranı. Fotoğraf yoksa "Fotoğrafsız bildir" aynı ekranı konu seçiminden başlatır.
- **Cihaz Üzerinde Plaka Tanıma & Doğrulama:** Açık kaynak modeller (FastALPR, ONNX Runtime) + etkileşimli araç/plaka yakınlaştırma ekranı (Web hafif modunda manuel giriş).
- **Olay + Çoklu Kurum Geçmişi & Atıf:** Aynı olay altında 112 ve belediye başvurularının ayrı takip no/metin kaydı ve önceki açık başvurulara tek dokunuşla resmi atıf.

## Geliştirme ve Doğrulama

Gereksinimler: Flutter 3.50.4, JDK 17 veya 21 (yayın denetimi `lintVitalRelease` yalnızca 21 ile çalışır), Node.js ve PowerShell 7 (`pwsh`).

```powershell
# Tüm denetimler: analiz, Flutter testleri, JS adaptör testleri, belge tutarlılığı
pwsh -NoProfile -File scripts/verify.ps1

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
- [docs/ACIK_SORUNLAR.md](docs/ACIK_SORUNLAR.md) — Bilinen hatalar ve kabul ölçütleri
- [docs/magaza/YAYIN_KILAVUZU.md](docs/magaza/YAYIN_KILAVUZU.md) — Google Play ve F-Droid yayın adımları
- [docs/magaza/GIZLILIK_POLITIKASI.md](docs/magaza/GIZLILIK_POLITIKASI.md) — Gizlilik politikası

## Lisans

[GPL-3.0](LICENSE). Plaka modelleri: [assets/models/README.md](assets/models/README.md). Google'sız konum paketi (MIT): [third_party/geolocator_android/DEGISIKLIKLER.md](third_party/geolocator_android/DEGISIKLIKLER.md).

Ana arter listesi (`assets/geo/istanbul_main_roads.json`): [İBB Açık Veri Portalı, UKOME ana arterler](https://data.ibb.gov.tr/dataset/ukome-yol-parcasi-bazinda-ana-arterler). Atıf 4.0 Uluslararası (CC BY 4.0) kapsamında lisanslanan kamu sektörü bilgilerini içerir ([lisans](https://data.ibb.gov.tr/license)). Mahalle sınırları ve sokakların haritadaki yerleri (`assets/geo/istanbul_street_points/`): © OpenStreetMap katkıda bulunanlar ([ODbL](https://www.openstreetmap.org/copyright)); bu dosyalar ODbL ile paylaşılır.
