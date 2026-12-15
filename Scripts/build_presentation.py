"""
Sunum üreticisi — VetCare.pptx

Uygulamanın tasarım diliyle (kırmızı #e01e2b + antrasit #232327) uyumlu,
16:9 slayt destesi üretir. Ekran görüntüleri docs/screenshots/ altından
gömülür; metinler app modüllerinden (rapor, sorgu, iş kuralı sayıları)
canlı okunur ki slayttaki sayılar uygulamayla asla çelişmesin.

Kullanım:
    python Scripts/build_presentation.py
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import bootstrap_path  # noqa: E402

bootstrap_path()

from app.business_rules import BUSINESS_RULES  # noqa: E402
from app.reports import REPORTS  # noqa: E402
from app.sql_queries import QUERIES  # noqa: E402

from pptx import Presentation  # noqa: E402
from pptx.dml.color import RGBColor  # noqa: E402
from pptx.enum.shapes import MSO_SHAPE  # noqa: E402
from pptx.enum.text import MSO_ANCHOR, PP_ALIGN  # noqa: E402
from pptx.util import Emu, Inches, Pt  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
SHOTS = ROOT / "docs" / "screenshots"
OUT_DIR = ROOT / "Sunum"

# ---------------------------------------------------------------------------
# Tasarım sabitleri
# ---------------------------------------------------------------------------
ACCENT = RGBColor(0xE0, 0x1E, 0x2B)
ACCENT_DARK = RGBColor(0xB3, 0x12, 0x1D)
INK = RGBColor(0x23, 0x23, 0x27)
INK_2 = RGBColor(0x4B, 0x4B, 0x52)
MUTED = RGBColor(0x7A, 0x7A, 0x82)
SOFT = RGBColor(0xB4, 0xB4, 0xBB)
LINE = RGBColor(0xE4, 0xE4, 0xE8)
BG = RGBColor(0xFA, 0xFA, 0xFB)
WHITE = RGBColor(0xFF, 0xFF, 0xFF)
SURFACE = RGBColor(0xF2, 0xF2, 0xF4)

FONT = "Arial"  # LibreOffice/PowerPoint/Keynote üçünde de bulunur
W, H = Inches(13.333), Inches(7.5)

prs = Presentation()
prs.slide_width = W
prs.slide_height = H
BLANK = prs.slide_layouts[6]


# ---------------------------------------------------------------------------
# Yardımcılar
# ---------------------------------------------------------------------------
def slide(bg=BG):
    s = prs.slides.add_slide(BLANK)
    rect = s.shapes.add_shape(MSO_SHAPE.RECTANGLE, 0, 0, W, H)
    rect.fill.solid()
    rect.fill.fore_color.rgb = bg
    rect.line.fill.background()
    rect.shadow.inherit = False
    return s


def text(s, x, y, w, h, content, *, size=14, color=INK, bold=False,
         align=PP_ALIGN.LEFT, spacing=1.0, anchor=MSO_ANCHOR.TOP,
         font=FONT, italic=False):
    box = s.shapes.add_textbox(x, y, w, h)
    tf = box.text_frame
    tf.word_wrap = True
    tf.vertical_anchor = anchor
    tf.margin_left = tf.margin_right = tf.margin_top = tf.margin_bottom = 0
    lines = content.split("\n") if isinstance(content, str) else list(content)
    for i, line in enumerate(lines):
        p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        p.alignment = align
        p.line_spacing = spacing
        run = p.add_run()
        run.text = line
        run.font.size = Pt(size)
        run.font.bold = bold
        run.font.italic = italic
        run.font.color.rgb = color
        run.font.name = font
    return box


def bullets(s, x, y, w, h, items, *, size=13.5, color=INK_2, gap=0.62,
            bullet_color=ACCENT):
    """Madde listesi: küçük kırmızı kare + metin."""
    for i, item in enumerate(items):
        top = y + Inches(gap * i)
        dot = s.shapes.add_shape(MSO_SHAPE.RECTANGLE, x, top + Inches(0.075),
                                 Inches(0.075), Inches(0.075))
        dot.fill.solid()
        dot.fill.fore_color.rgb = bullet_color
        dot.line.fill.background()
        dot.shadow.inherit = False
        text(s, x + Inches(0.22), top, w - Inches(0.22), Inches(0.5),
             item, size=size, color=color, spacing=1.28)


def accent_bar(s, x, y, w=Inches(0.55), h=Inches(0.055)):
    bar = s.shapes.add_shape(MSO_SHAPE.RECTANGLE, x, y, w, h)
    bar.fill.solid()
    bar.fill.fore_color.rgb = ACCENT
    bar.line.fill.background()
    bar.shadow.inherit = False


def header(s, eyebrow, title, *, dark=False):
    accent_bar(s, Inches(0.85), Inches(0.62))
    text(s, Inches(0.85), Inches(0.78), Inches(11.5), Inches(0.3),
         eyebrow.upper(), size=10.5,
         color=SOFT if dark else ACCENT, bold=True)
    text(s, Inches(0.85), Inches(1.06), Inches(11.6), Inches(0.7),
         title, size=30, bold=True, color=WHITE if dark else INK)


def card(s, x, y, w, h, *, fill=WHITE, border=LINE, radius=None):
    shape = s.shapes.add_shape(
        MSO_SHAPE.ROUNDED_RECTANGLE if radius else MSO_SHAPE.RECTANGLE, x, y, w, h)
    shape.fill.solid()
    shape.fill.fore_color.rgb = fill
    shape.line.color.rgb = border
    shape.line.width = Pt(0.75)
    # pptx'te gölgeyi tamamen kapatmanın güvenilir yolu: inherit False + boş effect
    shape.shadow.inherit = False
    from pptx.oxml.ns import qn
    spPr = shape._element.spPr
    for tag in ('a:effectLst',):
        if spPr.find(qn(tag)) is None:
            spPr.append(spPr.makeelement(qn(tag), {}))
    if radius:
        shape.adjustments[0] = 0.06
    return shape


def stat(s, x, y, w, label, value, hint="", *, value_color=INK):
    card(s, x, y, w, Inches(1.16), radius=True)
    text(s, x + Inches(0.22), y + Inches(0.18), w - Inches(0.44), Inches(0.24),
         label.upper(), size=8.5, color=MUTED, bold=True)
    text(s, x + Inches(0.22), y + Inches(0.44), w - Inches(0.44), Inches(0.42),
         value, size=21, bold=True, color=value_color)
    if hint:
        text(s, x + Inches(0.22), y + Inches(0.85), w - Inches(0.44), Inches(0.22),
             hint, size=8.5, color=MUTED)


def table(s, x, y, w, headers, rows, *, col_widths=None, row_h=Inches(0.34),
          head_h=Inches(0.36), size=10.5, head_size=9.5):
    n_rows = len(rows) + 1
    shape = s.shapes.add_table(n_rows, len(headers), x, y, w,
                               head_h + row_h * len(rows))
    tbl = shape.table
    if col_widths:
        total = sum(col_widths)
        for i, cw in enumerate(col_widths):
            tbl.columns[i].width = Emu(int(w * cw / total))
    tbl.rows[0].height = head_h
    for i in range(1, n_rows):
        tbl.rows[i].height = row_h

    for c, head in enumerate(headers):
        cell = tbl.cell(0, c)
        cell.fill.solid()
        cell.fill.fore_color.rgb = INK
        cell.margin_left = cell.margin_right = Inches(0.1)
        cell.margin_top = cell.margin_bottom = Inches(0.04)
        cell.vertical_anchor = MSO_ANCHOR.MIDDLE
        p = cell.text_frame.paragraphs[0]
        run = p.add_run()
        run.text = head
        run.font.size = Pt(head_size)
        run.font.bold = True
        run.font.color.rgb = WHITE
        run.font.name = FONT

    for r, row in enumerate(rows, start=1):
        for c, value in enumerate(row):
            cell = tbl.cell(r, c)
            cell.fill.solid()
            cell.fill.fore_color.rgb = WHITE if r % 2 else SURFACE
            cell.margin_left = cell.margin_right = Inches(0.1)
            cell.margin_top = cell.margin_bottom = Inches(0.02)
            cell.vertical_anchor = MSO_ANCHOR.MIDDLE
            p = cell.text_frame.paragraphs[0]
            run = p.add_run()
            run.text = str(value)
            run.font.size = Pt(size)
            run.font.color.rgb = INK_2 if c else INK
            run.font.bold = (c == 0)
            run.font.name = FONT
    return tbl


def picture(s, name, x, y, w, *, border=True, max_h=None):
    path = SHOTS / name
    if not path.exists():
        return None
    pic = s.shapes.add_picture(str(path), x, y, width=w)
    if max_h and pic.height > max_h:
        ratio = max_h / pic.height
        pic.height = int(pic.height * ratio)
        pic.width = int(pic.width * ratio)
    if border:
        pic.line.color.rgb = LINE
        pic.line.width = Pt(1)
    return pic


def page_no(s, n):
    text(s, W - Inches(1.05), H - Inches(0.52), Inches(0.5), Inches(0.24),
         f"{n:02d}", size=9, color=SOFT, align=PP_ALIGN.RIGHT)


def footer(s, left="VetCare · Veteriner Klinik & Pet Shop"):
    text(s, Inches(0.85), H - Inches(0.52), Inches(7), Inches(0.24),
         left, size=8.5, color=SOFT)


# ---------------------------------------------------------------------------
# Veri
# ---------------------------------------------------------------------------
n_select = sum(1 for q in QUERIES if q["kind"] == "SELECT")
n_dml = sum(1 for q in QUERIES if q["kind"] == "DML")
n_rules = len(BUSINESS_RULES)
n_reports = len(REPORTS)

# ---------------------------------------------------------------------------
# 1 · Kapak
# ---------------------------------------------------------------------------
s = slide(INK)
accent_bar(s, Inches(1.0), Inches(1.55), Inches(1.5), Inches(0.07))
text(s, Inches(1.0), Inches(1.85), Inches(10), Inches(0.4),
     "VERİTABANI YÖNETİM SİSTEMLERİ · DÖNEM PROJESİ", size=11, color=SOFT, bold=True)
text(s, Inches(1.0), Inches(2.35), Inches(11), Inches(1.0),
     "VetCare", size=76, bold=True, color=WHITE)
text(s, Inches(1.0), Inches(3.55), Inches(10.5), Inches(0.9),
     "Veteriner Klinik & Pet Shop Satış ve Sipariş Yönetim Sistemi",
     size=20, color=RGBColor(0xD4, 0xD4, 0xD8), spacing=1.25)

text(s, Inches(1.0), Inches(5.1), Inches(5.5), Inches(0.3),
     "MEHMET EFE AYTAŞ", size=12, bold=True, color=WHITE)
text(s, Inches(1.0), Inches(5.4), Inches(6), Inches(0.3),
     "2026 Güz · SQLite + Python/Flask", size=10.5, color=MUTED)

text(s, Inches(1.0), Inches(6.5), Inches(10), Inches(0.3),
     "github.com/mehmetefeaytas/vetcare  ·  vetcare-delta-lemon.vercel.app",
     size=9.5, color=RGBColor(0x8A, 0x8A, 0x92))

# sağ üst köşe: soyut tabla ızgarası
for i in range(4):
    for j in range(4):
        dot = s.shapes.add_shape(MSO_SHAPE.RECTANGLE,
                                 Inches(10.55 + i * 0.42), Inches(1.9 + j * 0.42),
                                 Inches(0.22), Inches(0.22))
        dot.fill.solid()
        dot.fill.fore_color.rgb = ACCENT if (i + j) % 3 == 0 else RGBColor(0x3A, 0x3A, 0x40)
        dot.line.fill.background()
        dot.shadow.inherit = False

# ---------------------------------------------------------------------------
# 2 · Gündem
# ---------------------------------------------------------------------------
s = slide()
header(s, "Sunum akışı", "Bugün ne anlatacağız")
items = [
    ("01", "Problem ve çözüm", "İki ayrı defter yerine tek sistem"),
    ("02", "Veritabanı tasarımı", "20 tablo · 5 view · 3 trigger"),
    ("03", "SQL çalışması", f"{len(QUERIES)} sorgu · 21/21 teknik"),
    ("04", "Uygulama", "8 işlem · 4 rol · canlı panel"),
    ("05", "Kalite", f"{n_rules} iş kuralı · 20 test senaryosu"),
    ("06", "Demo ve teslim", "Canlı uygulama + GitHub"),
]
for i, (no, title, desc) in enumerate(items):
    col, row = i % 3, i // 3
    x = Inches(0.85) + col * Inches(4.05)
    y = Inches(2.1) + row * Inches(2.35)
    card(s, x, y, Inches(3.75), Inches(1.95), radius=True)
    text(s, x + Inches(0.3), y + Inches(0.3), Inches(1), Inches(0.4),
         no, size=22, bold=True, color=ACCENT)
    text(s, x + Inches(0.3), y + Inches(0.95), Inches(3.15), Inches(0.3),
         title, size=14.5, bold=True)
    text(s, x + Inches(0.3), y + Inches(1.32), Inches(3.15), Inches(0.4),
         desc, size=10.5, color=MUTED, spacing=1.2)
footer(s)
page_no(s, 2)

# ---------------------------------------------------------------------------
# 3 · Problem
# ---------------------------------------------------------------------------
s = slide()
header(s, "01 · Problem", "Klinik ve mağaza ayrı defterlerde tutuluyor")
text(s, Inches(0.85), Inches(1.85), Inches(5.6), Inches(1.0),
     "Bir hayvan kliniği ile pet shop aynı binada çalıştığında üç sorun "
     "tekrar ediyor:", size=13, color=INK_2, spacing=1.45)

bullets(s, Inches(0.85), Inches(2.75), Inches(5.6), Inches(3), [
    "Aynı müşteri hem reçeteli ilacı hem mamayı alıyor ama kayıtlar ayrı.",
    "Stok kâğıtta tutulduğu için satılan ürün ile kalan stok tutmuyor.",
    "Hangi ürünün kâr getirdiği, hangi hekimin yoğun olduğu bilinmiyor.",
    "Reçetesiz ilaç satışı denetlenemiyor.",
], size=12.5, gap=0.95)

# sağ: iki senaryo kartı
card(s, Inches(6.95), Inches(2.35), Inches(5.4), Inches(1.6), radius=True,
     fill=RGBColor(0xFD, 0xEC, 0xED), border=RGBColor(0xF5, 0xC2, 0xC6))
text(s, Inches(7.2), Inches(2.6), Inches(4.9), Inches(0.3),
     "ÖNCE", size=9, bold=True, color=ACCENT_DARK)
text(s, Inches(7.2), Inches(2.9), Inches(4.9), Inches(0.9),
     "Excel + kâğıt fiş + ayrı reçete defteri.\nAynı bilgi üç yerde, üçü de farklı.",
     size=12, color=INK_2, spacing=1.35)

card(s, Inches(6.95), Inches(4.15), Inches(5.4), Inches(1.6), radius=True,
     fill=RGBColor(0xF0, 0xF8, 0xF2), border=RGBColor(0xC9, 0xE6, 0xD2))
text(s, Inches(7.2), Inches(4.4), Inches(4.9), Inches(0.3),
     "SONRA", size=9, bold=True, color=RGBColor(0x2C, 0x7A, 0x45))
text(s, Inches(7.2), Inches(4.7), Inches(4.9), Inches(0.9),
     "Tek ilişkisel veritabanı: satış, stok, reçete ve randevu\naynı anahtarlarla bağlı.",
     size=12, color=INK_2, spacing=1.35)

text(s, Inches(6.95), Inches(6.0), Inches(5.4), Inches(0.5),
     "Çözümün özü: müşteri → hayvan → randevu → reçete → satış zinciri "
     "tek şemada.", size=10.5, color=MUTED, italic=True, spacing=1.3)
footer(s)
page_no(s, 3)

# ---------------------------------------------------------------------------
# 4 · Kapsam ve roller
# ---------------------------------------------------------------------------
s = slide()
header(s, "01 · Kapsam", "Tek sistem, dört rol")
roles = [
    ("Yönetici", "admin@vetcare.com", "Katalog, stok, sipariş, rapor, SQL paneli", "12 ekran"),
    ("Kasiyer", "kasiyer1@vetcare.com", "POS satışı, fiş, stok düşümü", "1 ekran"),
    ("Veteriner", "vet1@vetcare.com", "Randevu, muayene, reçete", "2 ekran"),
    ("Müşteri", "ayse.yilmaz@ornek.com", "Vitrin, sepet, sipariş, randevu, hayvan kaydı", "8 ekran"),
]
for i, (role, email, scope, count) in enumerate(roles):
    y = Inches(2.0) + i * Inches(1.18)
    card(s, Inches(0.85), y, Inches(11.6), Inches(1.0), radius=True)
    text(s, Inches(1.15), y + Inches(0.22), Inches(2.0), Inches(0.3),
         role, size=15, bold=True, color=ACCENT)
    text(s, Inches(1.15), y + Inches(0.56), Inches(2.4), Inches(0.3),
         email, size=9.5, color=MUTED)
    text(s, Inches(3.55), y + Inches(0.33), Inches(7.2), Inches(0.4),
         scope, size=12, color=INK_2)
    text(s, Inches(10.9), y + Inches(0.33), Inches(1.3), Inches(0.3),
         count, size=11, color=MUTED, align=PP_ALIGN.RIGHT)

text(s, Inches(0.85), Inches(6.95), Inches(11.5), Inches(0.3),
     "Demo şifresi: Vetcare123!", size=10, color=MUTED)
footer(s)
page_no(s, 4)

# ---------------------------------------------------------------------------
# 5 · Veritabanı tasarımı
# ---------------------------------------------------------------------------
s = slide()
header(s, "02 · Tasarım", "20 tablo, dört mantıksal küme")
clusters = [
    ("Kullanıcı", ["users", "roles", "user_roles", "cashiers"], "29 kişi, 4 rol"),
    ("Katalog", ["products", "categories", "suppliers", "inventory",
                 "product_suppliers", "breeds"], "57 ürün, 169 ırk"),
    ("Satış", ["orders", "order_items", "sales", "payments"], "332 sipariş"),
    ("Klinik", ["pets", "appointments", "prescriptions",
                "prescription_items", "branches"], "87 randevu, 62 reçete"),
]
for i, (name, tables, hint) in enumerate(clusters):
    col = i % 2
    row = i // 2
    x = Inches(0.85) + col * Inches(5.95)
    y = Inches(2.0) + row * Inches(2.3)
    card(s, x, y, Inches(5.65), Inches(2.0), radius=True)
    text(s, x + Inches(0.28), y + Inches(0.24), Inches(3), Inches(0.3),
         name.upper(), size=9, bold=True, color=ACCENT)
    text(s, x + Inches(0.28), y + Inches(0.56), Inches(4.6), Inches(0.3),
         ", ".join(tables), size=11, color=INK, spacing=1.35)
    text(s, x + Inches(0.28), y + Inches(1.58), Inches(4.6), Inches(0.3),
         hint, size=9.5, color=MUTED)

text(s, Inches(0.85), Inches(6.55), Inches(11.5), Inches(0.3),
     "Ayrıca: query_log (denetim), 5 view, 3 trigger, 20 indeks",
     size=10, color=MUTED, italic=True)
footer(s)
page_no(s, 5)

# ---------------------------------------------------------------------------
# 6 · İlişki tipleri
# ---------------------------------------------------------------------------
s = slide()
header(s, "02 · İlişkiler", "Üç ilişki tipi de şemada gerçekten var")

boxes = [
    ("1 — 1", "users ↔ cashiers", "Her kasiyerin tek kullanıcı hesabı var.\ncashiers.user_id UNIQUE",
     Inches(0.85)),
    ("1 — N", "orders → order_items", "Bir siparişin çok kalemi olur.\norder_items.order_id FK",
     Inches(4.75)),
    ("N — N", "products ↔ suppliers", "Bir ürün birden çok tedarikçiden gelir.\nproduct_suppliers ara tablosu",
     Inches(8.65)),
]
for label, pair, desc, x in boxes:
    card(s, x, Inches(2.15), Inches(3.7), Inches(2.5), radius=True)
    text(s, x + Inches(0.3), Inches(2.45), Inches(3.1), Inches(0.4),
         label, size=19, bold=True, color=ACCENT)
    text(s, x + Inches(0.3), Inches(2.95), Inches(3.1), Inches(0.3),
         pair, size=11.5, bold=True, color=INK)
    text(s, x + Inches(0.3), Inches(3.35), Inches(3.1), Inches(1.0),
         desc, size=10, color=MUTED, spacing=1.3)

# SERVIS KURALI
card(s, Inches(0.85), Inches(4.95), Inches(11.5), Inches(1.45), radius=True,
     fill=RGBColor(0xFD, 0xEC, 0xED), border=RGBColor(0xF5, 0xC2, 0xC6))
text(s, Inches(1.15), Inches(5.25), Inches(10.9), Inches(0.3),
     "NEDEN ARA TABLO?", size=9, bold=True, color=ACCENT_DARK)
text(s, Inches(1.15), Inches(5.58), Inches(10.9), Inches(0.8),
     "Ürün–tedarikçi ilişkisi çoktan çoğa olduğu için tek sütuna sığmaz. "
     "Ara tabloya tedarik fiyatı ve termin süresi de yazılabiliyor (71 kayıt) — "
     "yani ara tablo sadece bağlantı değil, iş verisi taşıyor.",
     size=12, color=INK_2, spacing=1.35)
footer(s)
page_no(s, 6)

# ---------------------------------------------------------------------------
# 7 · Normalizasyon
# ---------------------------------------------------------------------------
s = slide()
header(s, "02 · Normalizasyon", "Neden 3NF, somut bir örnekle")
text(s, Inches(0.85), Inches(1.8), Inches(11.4), Inches(0.4),
     "Sipariş kalemine ürün adı ve kategori adı da yazılsaydı ne olurdu?",
     size=13, color=INK_2)

table(s, Inches(0.85), Inches(2.35), Inches(5.5),
      ["order_items (kötü)"], [
          ["KTM-001 · Pro Plan · Mama · 245 TL"],
          ["KTM-001 · Pro Plan · Mama · 245 TL"],
          ["KTM-001 · Pro Plan · Yem · 245 TL"],
      ], col_widths=[1], size=10)
text(s, Inches(0.85), Inches(4.0), Inches(5.5), Inches(0.6),
     "Ürün adı ve kategori her satırda tekrar ediyor → güncelleme anomalisi. "
     "Bir kategori adı değişince 975 satır güncellenmeli.",
     size=10.5, color=ACCENT_DARK, spacing=1.35)

table(s, Inches(7.05), Inches(2.35), Inches(5.3),
      ["products", "categories"], [
          ["id, name", "id, name"],
          ["245 TL (tek yer)", "«Mama» (tek yer)"],
          ["order_items → product_id", "products → category_id"],
      ], col_widths=[1, 1], size=10)
text(s, Inches(7.05), Inches(4.0), Inches(5.3), Inches(0.6),
     "Her bilgi tek yerde. Fiyat değişirse tek satır, kategori adı değişirse "
     "tek satır güncellenir.",
     size=10.5, color=RGBColor(0x2C, 0x7A, 0x45), spacing=1.35)

for i, (t, d) in enumerate([
    ("1NF", "Her hücrede tek değer; tekrarlayan grup yok."),
    ("2NF", "Anahtarın tamamına bağlı olmayan alan yok (bileşik anahtar)."),
    ("3NF", "Geçişli bağımlılık yok: kategori adı ürüne değil kategoriye bağlı."),
]):
    y = Inches(5.05) + i * Inches(0.55)
    text(s, Inches(0.85), y, Inches(0.8), Inches(0.3), t, size=12, bold=True, color=ACCENT)
    text(s, Inches(1.75), y, Inches(10.5), Inches(0.3), d, size=11.5, color=INK_2)
footer(s)
page_no(s, 7)

# ---------------------------------------------------------------------------
# 8 · Kısıtlar
# ---------------------------------------------------------------------------
s = slide()
header(s, "02 · Bütünlük", "Kuralları uygulamaya değil veritabanına yazdık")
table(s, Inches(0.85), Inches(1.95), Inches(11.6),
      ["Kısıt", "Nerede", "Ne engelliyor", "Adet"],
      [
          ["PRIMARY KEY", "20 tablo", "Tekrarlanan kimlik", "20"],
          ["FOREIGN KEY", "27 ilişki", "Öksüz kayıt (olmayan müşteriye sipariş)", "27"],
          ["NOT NULL", "kritik sütunlar", "Boş zorunlu alan", "40+"],
          ["UNIQUE", "e-posta, SKU, çip, fatura no", "Tekrarlanan iş anahtarı", "11"],
          ["CHECK", "stok ≥ 0, tutar ≥ 0, durum listesi", "Anlamsız değer", "14"],
          ["DEFAULT", "tarih, durum, aktiflik", "Eksik alan varsayılana düşer", "12"],
          ["TRIGGER", "stok, sipariş, log", "Stok eksiye düşmesi", "3"],
      ], col_widths=[1.6, 3.1, 5.4, 0.9], size=10.5, row_h=Inches(0.38))

card(s, Inches(0.85), Inches(5.35), Inches(11.6), Inches(1.35), radius=True,
     fill=RGBColor(0xFD, 0xEC, 0xED), border=RGBColor(0xF5, 0xC2, 0xC6))
text(s, Inches(1.15), Inches(5.6), Inches(11), Inches(0.3),
     "NEDEN ÖNEMLİ?", size=9, bold=True, color=ACCENT_DARK)
text(s, Inches(1.15), Inches(5.92), Inches(11), Inches(0.6),
     "Uygulama kodu değişse, yeni bir ekran eklense veya biri doğrudan SQL "
     "yazsa da kural geçerli kalır. Arayüz kontrolü kolaydır, veritabanı "
     "kısıtı kalıcıdır.", size=12, color=INK_2, spacing=1.35)
footer(s)
page_no(s, 8)

# ---------------------------------------------------------------------------
# 9 · View / trigger / index
# ---------------------------------------------------------------------------
s = slide()
header(s, "02 · Nesneler", "View, trigger ve indeksler")
cols = [
    ("VIEW · 5", [
        "v_order_summary — sipariş + müşteri + şube",
        "v_order_totals — tutar toplamları",
        "v_low_stock — kritik stok listesi",
        "v_customer_value — müşteri harcaması",
        "v_product_profitability — kâr marjı",
    ], "Karmaşık JOIN'i tek isimde saklar; rapor ve panel aynı tanımı kullanır."),
    ("TRIGGER · 3", [
        "Sipariş kalemi eklenince stoğu düş",
        "Stok 0'ın altına inerse işlemi geri al",
        "Satış eklendiğinde denetim kaydı yaz",
    ], "Uygulama unutsa bile stok doğru kalır."),
    ("INDEX · 20", [
        "Yabancı anahtar sütunları",
        "scheduled_at (randevu tarihi)",
        "executed_at (SQL günlüğü)",
        "email, sku (arama alanları)",
    ], "Sorgu planı tarama yerine arama yapar."),
]
for i, (title, items, note) in enumerate(cols):
    x = Inches(0.85) + i * Inches(3.95)
    card(s, x, Inches(1.95), Inches(3.7), Inches(3.75), radius=True)
    text(s, x + Inches(0.28), Inches(2.2), Inches(3.1), Inches(0.3),
         title, size=10, bold=True, color=ACCENT)
    yy = Inches(2.6)
    for item in items:
        text(s, x + Inches(0.28), yy, Inches(3.15), Inches(0.5),
             "· " + item, size=10, color=INK_2, spacing=1.25)
        yy += Inches(0.62) if len(item) < 46 else Inches(0.72)
    text(s, x + Inches(0.28), Inches(4.85), Inches(3.15), Inches(0.7),
         note, size=9.5, color=MUTED, italic=True, spacing=1.25)
footer(s)
page_no(s, 9)

# ---------------------------------------------------------------------------
# 10 · Veri
# ---------------------------------------------------------------------------
s = slide()
header(s, "03 · Veri", "2.767 gerçekçi kayıt")
stat(s, Inches(0.85), Inches(1.95), Inches(2.75), "Kayıt", "2.767", "query_log hariç")
stat(s, Inches(3.78), Inches(1.95), Inches(2.75), "Sipariş", "332", "6 aylık dönem")
stat(s, Inches(6.71), Inches(1.95), Inches(2.75), "Ciro", "525.569 ₺", "toplam satış")
stat(s, Inches(9.64), Inches(1.95), Inches(2.75), "Irk", "169", "API'den çekildi")

text(s, Inches(0.85), Inches(3.45), Inches(5.6), Inches(0.3),
     "VERİ NASIL OLUŞTU", size=9, bold=True, color=ACCENT)
bullets(s, Inches(0.85), Inches(3.8), Inches(5.6), Inches(2.5), [
    "169 hayvan ırkı Wikipedia/Wikidata API'sinden otomatik çekildi.",
    "Müşteri, ürün, sipariş ve klinik verisi gerçekçi dağılımla üretildi.",
    "Fiyatlar kuruş cinsinden tam sayı — kayan nokta hatası yok.",
    "Tarihler 6 aya yayıldı; grafiklerde mevsimsel hareket görünüyor.",
], size=11, gap=0.62)

text(s, Inches(6.95), Inches(3.45), Inches(5.5), Inches(0.3),
     "NEDEN KURUŞ?", size=9, bold=True, color=ACCENT)
card(s, Inches(6.95), Inches(3.8), Inches(5.5), Inches(1.15), radius=True,
     fill=INK, border=INK)
text(s, Inches(7.2), Inches(4.02), Inches(5), Inches(0.8),
     "0.1 + 0.2 = 0.30000000000000004\nREAL ile para tutulmaz.",
     size=12, color=WHITE, spacing=1.35, font="Courier New")
text(s, Inches(6.95), Inches(5.15), Inches(5.5), Inches(0.9),
     "Tüm tutarlar INTEGER kuruş. Toplamlar tam, karşılaştırmalar güvenli.",
     size=10.5, color=MUTED, spacing=1.3)
footer(s)
page_no(s, 10)

# ---------------------------------------------------------------------------
# 11 · SQL kapsamı
# ---------------------------------------------------------------------------
s = slide()
header(s, "03 · SQL", "21 tekniğin tamamı karşılandı")
table(s, Inches(0.85), Inches(1.9), Inches(7.3),
      ["Teknik", "İstenen", "Bulunan"],
      [
          ["WHERE / ORDER BY / DISTINCT", "5 / 3 / 3", "5+ / 3+ / 3+"],
          ["LIKE / BETWEEN / IN", "5", "5+"],
          ["INNER JOIN / LEFT JOIN", "5 / 3", "5+ / 3+"],
          ["3+ tablo JOIN", "3", "3+"],
          ["GROUP BY / HAVING", "5 / 3", "5+ / 3+"],
          ["COUNT / SUM / AVG / MIN / MAX", "her biri 1", "hepsi var"],
          ["SUBQUERY / CORRELATED", "5 / 2", "5+ / 2+"],
          ["CASE WHEN / VIEW", "3 / 3", "3+ / 3"],
      ], col_widths=[3.6, 1.5, 1.5], size=10, row_h=Inches(0.36))

stat(s, Inches(8.5), Inches(1.9), Inches(1.9), "Sorgu", str(len(QUERIES)), "katalogda")
stat(s, Inches(10.55), Inches(1.9), Inches(1.9), "SELECT", str(n_select), "çalıştırılabilir")
stat(s, Inches(8.5), Inches(3.2), Inches(1.9), "DML", str(n_dml), "ekranlarda")
stat(s, Inches(10.55), Inches(3.2), Inches(1.9), "Teknik", "21/21", "tam kapsama")

card(s, Inches(8.5), Inches(4.5), Inches(3.95), Inches(1.5), radius=True,
     fill=RGBColor(0xFD, 0xEC, 0xED), border=RGBColor(0xF5, 0xC2, 0xC6))
text(s, Inches(8.78), Inches(4.72), Inches(3.4), Inches(0.3),
     "DENETLENEBİLİR", size=9, bold=True, color=ACCENT_DARK)
text(s, Inches(8.78), Inches(5.02), Inches(3.4), Inches(0.8),
     "Scripts/verify_sql.py her çalıştırmada sayar; eksik varsa hata verir.",
     size=10, color=INK_2, spacing=1.3)

text(s, Inches(0.85), Inches(5.6), Inches(7.3), Inches(0.9),
     "Her sorguda numara, ad, amaç, teknik, SQL kodu ve çalıştırma butonu var. "
     "Sorguların içinde ne yaptığını anlatan yorum satırları bulunuyor.",
     size=11, color=MUTED, spacing=1.35)
footer(s)
page_no(s, 11)

# ---------------------------------------------------------------------------
# 12 · SQL paneli (ekran görüntüsü)
# ---------------------------------------------------------------------------
s = slide()
header(s, "03 · Panel", "SQL sorgulama paneli")
picture(s, "03-sql-query-detail.png", Inches(0.85), Inches(1.95), Inches(7.6),
        max_h=Inches(4.7))
bullets(s, Inches(8.85), Inches(2.1), Inches(3.7), Inches(3), [
    "Sol menüden sorgu seçilir.",
    "SQL kodu yorumlarıyla görünür.",
    "Parametre girilip çalıştırılır.",
    "Sonuç tablosu ve kayıt sayısı.",
    "CSV olarak indirilebilir.",
], size=10.5, gap=0.72)
text(s, Inches(8.85), Inches(5.9), Inches(3.7), Inches(0.7),
     "Serbest SQL kutusu yok: kullanıcı yalnızca katalogdaki sorguları "
     "parametreyle çalıştırır.", size=9.5, color=MUTED, italic=True, spacing=1.3)
footer(s)
page_no(s, 12)

# ---------------------------------------------------------------------------
# 13 · İleri analiz
# ---------------------------------------------------------------------------
s = slide()
header(s, "04 · Analiz", "10 ileri düzey analiz")
analyses = [
    ("Müşteri yaşam boyu değeri", "CLV ve VIP/Sadık/Yeni segmenti"),
    ("RFM analizi", "Yenilik · sıklık · parasal değer"),
    ("Ürün kârlılığı", "Marj ve ciro katkısı"),
    ("Stok devir hızı", "Hangi ürün ölü stok"),
    ("Aylık büyüme", "Ay bazında ciro değişimi"),
    ("Hekim iş yükü", "Randevu ve reçete yoğunluğu"),
    ("Reçete dönüşümü", "Muayeneden satışa geçiş"),
    ("Şube kıyaslaması", "Ciro ve müşteri sayısı"),
    ("Sadakat / tekrar alım", "Kaç müşteri geri döndü"),
    ("Kritik stok tahmini", "Tükenme riski sıralaması"),
]
for i, (title, desc) in enumerate(analyses):
    col, row = i % 2, i // 2
    x = Inches(0.85) + col * Inches(5.95)
    y = Inches(1.9) + row * Inches(0.98)
    card(s, x, y, Inches(5.65), Inches(0.82), radius=True)
    text(s, x + Inches(0.25), y + Inches(0.14), Inches(5.2), Inches(0.28),
         title, size=11.5, bold=True)
    text(s, x + Inches(0.25), y + Inches(0.45), Inches(5.2), Inches(0.26),
         desc, size=9.5, color=MUTED)
footer(s)
page_no(s, 13)

# ---------------------------------------------------------------------------
# 14 · Grafikler
# ---------------------------------------------------------------------------
s = slide()
header(s, "04 · Görselleştirme", "6 grafik tipi, 14 grafik, sıfır harici kütüphane")
chart_types = [
    ("Çubuk", "bar"), ("Yatay çubuk", "hbar"), ("Çizgi", "line"),
    ("Alan", "area"), ("Halka", "donut"), ("Histogram", "histogram"),
]
for i, (name, _) in enumerate(chart_types):
    x = Inches(0.85) + i * Inches(1.98)
    card(s, x, Inches(1.95), Inches(1.78), Inches(0.8), radius=True)
    text(s, x, Inches(2.18), Inches(1.78), Inches(0.3),
         name, size=10.5, bold=True, align=PP_ALIGN.CENTER)

picture(s, "01-dashboard.png", Inches(0.85), Inches(3.0), Inches(7.6),
        max_h=Inches(3.6))
bullets(s, Inches(8.85), Inches(3.1), Inches(3.6), Inches(2.4), [
    "SVG sunucuda üretiliyor — JS/CDN yok.",
    "Çevrimdışı ve PDF'e gömülebilir.",
    "Renk paleti tek yerden yönetiliyor.",
    "Grafik her sorgu sonucuna dinamik bağlanıyor.",
], size=10.5, gap=0.72)
footer(s)
page_no(s, 14)

# ---------------------------------------------------------------------------
# 15 · İş kuralları + testler
# ---------------------------------------------------------------------------
s = slide()
header(s, "05 · Kalite", f"{n_rules} iş kuralı, 20 test senaryosu")
stat(s, Inches(0.85), Inches(1.95), Inches(2.55), "İş kuralı", str(n_rules), "canlı gösterim")
stat(s, Inches(3.6), Inches(1.95), Inches(2.55), "Test", "20/20", "başarılı")
stat(s, Inches(6.35), Inches(1.95), Inches(2.55), "Duman testi", "70/70", "ekran + veri")
stat(s, Inches(9.1), Inches(1.95), Inches(3.35), "Şema testi", "41/41", "kısıt + bütünlük")

table(s, Inches(0.85), Inches(3.4), Inches(7.4),
      ["Kural", "Nasıl uygulanıyor"],
      [
          ["Stok negatife düşemez", "CHECK + trigger"],
          ["Stoktan fazla satış yok", "trigger + ön kontrol"],
          ["Online siparişte kasiyer yok", "CHECK (channel/cashier)"],
          ["Bir muayene = bir reçete", "UNIQUE (appointment_id)"],
          ["Müşteri yalnız kendi siparişini görür", "WHERE customer_id + rol"],
          ["Geçmiş satışı olan ürün silinemez", "ON DELETE RESTRICT → pasife al"],
      ], col_widths=[3.4, 2.8], size=10, row_h=Inches(0.42))

text(s, Inches(8.65), Inches(3.4), Inches(3.8), Inches(0.3),
     "TESTLER NASIL ÇALIŞIYOR", size=9, bold=True, color=ACCENT)
bullets(s, Inches(8.65), Inches(3.8), Inches(3.8), Inches(2.4), [
    "Her senaryo: numara, amaç, işlem, beklenen sonuç.",
    "Betik gerçek veritabanına karşı çalıştırır.",
    "Sonuç JSON'a yazılıp arayüzde gösterilir.",
    "Yeni randevu kuralları da test kapsamında.",
], size=10, gap=0.65)
footer(s)
page_no(s, 15)

# ---------------------------------------------------------------------------
# 16 · İşlem kapsamı
# ---------------------------------------------------------------------------
s = slide()
header(s, "05 · Kapsam kanıtı", "Sekiz işlem, canlı sayaçla")
ops = [
    ("Ekleme", "INSERT", "Ürün, kategori, randevu, satış"),
    ("Güncelleme", "UPDATE", "Ürün, stok, durum, randevu"),
    ("Silme", "DELETE", "Ürün, kategori, hayvan, iptal"),
    ("Listeleme", "SELECT", "Tüm tablolar, arama, filtre"),
    ("Sorgulama", "SELECT", f"{len(QUERIES)} sorguluk panel"),
    ("Analiz", "SELECT", "10 ileri analiz"),
    ("Görselleştirme", "SVG", "6 grafik tipi"),
    ("Raporlama", "SELECT", f"{n_reports} rapor + CSV + PDF"),
]
for i, (name, kind, desc) in enumerate(ops):
    col, row = i % 4, i // 4
    x = Inches(0.85) + col * Inches(2.95)
    y = Inches(2.0) + row * Inches(1.75)
    card(s, x, y, Inches(2.72), Inches(1.5), radius=True)
    text(s, x + Inches(0.24), y + Inches(0.2), Inches(2.2), Inches(0.24),
         kind, size=8, bold=True, color=ACCENT)
    text(s, x + Inches(0.24), y + Inches(0.48), Inches(2.3), Inches(0.3),
         name, size=13, bold=True)
    text(s, x + Inches(0.24), y + Inches(0.85), Inches(2.3), Inches(0.5),
         desc, size=9, color=MUTED, spacing=1.25)

card(s, Inches(0.85), Inches(5.55), Inches(11.6), Inches(1.2), radius=True,
     fill=RGBColor(0xFD, 0xEC, 0xED), border=RGBColor(0xF5, 0xC2, 0xC6))
text(s, Inches(1.15), Inches(5.78), Inches(11), Inches(0.3),
     "SAYILAR ELLE YAZILMADI", size=9, bold=True, color=ACCENT_DARK)
text(s, Inches(1.15), Inches(6.08), Inches(11), Inches(0.5),
     "/admin/islemler sayfası her işlemin kaç kez çalıştığını query_log "
     "tablosundan canlı okur. Bir ekranı kullanıp sayfaya dönünce sayaç artar.",
     size=11, color=INK_2, spacing=1.3)
footer(s)
page_no(s, 16)

# ---------------------------------------------------------------------------
# 17 · Randevu sistemi
# ---------------------------------------------------------------------------
s = slide()
header(s, "05 · Yeni modül", "Randevu alma sistemi")
picture(s, "09-tests.png", Inches(8.9), Inches(2.0), Inches(3.6), max_h=Inches(3.0))

bullets(s, Inches(0.85), Inches(1.95), Inches(7.6), Inches(3), [
    "Müşteri hayvanını seçip şube, hekim, tarih ve saat belirliyor.",
    "Geçmiş tarih, Pazar günü ve mesai dışı saat reddediliyor.",
    "Aynı hekimin aynı saatte ikinci randevusu engelleniyor.",
    "Yalnızca kendi hayvanı adına randevu alınabiliyor (sahiplik kontrolü).",
    "Planlanmış randevu iptal edilebiliyor veya ertelenebiliyor.",
], size=12, gap=0.85)

table(s, Inches(0.85), Inches(5.35), Inches(7.6),
      ["Kural", "Uygulama"],
      [
          ["Mesai 09–20 / Cmt 10–18 / Pazar kapalı", "_slot_error()"],
          ["Çakışma yok", "aynı vet + saat sorgusu"],
          ["Sahiplik", "WHERE owner_id = ?"],
          ["Durum listesi", "CHECK (status IN ...)"],
      ], col_widths=[3.6, 2.4], size=9.5, row_h=Inches(0.33))
footer(s)
page_no(s, 17)

# ---------------------------------------------------------------------------
# 18 · Mimari
# ---------------------------------------------------------------------------
s = slide()
header(s, "06 · Mimari", "Katmanlar ve teknoloji seçimi")
layers = [
    ("Tarayıcı", "Bootstrap 5 · Jinja2 şablonları · SVG grafikler", SURFACE),
    ("Flask", "4 blueprint: shop · admin · staff · auth + explorer", WHITE),
    ("Veri katmanı", "db.py — tüm SQL tek noktadan, parametreli, loglu", WHITE),
    ("SQLite", "20 tablo · 5 view · 3 trigger · 20 indeks", INK),
]
for i, (name, desc, fill) in enumerate(layers):
    y = Inches(2.0) + i * Inches(1.1)
    card(s, Inches(0.85), y, Inches(7.0), Inches(0.9), radius=True, fill=fill,
         border=LINE if fill != INK else INK)
    dark = fill == INK
    text(s, Inches(1.15), y + Inches(0.16), Inches(2.2), Inches(0.3),
         name, size=13, bold=True, color=WHITE if dark else INK)
    text(s, Inches(3.3), y + Inches(0.2), Inches(4.3), Inches(0.5),
         desc, size=10, color=RGBColor(0xB4, 0xB4, 0xBB) if dark else MUTED,
         spacing=1.25)

text(s, Inches(8.35), Inches(2.0), Inches(4.1), Inches(0.3),
     "NEDEN ORM YOK?", size=9, bold=True, color=ACCENT)
text(s, Inches(8.35), Inches(2.32), Inches(4.1), Inches(2.2),
     "Dersin konusu SQL olduğu için tüm sorgular elle yazıldı. ORM "
     "kullanılsaydı üretilen SQL görünmez olurdu; burada her ifade "
     "okunabilir ve query_log tablosunda kayıtlı.",
     size=10.5, color=INK_2, spacing=1.4)

text(s, Inches(8.35), Inches(4.35), Inches(4.1), Inches(0.3),
     "NEDEN SQLITE?", size=9, bold=True, color=ACCENT)
text(s, Inches(8.35), Inches(4.67), Inches(4.1), Inches(1.6),
     "Kurulum gerektirmiyor, tek dosya. Şema standart SQL olduğu için "
     "PostgreSQL'e taşınabilir. Vercel'de dosya sistemi salt-okunur "
     "olduğundan veritabanı /tmp'ye kopyalanıyor.",
     size=10.5, color=INK_2, spacing=1.4)
footer(s)
page_no(s, 18)

# ---------------------------------------------------------------------------
# 19 · Vitrin (ekran görüntüsü)
# ---------------------------------------------------------------------------
s = slide()
header(s, "06 · Ürün", "Müşteri tarafı: vitrin ve sepet")
picture(s, "10-storefront.png", Inches(0.85), Inches(1.95), Inches(11.6),
        max_h=Inches(4.6))
text(s, Inches(0.85), Inches(6.75), Inches(11.6), Inches(0.3),
     "12 kategori · 57 ürün · ürün fotoğrafları açık lisanslı "
     "(kaynak: /gorsel-kaynaklari)", size=10, color=MUTED)
footer(s)
page_no(s, 19)

# ---------------------------------------------------------------------------
# 20 · Demo
# ---------------------------------------------------------------------------
s = slide(INK)
accent_bar(s, Inches(1.0), Inches(1.5))
text(s, Inches(1.0), Inches(1.8), Inches(11), Inches(0.4),
     "CANLI DEMO", size=11, bold=True, color=SOFT)
text(s, Inches(1.0), Inches(2.2), Inches(11), Inches(0.8),
     "Şimdi birlikte bakalım", size=38, bold=True, color=WHITE)

steps = [
    ("1", "Vitrin → ürün seç → sepete ekle"),
    ("2", "Giriş yap → randevu al → randevularım"),
    ("3", "Yönetim paneli → işlem kapsamı sayaçları"),
    ("4", "SQL paneli → bir sorgu çalıştır → CSV"),
    ("5", "SQL günlüğü → az önce ne çalıştı"),
]
for i, (no, desc) in enumerate(steps):
    y = Inches(3.35) + i * Inches(0.62)
    text(s, Inches(1.0), y, Inches(0.5), Inches(0.3), no, size=13, bold=True, color=ACCENT)
    text(s, Inches(1.55), y, Inches(9), Inches(0.3), desc, size=13,
         color=RGBColor(0xD4, 0xD4, 0xD8))

text(s, Inches(1.0), Inches(6.6), Inches(11), Inches(0.6),
     "vetcare-delta-lemon.vercel.app   ·   github.com/mehmetefeaytas/vetcare",
     size=10.5, color=RGBColor(0x8A, 0x8A, 0x92))

# ---------------------------------------------------------------------------
# 21 · Kapanış
# ---------------------------------------------------------------------------
s = slide()
accent_bar(s, Inches(1.0), Inches(2.4), Inches(1.4))
text(s, Inches(1.0), Inches(2.75), Inches(11), Inches(0.9),
     "Teşekkürler", size=46, bold=True)
text(s, Inches(1.0), Inches(3.75), Inches(10), Inches(0.6),
     "Sorularınızı bekliyorum.", size=16, color=MUTED)

for i, (label, value) in enumerate([
    ("Tablo", "20"), ("Kayıt", "2.767"), ("Sorgu", str(len(QUERIES))),
    ("İş kuralı", str(n_rules)), ("Test", "20/20"),
]):
    x = Inches(1.0) + i * Inches(2.3)
    text(s, x, Inches(5.0), Inches(2), Inches(0.28), label.upper(),
         size=8.5, bold=True, color=SOFT)
    text(s, x, Inches(5.28), Inches(2), Inches(0.4), value, size=20, bold=True)

# ---------------------------------------------------------------------------
# Kaydet
# ---------------------------------------------------------------------------
OUT_DIR.mkdir(exist_ok=True)
target = OUT_DIR / "VetCare_Sunum.pptx"
prs.save(target)
print(f"✓ {target.relative_to(ROOT)} — {len(prs.slides.__iter__.__self__._sldIdLst)} slayt, "
      f"{target.stat().st_size // 1024} KB")
