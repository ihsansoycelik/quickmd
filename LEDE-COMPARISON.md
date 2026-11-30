# Lede / Glifa / QuickMD karşılaştırması (2026-11-27)

Aynı metin üç editöre yazılarak, imleç başlık, kalın kelime ve liste satırına götürülerek test edildi.

## Yazma davranışı

| Durum | Lede | Glifa | QuickMD (önce) |
|---|---|---|---|
| İmleç başlıkta | `#` hiç görünmez, satır kaymaz | `#` görünür, katlama oku var | `# ` görünür, başlık sağa kayar |
| İmleç kalın/kod/link içinde | işaretler gizli kalır | gizli | gizli (satır dışında), satırda görünür |
| `### ` yazınca | anında başlığa döner, `###` gizlenir | `###` görünür kalır | `###` imleç satırında görünür |
| `**bo` yazarken | kalın olarak başlar (çift otomatik kapanır) | `**bo` ham | `**bo` ham |
| Liste satırında imleç | madde işareti (•) kalır | • kalır | ham `-` görünür |
| Otomatik devam eden `- ` içine `- [ ] ` / `> ` yazmak | göreve / alıntıya dönüşür | iç içe karışır | `- - [ ]`, `- > ` (bozuk) |
| Boş maddede Return | listeden çıkar | çıkar | çıkar |
| Tab ile iç içe | var | var | var |

## Okuma ve diğer işlevler

- Lede: Write / Read / Source üç mod, alt formatlama çubuğu, kelime sayısı ve okuma süresi, Focus, Outline, Writing Goal, bölüm katlama, satır numaraları, Copy/Paste as Markdown, Paste as Table, Export PDF/HTML, Insert: dipnot, callout, ayırıcı, denklem, diyagram, bugünün tarihi.
- Glifa: kenar çubuğu ve klasör, Reading Mode, Focus ve Typewriter mod, başlık katlama, belge istatistikleri, link kontrolü, başlık yeniden adlandırma, front matter, içindekiler.
- QuickMD kuralı: tek görünüm, araç çubuğu ve kenar çubuğu yok. Bu yüzden çubuk/kenar çubuğu alınmadı; işlevler menüye ve editöre eklendi.

## Ayarlar (ayrıntılı)

- Lede Appearance: sayfa rengi Paper / White / Grey / Black, sistem görünümünü izle, vurgu rengi, yazı boyutu, satır genişliği (Narrow/Normal/Wide), okuma hızı (dk başına kelime), yazma fontu Duo / Mono / Sans / Serif, okuma fontu, imleç (şekil, renk, kalınlık, yanıp sönme).
- Lede Writing: diğer cümleleri soluklaştır, daktilo kaydırma, yazarken pencere çerçevesini soldur, akıllı tırnak ve tire, formatlama çubuğu, Markdown işaretlerini göster, işaret ve parantez eşleme.
- Lede Writing Aids (cihazda, ağsız): dolgu kelimeler, çekinceler, gereksiz tekrarlar, klişeler, karmaşık kelimeler, uzun cümleler, edilgen yapı, -ly zarflar, tekrarlanan kelime, cümle ritmi.
- Lede General: yeni belge biçimi, Vim tuşları, açılışta ne olacağı, komut satırı.
- Glifa: Format › Heading (H1-H6, Promote/Demote), Block (önce/sonra paragraf, yukarı/aşağı taşı, bloğu sil, bloğa link kopyala), Table (satır/sütun ekle, sil, taşı, hizala, tabloyu düzenle), Check/Uncheck Selected; Copy As Markdown/HTML/Rich Text/Plain Text; Paste as Markdown; Export HTML/PDF/Word/RTF/EPUB…; Show Count As kelime/karakter/satır; Tools: link kontrolü, başlık yeniden adlandırma, bölüm çıkarma, istatistik; Insert: içindekiler, front matter, yorum.

## Plan (ikinci tur)

QuickMD kuralı korunur: tek görünüm, araç çubuğu/kenar çubuğu yok. Her şey menü, editör veya Ayarlar'a.

A. Yapı ve düzenleme: ⇧⌘O başlıklara hızlı atlama (Outline), bölüm katlama, H5/H6 + başlık yükselt/düşür, blok yukarı/aşağı taşı ve sil, seçili görevleri işaretle/kaldır, tablo menüsü (satır/sütun ekle-sil-taşı, hizala, düzenle), vurgu `==`, içindekiler ve front matter ekleme, başlığa link kopyala.
B. Yazma ve görünüm: yazma fontu Mono/Duo/Sans/Serif, satır genişliği Dar/Normal/Geniş, sayfa rengi Kağıt/Beyaz/Gri/Siyah, cümle odağı, yazarken çerçeveyi soldur, akıllı tırnak/tire, kitap paragrafı, yazım hedefi, sayacı kelime/karakter/satır, okuma hızı, Yazma Yardımları (uzun cümle, tekrar, dolgu, zarf, edilgen), Ayarlar penceresinin bu seçeneklerle yeniden düzenlenmesi.
C. Pano ve dışa aktarma: Farklı Kopyala (Markdown, HTML, Zengin Metin, Düz Metin), Markdown olarak yapıştır (zengin metni Markdown'a çevir), CSV/TSV'yi tablo olarak yapıştır, Word ve RTF dışa aktarma, link kontrolü.

## Bu dalda yapılanlar

Bkz. CHANGELOG.md "Unreleased".
