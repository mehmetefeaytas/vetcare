-- =============================================================================
--  VetCare - Veteriner Klinik & Pet Shop Satış / Sipariş Yönetim Sistemi
--  01_schema.sql  -  Veritabanı şeması (SQL DDL)
--  DBMS: SQLite 3
--
--  Tablolar elle değil, tamamen bu DDL dosyasındaki komutlarla oluşturulur.
--  Çalıştırma:
--      sqlite3 data/vetcare.db < sql/01_schema.sql
--  veya:
--      python scripts/init_db.py
--
--  İlişki özeti
--    1-1 : users      <-> cashiers        (bir kasiyer tam olarak bir kullanıcıdır)
--    1-1 : orders     <-> sales           (onaylanan sipariş tam olarak bir satışa dönüşür)
--    1-1 : appointments <-> prescriptions  (bir muayene en fazla bir reçete üretir)
--    1-N : categories -> products, users -> pets, users -> orders,
--          branches -> cashiers, orders -> order_items, sales -> payments
--    N-N : users <-> roles (user_roles), orders <-> products (order_items),
--          products <-> suppliers (product_suppliers),
--          products <-> branches (inventory),
--          prescriptions <-> products (prescription_items)
-- =============================================================================

-- Yeniden oluşturma sırasında kendi kendine referans veren tablolar
-- (ör. categories.parent_id) yüzünden FK denetimi geçici olarak kapatılır.
PRAGMA foreign_keys = OFF;

-- -----------------------------------------------------------------------------
-- Temiz kurulum: bağımlılık sırasının tersinden silinir
-- -----------------------------------------------------------------------------
DROP VIEW  IF EXISTS v_order_totals;
DROP VIEW  IF EXISTS v_order_summary;
DROP VIEW  IF EXISTS v_product_profitability;
DROP VIEW  IF EXISTS v_customer_value;
DROP VIEW  IF EXISTS v_low_stock;
DROP TRIGGER IF EXISTS trg_order_items_stock;
DROP TRIGGER IF EXISTS trg_order_items_stock_back;
DROP TRIGGER IF EXISTS trg_inventory_touch;

DROP TABLE IF EXISTS query_log;
DROP TABLE IF EXISTS payments;
DROP TABLE IF EXISTS sales;
DROP TABLE IF EXISTS order_items;
DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS prescription_items;
DROP TABLE IF EXISTS prescriptions;
DROP TABLE IF EXISTS appointments;
DROP TABLE IF EXISTS pets;
DROP TABLE IF EXISTS breeds;
DROP TABLE IF EXISTS inventory;
DROP TABLE IF EXISTS product_suppliers;
DROP TABLE IF EXISTS products;
DROP TABLE IF EXISTS suppliers;
DROP TABLE IF EXISTS categories;
DROP TABLE IF EXISTS cashiers;
DROP TABLE IF EXISTS branches;
DROP TABLE IF EXISTS user_roles;
DROP TABLE IF EXISTS users;
DROP TABLE IF EXISTS roles;

-- Tablolar silindikten sonra bütünlük denetimi tekrar açılır.
PRAGMA foreign_keys = ON;

-- -----------------------------------------------------------------------------
-- 1) roles : rol kataloğu (customer / admin / cashier / vet)
-- -----------------------------------------------------------------------------
CREATE TABLE roles (
    id      INTEGER PRIMARY KEY AUTOINCREMENT,
    code    TEXT NOT NULL UNIQUE,
    name    TEXT NOT NULL
);

-- -----------------------------------------------------------------------------
-- 2) users : tüm sistem kullanıcıları. Rol bilgisi user_roles üzerinden N-N bağlanır.
--    Şifreler asla düz metin değildir; werkzeug scrypt/pbkdf2 hash'i saklanır.
-- -----------------------------------------------------------------------------
CREATE TABLE users (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    email         TEXT NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    full_name     TEXT NOT NULL,
    phone         TEXT,
    city          TEXT,
    is_active     INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
    created_at    TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX idx_users_active ON users (is_active);

-- -----------------------------------------------------------------------------
-- 3) user_roles : N-N köprü tablosu (users <-> roles)
-- -----------------------------------------------------------------------------
CREATE TABLE user_roles (
    user_id INTEGER NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    role_id INTEGER NOT NULL REFERENCES roles (id) ON DELETE RESTRICT,
    PRIMARY KEY (user_id, role_id)
);

-- -----------------------------------------------------------------------------
-- 4) branches : fiziksel şubeler
-- -----------------------------------------------------------------------------
CREATE TABLE branches (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    code       TEXT NOT NULL UNIQUE,
    name       TEXT NOT NULL,
    city       TEXT NOT NULL,
    district   TEXT,
    address    TEXT,
    phone      TEXT,
    opened_at  TEXT
);

-- -----------------------------------------------------------------------------
-- 5) cashiers : kasiyer profili. users ile 1-1 ilişki (user_id UNIQUE).
-- -----------------------------------------------------------------------------
CREATE TABLE cashiers (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id     INTEGER NOT NULL UNIQUE REFERENCES users (id) ON DELETE CASCADE,
    branch_id   INTEGER NOT NULL REFERENCES branches (id) ON DELETE RESTRICT,
    employee_no TEXT NOT NULL UNIQUE,
    hired_at    TEXT,
    is_active   INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1))
);

CREATE INDEX idx_cashiers_branch ON cashiers (branch_id);

-- -----------------------------------------------------------------------------
-- 6) categories : öz-referanslı hiyerarşi (parent_id -> categories.id)
-- -----------------------------------------------------------------------------
CREATE TABLE categories (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    name        TEXT NOT NULL UNIQUE,
    parent_id   INTEGER REFERENCES categories (id) ON DELETE RESTRICT,
    description TEXT
);

CREATE INDEX idx_categories_parent ON categories (parent_id);

-- -----------------------------------------------------------------------------
-- 7) suppliers : tedarikçiler
-- -----------------------------------------------------------------------------
CREATE TABLE suppliers (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    name         TEXT NOT NULL UNIQUE,
    contact_name TEXT,
    phone        TEXT,
    email        TEXT,
    city         TEXT,
    tax_no       TEXT
);

-- -----------------------------------------------------------------------------
-- 8) products : satılan ürünler. Fiyatlar kuruş cinsinden INTEGER (yuvarlama hatası yok).
-- -----------------------------------------------------------------------------
CREATE TABLE products (
    id                    INTEGER PRIMARY KEY AUTOINCREMENT,
    sku                   TEXT NOT NULL UNIQUE,
    name                  TEXT NOT NULL,
    category_id           INTEGER NOT NULL REFERENCES categories (id) ON DELETE RESTRICT,
    supplier_id           INTEGER REFERENCES suppliers (id) ON DELETE SET NULL,
    unit                  TEXT NOT NULL DEFAULT 'adet',
    price_kurus           INTEGER NOT NULL CHECK (price_kurus >= 0),
    cost_kurus            INTEGER NOT NULL CHECK (cost_kurus >= 0),
    requires_prescription INTEGER NOT NULL DEFAULT 0 CHECK (requires_prescription IN (0, 1)),
    is_active             INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
    created_at            TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX idx_products_category ON products (category_id);
CREATE INDEX idx_products_active   ON products (is_active);

-- -----------------------------------------------------------------------------
-- 9) product_suppliers : N-N (products <-> suppliers). Tedarik maliyeti ve süresi.
-- -----------------------------------------------------------------------------
CREATE TABLE product_suppliers (
    product_id   INTEGER NOT NULL REFERENCES products (id) ON DELETE CASCADE,
    supplier_id  INTEGER NOT NULL REFERENCES suppliers (id) ON DELETE CASCADE,
    supply_price INTEGER NOT NULL CHECK (supply_price >= 0),
    lead_time_days INTEGER NOT NULL DEFAULT 3 CHECK (lead_time_days >= 0),
    is_primary   INTEGER NOT NULL DEFAULT 0 CHECK (is_primary IN (0, 1)),
    PRIMARY KEY (product_id, supplier_id)
);

-- -----------------------------------------------------------------------------
-- 10) inventory : N-N (products <-> branches). Şube bazlı stok.
-- -----------------------------------------------------------------------------
CREATE TABLE inventory (
    product_id    INTEGER NOT NULL REFERENCES products (id) ON DELETE CASCADE,
    branch_id     INTEGER NOT NULL REFERENCES branches (id) ON DELETE CASCADE,
    quantity      INTEGER NOT NULL DEFAULT 0 CHECK (quantity >= 0),
    reorder_level INTEGER NOT NULL DEFAULT 10 CHECK (reorder_level >= 0),
    updated_at    TEXT NOT NULL DEFAULT (datetime('now')),
    PRIMARY KEY (product_id, branch_id)
);

-- -----------------------------------------------------------------------------
-- 10b) breeds : ırk kataloğu
--      Gerçek açık veri kaynağından (dog.ceo API) çekilen ırk listesi.
--      Scripts/fetch_breeds.py -> Data/breeds.csv -> Scripts/load_breeds.py
--      pets.breed_id ile 1-N ilişki kurar; pets.breed serbest metin alanı
--      geriye dönük uyumluluk için korunur.
-- -----------------------------------------------------------------------------
CREATE TABLE breeds (
    id         INTEGER PRIMARY KEY AUTOINCREMENT,
    breed_key  TEXT NOT NULL UNIQUE,     -- API anahtarı (ör. bulldog/english)
    species    TEXT NOT NULL CHECK (species IN ('Köpek', 'Kedi', 'Kuş', 'Tavşan', 'Diğer')),
    name       TEXT NOT NULL UNIQUE,
    size_class TEXT CHECK (size_class IS NULL OR size_class IN ('kucuk', 'orta', 'buyuk')),
    source     TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX idx_breeds_species ON breeds (species);

-- -----------------------------------------------------------------------------
-- 11) pets : hayvan kayıtları. Sahip (users) ile 1-N.
-- -----------------------------------------------------------------------------
CREATE TABLE pets (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    owner_id     INTEGER NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    name         TEXT NOT NULL,
    species      TEXT NOT NULL CHECK (species IN ('Kedi', 'Köpek', 'Kuş', 'Tavşan', 'Diğer')),
    breed        TEXT,
    breed_id     INTEGER REFERENCES breeds (id) ON DELETE SET NULL,
    birth_date   TEXT,
    weight_kg    REAL CHECK (weight_kg IS NULL OR weight_kg > 0),
    gender       TEXT CHECK (gender IS NULL OR gender IN ('E', 'D')),
    microchip_no TEXT UNIQUE,
    notes        TEXT,
    created_at   TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX idx_pets_owner ON pets (owner_id);

-- -----------------------------------------------------------------------------
-- 12) appointments : muayene randevuları. pets, users(vet) ve branches'a 1-N.
-- -----------------------------------------------------------------------------
CREATE TABLE appointments (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    pet_id       INTEGER NOT NULL REFERENCES pets (id) ON DELETE CASCADE,
    vet_id       INTEGER NOT NULL REFERENCES users (id) ON DELETE RESTRICT,
    branch_id    INTEGER NOT NULL REFERENCES branches (id) ON DELETE RESTRICT,
    scheduled_at TEXT NOT NULL,
    status       TEXT NOT NULL DEFAULT 'SCHEDULED'
                 CHECK (status IN ('SCHEDULED', 'COMPLETED', 'CANCELLED', 'NO_SHOW')),
    reason       TEXT,
    diagnosis    TEXT,
    notes        TEXT,
    fee_kurus    INTEGER NOT NULL DEFAULT 0 CHECK (fee_kurus >= 0)
);

CREATE INDEX idx_appointments_pet    ON appointments (pet_id);
CREATE INDEX idx_appointments_vet    ON appointments (vet_id);
CREATE INDEX idx_appointments_date   ON appointments (scheduled_at);

-- -----------------------------------------------------------------------------
-- 13) prescriptions : reçete başlığı. appointments ile 1-1 (appointment_id UNIQUE).
-- -----------------------------------------------------------------------------
CREATE TABLE prescriptions (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    appointment_id INTEGER NOT NULL UNIQUE REFERENCES appointments (id) ON DELETE CASCADE,
    issued_at      TEXT NOT NULL,
    notes          TEXT
);

-- -----------------------------------------------------------------------------
-- 14) prescription_items : N-N (prescriptions <-> products)
-- -----------------------------------------------------------------------------
CREATE TABLE prescription_items (
    id              INTEGER PRIMARY KEY AUTOINCREMENT,
    prescription_id INTEGER NOT NULL REFERENCES prescriptions (id) ON DELETE CASCADE,
    product_id      INTEGER NOT NULL REFERENCES products (id) ON DELETE RESTRICT,
    dose            TEXT,
    quantity        INTEGER NOT NULL DEFAULT 1 CHECK (quantity > 0),
    UNIQUE (prescription_id, product_id)
);

-- -----------------------------------------------------------------------------
-- 15) orders : sipariş başlığı. ONLINE (müşteri) veya POS (kasiyer) kanalı.
-- -----------------------------------------------------------------------------
CREATE TABLE orders (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    order_no     TEXT NOT NULL UNIQUE,
    customer_id  INTEGER NOT NULL REFERENCES users (id) ON DELETE RESTRICT,
    branch_id    INTEGER NOT NULL REFERENCES branches (id) ON DELETE RESTRICT,
    cashier_id   INTEGER REFERENCES cashiers (id) ON DELETE SET NULL,
    channel      TEXT NOT NULL CHECK (channel IN ('ONLINE', 'POS')),
    status       TEXT NOT NULL DEFAULT 'PENDING'
                 CHECK (status IN ('PENDING', 'PAID', 'SHIPPED', 'COMPLETED', 'CANCELLED')),
    order_date   TEXT NOT NULL DEFAULT (datetime('now')),
    notes        TEXT,
    -- ONLINE siparişte kasiyer yoktur, POS siparişte kasiyer zorunludur.
    CHECK (
        (channel = 'ONLINE' AND cashier_id IS NULL) OR
        (channel = 'POS'    AND cashier_id IS NOT NULL)
    )
);

CREATE INDEX idx_orders_customer ON orders (customer_id);
CREATE INDEX idx_orders_branch   ON orders (branch_id);
CREATE INDEX idx_orders_date     ON orders (order_date);
CREATE INDEX idx_orders_status   ON orders (status);

-- -----------------------------------------------------------------------------
-- 16) order_items : N-N (orders <-> products). Fiyat sipariş anında dondurulur.
-- -----------------------------------------------------------------------------
CREATE TABLE order_items (
    id               INTEGER PRIMARY KEY AUTOINCREMENT,
    order_id         INTEGER NOT NULL REFERENCES orders (id) ON DELETE CASCADE,
    product_id       INTEGER NOT NULL REFERENCES products (id) ON DELETE RESTRICT,
    quantity         INTEGER NOT NULL CHECK (quantity > 0),
    unit_price_kurus INTEGER NOT NULL CHECK (unit_price_kurus >= 0),
    UNIQUE (order_id, product_id)
);

CREATE INDEX idx_order_items_order   ON order_items (order_id);
CREATE INDEX idx_order_items_product ON order_items (product_id);

-- -----------------------------------------------------------------------------
-- 17) sales : tamamlanan satış / fatura. orders ile 1-1 (order_id UNIQUE).
-- -----------------------------------------------------------------------------
CREATE TABLE sales (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    order_id       INTEGER NOT NULL UNIQUE REFERENCES orders (id) ON DELETE RESTRICT,
    invoice_no     TEXT NOT NULL UNIQUE,
    sale_date      TEXT NOT NULL DEFAULT (datetime('now')),
    subtotal_kurus INTEGER NOT NULL CHECK (subtotal_kurus >= 0),
    discount_kurus INTEGER NOT NULL DEFAULT 0 CHECK (discount_kurus >= 0),
    total_kurus    INTEGER NOT NULL CHECK (total_kurus >= 0),
    CHECK (total_kurus = subtotal_kurus - discount_kurus)
);

CREATE INDEX idx_sales_date ON sales (sale_date);

-- -----------------------------------------------------------------------------
-- 18) payments : bir satışa ait bir veya daha fazla ödeme (parçalı ödeme destekli)
-- -----------------------------------------------------------------------------
CREATE TABLE payments (
    id           INTEGER PRIMARY KEY AUTOINCREMENT,
    sale_id      INTEGER NOT NULL REFERENCES sales (id) ON DELETE CASCADE,
    method       TEXT NOT NULL CHECK (method IN ('CASH', 'CARD', 'TRANSFER', 'ONLINE')),
    amount_kurus INTEGER NOT NULL CHECK (amount_kurus > 0),
    paid_at      TEXT NOT NULL DEFAULT (datetime('now')),
    reference    TEXT
);

CREATE INDEX idx_payments_sale ON payments (sale_id);

-- -----------------------------------------------------------------------------
-- 19) query_log : uygulamanın çalıştırdığı HER SQL ifadesinin denetim kaydı.
--     Hocanın "yaptığınız sorguları ve komutları görmek istiyorum" isteğinin
--     veritabanı tarafındaki karşılığıdır (app/db.py tarafından doldurulur).
-- -----------------------------------------------------------------------------
CREATE TABLE query_log (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id        INTEGER REFERENCES users (id) ON DELETE SET NULL,
    user_email     TEXT,
    role_code      TEXT,
    page           TEXT,
    statement_type TEXT NOT NULL,
    sql_text       TEXT NOT NULL,
    params_json    TEXT,
    row_count      INTEGER,
    duration_ms    REAL NOT NULL DEFAULT 0,
    executed_at    TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE INDEX idx_query_log_time ON query_log (executed_at);
CREATE INDEX idx_query_log_user ON query_log (user_id);

-- =============================================================================
-- VIEW : sipariş toplamları (raporlarda tekrar tekrar SUM yazmamak için)
-- =============================================================================
CREATE VIEW v_order_totals AS
SELECT
    o.id                    AS order_id,
    o.order_no,
    o.customer_id,
    o.branch_id,
    o.cashier_id,
    o.channel,
    o.status,
    o.order_date,
    COUNT(oi.id)                       AS line_count,
    COALESCE(SUM(oi.quantity), 0)      AS item_count,
    COALESCE(SUM(oi.quantity * oi.unit_price_kurus), 0) AS subtotal_kurus
FROM orders o
LEFT JOIN order_items oi ON oi.order_id = o.id
GROUP BY o.id;

-- =============================================================================
-- VIEW 2 : v_order_summary
-- Sipariş başına müşteri, şube, kalem sayısı ve tutar. Raporlarda ve SQL
-- sorgulama panelinde tekrar eden JOIN zincirini tek nesneye indirger.
-- =============================================================================
CREATE VIEW v_order_summary AS
SELECT
    o.id                                        AS order_id,
    o.order_no,
    o.order_date,
    o.channel,
    o.status,
    u.id                                        AS customer_id,
    u.full_name                                 AS musteri,
    u.email                                     AS musteri_email,
    b.name                                      AS sube,
    cu.full_name                                AS kasiyer,
    COUNT(oi.id)                                AS kalem_sayisi,
    COALESCE(SUM(oi.quantity), 0)               AS urun_adedi,
    COALESCE(SUM(oi.quantity * oi.unit_price_kurus), 0) / 100.0 AS toplam_tl
FROM orders o
JOIN users u        ON u.id = o.customer_id
JOIN branches b     ON b.id = o.branch_id
LEFT JOIN cashiers c ON c.id = o.cashier_id
LEFT JOIN users cu   ON cu.id = c.user_id
LEFT JOIN order_items oi ON oi.order_id = o.id
GROUP BY o.id;

-- =============================================================================
-- VIEW 3 : v_product_profitability
-- Ürün bazında fiyat, maliyet, marj ve toplam kâr. Kârlılık raporunun
-- temelidir; aritmetik tek yerde tanımlıdır.
-- =============================================================================
CREATE VIEW v_product_profitability AS
SELECT
    p.id                                        AS product_id,
    p.sku,
    p.name                                      AS urun,
    c.name                                      AS kategori,
    p.price_kurus / 100.0                       AS fiyat_tl,
    p.cost_kurus / 100.0                        AS maliyet_tl,
    (p.price_kurus - p.cost_kurus) / 100.0      AS birim_kar_tl,
    ROUND(100.0 * (p.price_kurus - p.cost_kurus)
          / NULLIF(p.price_kurus, 0), 1)        AS marj_yuzde,
    COALESCE(SUM(CASE WHEN o.status IN ('PAID','SHIPPED','COMPLETED')
                      THEN oi.quantity END), 0) AS satilan_adet,
    COALESCE(SUM(CASE WHEN o.status IN ('PAID','SHIPPED','COMPLETED')
                      THEN oi.quantity * (oi.unit_price_kurus - p.cost_kurus) END), 0) / 100.0
                                                AS toplam_kar_tl
FROM products p
JOIN categories c ON c.id = p.category_id
LEFT JOIN order_items oi ON oi.product_id = p.id
LEFT JOIN orders o ON o.id = oi.order_id
GROUP BY p.id;

-- =============================================================================
-- VIEW 4 : v_customer_value
-- Müşteri yaşam boyu değeri: sipariş sayısı, toplam harcama, ilk/son sipariş,
-- ortalama sepet. Segmentasyon analizlerinin kaynağıdır.
-- =============================================================================
CREATE VIEW v_customer_value AS
SELECT
    u.id                                        AS customer_id,
    u.full_name                                 AS musteri,
    u.email,
    u.city,
    COUNT(DISTINCT o.id)                        AS siparis_sayisi,
    COALESCE(SUM(s.total_kurus), 0) / 100.0      AS toplam_harcama_tl,
    COALESCE(ROUND(AVG(s.total_kurus) / 100.0, 2), 0) AS ort_sepet_tl,
    MIN(date(o.order_date))                     AS ilk_siparis,
    MAX(date(o.order_date))                     AS son_siparis,
    CAST(julianday(MAX(o.order_date)) - julianday(MIN(o.order_date)) AS INTEGER) AS musteri_omru_gun
FROM users u
JOIN user_roles ur ON ur.user_id = u.id
JOIN roles r ON r.id = ur.role_id
LEFT JOIN orders o ON o.customer_id = u.id
LEFT JOIN sales s ON s.order_id = o.id
WHERE r.code = 'customer'
GROUP BY u.id;

-- =============================================================================
-- VIEW 5 : v_low_stock
-- Kritik stok listesi: ürün, şube, tedarikçi ve eksik miktar.
-- =============================================================================
CREATE VIEW v_low_stock AS
SELECT
    p.id                                        AS product_id,
    p.sku,
    p.name                                      AS urun,
    b.id                                        AS branch_id,
    b.name                                      AS sube,
    i.quantity                                  AS mevcut_stok,
    i.reorder_level                             AS kritik_seviye,
    (i.reorder_level - i.quantity)              AS eksik_miktar,
    sup.name                                    AS tedarikci,
    sup.phone                                   AS tedarikci_telefon,
    i.updated_at
FROM inventory i
JOIN products p   ON p.id = i.product_id
JOIN branches b   ON b.id = i.branch_id
LEFT JOIN suppliers sup ON sup.id = p.supplier_id
WHERE i.quantity <= i.reorder_level;


-- =============================================================================
-- TRIGGER : sipariş kalemi eklendiğinde / silindiğinde şube stoğunu güncelle.
-- Stok 0'ın altına inemez (inventory.quantity CHECK kısıtı) — yetersiz stok
-- durumunda işlem veritabanı seviyesinde reddedilir.
-- =============================================================================
CREATE TRIGGER trg_order_items_stock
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

CREATE TRIGGER trg_inventory_touch
AFTER UPDATE OF quantity ON inventory
WHEN NEW.updated_at = OLD.updated_at
BEGIN
    UPDATE inventory SET updated_at = datetime('now')
     WHERE product_id = NEW.product_id AND branch_id = NEW.branch_id;
END;
