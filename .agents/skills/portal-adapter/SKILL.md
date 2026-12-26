---
name: portal-adapter
description: >-
  Use this skill when inspecting a new municipality, 112, CIMER, or official
  public-service complaint portal, authoring or updating a WebView JS autofill
  adapter, or registering a new portal in PortalRegistry.
---

# Portal Adapter Development Runbook

Bu skill, `sikayet_uygulamasi` projesine yeni bir belediye veya resmi kurum başvuru portalı eklerken ya da mevcut bir adaptörün DOM selector'larını güncellerken izlenecek standart prosedürü tanımlar.

## Zorunlu Güvenlik Sınırları

1. **CAPTCHA / Anti-bot / SMS OTP aşılmaz:** reCAPTCHA, hCaptcha, Turnstile veya SMS doğrulamalarını çözen, gizleyen veya tetikleyen hiçbir kod yazma.
2. **e-Devlet / Kimlik oturumu otomatize edilmez:** CİMER gibi e-Devlet kapılı portallarda şifre saklama veya giriş otomasyonu yapma; `PortalAuthMode.edevletManual` kullan.
3. **Otomatik "Gönder" basılmaz:** Adaptör yalnızca form alanlarını doldurur; son kontrol ve `Gönder` tıklaması her zaman kullanıcıya bırakılır.
4. **Testte gerçek form gönderilmez:** İnceleme ve doğrulama sırasında canlı kamu sistemlerine sahte/test şikayeti gönderme.

## Adımlar

### 1. Portalı İncele ve Belgele
- Hedef URL'yi incele ve `docs/PORTAL_ADAPTERS.md` içine yeni bir alt başlık ekle:
  - Framework (AngularJS, React/AntD, Vue, klasik HTML, vb.)
  - Coğrafi kapsam (`city`, `district` veya ulusal `null`)
  - Zorunlu ve opsiyonel alanlar (etiket, input tipi, selector, maskeleme/format)
  - Kademeli dropdown bağımlılıkları (İl → İlçe → Mahalle → Cadde/Sokak)
  - Dosya/fotoğraf input'ları ve onay kutuları (KVKK / açık rıza)
  - Kimlik doğrulama (`authMode`) ve bot koruması (`verificationMode`)
  - Varsa takip numarası ekranı veya `Talep Sorgula` akışı

### 2. JS Doldurma Betiğini Yaz (`assets/adapters/<portal_id>.js`)
- Tüm betiği IIFE `(function() { ... })()` içine sar ve global isim alanı kirletme.
- Tek bir giriş noktası tanımla: `window.__sikayetAutofill(payload)`.
- Framework'e uygun değer ataması yap:
  - **React / Next.js:** `HTMLInputElement.prototype.value` / `HTMLTextAreaElement.prototype.value` native setter + `input`, `change`, `blur` event'leri (referans: `../ihbar_web/ihbar_autofill_extension/content.js`).
  - **AngularJS 1.x:** Input event'leri + gerekiyorsa `angular.element(el).triggerHandler('input')` / scope `$apply`.
  - **Aramalı dropdown (`ui-select`, `ant-select`):** Kademeli alanlar için sabit `sleep` yerine kısa timeout'lu DOM polling beklemesi kullan.
- Türkçe büyük/küçük harf karşılaştırmalarında mutlaka `.toLocaleUpperCase('tr-TR')` / `.toLocaleLowerCase('tr-TR')` kullan (`i/İ`, `ı/I` hatasını önlemek için).
- Hata durumunda sessiz çökme; doldurulan ve doldurulamayan alanların özetini JSON olarak döndür (`{ filled: [...], skipped: [...], warnings: [...] }`).
- Ortak altyapı kullanan belediyeler (ör. başka bir `Bridge360` belediyesi) için kodu kopyalamak yerine ortak taban adaptörü parametreleştir.

### 3. Dart Adaptörünü Oluştur ve Kaydet
- `lib/portals/<portal_id>_adapter.dart` içinde `PortalAdapter` arayüzünü uygula.
- `buildFillPayload(UserProfile, ComplaintDraft)` metodunda:
  - Telefonu portalın beklediği formata dönüştür (`core/validators`).
  - Ad/Soyad ayrımı veya birleşimi (`fullName`) portal gereksinimine göre üret.
  - Web (hafif mod) için `buildClipboardSummary(ComplaintDraft)` çıktısını da sağla.
- Adaptörü `lib/portals/portal_registry.dart` içine kaydet.

### 4. Doğrulama
- Payload üretimini ve formatlamayı `test/portals/<portal_id>_adapter_test.dart` ile unit test et.
- `flutter analyze` ve `flutter test` komutlarının temiz geçtiğini doğrula.
- `ROADMAP.md` ve `docs/PORTAL_ADAPTERS.md` dosyalarını güncelle.
