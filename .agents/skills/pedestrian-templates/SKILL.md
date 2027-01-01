---
name: pedestrian-templates
description: >-
  Use this skill when creating, editing, or validating pedestrian-first
  complaint templates in assets/templates/pedestrian_templates.json, updating
  placeholder rendering in TemplateEngine, or tuning local keyword matching in
  TemplateMatcherService.
---

# Pedestrian Templates & Local Matching Runbook

Bu skill, yaya öncelikli hazır şikayet şablonlarının tutarlı, resmi, hukuka uygun ve gelecekteki AI/yerel model katmanlarına hazır şekilde yönetilmesini sağlar.

## Şablon Tasarım İlkeleri

1. **Resmi, net ve ölçülü Türkçe dil:** Belediyelerin ve Emniyet/112 birimlerinin hızlı işlem yapabileceği, duygusal/hakaret içeren ifadelerden uzak, somut olgu ve talep odaklı metinler yaz. Olay, vatandaşın kendi gözlemidir: "… olduğunu gördüm"; "tespit edilmiştir" yazılmaz. `alt_secenek` metni "gördüm" ile bitecek biçimdedir.
2. **Yaya güvenliği ve erişilebilirlik vurgusu:** Çocuk arabası, yaşlı ve engelli erişimi ile yaya güvenliği riskini kısa ve nesnel biçimde vurgula.
3. **Sıfır yapay zeka bağımlılığı (Faz 1):** Her şablon, AI olmadan tek başına eksiksiz ve gönderime hazır resmi dilekçe üretebilmelidir.
4. **Gelecek uyumluluğu:** Her şablon, Faz 3 AI yönlendirmesi için `optionalPromptHint` ve yerel eşleştirici için `keywords` alanını taşır.

## Standart Yer Tutucular (Placeholders)

`TemplateEngine` (`lib/data/templates/template_engine.dart`) aşağıdaki standart yer tutucuları destekler; yeni bir yer tutucu gerekiyorsa önce `TemplateEngine`'e ekle ve test yaz:

- `{konum_satiri}` — Otomatik birleştirilmiş konum; geçerli EXIF/GPS koordinatı varsa ve `includeCoordinatesInText` açıksa sonuna `(GPS: 41.07895, 29.01194)` eklenir
- `{il}`, `{ilce}`, `{mahalle}`, `{sokak}`, `{adres_detay}`, `{koordinat}` — Tekil konum bileşenleri
- `{tarih_saat}` — Bildirim / fotoğraf çekim tarih-saati (`GG.AA.YYYY SS:DD`)
- `{arac:aracın|araçların}` — Plaka sayısına göre tekil veya çoğul yazım (birden çok plakada ikincisi)
- `{kullanici_notu_satiri}` — Varsa `"Ek Açıklama: ...\n\n"` bloğu (yoksa boş)
- `{onceki_sikayetler_satiri}` — Varsa `CitationFormatter` resmi atıf bloğu (yoksa boş)
- `{plakalar}`, `{kullanici_notu}`, `{onceki_sikayetler}` — Satır sonu eklemeden ham metin karşılıkları
- `{aracin_ifadesi}` — Plaka ve opsiyonel marka/renk birleşimi (ör. `34 ABC 123 plakalı beyaz Egea aracın` / `34 ABC 123 plakalı aracın` / `bir aracın`; birden çok plakada `… plakalı araçların`). Plaka metinde yalnızca burada geçer; ayrı "Tespit edilen plaka" satırı yazılmaz
- `{arac_bilgisi}` — Opsiyonel araç marka/renk ham metni
- `{alt_secenek}` — Şablon içi seçili `subOptions` metni (`ihbar_112` için varsa `shortText`)
- `{talep_aksiyonu}` — Seçili `subOptions` girdisinin `actionText` metni (her seçeneğin talebi farklıysa); kullanan şablonda her seçenekte `actionText` zorunlu, kullanmayanda yazılmaz
- `{kullanici_notu_inline}` — Satır sonu eklemeden tek satırlık 112 kısa not bloğu

**Belediye vs 112 Format Kuralı:**
- **Belediye (`bodyTemplate`):** Ham şablon `< 750` karakter olmalı; resmi portallarda satır sonları silindiği için `OLAY:` / `HUKUKİ DAYANAK: (1) ...; (2) ...; (3) ....` / `TALEP:` yapısını kullan ve sonuna `3071 s. K. m. 7` bilgilendirme talebi ekle.
- **112 İhbar Web (`portalBodyTemplates["ihbar_112"]`):** 1–2 kısa cümle (`< 320` karakter), `{aracin_ifadesi}` ve `{alt_secenek}` ile doğrudan olgu+konum+saat; `3071` veya uzun hukuki alıntı yazma.

**Kısa metin (`TemplateEngine.shortText`):** Az yer olan formlara (e-Devlet e-Belediye, 500 karakter) `bodyTemplate`, `HUKUKİ DAYANAK` bölümü, 3071 atfı, ilçe/il ve koordinat olmadan gider. Şablona ayrıca yazılmaz; yeni konuda sığdığını `quick_flow_test.dart` denetler.

**Uygulamada kalan bilgiler:** `subOptions[].safetyAlert` (beklenemeyecek tehlikede kimin aranacağı) ve `authorityNote` (kurum seçiminde kimin sorumlu olduğu) yalnızca ekranda görünür, başvuru metnine girmez.

**Tekil / çoğul:** "plaka(lar)", "kurum(lar)" gibi parantezli ek hiçbir metinde kullanılmaz; sayı biliniyorsa ona göre yazılır, bilinmiyorsa yalın tekil yeter (`template_and_matcher_test.dart` denetler).

**Ana arterde ilçenin işi:** `subOptions[].isDistrictMatter: true` olan ayrıntı (bina inşaatı, yıkım) için ana arterde önce ilçe, ardından büyükşehir belediyesi önerilir; denetim ruhsatı veren idarededir (3194 m. 32, 34), kaldırım işgaline büyükşehir de bakabilir. Altyapı kazısı ana arter kuralına uyar.

**Büyükşehir olmayan iller (`elsewhere`):** Metinde 5216, UKOME veya AYKOME geçiyorsa `elsewhere` o parçanın büyükşehirsiz illerdeki karşılığını verir (ör. 5393 m. 15/p). Anahtar, `bodyTemplate` içindeki metnin aynısı olmalıdır.

**Mevzuat Atıf Kuralı:** Şablonlara kanun/yönetmelik atıfı eklenirken yalnızca gerçek ve doğrulanmış Türkiye mevzuatı kullan (ör. 2918 sayılı KTK, 5326 sayılı Kabahatler Kanunu, 5393 sayılı Belediye Kanunu, Yaya Yolları ve Kaldırımların Tasarım Kuralları Hakkında Yönetmelik, Belediye Zabıta Yönetmeliği, Planlı Alanlar İmar Yönetmeliği, Erişilebilirlik İzleme ve Denetleme Yönetmeliği / TS 12576). Minimum token kullanımı için önce `docs/mevzuat/KONU_MADDE_INDEKSI.md` dosyasını oku; madde teyidi için yalnızca indeksin işaret ettiği `docs/mevzuat/{kanunlar,yonetmelikler,ekler,kilavuzlar}/*.md` satır aralığını aç (`docs/mevzuat/pdf/` yalnızca görsel çizim gerekirse kullanılır; link/katalog: `docs/mevzuat/mevzuat_kaynaklari.csv`). Doğrulanamayan madde/fıkra numarası uydurma.

**Kural:** Boş kalan opsiyonel yer tutucular metinde çift boşluk, kırık noktalama veya ham `{...}` metni bırakmamalıdır.

## Şablon JSON Şeması (`assets/templates/pedestrian_templates.json`)

```json
{
  "id": "sidewalk_parking_vehicle",
  "title": "Kaldırım / Yaya Yolu Hatalı Park (Araç)",
  "shortTitle": "Kaldırıma Park",
  "label": "Kaldırıma park",
  "category": "yaya_guvenligi",
  "groupIds": ["hatali_park", "kaldirim_isgali"],
  "defaultPortals": ["ihbar_112"],
  "besiktasContentType": "ŞİKAYET",
  "requiresPlate": true,
  "keywords": ["kaldırım", "araba", "araç", "park", "hatalı park", "plaka"],
  "subOptions": [{"id": "on_sidewalk", "label": "Kaldırım üzerinde", "text": "yaya kaldırımı üzerine", "shortText": "yaya kaldırımı üzerine"}],
  "portalBodyTemplates": {"ihbar_112": "..."},
  "bodyTemplate": "OLAY: ...\n\nHUKUKİ DAYANAK: (1) ...; (2) ....\n\n{kullanici_notu_satiri}{onceki_sikayetler_satiri}TALEP: ...",
  "optionalPromptHint": "Kaldırıma park eden araç için kısa 112 ihbarı ve resmi belediye başvurusu."
}
```

`defaultPortals` yalnızca `ihbar_112`, `besiktas_bel` ve `metropolitan_municipality` alır. `besiktas_bel` "ilgili ilçe belediyesi", `metropolitan_municipality` "önce büyükşehir, yoksa ilçe" demektir (ör. trafik ışığı); gerçek kurumu konuma göre `PortalRegistry` seçer; sokak ana arterse büyükşehir önce gelir. Hatalı park şablonlarında varsayılan yalnızca 112'dir.

**Olgu Kuralı:** Kalıp, kullanıcının görmediği bir olayı kesinmiş gibi anlatmamalıdır (ör. "engelli yayaları yola inmeye zorlamıştır" yerine "yayaların yola inmesine yol açabilecek durumdadır"). Kullanıcının ölçmediği ölçüyü (cm) olay kısmına yazma; ölçü hukuki dayanakta ve talepte ("yerinde ölçüm") kalır. Yeni veya değişen şablonlarda uygula.

## Doğrulama

- Şablon sayısı değişirse README ve ROADMAP'teki sayıyı güncelle (`scripts/check_agent_kit.ps1` denetler).
- Her şablonun benzersiz `id`, geçerli `defaultPortals` kimlikleri ve en az 4 Türkçe anahtar kelimesi olduğunu unit testle doğrula.
- Boş opsiyonel alanlarla (plakasız, notsuz, atıfsız) render edildiğinde metinde `{` veya `}` kalmadığını ve art arda 3'ten fazla yeni satır oluşmadığını test et.
- `KeywordTemplateMatcher` için en az 1 örnek Türkçe serbest cümleyle doğru şablonun ilk 2 sırada geldiğini doğrula.
