# CİMER Canlı DOM Referansı (Kişisel Verisiz)

> **Tarih:** 2026-12-27  
> **Kaynak:** Yerleşik tarayıcıda kullanıcı eşliğinde salt okunur inceleme (`https://www.cimer.gov.tr/` ve `https://www.cimer.gov.tr/Basvuru/`).  
> **Gizlilik:** Bu belge hiçbir kişisel veri, T.C. Kimlik No, telefon, OTP kodu, adres veya kullanıcı metni içermez; yalnızca statik DOM kimliklerini, seçicileri ve seçenek yapılarını kaydeder.

---

## Ekran 1 — Giriş ve Kimlik Doğrulama (`https://www.cimer.gov.tr/`)

- **Form:** `<form id="basvuruForm" class="kimlikDogrulama">`
- **Görünür giriş alanları:**
  - `#Vatandas_TcKimlikNo` (`name="Vatandas.TcKimlikNo"`, `type="text"`, `maxlength="11"`, `required`)
  - `#Vatandas_Ad` (`name="Vatandas.Ad"`, `type="text"`, `maxlength="40"`)
  - `#Vatandas_Soyad` (`name="Vatandas.Soyad"`, `type="text"`, `maxlength="40"`)
  - `#Vatandas_DogumTarihi` (`name="Vatandas.DogumTarihi"`, `type="date"`, `required`)
  - `#Vatandas_SeriSiraNo` (`name="Vatandas.SeriSiraNo"`, `type="text"`, `maxlength="9"`)
  - `#Vatandas_CepTelefonu` (`name="Vatandas.CepTelefonu"`, `type="text"`)
- **Onay kutuları:**
  - `#eskiKimlikCheck` (`type="checkbox"`, etiket: `"Eski Kimlik"`)
  - `#Vatandas_KisiselVerilerinKorunmasiKanunu` (`name="Vatandas.KisiselVerilerinKorunmasiKanunu"`, `data-toggle="modal"`, `data-target="#kvkkModal"`, `required`)
- **Aksiyonlar:**
  - `#btnOnayKoduGonder` (`type="button"`, `class="onayKoduButon"`, metin: `"Onay kodu gönder"`)
  - `#btnEDevlet` (`href="/Hesap/EDevletGiris"`, e-Devlet giriş bağlantısı — sıfır JS sınırı)
  - `#tabBasvuruYap`, `#tabBasvuruSorgula`
- **KVKK Modalı (`#kvkkModal`):**
  - `div#kvkkModal.modal.fade.in[role="dialog"]`
  - Başlık: `"CUMHURBAŞKANLIĞI İLETİŞİM BAŞKANLIĞI CİMER AYDINLATMA METNİ"`
  - Gövde: `.modal-body` (`5775` karakter statik metin)
  - Butonlar: `#kvkkMetniOnay` (`"KVKK Metnini Onaylıyorum"`), `#kvkkMetinIptal` (`"Kapat"`)

---

## Ekran 2 — SMS Onay Kodu (`https://www.cimer.gov.tr/`, `#OnayKoduArea`)

- **Kapsayıcı:** `<div id="OnayKoduArea">` (`#basvuruForm` içinde görünür hale gelir)
- **Mesaj:** `#lblOnayKoduMesaj` (`"[REDACTED_PHONE] SMS onay kodunuz gönderilmiştir."`)
- **Input:** `#Vatandas_OnayKodu` (`name="Vatandas.OnayKodu"`, `type="text"`, `maxlength="6"`, `class="form-control onaykoduinput uppercase"`)
- **Sayaç:** `<span id="SmsSayac" class="sms-sayac pull-right">`
- **Aksiyonlar:**
  - `#tekrarSmsGonder` (`href="javascript:void(0)"`, `class="sms-tekrar-pasif"`)
  - `#btnGirisYap` (`type="button"`, `class="onayKoduButon"`, metin: `"Devam Et"`)

---

## Ekran 3 — Sihirbaz Adım 1: `1 Kimlik Bilgileri` (`https://www.cimer.gov.tr/Basvuru/`)

- **Form:** `<form id="basvuruForm" action="/Basvuru" method="post">`
- **Sihirbaz göstergesi:** `#basvuruNavWizard` (`ul.nav.nav-wizard`)
  - `1 Kimlik Bilgileri` (`li.active`)
  - `2 Başvuru Detayı`
  - `3 Başvuruyu Tamamla`
- **Başvuru Türü (`#BasvuruTipiPanel`, `name="Basvuru.BasvuruTipi"`, `class="rdBasvuruTipi"`):**

| ID | Etiket | Uyarı Kutusu | Yapısal Etki |
| :--- | :--- | :--- | :--- |
| `#rdBasvuruTipi1` | İstek | `#IstekUyariMesaji` (`alert-warning`) | Standart `#MainTab` |
| `#rdBasvuruTipi2` | Görüş Öneri | `#GorusOneriUyariMesaji` (`alert-success`) | Standart `#MainTab` |
| `#rdBasvuruTipi3` | Bilgi Edinme Hakkı | `#BilgiEdinmeUyariMesaji` (`alert-info`) | `#KisiTipiPanel` (`#rdKisiTipi1`, `#rdKisiTipi2`) açılır; `#MainTab` gizlenir |
| `#rdBasvuruTipi5` | Şikayet | `#SikayetUyariMesaji` (`alert-danger`) | Standart `#MainTab` |
| `#rdBasvuruTipi6` | Teşekkür *(varsayılan)* | `#TesekkurUyariMesaji` (`alert`) | Standart `#MainTab` |
| `#rdBasvuruTipi7` | Yönetime Katıl | `#YonetimeKatilUyariMesaji` (`alert-success`) | `#YonetimeKatilPanel` (6 konu radyosu: `name="Basvuru.KonuId"`) açılır |
| `#rdBasvuruTipi8` | "Türkiye Yüzyılı" Hayalini Paylaş | — | — |

- **Mernis alanları (salt okunur — DOKUNULMAZ):**
  - `#mernisTcKimlik`, `#mernisAdSoyad`, **`#mernisAcikAdres` (`<textarea readonly>`)**, `#mernisIl`, `#mernisIlce`, `#BasvuruVatandas_CepTelefon`, `#BasvuruVatandas_Eposta`, `#BasvuruVatandas_EpostaTekrar`
  - **Kritik Not:** `#mernisAcikAdres` salt okunur bir `<textarea>` olduğu için başvuru metni seçicilerinde `#mernisAcikAdres` ve `readOnly === true` mutlaka dışlanmalıdır.
- **Diğer kontroller:**
  - `#BasvuruVatandas_EgitimDurumu` (`<select>`, 8 seçenek)
  - `#chkNufusBilgileriKullanma` (`name="BasvuruVatandas.MernisAdresiKullanilmasin"`)
  - `#chkKonumBilgilerimiPaylas`
- **Butonlar:** `#btnGeri` (`input[type="button"]`), `#btnIleri` (`input[type="button"]`, `"İleri"`)

---

## Ekran 4 — Sihirbaz Adım 2: `2 Başvuru Detayı` (`https://www.cimer.gov.tr/Basvuru/`)

- **Aktif adım:** `#basvuruNavWizard li.active` → `"2 Başvuru Detayı"`
- **Başvuru metni:**
  - `<textarea id="Basvuru_Metin" name="Basvuru.Metin" class="form-control metinalani" rows="8" required>`
  - Karakter sayacı: `.character-counter-indicator` (**maks. `3000` karakter**)
- **Dosya yükleme (`#basvuruFiles`):**
  - `<div id="basvuruFiles" class="form-group">`
  - `.bimer-upload.bimer-header.bimer-upload-sync.bimer-upload-empty`
  - **Görünür hedef:** `<div class="btn btn-default bimer-button bimer-upload-button">`
    - `<input id="Files" name="Files" type="file" multiple="multiple" autocomplete="off">`
    - `<span><i class="fa fa-upload"></i> Dosya Seçiniz...</span>`
  - Uyarı kutusu: `.alert.alert-warning.margin-top10` (destekleyici görüntü/delil uyarısı)
- **Butonlar:** `#btnGeri`, `#btnIleri` (`"İleri"`)

---

## Ekran 5 — Sihirbaz Adım 3: `3 Başvuruyu Tamamla` (`https://www.cimer.gov.tr/Basvuru/`)

- **Aktif adım:** `#basvuruNavWizard li.active` → `"3 Başvuruyu Tamamla"`
- **Önizleme (`#BasvuruOnizleme`, salt okunur):**
  - `#onizlemeTcKimlik`, `#onizlemeAdSoyad`, `#onizlemeTelefon`, `#onizlemeEposta`, `#onizlemeAdres`, `#onizlemeBasvuruTipi`
  - `<p id="onizlemeMetin" class="form-control" readonly>`
- **Hedef Kurum Seçimi (`#divSevkKurumSecimi`):**
  - `<select id="BasvuruVatandas_VatandasDefaultSevkKurumId" name="BasvuruVatandas.VatandasDefaultSevkKurumId" class="form-control kurumSecimi">` (standart `<select>`, Select2 değil)
  - Toplam **`126` seçenek**:
    - Üst düzey: `"-"` → `"Seçiniz"` (`disabled`)
    - `<optgroup label="BAKANLIKLAR">` (`17` seçenek — örn. `44463` `İÇİŞLERİ BAKANLIĞI`, `44414` `ÇEVRE, ŞEHİRCİLİK VE İKLİM DEĞİŞİKLİĞİ BAKANLIĞI`)
    - `<optgroup label="KAMU KURUM VE KURULUŞLARI">` (`27` seçenek — örn. `69775` `EMNİYET GENEL MÜDÜRLÜĞÜ`, `91031` `İLETİŞİM BAŞKANLIĞI`)
    - `<optgroup label="VALİLİKLER / BELEDİYELER">` (`81` seçenek, Z→A sıralı, `"<İL> VALİLİĞİ / <İL> [BÜYÜKŞEHİR] BELEDİYESİ"` biçiminde — örn. `47443` `VAN VALİLİĞİ / VAN BÜYÜKŞEHİR BELEDİYESİ`, `32866` `ZONGULDAK VALİLİĞİ / ZONGULDAK BELEDİYESİ`)
- **Yasal Bilgilendirme Onayı:**
  - Kapsayıcı: `div.checkbox.checkbox-primary`
  - Checkbox: `#chkKullaniciSozlesmesi` (`class="styled"`, etiket: `"Yasal bilgilendirmeyi okudum, kabul ediyorum. *"`)
- **Yasal Bilgilendirme Modalı (`#sozlesmeModal`):**
  - `div#sozlesmeModal.modal.fade.in[role="dialog"]`
  - Başlık: `"Yasal Bilgilendirme"`
  - Gövde: `.modal-body` (`6463` karakter statik metin)
  - Butonlar:
    - `#btnYasalBilgilendirmeOnayla` (`class="btn btn-primary"`, `data-dismiss="modal"`, `"Bilgilendirmeyi Onaylıyorum"`)
    - `#btnYasalBilgilendirmeIptal` (`class="btn btn-default"`, `data-dismiss="modal"`, `"İptal"`)
- **Gönderim Butonları:**
  - `#btnGeri` (`input[type="button"]`)
  - **`#btnBasvuruyuTamamla`** (`input[type="submit"]`, `class="btn btn-success fa-input"`, `"BAŞVURUYU TAMAMLA"`, `#chkKullaniciSozlesmesi` onaylanana kadar `disabled="disabled"`)
  - CAPTCHA: Adım 3 üzerinde görünür CAPTCHA yok.
