# Kaldırımlar: Gizlilik Politikası

Son güncelleme: 1 Ocak 2027

Kaldırımlar (eski adı Yaya Şikayet Asistanı) bağımsız bir uygulamadır. **Resmi bir devlet uygulaması değildir ve hiçbir kurumla bağlantısı yoktur.** Acil durumda 112'yi arayın.

## Kısaca

- Uygulamanın kendi sunucusu yoktur. Geliştirici sizin hiçbir verinizi almaz.
- Reklam, izleme, kullanım ölçümü veya otomatik hata bildirimi yoktur.
- Bilgileriniz telefonunuzda şifreli durur. Siz istemeden bir yere gitmez.

## Telefonunuzda saklananlar

Aşağıdakiler yalnızca cihazınızda, AES-256-GCM ile şifreli saklanır:

- Girdiyseniz kimlik ve iletişim bilgileriniz (ad, T.C. kimlik no, doğum tarihi, kimlik seri no, telefon, e-posta, adres)
- Şikayet geçmişiniz (konum, adres, plaka, metin), yarım kalan başvurunuz ve takip numaralarınız
- KVKK onay kayıtlarınız ve onayladığınız adres adları
- Doldurduğunuz belediye veya 112 formunun, seçilen mahalle için gösterdiği sokak adları (en çok 60 mahalle)

Fotoğraflar telefonunuzun galerisinde durur, uygulama yalnızca bağlantısını saklar. Uygulamanın kamerasıyla çektiğiniz fotoğraf galeriye kaydedilir. Başka uygulamadan paylaştığınız veya kırptığınız fotoğraf, başvuru kaydedilirken galeriye yeni bir fotoğraf olarak eklenir; asıl fotoğraf değişmez. Telefonunuz galerinizi yedekliyorsa bu fotoğraflar da diğerleri gibi yedeklenir. Galeriye kaydedilemeyen fotoğrafın (Android 10'dan eski telefonlar ve uygulamanın eski sürümlerindeki kayıtlar dahil) bir kopyası uygulamanın kendi alanında tutulur. Uygulamanın kendi verileri bulut yedeğine alınmaz ve siz silene kadar telefonda kalır. "Geçmişi yedekle" düğmesi, sizin onayınızla şikayet geçmişini şifresiz olarak panoya kopyalar.

### Resmi formda yazdıklarınızın okunması

Uygulamanın doldurduğu bir resmi formda (belediye, 112 İhbar, CİMER, e-Belediye) kendiniz yazdığınız ad, soyad, T.C. kimlik no, kimlik seri no, doğum tarihi, telefon ve e-posta uygulama tarafından okunur. Amaç, sonraki başvuruda bunları yeniden yazmamanızdır. Bilgiler kaydedilmeden önce size gösterilip sorulur; "Hayır" derseniz saklanmaz. Okunan bilgi geliştiriciye veya başka bir yere gönderilmez.

Belediye ve 112 formlarında, seçilen mahallenin sokak listesi de okunup telefonda saklanır; böylece aynı mahalledeki sonraki şikayette bu sokaklar önerilir. Uygulama başka mahallelerin listesini kendiliğinden açmaz ve listeyi kimseye göndermez. "Gizlilik ve izinler" sayfasında mahalle mahalle silebilirsiniz.

e-Devlet giriş sayfası (`turkiye.gov.tr`), parolalar, SMS kodları ve güvenlik doğrulamaları okunmaz.

## Telefondan çıkanlar

| Ne zaman | Ne | Nereye |
|---|---|---|
| Belediye veya 112 İhbar formunu açıp doldurduğunuzda ve gönderdiğinizde | Formun istediği kimlik ve iletişim bilgileri, şikayet metni, adres ve eklediğiniz fotoğraflar | Seçtiğiniz belediyenin veya 112 İhbar'ın resmi sitesi |
| CİMER formunu açıp doldurduğunuzda ve gönderdiğinizde (İstanbul dışında önerilen kurumdur; değiştirebilirsiniz) | Ad, soyad, T.C. kimlik no, doğum tarihi, telefon, kayıtlıysa ve izin verirseniz kimlik seri no, şikayet metni, adres ve eklediğiniz fotoğraflar | CİMER (`cimer.gov.tr`) |
| e-Belediye formunu açıp doldurduğunuzda ve gönderdiğinizde | Telefon, şikayet metni, adres ve eklediğiniz fotoğraflar | İçişleri Bakanlığı e-Belediye sistemi (`belediye.gov.tr`) |
| WhatsApp hattıyla devam ettiğinizde (uygulama bazı konularda ve ana arterlerde bu hattı önerir; değiştirebilirsiniz) | Hazırlanan metin | WhatsApp; göndermek size kalır |
| Harita ve adres bulma iznini açarsanız (varsayılan kapalı) | Konumun koordinatı, haritada baktığınız yer ve aradığınız adres | OpenStreetMap |
| Aynı izin açıkken adres bulunurken ("Google adres servisini kapat" seçilmedikçe) | Konumun veya haritada seçtiğiniz noktanın koordinatı | Telefonunuzun adres servisi: çoğu Android telefonda Google, iPhone'da Apple |

Bu hizmetler internet bağlantısının gereği olarak IP adresinizi de görür ve kendi gizlilik kurallarını uygular. Bazı resmi siteler Google reCAPTCHA kullanır; o sayfalarda Google da veri alabilir. CİMER ve e-Belediye için e-Devlet girişini uygulamanın içinde açılan resmi sayfada kendiniz yaparsınız. Doğrulamayı ve son gönderimi her zaman siz yaparsınız.

Plaka telefonda okunur. Fotoğraf bunun için hiçbir yere gönderilmez.

## İzinler

- **Kamera ve fotoğraflar:** şikayet fotoğrafı çekmek veya seçmek
- **Konum:** şikayetin yerini bulmak; yeni şikayet başlattığınızda veya haritada istediğinizde, yalnızca uygulama açıkken
- **Parmak izi veya yüz:** kimlik seri numaranızı korumak; bu veri uygulamaya gelmez
- **İnternet:** resmi siteler ve izin verirseniz OpenStreetMap ile telefonunuzun adres servisi

Seçtiğiniz fotoğrafın içinde çekim yeri ve zamanı varsa bunlar da telefonda okunur; bunun için ayrı izin istenmez.

İzinleri telefonun ayarlarından istediğiniz an kapatabilirsiniz.

## Silme ve haklarınız

Kayıtlı bilgilerinizi uygulamada istediğiniz an görebilir, düzeltebilir ve silebilirsiniz. Ayarlar içindeki "Veri yönetimi" sayfasında "Tüm yerel verileri sil" düğmesi tüm kayıtları, uygulamadaki fotoğraf kopyalarını, şifreleme anahtarını ve site çerezlerini kalıcı olarak siler. Galerinizdeki fotoğraflar silinmez; onları galeriden siz silersiniz. Uygulamayı kaldırmak da yerel verileri siler. Resmi kuruma gönderdiğiniz başvuru o kurumdadır; silinmesini kurumdan istemeniz gerekir.

## Çocuklar

Uygulama çocuklara yönelik değildir.

## Değişiklikler ve iletişim

Bu metin değişirse üstteki tarih güncellenir ve önemli değişiklikler sürüm notlarında yazılır; önceki sürümler proje geçmişinde görülebilir. Geliştirici: BerkhanB (GitHub). Sorularınız için: https://github.com/BerkhanB/yaya-sikayet-asistani/issues (herkese açıktır, kişisel bilgi yazmayın).

---

## English summary

This is an independent app, not affiliated with any government body. It has no server of its own, no ads, no analytics and no tracking. Your details, history and photos stay encrypted or in private app storage on your phone. Personal details that you type into an official form yourself are read by the app so that it can offer to save them; nothing is kept if you decline. The street names that a municipal or 112 form lists for the chosen neighbourhood are kept encrypted on your phone as suggestions for later. The e-Devlet sign-in page, passwords and codes are never read. Data leaves the phone only when you open, fill in and send an official form (municipality, 112, CİMER or e-Belediye), hand a text to WhatsApp, or turn on map and address lookup (off by default), which sends coordinates to OpenStreetMap and to your phone's address service (Google on most Android phones; it can be switched off) and address searches to OpenStreetMap. Some official sites use Google reCAPTCHA. You can erase all local data in the app's settings.
