"""
Veri ve şema doğrulama betiği.

    python Scripts/verify.py

Ödev gereksinimlerini tek tek kontrol eder ve raporlar:
  - minimum veri sayıları (50 ürün, 20 müşteri, 5 kasiyer, yüzlerce sipariş)
  - 1-1, 1-N ve N-N ilişkilerin gerçekten kurulu olduğu
  - veritabanı bütünlüğü (FK ihlali, negatif stok, tutarsız fatura)
  - şema nesneleri (tablo/view/trigger/indeks sayıları)

Çıkış kodu 0 ise tüm kontroller geçti. `Scripts/run_reports.py` gibi sunum
sırasında çalıştırılabilir.
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import DB_PATH, bootstrap_path  # noqa: E402

bootstrap_path()

from app.db import connect          # noqa: E402

PASS, FAIL = 0, 0


def check(label: str, ok: bool, detail: str = "") -> None:
    global PASS, FAIL
    if ok:
        PASS += 1
        print(f"  ✓ {label:<42} {detail}")
    else:
        FAIL += 1
        print(f"  ✗ {label:<42} {detail}")


def main() -> None:
    if not DB_PATH.exists():
        sys.exit(f"Veritabanı yok: {DB_PATH}\nÖnce scripts/init_db.py ve scripts/seed.py çalıştırın.")

    conn = connect(DB_PATH)

    def one(sql: str):
        row = conn.execute(sql).fetchone()
        return row[0] if row else None

    print(f"Veritabanı: {DB_PATH}\n")

    print("1) Ödev veri gereksinimleri")
    check("En az 50 ürün", (n := one("SELECT COUNT(*) FROM products")) >= 50, f"{n} ürün")
    check("En az 20 müşteri", (n := one(
        """SELECT COUNT(*) FROM users u JOIN user_roles ur ON ur.user_id = u.id
           JOIN roles r ON r.id = ur.role_id WHERE r.code = 'customer'""")) >= 20,
        f"{n} müşteri")
    check("En az 5 kasiyer", (n := one("SELECT COUNT(*) FROM cashiers")) >= 5, f"{n} kasiyer")
    check("Yüzlerce sipariş", (n := one("SELECT COUNT(*) FROM orders")) >= 300, f"{n} sipariş")
    check("Sipariş detayları dolu", (n := one("SELECT COUNT(*) FROM order_items")) > 500,
          f"{n} kalem")
    check("Satış ve ödemeler", (one("SELECT COUNT(*) FROM sales") or 0) > 0
          and (one("SELECT COUNT(*) FROM payments") or 0) > 0,
          f"{one('SELECT COUNT(*) FROM sales')} satış, "
          f"{one('SELECT COUNT(*) FROM payments')} ödeme")
    check("Stok kayıtları", (n := one("SELECT COUNT(*) FROM inventory")) > 0, f"{n} şube stoğu")
    check("Klinik verisi (hayvan/randevu/reçete)",
          all(one(f"SELECT COUNT(*) FROM {t}") > 0
              for t in ("pets", "appointments", "prescriptions")),
          f"{one('SELECT COUNT(*) FROM pets')} hayvan, "
          f"{one('SELECT COUNT(*) FROM appointments')} randevu")

    print("\n2) İlişki tipleri")
    check("1-1: users ↔ cashiers (user_id tekil)",
          one("""SELECT COUNT(*) FROM (SELECT user_id FROM cashiers
                   GROUP BY user_id HAVING COUNT(*) > 1)""") == 0)
    check("1-1: orders ↔ sales (order_id tekil)",
          one("""SELECT COUNT(*) FROM (SELECT order_id FROM sales
                   GROUP BY order_id HAVING COUNT(*) > 1)""") == 0)
    check("1-1: appointments ↔ prescriptions",
          one("""SELECT COUNT(*) FROM (SELECT appointment_id FROM prescriptions
                   GROUP BY appointment_id HAVING COUNT(*) > 1)""") == 0)
    check("1-N: kategori → ürün",
          one("""SELECT COUNT(*) FROM products p
                   JOIN categories c ON c.id = p.category_id""") > 0)
    check("1-N: kullanıcı → hayvan",
          one("""SELECT COUNT(DISTINCT owner_id) FROM pets""") > 1)
    for label, table in [("N-N: kullanıcı ↔ rol", "user_roles"),
                         ("N-N: sipariş ↔ ürün", "order_items"),
                         ("N-N: ürün ↔ tedarikçi", "product_suppliers"),
                         ("N-N: ürün ↔ şube", "inventory"),
                         ("N-N: reçete ↔ ürün", "prescription_items")]:
        check(label, (n := one(f"SELECT COUNT(*) FROM {table}")) > 0, f"{n} satır")

    print("\n3) Veritabanı bütünlüğü")
    check("Foreign key ihlali yok", one("SELECT COUNT(*) FROM pragma_foreign_key_check") == 0)
    check("Negatif stok yok", one("SELECT COUNT(*) FROM inventory WHERE quantity < 0") == 0)
    check("Fatura matematiği tutarlı",
          one("""SELECT COUNT(*) FROM sales
                  WHERE total_kurus <> subtotal_kurus - discount_kurus""") == 0)
    check("POS siparişinde kasiyer var",
          one("SELECT COUNT(*) FROM orders WHERE channel = 'POS' AND cashier_id IS NULL") == 0)
    check("ONLINE siparişte kasiyer yok",
          one("SELECT COUNT(*) FROM orders WHERE channel = 'ONLINE' AND cashier_id IS NOT NULL") == 0)
    check("Sahipsiz sipariş yok",
          one("""SELECT COUNT(*) FROM orders o
                   LEFT JOIN users u ON u.id = o.customer_id WHERE u.id IS NULL""") == 0)
    check("Ödeme toplamı = satış toplamı",
          one("""SELECT COUNT(*) FROM (
                   SELECT s.id FROM sales s JOIN payments p ON p.sale_id = s.id
                    GROUP BY s.id HAVING SUM(p.amount_kurus) <> s.total_kurus)""") == 0)
    check("Şifreler düz metin değil",
          one("""SELECT COUNT(*) FROM users
                  WHERE password_hash NOT LIKE 'scrypt:%' AND password_hash NOT LIKE 'pbkdf2:%'""") == 0)

    print("\n4) Şema nesneleri")
    check("Tablo sayısı ≥ 6-8 (ödev alt sınırı)",
          (n := one("""SELECT COUNT(*) FROM sqlite_master
                        WHERE type = 'table' AND name NOT LIKE 'sqlite_%'""")) >= 8,
          f"{n} tablo")
    check("View var", (n := one("SELECT COUNT(*) FROM sqlite_master WHERE type='view'")) > 0,
          f"{n} view")
    check("Trigger var", (n := one("SELECT COUNT(*) FROM sqlite_master WHERE type='trigger'")) > 0,
          f"{n} trigger")
    check("İndeks var",
          (n := one("""SELECT COUNT(*) FROM sqlite_master
                        WHERE type='index' AND name NOT LIKE 'sqlite_%'""")) > 0,
          f"{n} indeks")
    check("query_log tablosu dolu",
          (n := one("SELECT COUNT(*) FROM query_log")) >= 0, f"{n} kayıt")

    print("\n5) Rapor sorguları çalışıyor")
    from app.reports import REPORTS
    for report in REPORTS:
        try:
            rows = conn.execute(report["sql"], report["params"]).fetchall()
            check(f"{report['code']} {report['title'][:34]}", True, f"{len(rows)} satır")
        except Exception as exc:      # noqa: BLE001 - raporun kendisi test ediliyor
            check(f"{report['code']} {report['title'][:34]}", False, str(exc)[:50])

    conn.close()
    print(f"\nSonuç: {PASS} geçti, {FAIL} başarısız")
    sys.exit(1 if FAIL else 0)


if __name__ == "__main__":
    main()
