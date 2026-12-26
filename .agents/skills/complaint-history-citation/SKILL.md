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

- Tüm geçmiş kayıtları **yalnızca yerel cihazda** saklanır (mobilde SQLite, Web'de IndexedDB/localStorage + JSON dışa aktarım).
- Her kayıt en az şu alanları tutar: `id`, `createdAt`, `portalId`, `trackingNumber` (opsiyonel), `status`, `templateId`, `category`, `latitude`, `longitude`, `city`, `district`, `neighborhood`, `street`, `plates`, `description`, `referencedRecordIds`.
- Kullanıcı kayıtları silebilir, takip numarası ekleyip güncelleyebilir ve geçmişi JSON olarak yedekleyebilir.

## İlgili Geçmiş Şikayet Eşleştirme Kuralları

Yeni bir `ComplaintDraft` oluşturulduğunda `HistoryMatcher` aşağıdaki öncelik sırasıyla ilgili kayıtları önerir:

1. **Aynı Plaka Eşleşmesi (Yüksek öncelik):** Taslakta plaka varsa, geçmişte aynı normalize plakayı içeren kayıtlar mesafeden bağımsız eşleşir.
2. **Yakın Konum + Aynı Kategori / Şablon:** Taslakta koordinat varsa, Haversine mesafesi **≤ 75 metre** olan ve aynı `category` veya `templateId` değerine sahip geçmiş kayıtlar eşleşir.
3. **Aynı Mahalle + Aynı Sokak + Aynı Şablon (GPS yoksa):** Koordinat bulunamazsa normalize edilmiş `mahalle` + `sokak` + `templateId` eşleşmesi kullanılır.

Sonuçlar tarihe göre yeniden eskiye sıralanır; kullanıcı hangi geçmiş kayıtların atıfa dahil edileceğini tek dokunuşla açıp kapatabilir.

## Resmi Türkçe Atıf Metni Formatı (`CitationFormatter`)

Seçilen geçmiş kayıtlar kronolojik (eskiden yeniye) sıralanır ve aşağıdaki temiz formatta üretilir:

- **Tek önceki kayıt:**
  - Takip no varsa:
    `Not: Bu konu/konum hakkında daha önce 14.10.2026 tarihinde (Takip No: 45120) bildirim yapılmış olup sorun devam etmektedir.`
  - Takip no yoksa:
    `Not: Bu konu/konum hakkında daha önce 14.10.2026 tarihinde bildirim yapılmış olup sorun devam etmektedir.`
- **Birden fazla önceki kayıt (`N` adet):**
  - `Not: Bu konu/konum hakkında daha önce 14.10.2026 (Takip No: 45120) ve 02.11.2026 (Takip No: 48902) tarihlerinde toplam 2 kez daha bildirim yapılmış olup sorunun kalıcı olarak çözülmesini rica ederim.`

## Doğrulama

- Haversine mesafe hesabı (0 m, 50 m, 75 m sınır, 200 m dışı) için unit test yaz.
- Plaka normalizasyonu (`34 abc 123` == `34ABC123`) eşleşmesini test et.
- 0, 1, 2 ve 3+ önceki kayıtlı (takip no'lu ve takip no'suz) `CitationFormatter` çıktılarını unit testle doğrula.
