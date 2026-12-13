"""
TumKodlar.sql dosyasını üretir.

Ödev şablonu (13. bölüm): "TumKodlar.sql dosyasında veritabanı ve tablo
oluşturma, PK/FK, kısıtlamalar, INSERT, UPDATE, DELETE, SELECT, JOIN, alt
sorgular, gruplama, analiz ve View kodları bulunmalıdır. Her sorgunun numarası,
amacı ve açıklaması SQL yorum satırı olarak yazılmalıdır."

Kullanım:
    python Scripts/build_tumkodlar.py
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import ROOT, SQL_DIR, DB_PATH, bootstrap_path  # noqa: E402

bootstrap_path()

from app.db import connect           # noqa: E402
from app.sql_queries import QUERIES  # noqa: E402

OUTPUT = ROOT / "TumKodlar.sql"

#: AUTOINCREMENT sayaçları senkronize edilecek tablolar
SEQ_TABLES = ("users", "cashiers", "pets", "appointments", "prescriptions",
              "orders", "order_items", "sales", "payments")

HEADER = """-- =============================================================================
--  VetCare — Veteriner Klinik & Pet Shop Yönetim Sistemi
--  TumKodlar.sql
--
--  Bu dosya tek başına çalıştırılabilir: veritabanını sıfırdan kurar,
--  kısıtları, view'ları, trigger'ları, örnek veriyi ve tüm SQL sorgularını
--  içerir.
--
--  DBMS      : SQLite 3
--  Uygulama  : Python 3 + Flask (SourceCode/)
--  Proje     : Veritabanı Yönetim Sistemleri — Dönem Projesi
--
--  İçindekiler
--     BÖLÜM 1  Tablo oluşturma (DDL), PK / FK / CHECK / UNIQUE / DEFAULT
--     BÖLÜM 2  İndeksler
--     BÖLÜM 3  View'lar (5 adet)
--     BÖLÜM 4  Trigger'lar (stok otomatik düşümü)
--     BÖLÜM 5  Referans veri (kategori, ürün, şube, tedarikçi, stok, ırk)
--     BÖLÜM 6  Örnek veri (kullanıcı, hayvan, randevu, sipariş, satış, ödeme)
--     BÖLÜM 7  SELECT / analiz sorguları
--     BÖLÜM 8  INSERT / UPDATE / DELETE komutları (uygulamada çalışan kodlar)
--
--  Çalıştırma:
--      sqlite3 vetcare.db < TumKodlar.sql
--
--  NOT: Bölüm 6'daki tarihler üretim anına göredir; "bu ay" raporları
--  çalıştırıldığı anda strftime('%Y-%m','now') ile hesaplanır.
-- =============================================================================

PRAGMA foreign_keys = OFF;

"""

SECTION = """

-- =============================================================================
--  BÖLÜM {num}  {title}
-- =============================================================================
{note}
"""

STOCK_TRIGGERS = """CREATE TRIGGER trg_order_items_stock
AFTER INSERT ON order_items
BEGIN
    UPDATE inventory
       SET quantity   = quantity - NEW.quantity,
           updated_at = datetime('now')
     WHERE product_id = NEW.product_id
       AND branch_id  = (SELECT branch_id FROM orders WHERE id = NEW.order_id);
END;

CREATE TRIGGER trg_order_items_stock_back
AFTER DELETE ON order_items
BEGIN
    UPDATE inventory
       SET quantity   = quantity + OLD.quantity,
           updated_at = datetime('now')
     WHERE product_id = OLD.product_id
       AND branch_id  = (SELECT branch_id FROM orders WHERE id = OLD.order_id);
END;
"""


def sql_literal(value) -> str:
    if value is None:
        return "NULL"
    if isinstance(value, bool):
        return "1" if value else "0"
    if isinstance(value, (int, float)):
        return str(value)
    text = str(value).replace("'", "''")
    return f"'{text}'"


def dump_table(conn, table: str) -> list[str]:
    """Tabloyu INSERT ifadelerine dönüştürür (değerler SQL literal)."""
    cursor = conn.execute(f'SELECT * FROM "{table}"')
    columns = [d[0] for d in cursor.description]
    rows = cursor.fetchall()
    if not rows:
        return [f"-- {table}: (boş)"]

    lines = [f"-- {table}: {len(rows)} satır"]
    col_list = ", ".join(f'"{c}"' for c in columns)
    for row in rows:
        values = ", ".join(sql_literal(v) for v in row)
        lines.append(f'INSERT INTO "{table}" ({col_list}) VALUES ({values});')
    return lines


def build() -> None:
    if not DB_PATH.exists():
        sys.exit(f"Veritabanı yok: {DB_PATH}\nÖnce: "
                 "python Scripts/init_db.py --force && python Scripts/seed.py")

    conn = connect(DB_PATH)
    parts: list[str] = [HEADER]

    schema_sql = (SQL_DIR / "01_schema.sql").read_text(encoding="utf-8")
    body = schema_sql
    marker = "DROP VIEW  IF EXISTS v_order_totals;"
    if marker in body:
        body = body[body.index(marker):]

    # --- Bölüm 1-4 --------------------------------------------------------
    parts.append(SECTION.format(
        num=1, title="TABLO OLUŞTURMA, KISITLAR, İNDEKSLER, VIEW'LAR, TRIGGER'LAR",
        note="""-- 19 tablo + 1 katalog tablosu (breeds) = 20 tablo
-- 1-1  : users<->cashiers, orders<->sales, appointments<->prescriptions
-- 1-N  : categories->products, users->pets, orders->order_items, sales->payments
-- N-N  : users<->roles, orders<->products, products<->suppliers,
--        products<->branches, prescriptions<->products
-- 5 view, 3 trigger, 20+ indeks
"""))
    parts.append(body)
    parts.append("PRAGMA foreign_keys = ON;\n")

    # --- Bölüm 5: referans veri ------------------------------------------
    parts.append(SECTION.format(
        num=5, title="REFERANS VERİ (kategori, ürün, şube, tedarikçi, stok, ırk)",
        note="""-- Katalog verileri: 6 tedarikçi, 16 kategori, 57 ürün, 3 şube,
-- 171 stok satırı, 71 ürün-tedarikçi ilişkisi.
-- Irk kataloğu (169 kayıt) dog.ceo REST API'sinden çekilip CSV'ye yazılmıştır
-- (Scripts/fetch_breeds.py -> Data/breeds.csv -> Scripts/load_breeds.py).
"""))

    ref_sql = (SQL_DIR / "02_seed_reference.sql").read_text(encoding="utf-8")
    ref_body = ref_sql.split("BEGIN TRANSACTION;", 1)[-1]
    if "COMMIT;" in ref_body:
        ref_body = ref_body.rsplit("COMMIT;", 1)[0]
    parts.append("-- 02_seed_reference.sql içeriği")
    parts.append(ref_body.strip())

    parts.append("")
    parts.append("-- Irk kataloğu (Data/breeds.csv — dog.ceo API)")
    parts.extend(dump_table(conn, "breeds"))

    # --- Bölüm 6: örnek veri ---------------------------------------------
    parts.append(SECTION.format(
        num=6, title="ÖRNEK VERİ (kullanıcı, hayvan, randevu, sipariş, satış, ödeme)",
        note="""-- Bu bölüm Scripts/seed.py tarafından üretilmiş gerçek veriyi yansıtır.
-- Rastgelelik sabit tohumla (random.seed(42)) üretildiği için tekrar
-- üretilebilir; tarihler üretim anına göre son 6 aya yayılmıştır.
-- NOT: roles, branches, categories, suppliers, products, product_suppliers,
-- inventory Bölüm 5'te zaten eklendi → tekrar eklenmez (UNIQUE ihlali olur).
"""))
    parts.append("-- Trigger'lar veri yüklerken stok düşürmesin: geçici olarak kaldır")
    parts.append("DROP TRIGGER IF EXISTS trg_order_items_stock;")
    parts.append("DROP TRIGGER IF EXISTS trg_order_items_stock_back;")
    parts.append("")

    for table in ("users", "user_roles", "cashiers"):
        parts.extend(dump_table(conn, table))
        parts.append("")
    for table in ("pets", "appointments", "prescriptions", "prescription_items"):
        parts.extend(dump_table(conn, table))
        parts.append("")
    for table in ("orders", "order_items", "sales", "payments"):
        parts.extend(dump_table(conn, table))
        parts.append("")

    parts.append("-- Trigger'ları geri yükle (uygulama çalışırken stok düşürecek)")
    parts.append(STOCK_TRIGGERS)
    parts.append("")

    parts.append("-- AUTOINCREMENT sayaçlarını senkronize et")
    for table in SEQ_TABLES:
        seq = conn.execute(
            "SELECT seq FROM sqlite_sequence WHERE name = ?", (table,)).fetchone()
        if seq:
            parts.append(
                f"UPDATE sqlite_sequence SET seq = {seq[0]} WHERE name = '{table}';")
    parts.append("")

    # --- Bölüm 7: SELECT --------------------------------------------------
    select_queries = [item for item in QUERIES if item["runnable"]]
    parts.append(SECTION.format(
        num=7, title=f"SELECT VE ANALİZ SORGULARI ({len(select_queries)} adet)",
        note="""-- Her sorgu: numara, ad, amaç, kullanılan SQL tekniği ve sorgunun kendisi.
-- Ödev 6. bölümdeki tekniklerin tamamı karşılanır
-- (denetim: python Scripts/verify_sql.py).
"""))

    current_category = None
    for item in select_queries:
        if item["category"] != current_category:
            current_category = item["category"]
            parts.append(f"""
-- -----------------------------------------------------------------------------
--  {current_category}
-- -----------------------------------------------------------------------------
""")
        parts.append(f"""
-- -----------------------------------------------------------------------------
--  SORGU {item['id']} : {item['title']}
--  Amaç    : {item['purpose']}
--  Teknik  : {item['technique']}""")
        if item["params"]:
            names = ", ".join(p["name"] for p in item["params"])
            parts.append(f"--  Parametre: {names} (uygulamada bağlanır)")
        parts.append("-- -----------------------------------------------------------------------------")
        parts.append(item["sql"] + ";")
        parts.append("")

    # --- Bölüm 8: DML -----------------------------------------------------
    dml_queries = [item for item in QUERIES if not item["runnable"]]
    parts.append(SECTION.format(
        num=8, title=f"INSERT / UPDATE / DELETE KOMUTLARI ({len(dml_queries)} adet)",
        note="""-- Bu komutlar web uygulamasının yönetim ekranlarında çalışır.
-- Ödev şartı: kontrolsüz SQL komutu çalıştırılmamalı → bu ifadeler
-- SQL sorgulama panelinden değil, ilgili ekrandan tetiklenir.
"""))
    for item in dml_queries:
        parts.append(f"""
-- -----------------------------------------------------------------------------
--  KOMUT {item['id']} : {item['title']}
--  Amaç    : {item['purpose']}
--  Teknik  : {item['technique']}
--  Ekran   : {item['screen']}
-- -----------------------------------------------------------------------------""")
        # DML şablonları parametre (?) içerir; dosya doğrudan çalıştırıldığında
        # hata vermemeleri için yorum içine alınır. Gerçek çalıştırma ilgili
        # yönetim ekranından yapılır (parametreler uygulama tarafından bağlanır).
        for line in item["sql"].splitlines():
            parts.append(f"--   {line}")
        parts.append("")

    parts.append("""
-- =============================================================================
--  DOSYA SONU
--  Bütünlük kontrolü:
--      PRAGMA foreign_key_check;
--      PRAGMA integrity_check;
-- =============================================================================
""")

    conn.close()
    OUTPUT.write_text("\n".join(parts), encoding="utf-8")

    lines = len(OUTPUT.read_text(encoding="utf-8").splitlines())
    print(f"✓ {OUTPUT.name} üretildi: {lines} satır, "
          f"{OUTPUT.stat().st_size / 1024:.0f} KB")
    print(f"  {len(select_queries)} SELECT + {len(dml_queries)} DML sorgusu")


if __name__ == "__main__":
    build()
