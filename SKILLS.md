# SKILLS.md — Proje Skill Haritası

Bu dosya, `sikayet_uygulamasi` projesinde tanımlı uzmanlık rehberlerinin (**Workspace Skills**) dizinidir. Antigravity `.agents/skills/*/SKILL.md` klasörlerini otomatik keşfeder; diğer ajanlar (Claude Code, Codex, Cursor vb.) ilgili görevde aşağıdaki dosyalara doğrudan başvurmalıdır.

| Skill Adı | Konum | Ne Zaman Kullanılır? |
| :--- | :--- | :--- |
| **`portal-adapter`** | [SKILL.md](.agents/skills/portal-adapter/SKILL.md) | Yeni bir belediye, 112, CİMER veya resmi kurum portalını incelerken, JS otomatik doldurma adaptörü yazarken ya da mevcut adaptörün selector'larını güncellerken. |
| **`pedestrian-templates`** | [SKILL.md](.agents/skills/pedestrian-templates/SKILL.md) | Yaya öncelikli şablonları (`assets/templates/pedestrian_templates.json`) oluştururken, yer tutucu (placeholder) kurallarını, hedef kurum eşleştirmesini veya yerel anahtar kelime skorlarını güncellerken. |
| **`flutter-cross-platform`** | [SKILL.md](.agents/skills/flutter-cross-platform/SKILL.md) | Platforma özel kod (Android/iOS WebView, ML Kit, Share Intent, Geocoder) ile Flutter Web hafif mod uyumluluğunu kurarken, test veya APK/Web build alırken. |
| **`complaint-history-citation`** | [SKILL.md](.agents/skills/complaint-history-citation/SKILL.md) | Şikayet geçmişi şemasını, yakın konum/kategori/plaka eşleştirme algoritmasını, takip numarası kaydını ve resmi Türkçe atıf metni üretimini geliştirirken. |

## Yeni Skill Ekleme Kuralı

Projede tekrarlayan yeni bir uzmanlık alanı oluştuğunda (ör. Faz 3'te yerel küçük sınıflandırma modeli eğitimi/entegrasyonu veya Faz 4'te CİMER/e-Devlet akışı):
1. `.agents/skills/<kebab-case-ad>/SKILL.md` dosyasını geçerli YAML frontmatter (`name`, `description`) ile oluştur.
2. Kısa ve prosedür odaklı tut; büyük teknik referansları aynı klasör içindeki `references/` altına koy.
3. Bu `SKILLS.md` tablosuna ekle.
