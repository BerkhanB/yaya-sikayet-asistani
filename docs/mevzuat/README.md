# Yaya Öncelikli Mevzuat Arşivi (`docs/mevzuat/`)

Bu klasör, `assets/templates/pedestrian_templates.json` şablonlarının **doğrulanmış, güncel ve resmi** Türkiye mevzuatına dayanması için hem **yapay zeka ajanlarına (minimum token)** hem de **insan okuyuculara (PDF)** yönelik çift formatlı resmi mevzuat arşivini içerir.

- **İlk Durak — Konu & Madde İndeksi (Minimum Token):** [KONU_MADDE_INDEKSI.md](KONU_MADDE_INDEKSI.md) — Her yaya sorunu/şablon için doğrulanmış madde numaralarını, sayısal standartları ve kesin satır aralıklarını (`#Lstart-Lend`) içerir.
- **Ana Katalog (CSV):** [mevzuat_kaynaklari.csv](mevzuat_kaynaklari.csv) — Her kayıt için `md_repo_yolu`, `pdf_repo_yolu`, dosya boyutları, `mevzuat_sayfa_linki`, `orijinal_indirme_linki`, Resmî Gazete bilgileri ve ilgili şablon kimliklerini içerir.
- **Ajan Klasörleri (Sadece `.md`):** `46` kompakt UTF-8 Markdown dosyası (~`3.44` MB) — `kanunlar/`, `yonetmelikler/`, `ekler/`, `kilavuzlar/`.
- **Kullanıcı Klasörleri (Sadece `.pdf`):** `56` PDF dosyası (~`83.7` MB) — `pdf/kanunlar/`, `pdf/yonetmelikler/`, `pdf/ekler/`, `pdf/kilavuzlar/` (3 çok dosyalı yönetmelik eki kendi alt klasöründe ayrı PDF'ler halindedir).

## Dizin Yapısı

| Klasör | İçerik | Format |
| :--- | :--- | :--- |
| `kanunlar/` | 8 temel kanun (2918, 5326, 5393, 5216, 3194, 5378, 2872, 3071) | Sadece `.md` |
| `yonetmelikler/` | 19 yönetmelik (*Yaya Yolları ve Kaldırımların Tasarım Kuralları* dahil) | Sadece `.md` |
| `ekler/` | 14 yönetmelik eki (ZIP/DOC/DOCX/XLSX ve taranmış görsel tablolar dahil) | Sadece `.md` |
| `kilavuzlar/` | 5 bakanlık denetim formu, 2024 Erişilebilirlik Kılavuzu ve 2025 Genelgesi | Sadece `.md` |
| `pdf/` | Yukarıdaki 4 klasörün tamamının birebir insan-okunabilir ayna kopyası | Sadece `.pdf` |

## Ajan Kullanım Kuralı

1. Minimum token kullanımı için önce sadece [KONU_MADDE_INDEKSI.md](KONU_MADDE_INDEKSI.md) dosyasını oku ve metin doğrulaması için yalnızca orada belirtilen `.md` satır aralığını (`#Lstart-Lend`) aç; görsel çizim/şema incelenmesi gerekmedikçe `pdf/` klasörünü açma.
2. Şablonlara kanun veya yönetmelik madde numarası eklemeden önce ilgili metni buradaki `.md` dosyasından doğrula; doğrulanmayan madde/fıkra numarası yazma.
3. Bu klasör `assets/` altında olmadığından Flutter APK/Web derleme boyutuna dahil edilmez.

## Kaynak Özeti

| Tür | Adet |
| :--- | ---: |
| Yönetmelik | 19 |
| Yönetmelik Eki | 14 |
| Kanun | 8 |
| Resmi Denetim Formu | 3 |
| Resmi Kılavuz | 1 |
| Resmi Genelge | 1 |
