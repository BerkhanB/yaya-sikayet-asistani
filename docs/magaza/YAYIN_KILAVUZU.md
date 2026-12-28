# Mağaza Yayın Kılavuzu

Mağaza metinleri: `fastlane/metadata/android/` (F-Droid kendisi okur, Play Console'a elle girilir).

## Google Play

1. **İmza:** `key.properties` ve anahtar repo dışındadır; `android/key.properties` olarak kopyalanır. Telefondaki PoC sürümü debug anahtarıyla imzalıdır: mağaza sürümü onun üstüne kurulamaz, uygulamayı silmek de yerel verileri siler.
2. **Paket:** `flutter build appbundle --release`
3. **Gizlilik politikası adresi:** `GIZLILIK_POLITIKASI.md` dosyasının herkese açık GitHub adresi (repo herkese açık olmalı).
4. **Resmi kurum beyanı:** Play Console'da uygulamanın bir devlet kurumuna ait olmadığı seçilir. Açıklama metnindeki "resmi değildir" cümlesi ve resmi site bağlantıları kaldırılmaz. Adda, simgede ve ekran görüntülerinde kurum logosu veya "resmi" sözü kullanılmaz.
5. **Ekran görüntüleri:** yalnızca sahte kişi, plaka ve adresle çekilir.
6. Yeni kişisel geliştirici hesabında önce kapalı test gerekir (12 kişi, 14 gün; güncel kural Play Console'da görünür).

### Veri güvenliği formu (taslak)

Form gönderilmeden önce Google'ın o günkü tanımlarıyla karşılaştırılır. Uygulama verileri geliştiriciye göndermez; aşağıdakiler kullanıcının seçtiği kuruma, izin verirse OpenStreetMap'e ve telefonun adres servisine (çoğunlukla Google) gider. Temkinli yanıt "toplanıyor"dur.

| Veri | Yanıt | Zorunlu mu | Amaç |
|---|---|---|---|
| Ad, e-posta, telefon, adres, diğer kimlik bilgileri | Toplanıyor | İsteğe bağlı | Uygulama işlevi |
| Kesin ve yaklaşık konum | Toplanıyor | İsteğe bağlı | Uygulama işlevi |
| Fotoğraflar | Toplanıyor | İsteğe bağlı | Uygulama işlevi |
| Uygulama içi diğer içerik (şikayet metni) | Toplanıyor | İsteğe bağlı | Uygulama işlevi |
| Uygulama etkileşimleri, hata kayıtları, cihaz kimlikleri | Toplanmıyor | | |

- Paylaşım: aktarımı kullanıcı kendisi başlatır ve onaylar.
- Aktarımda şifreleme: evet (yalnızca HTTPS).
- Silme: uygulama içinden; hesap yoktur.

## F-Droid

- Google Play Services ve ML Kit yoktur; `geocoding` paketi yalnızca Android'in kendi `Geocoder` özelliğini çağırır. `third_party/geolocator_android/DEGISIKLIKLER.md` konum paketindeki farkı anlatır.
- Plaka modellerinin kaynağı ve lisansı: `assets/models/README.md`
- Başvuru, repo herkese açılıp sürüm etiketi (`v1.0.0`) konduktan sonra `fdroiddata` deposuna yapılır.
- Resmi sitelere bağımlılık nedeniyle "Non-Free Network Services" veya "Tethered Network Services" etiketi konabilir.
