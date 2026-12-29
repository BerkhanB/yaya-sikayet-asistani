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
enum PortalRole { districtMunicipality, metropolitanMunicipality, nationalEmergency, nationalPortal }
enum PortalAuthMode { none, edevletManual, smsManual }
enum PortalVerificationMode { none, recaptchaV2, hcaptcha, turnstile, smsOtp, recaptchaAndSmsOtp, imageCaptcha, imageCaptchaAndSmsOtp }
enum PortalFillCapability { webViewAutofill, guidedCopyPaste, whatsappHandoff }

class PortalCoverage {
  final String? city;       // null = tüm Türkiye (ör. 112, CİMER)
  final String? district;   // null = tüm il (ör. İBB)
}
```

- `id`: Benzersiz slug (`besiktas_bel`, `ihbar_112`, `ibb_whatsapp`, ileride `cimer`).
- `displayName`, `shortName`: Kullanıcıya görünen uzun ve kısa ad.
- `role`: Yönlendirme önceliği (ilçe, büyükşehir, 112, ulusal). İstanbul'da sokak ana arterse (`IstanbulAddressDirectory.isMainRoad`) büyükşehir ilçeden önce gelir; liste `scripts/build_main_roads.py` ile üretilir.
- `entryUrl`: Formun açılacağı resmi URL.
- `trackingUrl`: Varsa takip sorgulama URL'si/sekmesi.
- `coverage`: Coğrafi kapsam (`city`, `district`) — GPS konumu eşleştiğinde otomatik öneri için.
- `authMode`, `verificationMode`, `fillCapability`.
- `allowedHostnames`: WebView'da JS enjeksiyonu, köprü mesajı (`SikayetBridge`), ana çerçeve navigasyonu ve dosya seçici için izin verilen kesin HTTPS alan adları (`PortalSecurityGuard.isAllowedNavigation` yalnızca izinli CAPTCHA alt çerçevelerine ek istisna tanır).
- `minDescriptionLength`, `maxDescriptionLength`: Gönderim öncesinde `PortalSecurityGuard.validateDescriptions` tarafından doğrulanan kuruma özel nihai açıklama karakter sınırları (Beşiktaş: 10–2000; 112: 50–3000).
- `authHostnames`: Yalnızca kullanıcının elle giriş yaptığı sayfalara gezinme izni; bu adreslerde JS, köprü ve dosya seçici kapalıdır.
- `supportsAssistedJsFill` / `autoRunAutofillOnLoad`: JS yardımcı doldurma desteğini ve sayfa yüklenince otomatik çalıştırma davranışını belirler (`edevlet_ebelediye` için `false`, `cimer` için yalnızca giriş sonrası manuel tetiklenir).
- `buildCopySnippets({profile, draft, template})`: Manuel girişli ve rehberli portallarda (`cimer`, `edevlet_ebelediye`) 1-dokunuş kopyalama için `PortalCopySnippet` listesi döndürür.
- `buildClipboardSummary({profile, draft, template})`: Web hafif modu ve kopyala düğmesi için metin.
- `buildFillPayload({profile, draft, template})`: JS adaptörüne verilecek JSON yükü (kuruma özel `draft.descriptionForPortal(id)` kullanır).
- `autofillScriptAsset`: Doldurma betiğinin yolu; ortak altyapıda paylaşılır (ör. `assets/adapters/bridge360.js`), WhatsApp'ta boştur.

---

## 3. Portallar ve Teknik Profilleri

**Doğrulama seviyeleri** — "Eklendi" yalnızca kodun yazıldığı anlamına gelir; bir portal için ulaşılan seviye ayrıca belirtilir:

| Seviye | Anlamı | Kanıt |
| :--- | :--- | :--- |
| **K1 Kod** | Adaptör kayıtlı, veri yükü testli | Dart testi |
| **K2 DOM** | Betik, portalın gerçek yapısını taklit eden DOM'da testli | `test/adapters/js_adapters_test.mjs` |
| **K3 Cihaz** | Gerçek Android cihazda form gönderilmeden sonuna kadar dolduruldu | Bu tabloya tarih, cihaz ve portal sürümü |

| Portal | Seviye | Son cihaz denemesi |
| :--- | :--- | :--- |
| Beşiktaş (Bridge 360 v1) | K3 | Kullanıcı kendi telefonunda denedi (bildirim: 2026-12-27; cihaz ve kapsam ayrıntısı kaydedilmedi) |
| Bridge 360 v2 (ortak betik) | K2 | — |
| Diğer 20 Bridge 360 ilçesi (tek tek) | K1 | — |
| 112 İhbar Web | K2 | — |
| ulakBELL (ortak betik) | K2 | — |
| 8 ulakBELL ilçesi (tek tek) | K1 | — |
| Universal e-Belediye (ortak betik) | K2 | — |
| 3 Universal ilçesi (tek tek) | K1 | — |
| Esenler OMIS | K2 | — |
| CİMER (yardımcı doldurma betiği) | K2 | — |
| e-Devlet e-Belediye (sıfır JS, kopyala çipleri) | K1 | — |
| WhatsApp hatları | K1 | — |

Yeni portal eklemek için diğerlerinin K3 olması beklenmez; yeni portal kendi seviyesiyle eklenir. Aynı altyapıdaki ilçeler ayrı ayrı denenir; birinin K3 olması diğerlerini yükseltmez.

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
  - `#name`, `#surname`, `#identityNumber`, `#phoneNumber`, `#email` (**zorunlu**, format kontrolü), `#address` (**şahsi adres**, en az 10 karakter — `shareFullAddressWith112` kapalıysa `İl İlçe` biçiminde doldurulur; 10 karakterin altındaki çok kısa değerlerde `' İLÇESİ'` eklenir)
  - Onay kutuları: `#kvkk1`, `#kvkk2`, `#kvkk3` — KVKK ve Açık Rıza onayları S-33 metin hash'i ile bir kere onaylanınca hatırlanır; doğruluk beyanı kutusu her zaman kullanıcıya bırakılır ve vurgulanıp kaydırılır
  - **hCaptcha:** `#h-captcha` (her zaman kullanıcıda); doğrulama tamamlansa bile sayfada görünür hata, eksik onay veya pasif gönderim butonu varsa **"İhbarı Gönder"**e yönlendirmez, önce ilgili sorunu gösterir
- **JS Enjeksiyon Notu:** Next.js SPA adım geçişleri (`Devam Et`) tam sayfa yenileme yapmadığından `ihbar_112.js` adım geçişlerini otomatik algılayıp Adım 1 → Adım 2 → Adım 3'ü sırayla doldurur; alan adı `ihbar.ng112.gov.tr` dışına çıkarsa izleyiciyi durdurur.
- **Geç Başlayan Sayfa:** Sayfa hazır HTML olarak gelir; İl alanı, sayfanın kendi kodu çalışmadan önce de etkin görünür ve sonra yenisiyle değiştirilir. Bu yüzden her açılır liste, sayfa yanıt verene kadar alan yeniden bulunarak denenir (İl en çok ~25 sn, diğerleri ~10 sn); kullanıcının seçtiği değer ezilmez.

### Ortak Rehber: `assets/adapters/form_guide.js`
- Her portal betiğinden önce yüklenir (`PortalSecurityGuard.formGuideAsset`); Türkçe ad eşleştirme ve kullanıcı yönlendirmesi yalnızca buradadır.
- **Adres:** Yalnızca aynı ad veya bilinen bir yazımı kendiliğinden seçilir (`matchAddress` → `matched`; yalnız boşluk farkı da aynı addır, ama "16/1" ile "161" ayrı sokaktır). Benzer adlar (`close`, en çok 4) kutunun üstünde düğme olarak sorulur; kullanıcı onaylamadan seçilmez.
- **Ortak yönlendirme:** Çerçeve, etiket, kaydırma ve ok yalnızca `form_guide.js` içindedir (`highlightField`, `clearElementGuide`, `goTo`); adaptör kendi kopyasını yazmaz. Doldurma bitince `leadToSubmit` eksik onay → fotoğraf → CAPTCHA → gönder sırasını izler: CAPTCHA çözülmeden pasif olan gönder butonu hata sayılmaz, hiçbir şeye basılmaz. Etikete `z-index` verilmez (112'de sitenin KVKK penceresinin önüne geçiyordu).
- **Klavye:** Betikler alanı yalnızca `guide.focusQuietly(el)` ile seçer, liste açmadan önce `guide.quiet(...)` çağırır; doldurma bitince `run.report()` (veya `guide.letGo()`) seçimi bırakır. Kullanıcının dokunduğu alana karışılmaz.
- **Bilinen yazımlar:** `payload.addressNames` iki kaynaktan gelir (`AppController.addressNamesFor`): `assets/geo/address_names.json` (kısaltmalar + bilinen resmi farklar; yeni fark `sameNames` listesine eklenir) ve kullanıcının bu telefonda onayladıkları (`AddressAliasRepository`, şifreli; Profil'den unutulabilir). İkisi de `AddressAlias` biçimindedir ve yalnızca kendi il/ilçe/mahallesinde geçerlidir.
- **Onay kaydı:** Yalnızca gerçek dokunuş `addressAlias` mesajı gönderir; uygulama adı şikayetteki adresle karşılaştırmadan kaydetmez (`AddressAlias.approvedFor`).
- **Öğrenilen sokaklar:** Adaptör sokak listesini okuduktan sonra `guide.shareStreets(payload, mahalleYanıtı, sokakYanıtı)` çağırır; seçici yanıta `listed`, liste eksiksizse `isWhole: true`, sayfada önce başka mahalle seçiliyse `isReplaced: true` koyar (o zaman eski liste görünebilir, gönderilmez). Uygulama listeyi yalnızca bu telefonda saklar (`StreetListRepository`, şifreli, en çok 60 mahalle; Gizlilik sayfasından unutulur) ve sonraki şikayette önerir. Betik, kullanıcının seçmediği mahallenin listesini açmaz.
- **Sorun:** `startRun(...).record(...)` ile bildirilir; sayfada yalnızca ilk sorun işaretlenir (`leadToProblem`). Kullanıcı düzeltince `runAutofill` `resume: true` ile yeniden çalışır: kullanıcının yazdıkları korunur, kalan alanlar dolar, sonra sıradaki sorun gösterilir. Zorunlu olmayan alan boş bırakılabilir.
- Uygulamanın üst satırı dolan/dolmayan alanları listelemez; yalnızca sıradaki işi ve "Göster" düğmesini gösterir. CİMER kendi adım rehberini kullanır.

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
- **Kapsanan sonraki aşama:** İBB Web (`/yeni-basvuru` giriş sonrası manuel oturumlu `authHostnames`).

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

### 3.8 CİMER ve e-Devlet e-Belediye (`cimer`, `edevlet_ebelediye`) — **Güncellendi (2026-12-27)**
- **`CimerPortalAdapter` (`cimer`):** `https://www.cimer.gov.tr/`, `authHostnames: giris.turkiye.gov.tr / www.turkiye.gov.tr` (e-Devlet ekranında kesinlikle sıfır JS ve sıfır dosya yükleme). Maks. **`3000` karakter**. Tüm 5 canlı ekranın kişisel verisiz DOM iskeleti [CIMER_DOM_REFERENCE.md](CIMER_DOM_REFERENCE.md) içinde kayıtlıdır:
  1. **Kimlik (`/`):** `#Vatandas_TcKimlikNo`..`#Vatandas_CepTelefonu`, biyometrik korumalı `#Vatandas_SeriSiraNo`, `#kvkkModal` / `#kvkkMetniOnay` (S-33) → hazır olunca **`#btnOnayKoduGonder`** vurgulanır.
  2. **SMS Onayı (`#OnayKoduArea`):** `#Vatandas_OnayKodu` (`autocomplete="one-time-code"`) → 6 hane girilince **`#btnGirisYap`** (`"Devam Et"`) vurgulanır.
  3. **Sihirbaz 1 (`1 Kimlik Bilgileri`):** `#rdBasvuruTipi5` (`Şikayet`) / `#rdBasvuruTipi1` (`İstek`) seçilir, salt okunur `#mernisAcikAdres` asla metin alanı sayılmaz → **`#btnIleri`** vurgulanır.
  4. **Sihirbaz 2 (`2 Başvuru Detayı`):** `#Basvuru_Metin` doldurulur, `.bimer-upload-button` (`#Files`, `"Dosya Seçiniz..."`) vurgulanıp kaydırılır → dosya eklenince **`#btnIleri`** vurgulanır.
  5. **Sihirbaz 3 (`3 Başvuruyu Tamamla`):** `#BasvuruVatandas_VatandasDefaultSevkKurumId` (`126` seçenek; `"<İL> VALİLİĞİ / <İL> [BÜYÜKŞEHİR] BELEDİYESİ"` dahil) seçilir; `#chkKullaniciSozlesmesi` ve `#sozlesmeModal` (`#btnYasalBilgilendirmeOnayla`) rehberlenir, kutucuk onaylanıp `#btnBasvuruyuTamamla` aktifleşince çerçeve temizlenip **`#btnBasvuruyuTamamla`** vurgulanır (asla otomatik tıklanmaz).
- **`EdevletEbelediyeAdapter` (`edevlet_ebelediye`):** İçişleri Bakanlığı e-Belediye Bilgi Sistemi (`https://www.turkiye.gov.tr/icisleri-e-devlet-istek-sikayet-talebinde-bulunma-4696`) — tüm **`turkiye.gov.tr` sayfaları sıfır JS `authHostnames`** içindedir. Maks. **`500` karakter**. `"Uygulamaya Git"` sonrasında açılan `isteksikayet.belediye.gov.tr/EDevletTalep` Metronic 3 adımlı sihirbazının kişisel verisiz DOM iskeleti [EBELEDIYE_DOM_REFERENCE.md](EBELEDIYE_DOM_REFERENCE.md) içinde kayıtlıdır: liste sekmesinde `#btnYeniKayit` vurgulanır (`#ddlTalepTipFilter` ile karıştırılmaz); Adım 1'de `#ddlTalepTip`, `#m_maxlength_5`, **`#ddlBelediyeList`** (aynı adlı ilçeleri `#ddlIl` üzerinden otomatik deneyip doğrulayan eşleştirme; eşleşmezse sıfırlayıp uyarma), `#ddlIl`→`#ddlIlce`→`#ddlMahalle`, `Csbm` ve `DisKapiNo` doldurulur; Adım 2'de salt okunur kimlik alanlarına dokunulmadan `#txtKisiTel` tamamlanır; Adım 3'te `#m-dropzone-one` → `#btnEkle` → **`a[data-wizard-action="submit"]`** (`"Kaydet"`) rehberlenir (otomatik tıklama yok). Giriş sonrası e-Devlet ana sayfasına düşerse otomatik olarak `-4696` hizmet sayfasına döner. `PortalRegistry` bu seçeneği **yalnızca doğrudan web formu olmayan** ilçelerde ve İstanbul dışı illerde gösterir.
- **SMS OTP, Profil Yakalama & Biyometrik Koruma:** Hiçbir adaptör `READ_SMS` izni istemez; tüm JS adaptörleri SMS/OTP input'larına `autocomplete="one-time-code"` ekler. Taslak fotoğrafları ilk dosya seçici tıklamasında doğrudan eklenir (ikinci tıklamada tekrar eklemez, galeriyi açar). 9 haneli `Kimlik Seri No` girildiğinde anlık şifreli + biyometrik kaydetme önerisi çıkar (`local_auth` / `PlatformBiometricAuth`).
- **Kimlik / Doğrulama:** `PortalAuthMode.edevletManual` — e-Devlet girişi kesinlikle kullanıcı tarafından yapılır.
- **Önerilen Akış:**
  1. Kullanıcı uygulamada şikayet metnini (şablon + adres + geçmiş atıf) hazırlar.
  2. Uygulama resmi portalı açar; kullanıcı e-Devlet girişini kendisi tamamlar.
  3. Form sayfasına gelindiğinde adaptör ya güvenli `guidedCopyPaste` çubuğu (başlık/metin/adres/ek dosya için 1-dokunuş kopyala butonları) sunar ya da sayfa izin veriyorsa yalnızca başvuru metni alanlarını doldurur.
  4. CAPTCHA/SMS ve son onay her zaman kullanıcıdadır.

## Yayın sertleştirmesi (da1595a sonrası)

- JS ve dosya seçici yalnızca izinli HTTPS origin (host + port) için açılır. e-Belediye için tek JS origin `isteksikayet.belediye.gov.tr`; auth sayfaları JS dışıdır. Geçiş bazlı token (`_bridgeToken`) ve ana sayfa URL kontrolü iframe kaynaklı sahte mesaj riskini azaltır; native frame kimliği ayrı olarak sağlanmadığı için canlı cihaz testi gerekir.
- Dosya seçicide taslak fotoğrafları alt menü çıkmadan ilk tıklamada tek tıkla doğrudan aktarılır; 2. tıklamada tekrar eklenmeden galeri açılır (`_draftPhotosSentForCurrentPortal`). 112 için JPG/JPEG/PNG ve 15 MB sınırı uygulanır.
- KVKK, Açık Rıza ve Yasal Bilgilendirme onay hafızası tüm portallarda metin hash'i değişmediği sürece kullanılır; metin değiştiğinde yeniden kullanıcı onayı istenir. Doğruluk/sorumluluk beyanları, CAPTCHA, SMS ve son gönderim her zaman manuel kalır.
