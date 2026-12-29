# Mağaza Yayın Kılavuzu

Mağaza metinleri: `fastlane/metadata/android/` (F-Droid kendisi okur, Play Console'a elle girilir).

Gizlilik politikası, uygulamadaki kısa metin (`privacy_page.dart`) ve veri güvenliği formu aynı şeyi söylemelidir. Politikadaki önemli değişiklik sürüm notlarına da yazılır.

## GitHub (beta)

1. `pubspec.yaml` içindeki sürümü yükselt; `+` işaretinden sonraki sayı her yayında artar.
2. `flutter build apk --release --split-per-abi --target-platform android-arm64` (imza: aşağıdaki 1. madde). `--split-per-abi` hep kullanılır: sürüm kodunu 2000 artırır, onsuz derlenen sonraki sürüm kurulu olanın üstüne kurulmaz.
3. `app-arm64-v8a-release.apk` dosyasını `yaya-sikayet-asistani-<sürüm>.apk` adıyla `v<sürüm>` etiketli Release'e ekle ve `README.md` içindeki indirme bağlantısını değiştir.

## Google Play

1. **İmza:** `key.properties` ve anahtar repo dışındadır; `android/key.properties` olarak kopyalanır. Telefondaki PoC sürümü debug anahtarıyla imzalıdır: mağaza sürümü onun üstüne kurulamaz, uygulamayı silmek de yerel verileri siler.
2. **Paket:** `flutter build appbundle --release`
3. **Gizlilik politikası adresi:** `GIZLILIK_POLITIKASI.md` dosyasının herkese açık GitHub adresi (`lib/app/project_links.dart`; repo herkese açık olmalı).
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
- **Adres verisi:** `assets/geo/` yalnızca açık veri içerir (OpenStreetMap ODbL; İBB, Kadıköy ve Küçükçekmece CC BY 4.0; ayrıntı: `README.md`). NVİ/UAVT listesi veya izinsiz başka liste eklenmez, adresi de hiçbir metinde önerilmez. NVİ listesi v0.1.0-beta sürümünde ve eski commit'lerde duruyor.
- Başvuru, repo herkese açılıp sürüm etiketi (`v0.1.0-beta` gibi) konduktan sonra `fdroiddata` deposuna yapılır.
- Resmi sitelere bağımlılık nedeniyle "Non-Free Network Services" veya "Tethered Network Services" etiketi konabilir.
