# ROADMAP — `sikayet_uygulamasi`

## Şu An (Aktif Durum)
- **Aktif Faz:** Faz 1.5 (Güvenilirlik, Güvenlik & Saha Doğrulaması)
- **Son Otomatik Doğrulama:** 2027-01-01, 0.1.2 (yeni ad ve logo, fotoğraflar galeride, kırpma, fotoğraflı yeniden kullanma, ana arterde inşaat önce ilçeye, sonra İBB'ye) — `scripts/verify.ps1`, imzalı Android derlemesi ve web derlemesi geçti. Test sayılarını başka belgeye kopyalama.
- **Gerçek Cihaz Doğrulaması:** Beşiktaş kullanıcının telefonunda denendi (K3). Yeni arayüz ve 112 form doldurma telefonda kısmen denendi; açık kaynak plaka okuma 4 fotoğrafta denendi (4/4), adres arama, sonraki adım oku, yeni metinler, klavye düzeltmesi, yeni adres listeleri, formlardan sokak öğrenme, galeriye kaydetme, kırpma ve fotoğraflı yeniden kullanma henüz denenmedi. Diğer portallar için kayıtlı cihaz denemesi yok (seviyeler: `docs/PORTAL_ADAPTERS.md` Bölüm 3).
- **Bilinen Hatalar:** `docs/ACIK_SORUNLAR.md` — açık P0, P1 ve P2 maddesi yok; canlı portal denemeleri açık.
- **Açık Dallar:** Yok — hızlı fotoğraf, yeni arayüz ve mağaza hazırlığı `main` dalında.
- **Sıradaki Adımlar:**
  1. Yeni arayüzü, plaka okumayı ve adres aramayı gerçek telefonda dene.
  2. 112'yi ve yeni portalları gerçek Android cihazda dene (sahte başvuru göndermeden).
  3. Beta geri bildirimlerini (GitHub Issues) düzelt; 0.2'ye uygulama içi "Sorun bildir" düğmesini ekle (Faz 4).
  4. Mağaza yayını (adımlar geliştiricinin kendi notlarında, repo dışında). Yeni kimlik (`io.github.berkhanb.yayasikayet`) telefona ayrı uygulama olarak kurulur; eskisinin verisi geçmez.
- **Paralel:** Yeni portal ekleme hata düzeltmeleriyle birlikte sürer.

---

Bu yol haritası projenin faz bazlı ilerleyişini takip eder. Üzerinde çalışan her ajan, tamamladığı adımları `[x]` olarak işaretler, yukarıdaki **Şu An** bloğunu güncel tutar ve sıradaki fazı bozmadan ilerler.

---

## Faz 0 — Ajan Ortamı, Planlama ve Geliştirme Altyapısı
- [x] Beşiktaş Belediyesi (`bridge360.besiktas.bel.tr`) ve 112 İhbar Web (`ihbar.ng112.gov.tr`) teknik incelemesi
- [x] Proje anayasası (`AGENTS.md`, `CLAUDE.md`, `GEMINI.md`), karar günlüğü (`docs/DECISIONS.md`), genel plan (`docs/PROJECT_PLAN.md`), portal standardı (`docs/PORTAL_ADAPTERS.md`), skill dizini (`SKILLS.md`), `.agents/skills/` ve `scripts/check_agent_kit.ps1` kurulumu
- [x] Windows geliştirme ortamına Flutter 3.50.4, taşınabilir JDK 17 (`C:\Android\jdk-17`) ve Android SDK (35/36/37) kurulumu
- [x] `sikayet_uygulamasi/` içinde `flutter create` ile Android + iOS + Web iskeletinin oluşturulması

---

## Faz 1 — Kişisel PoC (Çekirdek İmplementasyon Tamamlandı)
- [x] Kişisel profil ekranı (T.C. Kimlik algoritma doğrulaması, 10 haneli telefon formatı, doğum tarihi, varsayılan adresler)
- [x] 17 yaya öncelikli şablon (`assets/templates/pedestrian_templates.json` — inşaat önü yaya yolu eksikliği dahil, doğrulanmamış kesin varsayımlar temizlenmiş)
- [x] `TemplateEngine`, `KeywordTemplateMatcher` ve pasif `TextEnhancerService` (`PassthroughEnhancer`)
- [x] Fotoğraf çekme/seçme + Android "Paylaş → Uygulama" (`ShareIntakeService`)
- [x] EXIF GPS & çekim zamanı (`observedAt`) + canlı GPS fallback + Beşiktaş 23 mahalle & Türkçe sokak kısaltma eşleştirmesi
- [x] Cihaz içi plaka tanıma (28 Aralık'tan beri ML Kit yerine açık kaynak modeller) + kullanıcı doğrulamalı `PlateCandidate` akışı
- [x] Beşiktaş Belediyesi (`besiktas_bel`) ve 112 İhbar Web (`ihbar_112`) WebView adaptörleri

---

## Faz 1.5 — Güvenilirlik, Gizlilik ve Saha Doğrulaması
*İlk sertleştirme turu tamamlandı; `docs/ACIK_SORUNLAR.md` maddeleri ve gerçek cihaz doğrulaması açık.*

- [x] **Şifreli yerel depolama, anahtar yönetimi & sessiz veri kaybı engeli:** Profil, geçmiş ve otomatik taslak AES-256-GCM + Android Keystore (`resetOnError` kaldırıldı; okuma hatasında anahtar rotasyonu ve üzerine yazma engelli, kullanıcıya uyarı banner'ı gösterilir), JSON içe aktarmada `SafePathValidator` ile dosya yolu/kimlik doğrulaması, `allowBackup=false`, `data_extraction_rules.xml`, **"Tüm Yerel Verileri Sil"**
- [x] **WebView HTTPS & navigasyon güvenliği:** `PortalSecurityGuard.isAllowedNavigation` ile ana çerçeve/alt çerçeve (yalnızca CAPTCHA alt çerçeveleri izinli), `SikayetBridge` köprü mesajı ve dosya seçici doğrulaması
- [x] **Taslak sıfırlama, kurtarma & yarış koşulu koruması:** Gönderim sonrası temiz taslak, monoton nesil/epoch korumasıyla silinen taslağın yeniden kaydedilmemesi ve eski OCR/EXIF/GPS callback'lerinin yeni taslağa sızmaması, 6 saatten eski fotoğraflarda canlı GPS'in otomatik uygulanmaması, "Yeniden kullan" eski fotoğrafı da getirir (1 Ocak 2027'den beri)
- [x] **112 3-adımlı zorunlu alan & fotoğraf yükleme doğrulaması:** Adım 1 (5 zorunlu alan + AntD seçim onayı + Emniyet radio), Adım 2 (50–3000 karakter + JPG/PNG & 15 MB + `.ant-upload-list-item-error` kontrolü), Adım 3 (6 zorunlu alan + `kvkk1..3` `.checked` doğrulaması)
- [x] **Kuruma özel gönderim metni & nihai karakter sınırları:** `PortalSubmission.submittedDescription` ile kurum bazlı gönderilen metnin ayrı saklanması; gönderim öncesi `PortalSecurityGuard.validateDescriptions` (Beşiktaş 10–2000, 112 50–3000 karakter); harici adres çözümlemenin (`allowExternalGeocoding`) varsayılan kapalı olması
- [x] **Sağlam JS adaptörleri & sokak kısaltma motoru:** `normAscii` tutarlılığı (`ŞİKAYET`/`EMNİYET`), `büyükdere cd` → `BÜYÜKDERE CADDESİ` token/kısaltma eşleştiricisi + belirsiz çoklu eşleşme uyarısı, DOM hazır bekleme, alan bazlı durum özeti paneli
- [x] **Olay (Incident) + Çoklu Kurum Başvurusu veri modeli:** Tek olay altında 112 + Beşiktaş ayrı takip no/durum/metin takibi, kalıcı yerel fotoğraf depolama, çözülmüş/taslak kayıtların atıf ve mükerrer kontrolünden hariç tutulması, kurum adlı atıf metni
- [x] **Otomatik güvenlik, sertleştirme & JS DOM testleri:** `safe_path_validator_test`, `portal_security_guard_test`, `encrypted_storage_test`, `draft_plates_and_incident_test`, `hardening_regression_test`, `geo_utils_test`, `test/adapters/js_adapters_test.mjs`
- [x] **Fotoğrafla hızlı şikayet:** kamera düğmesi, plaka/konu sorusu, tek kontrol ekranı; paylaşılan fotoğraf yeni şikayet açar
- [x] **Arayüz yenilemesi (28 Aralık şartnamesi):** plaka yalnızca konu önerir, özet satırlı kontrol ekranı, aranabilir konular ve geçmiş, kayıt ayrıntısı, alt sayfalı ayarlar, konusuz fotoğraflı taslak
- [ ] Hızlı akışın ve yeni arayüzün gerçek cihaz denemesi (kamera, araç çerçevesi, harita, geçmişte galeri fotoğrafı)
- [x] `docs/ACIK_SORUNLAR.md` P0 ve P1 maddelerinin testleriyle kapatılması
- [x] Gerçek Android cihazda Beşiktaş Belediyesi denemesi (kullanıcı)
- [ ] Gerçek Android cihazda 112 İhbar Web canlı form doldurma, dosya seçici ve CAPTCHA doğrulaması (sahte başvuru göndermeden)

---

## Faz 2 — Web (Hafif Mod), iOS Hazırlığı ve Kullanılabilirlik
- [x] Flutter Web derlemesi (`flutter build web`) ve Web hafif modu (hassas T.C. istemeden şablon + GPS + geçmiş + kopyala/aç)
- [ ] iOS izin/yapılandırma düzenlemeleri (`Info.plist`, Share Extension) ve iOS derlemesi
- [ ] Opsiyonel tamamen çevrimdışı Beşiktaş mahalle/sokak GeoJSON veritabanı & harita pin ince ayarı (`flutter_map`)
- [ ] Release APK boyut optimizasyonu (`--split-per-abi`, R8/ProGuard)
- [x] Cihaz içi açık kaynak plaka tanıma (FastALPR modelleri, ONNX Runtime)

---

## Faz 3 — Modüler AI Yönlendirmesi ve Akıllı Şablon Eşleştirme
- [ ] `AiHandoffEnhancer`: Mevcut aboneliklerle (ChatGPT, Claude, Gemini) sıfır API maliyetli 1-dokunuş prompt + fotoğraf yönlendirme ve pano dönüş algılama
- [ ] Opsiyonel BYOK (kendi API anahtarını giren kullanıcılar için direkt metin iyileştirme)
- [ ] `LocalModelTemplateMatcher`: Serbest yazılan şikayet metnini en uygun şablona ve hedef kuruma eşleyen küçük yerel (on-device) model

---

## Faz 4 — Çoklu Belediye, CİMER, Resmi Sistemler ve Topluluk Sürümü
- [x] Konuma (İl/İlçe) göre otomatik ilgili belediye adaptörünü önerme (İstanbul 39 ilçe seçimi + rol tabanlı yönlendirme)
- [x] Bridge 360 ortak adaptörü (`bridge360.js` v1/v2 + SMS OTP) ile 21 İstanbul ilçesi + WhatsApp alternatifi (`ibb_whatsapp` İBB 153 + 6 ilçe)
- [x] ulakBELL (8 ilçe: Bahçelievler, Büyükçekmece, Esenyurt, Gaziosmanpaşa, Sultanbeyli, Sultangazi, Tuzla, Zeytinburnu), Universal e-Belediye (3 ilçe: Bayrampaşa, Kağıthane, Sancaktepe) ve Esenler OMIS — toplam **33/39 İstanbul ilçesi** WebView otomatik doldurma
- [x] **CİMER ve e-Devlet e-Belediye:** Manuel e-Devlet girişi (`authHostnames` sadece navigasyon), 1-dokunuş kopyala çipleri ve CİMER giriş sonrası `"Metni Doldur"` yardımcısı (kalan 6 İstanbul ilçesi + tüm Türkiye kapsandı)
- [ ] İBB Web (`/yeni-basvuru` oturumlu alan incelemesi — şimdilik İBB WhatsApp 153 ve CİMER aktif)
- [ ] Kullanıcıların onayladığı adres yazımlarını izinle ve anonim toplayıp `address_names.json`'a ekleme (sunucu gerekir)
- [x] Mağaza dağıtım hazırlığı (lisans, gizlilik politikası, mağaza metinleri, yayın kılavuzu)
- [x] 0.1 beta, 0.1.1 beta ve 0.1.2: herkese açık repo ve GitHub Releases'te imzalı APK
- [ ] **0.2: uygulama içi "Sorun bildir" düğmesi.** Sürüm, telefon modeli ve bulunulan adım hazır gelir; kişisel bilgi, adres, plaka ve fotoğraf eklenmez; kullanıcı metni görüp kendisi gönderir. Yol seçilecek: GitHub Issues hesap ister, e-posta istemez
- [ ] Google Play ve F-Droid başvurusu
- [ ] Topluluk şablon paketleri
