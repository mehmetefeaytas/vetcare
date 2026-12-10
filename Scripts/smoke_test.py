"""
Uçtan uca duman testi (smoke test).

    python Scripts/smoke_test.py

Gerçek HTTP istekleri yerine Flask test istemcisini kullanır; her rol için
giriş yapıp kritik sayfaları gezer, sipariş akışını ve yetki kontrollerini
doğrular. Veritabanını değiştirir (yeni sipariş/satış ekler).
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import DB_PATH, bootstrap_path  # noqa: E402

bootstrap_path()

from app import create_app   # noqa: E402
from app import db          # noqa: E402

PASS, FAIL = 0, 0


def check(name: str, condition: bool, detail: str = "") -> None:
    global PASS, FAIL
    if condition:
        PASS += 1
        print(f"  ✓ {name}")
    else:
        FAIL += 1
        print(f"  ✗ {name} {detail}")


def login(client, email, password="Vetcare123!"):
    return client.post("/login", data={"email": email, "password": password},
                       follow_redirects=False)


def main() -> None:
    app = create_app()
    app.config.update(TESTING=True)
    print(f"Veritabanı: {DB_PATH}\n")

    # ---------------------------------------------------------------- anonim
    print("Anonim ziyaretçi")
    with app.test_client() as c:
        check("ana sayfa 200", c.get("/").status_code == 200)
        check("katalog arama", c.get("/?q=kedi").status_code == 200)
        check("kategori filtresi", c.get("/?kategori=1").status_code == 200)
        check("ürün detayı", c.get("/urun/1").status_code == 200)
        check("sepet boş", c.get("/sepet").status_code == 200)
        r = c.get("/admin/", follow_redirects=False)
        check("anonim admin'e giremez", r.status_code == 302, str(r.status_code))

    # ---------------------------------------------------------------- müşteri
    print("\nMüşteri akışı")
    with app.test_client() as c:
        r = login(c, "ayse.yilmaz@ornek.com")
        check("müşteri girişi", r.status_code == 302, str(r.status_code))
        check("sepete ekleme", c.post("/sepet/ekle", data={"product_id": "1"}).status_code == 302)
        check("sepet sayfası", c.get("/sepet").status_code == 200)
        check("ödemeye geçiş", c.get("/siparis-ver").status_code == 200)

        r = c.post("/siparis-ver", data={"branch_id": "1", "payment_method": "CARD",
                                         "notes": "demo sipariş"})
        check("sipariş oluşturma", r.status_code == 302, str(r.status_code))
        check("siparişlerim", c.get("/siparislerim").status_code == 200)
        check("hayvan kayıtları", c.get("/hayvanlarim").status_code == 200)

        # Başka müşterinin siparişine erişim engellenmeli
        with app.app_context():
            other = db.scalar(
                """SELECT o.id FROM orders o
                    WHERE o.customer_id <> (SELECT id FROM users WHERE email = ?)
                    LIMIT 1""", ("ayse.yilmaz@ornek.com",))
        r = c.get(f"/siparislerim/{other}")
        check("başka müşterinin siparişi 404", r.status_code == 404, str(r.status_code))

        r = c.get("/admin/", follow_redirects=False)
        check("müşteri admin'e giremez", r.status_code == 302, str(r.status_code))
        r = c.get("/pos", follow_redirects=False)
        check("müşteri POS'a giremez", r.status_code == 302, str(r.status_code))

    # ---------------------------------------------------------------- admin
    print("\nYönetici paneli")
    with app.test_client() as c:
        r = login(c, "admin@vetcare.com")
        check("admin girişi", r.status_code == 302, str(r.status_code))
        for path in ["/admin/", "/admin/urunler", "/admin/urunler/yeni",
                     "/admin/urunler/1/duzenle", "/admin/kategoriler", "/admin/stok",
                     "/admin/tedarikciler", "/admin/kullanicilar", "/admin/siparisler",
                     "/admin/siparisler/1", "/admin/hayvanlar", "/admin/randevular",
                     "/admin/raporlar", "/admin/sql-gunlugu", "/admin/sql-gunlugu.csv"]:
            r = c.get(path)
            check(f"GET {path}", r.status_code == 200, str(r.status_code))

        for key in ["r01_en_cok_satan_urun", "r02_en_cok_alan_musteri",
                    "r03_aylik_satis_ozeti", "r04_kasiyer_performansi",
                    "r05_kategori_en_cok_satan", "r06_sube_ciro_karsilastirma",
                    "r07_kritik_stok", "r08_en_karli_urunler",
                    "r09_odeme_yontemleri", "r10_asi_gecikenler"]:
            r = c.get(f"/admin/raporlar/{key}")
            check(f"rapor {key[:3]}", r.status_code == 200, str(r.status_code))
            r = c.get(f"/admin/raporlar/{key}/csv")
            check(f"rapor {key[:3]} CSV", r.status_code == 200 and b";" in r.data)

        # Ürün CRUD
        r = c.post("/admin/urunler/yeni", data={
            "sku": "TEST-999", "name": "Test Ürünü", "category_id": "1",
            "unit": "adet", "price": "123,45", "cost": "100", "is_active": "on",
        }, follow_redirects=True)
        check("ürün ekleme", r.status_code == 200, str(r.status_code))
        with app.app_context():
            pid = db.scalar("SELECT id FROM products WHERE sku = 'TEST-999'")
        check("ürün veritabanında", pid is not None)

        # Regresyon: yeni ürün her şubede stok satırıyla birlikte açılmalı.
        # (lastrowid log INSERT'inden önce yakalanmazsa FK hatası veriyordu.)
        with app.app_context():
            branch_rows = db.scalar(
                "SELECT COUNT(*) FROM inventory WHERE product_id = ?", (pid,))
            branch_total = db.scalar("SELECT COUNT(*) FROM branches")
        check("yeni ürün tüm şubelerde stoklandı",
              branch_rows == branch_total, f"{branch_rows}/{branch_total}")

        r = c.post(f"/admin/urunler/{pid}/duzenle", data={
            "sku": "TEST-999", "name": "Test Ürünü v2", "category_id": "1",
            "unit": "adet", "price": "150", "cost": "100", "is_active": "on",
        }, follow_redirects=True)
        with app.app_context():
            name = db.scalar("SELECT name FROM products WHERE id = ?", (pid,))
        check("ürün güncelleme", name == "Test Ürünü v2", str(name))

        r = c.post(f"/admin/urunler/{pid}/sil", follow_redirects=True)
        with app.app_context():
            exists = db.scalar("SELECT COUNT(*) FROM products WHERE id = ?", (pid,))
        check("ürün silme", exists == 0)

        # Stok güncelleme
        r = c.post("/admin/stok", data={"product_id": "1", "branch_id": "1",
                                        "quantity": "77", "reorder_level": "10"},
                   follow_redirects=True)
        with app.app_context():
            qty = db.scalar("SELECT quantity FROM inventory WHERE product_id = 1 AND branch_id = 1")
        check("stok güncelleme", qty == 77, str(qty))

    # ---------------------------------------------------------------- kasiyer
    print("\nKasiyer (POS)")
    with app.test_client() as c:
        login(c, "kasiyer1@vetcare.com")
        check("POS ekranı", c.get("/pos").status_code == 200)
        check("POS'a ürün ekleme", c.post("/pos/ekle", data={"product_id": "2"}).status_code == 302)
        check("POS sepet güncelleme", c.post("/pos/adet", data={"qty_2": "2"}).status_code == 302)
        with app.app_context():
            customer_id = db.scalar("SELECT id FROM users WHERE email = 'mehmet.kaya@ornek.com'")
        r = c.post("/pos/satis", data={"customer_id": str(customer_id), "method": "CASH",
                                       "discount": "5"}, follow_redirects=True)
        check("POS satışı", r.status_code == 200 and b"tamamland" in r.data, str(r.status_code))
        check("kasiyer admin'e giremez",
              c.get("/admin/", follow_redirects=False).status_code == 302)

    # ---------------------------------------------------------------- veteriner
    print("\nVeteriner")
    with app.test_client() as c:
        login(c, "vet1@vetcare.com")
        check("randevu listesi", c.get("/vet").status_code == 200)
        with app.app_context():
            appt = db.scalar(
                "SELECT a.id FROM appointments a JOIN users u ON u.id = a.vet_id "
                "WHERE u.email = 'vet1@vetcare.com' LIMIT 1")
        check("randevu detayı", c.get(f"/vet/randevu/{appt}").status_code == 200)

    # ---------------------------------------------------------------- SQL günlüğü
    print("\nSQL günlüğü")
    with app.app_context():
        total = db.scalar("SELECT COUNT(*) FROM query_log")
        inserts = db.scalar("SELECT COUNT(*) FROM query_log WHERE statement_type = 'INSERT'")
        selects = db.scalar("SELECT COUNT(*) FROM query_log WHERE statement_type = 'SELECT'")
        masked = db.scalar("SELECT COUNT(*) FROM query_log WHERE params_json = '\"***\"'")
        page_count = db.scalar("SELECT COUNT(*) FROM query_log WHERE page IS NOT NULL")
    check("günlük kayıtları yazılıyor", total > 50, str(total))
    check("INSERT kaydı var", inserts > 0, str(inserts))
    check("SELECT kaydı var", selects > 0, str(selects))
    check("şifre parametreleri maskeli", masked > 0, str(masked))
    check("kayıtlar sayfa etiketli", page_count > 0, str(page_count))

    print(f"\nSonuç: {PASS} geçti, {FAIL} başarısız")
    sys.exit(1 if FAIL else 0)


if __name__ == "__main__":
    main()
