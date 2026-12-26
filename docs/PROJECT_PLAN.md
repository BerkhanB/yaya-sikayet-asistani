# PROJECT_PLAN — Yaya Öncelikli Modüler Şikayet Asistanı (`sikayet_uygulamasi`)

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
| Profil & Şablon Motoru | Tam (yerel şifreli) | Tam (yerel şifreli) | Tam (`localStorage` / IndexedDB) |
| Geçmiş & Atıf Motoru | Tam (SQLite) | Tam (SQLite) | Hafif (IndexedDB + JSON dışa aktarım) |
| GPS + EXIF Konum | Native Geocoder + Nominatim | Native CLGeocoder + Nominatim | Browser GPS + EXIF + Nominatim |
| Fotoğraf Paylaşma | Native Share Intent | iOS Share Extension | Dosya seç / sürükle-bırak |
| Plaka Tanıma | On-device ML Kit (ücretsiz) | On-device ML Kit (ücretsiz) | Manuel giriş (veya opsiyonel eklenti) |
| Portal Gönderimi | Gömülü WebView + JS otomatik doldurma (CAPTCHA kullanıcıda) | Gömülü WebView + JS otomatik doldurma (CAPTCHA kullanıcıda) | **"Metni Kopyala & Portalı Yeni Sekmede Aç"** (tarayıcı Same-Origin kısıtı nedeniyle) |

**Kural:** Web derlemesi her zaman çalışır durumda tutulur; hiçbir UI dosyası doğrudan `dart:io` veya mobile-only paket import etmez.

---

## 3. Hedef Dizin Mimarisi (`sikayet_uygulamasi/`)

```text
sikayet_uygulamasi/
├── AGENTS.md                         # Bağlayıcı ajan kuralları
├── ROADMAP.md                        # Faz bazlı ilerleme takibi
├── SKILLS.md                         # Workspace skill dizini
├── docs/
│   ├── PROJECT_PLAN.md               # Bu belge (genel mimari & veri modeli)
│   └── PORTAL_ADAPTERS.md            # Belediye / 112 / CİMER adaptör standardı
├── .agents/skills/                   # Otomatik keşfedilen proje skill'leri
├── assets/
│   ├── templates/
│   │   └── pedestrian_templates.json # Toplu yaya öncelikli şablonlar
│   ├── geo/
│   │   └── besiktas_districts.json   # Beşiktaş mahalle listesi & eşleştirme verisi
│   └── adapters/
│       ├── bridge360.js              # Bridge 360 (Beşiktaş + 20 İstanbul ilçesi) WebView doldurucu
│       └── ihbar_112.js              # 112 İhbar Web React/AntD doldurucu
└── lib/
    ├── main.dart
    ├── app/                          # Tema, router, DI (servis kayıtları)
    ├── core/
    │   ├── validators/               # T.C. Kimlik, TR telefon, TR plaka doğrulama
    │   ├── geo/                      # Haversine mesafe, Türkçe fuzzy eşleştirme
    │   └── platform/                 # Platform yetenek algılama & conditional exports
    ├── domain/
    │   ├── models/                   # UserProfile, ComplaintDraft, ComplaintRecord, Template, PortalMetadata
    │   └── services/                 # Arayüzler: PortalSubmissionService, PlateRecognitionService,
    │                                 # GeocodingService, TemplateMatcherService, TextEnhancerService
    ├── data/
    │   ├── storage/                  # Profil & geçmiş repository implementasyonları (SQLite / Web)
    │   ├── templates/                # JSON yükleyici, TemplateEngine, KeywordTemplateMatcher
    │   ├── enhancers/                # PassthroughEnhancer (Faz 1), gelecekteki AiHandoffEnhancer (Faz 3)
    │   ├── geo/                      # EXIF + OS Geocoder + Nominatim servisleri
    │   └── alpr/                     # ML Kit OCR + TR plaka ayrıştırıcı (ve Web stub)
    ├── portals/
    │   ├── portal_adapter.dart       # PortalAdapter kontratı
    │   ├── portal_registry.dart      # Konum & kategoriye göre portal çözümleyici
    │   ├── besiktas_adapter.dart     # Beşiktaş Belediyesi adaptörü
    │   └── ihbar112_adapter.dart     # 112 İhbar Web adaptörü
    └── features/
        ├── home/                     # Hızlı şikayet oluşturma & fotoğraf paylaşım girişi
        ├── composer/                 # Şablon seçimi, konum/plaka, geçmiş atıf seçimi, önizleme
        ├── submission/               # Gömülü WebView doldurma ekranı (ve Web Kopyala/Aç ekranı)
        ├── history/                  # Geçmiş şikayetler, takip numarası girişi, Talep Sorgula
        └── profile/                  # Kişisel bilgiler, varsayılan adresler, yedekleme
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
- Gizlilik tercihleri: `allowExternalGeocoding` (**varsayılan `false`** — açıkça izin verilmedikçe GPS koordinatları harici adres servisine gönderilmez), `shareFullAddressWith112` (**varsayılan `false`** — kapalıyken 112 "Adresiniz" alanına yalnızca ilçe yazılır), `autoCheckConsents` (varsayılan `true`)

### 4.2 `ComplaintTemplate` (`assets/templates/pedestrian_templates.json`)
- `id` (örn. `sidewalk_parking_vehicle`)
- `title` (örn. `Kaldırım İşgali (Hatalı Park)`)
- `category` (`yaya_guvenligi`, `altyapi`, `temizlik`, `trafik`)
- `defaultPortals` (örn. `["ihbar_112", "besiktas_bel"]`)
- `portalContentType` (Beşiktaş için `ŞİKAYET` / `TALEP`)
- `requiresPlate` (`bool`)
- `keywords` (yerel `KeywordTemplateMatcher` için Türkçe anahtar kelimeler & ağırlıklar)
- `bodyTemplate` (yer tutuculu resmi dilekçe kalıbı)
- `optionalPromptHint` (Faz 3 AI yönlendirmesi için hazır ipucu alanı)

### 4.3 `ComplaintDraft` (Hazırlanan Şikayet)
- `templateId`, `selectedPortals`
- `photoPaths` (yerel görsel yolları)
- `latitude`, `longitude`, `locationSource` (`exif` | `gps` | `manual`)
- `city`, `district`, `neighborhood`, `street`, `doorNo`, `extraAddress`
- `detectedPlates` (`List<String>`)
- `userNote` (kullanıcının kısa ek notu)
- `referencedRecordIds` (geçmişten atıf yapılan kayıtlar)
- `renderedDescription` (`TemplateEngine` çıktısı, kullanıcı tarafından düzenlenebilir)

### 4.4 `ComplaintRecord` & `PortalSubmission` (Olay + Kurum Başvuruları)
- `ComplaintRecord` (Olay): `id`, `createdAt`, `observedAt`, `templateId`, `templateTitle`, `category`, `latitude`, `longitude`, `city`, `district`, `neighborhood`, `street`, `doorNo`, `extraAddress`, `plates`, `description`, `photoPaths` (cihaz-yerel; JSON dışa/içe aktarmada şeritlenir ve `SafePathValidator` ile doğrulanır), `referencedRecordIds`
- `submissions` (`List<PortalSubmission>`): Tek olay altında her kurumun ayrı başvurusu (`portalId`, `trackingNumber`, `status` [`draft` | `submitted` | `resolved`], `submittedAt`, `submittedDescription` — kuruma gönderilen nihai metin ayrı saklanır)

---

## 5. Modüler Gelecek Kancaları (Faz 1'de Hazır, Sonra Aktif)

1. **`TextEnhancerService` (Faz 3 — AI Yönlendirmesi):**
   - Faz 1 implementasyonu: `PassthroughEnhancer` (metni değiştirmez, UI'da kapalı/gizli).
   - Faz 3 implementasyonu: `AiHandoffEnhancer` — kullanıcının mevcut ChatGPT / Claude / Gemini uygulamasını hazır prompt + fotoğrafla açar, dönüşte panodaki metni yakalar.
2. **`TemplateMatcherService` (Faz 1 Anahtar Kelime → Faz 3 Yerel Küçük Model):**
   - Arayüz: `Future<List<TemplateMatch>> rankTemplates(String freeText, {bool hasPlate})`
   - Faz 1 implementasyonu: Türkçe normalizasyonlu (ı/i, ş/s, ğ/g, ç/c, ö/o, ü/u) anahtar kelime & n-gram skorlayıcı.
   - Faz 3 implementasyonu: Aynı arayüzü uygulayan küçük bir on-device sınıflandırma/embedding modeli (TFLite / ONNX).
3. **`PortalRegistry` (Faz 4 — Çoklu Belediye + CİMER):**
   - Konuma (il/ilçe) ve kategoriye göre ilgili adaptörleri otomatik listeler (`belediye` + `emniyet/112` + `ulusal/cimer`).
