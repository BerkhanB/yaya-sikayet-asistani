# PORTAL_ADAPTERS — Resmi Kurum & Belediye Adaptör Standardı

Bu belge, `sikayet_uygulamasi`'na bağlanan tüm resmi başvuru portallarının (ilçe belediyeleri, büyükşehir belediyeleri, 112 İhbar Web, CİMER vb.) nasıl modellendiğini ve yeni bir portalın nasıl ekleneceğini tanımlar.

---

## 1. Temel Adaptör Felsefesi

Her resmi kurumun web formu farklı teknoloji, kimlik doğrulama ve bot koruması kullanır. Bu yüzden **tek bir "her şeye uyan" doldurucu yerine**, her kurum izole bir **`PortalAdapter`** olarak yazılır:

- **İnsan Onaylı Gönderim (Zorunlu):** Adaptör hiçbir zaman CAPTCHA çözmez, e-Devlet şifresi istemez veya kullanıcının görmediği arka plan isteğiyle form göndermez.
- **Kademeli Desteğe Uygunluk:** Bazı portallar doğrudan WebView form doldurmaya izin verirken, bazı e-Devlet kapılı portallar (ör. CİMER) yalnızca giriş sonrası yardımcı doldurma veya rehberli kopyala-yapıştır modunu destekleyebilir. Adaptör kendi yetenek seviyesini açıkça beyan eder.

---

## 2. `PortalAdapter` Kontratı

Her adaptör aşağıdaki metadata ve davranışları sağlar:

```dart
enum PortalAuthMode { none, edevletManual, smsManual }
enum PortalVerificationMode { none, recaptchaV2, hcaptcha, turnstile, smsOtp }
enum PortalFillCapability { webViewAutofill, guidedCopyPaste }

class PortalCoverage {
  final String? city;       // null = tüm Türkiye (ör. 112, CİMER)
  final String? district;   // null = tüm il (ör. İBB)
}
```

- `id`: Benzersiz slug (`besiktas_bel`, `ihbar_112`, `ibb_153`, `cimer`).
- `displayName`: Kullanıcıya görünen ad (`Beşiktaş Belediyesi`, `112 İhbar Web`).
- `entryUrl`: Formun açılacağı resmi URL.
- `trackingUrl`: Varsa takip sorgulama URL'si/sekmesi.
- `coverage`: Coğrafi kapsam (`city`, `district`) — GPS konumu eşleştiğinde otomatik öneri için.
- `supportedCategories`: Desteklenen şablon kategorileri.
- `authMode`, `verificationMode`, `fillCapability`.
- `allowedHostnames`: WebView'da JS enjeksiyonu, köprü mesajı (`SikayetBridge`), ana çerçeve navigasyonu ve dosya seçici için izin verilen kesin HTTPS alan adları (`PortalSecurityGuard.isAllowedNavigation` yalnızca izinli CAPTCHA alt çerçevelerine ek istisna tanır).
- `minDescriptionLength`, `maxDescriptionLength`: Gönderim öncesinde `PortalSecurityGuard.validateDescriptions` tarafından doğrulanan kuruma özel nihai açıklama karakter sınırları (Beşiktaş: 10–2000; 112: 50–3000).
- `buildFillPayload(UserProfile profile, ComplaintDraft draft, ComplaintTemplate template)`: JS adaptörüne verilecek JSON yükü (kuruma özel `draft.descriptionForPortal(id)` kullanır).
- `autofillScriptAsset`: `assets/adapters/<id>.js` yolu.

---

## 3. Planlanan Portallar ve Teknik Profilleri

### 3.1 Beşiktaş Belediyesi (`besiktas_bel`) — **Faz 1**
- **URL:** `https://bridge360.besiktas.bel.tr/web-ticket.html?tscf=1`
- **Teknoloji:** AngularJS 1.x SPA (ana dokümanda, dış iframe yok), `ui-select` dropdown'lar.
- **Kapsam:** `İSTANBUL` / `BEŞİKTAŞ`
- **Kimlik / Doğrulama:** Giriş yok; **KVKK onayı zorunlu**; **Google reCAPTCHA v2** var.
- **Alanlar:**
  - `İçerik Türü *`: `BİLGİ`, `TALEP`, `TEŞEKKÜR`, `ŞİKAYET`
  - `Kişisel Bilgiler`: `TC Kimlik No *`, `Doğum Tarihi *` (Gün/Ay/Yıl), `Ad Soyad *`, `Cep Telefonu *`, `E-Mail`
  - `Adres`: `Mahalle *` (Beşiktaş'ın 23 mahallesi), `Cadde/ Sokak` (mahalle sonrası dinamik API yüklenir), `Dış Kapı No`, `İç Kapı No`, `Ek Adres`
  - `İçerik`: `Açıklama *`, `Fotoğraf Yükle` (`#webTicketImage`), `Dosya Yükle` (`#webTicketFile`)
  - `KVKK`: `#isKvkk`
- **Takip:** Aynı sayfada `Talep Sorgula` sekmesi (`TC Kimlik No / Telefon / E-posta` + `Takip Numarası`).
- **JS Enjeksiyon Notu:** AngularJS `ng-model` güncellemelerinin geçerli olması için `input`/`change` event'leri tetiklenmeli veya `angular.element(el).scope().$apply(...)` ile model senkronize edilmeli; `Mahalle` seçildikten sonra `Cadde/ Sokak` listesinin API'den gelmesi beklenmelidir.

### 3.2 112 Acil Çağrı Merkezi İhbar Web (`ihbar_112`) — **Faz 1 (Güncellendi: v1.1.39)**
- **URL:** `https://ihbar.ng112.gov.tr/ihbar-olustur/olay-vaka-konumu`
- **Teknoloji:** Next.js App Router + Ant Design + Tailwind CSS — **3 adımlı SPA sihirbazı** + açılışta `HAYAT 112` duyuru modalı.
- **Kapsam:** Tüm Türkiye (kaldırım işgali / hatalı park durumlarında `Emniyet` birimi).
- **Adım 1 (`olay-vaka-konumu`):**
  - `İl *` (`#cityDropdown`), `İlçe *` (`#districtDropdown`), `Mahalle *` (`#neighboorhoodDropdown` — sitede çift `oo`), `Cadde/Sokak *` (`#streetDropdown`), `Kapı No` (`#doorDropdown`), `Adres Tarifi`
  - `Güvenlik Birimi`: `role="radiogroup"` içinde kartlar (`Emniyet`, `Jandarma`, `Sahil Güvenlik Komutanlığı`)
- **Adım 2 (`olay-vaka-detayi`):**
  - `Olay/Vaka Detaylarını Giriniz` (`#description`, **50–3000 karakter** aralığı DOM üzerinden doğrulanır)
  - `Görsel Yükle` (`.ant-upload.ant-upload-drag` → `<input type="file">`; JPG/PNG ve 15 MB sınırı + `.ant-upload-list-item-error` durumu doğrulanır, başarısız yükleme "yüklendi" olarak işaretlenmez)
- **Adım 3 (`kisisel-bilgiler`):**
  - `#name`, `#surname`, `#identityNumber`, `#phoneNumber`, `#email` (**zorunlu**, format kontrolü), `#address` (**şahsi adres** — `shareFullAddressWith112` kapalıysa yalnızca ilçe)
  - Onay kutuları: `#kvkk1`, `#kvkk2`, `#kvkk3` (tümünün `.checked === true` olduğu doğrulanır)
  - **hCaptcha:** `#h-captcha` (her zaman kullanıcıda) ve `İhbarı Gönder`
- **JS Enjeksiyon Notu:** Next.js SPA adım geçişleri (`Devam Et`) tam sayfa yenileme yapmadığından `ihbar_112.js` adım geçişlerini otomatik algılayıp Adım 1 → Adım 2 → Adım 3'ü sırayla doldurur; alan adı `ihbar.ng112.gov.tr` dışına çıkarsa izleyiciyi durdurur.

### 3.3 Bridge 360 Ortak Adaptörü (21 İstanbul İlçesi) — **Eklendi**
- Beşiktaş ile aynı Aphel Bridge 360 (`web-ticket.html` v1 ve `web-ticket-v2.html` v2) altyapısını kullanan **21 İstanbul ilçesi** (`lib/portals/istanbul_portals.dart` + `Bridge360PortalAdapter` + `assets/adapters/bridge360.js`) tek ortak adaptörle bağlandı:
  - **v1 (reCAPTCHA):** Ataşehir, Avcılar, Bakırköy, Başakşehir, Beşiktaş, Beyoğlu, Çatalca, Eyüpsultan, Fatih, Güngören, Küçükçekmece, Maltepe, Pendik, Şile, Ümraniye, Üsküdar.
  - **v1 + SMS OTP:** Kadıköy, Sarıyer.
  - **v2 (reCAPTCHA):** Kartal.
  - **v2 + SMS OTP:** Beykoz (`tscf=3`; `tscf=1` pasif `code=574`), Şişli.
- **Not:** Eski `app-*.js` paketi kullanan 8 ilçede (Bakırköy, Beyoğlu, Çatalca, Eyüpsultan, Güngören, Küçükçekmece, Şile, Ümraniye) canlı RPC config okunamadığından SMS OTP durumu gerçek saha testinde doğrulanıp güncellenmelidir.

### 3.4 WhatsApp İhbar Hattı Adaptörü (İBB + İlçe Alternatifleri) — **Eklendi**
- `WhatsAppPortalAdapter` (`PortalFillCapability.whatsappHandoff`) giriş/CAPTCHA gerektirmeyen resmi WhatsApp hatlarını `https://wa.me/<numara>?text=...` ve boş sohbet (bot menüsü) modunda dış uygulamada açar:
  - **İBB Çözüm Merkezi (WhatsApp 153):** `905521530034` (`ibb_whatsapp`, tüm İstanbul; `cozummerkezi.ibb.istanbul` `/yeni-basvuru` giriş duvarı arkasında olduğundan birincil girişsiz kanal).
  - **İlçe WhatsApp alternatifleri:** Arnavutköy (`905309195000`), Ataşehir (`905301664873`), Bağcılar (`905524100600`), Bakırköy (`905529127336`), Beykoz (`905338131010`), Esenyurt (`905338970000`).
- **Kapsanan sonraki aşamalar:** ulakBELL (8 ilçe) ve Universal e-Belediye (3 ilçe) ortak adaptörleri + İBB Web (`/yeni-basvuru` giriş sonrası manuel oturumlu `authHostnames`).

### 3.5 ulakBELL Ortak Adaptörü (8 İstanbul İlçesi) — **Eklendi (`feat/ulakbel-universal`)**
- `UlakbelPortalAdapter` + `assets/adapters/ulakbel.js` (`WebBasvuru` 3-parçalı `field-birthDate` ve `WebForm` tek `GG.AA.YYYY` + `Olay Adresi` + KVKK varyantlarını tek betikte destekler; görsel CAPTCHA input'una ve `"Kişi Bilgilerimi Gizle"` kutusuna asla dokunmaz):
  - **WebBasvuru:** Gaziosmanpaşa, Sultangazi, Zeytinburnu (`:8880` HTTPS).
  - **WebBasvuru + SMS OTP:** Bahçelievler, Sultanbeyli.
  - **WebForm:** Büyükçekmece, Esenyurt.
  - **WebForm + SMS OTP:** Tuzla.

### 3.6 Universal Yazılım e-Belediye Ortak Adaptörü (3 İstanbul İlçesi) — **Eklendi (`feat/ulakbel-universal`)**
- `UniversalEbelediyeAdapter` + `assets/adapters/universal_ebelediye.js` (`/SikayetOneri/DilekSikayetOlustur` — girişsiz, reCAPTCHA, `#KonumAddress_MahalleKodu` → `#KonumAddress_SokakKodu` kademeli AJAX + `#KonumAddress_SokakAdi` fallback; `#uyrukCheckbox` ve `#GizliSikayet`'e asla dokunmaz):
  - **reCAPTCHA:** Bayrampaşa, Kağıthane.
  - **reCAPTCHA + SMS OTP:** Sancaktepe.

### 3.7 Esenler Belediyesi OMIS (Özel Quasar SPA) — **Eklendi (`feat/ulakbel-universal`)**
- `EsenlerPortalAdapter` + `assets/adapters/esenler_omis.js` (`https://onlineislemler.esenler.bel.tr/omis/#/cozum-merkezi/basvuru-olusturma`):
  - Girişsiz Quasar (`q-input`, `q-select`) formu; `TC Kimlik No`, `Email`, `Telefon`, `Mahalle` → kademeli `Yol`, `Dış Kapı No`, `Konu`, `Açıklama`, `Belge / Fotoğraf` rehberi ve reCAPTCHA (kullanıcıda).
  - İstanbul'da doğrudan WebView otomatik doldurma kapsamı **33 / 39 ilçeye** ulaştı.

### 3.8 CİMER ve e-Devlet e-Belediye (`cimer`, `edevlet_ebelediye`) — **Eklendi (`feat/ulakbel-universal`)**
- **`CimerPortalAdapter` (`cimer`):** `https://www.cimer.gov.tr/`, `authHostnames: giris.turkiye.gov.tr / www.turkiye.gov.tr` (yalnızca navigasyon, JS ve dosya yükleme kesinlikle kapalı). Kullanıcı e-Devlet girişini manuel tamamlar; başvuru ekranına gelindiğinde **1-dokunuş kopyala çipleri** (`Başvuru Metni`, `Kurum Adı`, `İBB`, `Adres`, `Plaka`) veya **"Metni Doldur"** (`assets/adapters/cimer_guided.js`) ile metin/tür hızlıca aktarılır.
- **`EdevletEbelediyeAdapter` (`edevlet_ebelediye`):** İçişleri Bakanlığı e-Belediye Bilgi Sistemi — **`turkiye.gov.tr` üzerinde sıfır JS**, yalnızca manuel e-Devlet girişi + 1-dokunuş kopyala çipleri. Girişsiz formu olmayan kalan 6 İstanbul ilçesi ve tüm Türkiye için evrensel kapsama sağlar.
- **Kimlik / Doğrulama:** `PortalAuthMode.edevletManual` — e-Devlet girişi kesinlikle kullanıcı tarafından yapılır.
- **Önerilen Akış:**
  1. Kullanıcı uygulamada şikayet metnini (şablon + adres + geçmiş atıf) hazırlar.
  2. Uygulama resmi portalı açar; kullanıcı e-Devlet girişini kendisi tamamlar.
  3. Form sayfasına gelindiğinde adaptör ya güvenli `guidedCopyPaste` çubuğu (başlık/metin/adres/ek dosya için 1-dokunuş kopyala butonları) sunar ya da sayfa izin veriyorsa yalnızca başvuru metni alanlarını doldurur.
  4. CAPTCHA/SMS ve son onay her zaman kullanıcıdadır.
