# İçişleri e-Belediye Canlı DOM Referansı (Kişisel Verisiz)

> **Tarih:** 2026-12-27  
> **Kaynak:** Yerleşik tarayıcıda kullanıcı eşliğinde salt okunur inceleme (`https://isteksikayet.belediye.gov.tr/EDevletTalep`).  
> **Gizlilik:** `turkiye.gov.tr` üzerinde hiçbir DOM taraması veya JS enjeksiyonu yapılmamıştır. Bu belge yalnızca `isteksikayet.belediye.gov.tr` üzerindeki statik arayüz kimliklerini içerir (sıfır kişisel veri, sıfır geçmiş başvuru içeriği).

---

## Altyapı Özeti
- **Framework:** Metronic (Demo 12) + Bootstrap 4 + DataTables + Bootstrap Select (`.m_selectpicker`) + Dropzone.js
- **Giriş:** `https://www.turkiye.gov.tr/icisleri-e-devlet-istek-sikayet-talebinde-bulunma-4696` (`authHostnames`, sıfır JS) → `"Uygulamaya Git"` → `https://isteksikayet.belediye.gov.tr/EDevletTalep`

---

## Ekran 1 — Liste Sekmesi (`#m_tabs_1_1.active`, `#lnkArama`)

- **Tab başlıkları:** `#lnkArama` (`"Arama"`, `#m_tabs_1_1`), `#lnkKayit` (`"Kayıt"`, `#m_tabs_1_3`)
- **Yeni kayıt butonu:** `<a id="btnYeniKayit" class="btn btn-accent ...">Yeni Kayıt</a>`
- **Arama filtreleri (KAYIT FORMU İLE KARIŞTIRILMAMALI):**
  - `#ddlTalepTipFilter` (`name="talepTipId"`): `0` Seçiniz, `1` Istek, `2` Sikayet, `3` Bilgi Edinme, `4` İhbar, `5` Öneri, `6` Teşekkür
  - `#ddlTalepDurum` (`name="talepDurumId"`)
  - `#txtTakipNo`, `#txtGuvenlikKodu`
  - `#btnListele`, `#m_reset`
- **Liste tablosu:** `#m_table_1` (`DataTables`, `tbody` satırları kullanıcı verisi olduğundan okunmaz)

---

## Ekran 2 — Kayıt Sihirbazı Adım 1: `1. Talep Bilgileri`

- **Aktif sekme & form:** `#m_tabs_1_3.tab-pane.active.show` → `form#m_form` (`action="/EDevletTalep/TalepKaydet"`, `method="post"`, `enctype="multipart/form-data"`)
- **Aktif adım:** `#m_wizard_form_step_1.m-wizard__form-step.m-wizard__form-step--current`
- **Talep Detayları:**
  - `#ddlTalepTip` (`name="Model.TalepTipId"`, `required`): `1` `Istek`, `2` `Sikayet`, `3` `Bilgi Edinme`, `4` `İhbar`, `5` `Öneri`, `6` `Teşekkür`
  - `#ddlBasvuruSekli` (`name="Model.BasvuruSekliId"`, `required`, tek seçenek: `6` `E-Devlet`)
  - **`#m_maxlength_5`** (`name="Model.Icerik"`, `<textarea maxlength="500" required>`) — **maks. `500` karakter!**
- **Olay Yeri Bilgileri:**
  - **`#ddlBelediyeList`** (`name="Model.BelediyeBirimId"`, Bootstrap `.m_selectpicker`, `required`)
    - **`1442` düz `<option>`** (`<optgroup>` yok, il sırasıyla: Adana, Adıyaman... `"<İlçe> Belediye Başkanlığı"` / `"<İl> Büyükşehir Belediye Başkanlığı"` biçiminde).
    - **Önemli Güvenlik Kuralı:** Türkiye genelinde aynı adlı birden fazla ilçe bulunduğundan (`Gölbaşı`, `Yenice`, `Pazar`, `Kemalpaşa` vb.) adaptör:
      1. Birden fazla eşleşme dönerse adayları sırayla deneyerek `#ddlIl` seçeneklerinden `draft.city` ile eşleşen doğru belediyeyi otomatik bulur (en fazla 8 deneme).
      2. Hiçbiri `draft.city` ile eşleşmezse `#ddlBelediyeList` seçimini boşaltıp (`""`) `"ambiguous"` uyarısı verir; tekil eşleşmede de `#ddlIl` çapraz doğrulanır ve farklı il gelirse seçim sıfırlanır.
  - `#ddlIl` (`name="Model.TalepYer.IlId"`) — belediye seçilince AJAX ile dolar
  - `#ddlIlce` (`name="Model.TalepYer.IlceId"`) — il sonrası dolar
  - `#ddlMahalle` (`name="Model.TalepYer.MahalleId"`) — ilçe sonrası dolar
  - `input[name="Model.TalepYer.Csbm"]` (Cadde/Sokak/Bulvar/Meydan)
  - `input[name="Model.TalepYer.DisKapiNo"]`
  - `input[name="Model.TalepYer.IcKapiNo"]`
- **Navigasyon:** `a[data-wizard-action="next"]` (`"İleri"`)

---

## Ekran 3 — Kayıt Sihirbazı Adım 2: `2.Talep Sahibi Bilgileri`

- **Aktif adım:** `#m_wizard_form_step_2.m-wizard__form-step.m-wizard__form-step--current`
- **Salt okunur alanlar (DOKUNULMAZ):** `#txtTcNo` (`Model.TalepSahibiTcKimlikNo`), `#txtAd` (`Model.Kisi.Ad`), `#txtSoyad` (`Model.Kisi.SoyAd`)
- **Düzenlenebilir zorunlu alan:** `#txtKisiTel` (`name="Model.Kisi.TelNo"`, `placeholder="(5--) --- ----"`, `maxlength="14"`, `required`)
- **Navigasyon:** `a[data-wizard-action="prev"]` (`"Geri"`), `a[data-wizard-action="next"]` (`"İleri"`)

---

## Ekran 4 — Kayıt Sihirbazı Adım 3: `3. Talep Belgeleri`

- **Aktif adım:** `#m_wizard_form_step_3.m-wizard__form-step.m-wizard__form-step--current`
- **Dosya yükleme (`#dvFileUpload`):**
  - Dropzone alanı: **`#m-dropzone-one`** (`.m-dropzone.dropzone.m-dropzone--primary.dz-clickable`, `"Dosyaları buraya sürükleyin veya yüklemek için tıklayın."`)
  - Gizli `<input type="file">` (Dropzone tarafından yönetilir)
  - Dosya açıklaması (opsiyonel — başvuru metni ile **KARIŞTIRILMAMALI**): `#txtAciklama` (`name="txtAciklama"`, `maxlength="500"`)
  - Ekle butonu: **`#btnEkle`** (`input[type="button"]`, `"Ekle"`)
- **Navigasyon & Gönderim:**
  - `a[data-wizard-action="prev"]` (`"Geri"`)
  - **`a[data-wizard-action="submit"]`** (`id="xxx"`, `"Kaydet"`, CAPTCHA yok — asla otomatik tıklanmaz!)

## Eszamanli il listesi guvenligi

Belediye seciminden sonra il seceneklerinin degistigi gorulmeden eski secenekler kullanilmaz. Guncel liste zamaninda gelmezse veya il tam eslesmezse belediye secimi sifirlanir ve kullaniciya manuel secim birakilir. Bu davranis canli AJAX ile cihazda tekrar denenmelidir.
