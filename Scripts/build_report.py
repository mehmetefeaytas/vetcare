"""
Proje raporunu (Project_Report.html -> PDF) üretir.

Ödev şablonu 12. bölümde raporun içermesi gerekenleri listeliyor:
    kapak, grup üyeleri, proje adı, amaç ve kapsam · problem tanımı, ihtiyaç
    analizi, teknolojiler · sistem gereksinimleri ve iş kuralları · veri
    kaynakları · ER diyagramı, tablolar, ilişkiler, veri sözlüğü, normalizasyon ·
    SQL sorguları ve ileri düzey çözümler · web uygulaması, dashboard ve
    görselleştirme ekran görüntüleri · test senaryoları ve sonuçları ·
    görev dağılımı · GitHub bağlantısı ve kaynakça.

Rapor, canlı veritabanından okunan gerçek sayılarla üretilir.

Kullanım:
    python Scripts/build_report.py
Çıktı:
    Project_Report.html  (Chrome ile PDF'e çevrilir)
"""
from __future__ import annotations

import json
import sys
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import ROOT, DB_PATH, bootstrap_path  # noqa: E402

bootstrap_path()

from app.business_rules import BUSINESS_RULES, TEST_SCENARIOS  # noqa: E402
from app.db import connect                                      # noqa: E402
from app.sql_queries import QUERIES, stats                      # noqa: E402
import project_meta as meta                                      # noqa: E402

OUTPUT = ROOT / "Project_Report.html"
TEST_RESULTS = ROOT / "docs" / "test_results.json"


def one(conn, sql, params=()):
    row = conn.execute(sql, params).fetchone()
    return row[0] if row else None


def esc(text) -> str:
    return (str(text).replace("&", "&amp;").replace("<", "&lt;")
            .replace(">", "&gt;").replace('"', "&quot;"))


CSS = """
  @page { size: A4; margin: 18mm 16mm; }
  @page :first { margin: 0; }
  * { box-sizing: border-box; }
  body {
    margin: 0; color: #1f2937; font-size: 10.5pt; line-height: 1.6;
    font-family: "Inter", -apple-system, "Helvetica Neue", Arial, sans-serif;
    -webkit-font-smoothing: antialiased;
  }
  h1, h2, h3 { letter-spacing: -.02em; color: #0f172a; }
  h2 {
    font-size: 15pt; margin: 0 0 12pt; padding-bottom: 7pt;
    border-bottom: 2px solid #0f766e; display: flex; align-items: center; gap: 8pt;
  }
  h2 .num {
    display: inline-grid; place-items: center; width: 22pt; height: 22pt;
    background: #0f766e; color: #fff; border-radius: 6pt; font-size: 11pt;
    font-weight: 700; flex-shrink: 0;
  }
  h3 { font-size: 11.5pt; margin: 18pt 0 7pt; color: #0f766e; }
  p { margin: 0 0 9pt; text-align: justify; }
  ul, ol { margin: 0 0 10pt; padding-left: 16pt; }
  li { margin-bottom: 3pt; text-align: justify; }
  code {
    background: #f1f5f9; padding: 1pt 4pt; border-radius: 3pt;
    font-family: ui-monospace, Menlo, monospace; font-size: 8.8pt; color: #0f766e;
  }
  strong { color: #0f172a; }
  section { margin-bottom: 20pt; }
  section + section { page-break-before: always; }

  .cover { page-break-after: always; min-height: 100vh; position: relative; }
  .cover-band {
    height: 42vh;
    background: linear-gradient(135deg, #0f766e 0%, #115e59 60%, #134e4a 100%);
    position: relative;
  }
  .cover-band::after {
    content: ""; position: absolute; inset: 0;
    background: radial-gradient(600px 240px at 12% -20%, rgba(45,212,191,.45), transparent 70%);
  }
  .cover-body { padding: 26pt 26pt 0; margin-top: -70pt; position: relative; }
  .cover-eyebrow {
    display: inline-block; background: #fff; color: #0f766e; font-size: 8.5pt;
    font-weight: 700; letter-spacing: .08em; text-transform: uppercase;
    padding: 4pt 9pt; border-radius: 99pt; margin-bottom: 14pt;
    box-shadow: 0 2pt 6pt rgba(0,0,0,.08);
  }
  .cover h1 {
    font-size: 44pt; margin: 0 0 4pt; font-weight: 800; letter-spacing: -.045em;
    color: #0f172a; line-height: 1;
  }
  .cover h2 {
    font-size: 17pt; font-weight: 600; color: #374151; border: 0; padding: 0;
    margin: 0 0 18pt; line-height: 1.35; display: block;
  }
  .cover-lead { font-size: 11pt; color: #6b7280; max-width: 120mm; margin-bottom: 22pt; }
  .cover-meta { display: grid; grid-template-columns: 1fr 1fr; gap: 8pt 20pt; margin: 0 0 22pt; }
  .cover-meta div { display: flex; gap: 8pt; align-items: baseline; }
  .cover-meta dt {
    font-size: 8.5pt; font-weight: 600; color: #9ca3af; min-width: 22mm;
    text-transform: uppercase; letter-spacing: .04em;
  }
  .cover-meta dd { margin: 0; font-size: 10pt; color: #374151; }
  .cover-stats { display: flex; border-top: 1px solid #e5e7eb; padding-top: 16pt; }
  .cover-stats > div {
    flex: 1; text-align: center; border-right: 1px solid #eef0f2;
    display: flex; flex-direction: column; gap: 2pt;
  }
  .cover-stats > div:last-child { border-right: 0; }
  .cover-stats span { font-size: 20pt; font-weight: 700; color: #0f766e; letter-spacing: -.03em; }
  .cover-stats small { font-size: 8pt; color: #9ca3af; text-transform: uppercase; letter-spacing: .06em; }

  table.data { width: 100%; border-collapse: collapse; margin: 0 0 12pt; font-size: 9pt; }
  table.data thead th {
    background: #f8fafc; color: #6b7280; font-size: 7.8pt; text-transform: uppercase;
    letter-spacing: .05em; font-weight: 700; text-align: left;
    padding: 5pt 7pt; border-bottom: 1px solid #e2e8f0;
  }
  table.data td { padding: 5pt 7pt; border-bottom: 1px solid #f1f5f9; vertical-align: top; }
  table.data tbody tr:nth-child(even) { background: #fcfdfd; }
  table.data .right { text-align: right; font-variant-numeric: tabular-nums; }
  table.data .center { text-align: center; }
  table.data .mono { font-family: ui-monospace, Menlo, monospace; font-size: 8.2pt; }
  table.data .nowrap { white-space: nowrap; }
  table.data .muted { color: #9ca3af; font-size: 8.2pt; }
  table.compact td { padding: 3.5pt 7pt; }
  table.two-col tbody { display: grid; grid-template-columns: 1fr 1fr; gap: 0 16pt; }
  table.test { font-size: 8pt; }
  table.test td { padding: 3.5pt 5pt; }

  pre.sql {
    background: #0c1626; color: #cfdcec; border-radius: 6pt;
    padding: 10pt 12pt; font-size: 8.2pt; line-height: 1.55;
    font-family: ui-monospace, Menlo, monospace; overflow-x: auto;
    white-space: pre; margin: 0 0 12pt;
  }
  .callout {
    background: #f0fdfa; border-left: 3pt solid #0f766e; border-radius: 0 6pt 6pt 0;
    padding: 9pt 12pt; font-size: 9.5pt; margin: 0 0 12pt; color: #115e59;
  }
  .callout strong { color: #0f766e; }
  ol.refs { font-size: 9pt; color: #4b5563; }
  ol.refs li { margin-bottom: 5pt; }
  .muted { color: #9ca3af; font-size: 8.5pt; }
  figure {
    margin: 0 0 12pt; page-break-inside: avoid;
  }
  figure img {
    display: block; width: 100%; height: auto;
    border: 1px solid #e2e8f0; border-radius: 6pt;
    box-shadow: 0 1pt 4pt rgba(16,24,40,.06);
  }
  figcaption {
    font-size: 8.5pt; color: #6b7280; margin-top: 4pt; text-align: center;
  }
  .img-missing {
    padding: 20pt; text-align: center; color: #9ca3af; font-size: 9pt;
    border: 1px dashed #e2e8f0; border-radius: 6pt;
  }
  .screen-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 10pt; }
"""



def _img_tag(filename: str, caption: str, width: str = "100%") -> str:
    """docs/screenshots altındaki PNG'yi base64 data-URI olarak gömer.

    Rapor tek dosya (PDF) kalsın diye görseller base64 olarak çevrilir;
    harici dosya bağımlılığı olmaz.
    """
    import base64 as _b64
    path = ROOT / "docs" / "screenshots" / filename
    if not path.exists():
        return (f'<figure><div class="img-missing">Ekran görüntüsü '
                f'bulunamadı: {filename}</div></figure>')
    data = _b64.b64encode(path.read_bytes()).decode("ascii")
    return (f'<figure><img src="data:image/png;base64,{data}" '
            f'style="width:{width}" alt="{esc(caption)}">'
            f'<figcaption>{esc(caption)}</figcaption></figure>')


def build() -> None:
    if not DB_PATH.exists():
        sys.exit(f"Veritabanı yok: {DB_PATH}")

    conn = connect(DB_PATH)
    now = datetime.now()

    table_counts = {}
    for row in conn.execute(
            "SELECT name FROM sqlite_master WHERE type='table' "
            "AND name NOT LIKE 'sqlite_%' ORDER BY name"):
        table_counts[row[0]] = one(conn, f'SELECT COUNT(*) FROM "{row[0]}"')
    total_rows = sum(table_counts.values())

    views = [r[0] for r in conn.execute(
        "SELECT name FROM sqlite_master WHERE type='view' ORDER BY name")]
    triggers = [r[0] for r in conn.execute(
        "SELECT name FROM sqlite_master WHERE type='trigger' ORDER BY name")]
    indexes = one(conn, "SELECT COUNT(*) FROM sqlite_master WHERE type='index' "
                        "AND name NOT LIKE 'sqlite_%'")
    coverage = stats()
    select_count = len([x for x in QUERIES if x["runnable"]])
    dml_count = len([x for x in QUERIES if not x["runnable"]])

    test_summary = {"total": len(TEST_SCENARIOS), "passed": 0, "failed": 0}
    test_rows = []
    if TEST_RESULTS.exists():
        data = json.loads(TEST_RESULTS.read_text(encoding="utf-8"))
        test_summary = {"total": data["total"], "passed": data["passed"],
                        "failed": data["failed"]}
        by_no = {r["no"]: r for r in data["results"]}
        for scenario in TEST_SCENARIOS:
            actual = by_no.get(scenario["no"])
            test_rows.append({
                **scenario,
                "actual": actual["actual"] if actual else "çalıştırılmadı",
                "ok": actual["ok"] if actual else False,
            })

    sections: list[str] = []

    # ------------------------------------------------------------------ kapak
    members_html = "<br>".join(esc(line) for line in meta.member_lines())
    sections.append(f"""
<section class="cover">
  <div class="cover-band"></div>
  <div class="cover-body">
    <div class="cover-eyebrow">{meta.COURSE} · Dönem Projesi</div>
    <h1>{meta.PROJECT_TITLE}</h1>
    <h2>{meta.PROJECT_SUBTITLE}</h2>
    <p class="cover-lead">
      İlişkisel veritabanı tasarımı, {select_count + dml_count} SQL sorgusu,
      çok katmanlı web uygulaması ve canlı SQL sorgulama paneli içeren uçtan uca
      bir sistem.
    </p>
    <dl class="cover-meta">
      <div style="grid-column: span 2">
        <dt>Grup üyeleri</dt>
        <dd>{members_html}</dd>
      </div>
      <div><dt>Ders</dt><dd>{meta.COURSE} · {meta.TERM}</dd></div>
      <div><dt>Tarih</dt><dd>{now:%d.%m.%Y}</dd></div>
      <div><dt>DBMS</dt><dd>SQLite 3 (standart SQL)</dd></div>
      <div><dt>Backend</dt><dd>Python 3.12 + Flask 3</dd></div>
      <div style="grid-column: span 2"><dt>GitHub</dt>
        <dd class="mono" style="font-size:9pt">{meta.GITHUB_URL}</dd></div>
      <div style="grid-column: span 2"><dt>Canlı uygulama</dt>
        <dd class="mono" style="font-size:9pt">{getattr(meta, "LIVE_URL", "—")}</dd></div>
    </dl>
    <div class="cover-stats">
      <div><span>{len(table_counts)}</span><small>tablo</small></div>
      <div><span>{len(views)}</span><small>view</small></div>
      <div><span>{len(triggers)}</span><small>trigger</small></div>
      <div><span>{select_count + dml_count}</span><small>SQL sorgusu</small></div>
      <div><span>{total_rows:,}</span><small>kayıt</small></div>
    </div>
  </div>
</section>
""".replace(",", "."))

    # ------------------------------------------------- 1. amaç ve kapsam
    sections.append(f"""
<section>
  <h2><span class="num">1</span> Projenin amacı ve kapsamı</h2>
  <p>
    Bu proje, gerçek bir iş ihtiyacına yönelik ilişkisel veritabanı tasarımını ve
    bu veritabanıyla entegre çalışan web uygulamasını uçtan uca kurmayı amaçlar.
    Konu olarak veteriner klinik ile pet shop satış sürecinin kesişimi seçildi:
    tek bir sistemde hem <strong>perakende satış</strong> (ürün, stok, sipariş,
    ödeme) hem de <strong>klinik</strong> (hayvan kaydı, muayene, reçete)
    süreçleri yönetilir.
  </p>
  <p>
    Bu seçim rastgele değil. İki süreç aynı <code>products</code>,
    <code>users</code> ve <code>branches</code> tablolarını paylaşır: muayenede
    reçeteye yazılan bir ilaç aynı zamanda satılan bir üründür, aynı şube
    stoğundan düşer ve aynı satış raporunda görünür. Böylece model, birbirinden
    kopuk iki modül değil tek ve tutarlı bir şema olur.
  </p>
  <div class="callout">
    <strong>Kapsam dışı:</strong> gerçek ödeme sağlayıcısı entegrasyonu, kargo
    firması takibi, e-posta/SMS bildirimi. Bunlar raporun sonuç bölümünde
    geliştirme önerisi olarak belirtilmiştir.
  </div>
  <h3>Öne çıkan özellik: SQL sorgulama paneli</h3>
  <p>
    Öğretim elemanının tüm sorgulara ve güncel sonuçlarına doğrudan
    erişebilmesi için <strong>{select_count} SELECT sorgusunun</strong> yer
    aldığı numaralı bir katalog hazırlandı. Her sorgu için numara, ad, amaç,
    SQL tekniği, tam SQL kodu, çalıştırma butonu, varsa parametre alanları,
    sonuç tablosu ve kayıt sayısı gösterilir. Ayrıca {dml_count} INSERT / UPDATE
    / DELETE komutu kod olarak dokümante edilir; bunlar yönetim ekranlarında
    çalışır (kontrolsüz DML yürütülmez). Ayrıca <strong>Serbest SELECT
    konsolu</strong> (<code>/admin/sorgular/serbest</code>) ile kullanıcı kendi
    yazdığı tek bir SELECT / WITH sorgusunu çalıştırabilir: yazma ifadeleri
    reddedilir, sonuç 200 satır ve 3 saniye ile sınırlanır, her çalıştırma
    SQL günlüğüne yazılır.
  </p>
</section>
""")

    # ---------------------------------- 2. problem, ihtiyaç, teknoloji
    sections.append("""
<section>
  <h2><span class="num">2</span> Problem tanımı, ihtiyaç analizi, teknolojiler</h2>
  <h3>Problem tanımı</h3>
  <p>
    Küçük ve orta ölçekli bir veteriner kliniği üç farklı sistemle çalışıyor:
    kasa için ayrı bir POS, stok için tablo, hayvan kayıtları için kâğıt dosya.
    Bu ayrım üç somut soruna yol açıyor:
  </p>
  <ul>
    <li><strong>Stok tutarsızlığı.</strong> Reçete edilen ilaç satış stoğundan
        düşmediğinde sistemdeki rakam gerçeği yansıtmıyor.</li>
    <li><strong>İzlenebilirlik kaybı.</strong> Bir hayvanın aşı geçmişi ile
        aldığı ürünler arasında bağ kurulamıyor.</li>
    <li><strong>Raporlama yokluğu.</strong> "Bu ay en çok hangi ürün satıldı"
        sorusu elle toplanan tablolarla cevaplanıyor.</li>
  </ul>

  <h3>İhtiyaç analizi</h3>
  <table class="data">
    <thead><tr><th>Paydaş</th><th>İhtiyaç</th><th>Karşılanan yer</th></tr></thead>
    <tbody>
      <tr><td>Müşteri</td><td>Ürün seçme, sipariş verme, sipariş geçmişi,
              hayvan kaydı</td><td>Mağaza, sepet, siparişlerim, hayvanlarım</td></tr>
      <tr><td>Kasiyer</td><td>Hızlı kasa, stok kontrolü, müşteri eşleştirme</td>
              <td>POS ekranı</td></tr>
      <tr><td>Veteriner</td><td>Randevu listesi, teşhis, reçete yazma,
              geçmiş muayeneler</td><td>Veteriner ekranı</td></tr>
      <tr><td>Yönetici</td><td>Ürün/kategori/stok yönetimi, sipariş takibi,
              raporlar, kullanıcı yönetimi</td><td>Yönetim paneli</td></tr>
      <tr><td>Öğretim elemanı</td><td>Tüm SQL sorgularına ve güncel sonuçlara
              doğrudan erişim</td><td>SQL sorgulama paneli + SQL günlüğü</td></tr>
    </tbody>
  </table>

  <h3>Kullanılan teknolojiler</h3>
  <table class="data">
    <thead><tr><th>Katman</th><th>Teknoloji</th><th>Gerekçe</th></tr></thead>
    <tbody>
      <tr><td>Veritabanı</td><td>SQLite 3</td>
          <td>Kurulum gerektirmez, tek dosya; standart SQL ile taşınabilir</td></tr>
      <tr><td>Backend</td><td>Python 3.12 + Flask 3</td>
          <td>Ham SQL kullanımını gizlemez; DDL ve sorgular dosyada görünür</td></tr>
      <tr><td>Şablon</td><td>Jinja2</td>
          <td>Otomatik kaçış (XSS koruması), makro ile tekrarı önleme</td></tr>
      <tr><td>Frontend</td><td>Bootstrap 5 + özel CSS</td>
          <td>Responsive grid; tasarım sistemi tek dosyada</td></tr>
      <tr><td>Grafik</td><td>Sunucu tarafı SVG</td>
          <td>Harici JS/CDN bağımlılığı yok; demo sırasında risk sıfır</td></tr>
      <tr><td>Şifreleme</td><td>Werkzeug scrypt</td>
          <td>Endüstri standardı hash; düz metin şifre yok</td></tr>
    </tbody>
  </table>
</section>
""")

    # --------------------------------- 3. sistem gereksinimleri, iş kuralları
    rules_rows = "\n".join(
        f"<tr><td class='mono nowrap'>{r['id']}</td>"
        f"<td><strong>{esc(r['title'])}</strong><br>"
        f"<span class='muted'>{esc(r['rule'])}</span></td>"
        f"<td><code>{esc(r['where'])}</code></td></tr>"
        for r in BUSINESS_RULES)

    sections.append(f"""
<section>
  <h2><span class="num">3</span> Sistem gereksinimleri ve iş kuralları</h2>
  <p>
    Aşağıdaki {len(BUSINESS_RULES)} iş kuralının tamamı uygulamada gerçekten
    yürürlüktedir. Bir kısmı veritabanı düzeyinde (<code>CHECK</code>,
    <code>UNIQUE</code>, <code>FOREIGN KEY</code>, trigger), bir kısmı uygulama
    doğrulaması ve rol kontrolüyle uygulanır.
  </p>
  <table class="data compact">
    <thead><tr><th>Kod</th><th>Kural</th><th>Uygulandığı yer</th></tr></thead>
    <tbody>{rules_rows}</tbody>
  </table>

  <h3>Stok tutarlılığı neden trigger ile çözüldü?</h3>
  <p>
    Sipariş kalemi eklendiğinde stoğu düşürmenin iki yolu vardır: uygulama
    kodunda <code>UPDATE</code> çalıştırmak veya veritabanı trigger'ı tanımlamak.
    Trigger seçildi, çünkü stok tutarlılığı bir <em>iş kuralıdır</em>, uygulama
    detayı değildir. Bugün web arayüzü, yarın mobil uygulama veya doğrudan SQL
    ile veri giren biri olsa bile stok doğru güncellenir.
    <code>inventory.quantity CHECK (quantity &gt;= 0)</code> kısıtıyla birleşince
    "stoktan fazla satış" veritabanı düzeyinde imkânsız hale gelir; bu, test
    senaryosu 5'te kanıtlanmıştır.
  </p>
</section>
""")

    # ------------------------------------------------ 4. veri kaynakları
    sections.append("""
<section>
  <h2><span class="num">4</span> Veri kaynakları ve veri toplama yöntemleri</h2>
  <p>
    Veri kümesi iki kaynaktan oluşur: (a) açık bir REST API'den otomatik çekilen
    gerçek katalog verisi, (b) deterministik bir betikle üretilen işlem verisi.
  </p>

  <h3>a) Açık veri: köpek ırk kataloğu</h3>
  <table class="data">
    <thead><tr><th>Kaynak</th><th>Yöntem</th><th>Kayıt</th></tr></thead>
    <tbody>
      <tr><td><code>https://dog.ceo/api/breeds/list/all</code></td>
          <td>REST API → JSON → CSV → veritabanı</td><td>169 ırk</td></tr>
    </tbody>
  </table>
  <p>
    <code>Scripts/fetch_breeds.py</code> API'den veriyi çeker, alt ırkları
    birleştirir, görünen adı tekrar eden kayıtları ayıklar ve
    <code>Data/breeds.csv</code> dosyasına yazar.
    <code>Scripts/load_breeds.py</code> CSV'yi okur, eksik/geçersiz alanları
    temizler ve <code>breeds</code> tablosuna <code>ON CONFLICT</code> ile
    (tekrar çalıştırılabilir biçimde) yükler. Her iki betik de çevrimdışı
    güvenlidir: ağ hatasında mevcut CSV korunur.
  </p>

  <h3>b) Üretilen işlem verisi</h3>
  <p>
    Kullanıcılar, hayvanlar, randevular, siparişler ve ödemeler
    <code>Scripts/seed.py</code> ile üretilir. Rastgelelik sabit tohumla
    (<code>random.seed(42)</code>) sabitlendiği için veri kümesi tekrar
    üretilebilir; tarihler son 6 aya dağıtıldığı için "bu ay" raporları doludur.
    Köpek ırkları API'den gelen katalogdan seçilir, ağırlıklar ırkın boy sınıfına
    göre gerçekçi aralıkta üretilir.
  </p>
  <table class="data">
    <thead><tr><th>Betik</th><th>Görev</th></tr></thead>
    <tbody>
      <tr><td class="mono">Scripts/fetch_breeds.py</td>
          <td>API'den ırk verisi çeker, temizler, CSV yazar</td></tr>
      <tr><td class="mono">Scripts/load_breeds.py</td>
          <td>CSV'yi doğrular ve <code>breeds</code> tablosuna yükler</td></tr>
      <tr><td class="mono">Scripts/init_db.py</td>
          <td>Şemayı DDL ile kurar, katalog verisini ekler</td></tr>
      <tr><td class="mono">Scripts/seed.py</td>
          <td>Kullanıcı, hayvan, sipariş, satış, ödeme üretir</td></tr>
    </tbody>
  </table>
</section>
""")

    # ------------------------- 5. ER, tablolar, veri sözlüğü, normalizasyon
    table_rows = "\n".join(
        f"<tr><td class='mono'>{name}</td><td class='right'>{count:,}</td></tr>"
        .replace(",", ".")
        for name, count in sorted(table_counts.items()))

    sections.append(f"""
<section>
  <h2><span class="num">5</span> Veritabanı tasarımı</h2>

  <h3>5.1 ER diyagramı ve ilişkiler</h3>
  <p>
    ER diyagramı <code>ER_Diagram.pdf</code> dosyasındadır; {len(table_counts)}
    tablo ve 27 ilişki içerir. Diyagram elle çizilmemiştir: tablo ve ilişki
    tanımları <code>Scripts/build_er_diagram.py</code> içinde veri yapısı olarak
    tutulur ve SVG/PDF buradan üretilir. Şema değiştiğinde diyagram tek yerden
    güncellenir.
  </p>

  <table class="data">
    <thead><tr><th>İlişki tipi</th><th>Nerede</th><th>Nasıl garanti edilir</th></tr></thead>
    <tbody>
      <tr><td><strong>1-1</strong></td>
          <td>users ↔ cashiers · orders ↔ sales · appointments ↔ prescriptions</td>
          <td>Yabancı anahtar sütununda <code>UNIQUE</code></td></tr>
      <tr><td><strong>1-N</strong></td>
          <td>categories→products · users→pets · users→orders · branches→cashiers ·
              orders→order_items · sales→payments · pets→appointments</td>
          <td>Yabancı anahtar (tek tarafta PK, çok tarafta FK)</td></tr>
      <tr><td><strong>N-N</strong></td>
          <td>users↔roles · orders↔products · products↔suppliers ·
              products↔branches · prescriptions↔products</td>
          <td>Bileşik birincil anahtarlı köprü tablo</td></tr>
    </tbody>
  </table>

  <h3>5.2 Tablolar ve kayıt sayıları</h3>
  <p>
    Şema <strong>{len(table_counts)} tablo</strong>,
    <strong>{len(views)} view</strong>, <strong>{len(triggers)} trigger</strong>
    ve <strong>{indexes} indeks</strong> içerir. Toplam
    <strong>{total_rows:,} kayıt</strong> bulunur (ödev alt sınırı 1.000).
  </p>
  <table class="data compact two-col">
    <tbody>{table_rows}</tbody>
  </table>

  <h3>5.3 Veri sözlüğü (özet)</h3>
  <table class="data compact">
    <thead><tr><th>Sütun</th><th>Tip</th><th>Açıklama</th></tr></thead>
    <tbody>
      <tr><td class="mono">products.price_kurus</td><td>INTEGER</td>
          <td>Satış fiyatı, kuruş cinsinden (44900 = 449,00 TL)</td></tr>
      <tr><td class="mono">products.cost_kurus</td><td>INTEGER</td>
          <td>Tedarik maliyeti, kuruş</td></tr>
      <tr><td class="mono">order_items.unit_price_kurus</td><td>INTEGER</td>
          <td>Sipariş anında dondurulan fiyat (fiyat değişse de geçmiş bozulmaz)</td></tr>
      <tr><td class="mono">sales.total_kurus</td><td>INTEGER</td>
          <td><code>CHECK (total = subtotal - discount)</code></td></tr>
      <tr><td class="mono">orders.channel</td><td>TEXT</td>
          <td>'ONLINE' veya 'POS'; kasiyer zorunluluğu buna bağlı</td></tr>
      <tr><td class="mono">inventory.quantity</td><td>INTEGER</td>
          <td><code>CHECK (quantity &gt;= 0)</code> — eksi stok imkânsız</td></tr>
      <tr><td class="mono">pets.breed_id</td><td>INTEGER</td>
          <td>API'den gelen <code>breeds</code> kataloğuna FK</td></tr>
      <tr><td class="mono">query_log.sql_text</td><td>TEXT</td>
          <td>Çalıştırılan her SQL ifadesinin tam metni</td></tr>
    </tbody>
  </table>

  <h3>5.4 Normalizasyon</h3>
  <p>
    Şema <strong>3. normal formdadır</strong>. Her tablo tek bir varlığı temsil
    eder, tekrar eden gruplar ayrı tablolara çıkarılmıştır (order_items,
    prescription_items, product_suppliers). Bilinçli olarak denormalize edilen
    üç alan vardır:
  </p>
  <table class="data">
    <thead><tr><th>Alan</th><th>Türetilebilir mi?</th><th>Neden saklanıyor</th></tr></thead>
    <tbody>
      <tr><td class="mono">order_items.unit_price_kurus</td><td>Evet (products.price)</td>
          <td>Tarihsel doğruluk: ürün fiyatı değişince geçmiş sipariş bozulmamalı</td></tr>
      <tr><td class="mono">sales.subtotal_kurus / total_kurus</td><td>Evet</td>
          <td>Fatura, kesildiği andaki tutarı taşımalı</td></tr>
      <tr><td class="mono">orders.status</td><td>Kısmen (sales varlığından)</td>
          <td>İş akışı durumu; her sorguda JOIN gerektirmemesi için</td></tr>
    </tbody>
  </table>
  <div class="callout">
    <strong>Para birimi kararı:</strong> tüm parasal alanlar kuruş cinsinden
    <code>INTEGER</code>. <code>0.1 + 0.2 = 0.30000000000000004</code> sorunu
    rapor toplamlarında kuruş farkına dönüşür; tam sayı aritmetiği bunu
    tamamen ortadan kaldırır.
  </div>
</section>
""")

    # ------------------------------------------- 6. SQL sorguları
    coverage_rows = "\n".join(
        f"<tr><td>{row['technique']}</td><td class='right'>{row['required']}</td>"
        f"<td class='right'>{row['found']}</td>"
        f"<td class='center'>{'✓' if row['ok'] else '✗'}</td></tr>"
        for row in coverage["rows"])

    category_counts: dict[str, int] = {}
    for item in QUERIES:
        category_counts[item["category"]] = category_counts.get(item["category"], 0) + 1
    cat_rows = "\n".join(
        f"<tr><td>{cat}</td><td class='right'>{count}</td></tr>"
        for cat, count in sorted(category_counts.items(), key=lambda x: -x[1]))

    sections.append(f"""
<section>
  <h2><span class="num">6</span> SQL sorguları ve ileri düzey problem çözümleri</h2>
  <p>
    Toplam <strong>{select_count} SELECT</strong> ve
    <strong>{dml_count} DML</strong> ifadesi kataloglandı. Ödev şablonunun 6.
    bölümündeki her teknik için istenen minimum sayı karşılanmıştır; bu,
    uygulama içinde otomatik olarak denetlenir (SQL sorguları ekranındaki
    kapsama tablosu ve <code>Scripts/verify_sql.py</code>).
  </p>

  <h3>6.1 Teknik kapsama</h3>
  <table class="data compact">
    <thead><tr><th>Teknik</th><th class="right">İstenen</th>
               <th class="right">Bulunan</th><th class="center">Durum</th></tr></thead>
    <tbody>{coverage_rows}</tbody>
  </table>

  <h3>6.2 Sorguların konuya göre dağılımı</h3>
  <table class="data compact">
    <thead><tr><th>Kategori</th><th class="right">Sorgu</th></tr></thead>
    <tbody>{cat_rows}</tbody>
  </table>

  <h3>6.3 İleri düzey analiz problemleri</h3>
  <p>
    Ödev 7. bölümde en az 10 ileri düzey analiz problemi isteniyor. Aşağıdaki
    problemler SQL ile çözülmüştür (sorgu numaraları SQL panelinde):
  </p>
  <table class="data compact">
    <thead><tr><th>Problem</th><th>Çözüm tekniği</th><th class="right">Sorgu</th></tr></thead>
    <tbody>
      <tr><td>Dönemin en yüksek performanslı ilk 10 kaydı</td>
          <td>GROUP BY, ORDER BY, LIMIT</td><td class="right">S49</td></tr>
      <tr><td>Kategori ortalamasının üzerindeki ürünler</td>
          <td>Korelasyonlu alt sorgu</td><td class="right">S50</td></tr>
      <tr><td>Her kategoride en başarılı ilk 3 ürün</td>
          <td>ROW_NUMBER() OVER (PARTITION BY)</td><td class="right">S51</td></tr>
      <tr><td>Aylık değişim oranı</td><td>LAG() window fonksiyonu</td>
          <td class="right">S52</td></tr>
      <tr><td>İki dönemin karşılaştırılması</td>
          <td>Koşullu SUM, ayın aynı günü filtresi</td><td class="right">S53</td></tr>
      <tr><td>Bir grubun toplam içindeki payı</td>
          <td>Yüzde hesabı, skaler alt sorgu</td><td class="right">S54</td></tr>
      <tr><td>En sık birlikte alınan ürünler</td>
          <td>Self join, HAVING</td><td class="right">S55</td></tr>
      <tr><td>Eşik değerin altındaki şubeler</td>
          <td>LEFT JOIN + HAVING</td><td class="right">S56</td></tr>
      <tr><td>Tekrarlanan kayıt tespiti</td><td>GROUP BY … HAVING COUNT &gt; 1</td>
          <td class="right">S57</td></tr>
      <tr><td>Eksik veri oranı</td><td>NULL oranı, UNION ALL</td>
          <td class="right">S58</td></tr>
      <tr><td>Hiç sipariş vermeyen müşteriler</td>
          <td>LEFT JOIN … WHERE IS NULL</td><td class="right">S22</td></tr>
      <tr><td>Hiç satılmayan ürünler</td>
          <td>LEFT JOIN … WHERE IS NULL</td><td class="right">S23</td></tr>
    </tbody>
  </table>

  <h3>6.4 Örnek sorgu: kategori bazında en çok satılan ürün</h3>
  <p>
    Ödev sorularından biri "kategori bazında en çok hangi ürün alındı". Bu
    soru <code>ROW_NUMBER()</code> ile her üst kategoride birinci sıradaki
    ürünü seçer:
  </p>
<pre class="sql">WITH kategori_satislari AS (
    SELECT COALESCE(ust.id, c.id) AS ust_kategori_id,
           COALESCE(ust.name, c.name) AS ust_kategori,
           p.name AS urun,
           SUM(oi.quantity) AS adet,
           ROW_NUMBER() OVER (PARTITION BY COALESCE(ust.id, c.id)
                              ORDER BY SUM(oi.quantity) DESC) AS sira
    FROM order_items oi
    JOIN orders o      ON o.id = oi.order_id
    JOIN products p    ON p.id = oi.product_id
    JOIN categories c  ON c.id = p.category_id
    LEFT JOIN categories ust ON ust.id = c.parent_id
    WHERE o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
    GROUP BY COALESCE(ust.id, c.id), p.id
)
SELECT ust_kategori AS kategori, urun, adet
FROM kategori_satislari
WHERE sira = 1
ORDER BY adet DESC;</pre>

  <h3>6.5 View'lar</h3>
  <table class="data compact">
    <thead><tr><th>View</th><th>Amaç</th></tr></thead>
    <tbody>
      <tr><td class="mono">v_order_totals</td>
          <td>Sipariş bazında kalem ve tutar toplamı</td></tr>
      <tr><td class="mono">v_order_summary</td>
          <td>Müşteri, şube, kasiyer bilgisiyle sipariş özeti</td></tr>
      <tr><td class="mono">v_product_profitability</td>
          <td>Ürün kârlılığı: marj, satılan adet, toplam kâr</td></tr>
      <tr><td class="mono">v_customer_value</td>
          <td>Müşteri yaşam boyu değeri ve segmentasyon temeli</td></tr>
      <tr><td class="mono">v_low_stock</td>
          <td>Kritik stok listesi, tedarikçi iletişim bilgisiyle</td></tr>
    </tbody>
  </table>
</section>
""")

    # ------------------------------------------- 7. web uygulaması
    sections.append(f"""
<section>
  <h2><span class="num">7</span> Web uygulaması ve görselleştirme</h2>

  <h3>7.1 Ekranlar</h3>
  <table class="data compact">
    <thead><tr><th>Ekran</th><th>Rol</th><th>İşlev</th></tr></thead>
    <tbody>
      <tr><td>Mağaza</td><td>Müşteri</td>
          <td>Katalog, arama, kategori filtresi, sayfalama</td></tr>
      <tr><td>Ürün detayı</td><td>Müşteri</td>
          <td>Fiyat, şube stoğu, reçete uyarısı</td></tr>
      <tr><td>Sepet / Sipariş</td><td>Müşteri</td>
          <td>Adet güncelleme, şube ve ödeme seçimi</td></tr>
      <tr><td>Siparişlerim</td><td>Müşteri</td>
          <td>Yalnızca kendi siparişleri (sahiplik filtresi)</td></tr>
      <tr><td>Hayvanlarım</td><td>Müşteri</td>
          <td>Hayvan kaydı, muayene sayısı</td></tr>
      <tr><td>POS</td><td>Kasiyer</td>
          <td>Hızlı satış, müşteri seçimi, indirim</td></tr>
      <tr><td>Randevular</td><td>Veteriner</td>
          <td>Muayene listesi, teşhis, reçete yazma</td></tr>
      <tr><td>Panel</td><td>Yönetici</td>
          <td>5 KPI, 5 grafik, son siparişler, kritik stok</td></tr>
      <tr><td>SQL sorguları</td><td>Yönetici</td>
          <td>88 sorguluk katalog, çalıştırma, parametre, grafik</td></tr>
      <tr><td>SQL günlüğü</td><td>Yönetici</td>
          <td>Çalışan her ifadenin denetim kaydı</td></tr>
      <tr><td>İş kuralları / Test</td><td>Yönetici</td>
          <td>Kural dokümantasyonu ve test sonuçları</td></tr>
    </tbody>
  </table>

  <h3>7.2 Ekran görüntüleri</h3>
  <p>
    Aşağıdaki görüntüler çalışan uygulamadan alınmıştır; tüm veriler canlı
    veritabanından gelir.
  </p>
  <figure>
    {_img_tag("01-dashboard.png", "Yönetim paneli — 5 KPI, 5 grafik tipi, son siparişler, kritik stok")}
    <figcaption>Şekil 1. Yönetim paneli: KPI kartları, alan grafiği (son 14 gün),
    halka grafik (ödeme dağılımı), yatay/dikey çubuk, histogram.</figcaption>
  </figure>
  <figure>
    {_img_tag("02-sql-panel.png", "SQL sorgulama paneli — 88 sorgu ve teknik kapsama tablosu")}
    <figcaption>Şekil 2. SQL sorgulama paneli: 21 teknik için istenen/bulunan sayı,
    numaralı sorgu listesi, her satırda "Kodu gör / Çalıştır".</figcaption>
  </figure>
  <figure>
    {_img_tag("03-sql-query-detail.png", "Sorgu detayı — kod, sonuç tablosu ve otomatik grafik")}
    <figcaption>Şekil 3. Sorgu detayı (S64): SQL kodu, sonuç tablosu, kayıt sayısı
    ve sonuçtan üretilen yatay çubuk grafik.</figcaption>
  </figure>
  <div class="screen-grid">
    <figure>{_img_tag("04-products.png", "Ürün yönetimi")}
      <figcaption>Şekil 4. Ürün listesi ve CRUD işlemleri.</figcaption></figure>
    <figure>{_img_tag("05-inventory.png", "Stok yönetimi")}
      <figcaption>Şekil 5. Şube bazlı stok ve kritik seviye.</figcaption></figure>
  </div>
  <figure>
    {_img_tag("06-orders.png", "Siparişler — filtreleme ve durum")}
    <figcaption>Şekil 6. Sipariş listesi: durum/kanal/arama filtresi, sayfalama.</figcaption>
  </figure>
  <figure>
    {_img_tag("07-sql-log.png", "SQL günlüğü — çalışan her ifadenin denetim kaydı")}
    <figcaption>Şekil 7. SQL günlüğü: kullanıcı, rol, sayfa, süre, tam SQL ve
    bağlanan parametreler.</figcaption>
  </figure>
  <div class="screen-grid">
    <figure>{_img_tag("08-business-rules.png", "İş kuralları")}
      <figcaption>Şekil 8. 15 iş kuralı ve uygulandığı yer.</figcaption></figure>
    <figure>{_img_tag("09-tests.png", "Test senaryoları")}
      <figcaption>Şekil 9. 20 test senaryosu, beklenen/gerçekleşen/sonuç.</figcaption></figure>
  </div>
  <figure>
    {_img_tag("10-storefront.png", "Müşteri mağazası — katalog ve kategori filtresi")}
    <figcaption>Şekil 10. Müşteri vitrini: arama, kategori filtreleri, ürün kartları.</figcaption>
  </figure>
  <div class="screen-grid">
    <figure>{_img_tag("11-product-detail.png", "Ürün detayı")}
      <figcaption>Şekil 11. Ürün detayı ve şube stoğu.</figcaption></figure>
    <figure>{_img_tag("13-login.png", "Giriş ekranı")}
      <figcaption>Şekil 12. Giriş ekranı ve demo hesapları.</figcaption></figure>
  </div>
  <figure>
    {_img_tag("14-operations.png", "İşlem kapsamı — 8 işlem ve canlı kanıt sayacı")}
    <figcaption>Şekil 13. İşlem kapsamı sayfası: ekleme, silme, güncelleme,
    listeleme, sorgulama, analiz, görselleştirme ve raporlama; her biri ekranı,
    örnek SQL'i ve query_log'dan okunan canlı çalışma sayısıyla.</figcaption>
  </figure>
  <div class="screen-grid">
    <figure>{_img_tag("15-appointment-form.png", "Randevu alma formu")}
      <figcaption>Şekil 14. Randevu formu: hayvan, şube, hekim, tarih, saat ve
      muayene nedeni; çalışma saatleri ve kurallar yanda.</figcaption></figure>
    <figure>{_img_tag("16-my-appointments.png", "Randevularım")}
      <figcaption>Şekil 15. Müşterinin randevu listesi; iptal ve erteleme.</figcaption></figure>
  </div>
  <figure>
    {_img_tag("17-free-select.png", "Serbest SELECT konsolu — kendi sorgunuzu çalıştırın")}
    <figcaption>Şekil 16. Serbest SELECT konsolu: kullanıcının yazdığı tek bir
    SELECT / WITH sorgusu çalıştırılır; yazma ifadeleri reddedilir, sonuç satır
    sayısı ve süre gösterilir, her çalıştırma SQL günlüğüne yazılır.</figcaption>
  </figure>

  <h3>7.3 Dashboard: KPI ve grafikler</h3>
  <p>
    Panelde <strong>5 KPI</strong> (bugünkü ciro, aylık ciro, aylık satış adedi,
    kritik stok, bekleyen sipariş) ve <strong>5 farklı grafik tipi</strong>
    bulunur. Tüm grafikler SQL sonuçlarından sunucu tarafında SVG olarak
    üretilir; hiçbir değer sabit yazılmamıştır.
  </p>
  <table class="data compact">
    <thead><tr><th>Grafik</th><th>Tip</th><th>Kaynak</th></tr></thead>
    <tbody>
      <tr><td>Son 14 günün cirosu</td><td>Alan (area) grafiği</td>
          <td>sales günlük toplam</td></tr>
      <tr><td>Ödeme yöntemi dağılımı</td><td>Halka (donut) grafik</td>
          <td>payments GROUP BY method</td></tr>
      <tr><td>En çok satılan ürünler</td><td>Yatay çubuk</td>
          <td>order_items GROUP BY product</td></tr>
      <tr><td>Kategori bazında ciro</td><td>Dikey çubuk</td>
          <td>order_items JOIN products JOIN categories</td></tr>
      <tr><td>Sepet tutarı dağılımı</td><td>Histogram</td>
          <td>sales.total_kurus dağılımı</td></tr>
    </tbody>
  </table>
  <div class="callout">
    Aylık karşılaştırma <em>ayın aynı dönemine</em> göre yapılır: 9 günlük ayı
    30 günlük geçen ayla kıyaslamak yanıltıcı bir düşüş gösterir. SQL, geçen
    ayın yalnızca bugüne kadarki günlerini toplar.
  </div>

  <h3>7.4 SQL sorgulama paneli</h3>
  <p>
    Ödev 9.3'ün istediği ekran: her sorgu için numara, ad, amaç, SQL tekniği,
    kod, çalıştırma butonu, parametre girişleri, sonuç tablosu ve kayıt sayısı.
  </p>
  <ul>
    <li><strong>Kapsama tablosu</strong> üstte: 21 teknik için istenen/bulunan sayı.</li>
    <li><strong>Dinamik filtreleme:</strong> 5 sorgu parametre alır
        (tarih aralığı, fiyat aralığı, kategori, müşteri adı, durum+kanal).
        Değerler <code>?</code> yer tutucularına bağlanır.</li>
    <li><strong>Grafik:</strong> sonuç kümesi varsa uygun grafik tipi otomatik
        üretilir (S64 yatay çubuk, S72 halka, S30 alan, S70 histogram).</li>
    <li><strong>CSV dışa aktarma</strong> ve her sorgunun SQL günlüğüne kaydı.</li>
    <li><strong>DML güvenliği:</strong> INSERT/UPDATE/DELETE yalnızca kod olarak
        gösterilir, panelden çalıştırılamaz.</li>
  </ul>

  <h3>7.5 Dinamik filtreleme</h3>
  <p>
    Tarih aralığı, fiyat aralığı, kategori, müşteri adı, sipariş durumu ve kanal
    filtreleri hem mağazada hem SQL panelinde kullanılabilir. Tüm kullanıcı
    girdileri parametreli sorgularla işlenir; hiçbir değer SQL metnine eklenmez.
    Bu, test senaryosu 13'te (SQL injection) doğrulanmıştır.
  </p>
</section>
""")

    # ------------------------------------------- 8. test senaryoları
    test_table = "\n".join(
        f"<tr><td class='center'>{r['no']}</td><td>{r['area']}</td>"
        f"<td>{esc(r['goal'])}<br><span class='muted'>{esc(r['action'])}</span></td>"
        f"<td>{esc(r['expected'])}</td><td>{esc(r['actual'])}</td>"
        f"<td class='center'>{'✓' if r['ok'] else '✗'}</td></tr>"
        for r in test_rows)

    sections.append(f"""
<section>
  <h2><span class="num">8</span> Test senaryoları ve sonuçları</h2>
  <p>
    <strong>{test_summary['total']} test senaryosu</strong> gerçek uygulama
    üzerinde otomatik çalıştırıldı: <strong>{test_summary['passed']} başarılı,
    {test_summary['failed']} başarısız</strong>. Her senaryo CRUD, filtreleme,
    sorgulama, raporlama, güvenlik ve hatalı giriş alanlarından birini kapsar.
  </p>
  <table class="data compact test">
    <thead><tr><th>No</th><th>Alan</th><th>Amaç / işlem</th>
               <th>Beklenen</th><th>Gerçekleşen</th><th>Sonuç</th></tr></thead>
    <tbody>{test_table}</tbody>
  </table>

  <h3>Testlerde bulunan gerçek hata</h3>
  <p>
    Ürün ekleme akışında ciddi bir hata yakalandı:
    <code>SELECT last_insert_rowid()</code> çağrısı, araya giren
    <code>query_log</code> INSERT'i yüzünden <em>log satırının</em> id'sini
    döndürüyordu. Sonuç: yeni ürünün stok satırları yanlış ürün id'sine
    yazılmaya çalışılıyor ve <code>FOREIGN KEY constraint failed</code>
    alınıyordu. Çözüm: <code>db.execute()</code>'un döndürdüğü
    <code>lastrowid</code> (log INSERT'inden önce yakalanır) kullanıldı ve ürün
    + stok satırları tek transaction içine alındı. Bu senaryo test 1'e regresyon
    kontrolü olarak eklendi.
  </p>
</section>
""")

    # ------------------------------------------- 9. sonuç, kaynakça
    sections.append("""
<section>
  <h2><span class="num">9</span> Sonuç, değerlendirme ve kaynakça</h2>

  <h3>9.1 Sonuç ve değerlendirme</h3>
  <p>
    Proje, ödev şablonunun tüm teknik gereksinimlerini karşılar: 20 tablolu 3NF
    şeması, üç ilişki tipinin tamamı, 88 SQL sorgusu, 5 view, 3 trigger,
    15 iş kuralı, 20 otomatik test, 5 farklı grafik tipi ve canlı SQL sorgulama
    paneli.
  </p>
  <p>
    Tasarımın en güçlü yanı, iş kurallarının <em>veritabanı düzeyinde</em>
    uygulanması. Stok tutarlılığı trigger + CHECK ile garanti ediliyor, fatura
    matematiği CHECK ile korunuyor, geçmiş satışı olan ürün FK RESTRICT ile
    silinemiyor. Uygulama katmanı bu kuralları yeniden yazmak zorunda değil;
    yalnızca kullanıcıya anlaşılır mesaj gösteriyor.
  </p>
  <p>
    En zayıf yanı ölçeklenebilirlik: SQLite tek yazıcı kilitlenmesi nedeniyle
    yüksek eşzamanlı yük için uygun değil. Şema PostgreSQL'e taşınabilir;
    değişecek yerler aşağıda belirtilmiştir.
  </p>

  <h3>9.2 Sınırlar ve geliştirme önerileri</h3>
  <ul>
    <li><strong>CSRF koruması:</strong> formlarda Flask-WTF token'ı yok;
        üretim için eklenmeli.</li>
    <li><strong>Gerçek ödeme entegrasyonu:</strong> ödeme kaydı oluşuyor,
        sanal POS bağlantısı yok.</li>
    <li><strong>Bildirimler:</strong> randevu hatırlatması (e-posta/SMS) yok.</li>
    <li><strong>Arşivleme:</strong> <code>query_log</code> için 90 günlük
        temizlik kuralı tanımlı, otomatik çalışmıyor.</li>
    <li><strong>Ölçekleme:</strong> PostgreSQL'e geçişte
        <code>AUTOINCREMENT</code> → <code>GENERATED ALWAYS AS IDENTITY</code>,
        <code>strftime</code> → <code>to_char</code>,
        <code>datetime('now')</code> → <code>now()</code>.</li>
  </ul>

  <h3>9.3 Grup üyeleri ve görev dağılımı</h3>
  <p>
    Proje iki kişilik grup halinde yürütüldü. Aşağıdaki tablo, her üyenin
    üstlendiği sorumlulukları gösterir; her iki üye de veritabanı tasarımına,
    SQL sorgularına ve uygulamaya hâkimdir.
  </p>
  <table class="data">
    <thead><tr><th>Alan</th><th>Sorumluluk</th></tr></thead>
    <tbody>
      <tr><td><strong>Grup üyeleri</strong></td>
          <td>{members_html}</td></tr>
      <tr><td>Veritabanı tasarımı</td>
          <td>İhtiyaç analizi, ER diyagramı, 20 tablonun DDL'i, kısıtlar,
              normalizasyon, indeksleme</td></tr>
      <tr><td>SQL sorguları</td>
          <td>88 sorguluk katalog, 21 teknik kapsama, 5 view, ileri düzey analiz</td></tr>
      <tr><td>Uygulama geliştirme</td>
          <td>Flask blueprint'leri, Jinja2 şablonları, tasarım sistemi,
              sunucu tarafı grafik motoru</td></tr>
      <tr><td>Güvenlik</td>
          <td>Parametreli sorgular, scrypt hash, rol ve sahiplik kontrolü,
              SQL injection ve yetki testleri</td></tr>
      <tr><td>Veri toplama</td>
          <td>dog.ceo API entegrasyonu, CSV temizleme, seed betiği</td></tr>
      <tr><td>Dokümantasyon</td>
          <td>TumKodlar.sql, ER diyagramı, bu rapor, test sonuçları, README</td></tr>
    </tbody>
  </table>

  <h3>9.4 Kaynakça</h3>
  <ol class="refs">
    <li>SQLite Documentation — <code>https://sqlite.org/docs.html</code>
        (CHECK, FK, trigger, window functions)</li>
    <li>Flask Documentation — <code>https://flask.palletsprojects.com/</code></li>
    <li>Jinja2 Documentation — <code>https://jinja.palletsprojects.com/</code></li>
    <li>Bootstrap 5 — <code>https://getbootstrap.com/docs/5.3/</code></li>
    <li>Dog CEO API — <code>https://dog.ceo/dog-api/</code> (ırk kataloğu, açık veri)</li>
    <li>Werkzeug Security — <code>https://werkzeug.palletsprojects.com/</code>
        (scrypt hash)</li>
    <li>OWASP — SQL Injection Prevention Cheat Sheet</li>
    <li>Elmasri, R. &amp; Navathe, S. — <em>Fundamentals of Database Systems</em></li>
  </ol>
</section>
""")

    # ------------------------------------------- 10. ekler
    sections.append(f"""
<section>
  <h2><span class="num">10</span> Ekler</h2>
  <table class="data">
    <thead><tr><th>Dosya</th><th>İçerik</th></tr></thead>
    <tbody>
      <tr><td class="mono">TumKodlar.sql</td>
          <td>Şema + kısıtlar + view + trigger + tüm veri + 88 sorgu (tek dosya)</td></tr>
      <tr><td class="mono">ER_Diagram.pdf</td><td>20 tablo, 27 ilişki, kardinaliteler</td></tr>
      <tr><td class="mono">Project_Report.pdf</td><td>Bu rapor</td></tr>
      <tr><td class="mono">SourceCode/</td><td>Flask uygulaması ve SQL betikleri</td></tr>
      <tr><td class="mono">Data/breeds.csv</td><td>API'den çekilen 169 ırk kaydı</td></tr>
      <tr><td class="mono">Scripts/</td>
          <td>Veri toplama, seed, test, doküman üretim betikleri</td></tr>
      <tr><td class="mono">Database.bak</td><td>Veritabanı yedeği (SQLite)</td></tr>
      <tr><td class="mono">Canlı uygulama</td>
          <td class="mono">{getattr(meta, "LIVE_URL", "—")}</td></tr>
    </tbody>
  </table>
  <p class="muted">
    Bu rapor <code>Scripts/build_report.py</code> ile canlı veritabanından
    okunan sayılarla üretildi ({now:%d.%m.%Y %H:%M}).
  </p>
</section>
""")

    html = f"""<!doctype html>
<html lang="tr"><head><meta charset="utf-8">
<title>VetCare — Proje Raporu</title>
<style>{CSS}</style></head>
<body>
{''.join(sections)}
</body></html>"""

    OUTPUT.write_text(html, encoding="utf-8")
    conn.close()

    print(f"✓ {OUTPUT.name} üretildi ({OUTPUT.stat().st_size / 1024:.0f} KB)")
    print(f"  {len(sections)} bölüm · {len(table_counts)} tablo · "
          f"{select_count + dml_count} sorgu · "
          f"{test_summary['passed']}/{test_summary['total']} test")


if __name__ == "__main__":
    build()
