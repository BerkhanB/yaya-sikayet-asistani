---
description: Core architectural rules, safety boundaries, and operating guidelines for all agents working on sikayet_uygulamasi.
---

# AGENTS.md — `sikayet_uygulamasi`

Bu dosya, `sikayet_uygulamasi` projesi üzerinde çalışan tüm yapay zeka ajanları (Antigravity, Claude Code, Codex, Cursor vb.) ve geliştiriciler için **bağlayıcı proje anayasasıdır**. Kod yazmadan, paket eklemeden veya mimari karar almadan önce buradaki kuralları ve ilgili plan belgelerini kontrol et.

## 1. Proje Özeti ve Vizyon

`sikayet_uygulamasi`, vatandaşların özellikle **yaya öncelikli kentsel sorunları** (kaldırım işgali, hatalı park, metal duba / yaya geçidi talebi, su biriken/bozuk yol, kaldırım temizliği vb.) telefonlarından saniyeler içinde resmi kurumlara bildirebilmesini sağlayan, **Flutter** tabanlı, modüler ve **cihaz-öncelikli (local-first)** bir uygulamadır.

- **İlk hedef (PoC):** Android APK — Beşiktaş Belediyesi (`bridge360.besiktas.bel.tr`) + 112 İhbar Web (`ihbar.ng112.gov.tr`).
- **Orta/uzun vade:** iOS desteği, indirmeden çalışabilen **Flutter Web (hafif mod)**, başka vatandaşlarla paylaşılabilirlik, yeni belediyeler (İBB, Kadıköy, Şişli vb.) ve CİMER dahil diğer resmi sistemler.
- **Klasör adı kuralı:** Windows/Gradle Unicode hatalarını önlemek için klasör ve Dart paket adı daima ASCII (`sikayet_uygulamasi`) kalır. Arayüzde görünen isim Türkçe olabilir.

## 2. Zorunlu Güvenlik, Hukuk ve Mahremiyet Kuralları

Bu kurallar **hiçbir koşulda esnetilemez**:

1. **CAPTCHA / Bot Koruması Aşılmaz:** reCAPTCHA, hCaptcha, Cloudflare Turnstile veya SMS/OTP doğrulamalarını çözen, atlayan, bekleten veya gizleyen hiçbir kod, servis ya da otomasyon eklenmez. Tüm portal adaptörleri formu doldurup **son onayı ve CAPTCHA'yı görünür WebView'da kullanıcıya bırakır** (*human-in-the-loop*).
2. **e-Devlet / Resmi Kimlik Bilgisi Saklanmaz:** CİMER gibi e-Devlet girişi gerektiren sistemlerde şifre/giriş otomasyonu yapılmaz; kullanıcı resmi oturumu kendisi açar.
3. **Kişisel Veri Cihazda Kalır (Zero-Backend PII):** T.C. Kimlik No, doğum tarihi, telefon, adres ve şikayet geçmişi hiçbir harici sunucuya gönderilmez. Yerel güvenli depolama kullanılır.
4. **Gerçek Kişisel Veri Repoya Girmez:** Testlerde sadece sahte/örnek veriler kullanılır. Üst dizindeki `personal_info.json` dosyası okunmaz veya kopyalanmaz.
5. **Ücretli Harici API Zorunluluğu Yok:** Konum (EXIF + GPS + OSM Nominatim), plaka tanıma (cihaz içi açık kaynak modeller) ve şablon metin üretimi varsayılan olarak **sıfır API maliyetiyle** çalışmalıdır.
6. **Kullanım Verisi Gönderilmez:** Kullanım/hata verisi gönderen kütüphane (ML Kit, Firebase vb.) eklenmez (`no_tracking_libraries_test.dart`).

## 3. Mimari İlkeler (Bozulmaması Gereken Kontratlar)

Tüm özellikler aşağıdaki modüler arayüzler üzerinden geliştirilir; UI widget'ları doğrudan platform/portal detayına bağlanmaz:

1. **Platform Soyutlaması (Android + iOS + Web):**
   - Native-only eklentiler (`dart:io`, `webview_flutter`, `flutter_onnxruntime`, `receive_sharing_intent`, `camera`) yalnızca `*_mobile.dart` dosyalarında import edilir; Web karşılığı `*_stub.dart` / `*_web.dart`, seçim `*_factory.dart` koşullu export'u ile yapılır.
   - Her yetenek `lib/domain/services/service_interfaces.dart` içindeki bir arayüzün arkasında durur (`PlateRecognitionService`, `GeocodingService`, `ProfileRepository`, `HistoryRepository`, `ShareIntakeService`). Portal gönderimi ekran düzeyinde ayrılır (`PortalSubmissionScreen`, mobil/web).
   - **Web (hafif mod) kuralı:** Uygulama Web'de derlendiğinde derleme hatası veya runtime crash vermemelidir. Web'de desteklenmeyen yetenekler (ör. cross-origin WebView JS enjeksiyonu, plaka modelleri) temiz fallback'e düşer (ör. *"Metni Kopyala & Portalı Aç"*, manuel plaka girişi).
2. **Portal Adaptör Sistemi:**
   - Her resmi kurum (`besiktas_bel`, `ihbar_112`, ileride `ibb`, `cimer` vb.) `PortalAdapter` arayüzünü uygular ve kendi metadata + WebView JS betiğini taşır.
   - Yeni belediye/kurum eklemek çekirdek akışı değiştirmeden yalnızca yeni bir adaptör kaydetmekle mümkün olmalıdır. (Detay: `docs/PORTAL_ADAPTERS.md`)
3. **Şablon Motoru (AI-Öncesi İlk Sürüm):**
   - Başlangıç sürümünde **aktif AI entegrasyonu yoktur**. Şablonlar `assets/templates/pedestrian_templates.json` içinde tutulur ve yer tutucularla (`{konum_satiri}`, `{tarih_saat}`, `{alt_secenek}` vb.; tam liste `pedestrian-templates` skill'inde) deterministik olarak doldurulur.
4. **Gelecek AI ve Yerel Sınıflandırıcı Kancaları:**
   - `TextEnhancerService`: Şimdilik `PassthroughEnhancer` (devre dışı/pasif). İleride ChatGPT/Claude/Gemini yönlendirme (`AiHandoffEnhancer`) veya opsiyonel API takılacaktır.
   - `TemplateMatcherService`: Şimdilik hafif yerel Türkçe anahtar-kelime/skor eşleştirici (`KeywordTemplateMatcher`). İleride küçük bir yerel on-device model (TFLite / embedding) aynı arayüze takılacaktır.
5. **Geçmiş ve Atıf Motoru:**
   - Gönderilen her kayıt tarih, koordinat, adres, şablon, plaka, hedef portal ve takip numarası ile yerel olarak saklanır.
   - Yeni şikayet hazırlanırken aynı yakın konum (~75 m) + aynı konu veya aynı plaka ile eşleşen geçmiş kayıtlara resmi atıf cümlesi üretilir; yakındaki başka konu yalnızca önerilir.

## 4. Proje Belgeleri, Test ve İletişim Disiplini

- **Karar Günlüğü:** `docs/DECISIONS.md` (soru sormadan veya tasarım değiştirmeden önce kontrol et)
- **Plan:** `docs/PROJECT_PLAN.md`
- **Portal Standardı:** `docs/PORTAL_ADAPTERS.md`
- **Yol Haritası:** `ROADMAP.md` (en üstteki "Şu An" bloğu güncel durumu gösterir)
- **Açık Sorunlar:** `docs/ACIK_SORUNLAR.md` (bilinen hatalar; düzelten ajan aynı commit'te maddeyi siler)
- **Skill Dizini:** `SKILLS.md` ve `.agents/skills/`
- **Tek Komutla Doğrulama:** `scripts/verify.ps1` (analiz + Flutter testleri + JS testleri + belge denetimi `scripts/check_agent_kit.ps1`)

### Test Dürüstlüğü ve Kod Disiplini
1. **Testler cevabı koddan kopyalamaz:** Beklenen test değerleri kodun kendi çıktısından değil kuraldan/formülden türetilir (ör. T.C. Kimlik algoritması, Haversine mesafesi, TR plaka regexi, şablon çıktısı).
2. **Yeşile çekmek için test zayıflatılmaz:** Assertion silinmez, tolerans gevşetilmez, skip eklenmez. Mevcut bir testin beklentisi gerçekten yanlışsa neden değiştiği 1 satır açıklanır.
3. **Direkt ilerle, gereksiz katman ekleme:** "Ne olur ne olmaz" feature flag veya kullanılmayan yedek kod bırakma (planlı `TextEnhancerService` ve `TemplateMatcherService` arayüzleri hariç). Yeni kod yazmadan önce mevcut servis/adaptörün tekrar kullanılıp kullanılamayacağını kontrol et.
4. **Hata düzeltmesi testle gelir:** Önce hatayı gösteren test yazılır. Form, geri tuşu ve kayıt hatası akışları widget testiyle, portal betikleri DOM testiyle sınanır.
5. **"Doğrulandı" kanıt ister:** Otomatik test ile gerçek cihaz denemesi ayrı yazılır; cihazda denenmemiş portal "doğrulandı" sayılmaz (seviyeler: `docs/PORTAL_ADAPTERS.md` Bölüm 3).

### Hızlı İletişim ve Çalışma Protokolü
1. Göreve başlamadan önce `ROADMAP.md` ("Şu An" bloğu) ve `docs/DECISIONS.md` dosyalarına bak; kapsam dışına kayma.
2. İlgili workspace skill'ini (`.agents/skills/`) oku.
3. Cevabı `docs/DECISIONS.md`'de belli olan veya tek mantıklı yolu bulunan konularda soru sorma — yap ve 1 satırda bildir. Gerçek bir karar gerekiyorsa kısa **A / B + öneri** formatında sor.
4. Uzun log veya diff yapıştırma; kısa özet + dosya linki ver.
5. Yeni bir karar alındığında aynı turda `docs/DECISIONS.md`'ye 1 satır ekle; faz/görev bittiğinde `ROADMAP.md` kutucuğunu güncelle ("Şu An" bloğu: Bölüm 5).
6. Sınıf, dosya yolu, enum, depolama biçimi veya şablon değişince onu anlatan belge ve skill **aynı commit'te** güncellenir.
7. İş bitince `scripts/verify.ps1` çalıştır. GitHub push ve yayın adımlarını kullanıcı onayı olmadan yapma.

## 5. Git, Branch ve Çoklu Ajan Çalışma Kuralı

- **Repo Kapsamı:** GitHub reposu (`BerkhanB/yaya-sikayet-asistani`) yalnızca `sikayet_uygulamasi/` klasörünü içerir. Kişisel veri (`personal_info*.json`), anahtar dosyaları (`*.jks`, `*.keystore`, `key.properties`) ve `build/` çıktıları asla stage edilmez.
- **Branch Kuralı:** Yeni özellik, portal adaptörü veya hata düzeltmesi doğrudan `main` üzerinde değil, kısa ömürlü bir dalda yapılır (`feat/<konu>`, `fix/<konu>`, `docs/<konu>`).
- **Paralel Ajanlarda `git worktree`:** Aynı anda birden fazla ajan çalışacaksa aynı çalışma klasöründe dosya ezilmesini önlemek için her ek ajan ayrı worktree'de çalışır:
  ```powershell
  git worktree add ../yaya-wt-<konu> -b feat/<konu>
  ```
  İş bitip testler geçince `main`'e merge edilir ve worktree silinir (`git worktree remove ../yaya-wt-<konu>`).
- **Commit / Push / Merge Kapısı:**
  1. Commit öncesi `pwsh -NoProfile -File scripts/verify.ps1` geçmelidir; aynı denetim `main` ve PR için GitHub Actions'ta da çalışır.
  2. Başlamadan önce `git status` ve `git pull --ff-only` (veya `git fetch`) ile güncel `main` kontrol edilir; başka ajanın commit edilmemiş değişikliği sessizce ezilmez.
  3. Paralel dallar uzun yaşamaz: önce hata düzeltme dalı, sonra özellik dalı `main`'e alınır; ikincisi güncel `main` ile birleştirilip yeniden doğrulanır. Çakışma ön kontrolü: `git merge-tree --write-tree <dal1> <dal2>`.
  4. `ROADMAP.md` "Şu An" bloğu yalnızca `main`'e alınacak son hâlde güncellenir (dallar birbirinin durumunu ezmesin).
  5. `git push`, `main`'e merge ve repo görünürlüğü değişikliği (private → public) **yalnızca kullanıcı onayıyla** yapılır; `--force` push ve `git reset --hard` kullanılmaz.
