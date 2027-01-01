# PROJECT_PLAN — Kaldırımlar (`sikayet_uygulamasi`)

## 1. Ürün Vizyonu

Vatandaşların sokakta karşılaştığı yaya güvenliği ve kent düzeni sorunlarını (kaldırım işgali, hatalı park, metal duba / yaya geçidi ihtiyacı, su biriken yollar, bozuk/kirli kaldırımlar vb.) **fotoğraf çekip paylaşarak 15–30 saniye içinde** ilgili resmi kurumlara iletebilmesi.

Tasarımın üç temel direği:
1. **Sıfır Tekrar:** Kişisel bilgiler, sık kullanılan adresler, resmi dilekçe kalıpları ve geçmiş şikayet takip numaraları bir kez kaydedilir.
2. **Cihaz-Öncelikli Mahremiyet ve Sıfır Sunucu Maliyeti:** Kişisel veriler yalnızca kullanıcının cihazında durur. Uygulama başka vatandaşlarla paylaşıldığında sunucu/API maliyeti veya merkezi KVKK veri sorumlusu riski oluşmaz.
3. **Sürdürülebilir Modülerlik:** Yeni şablonlar, yeni belediyeler, CİMER gibi ulusal sistemler, AI yönlendirmesi ve yerel küçük sınıflandırma modelleri çekirdek mimariyi bozmadan eklenebilir.

---

## 2. Platform Stratejisi (Android + iOS + Web)

Tek **Flutter** kod tabanı 3 hedefe derlenir; yetenek matrisi platform sınırlarına göre açıkça tanımlanır:

| Katman | Android (Faz 1) | iOS (Faz 2) | Web — İndirmeden (Faz 2) |
| :--- | :--- | :--- | :--- |
| Profil & Şablon Motoru | Tam (yerel şifreli) | Tam (yerel şifreli) | Tam (tarayıcı `localStorage`, şifreli) |
| Geçmiş & Atıf Motoru | Tam (şifreli SharedPreferences kaydı) | Tam (şifreli SharedPreferences kaydı) | Hafif (`localStorage` + JSON dışa aktarım) |
| GPS + EXIF Konum | GPS + telefonun adres servisi + Nominatim (izin varsayılan kapalı) | Aynı | Browser GPS + EXIF + Nominatim (aynı izin) |
| Fotoğraf Paylaşma | Native Share Intent | iOS Share Extension | Dosya seç / sürükle-bırak |
| Plaka Tanıma | Cihaz içi açık kaynak modeller (ONNX Runtime) | Aynı modeller (iOS 16+; henüz derlenmedi) | Manuel giriş (veya opsiyonel eklenti) |
| Portal Gönderimi | Gömülü WebView + JS otomatik doldurma (CAPTCHA kullanıcıda) | Gömülü WebView + JS otomatik doldurma (CAPTCHA kullanıcıda) | **"Metni Kopyala & Portalı Yeni Sekmede Aç"** (tarayıcı Same-Origin kısıtı nedeniyle) |

**Kural:** Web derlemesi her zaman çalışır durumda tutulur; `dart:io` ve mobile-only paketler yalnızca koşullu export ile seçilen `*_mobile.dart` dosyalarında import edilir.

---

## 3. Hedef Dizin Mimarisi (`sikayet_uygulamasi/`)

```text
sikayet_uygulamasi/
├── AGENTS.md                         # Bağlayıcı ajan kuralları
├── ROADMAP.md                        # Faz bazlı ilerleme takibi
├── SKILLS.md                         # Workspace skill dizini
├── docs/
│   ├── PROJECT_PLAN.md               # Bu belge (genel mimari & veri modeli)
│   ├── PORTAL_ADAPTERS.md            # Belediye / 112 / CİMER adaptör standardı
│   ├── DECISIONS.md                  # Karar günlüğü
│   ├── ACIK_SORUNLAR.md              # Bilinen hatalar ve kabul ölçütleri
│   └── mevzuat/                      # Şablonların dayandığı mevzuat arşivi
├── scripts/                          # verify.ps1 (tek komut) ve check_agent_kit.ps1
├── .agents/skills/                   # Otomatik keşfedilen proje skill'leri
├── assets/
│   ├── templates/
│   │   └── pedestrian_templates.json # Toplu yaya öncelikli şablonlar
│   ├── geo/
│   │   ├── istanbul_neighborhoods.json, istanbul_street_points/  # OpenStreetMap
│   │   ├── municipal_streets/        # Belediyelerin açık verisi (ayrı lisans)
│   │   └── besiktas_districts.json   # Beşiktaş mahalle listesi & eşleştirme verisi
│   └── adapters/
│       ├── bridge360.js              # Bridge 360 (Beşiktaş + 20 İstanbul ilçesi) WebView doldurucu
│       └── ihbar_112.js              # 112 İhbar Web React/AntD doldurucu
└── lib/
    ├── main.dart
    ├── app/                          # AppController: durum yönetimi ve servis kayıtları
    ├── core/
    │   ├── validators/               # T.C. Kimlik, TR telefon, TR plaka doğrulama
    │   ├── geo/                      # Haversine mesafe, Türkçe fuzzy eşleştirme
    │   └── platform/                 # Platform yetenek algılama & conditional exports
    ├── domain/
    │   ├── models/                   # UserProfile, ComplaintDraft, ComplaintRecord, ComplaintTemplate
    │   └── services/                 # PhotoTriage kuralları; arayüzler: PlateRecognitionService, GeocodingService, ShareIntakeService,
    │                                 # ProfileRepository, HistoryRepository, TemplateMatcherService, TextEnhancerService
    ├── data/
    │   ├── storage/                  # AES-GCM şifreleme; profil, geçmiş, taslak ve fotoğraf depoları
    │   ├── history/                  # HistoryMatcher & CitationFormatter
    │   ├── share/                    # Paylaşılan fotoğrafı alma (ve Web stub)
    │   ├── templates/                # JSON yükleyici, TemplateEngine, KeywordTemplateMatcher
    │   ├── enhancers/                # PassthroughEnhancer (Faz 1), gelecekteki AiHandoffEnhancer (Faz 3)
    │   ├── geo/                      # EXIF + GPS + telefonun adres servisi + Nominatim
    │   └── alpr/                     # Plaka modelleri + TR plaka ayrıştırıcı (ve Web stub)
    ├── portals/
    │   ├── portal_adapter.dart       # PortalAdapter kontratı
    │   ├── portal_registry.dart      # Konum & kategoriye göre portal çözümleyici
    │   ├── portal_security_guard.dart # WebView alan adı koruması & karakter sınırları
    │   ├── bridge360_adapter.dart    # Bridge 360 ortak adaptörü
    │   ├── besiktas_adapter.dart     # Beşiktaş yapılandırması
    │   ├── portal_description.dart   # Kurum seçiminde görünen neden, yöntem ve giriş bilgisi
    │   ├── istanbul_portals.dart     # İlçe listesi, Bridge 360 ve WhatsApp kayıtları
    │   ├── whatsapp_adapter.dart     # WhatsApp yönlendirme adaptörü
    │   └── ihbar112_adapter.dart     # 112 İhbar Web adaptörü
    └── features/
        ├── home/                     # Ana sayfa (`StartView`), alt çubuk & fotoğraf paylaşım girişi
        ├── quick/                    # Tüm şikayetler: konu seçimi (fotoğraf arka planda okunur), araç/plaka/park yeri, özet satırlı kontrol ekranı
        ├── shared/                   # Ortak tasarım: panel, uyarı, pencere, adres alanları, tarih seçimi
        ├── submission/               # Gömülü WebView doldurma ekranı (ve Web Kopyala/Aç ekranı)
        ├── history/                  # Başvurularım: arama, durum süzgeci, kısa kartlar; ayrıntı sayfası (`IncidentPage`), yedekleme
        └── settings/                 # Ayarlar listesi ve alt sayfaları: kimlik, adres, gizlilik, görünüm, veri, yardım
```

---

## 4. Çekirdek Veri Modelleri

### 4.1 `UserProfile` (Yalnızca Cihazda — AES-256-GCM + Keystore/Keychain)
- `firstName`, `lastName` (Beşiktaş için `fullName` birleştirilir, 112 için ayrı kullanılır)
- `identityNumber` (11 hane, algoritma doğrulamalı)
- `birthDay`, `birthMonth`, `birthYear`
- `phoneNumber` (10 hane `5XXXXXXXXX` normalize)
- `email` (112 için zorunlu, Beşiktaş için opsiyonel)
- `defaultCity` (varsayılan `İSTANBUL`), `defaultDistrict` (`BEŞİKTAŞ`), `defaultNeighborhood`, `defaultStreet`, `defaultAddress`
- Gizlilik tercihleri: `allowExternalGeocoding` (**varsayılan `false`** — açıkça izin verilmedikçe GPS koordinatları harici adres servisine gönderilmez, harita ve adres arama da açılmaz), `usePhoneAddressService` (varsayılan `true`; yalnızca bu izinle birlikte geçerli, adresi önce telefonun servisine sorar), `shareFullAddressWith112` (**varsayılan `false`** — kapalıyken 112 "Adresiniz" alanına yalnızca ilçe yazılır), `autoCheckConsents` (varsayılan `true`)

### 4.2 `ComplaintTemplate` (`assets/templates/pedestrian_templates.json`)
- `id` (örn. `sidewalk_parking_vehicle`)
- `title` (örn. `Kaldırım İşgali (Hatalı Park)`)
- `label` (yalnızca uygulama ekranlarındaki ad; `title`/`shortTitle` resmi sitelere gider ve ekran için değiştirilmez)
- `shortTitle`, `groupIds` (arayüzdeki 4 ana grup: `hatali_park`, `kaldirim_isgali`, `yaya_altyapi`, `temizlik_aydinlatma`)
- `category` (`yaya_guvenligi`, `altyapi`, `temizlik`, `trafik`)
- `defaultPortals` (`ihbar_112`, `besiktas_bel` = "ilgili ilçe belediyesi", `metropolitan_municipality` = "önce büyükşehir"; gerçek kurumu konuma göre `PortalRegistry` seçer)
- `besiktasContentType` (`ŞİKAYET` / `TALEP`; tüm Bridge 360 belediyelerinde kullanılır)
- `requiresPlate` (`bool`)
- `keywords` (yerel `KeywordTemplateMatcher` için Türkçe anahtar kelimeler; ağırlıklar kodda)
- `subOptions` (metni değiştiren durum seçenekleri: `id`, `label`, `text`, `shortText`, `actionText`, `safetyAlert`)
- `authorityNote` (kurum seçiminde sorumluyu anlatan not)
- `elsewhere` (büyükşehir belediyesi olmayan illerde değişen metin parçaları)
- `bodyTemplate` (yer tutuculu belediye dilekçesi) ve `portalBodyTemplates` (kuruma özel metin, örn. `ihbar_112`)
- `optionalPromptHint` (Faz 3 AI yönlendirmesi için hazır ipucu alanı)

### 4.3 `ComplaintDraft` (Hazırlanan Şikayet)
- `templateId` (konu seçilmeden saklanan fotoğraflı taslakta boş), `selectedPortals`
- `photoPaths` (yerel çalışma dosyaları; galeri bağlantısı varsa klasör adı taşır, bkz. `GalleryPhotos.linkOf`)
- `latitude`, `longitude`, `locationSource` (`exif` | `gps` | `manual`)
- `city`, `district`, `neighborhood`, `street`, `doorNo`, `extraAddress`
- `plateCandidates` (`List<PlateCandidate>`; kaynak fotoğraf ve kullanıcı onayı taşır) — metne yalnızca onaylananlar (`detectedPlates`) girer
- `vehicleDescription` (opsiyonel marka/renk), `selectedSubOptionId`, `includeCoordinatesInText`, `observedAt`
- `userNote` (kullanıcının kısa ek notu)
- `referencedRecordIds` (geçmişten atıf yapılan kayıtlar)
- `renderedDescription` (belediye metni) ve `portalDescriptions` (kuruma özel metin); ikisi de kullanıcı tarafından düzenlenebilir

### 4.4 `ComplaintRecord` & `PortalSubmission` (Olay + Kurum Başvuruları)
- `ComplaintRecord` (Olay): `id`, `createdAt`, `observedAt`, `templateId`, `templateTitle`, `category`, `latitude`, `longitude`, `city`, `district`, `neighborhood`, `street`, `doorNo`, `extraAddress`, `plates`, `description`, `photoPaths` (galerideki fotoğrafa `content://` bağlantısı; uygulama kamerasının çekimi hemen, paylaşılan veya kırpılan fotoğraf başvuru kaydedilirken galeriye eklenir, yalnızca bu yapılamazsa (Android 10 öncesi) uygulamada tek kopya. "Yeniden kullan" fotoğrafların geçici kopyasını yeni şikayete taşır; cihaz-yerel, JSON dışa/içe aktarmada şeritlenir ve `SafePathValidator` ile doğrulanır), `referencedRecordIds`
- `submissions` (`List<PortalSubmission>`): Tek olay altında her kurumun ayrı başvurusu (`portalId`, `trackingNumber`, `status` [`draft` | `submitted` | `resolved`], `submittedAt`, `submittedDescription` — kuruma gönderilen nihai metin ayrı saklanır)

---

## 5. Modüler Gelecek Kancaları (Faz 1'de Hazır, Sonra Aktif)

1. **`TextEnhancerService` (Faz 3 — AI Yönlendirmesi):**
   - Faz 1 implementasyonu: `PassthroughEnhancer` (metni değiştirmez, UI'da kapalı/gizli).
   - Faz 3 implementasyonu: `AiHandoffEnhancer` — kullanıcının mevcut ChatGPT / Claude / Gemini uygulamasını hazır prompt + fotoğrafla açar, dönüşte panodaki metni yakalar.
2. **`TemplateMatcherService` (Faz 1 Anahtar Kelime → Faz 3 Yerel Küçük Model):**
   - Arayüz: `Future<List<TemplateMatch>> rankTemplates(String freeText, List<ComplaintTemplate> templates, {bool hasPlate})`
   - Faz 1 implementasyonu: Türkçe normalizasyonlu (ı/i, ş/s, ğ/g, ç/c, ö/o, ü/u) anahtar kelime ve ifade skorlayıcı.
   - Faz 3 implementasyonu: Aynı arayüzü uygulayan küçük bir on-device sınıflandırma/embedding modeli (TFLite / ONNX).
3. **`PortalRegistry` (Faz 4 — Çoklu Belediye + CİMER):**
   - Konuma (il/ilçe) ve kategoriye göre ilgili adaptörleri otomatik listeler (`belediye` + `emniyet/112` + `ulusal/cimer`).
