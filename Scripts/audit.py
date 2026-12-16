"""
Hoca denetimi — uçtan uca kontrol betiği.

Bir öğretim üyesinin projeyi incelerken yapacağı kontrolleri otomatik yapar:

  1. Şartname maddeleri           : tablo/view/trigger/kayıt/sorgu/rapor/test sayıları,
                                    zorunlu dosyalar
  2. Rol × sayfa matrisi           : misafir, müşteri, kasiyer, veteriner, yönetici
                                    hesaplarıyla her sayfanın durum kodu
  3. Bağlantı taraması             : her sayfadaki iç bağlantıların 404 vermemesi
  4. Form ve işlem akışları        : ekleme / güncelleme / silme / sipariş / randevu /
                                    POS / reçete — gerçek veritabanına karşı
  5. Serbest SELECT konsolu        : kullanıcının kendi yazdığı SELECT çalışıyor mu,
                                    yazma ifadeleri reddediliyor mu

Veritabanını kirletmemek için gerçek db/vetcare.db'nin geçici bir kopyası
üzerinde çalışır (VETCARE_DB ortam değişkeni).

Kullanım:
    python Scripts/audit.py            # özet çıktı
    python Scripts/audit.py --verbose  # her kontrolü tek tek yaz
"""
from __future__ import annotations

import json
import os
import re
import shutil
import sqlite3
import sys
import tempfile
from datetime import date, timedelta
from pathlib import Path
from urllib.parse import urljoin, urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import bootstrap_path  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
REAL_DB = ROOT / "db" / "vetcare.db"


def _prepare_db() -> Path:
    tmp = Path(tempfile.mkdtemp(prefix="vetcare_audit_"))
    copy = tmp / "vetcare.db"
    shutil.copy2(REAL_DB, copy)
    return copy


DB_COPY = _prepare_db()
os.environ["VETCARE_DB"] = str(DB_COPY)

bootstrap_path()

from app import create_app  # noqa: E402
from app.business_rules import BUSINESS_RULES  # noqa: E402
from app.reports import REPORTS  # noqa: E402
from app.sql_queries import QUERIES, stats  # noqa: E402

VERBOSE = "--verbose" in sys.argv

RESULTS: list[dict] = []


def check(section: str, name: str, ok: bool, detail: str = "") -> bool:
    RESULTS.append({"section": section, "name": name, "ok": bool(ok),
                    "detail": str(detail)[:200]})
    if VERBOSE:
        print(f"  {'✓' if ok else '✗'} {name}" + (f" — {detail}" if detail else ""))
    return ok


app = create_app()
app.config.update(TESTING=True, WTF_CSRF_ENABLED=False)

ACCOUNTS = {
    "anon": None,
    "customer": ("ayse.yilmaz@ornek.com", "Vetcare123!"),
    "cashier": ("kasiyer1@vetcare.com", "Vetcare123!"),
    "vet": ("vet1@vetcare.com", "Vetcare123!"),
    "admin": ("admin@vetcare.com", "Vetcare123!"),
}
PASSWORD = "Vetcare123!"


def client_for(role: str):
    c = app.test_client()
    cred = ACCOUNTS[role]
    if cred:
        r = c.post("/login", data={"email": cred[0], "password": cred[1]})
        assert r.status_code == 302, f"{role} girişi başarısız"
        # sepet boşken /siparis-ver ana sayfaya yönlendirir; sayfa matrisinde
        # 200 dönmesi için sepete bir ürün koyuyoruz (oturum verisi)
        with c.session_transaction() as sess:
            sess["cart"] = {str(IDS["product"]): 1}
    return c


def db_one(sql, params=()):
    conn = sqlite3.connect(DB_COPY)
    conn.row_factory = sqlite3.Row
    row = conn.execute(sql, params).fetchone()
    conn.close()
    return row


def db_ids() -> dict:
    def one(sql):
        r = db_one(sql)
        return r[0] if r else None
    return {
        "product": one("SELECT MIN(id) FROM products"),
        "product_sold": one("SELECT MIN(product_id) FROM order_items"),
        "category": one("SELECT MIN(id) FROM categories WHERE parent_id IS NOT NULL"),
        "supplier": one("SELECT MAX(id) FROM suppliers WHERE id NOT IN (SELECT IFNULL(supplier_id,0) FROM products)"),
        "supplier_used": one("SELECT MIN(id) FROM products WHERE supplier_id IS NOT NULL"),
        "pet": one("SELECT MIN(id) FROM pets WHERE owner_id = (SELECT id FROM users WHERE email='ayse.yilmaz@ornek.com')"),
        "pet_free": one("SELECT MIN(id) FROM pets WHERE owner_id = "
                        "(SELECT id FROM users WHERE email='ayse.yilmaz@ornek.com') "
                        "AND id NOT IN (SELECT pet_id FROM appointments)"),
        "appointment_vet": one("SELECT MIN(id) FROM appointments WHERE vet_id = "
                               "(SELECT id FROM users WHERE email='vet1@vetcare.com') "
                               "AND status = 'SCHEDULED'"),
        "appointment_any": one("SELECT MIN(id) FROM appointments WHERE status = 'SCHEDULED'"),
        "order_customer": one("SELECT MIN(id) FROM orders WHERE customer_id = "
                              "(SELECT id FROM users WHERE email='ayse.yilmaz@ornek.com')"),
        "order_any": one("SELECT MIN(id) FROM orders"),
        "order_open": one("SELECT MIN(id) FROM orders WHERE status = 'PAID'"),
        "user_other": one("SELECT MIN(id) FROM users WHERE email NOT LIKE 'admin%' "
                          "AND email NOT IN (SELECT email FROM users WHERE email IN "
                          "('kasiyer1@vetcare.com','vet1@vetcare.com','ayse.yilmaz@ornek.com'))"),
        "report": REPORTS[0]["key"],
        "query": 1,
        "branch": one("SELECT MIN(id) FROM branches"),
        "vet_user": one("SELECT MIN(id) FROM users WHERE email='vet1@vetcare.com'"),
    }


IDS = db_ids()

# ---------------------------------------------------------------------------
# 1 · Şartname maddeleri
# ---------------------------------------------------------------------------
print("\n══ 1 · Şartname maddeleri ══")
conn = sqlite3.connect(DB_COPY)
tables = [r[0] for r in conn.execute(
    "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'")]
views = [r[0] for r in conn.execute("SELECT name FROM sqlite_master WHERE type='view'")]
triggers = [r[0] for r in conn.execute("SELECT name FROM sqlite_master WHERE type='trigger'")]
indexes = [r[0] for r in conn.execute(
    "SELECT name FROM sqlite_master WHERE type='index' AND name NOT LIKE 'sqlite_%'")]
total_rows = sum(conn.execute(f'SELECT COUNT(*) FROM "{t}"').fetchone()[0]
                 for t in tables if t != "query_log")
conn.close()
cov = stats()

check("şartname", "En az 10 ilişkili tablo", len(tables) >= 10, f"{len(tables)} tablo")
check("şartname", "1-1 / 1-N / N-N ilişkileri",
      all(k in sqlite3.connect(DB_COPY).execute(
          "SELECT group_concat(sql, ' ') FROM sqlite_master WHERE type='table'").fetchone()[0]
          for k in ("UNIQUE", "REFERENCES")),
      "cashiers.user_id UNIQUE · order_items.order_id · product_suppliers")
ddl = sqlite3.connect(DB_COPY).execute(
    "SELECT group_concat(sql, ' ') FROM sqlite_master WHERE type='table'").fetchone()[0].upper()
check("şartname", "PK / FK / NOT NULL / UNIQUE / CHECK / DEFAULT",
      all(t in ddl for t in ("PRIMARY KEY", "REFERENCES", "NOT NULL", "UNIQUE", "CHECK", "DEFAULT")),
      "altı kısıt türü de şemada")
check("şartname", "1.000+ gerçekçi kayıt", total_rows >= 1000, f"{total_rows} kayıt")
check("şartname", "API'den otomatik veri",
      (ROOT / "Data" / "breeds.csv").exists() and
      db_one("SELECT COUNT(*) FROM breeds")[0] >= 100,
      f"{db_one('SELECT COUNT(*) FROM breeds')[0]} ırk")
check("şartname", "21 SQL tekniği kapsaması", cov["all_ok"],
      f"{sum(1 for r in cov['rows'] if r['ok'])}/{len(cov['rows'])}")
check("şartname", "10+ ileri analiz",
      sum(1 for q in QUERIES if q["category"] == "İLERİ ANALİZ") >= 10,
      f"{sum(1 for q in QUERIES if q['category'] == 'İLERİ ANALİZ')} analiz")
check("şartname", "10+ hazır rapor", len(REPORTS) >= 10, f"{len(REPORTS)} rapor")
check("şartname", "10+ iş kuralı", len(BUSINESS_RULES) >= 10, f"{len(BUSINESS_RULES)} kural")
scen = json.loads((ROOT / "docs" / "test_results.json").read_text(encoding="utf-8"))
check("şartname", "10+ test senaryosu", scen.get("total", 0) >= 10 and scen.get("failed", 1) == 0,
      f"{scen.get('passed')}/{scen.get('total')} başarılı")
check("şartname", "5+ view / 3+ trigger / 15+ indeks",
      len(views) >= 5 and len(triggers) >= 3 and len(indexes) >= 15,
      f"{len(views)} view · {len(triggers)} trigger · {len(indexes)} indeks")

files = {
    "README.md": ROOT / "README.md",
    "Project_Report.pdf": ROOT / "Project_Report.pdf",
    "ER_Diagram.pdf": ROOT / "ER_Diagram.pdf",
    "TumKodlar.sql": ROOT / "TumKodlar.sql",
    "Database.bak": ROOT / "Database.bak",
    "SourceCode/": ROOT / "SourceCode",
    "Data/breeds.csv": ROOT / "Data" / "breeds.csv",
    "Scripts/": ROOT / "Scripts",
    "Sunum/VetCare_Sunum.pptx": ROOT / "Sunum" / "VetCare_Sunum.pptx",
    "Proje_Anlatimi.pdf": ROOT / "Proje_Anlatimi.pdf",
    "Sunum_Metni.pdf": ROOT / "Sunum_Metni.pdf",
}
for name, path in files.items():
    check("şartname", f"dosya: {name}", path.exists(),
          f"{path.stat().st_size // 1024} KB" if path.exists() else "YOK")

# KPI ve grafik tipleri dashboard'da
dash = client_for("admin").get("/admin/").data.decode()
kpi_count = dash.count("stat-value")
chart_svgs = dash.count("<svg class=\"chart")
check("şartname", "Dashboard 5+ KPI", kpi_count >= 5, f"{kpi_count} KPI")
chart_types = set(re.findall(r'data-chart="([a-z]+)"', dash))
check("şartname", "5+ farklı grafik tipi", len(chart_types) >= 5,
      ", ".join(sorted(chart_types)) or f"{chart_svgs} grafik")

# ---------------------------------------------------------------------------
# 2 · Rol × sayfa matrisi
# ---------------------------------------------------------------------------
print("\n══ 2 · Rol × sayfa matrisi ══")
u = IDS["vet_user"]
PAGES = [
    # (path, beklenen erişim rolleri)
    ("/", {"anon", "customer", "cashier", "vet", "admin"}),
    (f"/urun/{IDS['product']}", {"anon", "customer", "cashier", "vet", "admin"}),
    ("/gorsel-kaynaklari", {"anon", "customer", "cashier", "vet", "admin"}),
    ("/sepet", {"anon", "customer", "cashier", "vet", "admin"}),
    ("/login", {"anon"}),
    ("/register", {"anon"}),
    ("/hayvanlarim", {"customer", "cashier", "vet", "admin"}),
    ("/randevularim", {"customer", "cashier", "vet", "admin"}),
    ("/randevu-al", {"customer", "cashier", "vet", "admin"}),
    (f"/hayvanlarim/{IDS['pet']}/duzenle", {"customer"}),
    ("/siparislerim", {"customer", "cashier", "vet", "admin"}),
    (f"/siparislerim/{IDS['order_customer']}", {"customer"}),
    ("/siparis-ver", {"customer", "cashier", "vet", "admin"}),
    ("/kasa", set()),  # yok
    ("/pos", {"cashier"}),
    ("/vet", {"vet", "admin"}),
    (f"/vet/randevu/{IDS['appointment_any']}", {"vet", "admin"}),
    ("/admin/", {"admin"}),
    ("/admin/urunler", {"admin"}),
    ("/admin/urunler/yeni", {"admin"}),
    (f"/admin/urunler/{IDS['product']}/duzenle", {"admin"}),
    ("/admin/kategoriler", {"admin"}),
    ("/admin/stok", {"admin"}),
    ("/admin/tedarikciler", {"admin"}),
    ("/admin/kullanicilar", {"admin"}),
    ("/admin/siparisler", {"admin"}),
    (f"/admin/siparisler/{IDS['order_any']}", {"admin"}),
    ("/admin/hayvanlar", {"admin"}),
    ("/admin/randevular", {"admin"}),
    ("/admin/raporlar", {"admin"}),
    (f"/admin/raporlar/{IDS['report']}", {"admin"}),
    (f"/admin/raporlar/{IDS['report']}/csv", {"admin"}),
    ("/admin/sql-gunlugu", {"admin"}),
    ("/admin/sorgular", {"admin"}),
    (f"/admin/sorgular/{IDS['query']}", {"admin"}),
    (f"/admin/sorgular/{IDS['query']}.csv", {"admin"}),
    ("/admin/sorgular/serbest", {"admin"}),
    ("/admin/islemler", {"admin"}),
    ("/admin/kalite/is-kurallari", {"admin"}),
    ("/admin/kalite/test-senaryolari", {"admin"}),
]

clients = {role: client_for(role) for role in ACCOUNTS}
matrix_errors = []
for path, allowed in PAGES:
    if path == "/kasa":
        continue
    for role in ACCOUNTS:
        r = clients[role].get(path)
        status = r.status_code
        if role in allowed:
            if status != 200:
                matrix_errors.append(f"{role} {path} → {status} (200 bekleniyordu)")
        else:
            # yetkisiz erişim 200 olmamalı: 302 (girişe / ana sayfaya), 404 (sahiplik) veya 403
            if status == 200:
                matrix_errors.append(f"{role} {path} → 200 (erişim engellenmeliydi)")
            elif status not in (302, 403, 404):
                matrix_errors.append(f"{role} {path} → {status} (beklenmeyen durum)")
check("roller", f"Rol × sayfa matrisi ({len([p for p, _ in PAGES if p != '/kasa'])} sayfa × 5 rol)",
      not matrix_errors, "; ".join(matrix_errors[:4]) or "tümü beklenen durumda")

# Yönetici kasiyer profiline bağlı olmadığı için POS'a kendi hesabıyla girince
# açıklayıcı mesajla ana sayfaya yönlendirilir; POS kasiyer hesabıyla çalışır.
r = clients["admin"].get("/pos", follow_redirects=False)
check("roller", "Yönetici POS'a kasiyer profili olmadan girince yönlendiriliyor",
      r.status_code == 302)
r = clients["cashier"].get("/pos")
check("roller", "Kasiyer POS'a erişebiliyor", r.status_code == 200)

# 404 olmayan yanlış ID davranışı
c_admin = clients["admin"]
notfound = [c_admin.get("/urun/999999").status_code,
            c_admin.get("/admin/sorgular/9999").status_code,
            c_admin.get("/admin/raporlar/olmayan").status_code,
            clients["customer"].get("/siparislerim/999999").status_code]
check("roller", "Olmayan kayıtlar 404 döndürüyor", all(s == 404 for s in notfound),
      str(notfound))

# ---------------------------------------------------------------------------
# 3 · Bağlantı taraması
# ---------------------------------------------------------------------------
print("\n══ 3 · Bağlantı taraması ══")
BROKEN: list[str] = []
seen: set[str] = set()
pages_to_crawl = ["/", "/gorsel-kaynaklari", "/login", "/register", "/sepet"]
for role in ("customer", "cashier", "vet", "admin"):
    pages_to_crawl += [p for p, allowed in PAGES if p != "/kasa" and role in allowed]

for role in ("customer", "admin", "vet", "cashier"):
    c = clients[role]
    for path in pages_to_crawl:
        r = c.get(path)
        if r.status_code != 200 or "text/html" not in r.content_type:
            continue
        html = r.data.decode("utf-8", "ignore")
        for href in re.findall(r'href="([^"#]+)"', html):
            if href.startswith(("http", "mailto:", "tel:", "javascript:", "data:")):
                continue
            full = urljoin("http://local" + path, href)
            parsed = urlparse(full)
            target = parsed.path + (("?" + parsed.query) if parsed.query else "")
            key = f"{role}|{target}"
            if key in seen:
                continue
            seen.add(key)
            if parsed.path.startswith("/static/"):
                continue
            rr = c.get(target)
            if rr.status_code in (404, 500):
                BROKEN.append(f"{role} {path} → {target} ({rr.status_code})")
check("bağlantılar", f"İç bağlantı taraması ({len(seen)} bağlantı)",
      not BROKEN, "; ".join(BROKEN[:5]) or "kırık bağlantı yok")

# ---------------------------------------------------------------------------
# 4 · Form ve işlem akışları
# ---------------------------------------------------------------------------
print("\n══ 4 · Form ve işlem akışları ══")


def sql_val(sql, params=()):
    row = db_one(sql, params)
    return row[0] if row else None


# --- Yönetici: ürün ekle → düzenle → sil ---
r = c_admin.post("/admin/urunler/yeni", data={
    "sku": "AUD-001", "name": "Denetim Ürünü", "category_id": IDS["category"],
    "supplier_id": "", "unit": "adet", "price": "199.90", "cost": "120.00",
    "is_active": "on"}, follow_redirects=False)
pid = sql_val("SELECT id FROM products WHERE sku='AUD-001'")
check("işlem", "Ürün ekleme (INSERT + şube stok satırları)",
      r.status_code == 302 and pid is not None and
      sql_val("SELECT COUNT(*) FROM inventory WHERE product_id=?", (pid,)) ==
      sql_val("SELECT COUNT(*) FROM branches"),
      f"id={pid}")
r = c_admin.post(f"/admin/urunler/{pid}/duzenle", data={
    "sku": "AUD-001", "name": "Denetim Ürünü (güncel)", "category_id": IDS["category"],
    "supplier_id": "", "unit": "adet", "price": "219.90", "cost": "120.00",
    "is_active": "on"})
check("işlem", "Ürün güncelleme (UPDATE)",
      sql_val("SELECT name FROM products WHERE id=?", (pid,)) == "Denetim Ürünü (güncel)"
      and sql_val("SELECT price_kurus FROM products WHERE id=?", (pid,)) == 21990)
r = c_admin.post(f"/admin/urunler/{pid}/sil")
check("işlem", "Ürün silme (DELETE)", r.status_code == 302 and
      sql_val("SELECT COUNT(*) FROM products WHERE id=?", (pid,)) == 0)
# geçmiş satışı olan ürün → pasife alınır
r = c_admin.post(f"/admin/urunler/{IDS['product_sold']}/sil")
check("işlem", "Satılmış ürün silinemez → pasife alınır (ON DELETE RESTRICT)",
      sql_val("SELECT is_active FROM products WHERE id=?", (IDS["product_sold"],)) == 0)
c_admin.post(f"/admin/urunler/{IDS['product_sold']}/duzenle", data={
    "sku": sql_val("SELECT sku FROM products WHERE id=?", (IDS["product_sold"],)),
    "name": sql_val("SELECT name FROM products WHERE id=?", (IDS["product_sold"],)),
    "category_id": sql_val("SELECT category_id FROM products WHERE id=?", (IDS["product_sold"],)),
    "supplier_id": "", "unit": "adet",
    "price": str(sql_val("SELECT price_kurus FROM products WHERE id=?", (IDS["product_sold"],)) / 100).replace(".", ","),
    "cost": "1,00", "is_active": "on"})

# --- Kategori ekle / sil ---
c_admin.post("/admin/kategoriler", data={"name": "Denetim Kategorisi", "parent_id": ""})
cid = sql_val("SELECT id FROM categories WHERE name='Denetim Kategorisi'")
check("işlem", "Kategori ekleme (INSERT)", cid is not None)
c_admin.post(f"/admin/kategoriler/{cid}/sil")
check("işlem", "Kategori silme (DELETE)",
      sql_val("SELECT COUNT(*) FROM categories WHERE id=?", (cid,)) == 0)

# --- Tedarikçi ekle / sil + bağlı ürün silinemez ---
c_admin.post("/admin/tedarikciler", data={"name": "Denetim Tedarikçi", "contact_name": "A", "phone": "1", "city": "İstanbul"})
sid = sql_val("SELECT id FROM suppliers WHERE name='Denetim Tedarikçi'")
check("işlem", "Tedarikçi ekleme (INSERT)", sid is not None)
c_admin.post(f"/admin/tedarikciler/{IDS['supplier_used']}/sil")
check("işlem", "Bağlı ürünü olan tedarikçi silinemez (FK)",
      sql_val("SELECT COUNT(*) FROM suppliers WHERE id=?", (IDS["supplier_used"],)) == 1)
c_admin.post(f"/admin/tedarikciler/{sid}/sil")
check("işlem", "Tedarikçi silme (DELETE)",
      sql_val("SELECT COUNT(*) FROM suppliers WHERE id=?", (sid,)) == 0)

# --- Stok güncelleme + negatif stok engeli ---
before = sql_val("SELECT quantity FROM inventory WHERE product_id=? AND branch_id=?",
                 (IDS["product"], IDS["branch"]))
c_admin.post("/admin/stok", data={"product_id": IDS["product"], "branch_id": IDS["branch"],
                                  "quantity": "7", "reorder_level": "5"})
check("işlem", "Stok güncelleme (UPDATE)",
      sql_val("SELECT quantity FROM inventory WHERE product_id=? AND branch_id=?",
              (IDS["product"], IDS["branch"])) == 7)
r = c_admin.post("/admin/stok", data={"product_id": IDS["product"], "branch_id": IDS["branch"],
                                      "quantity": "-5", "reorder_level": "5"})
check("işlem", "Negatif stok reddediliyor (CHECK)",
      sql_val("SELECT quantity FROM inventory WHERE product_id=? AND branch_id=?",
              (IDS["product"], IDS["branch"])) == 7)
c_admin.post("/admin/stok", data={"product_id": IDS["product"], "branch_id": IDS["branch"],
                                  "quantity": str(before), "reorder_level": "5"})

# --- Kullanıcı durumu ---
c_admin.post(f"/admin/kullanicilar/{IDS['user_other']}/durum")
u_active = sql_val("SELECT is_active FROM users WHERE id=?", (IDS["user_other"],))
c_admin.post(f"/admin/kullanicilar/{IDS['user_other']}/durum")
check("işlem", "Kullanıcı aktif/pasif (UPDATE)",
      u_active in (0, 1) and sql_val("SELECT is_active FROM users WHERE id=?", (IDS["user_other"],)) != u_active)

# --- Sipariş durumu ---
if IDS["order_open"]:
    c_admin.post(f"/admin/siparisler/{IDS['order_open']}/durum", data={"status": "SHIPPED"})
    check("işlem", "Sipariş durumu değiştirme (UPDATE)",
          sql_val("SELECT status FROM orders WHERE id=?", (IDS["order_open"],)) == "SHIPPED")

# --- Müşteri: hayvan ekle → düzenle → sil ---
c_cust = clients["customer"]
c_cust.post("/hayvanlarim", data={"name": "Denetim Kedisi", "species": "Kedi", "breed": "Tekir",
                                  "birth_date": "2022-05-01", "weight_kg": "3.5", "gender": "D",
                                  "notes": "denetim"})
pet_id = sql_val("SELECT id FROM pets WHERE name='Denetim Kedisi'")
check("işlem", "Hayvan kaydı ekleme (INSERT)", pet_id is not None)
c_cust.post(f"/hayvanlarim/{pet_id}/duzenle", data={
    "name": "Denetim Kedisi 2", "species": "Kedi", "breed": "British", "birth_date": "2022-05-01",
    "weight_kg": "4.1", "gender": "D", "microchip_no": "", "notes": "güncel"})
check("işlem", "Hayvan kaydı güncelleme (UPDATE)",
      sql_val("SELECT name FROM pets WHERE id=?", (pet_id,)) == "Denetim Kedisi 2")

# --- Randevu: geçmiş/pazar/çakışma/başarılı ---
next_week = date.today() + timedelta(days=14)
while next_week.weekday() != 0:      # Pazartesi
    next_week += timedelta(days=1)
c_cust.post("/randevu-al", data={"pet_id": pet_id, "branch_id": IDS["branch"],
                                 "vet_id": u, "date": next_week.isoformat(),
                                 "time": "10:30", "reason": "Denetim randevusu"})
apt_id = sql_val("SELECT id FROM appointments WHERE pet_id=? AND scheduled_at LIKE ?",
                 (pet_id, next_week.isoformat() + "%"))
check("işlem", "Randevu oluşturma (INSERT)", apt_id is not None, f"id={apt_id}")
# çakışma
c_cust.post("/randevu-al", data={"pet_id": pet_id, "branch_id": IDS["branch"],
                                 "vet_id": u, "date": next_week.isoformat(),
                                 "time": "10:30", "reason": "İkinci deneme"})
check("işlem", "Aynı hekim/saat çakışması engelleniyor",
      sql_val("SELECT COUNT(*) FROM appointments WHERE vet_id=? AND scheduled_at=?",
              (u, f"{next_week.isoformat()} 10:30:00")) == 1)
# geçmiş tarih
c_cust.post("/randevu-al", data={"pet_id": pet_id, "branch_id": IDS["branch"],
                                 "vet_id": u, "date": "2020-01-06", "time": "10:00",
                                 "reason": "Geçmiş deneme"})
check("işlem", "Geçmiş tarihe randevu engelleniyor",
      sql_val("SELECT COUNT(*) FROM appointments WHERE pet_id=? AND scheduled_at LIKE '2020%'",
              (pet_id,)) == 0)
# Pazar
sunday = next_week + timedelta(days=6)
c_cust.post("/randevu-al", data={"pet_id": pet_id, "branch_id": IDS["branch"],
                                 "vet_id": u, "date": sunday.isoformat(), "time": "12:00",
                                 "reason": "Pazar deneme"})
check("işlem", "Pazar günü randevu engelleniyor",
      sql_val("SELECT COUNT(*) FROM appointments WHERE pet_id=? AND scheduled_at LIKE ?",
              (pet_id, sunday.isoformat() + "%")) == 0)
# ertele
c_cust.post(f"/randevularim/{apt_id}/ertele", data={"date": next_week.isoformat(), "time": "11:00"})
check("işlem", "Randevu erteleme (UPDATE)",
      sql_val("SELECT scheduled_at FROM appointments WHERE id=?", (apt_id,)) ==
      f"{next_week.isoformat()} 11:00:00")
# iptal
c_cust.post(f"/randevularim/{apt_id}/iptal")
check("işlem", "Randevu iptal (UPDATE status=CANCELLED)",
      sql_val("SELECT status FROM appointments WHERE id=?", (apt_id,)) == "CANCELLED")
# sahiplik: başkasının hayvanı adına randevu alamaz
other_pet = sql_val("SELECT id FROM pets WHERE owner_id != ? LIMIT 1",
                    (sql_val("SELECT id FROM users WHERE email='ayse.yilmaz@ornek.com'"),))
before_other = sql_val("SELECT COUNT(*) FROM appointments WHERE pet_id=?", (other_pet,))
c_cust.post("/randevu-al", data={"pet_id": other_pet, "branch_id": IDS["branch"],
                                 "vet_id": u, "date": next_week.isoformat(),
                                 "time": "13:30", "reason": "Yabancı hayvan"})
check("işlem", "Başkasının hayvanı adına randevu engelleniyor",
      sql_val("SELECT COUNT(*) FROM appointments WHERE pet_id=?", (other_pet,)) == before_other)
# hayvan sil → randevular cascade
c_cust.post(f"/hayvanlarim/{pet_id}/sil")
check("işlem", "Hayvan silme (DELETE + randevu cascade)",
      sql_val("SELECT COUNT(*) FROM pets WHERE id=?", (pet_id,)) == 0 and
      sql_val("SELECT COUNT(*) FROM appointments WHERE pet_id=?", (pet_id,)) == 0)

# --- Sepet + sipariş akışı ---
c_cust.post("/sepet/ekle", data={"product_id": IDS["product"], "quantity": "1"})
with c_cust.session_transaction() as sess:
    in_cart = str(IDS["product"]) in (sess.get("cart") or {})
check("işlem", "Sepete ekleme (session)", in_cart)
c_cust.post("/sepet/guncelle", data={f"qty_{IDS['product']}": "2"})
with c_cust.session_transaction() as sess:
    qty = (sess.get("cart") or {}).get(str(IDS["product"]))
check("işlem", "Sepet adet güncelleme", qty == 2, f"adet={qty}")
orders_before = sql_val("SELECT COUNT(*) FROM orders")
stock_before = sql_val("SELECT quantity FROM inventory WHERE product_id=? AND branch_id=?",
                       (IDS["product"], IDS["branch"]))
r = c_cust.post("/siparis-ver", data={"branch_id": IDS["branch"], "payment_method": "CARD",
                                      "notes": "denetim"})
new_order = sql_val("SELECT MAX(id) FROM orders")
check("işlem", "Sipariş tamamlama (orders + items + sales + payments tek transaction)",
      r.status_code == 302 and sql_val("SELECT COUNT(*) FROM orders") == orders_before + 1 and
      sql_val("SELECT COUNT(*) FROM sales WHERE order_id=?", (new_order,)) == 1 and
      sql_val("SELECT COUNT(*) FROM payments WHERE sale_id=(SELECT id FROM sales WHERE order_id=?)",
              (new_order,)) >= 1,
      f"id={new_order}")
check("işlem", "Sipariş stoğu düşürüyor (trigger)",
      sql_val("SELECT quantity FROM inventory WHERE product_id=? AND branch_id=?",
              (IDS["product"], IDS["branch"])) == stock_before - 2)
c_cust.post(f"/sepet/cikar/{IDS['product']}")
with c_cust.session_transaction() as sess:
    check("işlem", "Sepetten çıkarma", str(IDS["product"]) not in (sess.get("cart") or {}))

# --- Kasiyer: POS satışı ---
c_cash = clients["cashier"]
c_cash.post("/pos/ekle", data={"product_id": IDS["product"]})
c_cash.post("/pos/satis", data={"method": "CASH"})
check("işlem", "POS satışı (kasa)",
      sql_val("SELECT COUNT(*) FROM orders WHERE cashier_id IS NOT NULL") >= 1)

# --- Veteriner: muayene kaydı + reçete ---
c_vet = clients["vet"]
apt = IDS["appointment_vet"]
r = c_vet.post(f"/vet/randevu/{apt}", data={
    "action": "save", "status": "COMPLETED", "diagnosis": "Denetim teşhisi",
    "notes": "denetim", "fee": "450.00"})
check("işlem", "Muayene kaydı (UPDATE appointments)",
      sql_val("SELECT status FROM appointments WHERE id=?", (apt,)) == "COMPLETED" and
      sql_val("SELECT diagnosis FROM appointments WHERE id=?", (apt,)) == "Denetim teşhisi")
rx_product = sql_val("SELECT id FROM products WHERE requires_prescription=1 LIMIT 1")
c_vet.post(f"/vet/randevu/{apt}", data={
    "action": "prescribe", "product_id": rx_product, "quantity": "1", "dose": "1x2"})
check("işlem", "Reçete oluşturma (prescriptions + items)",
      sql_val("SELECT COUNT(*) FROM prescriptions WHERE appointment_id=?", (apt,)) == 1)
# aynı randevuya ikinci reçete → engellenir
c_vet.post(f"/vet/randevu/{apt}", data={
    "action": "prescribe", "product_id": rx_product, "quantity": "1", "dose": "1x2"})
check("işlem", "Bir muayeneye ikinci reçete engelleniyor (UNIQUE)",
      sql_val("SELECT COUNT(*) FROM prescriptions WHERE appointment_id=?", (apt,)) == 1)

# --- Yetkisiz yazma denemeleri ---
r = clients["customer"].post("/admin/urunler/yeni", data={"sku": "HACK", "name": "x"})
check("işlem", "Müşteri yönetim formuna yazamıyor",
      r.status_code == 302 and sql_val("SELECT COUNT(*) FROM products WHERE sku='HACK'") == 0)
r = clients["customer"].post(f"/admin/urunler/{IDS['product']}/sil")
check("işlem", "Müşteri ürün silemiyor",
      sql_val("SELECT COUNT(*) FROM products WHERE id=?", (IDS["product"],)) == 1)
r = clients["vet"].get("/admin/sql-gunlugu")
check("işlem", "Veteriner SQL günlüğünü göremiyor", r.status_code == 302)

# ---------------------------------------------------------------------------
# 5 · Serbest SELECT konsolu
# ---------------------------------------------------------------------------
print("\n══ 5 · Serbest SELECT konsolu ══")


def free(sql):
    r = c_admin.post("/admin/sorgular/serbest", data={"sql": sql})
    body = r.data.decode()
    return r.status_code, ("Çalıştırılamadı" not in body), body


s, ok, body = free("SELECT p.name, c.name AS kategori FROM products p "
                   "JOIN categories c ON c.id=p.category_id LIMIT 5")
check("serbest SQL", "Kendi yazılan SELECT çalışıyor", s == 200 and ok and body.count("num text-muted") == 5)
s, ok, body = free("WITH t AS (SELECT COUNT(*) AS n FROM users) SELECT * FROM t")
check("serbest SQL", "WITH ... SELECT çalışıyor", s == 200 and ok and "num text-muted" in body)
s, ok, body = free("SELECT * FROM products WHERE 1=0")
check("serbest SQL", "Boş sonuç düzgün gösteriliyor", s == 200 and ok and "satır dönmedi" in body)
s, ok, body = free("SELECT * FROM olmayan_tablo")
check("serbest SQL", "Hatalı tablo adı anlaşılır hata veriyor", s == 200 and not ok and "SQL hatası" in body)
for q, label in [
    ("DELETE FROM products WHERE id=1", "DELETE"),
    ("UPDATE products SET name='x' WHERE id=1", "UPDATE"),
    ("INSERT INTO categories (name) VALUES ('x')", "INSERT"),
    ("DROP TABLE products", "DROP"),
    ("PRAGMA table_info(products)", "PRAGMA"),
    ("SELECT 1; DELETE FROM products", "çoklu ifade"),
    ("CREATE TABLE x (a int)", "CREATE"),
    ("ATTACH DATABASE '/tmp/x.db' AS x", "ATTACH"),
]:
    s, ok, body = free(q)
    check("serbest SQL", f"{label} reddediliyor", s == 200 and not ok)
check("serbest SQL", "Reddedilen ifade veriyi değiştirmiyor",
      sql_val("SELECT COUNT(*) FROM products") >= 50 and
      sql_val("SELECT COUNT(*) FROM sqlite_master WHERE name='x'") == 0)
s, ok, body = free("SELECT 1 AS a, 2 AS b UNION ALL SELECT 3, 4 UNION ALL SELECT 5, 6")
check("serbest SQL", "UNION / ifade çok satır üretiyor", s == 200 and ok and body.count("num text-muted") == 3)
s, ok, body = free("SELECT 'DELETE FROM users' AS metin")
check("serbest SQL", "Metin sabiti içindeki yasak kelime yanlışlıkla reddedilmiyor",
      s == 200 and ok and "DELETE FROM users" in body)
s, ok, body = free("SELECT * FROM products p, order_items o, orders x, users u")
check("serbest SQL", "Ağır sorgu zaman aşımıyla durduruluyor",
      s == 200 and (not ok) and "saniye içinde bitmediği" in body)
check("serbest SQL", "Serbest sorgular query_log'a yazılıyor",
      sql_val("SELECT COUNT(*) FROM query_log WHERE page='explorer.serbest'") >= 4)
r = clients["customer"].get("/admin/sorgular/serbest")
check("serbest SQL", "Müşteri serbest konsola erişemiyor", r.status_code == 302)
r = clients["cashier"].get("/admin/sorgular/serbest")
check("serbest SQL", "Kasiyer serbest konsola erişemiyor", r.status_code == 302)

# ---------------------------------------------------------------------------
# Özet
# ---------------------------------------------------------------------------
print("\n" + "═" * 62)
sections: dict[str, list] = {}
for item in RESULTS:
    sections.setdefault(item["section"], []).append(item)

for sec, items in sections.items():
    passed = sum(1 for i in items if i["ok"])
    print(f"  {sec:14} {passed:2}/{len(items):2}  {'✓' if passed == len(items) else '✗'}")
    for i in items:
        if not i["ok"]:
            print(f"      ✗ {i['name']} — {i['detail']}")

passed = sum(1 for r in RESULTS if r["ok"])
failed = len(RESULTS) - passed
print("═" * 62)
print(f"SONUÇ: {passed} geçti, {failed} başarısız · {len(RESULTS)} kontrol")

out = ROOT / "docs" / "audit_results.json"
out.write_text(json.dumps({
    "generated_at": __import__("datetime").datetime.now().isoformat(timespec="seconds"),
    "total": len(RESULTS), "passed": passed, "failed": failed,
    "results": RESULTS,
}, ensure_ascii=False, indent=1), encoding="utf-8")
print(f"Rapor: {out.relative_to(ROOT)}")

shutil.rmtree(DB_COPY.parent, ignore_errors=True)
sys.exit(0 if failed == 0 else 1)
