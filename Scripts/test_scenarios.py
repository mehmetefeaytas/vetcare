"""
Test senaryolarını otomatik çalıştırır ve sonuçları kaydeder.

Ödev şablonu 11. bölüm: "En az 10 test senaryosu hazırlanmalıdır. Her testte
numara, amaç, işlem, beklenen sonuç, gerçekleşen sonuç ve başarılı/başarısız
durumu belirtilmelidir."

Senaryolar `SourceCode/app/business_rules.py` içinde tanımlıdır. Bu betik her
senaryoyu gerçek uygulama üzerinde çalıştırır (Flask test istemcisi) ve
`docs/test_results.json` dosyasına yazar. Arayüzdeki Test Senaryoları ekranı
bu dosyayı okur.

Kullanım:
    python Scripts/test_scenarios.py
"""
from __future__ import annotations

import json
import sys
import traceback
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import ROOT, DB_PATH, bootstrap_path  # noqa: E402

bootstrap_path()

from app import create_app, db                       # noqa: E402
from app.business_rules import TEST_SCENARIOS        # noqa: E402
from app.config import DEMO_PASSWORD                 # noqa: E402

OUTPUT = ROOT / "docs" / "test_results.json"

app = create_app()
app.config.update(TESTING=True)


# ---------------------------------------------------------------------------
# Yardımcılar
# ---------------------------------------------------------------------------
def login(client, email: str):
    return client.post("/login", data={"email": email, "password": DEMO_PASSWORD},
                       follow_redirects=False)


def customer_email() -> str:
    with app.app_context():
        return db.scalar(
            """SELECT u.email FROM users u
                 JOIN user_roles ur ON ur.user_id = u.id
                 JOIN roles r ON r.id = ur.role_id
                WHERE r.code = 'customer' ORDER BY u.id LIMIT 1""", page="test.customer")


# ---------------------------------------------------------------------------
# Senaryo uygulamaları
# ---------------------------------------------------------------------------
def scenario_product_create() -> tuple[bool, str]:
    with app.test_client() as client:
        login(client, "admin@vetcare.com")
        client.post("/admin/urunler/yeni", data={
            "sku": "TST-0001", "name": "Test Ürünü", "category_id": "2",
            "unit": "adet", "price": "99,90", "cost": "50", "is_active": "on",
        }, follow_redirects=True)
    with app.app_context():
        pid = db.scalar("SELECT id FROM products WHERE sku = 'TST-0001'", page="test.p1")
        if pid is None:
            return False, "Ürün kaydedilmedi"
        stock_rows = db.scalar(
            "SELECT COUNT(*) FROM inventory WHERE product_id = ?", (pid,), page="test.p1b")
        branches = db.scalar("SELECT COUNT(*) FROM branches", page="test.p1c")
        db.execute("DELETE FROM inventory WHERE product_id = ?", (pid,), page="test.cleanup")
        db.execute("DELETE FROM products WHERE id = ?", (pid,), page="test.cleanup")
    ok = stock_rows == branches
    return ok, f"Ürün eklendi (id={pid}), {stock_rows}/{branches} şubede stok satırı"


def scenario_product_update() -> tuple[bool, str]:
    with app.app_context():
        pid = db.scalar("SELECT id FROM products ORDER BY id LIMIT 1", page="test.p2")
        old_price = db.scalar("SELECT price_kurus FROM products WHERE id = ?", (pid,), page="test.p2b")
        old_name = db.scalar("SELECT name FROM products WHERE id = ?", (pid,), page="test.p2c")
        old_sku = db.scalar("SELECT sku FROM products WHERE id = ?", (pid,), page="test.p2d")
        old_cat = db.scalar("SELECT category_id FROM products WHERE id = ?", (pid,), page="test.p2e")

    with app.test_client() as client:
        login(client, "admin@vetcare.com")
        client.post(f"/admin/urunler/{pid}/duzenle", data={
            "sku": old_sku, "name": old_name, "category_id": str(old_cat),
            "unit": "adet", "price": "777,77", "cost": "100", "is_active": "on",
        }, follow_redirects=True)

    with app.app_context():
        new_price = db.scalar("SELECT price_kurus FROM products WHERE id = ?", (pid,), page="test.p2f")
        db.execute("UPDATE products SET price_kurus = ? WHERE id = ?",
                   (old_price, pid), page="test.p2restore")
    ok = new_price == 77777
    return ok, f"Fiyat {old_price} → {new_price} kuruş olarak güncellendi"


def scenario_product_delete_restrict() -> tuple[bool, str]:
    with app.app_context():
        pid = db.scalar(
            """SELECT p.id FROM products p
                 JOIN order_items oi ON oi.product_id = p.id LIMIT 1""", page="test.p3")
        # Test önceki çalıştırmadan etkilenmesin: ürünü aktif duruma getir
        db.execute("UPDATE products SET is_active = 1 WHERE id = ?", (pid,),
                   page="test.p3prep")
        before = 1

    with app.test_client() as client:
        login(client, "admin@vetcare.com")
        client.post(f"/admin/urunler/{pid}/sil", follow_redirects=True)

    with app.app_context():
        still = db.scalar("SELECT COUNT(*) FROM products WHERE id = ?", (pid,), page="test.p3c")
        after = db.scalar("SELECT is_active FROM products WHERE id = ?", (pid,), page="test.p3d")
        db.execute("UPDATE products SET is_active = ? WHERE id = ?", (before, pid),
                   page="test.p3restore")
    ok = still == 1 and after == 0
    return ok, f"Ürün silinmedi (satır duruyor), is_active {before} → {after}"


def scenario_duplicate_email() -> tuple[bool, str]:
    with app.test_client() as client:
        response = client.post("/register", data={
            "full_name": "Tekrar Test", "email": "admin@vetcare.com",
            "password": "Test1234", "password2": "Test1234",
        }, follow_redirects=True)
    ok = response.status_code == 400
    return ok, f"HTTP {response.status_code} — kayıt reddedildi"


def scenario_stock_negative_blocked() -> tuple[bool, str]:
    import sqlite3
    with app.app_context():
        row = db.fetch_one(
            """SELECT product_id, branch_id, quantity FROM inventory
                WHERE quantity > 0 ORDER BY quantity LIMIT 1""", page="test.p5")
        pid, bid, qty = row["product_id"], row["branch_id"], row["quantity"]
        try:
            with db.transaction():
                oid = db.execute(
                    """INSERT INTO orders (order_no, customer_id, branch_id, channel, status)
                       VALUES ('TEST-NEG', 1, ?, 'ONLINE', 'PAID')""",
                    (bid,), page="test.p5order")
                db.execute(
                    """INSERT INTO order_items (order_id, product_id, quantity, unit_price_kurus)
                       VALUES (?, ?, ?, 100)""",
                    (oid, pid, qty + 100), page="test.p5item")
            ok = False
            detail = "Stok aşımına izin verildi (!)"
        except sqlite3.IntegrityError as exc:
            ok = "quantity >= 0" in str(exc)
            detail = f"Reddedildi: {exc}"
        db.execute("DELETE FROM orders WHERE order_no = 'TEST-NEG'", page="test.p5clean")
        after = db.scalar(
            "SELECT quantity FROM inventory WHERE product_id = ? AND branch_id = ?",
            (pid, bid), page="test.p5after")
    return ok, f"{detail} · stok değişmedi ({after})"


def scenario_category_filter() -> tuple[bool, str]:
    with app.test_client() as client:
        response = client.get("/?kategori=1")
    body = response.data.decode()
    ok = response.status_code == 200 and "product-card" in body
    return ok, f"Kategori filtreli vitrin 200, {body.count('product-card')} ürün kartı"


def scenario_date_range_filter() -> tuple[bool, str]:
    from app.sql_queries import get_query
    item = get_query(59)
    with app.app_context():
        rows = db.fetch_all(item["sql"], ("2020-01-01", "2030-12-31"), page="test.p7")
    return len(rows) > 0, f"Tarih aralığı sorgusu {len(rows)} sipariş döndürdü"


def scenario_query_correlated() -> tuple[bool, str]:
    from app.sql_queries import get_query
    item = get_query(41)
    with app.app_context():
        rows = db.fetch_all(item["sql"], page="test.p8")
    return len(rows) > 0, f"Korelasyonlu alt sorgu {len(rows)} kategori-ürün çifti döndürdü"


def scenario_query_window() -> tuple[bool, str]:
    from app.sql_queries import get_query
    item = get_query(51)
    with app.app_context():
        rows = db.fetch_all(item["sql"], page="test.p9")
    per_cat: dict[str, int] = {}
    for row in rows:
        per_cat[row["kategori"]] = per_cat.get(row["kategori"], 0) + 1
    ok = bool(rows) and all(v <= 3 for v in per_cat.values())
    return ok, f"{len(rows)} satır, kategori başına en fazla {max(per_cat.values()) if per_cat else 0}"


def scenario_report_monthly() -> tuple[bool, str]:
    from app.reports import get_report
    report = get_report("r03_aylik_satis_ozeti")
    with app.app_context():
        row = db.fetch_one(report["sql"], page="test.p10")
    ok = row is not None and row["Satış Adedi"] is not None
    return ok, f"Bu ay {row['Satış Adedi']} satış, {row['Toplam Ciro (TL)']} TL ciro"


def scenario_authz_admin_blocked() -> tuple[bool, str]:
    with app.test_client() as client:
        login(client, customer_email())
        response = client.get("/admin/", follow_redirects=False)
    return response.status_code == 302, f"HTTP {response.status_code} (yönlendirme)"


def scenario_authz_order_blocked() -> tuple[bool, str]:
    email = customer_email()
    with app.app_context():
        other = db.scalar(
            """SELECT o.id FROM orders o
                WHERE o.customer_id <> (SELECT id FROM users WHERE email = ?) LIMIT 1""",
            (email,), page="test.p12")
    with app.test_client() as client:
        login(client, email)
        response = client.get(f"/siparislerim/{other}")
    return response.status_code == 404, f"Başka müşterinin siparişi → HTTP {response.status_code}"


def scenario_injection_blocked() -> tuple[bool, str]:
    with app.test_client() as client:
        response = client.get("/", query_string={"q": "' OR '1'='1"})
    with app.app_context():
        users = db.scalar("SELECT COUNT(*) FROM users", page="test.p13")
    ok = response.status_code == 200 and b"product-card" not in response.data and users > 0
    return ok, f"Arama 200, sonuç yok, users tablosu sağlam ({users} satır)"


def scenario_empty_result() -> tuple[bool, str]:
    with app.test_client() as client:
        response = client.get("/", query_string={"q": "zzzz-olmayan-urun"})
    body = response.data.decode()
    ok = response.status_code == 200 and "bulunamadı" in body
    return ok, "Boş durum mesajı gösterildi"


def scenario_invalid_price() -> tuple[bool, str]:
    with app.test_client() as client:
        login(client, "admin@vetcare.com")
        client.post("/admin/urunler/yeni", data={
            "sku": "TST-NEG", "name": "Negatif Fiyat", "category_id": "2",
            "unit": "adet", "price": "-50", "cost": "10", "is_active": "on",
        }, follow_redirects=True)
    with app.app_context():
        count = db.scalar("SELECT COUNT(*) FROM products WHERE sku = 'TST-NEG'",
                          page="test.p15")
    return count == 0, "Negatif fiyatlı kayıt oluşmadı"


def scenario_checkout_flow() -> tuple[bool, str]:
    email = customer_email()
    with app.test_client() as client:
        login(client, email)
        client.post("/sepet/ekle", data={"product_id": "1", "quantity": "1"})
        with app.app_context():
            before = db.scalar(
                """SELECT COUNT(*) FROM orders
                    WHERE customer_id = (SELECT id FROM users WHERE email = ?)""",
                (email,), page="test.p16a")
        response = client.post("/siparis-ver", data={
            "branch_id": "1", "payment_method": "CARD"}, follow_redirects=False)
        with app.app_context():
            after = db.scalar(
                """SELECT COUNT(*) FROM orders
                    WHERE customer_id = (SELECT id FROM users WHERE email = ?)""",
                (email,), page="test.p16b")
    ok = response.status_code == 302 and after == before + 1
    return ok, f"Sipariş sayısı {before} → {after} (HTTP {response.status_code})"


def scenario_pos_sale() -> tuple[bool, str]:
    """POS satışı — kasiyerin şubesinde stoğu olan bir ürün seçilir.

    Sabit ürün id'si kullanılırsa önceki testlerin stok düşürmesi yüzünden
    satış reddedilebilir; bu yüzden stoğu yeterli bir ürün sorgulanır.
    """
    with app.app_context():
        customer = db.scalar(
            """SELECT u.id FROM users u
                 JOIN user_roles ur ON ur.user_id = u.id
                 JOIN roles r ON r.id = ur.role_id
                WHERE r.code = 'customer' LIMIT 1""", page="test.p17c")
        # kasiyer1'in şube stoğunda en az 3 adet bulunan bir ürün
        product = db.scalar(
            """SELECT i.product_id FROM inventory i
                 JOIN cashiers c ON c.branch_id = i.branch_id
                 JOIN users u ON u.id = c.user_id
                WHERE u.email = 'kasiyer1@vetcare.com' AND i.quantity >= 3
                ORDER BY i.quantity DESC LIMIT 1""", page="test.p17p")
        if product is None:
            return False, "Kasiyer şubesinde stoğu olan ürün bulunamadı"
        before = db.scalar("SELECT COUNT(*) FROM orders WHERE channel = 'POS'",
                           page="test.p17a")
    with app.test_client() as client:
        login(client, "kasiyer1@vetcare.com")
        client.post("/pos/ekle", data={"product_id": str(product)})
        client.post("/pos/satis", data={
            "customer_id": str(customer), "method": "CASH", "discount": "0"},
            follow_redirects=True)
    with app.app_context():
        after = db.scalar("SELECT COUNT(*) FROM orders WHERE channel = 'POS'",
                          page="test.p17b")
    return after == before + 1, f"POS sipariş sayısı {before} → {after} (ürün {product})"


def scenario_order_status_update() -> tuple[bool, str]:
    with app.app_context():
        oid = db.scalar("SELECT id FROM orders ORDER BY id LIMIT 1", page="test.p18")
        before = db.scalar("SELECT status FROM orders WHERE id = ?", (oid,), page="test.p18b")
    with app.test_client() as client:
        login(client, "admin@vetcare.com")
        client.post(f"/admin/siparisler/{oid}/durum", data={"status": "COMPLETED"},
                    follow_redirects=True)
    with app.app_context():
        after = db.scalar("SELECT status FROM orders WHERE id = ?", (oid,), page="test.p18c")
        logged = db.scalar(
            """SELECT COUNT(*) FROM query_log
                WHERE statement_type = 'UPDATE' AND sql_text LIKE '%UPDATE orders%'""",
            page="test.p18d")
    return after == "COMPLETED", f"Durum {before} → {after}, UPDATE günlükte ({logged} kayıt)"


def scenario_chart_empty_safe() -> tuple[bool, str]:
    from app.charts import build_chart
    result = build_chart({"type": "bar", "label": 0, "value": 1}, ["a", "b"], [])
    return result is None, "Boş veri kümesinde grafik üretilmedi (None)"


def scenario_fk_integrity() -> tuple[bool, str]:
    import sqlite3
    with app.app_context():
        try:
            db.execute(
                """INSERT INTO products (sku, name, category_id, price_kurus, cost_kurus)
                   VALUES ('TST-FK', 'FK Test', 99999, 100, 50)""", page="test.p20")
            db.execute("DELETE FROM products WHERE sku = 'TST-FK'", page="test.p20clean")
            return False, "FK kısıtı uygulanmadı (!)"
        except sqlite3.IntegrityError as exc:
            return "FOREIGN KEY" in str(exc), f"Reddedildi: {exc}"


CHECKS = {
    "product_create": scenario_product_create,
    "product_update": scenario_product_update,
    "product_delete_restrict": scenario_product_delete_restrict,
    "duplicate_email": scenario_duplicate_email,
    "stock_negative_blocked": scenario_stock_negative_blocked,
    "category_filter": scenario_category_filter,
    "date_range_filter": scenario_date_range_filter,
    "query_correlated": scenario_query_correlated,
    "query_window": scenario_query_window,
    "report_monthly": scenario_report_monthly,
    "authz_admin_blocked": scenario_authz_admin_blocked,
    "authz_order_blocked": scenario_authz_order_blocked,
    "injection_blocked": scenario_injection_blocked,
    "empty_result": scenario_empty_result,
    "invalid_price": scenario_invalid_price,
    "checkout_flow": scenario_checkout_flow,
    "pos_sale": scenario_pos_sale,
    "order_status_update": scenario_order_status_update,
    "chart_empty_safe": scenario_chart_empty_safe,
    "fk_integrity": scenario_fk_integrity,
}


def main() -> None:
    if not DB_PATH.exists():
        sys.exit(f"Veritabanı yok: {DB_PATH}\nÖnce init_db.py ve seed.py çalıştırın.")

    results = []
    passed = 0
    for scenario in TEST_SCENARIOS:
        func = CHECKS.get(scenario["check"])
        if func is None:
            results.append({**scenario, "actual": "Test fonksiyonu bulunamadı",
                            "ok": False, "status": "BAŞARISIZ"})
            continue
        try:
            ok, actual = func()
        except Exception as exc:                       # noqa: BLE001
            ok = False
            actual = f"Hata: {exc}"
            traceback.print_exc()
        passed += 1 if ok else 0
        results.append({**scenario, "actual": actual, "ok": ok,
                        "status": "BAŞARILI" if ok else "BAŞARISIZ"})
        print(f"  {'✓' if ok else '✗'} #{scenario['no']:>2} "
              f"{scenario['goal'][:40]:<42} {actual[:70]}")

    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps({
        "generated_at": datetime.now().isoformat(timespec="seconds"),
        "total": len(results),
        "passed": passed,
        "failed": len(results) - passed,
        "results": results,
    }, ensure_ascii=False, indent=2), encoding="utf-8")

    print(f"\n{passed}/{len(results)} senaryo başarılı")
    print(f"Sonuçlar: {OUTPUT}")
    sys.exit(0 if passed == len(results) else 1)


if __name__ == "__main__":
    main()
