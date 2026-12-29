# Kullanılan Kaynaklar

Uygulamanın kendi kodu [GPL-3.0](../LICENSE) lisanslıdır. Aşağıdaki veri ve parçaların kendi lisansları vardır.

Plaka modelleri: [assets/models/README.md](../assets/models/README.md); uygulamada Ayarlar > Yardım > Açık kaynak lisansları. Google'sız konum paketi (MIT): [third_party/geolocator_android/DEGISIKLIKLER.md](../third_party/geolocator_android/DEGISIKLIKLER.md).

Ana arter listesi (`assets/geo/istanbul_main_roads.json`): [İBB Açık Veri Portalı, UKOME ana arterler](https://data.ibb.gov.tr/dataset/ukome-yol-parcasi-bazinda-ana-arterler). Atıf 4.0 Uluslararası (CC BY 4.0) kapsamında lisanslanan kamu sektörü bilgilerini içerir ([lisans](https://data.ibb.gov.tr/license)). Mahalle listesi, mahalle sınırları, sokak adları ve sokakların haritadaki yerleri (`assets/geo/istanbul_neighborhoods.json`, `assets/geo/istanbul_street_points/`): © OpenStreetMap katkıda bulunanlar ([ODbL](https://www.openstreetmap.org/copyright)); bu dosyalar ODbL ile paylaşılır.

Sokak adları (`assets/geo/street_names/`): [turkey-geo-api](https://github.com/onurusluca/turkey-geo-api), Onur Usluca, MIT ([lisans metni](../assets/geo/street_names/LICENSE.txt)). Yazımlar `scripts/build_street_names.py` ile düzenlendi.

Belediyelerin kendi sokak listeleri (`assets/geo/municipal_streets/`): [Kadıköy Belediyesi Açık Veri Portalı](https://acikveri.kadikoy.bel.tr/) ve [Küçükçekmece Belediyesi Açık Veri Platformu, Yollar İstatistik](https://acikveri.kucukcekmece.bel.tr/dataset/62). [Atıf 4.0 Uluslararası (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/deed.tr) kapsamında lisanslanan kamu sektörü bilgilerini içerir; yalnızca sokak ve mahalle adları alındı, yazımları düzenlendi (`scripts/build_street_points.py`).
