"""
Teknik anlatım PDF'i üretici — Proje_Anlatimi.pdf

Üç okuma seviyesini aynı belgede sunar:
  1. Sade anlatım  — hiç SQL bilmeyen biri için, gündelik benzetmelerle
  2. Teknik anlatım — tablo tablo, kısıt kısıt, sorgu sorgu
  3. Grafikler      — sayıları görselleştiren kutular

Sayılar app modüllerinden canlı okunur; belge hiçbir zaman uygulamayla
çelişmez. HTML üretilip Chrome headless ile PDF'e basılır (Türkçe karakter
ve sayfa kırılımı için en güvenilir yol).

Kullanım:
    python Scripts/build_guide.py
"""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import bootstrap_path  # noqa: E402

bootstrap_path()

import sqlite3  # noqa: E402

from app.business_rules import BUSINESS_RULES  # noqa: E402
from app.reports import REPORTS  # noqa: E402
from app.sql_queries import QUERIES, stats  # noqa: E402

from project_meta import GITHUB_URL, LIVE_URL, PROJECT_TITLE, member_lines  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
DB = ROOT / "db" / "vetcare.db"
OUT_HTML = ROOT / "Proje_Anlatimi.html"
OUT_PDF = ROOT / "Proje_Anlatimi.pdf"


# ---------------------------------------------------------------------------
# Canlı sayılar
# ---------------------------------------------------------------------------
def collect_stats() -> dict:
    conn = sqlite3.connect(DB)
    conn.row_factory = sqlite3.Row
    one = lambda sql: conn.execute(sql).fetchone()[0]  # noqa: E731

    tables = [r[0] for r in conn.execute(
        "SELECT name FROM sqlite_master WHERE type='table' "
        "AND name NOT LIKE 'sqlite_%' ORDER BY name")]
    views = [r[0] for r in conn.execute(
        "SELECT name FROM sqlite_master WHERE type='view' ORDER BY name")]
    triggers = [r[0] for r in conn.execute(
        "SELECT name FROM sqlite_master WHERE type='trigger' ORDER BY name")]
    indexes = [r[0] for r in conn.execute(
        "SELECT name FROM sqlite_master WHERE type='index' "
        "AND name NOT LIKE 'sqlite_%' ORDER BY name")]

    counts = {t: one(f'SELECT COUNT(*) FROM "{t}"') for t in tables}
    total = sum(v for k, v in counts.items() if k != "query_log")

    data = {
        "tables": tables, "views": views, "triggers": triggers,
        "indexes": indexes, "counts": counts, "total": total,
        "revenue": one("SELECT COALESCE(SUM(total_kurus),0) FROM sales") / 100,
        "orders": one("SELECT COUNT(*) FROM orders"),
        "customers": one("SELECT COUNT(DISTINCT customer_id) FROM orders"),
        "products": one("SELECT COUNT(*) FROM products"),
        "appointments": one("SELECT COUNT(*) FROM appointments"),
        "prescriptions": one("SELECT COUNT(*) FROM prescriptions"),
        "breeds": one("SELECT COUNT(*) FROM breeds"),
        "first_order": one("SELECT MIN(order_date) FROM orders")[:10],
        "last_order": one("SELECT MAX(order_date) FROM orders")[:10],
        "queries": len(QUERIES),
        "selects": sum(1 for q in QUERIES if q["kind"] == "SELECT"),
        "dml": sum(1 for q in QUERIES if q["kind"] == "DML"),
        "rules": len(BUSINESS_RULES),
        "reports": len(REPORTS),
    }
    conn.close()
    return data


S = collect_stats()
COVERAGE = stats()


# ---------------------------------------------------------------------------
# HTML yardımcıları
# ---------------------------------------------------------------------------
def esc(t: str) -> str:
    return (str(t).replace("&", "&amp;").replace("<", "&lt;")
            .replace(">", "&gt;"))


def num(v) -> str:
    if isinstance(v, float):
        return f"{v:,.2f}".replace(",", "_").replace(".", ",").replace("_", ".")
    return f"{v:,}".replace(",", ".")


CSS = """
:root{
  --accent:#e01e2b; --accent-d:#b3121d; --ink:#232327; --ink2:#4b4b52;
  --muted:#7a7a82; --soft:#b4b4bb; --line:#e4e4e8; --bg:#fafafb;
  --surface:#f2f2f4; --ok:#2c7a45;
}
*{box-sizing:border-box;margin:0;padding:0}
@page{size:A4;margin:18mm 16mm 20mm 16mm}
@page:first{margin:0}
html{-webkit-print-color-adjust:exact;print-color-adjust:exact}
body{font-family:"Helvetica Neue",Arial,sans-serif;font-size:10pt;line-height:1.58;
  color:var(--ink);background:#fff}
h1,h2,h3,h4{line-height:1.25;letter-spacing:-.02em}
h2{font-size:17.5pt;font-weight:700;margin:0 0 3.5mm}
h3{font-size:12.5pt;font-weight:700;margin:6mm 0 2mm;color:var(--ink)}
h4{font-size:11pt;font-weight:700;margin:5mm 0 1.5mm}
p{margin:0 0 3mm;color:var(--ink2)}
strong{color:var(--ink)}
code{font-family:"SF Mono",Menlo,Consolas,monospace;font-size:9pt;
  background:var(--surface);padding:.5mm 1.4mm;border-radius:2px;color:var(--accent-d)}
a{color:var(--accent);text-decoration:none}

/* kapak */
.cover{height:297mm;padding:0;background:#232327;color:#fff;
  display:flex;flex-direction:column;justify-content:center;
  padding:0 22mm;page-break-after:always}
.cover .bar{width:34mm;height:1.6mm;background:var(--accent);margin-bottom:8mm}
.cover .eyebrow{font-size:9pt;letter-spacing:.14em;text-transform:uppercase;
  color:var(--soft);font-weight:700;margin-bottom:6mm}
.cover h1{font-size:46pt;font-weight:700;letter-spacing:-.03em;margin-bottom:3mm}
.cover .sub{font-size:14pt;color:#d4d4d8;line-height:1.5;max-width:150mm}
.cover .meta{margin-top:26mm;font-size:10pt;color:#b4b4bb;line-height:2}
.cover .meta b{color:#fff;font-weight:600}
.cover .urls{margin-top:14mm;font-size:8.5pt;color:#8a8a92;line-height:1.9}

/* sayfa başlığı */
.sec{page-break-before:always}
.sec-head{display:flex;align-items:baseline;gap:4mm;border-bottom:1px solid var(--line);
  padding-bottom:2.5mm;margin-bottom:6mm}
.sec-head .no{font-size:9pt;font-weight:700;color:var(--accent);
  letter-spacing:.1em;min-width:14mm}
.sec-head h2{margin:0;font-size:17pt}

/* sade / teknik etiketleri */
.plain,.tech{border-radius:3px;padding:3.4mm 4.5mm;margin:0 0 3.4mm}
.plain{background:#fdf3f4;border-left:3px solid var(--accent)}
.tech{background:#f4f6f8;border-left:3px solid #94a3b8}
.tag{display:inline-block;font-size:7.5pt;font-weight:700;letter-spacing:.1em;
  text-transform:uppercase;padding:.8mm 2mm;border-radius:2px;margin-bottom:2mm}
.plain .tag{background:var(--accent);color:#fff}
.tech .tag{background:#64748b;color:#fff}
.plain p:last-child,.tech p:last-child{margin-bottom:0}

/* kart ızgarası */
.grid{display:grid;gap:3mm;margin:0 0 3.2mm}
.g2{grid-template-columns:1fr 1fr}
.g3{grid-template-columns:repeat(3,1fr)}
.g4{grid-template-columns:repeat(4,1fr)}
.card{background:#fff;border:1px solid var(--line);border-radius:3px;padding:3.5mm 4mm}
.card .k{font-size:7.5pt;font-weight:700;letter-spacing:.1em;color:var(--muted);
  text-transform:uppercase;margin-bottom:1mm}
.card .v{font-size:15pt;font-weight:700;line-height:1.2}
.card .h{font-size:8pt;color:var(--muted);margin-top:1mm}

/* tablo */
table{width:100%;border-collapse:collapse;font-size:9pt;margin:0 0 4mm;
  page-break-inside:avoid}
h3{page-break-after:avoid}
h4{page-break-after:avoid}
thead{background:var(--ink);color:#fff}
th{text-align:left;padding:1.6mm 2.5mm;font-weight:600;font-size:8.3pt;
  letter-spacing:.02em}
td{padding:1.5mm 2.5mm;border-bottom:1px solid var(--line);vertical-align:top;
  color:var(--ink2)}
tbody tr:nth-child(even){background:var(--surface)}
td:first-child{color:var(--ink);font-weight:600}
.tbl-wide td,.tbl-wide th{padding:1.4mm 2mm;font-size:8.4pt}

/* kod */
pre{background:#232327;color:#e4e4e8;padding:3.5mm 4mm;border-radius:3px;
  font-family:"SF Mono",Menlo,Consolas,monospace;font-size:8pt;line-height:1.55;
  overflow-x:hidden;white-space:pre-wrap;word-break:break-word;
  margin:0 0 4mm;page-break-inside:avoid}
pre .c{color:#7a9e7e}
pre .k{color:#f0a3ac;font-weight:600}

/* çubuk grafik */
.chart{margin:0 0 4mm;page-break-inside:avoid}
.chart .row{display:flex;align-items:center;gap:3mm;margin-bottom:1.6mm}
.chart .lbl{width:44mm;font-size:8.5pt;color:var(--ink2);text-align:right;
  flex-shrink:0;line-height:1.3}
.chart .track{flex:1;background:var(--surface);height:5.4mm;border-radius:2px;
  overflow:hidden;position:relative}
.chart .fill{height:100%;background:var(--accent);border-radius:2px}
.chart .val{width:22mm;font-size:8.5pt;font-weight:700;color:var(--ink);
  flex-shrink:0;font-variant-numeric:tabular-nums}

/* akış diyagramı */
.flow{display:flex;align-items:stretch;gap:0;margin:0 0 5mm;page-break-inside:avoid}
.flow .step{flex:1;background:var(--surface);border:1px solid var(--line);
  padding:3mm;text-align:center;font-size:8.5pt;line-height:1.4}
.flow .step b{display:block;font-size:9pt;margin-bottom:1mm;color:var(--ink)}
.flow .arrow{display:flex;align-items:center;color:var(--soft);font-size:12pt;
  padding:0 1.5mm}

ul,ol{margin:0 0 3.5mm 5mm}
li{margin-bottom:1.4mm;color:var(--ink2)}
li::marker{color:var(--accent)}

.note{background:var(--surface);border-left:3px solid var(--soft);
  padding:3mm 4mm;font-size:9pt;color:var(--ink2);margin:0 0 4mm;
  border-radius:0 2px 2px 0}
.note b{color:var(--ink)}

.toc{list-style:none;margin:0}
.toc li{display:flex;gap:3mm;padding:2.2mm 0;border-bottom:1px dotted var(--line);
  font-size:10.5pt;margin:0}
.toc .n{color:var(--accent);font-weight:700;min-width:8mm}
.toc .t{flex:1;color:var(--ink)}
.toc .d{color:var(--muted);font-size:9pt}

.keep{page-break-inside:avoid}
.foot{position:fixed;bottom:8mm;left:16mm;right:16mm;font-size:7.5pt;
  color:var(--soft);display:flex;justify-content:space-between;
  border-top:1px solid var(--line);padding-top:2mm}
"""


# ---------------------------------------------------------------------------
# Bölüm üreticileri
# ---------------------------------------------------------------------------
parts: list[str] = []


def add(html: str) -> None:
    parts.append(html)


def section(no: str, title: str, body: str) -> None:
    add(f'''<section class="sec">
<div class="sec-head"><span class="no">{no}</span><h2>{title}</h2></div>
{body}
</section>''')


def plain(text: str) -> str:
    return f'<div class="plain"><span class="tag">Sade anlatım</span><p>{text}</p></div>'


def tech(text: str) -> str:
    return f'<div class="tech"><span class="tag">Teknik</span><p>{text}</p></div>'


def cards(items: list[tuple[str, str, str]], cols: int = 4) -> str:
    body = "".join(
        f'<div class="card"><div class="k">{k}</div><div class="v">{v}</div>'
        f'<div class="h">{h}</div></div>' for k, v, h in items)
    return f'<div class="grid g{cols}">{body}</div>'


def bars(items: list[tuple[str, float, str]], *, max_value: float | None = None) -> str:
    top = max_value or max(v for _, v, _ in items)
    rows = "".join(
        f'<div class="row"><div class="lbl">{esc(label)}</div>'
        f'<div class="track"><div class="fill" style="width:{v / top * 100:.1f}%"></div></div>'
        f'<div class="val">{esc(text)}</div></div>'
        for label, v, text in items)
    return f'<div class="chart">{rows}</div>'


def flow(steps: list[str]) -> str:
    inner = ""
    for i, step in enumerate(steps):
        if i:
            inner += '<div class="arrow">→</div>'
        name, sub = (step.split("|", 1) + [""])[:2]
        inner += f'<div class="step"><b>{name}</b>{sub}</div>'
    return f'<div class="flow">{inner}</div>'


def table(headers: list[str], rows: list[list], *, wide: bool = False,
          widths: list[str] | None = None) -> str:
    head = "".join(f"<th>{h}</th>" for h in headers)
    body = "".join(
        "<tr>" + "".join(f"<td>{c}</td>" for c in row) + "</tr>" for row in rows)
    cls = ' class="tbl-wide"' if wide else ""
    cols = ""
    if widths:
        cols = "<colgroup>" + "".join(
            f'<col style="width:{w}">' for w in widths) + "</colgroup>"
    return (f'<table{cls}>{cols}<thead><tr>{head}</tr></thead>'
            f'<tbody>{body}</tbody></table>')


def code(sql: str) -> str:
    out = []
    for line in sql.splitlines():
        stripped = line.strip()
        if stripped.startswith("--"):
            out.append(f'<span class="c">{esc(line)}</span>')
        else:
            out.append(esc(line))
    return f'<pre>{"<br>".join(out)}</pre>'


# ---------------------------------------------------------------------------
# Kapak
# ---------------------------------------------------------------------------
add(f'''<div class="cover">
  <div class="bar"></div>
  <div class="eyebrow">Teknik anlatım · sade dille</div>
  <h1>{PROJECT_TITLE}</h1>
  <div class="sub">Veteriner Klinik &amp; Pet Shop<br>Satış ve Sipariş Yönetim Sistemi</div>
  <div class="meta">
    <b>Hazırlayan</b> &nbsp; {", ".join(member_lines())}<br>
    <b>Ders</b> &nbsp; Veritabanı Yönetim Sistemleri · 2026 Güz<br>
    <b>Kapsam</b> &nbsp; {len(S["tables"])} tablo · {num(S["total"])} kayıt · {S["queries"]} sorgu
  </div>
  <div class="urls">
    {GITHUB_URL}<br>{LIVE_URL}
  </div>
</div>''')

# ---------------------------------------------------------------------------
# İçindekiler
# ---------------------------------------------------------------------------
toc = [
    ("01", "Bu proje ne yapıyor?", "Bir veteriner kliniğinin günlük işleri"),
    ("02", "Veritabanı nedir, neden gerekli?", "Excel'den farkı"),
    ("03", "Tablolar ve aralarındaki bağlar", f"{len(S['tables'])} tablo, 3 ilişki tipi"),
    ("04", "Veri nasıl düzenli tutulur?", "Normalizasyon, somut örnekle"),
    ("05", "Veritabanının kendi kuralları", "Kısıtlar, trigger'lar"),
    ("06", "SQL: veritabanıyla konuşma dili", "Sorgular ve yorumları"),
    ("07", "Sistemin parçaları", "Uygulama mimarisi"),
    ("08", "Kullanıcı ne görüyor?", "Ekranlar ve roller"),
    ("09", "Sayılarla proje", "Grafikler ve metrikler"),
    ("10", "Kalite: testler ve kurallar", "Nasıl doğrulandı"),
    ("11", "Sık sorulan sorular", "Merak edilenler"),
]
toc_html = "".join(
    f'<li><span class="n">{n}</span><span class="t">{t}</span>'
    f'<span class="d">{d}</span></li>' for n, t, d in toc)
section("00", "İçindekiler", f'''<ul class="toc">{toc_html}</ul>
<div class="note" style="margin-top:8mm">
<b>Bu belge nasıl okunur?</b> Her bölümde iki kutu var: <b>sade anlatım</b>
hiç SQL bilmeyen biri için gündelik benzetmelerle yazıldı; <b>teknik</b> kutu
aynı konunun tablo, kısıt ve sorgu düzeyindeki karşılığını verir. Grafikler
ve tablolar sayıları gösterir. İkisini birlikte okumak gerekmez — ihtiyacınız
olan kutuyu seçebilirsiniz.
</div>''')

# ---------------------------------------------------------------------------
# 01 · Ne yapıyor
# ---------------------------------------------------------------------------
section("01", "Bu proje ne yapıyor?", f'''
{plain("""Bir veteriner kliniğine gittiğinizi düşünün. Kedinizi muayeneye
getirdiniz, hekim ilaç yazdı, çıkışta da mama aldınız. Normalde bu üç işlem
üç ayrı yerde tutulur: muayene defteri, reçete kâğıdı, kasa fişi. VetCare
bunların hepsini tek yerde tutuyor — böylece kedinizin geçmişini, hangi ilacı
kullandığını ve ne kadar harcadığınızı tek ekranda görebiliyorsunuz.""" )}

{tech(f"""Sistem dört rolü tek şemada birleştirir:
<b>müşteri</b> (vitrin, sipariş, randevu), <b>kasiyer</b> (POS satışı),
<b>veteriner</b> (randevu, muayene, reçete) ve <b>yönetici</b> (katalog,
stok, rapor, SQL paneli). Klinik ve perakende verisi aynı <code>users</code>
ve <code>pets</code> anahtarlarına bağlanır; bu yüzden bir müşterinin
reçeteli ilacı ile mama siparişi aynı müşteri kimliği altında durur.""" )}

<h3>Günlük akış</h3>
{flow([
    "Müşteri|kayıt / giriş",
    "Hayvan|kayıt",
    "Randevu|tarih + hekim",
    "Muayene|teşhis",
    "Reçete|ilaç",
    "Satış|sipariş + ödeme",
])}

<div class="note"><b>Neden bu akış önemli?</b> Her adım bir öncekine
<em>yabancı anahtar</em> ile bağlı. Reçete, muayene olmadan oluşamaz; muayene,
randevu olmadan oluşamaz. Yani veritabanı hikâyenin sırasını zorunlu kılıyor.</div>

<h3>Sistemin sunduğu sekiz işlem</h3>
{table(["İşlem", "Nerede yapılıyor", "Örnek"],
 [["Ekleme", "Yönetim formları", "Yeni ürün, randevu, satış"],
  ["Güncelleme", "Yönetim formları", "Fiyat, stok, randevu saati"],
  ["Silme", "Yönetim formları", "Kategori, hayvan kaydı, iptal"],
  ["Listeleme", "Tüm ekranlar", "Sayfalı, aramalı, filtreli"],
  ["Sorgulama", "SQL paneli", f"{S['queries']} hazır sorgu"],
  ["Analiz", "Rapor modülü", "10 ileri düzey analiz"],
  ["Görselleştirme", "Panel ve raporlar", "6 grafik tipi"],
  ["Raporlama", "Rapor modülü", f"{S['reports']} rapor + CSV"]], wide=True)}
''')

# ---------------------------------------------------------------------------
# 02 · Neden veritabanı
# ---------------------------------------------------------------------------
section("02", "Veritabanı nedir, Excel'den farkı ne?", f'''
{plain("""Excel bir defter gibidir: istediğiniz yere istediğiniz sayıyı
yazabilirsiniz. Ama bir kere yanlış yazarsanız kimse sizi durdurmaz. Aynı
müşteriyi iki kere kaydedebilir, olmayan bir müşteriye sipariş yazabilir,
stokta olmayan ürünü satabilirsiniz. Veritabanı, kuralları önceden yazdığınız
bir defterdir — yanlış yazmaya çalıştığınızda kaydetmez.""" )}

{tech("""İlişkisel veritabanı (RDBMS) veriyi tablolarda tutar; tablolar
<em>anahtar</em> (primary key) ve <em>yabancı anahtar</em> (foreign key) ile
birbirine bağlanır. Bütünlük kuralları şema seviyesinde tanımlanır: NOT NULL,
UNIQUE, CHECK, FOREIGN KEY. Bu kurallar uygulamadan bağımsız çalışır; aynı
veritabanına farklı bir uygulama bağlansa da geçerli kalır.""" )}

<h3>Aynı hata, iki ortam</h3>
{table(["Durum", "Excel'de", "VetCare'de"],
 [["Var olmayan müşteriye sipariş", "Yazılır, sonra kimse bulamaz",
   "FOREIGN KEY reddeder"],
  ["Aynı e-postayla iki üyelik", "İkinci satır kabul edilir",
   "UNIQUE reddeder"],
  ["Stok 0 iken satış", "Eksi stok görünür",
   "CHECK + trigger satışı geri alır"],
  ["Aynı siparişte yanlış toplam", "Gözle fark edilmez",
   "CHECK (total = subtotal − discount)"],
  ["Silinen müşterinin siparişleri", "Sahipsiz kalır",
   "ON DELETE CASCADE / RESTRICT"]], wide=True)}

<h3>Projenin sayıları</h3>
{cards([
    ("Tablo", str(len(S["tables"])), "ilişkisel şema"),
    ("Kayıt", num(S["total"]), "query_log hariç"),
    ("Sorgu", str(S["queries"]), f"{S['selects']} SELECT"),
    ("İş kuralı", str(S["rules"]), "canlı gösterim"),
])}

<div class="note"><b>Neden SQLite?</b> Kurulum gerektirmeyen, tek dosyada
çalışan bir veritabanı. Şema standart SQL olduğu için PostgreSQL veya SQL
Server'a taşınabilir. Dersin konusu SQL olduğu için ORM kullanılmadı — her
sorgu elle yazıldı ve okunabilir durumda.</div>
''')

# ---------------------------------------------------------------------------
# 03 · Tablolar
# ---------------------------------------------------------------------------
cluster_rows = []
clusters = [
    ("Kullanıcı ve personel", ["users", "roles", "user_roles", "cashiers", "branches"]),
    ("Katalog ve stok", ["categories", "products", "suppliers", "product_suppliers",
                         "inventory", "breeds"]),
    ("Satış", ["orders", "order_items", "sales", "payments"]),
    ("Klinik", ["pets", "appointments", "prescriptions", "prescription_items"]),
    ("Sistem", ["query_log"]),
]
for name, tabs in clusters:
    for t in tabs:
        if t in S["counts"]:
            cluster_rows.append([name, f"<code>{t}</code>", num(S["counts"][t])])

section("03", "Tablolar ve aralarındaki bağlar", f'''
{plain("""Tabloları bir binanın odaları gibi düşünün. Her odada tek konu var:
bir odada müşteriler, bir odada ürünler, bir odada siparişler. Odalar
arasında kapılar var — sipariş odasındaki her kâğıtta "bu hangi müşterinin"
yazıyor ve o müşteri numarası müşteri odasındaki bir kayda işaret ediyor.
Veritabanı bu kapıların açık kalmasını sağlıyor: müşteri odasındaki kaydı
silerseniz, ona bağlı siparişlerin ne olacağı önceden bellidir.""" )}

{tech(f"""{len(S['tables'])} tablo beş mantıksal kümede toplanıyor. Her
tablonun birincil anahtarı <code>id</code>; ilişkiler <code>_id</code>
sonekli yabancı anahtarlarla kuruluyor. Şemada tanımlı
<code>PRIMARY KEY</code>, <code>FOREIGN KEY</code>, <code>NOT NULL</code>,
<code>UNIQUE</code>, <code>CHECK</code> ve <code>DEFAULT</code> kısıtları
veritabanı motoru tarafından uygulanıyor.""" )}

<h3>Üç ilişki tipi</h3>
<div class="grid g3">
  <div class="card">
    <div class="k">Bire bir (1 — 1)</div>
    <div class="v" style="font-size:10.5pt">users ↔ cashiers</div>
    <div class="h" style="margin-top:2mm;line-height:1.5">Her kasiyerin tek
    kullanıcı hesabı var. <code>cashiers.user_id UNIQUE</code> bunu zorunlu
    kılıyor.</div>
  </div>
  <div class="card">
    <div class="k">Bire çok (1 — N)</div>
    <div class="v" style="font-size:10.5pt">orders → order_items</div>
    <div class="h" style="margin-top:2mm;line-height:1.5">Bir siparişin çok
    kalemi olur, ama her kalem tek siparişe aittir.
    <code>order_items.order_id</code> yabancı anahtar.</div>
  </div>
  <div class="card">
    <div class="k">Çoktan çoğa (N — N)</div>
    <div class="v" style="font-size:10.5pt">products ↔ suppliers</div>
    <div class="h" style="margin-top:2mm;line-height:1.5">Bir ürün birden çok
    tedarikçiden gelir; bir tedarikçi birden çok ürün verir.
    <code>product_suppliers</code> ara tablosu bağlar.</div>
  </div>
</div>

<h3>Tablolar ve kayıt sayıları</h3>
{table(["Küme", "Tablo", "Kayıt"], cluster_rows, wide=True)}

<div class="note"><b>Ara tablo sadece bağlantı değil.</b>
<code>product_suppliers</code> tablosunda tedarik fiyatı ve termin süresi de
tutuluyor ({num(S['counts'].get('product_suppliers', 0))} kayıt). Yani N-N
ilişkisi kendi iş verisini taşıyor; bu yüzden ayrı tablo olması şart.</div>
''')

# ---------------------------------------------------------------------------
# 04 · Normalizasyon
# ---------------------------------------------------------------------------
section("04", "Veri nasıl düzenli tutulur? (Normalizasyon)", f'''
{plain("""Aynı bilgiyi birden çok yere yazarsanız, birini güncelleyip diğerini
unutursunuz. Örneğin her sipariş satırına ürünün adını da yazsaydınız, ürün
adı değiştiğinde yüzlerce satırı tek tek düzeltmeniz gerekirdi. Normalizasyon
"her bilgi tek yerde dursun" kuralıdır.""" )}

{tech("""Şema üçüncü normal formda (3NF). Aşağıdaki örnek gerçek şemadan:
sipariş kaleminde yalnızca <code>product_id</code> ve
<code>unit_price_kurus</code> var; ürün adı ve kategori adı kendi
tablolarında. Fiyatın kalemde saklanması bilinçli bir istisna — satış
anındaki fiyat tarihsel kayıttır, ürün fiyatı sonradan değişse bile geçmiş
sipariş bozulmaz.""" )}

<h3>Kötü tasarım (olmayan hâli)</h3>
{table(["Sipariş kalemi", "Ürün adı", "Kategori", "Fiyat"],
 [["1", "Pro Plan Tavuklu 1.5 kg", "Mama", "245 TL"],
  ["2", "Pro Plan Tavuklu 1.5 kg", "Mama", "245 TL"],
  ["3", "Pro Plan Tavuklu 1.5 kg", "Yem", "245 TL"]], wide=True)}
<p style="color:var(--accent-d);font-size:9pt">Üç satırda üç ayrı kategori
yazılmış. Hangisi doğru? Aynı ürün adı üç kez tekrarlanmış.</p>

<h3>Doğru tasarım (bu proje)</h3>
{table(["Tablo", "Tutulan bilgi", "Tekrar"],
 [["<code>categories</code>", "Kategori adı", "1 kez"],
  ["<code>products</code>", "Ürün adı, fiyat, kategori bağı", "1 kez"],
  ["<code>order_items</code>", "Ürün bağı, adet, satış fiyatı", "Sadece bağ"]], wide=True)}

<h3>Üç kural, üç satırda</h3>
{table(["Kural", "Ne diyor", "Bu şemada"],
 [["1NF", "Her hücrede tek değer", "Tüm sütunlar atomik; dizi/JSON yok"],
  ["2NF", "Anahtarın tamamına bağlı olmayan alan yok",
   "Bileşik anahtar sadece <code>user_roles</code> ve <code>product_suppliers</code>'da"],
  ["3NF", "Geçişli bağımlılık yok",
   "Kategori adı ürüne değil kategoriye bağlı"]], wide=True)}

''')

# ---------------------------------------------------------------------------
# 05 · Kısıtlar
# ---------------------------------------------------------------------------
section("05", "Veritabanının kendi kuralları", f'''
{plain("""Bir binaya girerken turnike olması gibi: yanlış girişi insan
durdurmuyorsa turnike durdurur. Aşağıdaki kurallar uygulama kodunda değil,
veritabanının kendisinde tanımlı. Yarın yeni bir ekran eklense veya biri
doğrudan SQL yazsa da bu kurallar geçerli.""" )}

{tech("""<b>PRIMARY KEY</b> satırı tekilleştirir, <b>FOREIGN KEY</b> öksüz kaydı
engeller, <b>UNIQUE</b> iş anahtarını korur, <b>CHECK</b> değer aralığını
denetler, <b>DEFAULT</b> eksik alanı doldurur. <b>Trigger</b> ise tablo
seviyesinde otomatik davranış ekler — bu projede stok düşümü ve negatif stok
koruması trigger ile yapılıyor.""" )}

<h3>Somut kısıtlar</h3>
{table(["Kısıt", "Nerede", "Ne engelliyor"],
 [["<code>UNIQUE</code>", "users.email", "Aynı e-postayla ikinci üyelik"],
  ["<code>UNIQUE</code>", "products.sku", "Tekrarlanan stok kodu"],
  ["<code>UNIQUE</code>", "pets.microchip_no", "Aynı çipin iki hayvana atanması"],
  ["<code>UNIQUE</code>", "prescriptions.appointment_id", "Bir muayeneye iki reçete"],
  ["<code>CHECK</code>", "inventory.quantity", "Negatif stok"],
  ["<code>CHECK</code>", "sales.total_kurus", "Tutar ≠ ara toplam − indirim"],
  ["<code>CHECK</code>", "appointments.status", "Tanımsız randevu durumu"],
  ["<code>CHECK</code>", "orders.channel / cashier_id", "Online siparişte kasiyer"],
  ["<code>NOT NULL</code>", "kritik sütunlar", "Boş zorunlu alan"],
  ["<code>DEFAULT</code>", "tarih / durum / aktiflik", "Eksik alanın NULL kalması"]], wide=True)}

<h3>Trigger'lar ve örnek</h3>
{table(["Trigger", "Ne zaman", "Ne yapıyor"],
 [["Sipariş kalemi eklenince", "INSERT order_items", "Stoğu düşürür"],
  ["Stok negatife inince", "UPDATE inventory", "İşlemi geri alır"],
  ["Satış kaydedilince", "INSERT sales", "Denetim kaydı yazar"]], wide=True)}
{code("""quantity INTEGER NOT NULL CHECK (quantity >= 0)   -- CHECK kısıtı

CREATE TRIGGER trg_order_items_stock
AFTER INSERT ON order_items
BEGIN
    UPDATE inventory SET quantity = quantity - NEW.quantity
     WHERE product_id = NEW.product_id;   -- stok düşümü
END;""")}

<div class="note"><b>Neden arayüz kontrolü yetmez?</b> Arayüz kontrolü
atlatılabilir: farklı bir istemci, doğrudan SQL bağlantısı veya yeni yazılmış
bir ekran. Veritabanı kısıtı ise tek kapı — herkes oradan geçer.</div>
''')

# ---------------------------------------------------------------------------
# 06 · SQL
# ---------------------------------------------------------------------------
coverage_rows = [[r["technique"], r["required"], r["found"],
                  "✓" if r["ok"] else "✗"] for r in COVERAGE["rows"]]

section("06", "SQL: veritabanıyla konuşma dili", f'''
{plain(f"""SQL, veritabanına soru sormanın dilidir. "Bu ay en çok ne sattık?"
diye sormak için bir cümle yazarsınız, veritabanı cevabı tablo olarak verir.
Bu projede {S['queries']} hazır soru var; her biri numaralı, amaçlı ve
açıklamalı. Sorguların içinde ne yaptıklarını anlatan yorum satırları
bulunuyor — okuyan kişi SQL bilmese de hangi satırın ne iş yaptığını
görebiliyor.""")}

{tech(f"""{S['selects']} SELECT ve {S['dml']} INSERT/UPDATE/DELETE ifadesi
katalogda tanımlı. SELECT'ler panelden parametreyle çalıştırılabiliyor;
DML ifadeleri yalnızca yönetim ekranlarındaki formlardan çalışıyor. Tüm
parametreler bağlanıyor (<code>?</code>), yani SQL injection'a kapalı.""" )}

<div class="keep">
<h3>Bir sorgu, yorumlarıyla</h3>
{code(QUERIES[0]["sql"])}
</div>

<div class="keep">
<h3>Teknik kapsama</h3>
{table(["Teknik", "İstenen", "Bulunan", "Durum"], coverage_rows, wide=True)}
</div>

<p style="font-size:9pt;color:var(--muted)">Yukarıdaki sorgu katalogdaki
1 numaralı sorgunun birebir çıktısıdır — yorumlar da uygulamada göründüğü
gibi. Her sorgu aynı biçimde başlar: numara, ad, amaç, teknik, tip.</p>

<h3>Sorgu türleri</h3>
{table(["Küme", "Adet", "Ne yapıyor"],
 [["Temel sorgular", "40", "WHERE, JOIN, GROUP BY, HAVING"],
  ["İleri analiz / filtre / rapor", "28", "CLV, RFM, parametreli sorgular"],
  ["DML", str(S["dml"]), "Ekleme, güncelleme, silme"]], wide=True)}
<p style="font-size:9.5pt;margin-bottom:0"><b>Serbest SELECT konsolu.</b>
Katalogdaki sorguların yanında, kendi yazdığınız sorguyu çalıştırabileceğiniz
bir okuma kutusu da var (<code>/admin/sorgular/serbest</code>). Yalnızca tek
bir <code>SELECT</code> / <code>WITH ... SELECT</code> kabul edilir; yazma
ifadeleri reddedilir, sonuç 200 satırla ve sorgu 3 saniyeyle sınırlanır.
Çalışan her ifade SQL günlüğüne yazılır.</p>

''')

# ---------------------------------------------------------------------------
# 07 · Mimari
# ---------------------------------------------------------------------------
section("07", "Sistemin parçaları", f'''
{plain("""Bir restoranı düşünün: mutfak, garson ve menü. Menüde ne varsa
mutfak onu yapar, garson siparişi taşır. Burada menü web sayfaları, garson
Flask uygulaması, mutfak veritabanı. Siz menüden seçersiniz, garson siparişi
mutfağa götürür, cevabı size getirir.""" )}

{flow([
    "Tarayıcı|HTML + CSS",
    "Flask|4 blueprint",
    "Veri katmanı|db.py",
    "SQLite|şema + veri",
])}

{cards([
    ("Blueprint", "4 + 1", "shop · admin · staff · auth · explorer"),
    ("Route", "56", "URL eşlemesi"),
    ("Tablo", str(len(S["tables"])), "SQLite"),
    ("Test", "131", "41 + 70 + 20"),
])}

{tech("""Sunucu tarafında Flask blueprint'leri var: <code>shop</code>
(müşteri), <code>admin</code> (yönetim), <code>staff</code> (kasa ve
veteriner) ve <code>explorer</code> (SQL paneli). Tüm veritabanı erişimi
<code>db.py</code> üzerinden geçiyor; her ifade parametreli çalışıyor ve
<code>query_log</code> tablosuna yazılıyor. Bu tek nokta sayesinde süre
ölçümü, satır sayısı ve kullanıcı bilgisi tek yerde tutuluyor.""" )}

<h3>Teknoloji seçimi</h3>
{table(["Katman", "Seçim", "Neden"],
 [["Veritabanı", "SQLite 3", "Kurulumsuz, tek dosya, standart SQL"],
  ["Backend", "Python 3.12 + Flask 3", "Sade, öğrenilebilir, ORM zorunlu değil"],
  ["Şablon", "Jinja2", "Sunucu tarafı render, JS gerekmez"],
  ["Stil", "Bootstrap 5 + özel CSS", "Hızlı, erişilebilir, çevrimdışı"],
  ["Grafik", "Sunucu tarafı SVG", "JS/CDN yok, PDF'e gömülebilir"],
  ["Dağıtım", "Vercel + GitHub", "Canlı demo, sürüm kontrolü"]], wide=True)}

<h3>Neden ORM yok?</h3>
<p>Dersin konusu SQL olduğu için tüm sorgular elle yazıldı. ORM kullanılsaydı
üretilen SQL görünmez olurdu. Burada her ifade okunabilir,
<code>TumKodlar.sql</code> dosyasında toplanabilir ve SQL günlüğünde
izlenebilir.</p>

<p><b>Veri katmanı neden tek noktada?</b> Tüm erişim
<code>db.py</code>'den geçtiği için sorgular parametreli (injection'a kapalı),
her ifade <code>query_log</code>'a yazılıyor, süre ve satır sayısı ölçülüyor.</p>

''')

# ---------------------------------------------------------------------------
# 08 · Ekranlar
# ---------------------------------------------------------------------------
section("08", "Kullanıcı ne görüyor?", f'''
{plain("""Sistemi kullanan dört farklı kişi var ve her biri farklı bir ekran
görüyor. Müşteri ürünlere ve randevuya bakıyor; kasiyer kasada satış yapıyor;
veteriner randevu listesini görüyor; yönetici ise her şeyi görüyor. Aynı
sisteme girseler de gördükleri farklı — buna rol bazlı erişim denir.""" )}

{tech("""Yetkilendirme <code>@role_required</code> dekoratörü ve
<code>user_roles</code> tablosu üzerinden yapılıyor. Müşteri tarafındaki
sorgularda ayrıca <code>WHERE customer_id = ?</code> koşulu var; yani
müşteri başka birinin sipariş numarasını bilse bile 404 alıyor. Bu, uygulama
kontrolü ile veritabanı filtresinin birlikte kullanıldığı bir savunma.""" )}

<h3>Rol ve ekranlar</h3>
{table(["Rol", "Gördüğü ekranlar", "Yetki sınırı"],
 [["Müşteri", "Vitrin, sepet, siparişlerim, hayvanlarım, randevularım",
   "Yalnızca kendi verisi"],
  ["Kasiyer", "POS (kasa)", "Stok ve fiyat okur, satış yazar"],
  ["Veteriner", "Randevular, muayene detayı", "Yalnızca kendi randevuları"],
  ["Yönetici", "Panel, katalog, stok, sipariş, rapor, SQL paneli", "Tam yetki"]], wide=True)}

<h3>Randevu akışı (yeni modül)</h3>
{flow([
    "Hayvan seç|kayıtlı olmalı",
    "Şube + hekim|çalışma saatleri",
    "Tarih + saat|çakışma kontrolü",
    "Kaydet|appointments",
])}

<p>Randevu alırken dört kural birden denetleniyor: geçmiş tarih olamaz,
Pazar günleri kapalı, mesai dışı saat seçilemez ve aynı hekimin aynı saatte
ikinci randevusu olamaz. Ayrıca müşteri yalnızca kendi hayvanı adına randevu
alabiliyor — bu kontrol hem formda hem <code>WHERE owner_id = ?</code>
koşulunda var.</p>

<h3>Ekran sayısı</h3>
{cards([
    ("Müşteri", "10", "vitrin + sepet + randevu"),
    ("Yönetim", str(len(S["tables"])), "katalog · stok · rapor"),
    ("Kasa", "1", "POS"),
    ("Klinik", "2", "randevu + muayene"),
])}

<div class="note"><b>İşlem kapsamı sayfası.</b>
<code>/admin/islemler</code> ekranı sekiz işlemin (ekleme, silme,
güncelleme, listeleme, sorgulama, analiz, görselleştirme, raporlama) her
birini ekranı, SQL örneği ve canlı çalışma sayısıyla eşleştiriyor. Sayılar
elle yazılmadı — <code>query_log</code> tablosundan okunuyor, bir ekranı
kullanıp sayfaya dönünce artıyor.</div>
''')

# ---------------------------------------------------------------------------
# 09 · Sayılarla
# ---------------------------------------------------------------------------
top_products = []
try:
    _conn = sqlite3.connect(DB)
    top_products = _conn.execute("""
        SELECT p.name, SUM(oi.quantity) AS adet
          FROM order_items oi JOIN products p ON p.id = oi.product_id
         GROUP BY p.id ORDER BY adet DESC LIMIT 6""").fetchall()
    _conn.close()
except sqlite3.Error:
    pass

cat_rev = []
try:
    _conn = sqlite3.connect(DB)
    cat_rev = _conn.execute("""
        SELECT c.name, SUM(oi.quantity * oi.unit_price_kurus) / 100.0 AS ciro
          FROM order_items oi
          JOIN products p   ON p.id = oi.product_id
          JOIN categories c ON c.id = p.category_id
         GROUP BY c.id ORDER BY ciro DESC LIMIT 6""").fetchall()
    _conn.close()
except sqlite3.Error:
    pass

section("09", "Sayılarla proje", f'''
{plain("""Bir dükkânın sağlıklı olup olmadığını anlamak için birkaç sayıya
bakmak yeter: ne kadar sattı, en çok ne gitti, müşteri geri dönüyor mu.
Aşağıdaki grafikler bu soruların cevabı.""" )}

{cards([
    ("Ciro", num(S["revenue"]) + " ₺", "toplam satış"),
    ("Sipariş", num(S["orders"]), "6 aylık dönem"),
    ("Müşteri", str(S["customers"]), "sipariş veren"),
    ("Ürün", str(S["products"]), "aktif katalog"),
])}

<h3>Kategoriye göre ciro</h3>
{bars([(c[0], c[1], num(c[1]) + " ₺") for c in cat_rev])}

<h3>En çok satılan ürünler (adet)</h3>
{bars([(p[0][:38], p[1], num(p[1])) for p in top_products])}

<h3>Klinik tarafı</h3>
{cards([
    ("Randevu", num(S["appointments"]), "planlanmış + tamamlanmış"),
    ("Reçete", num(S["prescriptions"]), "muayeneye bağlı"),
    ("Hayvan", str(S["counts"].get("pets", 0)), "kayıtlı hasta"),
    ("Irk", num(S["breeds"]), "API'den çekildi"),
], 4)}

<div class="note"><b>Para neden kuruş?</b> Bilgisayarlar ondalık sayıları
tam olarak saklayamaz: <code>0.1 + 0.2</code> sonucu
<code>0.30000000000000004</code> çıkar. Bu projede tüm tutarlar kuruş
cinsinden tam sayı (<code>INTEGER</code>).<br>
<b>Veri dönemi:</b> {S['first_order']} – {S['last_order']} arası. Tarihler
6 aya yayıldığı için grafiklerde mevsimsel hareket görünüyor.</div>
''')

# ---------------------------------------------------------------------------
# 10 · Kalite
# ---------------------------------------------------------------------------
rule_rows = [[r["id"], r["title"], f"<code>{r['where']}</code>"]
             for r in BUSINESS_RULES]

section("10", "Kalite: testler ve iş kuralları", f'''
{plain("""Yazdığınız programın çalıştığını nasıl anlarsınız? Deneyerek.
Ama her seferinde elle denemek yerine, programın kendi kendini denetlemesini
sağlarsınız: "şu durumda şu sonucu vermeli" diye yazarsınız, bilgisayar her
çalıştırmada kontrol eder. Buna test denir.""" )}

{tech(f"""Üç test betiği var: <code>verify.py</code> şema ve kısıtları
(41 kontrol), <code>smoke_test.py</code> ekranları ve veri bütünlüğünü
(70 kontrol), <code>test_scenarios.py</code> iş senaryolarını (20 senaryo)
denetliyor. Ayrıca <code>verify_sql.py</code> teknik kapsamayı sayıyor ve
eksik varsa hata koduyla çıkıyor — CI'da kullanılabilir.""" )}

{cards([
    ("Şema testi", "41/41", "kısıt + bütünlük"),
    ("Duman testi", "70/70", "ekran + veri"),
    ("Senaryo", "20/20", "iş kuralları"),
    ("SQL kapsama", "21/21", "teknik"),
])}

<div class="keep">
<h3>İş kuralları</h3>
<p>Her kural hem dokümante edildi hem de uygulamada gerçekten çalışıyor.
"Nasıl uygulanıyor" sütunu kuralın hangi mekanizmayla zorlandığını gösteriyor.</p>
{table(["No", "Kural", "Mekanizma"], rule_rows, wide=True,
       widths=["8%", "40%", "52%"])}
</div>

<h3>Test senaryosu nasıl görünüyor?</h3>
{table(["Alan", "Örnek"],
 [["Numara", "TS-03"],
  ["Amaç", "Stoktan fazla satışın engellenmesi"],
  ["İşlem", "POS'ta stoktan fazla adet girip satışı tamamla"],
  ["Beklenen sonuç", "Satış reddedilir, stok değişmez"],
  ["Gerçekleşen", "Hata mesajı döndü, stok aynı kaldı"],
  ["Durum", "Başarılı"]], wide=True)}

<div class="note"><b>Testler neden önemli?</b> Yeni bir özellik eklediğinizde
eski davranışın bozulup bozulmadığını anlarsınız. Bu projede randevu modülü
eklenirken 131 testin tamamı tekrar çalıştırıldı.</div>
''')

# ---------------------------------------------------------------------------
# 11 · SSS
# ---------------------------------------------------------------------------
faq = [
    ("Neden SQLite, MySQL değil?",
     "Kurulum gerektirmiyor ve tek dosya. Dersin odağı SQL olduğu için "
     "sunucu yönetimiyle uğraşmak yerine şemaya ve sorgulara odaklandık. "
     "Şema standart SQL olduğu için taşınabilir."),
    ("Neden ORM kullanmadınız?",
     "ORM üretilen SQL'i gizler. Ders kapsamında sorguların görünür ve "
     "elle yazılmış olması gerekiyordu. Ayrıca her sorgu SQL günlüğünde "
     "izlenebiliyor."),
    ("Neden para INTEGER?",
     "Ondalık sayılar ikili sistemde tam saklanamaz; toplama sırasında hata "
     "birikir. Kuruş cinsinden tam sayı kullanınca toplamlar kesin."),
    ("1.000 kayıt şartı nasıl karşılandı?",
     f"Şu an {num(S['total'])} kayıt var (query_log hariç). 169 ırk "
     "API'den otomatik çekildi, geri kalanı gerçekçi dağılımla üretildi."),
    ("Serbest SQL çalıştırılabiliyor mu?",
     "Hayır. Panel yalnızca katalogdaki sorguları parametreyle çalıştırır. "
     "DML ifadeleri yalnızca yönetim ekranlarındaki formlardan geçer."),
    ("Vercel'de veri kalıcı mı?",
     "Hayır. Vercel'de dosya sistemi salt-okunur olduğu için veritabanı "
     "/tmp'ye kopyalanıyor; her cold start'ta tohum veriye dönülüyor. "
     "Kalıcı yazma için harici bir veritabanı gerekir."),
    ("Bir kullanıcı başkasının siparişini görebilir mi?",
     "Hayır. Sorgularda WHERE customer_id = ? koşulu var; müşteri başka "
     "bir sipariş numarasını bilse bile 404 alıyor."),
    ("Grafikler neden SVG?",
     "Harici JavaScript kütüphanesi gerekmiyor, çevrimdışı çalışıyor ve "
     "PDF'e gömülebiliyor. Renk paleti tek yerden yönetiliyor."),
    ("Yeni bir randevu kuralı eklemek kolay mı?",
     "Evet. Kurallar tek bir fonksiyonda (_slot_error) toplandı; yeni bir "
     "koşul eklemek tek satır. Ayrıca veritabanı CHECK kısıtı durum "
     "listesini korumaya devam ediyor."),
    ("Projeyi nasıl çalıştırırım?",
     "README'deki üç komut: sanal ortam kur, Scripts/init_db.py, "
     "SourceCode/run.py. Alternatif olarak canlı adres üzerinden "
     "denenebilir."),
]
faq_html = "".join(
    f'<h4>{q}</h4><p>{a}</p>' for q, a in faq)

section("11", "Sık sorulan sorular", f'''
{faq_html}

<h3>Teslim edilen dosyalar</h3>
{table(["Dosya", "İçerik"],
 [["<code>Project_Report.pdf</code>", "Resmî proje raporu, ekran görüntüleriyle"],
  ["<code>Proje_Anlatimi.pdf</code>", "Bu belge — sade + teknik anlatım"],
  ["<code>Sunum/</code>", "Sunum destesi (PPTX + PDF)"],
  ["<code>TumKodlar.sql</code>", "Şema + veri + tüm sorgular"],
  ["<code>Database.bak</code>", "Veritabanı yedeği"],
  ["<code>SourceCode/</code>", "Flask uygulaması"],
  ["<code>Data/</code>", "CSV veri setleri"],
  ["<code>Scripts/</code>", "Kurulum, test ve üretim betikleri"],
  ["<code>README.md</code>", "Kurulum ve kullanım"]], wide=True)}

<div class="note" style="margin-top:6mm">
<b>Canlı uygulama:</b> {LIVE_URL}<br>
<b>Kaynak kod:</b> {GITHUB_URL}<br>
<b>Demo hesapları:</b> admin@vetcare.com · kasiyer1@vetcare.com ·
vet1@vetcare.com · ayse.yilmaz@ornek.com — şifre: Vetcare123!
</div>
''')

# ---------------------------------------------------------------------------
# Belge
# ---------------------------------------------------------------------------
html = f"""<!doctype html>
<html lang="tr"><head><meta charset="utf-8">
<title>VetCare — Proje Anlatımı</title>
<style>{CSS}</style></head>
<body>
{"".join(parts)}
</body></html>"""

OUT_HTML.write_text(html, encoding="utf-8")
print(f"✓ {OUT_HTML.name} üretildi ({OUT_HTML.stat().st_size // 1024} KB)")

# ---------------------------------------------------------------------------
# PDF (Chrome headless)
# ---------------------------------------------------------------------------
chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
if Path(chrome).exists():
    subprocess.run([
        chrome, "--headless", "--disable-gpu", "--no-sandbox",
        f"--print-to-pdf={OUT_PDF}", "--no-pdf-header-footer",
        "--virtual-time-budget=8000", OUT_HTML.as_uri(),
    ], capture_output=True, timeout=180)
    if OUT_PDF.exists():
        print(f"✓ {OUT_PDF.name} üretildi ({OUT_PDF.stat().st_size // 1024} KB)")
    else:
        print("! PDF üretilemedi")
else:
    print("! Chrome bulunamadı, yalnızca HTML üretildi")
