"""
Örnek (test) verisi üretir.

    python Scripts/seed.py

Üretilenler
    20 müşteri, 5 kasiyer, 3 veteriner, 1 admin  (toplam 29 kullanıcı)
    25 hayvan kaydı, ~50 randevu, reçeteler
    ~320 sipariş + sipariş kalemleri + satışlar + ödemeler
    Son 6 aya yayılmış tarihler  -> "bu ay" raporları dolu gelir.

Rastgelelik sabit tohumla (random.seed(42)) üretilir; script her çalıştığında
aynı veri kümesini oluşturur. Katalog verileri (ürün/kategori/stok) için
`sql/02_seed_reference.sql` kullanılır.
"""
from __future__ import annotations

import random
import sys
from datetime import date, datetime, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import DB_PATH, bootstrap_path  # noqa: E402

bootstrap_path()

from werkzeug.security import generate_password_hash  # noqa: E402

from app.config import DEMO_PASSWORD  # noqa: E402
from app.db import connect                      # noqa: E402

random.seed(42)

PASSWORD_HASH = generate_password_hash(DEMO_PASSWORD)
NOW = datetime.now()

CUSTOMER_NAMES = [
    "Ayşe Yılmaz", "Mehmet Kaya", "Zeynep Demir", "Ahmet Çelik", "Elif Şahin",
    "Mustafa Aydın", "Fatma Öztürk", "Emre Arslan", "Merve Doğan", "Burak Koç",
    "Selin Kurt", "Cemal Yıldız", "Derya Aslan", "Okan Tunç", "Pınar Güneş",
    "Serkan Aktaş", "Deniz Polat", "Hakan Erdem", "Sibel Korkmaz", "Kerem Ünal",
]

VET_NAMES = ["Dr. Aslı Vural", "Dr. Tolga Şen", "Dr. Burcu Ergin"]
CASHIER_NAMES = ["Cem Yalçın", "Hale Özkan", "Serdar Bozkurt", "Nilay Aksoy", "Uğur Şimşek"]

CITIES = ["İstanbul", "İstanbul", "İstanbul", "Kocaeli", "Ankara", "Bursa", "İzmir"]

PET_TYPES = [
    ("Kedi", ["Tekir", "British Shorthair", "Van Kedisi", "Siamese", "Scottish Fold"]),
    ("Köpek", ["Golden Retriever", "Labrador", "Poodle", "Beagle", "Husky", "Sokak Köpeği"]),
    ("Kuş", ["Muhabbet Kuşu", "Kanarya", "Papağan"]),
    ("Tavşan", ["Hollanda Lop", "Angora"]),
    ("Diğer", ["Hamster", "Kaplumbağa"]),
]

PET_NAMES = [
    "Pamuk", "Boncuk", "Şeker", "Zeytin", "Karamel", "Mia", "Leo", "Tarçın",
    "Fındık", "Badem", "Fıstık", "Luna", "Max", "Duman", "Gofret", "Pati",
    "Kiraz", "Mısır", "Rüzgar", "Yıldız", "Çakıl", "Köpük", "Minnoş", "Tosun", "Maviş",
]

PAIN_REASONS = [
    "Yıllık genel kontrol", "Aşı uygulaması", "İştahsızlık şikayeti",
    "Deri döküntüsü", "Kulak enfeksiyonu şüphesi", "Topallama",
    "Kusma ve ishal", "Diş taşı temizliği", "Kısırlaştırma öncesi muayene",
]

DIAGNOSES = [
    "Sağlıklı, aşı takvimi güncellendi", "Orta kulak enfeksiyonu",
    "Alerjik dermatit", "Gastroenterit", "Hafif üst solunum yolu enfeksiyonu",
    "Obezite riski, diyet önerildi", "Diş eti iltihabı",
]


def iso(dt: datetime | date) -> str:
    if isinstance(dt, datetime):
        return dt.strftime("%Y-%m-%d %H:%M:%S")
    return dt.isoformat()


def main() -> None:
    if not DB_PATH.exists():
        sys.exit("Veritabanı yok. Önce: python scripts/init_db.py")

    conn = connect(DB_PATH)
    try:
        _clean(conn)
        users = _seed_users(conn)
        cashiers = _seed_cashiers(conn, users)
        pets = _seed_pets(conn, users["customers"])
        _seed_appointments(conn, pets, users["vets"])
        _seed_orders(conn, users["customers"], cashiers)
        _fix_inventory(conn)
        counts = _report_counts(conn)
    finally:
        conn.close()

    print("\nÖrnek veri üretildi:")
    for name, count in counts:
        print(f"  {name:<22} {count:>6}")


def _clean(conn) -> None:
    """Kullanıcı kaynaklı verileri temizler (katalog verisi korunur)."""
    conn.execute("BEGIN")
    for table in ("query_log", "payments", "sales", "order_items", "orders",
                  "prescription_items", "prescriptions", "appointments",
                  "pets", "cashiers", "user_roles", "users"):
        conn.execute(f"DELETE FROM {table}")
    conn.execute("DELETE FROM sqlite_sequence WHERE name IN "
                 "('payments','sales','order_items','orders','prescription_items',"
                 "'prescriptions','appointments','pets','cashiers','users','query_log')")
    conn.execute("COMMIT")


# ---------------------------------------------------------------------------
# Kullanıcılar
# ---------------------------------------------------------------------------
def _insert_user(conn, email, name, city, phone=None):
    return conn.execute(
        """INSERT INTO users (email, password_hash, full_name, phone, city)
           VALUES (?, ?, ?, ?, ?)""",
        (email, PASSWORD_HASH, name, phone or f"05{random.randint(30, 55)} "
         f"{random.randint(100, 999)} {random.randint(10, 99)} {random.randint(10, 99)}", city),
    ).lastrowid


def _assign_role(conn, user_id, role_id):
    conn.execute("INSERT INTO user_roles (user_id, role_id) VALUES (?, ?)", (user_id, role_id))


def _seed_users(conn) -> dict:
    conn.execute("BEGIN")

    admin_id = _insert_user(conn, "admin@vetcare.com", "Sistem Yöneticisi", "İstanbul", "0216 000 00 01")
    _assign_role(conn, admin_id, 2)

    vets = []
    for i, name in enumerate(VET_NAMES, start=1):
        uid = _insert_user(conn, f"vet{i}@vetcare.com", name, "İstanbul")
        _assign_role(conn, uid, 4)
        vets.append(uid)

    cashier_users = []
    for i, name in enumerate(CASHIER_NAMES, start=1):
        email = f"kasiyer{i}@vetcare.com"
        uid = _insert_user(conn, email, name, "İstanbul")
        _assign_role(conn, uid, 3)
        cashier_users.append(uid)

    customers = []
    for i, name in enumerate(CUSTOMER_NAMES, start=1):
        slug = (name.lower().replace(" ", ".").replace("ç", "c").replace("ş", "s")
                .replace("ğ", "g").replace("ü", "u").replace("ö", "o").replace("ı", "i"))
        uid = _insert_user(conn, f"{slug}@ornek.com", name, random.choice(CITIES))
        _assign_role(conn, uid, 1)
        customers.append(uid)

    conn.execute("COMMIT")
    return {"admin": admin_id, "vets": vets, "cashier_users": cashier_users,
            "customers": customers}


def _seed_cashiers(conn, users) -> list[tuple[int, int]]:
    """cashiers tablosu: users ile 1-1. Dönüş: [(cashier_id, branch_id)]"""
    conn.execute("BEGIN")
    result = []
    for i, uid in enumerate(users["cashier_users"]):
        branch_id = (i % 3) + 1
        hired = NOW - timedelta(days=random.randint(300, 1400))
        cid = conn.execute(
            """INSERT INTO cashiers (user_id, branch_id, employee_no, hired_at)
               VALUES (?, ?, ?, ?)""",
            (uid, branch_id, f"KS-{1000 + i}", iso(hired.date())),
        ).lastrowid
        result.append((cid, branch_id))
    conn.execute("COMMIT")
    return result


# ---------------------------------------------------------------------------
# Hayvanlar
# ---------------------------------------------------------------------------
def _seed_pets(conn, customers) -> list[dict]:
    conn.execute("BEGIN")
    pets = []
    for i in range(25):
        species, breeds = random.choice(PET_TYPES)
        owner_id = customers[i % len(customers)]
        birth = date.today() - timedelta(days=random.randint(200, 4200))
        pet = {
            "id": conn.execute(
                """INSERT INTO pets (owner_id, name, species, breed, birth_date,
                                     weight_kg, gender, microchip_no)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?)""",
                (owner_id, PET_NAMES[i], species, random.choice(breeds), birth.isoformat(),
                 round(random.uniform(0.3, 42), 1), random.choice(["E", "D"]),
                 f"900{random.randint(100000000, 999999999)}"),
            ).lastrowid,
            "species": species,
        }
        pets.append(pet)
    conn.execute("COMMIT")
    return pets


# ---------------------------------------------------------------------------
# Randevular + reçeteler
# ---------------------------------------------------------------------------
def _seed_appointments(conn, pets, vets) -> None:
    conn.execute("BEGIN")

    rx_products = [r[0] for r in conn.execute(
        """SELECT p.id FROM products p JOIN categories c ON c.id = p.category_id
           WHERE c.id IN (6, 7)""")]
    vaccine_products = [r[0] for r in conn.execute(
        "SELECT id FROM products WHERE category_id = 8")]

    for idx, pet in enumerate(pets):
        # Son 14 ay içinde 1-3 geçmiş muayene
        for _ in range(random.randint(1, 3)):
            days_ago = random.randint(20, 420)
            scheduled = NOW - timedelta(days=days_ago, hours=random.randint(0, 8))
            vet_id = random.choice(vets)
            branch_id = random.randint(1, 3)
            appt_id = conn.execute(
                """INSERT INTO appointments
                       (pet_id, vet_id, branch_id, scheduled_at, status, reason,
                        diagnosis, fee_kurus)
                   VALUES (?, ?, ?, ?, 'COMPLETED', ?, ?, ?)""",
                (pet["id"], vet_id, branch_id, iso(scheduled),
                 random.choice(PAIN_REASONS), random.choice(DIAGNOSES),
                 random.choice([0, 35000, 45000, 60000, 75000])),
            ).lastrowid

            if random.random() < 0.72:
                presc_id = conn.execute(
                    "INSERT INTO prescriptions (appointment_id, issued_at, notes) VALUES (?, ?, ?)",
                    (appt_id, iso(scheduled), "Reçete e-reçete sistemine işlendi"),
                ).lastrowid
                items = set(random.sample(rx_products, random.randint(1, 2)))
                for pid in items:
                    conn.execute(
                        """INSERT INTO prescription_items
                               (prescription_id, product_id, dose, quantity)
                           VALUES (?, ?, ?, ?)""",
                        (presc_id, pid, random.choice(["Günde 2 kez", "Günde 1 kez",
                                                       "12 saatte bir", "3 gün boyunca"]),
                         random.randint(1, 2)),
                    )

        # Aşı geçmişi: R10 raporunda farklı durumlar görünsün diye üç grup
        group = idx % 3
        if group == 0:
            continue                        # hiç aşı kaydı yok
        vaccine_days_ago = random.randint(400, 640) if group == 1 else random.randint(30, 300)
        vax_date = NOW - timedelta(days=vaccine_days_ago)
        appt_id = conn.execute(
            """INSERT INTO appointments
                   (pet_id, vet_id, branch_id, scheduled_at, status, reason, diagnosis, fee_kurus)
               VALUES (?, ?, ?, ?, 'COMPLETED', 'Aşı uygulaması',
                       'Aşı takvimi uygulandı', 45000)""",
            (pet["id"], random.choice(vets), random.randint(1, 3), iso(vax_date)),
        ).lastrowid
        presc_id = conn.execute(
            "INSERT INTO prescriptions (appointment_id, issued_at, notes) VALUES (?, ?, ?)",
            (appt_id, iso(vax_date), "Aşı reçetesi"),
        ).lastrowid
        conn.execute(
            """INSERT INTO prescription_items (prescription_id, product_id, dose, quantity)
               VALUES (?, ?, 'Tek doz', 1)""",
            (presc_id, random.choice(vaccine_products)),
        )

        # Gelecekte planlanmış randevu
        if random.random() < 0.4:
            future = NOW + timedelta(days=random.randint(3, 45), hours=random.randint(0, 8))
            conn.execute(
                """INSERT INTO appointments
                       (pet_id, vet_id, branch_id, scheduled_at, status, reason, fee_kurus)
                   VALUES (?, ?, ?, ?, 'SCHEDULED', ?, 0)""",
                (pet["id"], random.choice(vets), random.randint(1, 3),
                 iso(future), random.choice(PAIN_REASONS)),
            )

    conn.execute("COMMIT")


# ---------------------------------------------------------------------------
# Siparişler / satışlar / ödemeler
# ---------------------------------------------------------------------------
def _seed_orders(conn, customers, cashiers) -> None:
    conn.execute("BEGIN")

    # Yüzlerce sipariş üretilirken stok trigger'ı devreye girer; geçici olarak
    # yüksek stok verilir. Gerçekçi seviyeler _fix_inventory() ile geri yazılır.
    conn.execute("UPDATE inventory SET quantity = 5000")

    products = [(r["id"], r["price_kurus"]) for r in conn.execute(
        "SELECT id, price_kurus FROM products WHERE is_active = 1")]
    rx_ids = {r[0] for r in conn.execute(
        """SELECT p.id FROM products p JOIN categories c ON c.id = p.category_id
           WHERE c.id IN (6, 7, 8)""")}

    order_count = 320
    invoice_seq = 1

    for i in range(order_count):
        days_ago = int(180 * (random.random() ** 1.35))   # son aylara daha yoğun
        order_dt = NOW - timedelta(days=days_ago, minutes=random.randint(0, 1439))

        is_pos = random.random() < 0.62
        if is_pos:
            cashier_id, branch_id = random.choice(cashiers)
            channel, customer_id = "POS", random.choice(customers)
        else:
            cashier_id, branch_id = None, random.randint(1, 3)
            channel, customer_id = "ONLINE", random.choice(customers)

        status = random.choices(
            ["COMPLETED", "PAID", "SHIPPED", "PENDING", "CANCELLED"],
            weights=[68, 12, 8, 7, 5],
        )[0]

        order_id = conn.execute(
            """INSERT INTO orders (order_no, customer_id, branch_id, cashier_id,
                                   channel, status, order_date)
               VALUES (?, ?, ?, ?, ?, ?, ?)""",
            (f"SIP-{order_dt:%Y%m%d}-{i + 1:04d}", customer_id, branch_id, cashier_id,
             channel, status, iso(order_dt)),
        ).lastrowid

        line_count = random.randint(1, 5)
        chosen = random.sample(products, line_count)
        items = []
        for pid, price in chosen:
            qty = random.randint(1, 3)
            # Reçeteli ürünler daha az ve genellikle tek adet satılır
            if pid in rx_ids:
                qty = 1
            items.append((order_id, pid, qty, price))
        conn.executemany(
            """INSERT INTO order_items (order_id, product_id, quantity, unit_price_kurus)
               VALUES (?, ?, ?, ?)""", items)

        if status in ("PAID", "SHIPPED", "COMPLETED"):
            subtotal = sum(qty * price for _, _, qty, price in items)
            discount = int(subtotal * 0.05) if random.random() < 0.18 else 0
            total = subtotal - discount
            sale_id = conn.execute(
                """INSERT INTO sales (order_id, invoice_no, sale_date, subtotal_kurus,
                                      discount_kurus, total_kurus)
                   VALUES (?, ?, ?, ?, ?, ?)""",
                (order_id, f"FTR-{order_dt:%Y}-{invoice_seq:06d}", iso(order_dt),
                 subtotal, discount, total),
            ).lastrowid
            invoice_seq += 1

            if channel == "ONLINE":
                methods = ["ONLINE", "CARD"]
            else:
                methods = ["CASH", "CARD"]

            if random.random() < 0.22 and total > 10000:
                first = int(total * random.uniform(0.3, 0.7))
                conn.executemany(
                    """INSERT INTO payments (sale_id, method, amount_kurus, paid_at, reference)
                       VALUES (?, ?, ?, ?, ?)""",
                    [(sale_id, methods[0], first, iso(order_dt), "POS-1"),
                     (sale_id, methods[1], total - first, iso(order_dt), "POS-2")],
                )
            else:
                conn.execute(
                    """INSERT INTO payments (sale_id, method, amount_kurus, paid_at, reference)
                       VALUES (?, ?, ?, ?, ?)""",
                    (sale_id, random.choice(methods), total, iso(order_dt), "TEK"),
                )

    conn.execute("COMMIT")


# ---------------------------------------------------------------------------
# Stok düzeltmesi (trigger'lar stok düşürdü; gerçekçi seviyelere çekiyoruz)
# ---------------------------------------------------------------------------
def _fix_inventory(conn) -> None:
    conn.execute("BEGIN")
    conn.execute(
        """UPDATE inventory
              SET quantity = 45 + ((product_id * 23 + branch_id * 41) % 160),
                  updated_at = datetime('now', '-' || ((product_id * 7) % 20) || ' days')"""
    )
    # Rapor demosu için bilinçli kritik stoklar (son güncelleme tarihleri de çeşitlendirilir)
    criticals = [
        (21, 1, 4, 1), (27, 2, 2, 2), (8, 3, 6, 3), (31, 1, 0, 5),
        (50, 2, 3, 8), (16, 3, 7, 11), (42, 1, 5, 14), (24, 2, 1, 17), (57, 3, 9, 22),
    ]
    for pid, bid, qty, days_ago in criticals:
        conn.execute(
            """UPDATE inventory
                  SET quantity = ?,
                      updated_at = datetime('now', '-' || ? || ' days')
                WHERE product_id = ? AND branch_id = ?""",
            (qty, days_ago, pid, bid),
        )
    conn.execute("COMMIT")


def _report_counts(conn):
    tables = ["users", "cashiers", "pets", "appointments", "prescriptions",
              "prescription_items", "orders", "order_items", "sales", "payments",
              "products", "inventory"]
    return [(t, conn.execute(f'SELECT COUNT(*) FROM "{t}"').fetchone()[0]) for t in tables]


if __name__ == "__main__":
    main()
