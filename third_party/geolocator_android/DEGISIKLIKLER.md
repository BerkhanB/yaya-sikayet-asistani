# `geolocator_android` 5.3.1, Google'sız

Kaynak: https://pub.dev/packages/geolocator_android/versions/5.3.1 (MIT, bkz. `LICENSE`).

Farklar yalnızca şunlardır:

- `FusedLocationClient.java` ve Google Play Services bağımlılığı silindi.
- `GeolocationManager.java` her zaman Android'in kendi konum servisini (`LocationManagerClient`) kullanır.
- Testler ve örnek uygulama alınmadı.

Güncellerken yeni sürümü kopyalayıp aynı farkları uygulayın.
