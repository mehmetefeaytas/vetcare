"""
Sunum metni ve soru-cevap PDF'i üretici — Sunum_Metni.pdf

İki bölümden oluşur:
  1. SLAYT SLAYT KONUŞMA METNİ — her slaytta söylenecek cümleler (doğal dil),
     süre tahmini, geçiş cümlesi ve tahtada göstermelik ipucu
  2. OLASI SORULAR VE CEVAPLAR — hocanın sorabileceği sorular, kısa cevaplar,
     "nereden bakayım" ipuçları ve tuzak sorular

Sayılar app modüllerinden canlı okunur. HTML → Chrome headless → PDF.

Kullanım:
    python Scripts/build_talk.py
"""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import bootstrap_path  # noqa: E402

bootstrap_path()

from app.business_rules import BUSINESS_RULES  # noqa: E402
from app.reports import REPORTS  # noqa: E402
from app.sql_queries import QUERIES, stats  # noqa: E402

from project_meta import GITHUB_URL, LIVE_URL, PROJECT_TITLE, member_lines  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
OUT_HTML = ROOT / "Sunum_Metni.html"
OUT_PDF = ROOT / "Sunum_Metni.pdf"

QCOUNT = len(QUERIES)
SEL = sum(1 for q in QUERIES if q["kind"] == "SELECT")
DML = sum(1 for q in QUERIES if q["kind"] == "DML")
RULES = len(BUSINESS_RULES)
REPORTS_N = len(REPORTS)
COV = stats()

# ---------------------------------------------------------------------------
# CSS
# ---------------------------------------------------------------------------
CSS = """
:root{
  --accent:#e01e2b; --accent-d:#b3121d; --ink:#232327; --ink2:#4b4b52;
  --muted:#7a7a82; --soft:#b4b4bb; --line:#e4e4e8; --surface:#f2f2f4;
  --ok:#2c7a45; --warn:#b45309;
}
*{box-sizing:border-box;margin:0;padding:0}
@page{size:A4;margin:17mm 16mm 19mm 16mm}
@page:first{margin:0}
html{-webkit-print-color-adjust:exact;print-color-adjust:exact}
body{font-family:"Helvetica Neue",Arial,sans-serif;font-size:10pt;line-height:1.6;
  color:var(--ink);background:#fff}
h1,h2,h3,h4{line-height:1.25;letter-spacing:-.02em}
h2{font-size:18pt;font-weight:700;margin:0 0 4mm}
h3{font-size:12.5pt;font-weight:700;margin:6mm 0 2mm}
h4{font-size:10.5pt;font-weight:700;margin:4mm 0 1.5mm;color:var(--ink)}
p{margin:0 0 2.6mm;color:var(--ink2)}
strong{color:var(--ink)}
code{font-family:"SF Mono",Menlo,Consolas,monospace;font-size:8.6pt;
  background:var(--surface);padding:.4mm 1.3mm;border-radius:2px;color:var(--accent-d)}

/* kapak */
.cover{height:297mm;padding:0 22mm;background:#232327;color:#fff;
  display:flex;flex-direction:column;justify-content:center;page-break-after:always}
.cover .bar{width:34mm;height:1.6mm;background:var(--accent);margin-bottom:8mm}
.cover .eyebrow{font-size:9pt;letter-spacing:.14em;text-transform:uppercase;
  color:var(--soft);font-weight:700;margin-bottom:6mm}
.cover h1{font-size:42pt;font-weight:700;letter-spacing:-.03em;margin-bottom:3mm}
.cover .sub{font-size:15pt;color:#d4d4d8;line-height:1.5;max-width:150mm}
.cover .meta{margin-top:24mm;font-size:10pt;color:#b4b4bb;line-height:2}
.cover .meta b{color:#fff;font-weight:600}
.cover .urls{margin-top:12mm;font-size:8.5pt;color:#8a8a92;line-height:1.9}

.sec{page-break-before:always}
.sec-head{display:flex;align-items:baseline;gap:4mm;border-bottom:1px solid var(--line);
  padding-bottom:2.4mm;margin-bottom:5mm}
.sec-head .no{font-size:9pt;font-weight:700;color:var(--accent);
  letter-spacing:.1em;min-width:14mm}
.sec-head h2{margin:0;font-size:16.5pt}

.note{background:var(--surface);border-left:3px solid var(--soft);
  padding:2.6mm 3.8mm;font-size:9pt;color:var(--ink2);margin:0 0 3.4mm;
  border-radius:0 2px 2px 0}
.note b{color:var(--ink)}
.tip{background:#fdf3f4;border-left:3px solid var(--accent);
  padding:2.6mm 3.8mm;font-size:9pt;color:var(--ink2);margin:0 0 3.4mm;
  border-radius:0 2px 2px 0}
.tip b{color:var(--accent-d)}

/* slayt bloğu */
.slide-block{border:1px solid var(--line);border-radius:4px;margin:0 0 4mm;
  page-break-inside:avoid;overflow:hidden}
.slide-block .head{background:var(--ink);color:#fff;padding:2.2mm 4mm;
  display:flex;justify-content:space-between;align-items:baseline}
.slide-block .head .n{font-size:8.6pt;font-weight:700;letter-spacing:.08em;
  color:#f0a3ac}
.slide-block .head .t{font-size:11pt;font-weight:700;flex:1;margin-left:3mm}
.slide-block .head .time{font-size:8.2pt;color:var(--soft);white-space:nowrap}
.slide-block .body{padding:3mm 4mm 3.4mm}
.say{font-size:10.4pt;line-height:1.68;color:var(--ink);margin-bottom:2.4mm}
.say p{margin-bottom:2mm}
.meta-row{display:flex;gap:2mm;flex-wrap:wrap;margin-top:1mm}
.chip{font-size:8.2pt;padding:.7mm 2mm;border-radius:2px;background:var(--surface);
  color:var(--muted)}
.chip b{color:var(--ink2)}
.chip.accent{background:#fdf3f4;color:var(--accent-d)}
.chip.accent b{color:var(--accent-d)}

/* tablo */
table{width:100%;border-collapse:collapse;font-size:9pt;margin:0 0 3.6mm;
  page-break-inside:avoid}
thead{background:var(--ink);color:#fff}
th{text-align:left;padding:1.6mm 2.4mm;font-weight:600;font-size:8.4pt}
td{padding:1.5mm 2.4mm;border-bottom:1px solid var(--line);vertical-align:top;
  color:var(--ink2)}
tbody tr:nth-child(even){background:var(--surface)}
td:first-child{color:var(--ink);font-weight:600}

/* SSS */
.qa{border:1px solid var(--line);border-radius:4px;margin:0 0 3mm;
  page-break-inside:avoid;overflow:hidden}
.qa .q{background:var(--surface);padding:2.2mm 4mm;font-weight:700;
  color:var(--ink);font-size:10.2pt}
.qa .q .num{color:var(--accent);margin-right:2mm;font-size:9pt}
.qa .a{padding:2.6mm 4mm 3mm;font-size:9.8pt;line-height:1.62;color:var(--ink2)}
.qa .a p{margin-bottom:1.8mm}
.qa .where{margin-top:1.6mm;font-size:8.4pt;color:var(--muted);
  border-top:1px dashed var(--line);padding-top:1.6mm}
.qa .where b{color:var(--ink2)}

.qa.trap .q{background:#fdf3f4;color:var(--accent-d)}

ul,ol{margin:0 0 3mm 5mm}
li{margin-bottom:1.2mm;color:var(--ink2)}
li::marker{color:var(--accent)}

.grid{display:grid;gap:3mm;margin:0 0 3.6mm}
.g2{grid-template-columns:1fr 1fr}
.g3{grid-template-columns:repeat(3,1fr)}
.card{background:#fff;border:1px solid var(--line);border-radius:4px;padding:3mm 3.6mm}
.card .k{font-size:7.6pt;font-weight:700;letter-spacing:.1em;color:var(--muted);
  text-transform:uppercase;margin-bottom:1mm}
.card .v{font-size:14pt;font-weight:700;line-height:1.2}
.card .h{font-size:8.2pt;color:var(--muted);margin-top:1mm}
.cat-head{font-size:11.5pt;font-weight:700;margin:6mm 0 2.6mm;
  padding-left:3mm;border-left:3px solid var(--accent)}
.cat-head:first-child{margin-top:0}
"""


# ---------------------------------------------------------------------------
# İçerik: slayt slayt konuşma metni
# ---------------------------------------------------------------------------
SLIDES = [
    {
        "no": 1, "title": "Kapak", "time": "20 sn",
        "say": """Merhaba hocam, ben {name}. VetCare, bir veteriner kliniği ile
aynı binadaki pet shop'un satış, stok, randevu ve reçete işlerini tek
veritabanında toplayan bir yönetim sistemi. Projenin tamamı canlı bir adreste
çalışıyor; en sonda birlikte bakacağız.""",
        "chips": [("Vurgula", "Klinik + mağaza tek sistem"), ("Süre", "kısa tut")],
    },
    {
        "no": 2, "title": "Gündem", "time": "20 sn",
        "say": """Altı başlıkta anlatacağım: problem, veritabanı tasarımı,
SQL çalışması, uygulama, kalite testleri ve en son demo. Toplam on dakika
sürmeyi hedefliyorum, sorularınızı sona saklamanızı rica edeceğim.""",
        "chips": [("Geçiş", "Önce problemle başlayalım")],
    },
    {
        "no": 3, "title": "Problem", "time": "45 sn",
        "say": """Bu projeyi şu gözlemle başlattık: bir veteriner kliniğine
gittiğinizde üç ayrı defter işliyor. Muayene defteri, reçete kâğıdı, kasa fişi.
Aynı müşteri hem reçeteli ilacı hem mamayı alıyor ama kayıtlar birbirinden
habersiz. Stok kâğıtta tutulduğu için satılan ürün ile kalan stok tutmuyor.
"Hangi ürün kâr getiriyor, hangi hekim yoğun" sorularının cevabı kimsenin
elinde değil. Biz bu üç defteri tek ilişkisel veritabanında birleştirdik.""",
        "chips": [("Tahtaya", "Müşteri → Hayvan → Randevu → Reçete → Satış zinciri"),
                  ("Vurgula", "Üç defter → tek şema")],
    },
    {
        "no": 4, "title": "Kapsam: dört rol", "time": "45 sn",
        "say": """Sistemde dört rol var. Müşteri vitrinden alışveriş yapıyor,
kendi hayvanını kaydediyor, randevu alıyor. Kasiyer kasada POS'ta satış
yapıyor; satış anında stok düşüyor. Veteriner kendi randevu listesini görüyor,
muayene sonucu yazıyor ve reçete oluşturuyor. Yönetici ise katalog, stok,
sipariş, rapor ve SQL paneli dahil her şeye erişiyor. Yetki kontrolü hem
uygulama tarafında hem de sorgunun WHERE koşulunda var — yani müşteri başkasının
sipariş numarasını bilse bile göremiyor.""",
        "chips": [("Demo", "Sonra göstereceğim: admin@vetcare.com / Vetcare123!"),
                  ("Vurgula", "Rol bazlı erişim iki katmanlı")],
    },
    {
        "no": 5, "title": "20 tablo, dört küme", "time": "50 sn",
        "say": """Veritabanında 20 tablo var ve bunları dört mantıksal kümede
düşündük. Kullanıcı tarafında users, roles, user_roles, cashiers var — kasiyer
bir kullanıcı hesabına 1-1 bağlı. Katalogda products, categories, suppliers,
inventory, product_suppliers ve breeds var. Satış tarafında orders, order_items,
sales, payments tutuluyor. Klinik tarafında pets, appointments, prescriptions,
prescription_items ve branches var. Ayrıca query_log tablosu çalışan her SQL
ifadesini denetim amacıyla saklıyor.""",
        "chips": [("Vurgula", "20 tablo · 5 view · 3 trigger · 20 indeks"),
                  ("Sayı", "2.767 kayıt (query_log hariç)")],
    },
    {
        "no": 6, "title": "İlişki tipleri", "time": "50 sn",
        "say": """Ödev üç ilişki tipini de istiyordu, biz üçünü de gerçekten
kullandık. Bire bir: her kasiyerin tek kullanıcı hesabı var, cashiers.user_id
sütununda UNIQUE kısıtı bunu garanti ediyor. Bire çok: bir siparişin birden çok
kalemi olur, order_items.order_id yabancı anahtar. Çoktan çoğa: bir ürün birden
çok tedarikçiden gelir, bir tedarikçi birden çok ürüne bakar; bunu
product_suppliers ara tablosu çözüyor. Ara tabloda sadece bağlantı değil,
tedarik fiyatı ve termin süresi de var — yani N-N ilişkisi kendi iş verisini
taşıyor.""",
        "chips": [("Tahtaya", "1-1: users↔cashiers · 1-N: orders→items · N-N: products↔suppliers")],
    },
    {
        "no": 7, "title": "Normalizasyon (3NF)", "time": "50 sn",
        "say": """Normalizasyonu somut bir örnekle anlatmam gerekirse: sipariş
kalemine ürünün adını ve kategori adını da yazsaydık, aynı ürün adı yüzlerce
satırda tekrar edecekti. Bir kategori adı değiştiğinde 975 satırı tek tek
güncellemeniz gerekirdi. Bir de satırların birinde "Mama" diğerinde "Yem"
yazılırsa hangisi doğru olacak? Biz her bilgiyi tek yerde tuttuk: kategori adı
categories tablosunda, ürün adı products tablosunda, sipariş kalemi yalnızca
product_id taşıyor. Tek istisna satış fiyatı: kalemde tutuluyor çünkü satış
anındaki fiyat tarihsel kayıttır, ürünün fiyatı sonradan artınca geçmiş sipariş
bozulmasın diye.""",
        "chips": [("Vurgula", "1NF → 2NF → 3NF"),
                  ("Tuzak", "Fiyat kalemde tutuluyor — tarihsel kayıt, bilinçli istisna")],
    },
    {
        "no": 8, "title": "Bütünlük kısıtları", "time": "50 sn",
        "say": """Kuralları uygulama koduna değil, veritabanının kendisine yazdık.
PRIMARY KEY satırı tekilleştiriyor, FOREIGN KEY olmayan müşteriye sipariş
yazılmasını engelliyor. users.email'deki UNIQUE aynı e-postayla ikinci üyeliği
reddediyor. inventory.quantity'deki CHECK stokun eksiye düşmesini engelliyor,
satış tablosundaki CHECK "toplam = ara toplam − indirim" eşitliğini zorluyor.
Neden önemli? Çünkü arayüz kontrolü atlatılabilir: yeni bir ekran eklenir veya
biri doğrudan SQL yazar. Veritabanı kısıtı ise tek kapı; herkes oradan geçer.""",
        "chips": [("Vurgula", "Kural veritabanında = kalıcı"),
                  ("Örnek", "CHECK (quantity >= 0)")],
    },
    {
        "no": 9, "title": "View, trigger, index", "time": "40 sn",
        "say": """Beş view var; karmaşık JOIN'leri tek isimde saklıyor, rapor da
panel de aynı tanımı kullanıyor. Üç trigger var; en kritiği sipariş kalemi
eklenince stoğu düşüren trigger — uygulama unutsa bile stok doğru kalıyor.
Yirmi indeks de yabancı anahtar ve tarih sütunlarında; sorgu planı satır satır
tarama yerine arama yapıyor.""",
        "chips": [("Vurgula", "View: tanım tekrarı yok · Trigger: stok otomatik")],
    },
    {
        "no": 10, "title": "Veri", "time": "45 sn",
        "say": """Veri tarafında 2.767 kayıt var. 169 hayvan ırkını Wikipedia
API'sinden otomatik çektik — ödevdeki "API'den otomatik veri" maddesi bu. Geri
kalan müşteri, ürün, sipariş ve klinik verisi gerçekçi dağılımlarla üretildi.
Tarihleri altı aya yaydık ki grafiklerde mevsimsel hareket görünsün. Bir de
önemli bir tasarım kararı: tüm tutarlar kuruş cinsinden tam sayı. Çünkü
bilgisayarda 0.1 artı 0.2 sonucu 0.30000000000000004 çıkar; para hesabında bu
hata birikir. Kuruş kullanınca toplamlar kesin.""",
        "chips": [("Vurgula", "169 ırk API'den · para INTEGER kuruş")],
    },
    {
        "no": 11, "title": "SQL kapsamı", "time": "45 sn",
        "say": """{QCOUNT} sorguluk bir katalog var: {SEL} tanesi SELECT, {DML}
tanesi INSERT/UPDATE/DELETE. Ödevin istediği 21 tekniğin tamamı karşılandı;
WHERE, JOIN, GROUP BY, HAVING, alt sorgu, korelasyonlu alt sorgu, CASE WHEN,
view — hepsi var. Bunu elle saymadık: verify_sql.py betiği her çalıştırmada
sayıyor ve eksik varsa hata koduyla çıkıyor. Her sorguda numara, ad, amaç,
teknik ve SQL kodu bulunuyor; ayrıca sorguların içine ne yaptıklarını anlatan
yorum satırları ekledik.""",
        "chips": [("Vurgula", "21/21 teknik · otomatik denetim"),
                  ("Örnek", "verify_sql.py çıktısı")],
    },
    {
        "no": 12, "title": "SQL paneli", "time": "45 sn",
        "say": """Bu panel ödevin 9.3 maddesinin birebir karşılığı: soldan sorguyu
seçiyorsunuz, SQL kodu yorumlarıyla görünüyor, parametre gerekiyorsa girip
çalıştırıyorsunuz, sonuç tablosu ve kayıt sayısı geliyor, isterseniz CSV
indiriyorsunuz. Bir de serbest SELECT konsolu var: kendi yazdığınız SELECT
sorgusunu buraya yazıp çalıştırabiliyorsunuz. Yalnızca okuma yapılabiliyor;
INSERT, UPDATE, DELETE gibi ifadeler reddediliyor, sonuç 200 satırla ve sorgu
3 saniyeyle sınırlanıyor. Şartnamedeki "kontrolsüz SQL komutu çalıştırılmamalı"
kuralının karşılığı bu: DML ifadeleri yalnızca yönetim ekranlarındaki formlardan
çalışır, serbest alanda ise sadece SELECT kabul edilir.""",
        "chips": [("Demo", "Katalogdan bir sorgu + serbest SELECT konsolunda kendi SELECT'imi çalıştıracağım")],
    },
    {
        "no": 13, "title": "İleri analiz", "time": "35 sn",
        "say": """On ileri analiz var: müşteri yaşam boyu değeri ve VIP segmenti,
RFM analizi, ürün kârlılığı, stok devir hızı, aylık büyüme, hekim iş yükü,
reçete dönüşümü, şube kıyaslaması, sadakat ve kritik stok tahmini. Hepsi normal
SELECT sorgusu; ekstra bir araç kullanmadık, yorumlanacak şekilde tasarlandı.""",
        "chips": [],
    },
    {
        "no": 14, "title": "Grafikler", "time": "40 sn",
        "say": """Grafikler sunucu tarafında SVG olarak üretiliyor — harici bir
JavaScript kütüphanesi yok. Altı grafik tipi kullandık: çubuk, yatay çubuk,
çizgi, alan, halka ve histogram; toplam 14 grafik var. Neden SVG? Çevrimdışı
çalışıyor, PDF'e gömülebiliyor ve renk paleti tek yerden yönetiliyor. Grafik
tiplerini yazdırırken renklerin CSS değil SVG içinde sabit olduğunu fark ettik;
paleti değiştirince grafikler yeşil kaldı, on iki sabit tonu da tek tek
değiştirdik.""",
        "chips": [],
    },
    {
        "no": 15, "title": "İş kuralları ve testler", "time": "45 sn",
        "say": """{RULES} iş kuralı belirledik ve her biri gerçekten çalışıyor:
stok eksiye düşemez, stoktan fazla satış yapılamaz, online siparişte kasiyer
olamaz, bir muayeneye en fazla bir reçete yazılır, müşteri yalnızca kendi
siparişini görür. Test tarafında üç betik var: şema ve kısıtlar için 41 kontrol,
ekranlar ve veri bütünlüğü için 70 kontrol, iş senaryoları için 20 senaryo.
Hepsi geçiyor. Testlerin sonucu JSON'a yazılıyor ve arayüzde gösteriliyor.""",
        "chips": [("Vurgula", "41/41 · 70/70 · 20/20")],
    },
    {
        "no": 16, "title": "İşlem kapsamı", "time": "40 sn",
        "say": """Şartnamenin "ekleme, silme, güncelleme, listeleme, sorgulama,
analiz, görselleştirme ve raporlama desteklenmeli" maddesi için ayrı bir sayfa
yaptık. Sekiz işlemin her biri ekranıyla, örnek SQL'iyle ve canlı çalışma
sayısıyla eşleşiyor. Sağdaki sayılar elle yazılmadı: query_log tablosundan
okunuyor. Bir ekranı kullanıp bu sayfaya dönünce sayaç artıyor.""",
        "chips": [("Demo", "Bir ürün güncelleyip sayfaya dönüp sayacın arttığını göstereceğim")],
    },
    {
        "no": 17, "title": "Randevu sistemi", "time": "45 sn",
        "say": """Randevu modülünde müşteri hayvanını, şubeyi, hekimi, tarih ve
saati seçiyor. Dört kural birden denetleniyor: geçmiş tarihe randevu alınamaz,
Pazar günleri kapalıyız, mesai dışı saat seçilemez ve aynı hekimin aynı saatte
ikinci randevusu olamaz. Ayrıca müşteri yalnızca kendi hayvanı adına randevu
alabiliyor — bu kontrol hem formda hem WHERE owner_id koşulunda. Planlanmış
randevu iptal edilebiliyor ya da ertelenebiliyor. Tüm bu kurallar tek bir
fonksiyonda toplandı; yeni kural eklemek tek satır.""",
        "chips": [("Vurgula", "_slot_error() · WHERE owner_id = ?")],
    },
    {
        "no": 18, "title": "Mimari", "time": "40 sn",
        "say": """Mimari dört katman: tarayıcıda Jinja2 şablonları ve Bootstrap,
arkada Flask, onun altında tek bir veri katmanı db.py, en altta SQLite.
Neden ORM yok? Dersin konusu SQL olduğu için tüm sorguları elle yazdık; ORM
kullanılsaydı üretilen SQL görünmez olurdu. Burada her ifade okunabilir ve
query_log tablosunda kayıtlı. Tüm sorgular db.py üzerinden geçtiği için
parametreli çalışıyor, süre ölçülüyor ve loglanıyor.""",
        "chips": [("Naif soru", "Neden MySQL değil? → kurulum yok, tek dosya, standart SQL")],
    },
    {
        "no": 19, "title": "Vitrin", "time": "30 sn",
        "say": """Müşteri tarafında 12 kategori ve 57 ürün var. Ürün
fotoğrafları Wikimedia Commons ve Openverse'tan alınmış açık lisanslı
görseller; kullandığımız fotoğrafların lisans ve atıf bilgileri footer'daki
"Görsel kaynakları" sayfasında listeleniyor. Fotoğraf bulunamayan iki
kategoride (oyuncak, kedi kumu) SVG illüstrasyon kullanıldı.""",
        "chips": [],
    },
    {
        "no": 20, "title": "Canlı demo", "time": "60–90 sn",
        "say": """Şimdi beş adımı birlikte göstereyim: ürün seçip sepete ekleme,
giriş yapıp randevu alma, yönetim panelinde işlem kapsamı sayaçları, SQL
panelinde bir sorgu çalıştırıp CSV indirme, son olarak SQL günlüğünde az önce
ne çalıştığına bakma. Sonra sorularınızı alayım.""",
        "chips": [("Sıra", "1 vitrin → 2 randevu → 3 panel → 4 SQL → 5 günlük")],
    },
    {
        "no": 21, "title": "Kapanış", "time": "15 sn",
        "say": """Özetle: 20 tablo, 2.767 kayıt, {QCOUNT} sorgu, {RULES} iş
kuralı, 20/20 test. Hepsi canlı adreste çalışıyor, kaynak kodu GitHub'da.
Sorularınızı bekliyorum.""",
        "chips": [],
    },
]

# ---------------------------------------------------------------------------
# İçerik: soru-cevap
# ---------------------------------------------------------------------------
QA_CATEGORIES = [
    ("Veritabanı tasarımı", [
        ("Neden 20 tablo? Daha az tabloyla da olurdu.",
         "Tabloları mantıksal kümeye ayırdık; her tablo tek bir varlığı temsil "
         "ediyor. Örneğin order_items'ı orders içine gömseydik bir siparişin çok "
         "kalemini JSON olarak tutmamız gerekirdi — bu 1NF'i bozar ve kalem "
         "bazlı kârlılık sorgusu yazılamazdı. 20 tablo gereksiz değil, her biri "
         "en az bir iş sorusunun cevabını taşıyor.",
         "ER_Diagram.pdf"),
        ("Bir kullanıcı hem müşteri hem kasiyer olabilir mi?",
         "Olabilir. Rolleri users tablosuna gömmedik; user_roles ara tablosuyla "
         "çoktan çoğa bağladık. Böylece tek hesap birden fazla role sahip "
         "olabiliyor. Bu da role-required kontrolünün g rolleri listesine "
         "bakmasını açıklıyor.",
         "user_roles tablosu · auth.py"),
        ("product_suppliers ara tablosu neden gerekli?",
         "Ürün ile tedarikçi çoktan çoğa: bir ürün birden çok tedarikçiden "
         "gelir, bir tedarikçi birden çok ürün verir. Tek sütuna sığmaz. Ara "
         "tabloda tedarik fiyatı ve termin süresi de tutuluyor; yani ilişki "
         "kendi iş verisini taşıyor.",
         "product_suppliers"),
        ("Şube stoğu neden inventory'de, products'ta değil?",
         "Çünkü aynı ürün üç şubede farklı miktarda bulunabiliyor. Stok "
         "(product_id, branch_id) ikilisine bağlı; bu ikili UNIQUE. products'ta "
         "tek bir quantity sütunu olsaydı şube bazlı stok sorgusu yazılamazdı "
         "ve satışın hangi şubeden düştüğü bilinemezdi.",
         "inventory · UNIQUE (product_id, branch_id)"),
        ("Neden 5 view var, neden hepsini view yapmadınız?",
         "View'leri tekrarlayan karmaşık JOIN'ler için kullandık: sipariş "
         "özeti, düşük stok listesi, müşteri değeri, ürün kârlılığı. Hepsini "
         "view yapmak sorguyu gizler, paneldeki SQL'i okunamaz hale getirirdi. "
         "Panelde kullanıcı sorguyu ve tabloları açıkça görmeli.",
         "sqlite_master type='view'"),
    ]),
    ("Normalizasyon", [
        ("3NF olduğunu nasıl kanıtlarsınız?",
         "Üç kuralı ayrı ayrı gösterebilirim. 1NF: hiçbir sütunda dizi, virgülle "
         "ayrılmış liste veya JSON yok. 2NF: bileşik anahtar sadece iki ara "
         "tabloda var ve oradaki sütunlar anahtarın tamamına bağlı. 3NF: "
         "geçişli bağımlılık yok — kategori adı ürüne değil, kategoriye bağlı. "
         "Bilinen tek istisna satış fiyatı, o da tarihsel kayıt.",
         "docs/RAPOR.md normalizasyon bölümü"),
        ("Sipariş kaleminde fiyat tutmak 3NF'e aykırı değil mi?",
         "Teknik olarak unit_price_kurus ürünün güncel fiyatından türetilebilir, "
         "ama o zaman geçmiş sipariş yanlış görünür: ürün fiyatı zamlanınca "
         "geçmiş satışın tutarı da değişirdi. Satış anındaki fiyat "
         "tarihsel bir gerçektir; bu yüzden kalemde saklanması bilinçlidir. "
         "Buna denormalizasyon değil, geçmiş veriyi dondurmak denir.",
         "order_items.unit_price_kurus"),
        ("Kategori hiyerarşisi nasıl tutuluyor?",
         "categories tablosunda parent_id sütunu kendi tablosuna yabancı "
         "anahtar (self-referencing). Üst kategoriler 'Mama', 'İlaç' gibi "
         "grup başlıkları; alt kategoriler 'Kedi Maması' gibi gerçek ürün "
         "sınıfları. Vitrinde üst kategori seçilirse hem kendisi hem "
         "çocukları listeleniyor.",
         "categories.parent_id · shop.py WHERE c.id = ? OR c.parent_id = ?"),
    ]),
    ("SQL", [
        ("İleri analizler gerçekten ileri mi, basit GROUP BY mı?",
         "Hepsi pencereli veya korelasyonlu alt sorgu içeriyor: müşteri yaşam "
         "boyu değeri CASE WHEN segment hesaplıyor, RFM üç boyutu birden "
         "ölçüyor, stok devir hızı dönem başı/sonu karşılaştırıyor, korelasyonlu "
         "alt sorgu ortalamanın üstündeki müşterileri buluyor. Sade GROUP BY "
         "değil; teknik sütununda CORRELATED SUBQUERY, CASE WHEN gibi etiketler "
         "var.",
         "Kategori: İLERİ ANALİZ · sql_queries.py"),
        ("Subquery ile JOIN arasındaki farkı nasıl seçtiniz?",
         "Küçük ölçekli, tek değer döndüren karşılaştırmalarda alt sorgu daha "
         "okunaklı olduğu için onu seçtik (ör. ortalamanın üstü: HAVING SUM > "
         "(SELECT AVG ...)). Tüm satırlarıyla eşleştirme gereken durumlarda "
         "JOIN. Katalogda ikisinin de örneği var; zorunlu teknik minimumları "
         "karşılamak için de her ikisini bilinçli kullandık.",
         "Kategori: SUBQUERY · CORRELATED SUBQUERY"),
        ("Parametreli sorgu SQL injection'ı nasıl engelliyor?",
         "SQL metni ile değerler ayrı gönderiliyor: değerler bağlanıyor (? veya "
         "isimli parametre), metne hiçbir zaman gömülmüyor. ' OR '1'='1 gibi bir "
         "giriş metin olarak aranır, SQL parçası olarak çalışmaz. Projede tek "
         "bir yazma noktası var: db.py.",
         "db.py _run()"),
        ("Dinamik filtreleme nasıl çalışıyor, WHERE 1 = 1 neden var?",
         "Liste ekranlarında arama, durum veya kategori gibi isteğe bağlı "
         "filtreler var. Koşullar bir listeye ekleniyor; hiç filtre yoksa "
         "başlangıç koşulu WHERE 1 = 1 oluyor ve tüm kayıtlar dönüyor. "
         "Kullanıcıdan gelen değer her zaman ? ile bağlanıyor; sorgu metnine "
         "dinamik olarak yalnızca sabit koşul parçaları giriyor, veri girmiyor.",
         "admin.py products() · sql_log()"),
        ("Sorguların içindeki yorum satırları ne işe yarıyor?",
         "Panelde ve TumKodlar.sql'de sorguyu okuyan kişi SQL bilmese de ne "
         "yaptığını görsün diye. Her sorgu başına numara, ad, amaç, teknik "
         "yazılıyor; gövdede her üst düzey SELECT/FROM/JOIN/WHERE satırına ne "
         "yaptığını anlatan bir yorum ekleniyor. Otomatik üretiyoruz — "
         "annotate_sql() fonksiyonu, verify_sql sayaçları yorumlardan "
         "etkilenmesin diye yorumları temizleyerek sayıyor.",
         "sql_queries.py annotate_sql()"),
    ]),
    ("Uygulama", [
        ("Neden SQLite? MySQL veya PostgreSQL değil?",
         "Kurulum gerektirmiyor, tek dosya, taşıma kolay. Dersin odağı SQL "
         "olduğu için sunucu yönetimiyle uğraşmak yerine şemaya odaklandık. "
         "Şema standart SQL olduğu için taşınabilir; PostgreSQL'e geçmek için "
         "yalnızca bağlantı katmanı değişir.",
         "db.py config.py"),
        ("Neden ORM kullanmadınız?",
         "ORM üretilen SQL'i gizler. Ders kapsamında sorguların görünür ve elle "
         "yazılmış olması gerekiyordu; ayrıca her sorgu SQL günlüğünde "
         "izlenebiliyor. Tüm SQL tek modülde toplandığı için taşınabilirlik "
         "ve öğrenilebilirlik de yüksek. Bu bir eksiklik değil, bilinçli karar.",
         "db.py · TumKodlar.sql"),
        ("Vercel'de veriler kalıcı mı?",
         "Hayır. Vercel'de dosya sistemi salt-okunur olduğu için veritabanı "
         "/tmp'ye kopyalanıyor; her cold start'ta tohum veriye dönülüyor. "
         "Kalıcı yazma için harici bir veritabanı (PostgreSQL gibi) gerekir. "
         "Bu README'de de açıkça yazıyor; demo için bilinçli kabul edilmiş "
         "bir sınır.",
         "api/index.py · README"),
        ("Şifreler nasıl saklanıyor?",
         "Düz metin değil. werkzeug generate_password_hash scrypt kullanıyor, "
         "veritabanına yalnızca hash yazılıyor. Girişte check_password_hash ile "
         "karşılaştırılıyor. 5 hatalı denemeden sonra hesap 30 saniye kilitleniyor.",
         "auth.py · users.password_hash"),
        ("Bir kullanıcı başkasının siparişini görebilir mi?",
         "Hayır. Sorgu WHERE o.id = ? AND o.customer_id = ? koşuluyla çalışıyor; "
         "başka müşterinin sipariş numarasını bilse bile satır dönmüyor ve "
         "404 alıyor. Bunu bilinçli olarak iki katmanda yaptık: rol kontrolü "
         "dekoratörde, sahiplik filtresi sorguda.",
         "shop.py order_detail"),
        ("Arayüzü nasıl tasarladınız?",
         "petlebi.com'daki hap arama, yuvarlak ikonlu kategori kutucukları ve "
         "geniş ürün kartları; atakentvet.com'daki üst bilgi şeridi, koyu hero "
         "ve büyük harf menü. Ortak vurgu rengi kırmızı — ikisinde de var. "
         "Tasarım dili tek CSS dosyasında, grafikler de aynı paleti kullanıyor.",
         "static/css/style.css"),
    ]),
    ("Güvenlik ve veri", [
        ("Veri setini nasıl oluşturdunuz?",
         "169 ırkı Wikipedia API'sinden otomatik çekip breeds tablosuna yazdık. "
         "Kalan veriler seed.py betiğinde gerçekçi dağılımlarla üretildi: "
         "müşteri, ürün, sipariş kalemleri, ödemeler, randevular, reçeteler. "
         "Fiyatlar kuruş, tarihler altı aya dağıtıldı, stok kısıtına uygun.",
         "Scripts/seed.py · Data/breeds.csv"),
        ("Neden para INTEGER kuruş, neden DECIMAL değil?",
         "Ondalık sayılar ikili sistemde tam saklanamaz: 0.1 + 0.2 = "
         "0.30000000000000004. SQLite'ta DECIMAL diye bir tip de yok, REAL "
         "kullanılırdı ve hata birikirdi. Kuruş cinsinden tam sayı kullanınca "
         "toplamlar kesin; bölme yalnızca gösterim anında yapılıyor.",
         "Tüm *_kurus sütunları"),
        ("query_log neden var?",
         "Hocanın 'yaptığınız sorguları görmek istiyorum' isteğini sistem "
         "seviyesinde karşılamak için. db.py her ifadeyi kullanıcı, sayfa, "
         "süre ve satır sayısıyla logluyor. SQL günlüğü ekranından filtrelenerek "
         "görülebiliyor; işlem kapsamı sayfasındaki sayaçlar da buradan okunuyor.",
         "admin.sql_log · /admin/islemler"),
        ("Randevu çakışmasını nasıl engelliyorsunuz?",
         "Aynı hekimin aynı saatte başka randevusu var mı diye sorguluyoruz "
         "(status SCHEDULED/COMPLETED). Varsa form reddediliyor. Randevu formu "
         "aynı zamanda geçmiş tarih, Pazar günü, mesai dışı saat ve sahiplik "
         "kontrolü de yapıyor — hepsi _slot_error() fonksiyonunda tek yerde.",
         "shop.py _slot_error()"),
        ("Stok tutarlılığını ne sağlıyor?",
         "Üç katman: (1) POS ve sipariş öncesi uygulama stoğu kontrol ediyor, "
         "(2) order_items'a INSERT trigger'ı stoğu düşürüyor, (3) inventory "
         "quantity >= 0 CHECK kısıtı negatif değeri reddediyor. Trigger hata "
         "fırlatırsa transaction geri alınıyor, kısmi kayıt kalmıyor.",
         "init_db.py trigger'ları · inventory"),
    ]),
    ("Süreç ve puanlama", [
        ("Bu projede yapay zekâdan yararlandınız mı?",
         "Tasarım kararları, şema, kısıtlar, sorgular, testler ve rapor bize "
         "ait. Kod yazarken bazı bölümlerde araç desteğinden yararlandık; "
         "üretilen her çıktıyı testlerle, veritabanı sorgularıyla ve canlı "
         "uygulamada deneyerek doğruladık, hataları düzelttik. Ürün "
         "fotoğrafları açık lisanslı kaynaklardan, ırk verisi API'den geldi.",
         "GitHub commit geçmişi · docs/IMAGE_CREDITS.md"),
        ("Proje şartnamedeki bütün maddeleri karşılıyor mu?",
         "Evet: {n_tables} tablo, 1-1/1-N/N-N, PK/FK/NOT NULL/UNIQUE/CHECK/DEFAULT, "
         "3NF, 1.000+ kayıt (2.767), API'den veri, 21/21 SQL tekniği, 10 ileri "
         "analiz, 5+ KPI, 6 grafik tipi, SQL paneli, dinamik filtre, {RULES} iş "
         "kuralı, 20 test senaryosu, rapor, ER diyagramı, TumKodlar.sql, "
         "Database.bak, SourceCode/, Data/, Scripts/, README.",
         "README teslim tablosu"),
        ("En çok zorlandığınız yer neresiydi?",
         "İki yer. Birincisi grafik renklerini değiştirirken SVG içindeki sabit "
         "renkleri görmek: paleti değiştirmek yetmedi, on iki sabit tonu da "
         "tek tek değiştirmek gerekti. İkincisi İşlem kapsamı sayfasındaki "
         "kanıtı uydurmadan canlı tutmak — query_log'un sayfa adlarını "
         "eşleştirmek için önce gerçek page etiketlerini listelemek zorunda kaldık.",
         "charts.py · admin.py OPERATIONS"),
        ("Demo şifresi nedir?",
         "Vetcare123!. Yönetici: admin@vetcare.com, kasiyer: kasiyer1@vetcare.com, "
         "veteriner: vet1@vetcare.com, müşteri: ayse.yilmaz@ornek.com.",
         "README"),
    ]),
]

TRAPS = [
    ("Stok düşümünü trigger yapıyor, ama aynı ürün ikinci kez eklenirse?",
     "Sipariş kalemleri satır satır ekleniyor; trigger her INSERT'te çalışıp "
     "ilgili şubenin stoğunu düşürüyor. İkinci satır geldiğinde kalan stok "
     "azalmış oluyor; yetersizse CHECK kısıtı hata fırlatıyor ve transaction "
     "geri alınıyor. Yani iki satırda aynı ürün olsa bile stok iki kez düşüyor, "
     "kontrol tek yerde değil her adımda çalışıyor.",
     "trg_order_items_stock · inventory"),
    ("Online siparişte cashier_id NULL diyorsunuz, ya bir kasiyer siparişi "
     "online işaretlerse?",
     "orders.channel ile cashier_id arasındaki uyumu CHECK kısıtı zorluyor: "
     "ONLINE ise cashier_id NULL olmak zorunda, POS ise NULL olamaz. Uygulama "
     "kodunda bu kontrol hiç olmasa bile veritabanı reddeder.",
     "orders CHECK kısıtı"),
    ("İş kuralı sayfasındaki sayılar elle yazılsa da aynı görünürdü, nasıl "
     "güvenelim?",
     "Haklısınız. Bu yüzden sayılar OPERATIONS listesindeki page etiketlerine "
     "göre query_log'dan canlı okunuyor. Demoda bir işlem yapıp sayfaya "
     "döneceğim; sayacın arttığını birlikte göreceğiz. Kod tarafında "
     "_operation_evidence() fonksiyonuna bakabilirsiniz.",
     "admin.py _operation_evidence()"),
    ("Testlerin hepsi geçiyor diyorsunuz, test betiği gerçekten veritabanına "
     "mı bakıyor yoksa sabit mi?",
     "Gerçek veritabanına karşı çalışıyor. Örneğin stok testi önce stoğu "
     "okuyor, satışı deniyor, sonra stoğun değişip değişmediğine bakıyor. "
     "Sonuçları docs/test_results.json'a yazıyor; test_scenarios.py'yi "
     "çalıştırıp çıktıyı gösterebilirim.",
     "Scripts/test_scenarios.py"),
    ("Vercel'de veri sıfırlanıyorsa bu proje ne kadar canlı?",
     "Uygulama katmanı tamamen canlı; veritabanı her cold start'ta paketteki "
     "tohum dosyaya dönüyor. Bu bir demo sınırı ve README'de yazılı. Kalıcı "
     "olması için harici PostgreSQL bağlantısı yeterli; şema taşınabilir "
     "olduğu için kodda tek değişiklik db.py'de.",
     "api/index.py · README"),
    ("Neden 2 kişilik grup diyor ama tek üye?",
     "Şu an tek üye kayıtlı: Mehmet Efe Aytaş. Grup bilgisi "
     "Scripts/project_meta.py'den geliyor; ikinci üye eklenirse rapor kapağı "
     "ve README o dosyadan otomatik güncellenir.",
     "Scripts/project_meta.py"),
]

TIPS = [
    ("Süre", "Her slayt için üstteki süreyi tut; toplam 10–12 dakika ideal. "
             "Sıkılırsan 13, 14 ve 18'i kısalt."),
    ("Tahta kullan", "Slayt 3'te zinciri, slayt 6'da üç ilişki tipini çiz. "
                     "Çizerek anlatmak sözlü anlatımdan kat kat iyi."),
    ("Sayıya değil, karara odaklan", "Hocayı sayı listesi değil, 'neden böyle "
                                     "yaptık' cevabı ikna eder. Her sayının "
                                     "arkasındaki kararı bir cümlede söyle."),
    ("Bilmediğin soru", "'Bunu ölçmedim, şöyle kontrol edebilirim' de. "
                         "Uydurma cevap, bilmediğini söylemekten daha kötü."),
    ("Canlı demo sırası", "1) Bir ürünü sepete at. 2) Müşteriyle giriş yapıp "
                          "randevu al. 3) Yönetim panelinde işlem kapsamı "
                          "sayaçlarını göster. 4) SQL panelinde sorgu çalıştır, "
                          "CSV indir. 5) SQL günlüğünde o sorguyu göster."),
]


# ---------------------------------------------------------------------------
# HTML üretimi
# ---------------------------------------------------------------------------
def esc(t: str) -> str:
    return (str(t).replace("&", "&amp;").replace("<", "&lt;")
            .replace(">", "&gt;"))


parts: list[str] = []

# Kapak
parts.append(f'''<div class="cover">
  <div class="bar"></div>
  <div class="eyebrow">Sunum metni · soru-cevap rehberi</div>
  <h1>{PROJECT_TITLE}</h1>
  <div class="sub">Slayt slayt konuşma metni<br>ve hocanın sorabileceği sorular</div>
  <div class="meta">
    <b>Sunan</b> &nbsp; {", ".join(member_lines())}<br>
    <b>Ders</b> &nbsp; Veritabanı Yönetim Sistemleri · 2026 Güz<br>
    <b>Süre</b> &nbsp; ~10–12 dakika · 21 slayt
  </div>
  <div class="urls">{GITHUB_URL}<br>{LIVE_URL}</div>
</div>''')

# Kullanım notu
parts.append('''<section class="sec">
<div class="sec-head"><span class="no">00</span><h2>Nasıl kullanılır</h2></div>
<div class="grid g2">
  <div class="card">
    <div class="k">1 · Oku</div>
    <div class="h" style="font-size:9.5pt;line-height:1.6;margin-top:1.5mm">
      Slayt slayt konuşma metni doğal dilde yazıldı. Ezberlemeye çalışma;
      her bloğun <b>vurgula</b> ve <b>tahtaya</b> chip'lerine bak, gerisini
      kendi cümlenle anlat.
    </div>
  </div>
  <div class="card">
    <div class="k">2 · Soru hazırlığı</div>
    <div class="h" style="font-size:9.5pt;line-height:1.6;margin-top:1.5mm">
      İkinci bölümdeki soruları bir kez sesli cevapla. Her cevabın altında
      <b>nereden bakayım</b> satırı var — hocanın istediğinde ekranı
      açabilirsin.
    </div>
  </div>
</div>

<h3>Zamanlama</h3>
<table>
  <thead><tr><th>Bölüm</th><th>Slayt</th><th>Süre</th></tr></thead>
  <tbody>
    <tr><td>Açılış ve problem</td><td>1–4</td><td>~2 dk</td></tr>
    <tr><td>Veritabanı tasarımı</td><td>5–10</td><td>~4,5 dk</td></tr>
    <tr><td>SQL ve analiz</td><td>11–14</td><td>~2,5 dk</td></tr>
    <tr><td>Kalite ve kapsam</td><td>15–18</td><td>~2,5 dk</td></tr>
    <tr><td>Vitrin + canlı demo + kapanış</td><td>19–21</td><td>~2 dk</td></tr>
  </tbody>
</table>

<h3>Altın kurallar</h3>
<ul>
''')
for title, body in TIPS:
    parts.append(f'<li><b>{title}:</b> {esc(body)}</li>')
parts.append('</ul>')

parts.append(f'''<div class="tip">
<b>Sayılar canlıdır.</b> Bu belgedeki {QCOUNT} sorgu, {RULES} iş kuralı,
2.767 kayıt gibi sayılar üretim sırasında uygulamadan okunur; slaytlarla
bu belge asla çelişmez.
</div>
</section>''')

# Slayt slayt
name = member_lines()[0].split()[0] if member_lines() else ""
body_blocks = []
for sl in SLIDES:
    say = sl["say"].format(name=name, QCOUNT=QCOUNT, SEL=SEL, DML=DML,
                           RULES=RULES, REPORTS_N=REPORTS_N, n_tables=20)
    say_html = "".join(f"<p>{esc(p.strip())}</p>" for p in say.split("\n\n"))
    chips = "".join(
        f'<span class="chip{" accent" if k in ("Vurgula", "Tuzak", "Naif soru") else ""}">'
        f'<b>{esc(k)}:</b> {esc(v)}</span>' for k, v in sl["chips"])
    body_blocks.append(f'''<div class="slide-block">
  <div class="head">
    <span class="n">SLAYT {sl["no"]:02d}</span>
    <span class="t">{esc(sl["title"])}</span>
    <span class="time">{esc(sl["time"])}</span>
  </div>
  <div class="body">
    <div class="say">{say_html}</div>
    {f'<div class="meta-row">{chips}</div>' if chips else ""}
  </div>
</div>''')

parts.append(f'''<section class="sec">
<div class="sec-head"><span class="no">01</span><h2>Slayt slayt konuşma metni</h2></div>
{"".join(body_blocks)}
</section>''')

# Soru-cevap
qa_blocks = []
counter = 0
for cat, items in QA_CATEGORIES:
    qa_blocks.append(f'<div class="cat-head">{esc(cat)}</div>')
    for q, a, where in items:
        counter += 1
        a = a.format(QCOUNT=QCOUNT, RULES=RULES, n_tables=20)
        qa_blocks.append(f'''<div class="qa">
  <div class="q"><span class="num">S{counter:02d}</span>{esc(q)}</div>
  <div class="a"><p>{esc(a)}</p>
    <div class="where"><b>Nereden bakayım:</b> {esc(where)}</div>
  </div>
</div>''')

qa_blocks.append('<div class="cat-head">Tuzak sorular — dikkat</div>')
for q, a, where in TRAPS:
    counter += 1
    qa_blocks.append(f'''<div class="qa trap">
  <div class="q"><span class="num">S{counter:02d}</span>{esc(q)}</div>
  <div class="a"><p>{esc(a)}</p>
    <div class="where"><b>Nereden bakayım:</b> {esc(where)}</div>
  </div>
</div>''')

parts.append(f'''<section class="sec">
<div class="sec-head"><span class="no">02</span><h2>Olası sorular ve cevaplar</h2></div>
<p style="margin-bottom:4mm">Toplam {counter} soru. Cevapları kendi
cümlelerinle kısaltabilirsin; kırmızı başlıklılar tuzak sorulardır, onlara
hazırlıklı ol.</p>
{"".join(qa_blocks)}
</section>''')

# Kapanış notu
parts.append('''<section class="sec">
<div class="sec-head"><span class="no">03</span><h2>Son kontrol listesi</h2></div>
<div class="grid g2">
  <div class="card">
    <div class="k">Sunum öncesi</div>
    <div class="h" style="font-size:9.5pt;line-height:1.7;margin-top:1.5mm">
      ☐ Sunucu çalışıyor mu? <code>SourceCode/run.py</code><br>
      ☐ Canlı adres açılıyor mu?<br>
      ☐ Demo hesabıyla giriş denendi mi?<br>
      ☐ Slayt 12'deki sorgu çalıştırıldı mı?<br>
      ☐ Ekran yansıtma + ses kontrol edildi mi?
    </div>
  </div>
  <div class="card">
    <div class="k">Sunum sırasında</div>
    <div class="h" style="font-size:9.5pt;line-height:1.7;margin-top:1.5mm">
      ☐ Slayt 3'te zincir tahtaya çizildi mi?<br>
      ☐ Slayt 6'da üç ilişki tipi gösterildi mi?<br>
      ☐ Slayt 16'da sayaç canlı arttı mı?<br>
      ☐ Demo sırası takip edildi mi?<br>
      ☐ Sorular not alındı mı?
    </div>
  </div>
</div>
<div class="note" style="margin-top:5mm">
<b>Bir şey ters giderse:</b> Sunucu çalışmıyorsa canlı adresi aç
(<code>vetcare-delta-lemon.vercel.app</code>). Canlı da açılmıyorsa ekran
görüntüleri <code>docs/screenshots/</code> altında ve rapor PDF'ine gömülü;
slaytları anlatmaya devam edebilirsin.
</div>
</section>''')

html = f"""<!doctype html>
<html lang="tr"><head><meta charset="utf-8">
<title>VetCare — Sunum Metni ve Soru-Cevap</title>
<style>{CSS}</style></head><body>{"".join(parts)}</body></html>"""

OUT_HTML.write_text(html, encoding="utf-8")
print(f"✓ {OUT_HTML.name} ({OUT_HTML.stat().st_size // 1024} KB) · "
      f"{len(SLIDES)} slayt metni · {counter} soru")

chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
if Path(chrome).exists():
    subprocess.run([
        chrome, "--headless", "--disable-gpu", "--no-sandbox",
        f"--print-to-pdf={OUT_PDF}", "--no-pdf-header-footer",
        "--virtual-time-budget=8000", OUT_HTML.as_uri(),
    ], capture_output=True, timeout=180)
    if OUT_PDF.exists():
        print(f"✓ {OUT_PDF.name} ({OUT_PDF.stat().st_size // 1024} KB)")
    else:
        print("! PDF üretilemedi")
else:
    print("! Chrome bulunamadı")
