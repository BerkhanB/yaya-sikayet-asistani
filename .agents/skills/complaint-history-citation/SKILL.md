---
name: complaint-history-citation
description: >-
  Use this skill when working on local complaint history storage, spatial or
  plate-based prior complaint matching, tracking number recording, or generating
  formal Turkish prior-complaint citation paragraphs.
---

# Complaint History & Prior Citation Runbook

Bu skill, kullanıcının geçmiş şikayetlerini cihazında güvenle saklama ve yeni şikayetlerde önceki bildirimlere otomatik atıf yapma kurallarını tanımlar.

## Veri Saklama Kuralları

- Tüm geçmiş kayıtları **yalnızca yerel cihazda** saklanır: `LocalHistoryRepository` tüm geçmişi AES-256-GCM ile şifreleyip tek SharedPreferences kaydında tutar (Web'de `localStorage`). SQLite kullanılmaz.
- Bir kayıt (`ComplaintRecord`) tek bir **olaydır**: konum, şablon, plaka, metin, `observedAt`, `photoPaths`, `referencedRecordIds`.
- Kurum başvuruları olayın `submissions` listesindedir (`PortalSubmission`: `portalId`, `trackingNumber`, `status` = `draft` | `submitted` | `resolved`, `submittedAt`, `submittedDescription`).
- Şifreli veri okunamıyorsa üzerine yazılmaz; hata kullanıcıya gösterilir.
- JSON yedeğe fotoğraf yolu yazılmaz, içe aktarmada kabul edilmez.
- "Yeniden kullan" eski kaydın fotoğraflarını geçici kopya olarak getirir (`PlatformIncidentPhotoStore.workingCopyOf`); eski kaydın fotoğrafına dokunulmaz. Olay tarihi de eski kayıttan gelir; kullanıcı değiştirmedikçe aynı olaydır ve o kayda atıf kendiliğinden yazılmaz.
- Kullanıcı kayıtları silebilir, takip numarası ekleyip güncelleyebilir ve geçmişi JSON olarak yedekleyebilir.

## İlgili Geçmiş Şikayet Eşleştirme Kuralları

Yalnızca en az bir `submitted` başvurusu olan olaylar önerilir; taslak ve çözülmüş kayıtlar hariçtir. Yeni bir `ComplaintDraft` oluşturulduğunda `HistoryMatcher` aşağıdaki öncelik sırasıyla ilgili kayıtları önerir:

1. **Aynı Plaka Eşleşmesi (Yüksek öncelik):** Taslakta plaka varsa, geçmişte aynı normalize plakayı içeren kayıtlar mesafeden bağımsız eşleşir.
2. **Yakın Konum + Aynı Şablon:** Taslakta koordinat varsa, Haversine mesafesi **≤ 75 metre** olan ve aynı `templateId` değerine sahip kayıtlar eşleşir. Yalnızca `category` aynıysa kayıt başka bir sorundur (`nearbyOtherTopic`): listelenir ama kullanıcı seçmedikçe metne girmez.
3. **Aynı İlçe + Mahalle + Sokak + Şablon (taslakta GPS yoksa):** Sokak adı ve türü (cadde/sokak) birlikte eşleşmelidir. Taslakta GPS varsa sokak eşleşmesine düşülmez.

Aynı plaka eşleşmeleri önce, sonra yeniden eskiye sıralanır; kullanıcı hangi geçmiş kayıtların atıfa dahil edileceğini tek dokunuşla açıp kapatabilir.

## Resmi Türkçe Atıf Metni Formatı (`CitationFormatter`)

Seçilen geçmiş kayıtlar kronolojik (eskiden yeniye) sıralanır ve aşağıdaki temiz formatta üretilir. Takip numarası kurum adıyla yazılır:

- **Tek önceki kayıt:**
  - Takip no varsa:
    `Not: Bu konu/konum hakkında daha önce 14.10.2026 tarihinde (Beşiktaş Belediyesi Takip No: 45120) bildirim yapılmış olup sorun devam etmektedir.`
  - Takip no yoksa:
    `Not: Bu konu/konum hakkında daha önce 14.10.2026 tarihinde bildirim yapılmış olup sorun devam etmektedir.`
- **Başka konu (kullanıcı seçerse, `formatOtherTopics`):** "sorun devam etmektedir" yazılmaz:
  `Not: Bu konum için daha önce başka konuda başvuru yapılmıştır: 03.11.2026 (112 İhbar Takip No: T-1).`
- **Birden fazla önceki kayıt (`N` adet):**
  - `Not: Bu konu/konum hakkında daha önce 14.10.2026 (Beşiktaş Belediyesi Takip No: 45120) ve 02.11.2026 (Beşiktaş Belediyesi Takip No: 48902) tarihlerinde toplam 2 kez daha bildirim yapılmış olup sorunun kalıcı olarak çözülmesini rica ederim.`

## Doğrulama

- Haversine mesafe hesabı (0 m, 50 m, 75 m sınır, 200 m dışı) için unit test yaz.
- Plaka normalizasyonu (`34 abc 123` == `34ABC123`) eşleşmesini test et.
- 0, 1, 2 ve 3+ önceki kayıtlı (takip no'lu ve takip no'suz) `CitationFormatter` çıktılarını unit testle doğrula.
