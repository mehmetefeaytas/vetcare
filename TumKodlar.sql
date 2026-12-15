-- =============================================================================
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




-- =============================================================================
--  BÖLÜM 1  TABLO OLUŞTURMA, KISITLAR, İNDEKSLER, VIEW'LAR, TRIGGER'LAR
-- =============================================================================
-- 19 tablo + 1 katalog tablosu (breeds) = 20 tablo
-- 1-1  : users<->cashiers, orders<->sales, appointments<->prescriptions
-- 1-N  : categories->products, users->pets, orders->order_items, sales->payments
-- N-N  : users<->roles, orders<->products, products<->suppliers,
--        products<->branches, prescriptions<->products
-- 5 view, 3 trigger, 20+ indeks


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

PRAGMA foreign_keys = ON;



-- =============================================================================
--  BÖLÜM 5  REFERANS VERİ (kategori, ürün, şube, tedarikçi, stok, ırk)
-- =============================================================================
-- Katalog verileri: 6 tedarikçi, 16 kategori, 57 ürün, 3 şube,
-- 171 stok satırı, 71 ürün-tedarikçi ilişkisi.
-- Irk kataloğu (169 kayıt) dog.ceo REST API'sinden çekilip CSV'ye yazılmıştır
-- (Scripts/fetch_breeds.py -> Data/breeds.csv -> Scripts/load_breeds.py).


-- 02_seed_reference.sql içeriği
-- -----------------------------------------------------------------------------
-- Roller
-- -----------------------------------------------------------------------------
INSERT INTO roles (id, code, name) VALUES
    (1, 'customer', 'Müşteri'),
    (2, 'admin',    'Yönetici'),
    (3, 'cashier',  'Kasiyer'),
    (4, 'vet',      'Veteriner Hekim');

-- -----------------------------------------------------------------------------
-- Şubeler
-- -----------------------------------------------------------------------------
INSERT INTO branches (id, code, name, city, district, address, phone, opened_at) VALUES
    (1, 'KDK', 'VetCare Kadıköy',   'İstanbul', 'Kadıköy',  'Caferağa Mah. Moda Cad. No:42',      '0216 345 12 01', '2019-03-11'),
    (2, 'BSK', 'VetCare Beşiktaş',  'İstanbul', 'Beşiktaş', 'Sinanpaşa Mah. Çarşı Cad. No:17',    '0212 260 88 02', '2020-07-06'),
    (3, 'ATS', 'VetCare Ataşehir',  'İstanbul', 'Ataşehir', 'Barbaros Mah. Mimar Sinan Cad. No:9','0216 688 45 03', '2022-01-24');

-- -----------------------------------------------------------------------------
-- Kategoriler (öz-referanslı hiyerarşi: üst kategori -> alt kategori)
-- -----------------------------------------------------------------------------
INSERT INTO categories (id, name, parent_id, description) VALUES
    (1,  'Mama',              NULL, 'Kedi, köpek ve kuş mamaları'),
    (2,  'Kedi Maması',          1, 'Kuru ve yaş kedi mamaları'),
    (3,  'Köpek Maması',         1, 'Kuru ve yaş köpek mamaları'),
    (4,  'Kuş Yemi',             1, 'Muhabbet kuşu, kanarya ve papağan yemleri'),
    (5,  'İlaç',              NULL, 'Reçeteli ve reçetesiz veteriner ilaçları'),
    (6,  'Antibiyotik',          5, 'Bakteriyel enfeksiyonlarda kullanılan ilaçlar'),
    (7,  'Parazit Kontrolü',     5, 'İç ve dış parazit uygulamaları'),
    (8,  'Aşı',                  5, 'Koruyucu aşı ürünleri'),
    (9,  'Takviye',           NULL, 'Vitamin, mineral ve destek ürünleri'),
    (10, 'Vitamin & Mineral',    9, 'Günlük vitamin ve mineral takviyeleri'),
    (11, 'Eklem & Kemik',        9, 'Eklem sağlığı destek ürünleri'),
    (12, 'Aksesuar',          NULL, 'Tasma, künye ve gezdirme ekipmanları'),
    (13, 'Tasma & Gezdirme',    12, 'Tasma, göğüs tasması ve gezdirme kayışları'),
    (14, 'Oyuncak',           NULL, 'Kedi ve köpek oyuncakları'),
    (15, 'Bakım & Hijyen',    NULL, 'Şampuan, kulak/göz bakımı ve kum ürünleri'),
    (16, 'Kedi Kumu',           15, 'Bentonit, silika ve topaklanan kumlar');

-- -----------------------------------------------------------------------------
-- Tedarikçiler
-- -----------------------------------------------------------------------------
INSERT INTO suppliers (id, name, contact_name, phone, email, city, tax_no) VALUES
    (1, 'VetPharm İlaç A.Ş.',        'Selin Aydın',    '0212 444 10 10', 'siparis@vetpharm.com.tr',  'İstanbul', '1230456789'),
    (2, 'Anadolu Pet Gıda',          'Murat Kılıç',    '0312 555 20 20', 'satis@anadolupet.com.tr',  'Ankara',   '9876543210'),
    (3, 'Marmara Ziraat Tedarik',    'Hakan Demir',    '0224 333 30 30', 'tedarik@marmaraziraat.com','Bursa',    '4567891230'),
    (4, 'PetAccessory Ltd.',         'Elif Şahin',     '0232 777 40 40', 'info@petaccessory.com',    'İzmir',    '3216549870'),
    (5, 'Ege Vet Medikal',           'Onur Yılmaz',    '0232 888 50 50', 'medikal@egevet.com',       'İzmir',    '7891234560'),
    (6, 'Kuş Dünyası Ticaret',       'Zeynep Ak',      '0216 999 60 60', 'siparis@kusdunyasi.com',   'İstanbul', '6549873210');

-- -----------------------------------------------------------------------------
-- Ürünler  (fiyatlar kuruş cinsindendir: 44900 = 449,00 TL)
-- -----------------------------------------------------------------------------
INSERT INTO products (id, sku, name, category_id, supplier_id, unit, price_kurus, cost_kurus, requires_prescription) VALUES
    -- Kedi maması
    ( 1, 'KTM-001', 'ProPlan Kedi Maması Tavuklu 1.5 kg',        2, 2, 'paket',  44900, 32000, 0),
    ( 2, 'KTM-002', 'Royal Canin Kitten 2 kg',                    2, 2, 'paket',  64900, 47000, 0),
    ( 3, 'KTM-003', 'Whiskas Yetişkin Somonlu 1.2 kg',            2, 2, 'paket',  28900, 19000, 0),
    ( 4, 'KTM-004', "Hill's Science Plan Kısır Kedi 1.5 kg",      2, 2, 'paket',  79900, 58000, 0),
    ( 5, 'KTM-005', 'Felicia Az Tahıllı 2.5 kg',                  2, 3, 'paket',  39900, 27500, 0),
    ( 6, 'KTM-006', 'Sheba Pouch 85 g (24 lü)',                   2, 2, 'kutu',   39900, 28000, 0),
    -- Köpek maması
    ( 7, 'KPM-001', 'Pedigree Yetişkin Dana 3 kg',                3, 2, 'paket',  34900, 24000, 0),
    ( 8, 'KPM-002', 'Royal Canin Maxi Adult 4 kg',                3, 2, 'paket',  94900, 70000, 0),
    ( 9, 'KPM-003', 'ProPlan Puppy Kuzulu 3 kg',                  3, 2, 'paket',  72900, 53000, 0),
    (10, 'KPM-004', 'Reflex Plus Somonlu 4 kg',                   3, 3, 'paket',  45900, 31000, 0),
    (11, 'KPM-005', "Hill's Metabolic Köpek 2 kg",                3, 2, 'paket',  89900, 66000, 0),
    (12, 'KPM-006', 'Brit Care Tahılsız 3 kg',                    3, 3, 'paket',  61900, 44000, 0),
    -- Kuş yemi
    (13, 'KSY-001', 'Versele-Laga Muhabbet Kuşu Yemi 1 kg',       4, 6, 'paket',  21900, 14000, 0),
    (14, 'KSY-002', 'Quik Kanarya Yemi 500 g',                    4, 6, 'paket',  14900,  9000, 0),
    (15, 'KSY-003', 'Vitakraft Papağan Yemi 750 g',               4, 6, 'paket',  32900, 22000, 0),
    -- Antibiyotik (reçeteli)
    (16, 'ILK-001', 'Amoksisilin 250 mg - 20 Tablet',             6, 1, 'kutu',    8900,  5200, 1),
    (17, 'ILK-002', 'Enrofloksasin %5 Oral 50 ml',                6, 5, 'şişe',   17900, 11000, 1),
    (18, 'ILK-003', 'Metronidazol 200 mg - 20 Tablet',            6, 5, 'kutu',    9900,  6000, 1),
    (19, 'ILK-004', 'Klindamisin 150 mg - 16 Kapsül',             6, 1, 'kutu',   14900,  9500, 1),
    (20, 'ILK-005', 'Doksisiklin 100 mg - 10 Tablet',             6, 1, 'kutu',    7900,  4500, 1),
    -- Parazit kontrolü
    (21, 'PAR-001', 'Bravecto Köpek Damla 10-20 kg',              7, 5, 'adet',   89900, 62000, 1),
    (22, 'PAR-002', 'NexGard Spectra Kedi 1 Tablet',              7, 5, 'adet',   42900, 30000, 1),
    (23, 'PAR-003', 'Frontline Spot On Kedi 3 lü',                7, 5, 'kutu',   51900, 36000, 0),
    (24, 'PAR-004', 'Stronghold Kedi Damla 3 lü',                 7, 5, 'kutu',   57900, 40000, 1),
    (25, 'PAR-005', 'Drontal Plus Kedi - 2 Tablet',               7, 1, 'kutu',   22900, 15000, 1),
    (26, 'PAR-006', 'Kiltix Tasma Köpek',                         7, 1, 'adet',   31900, 21000, 0),
    -- Aşı
    (27, 'ASI-001', 'Kedi Karma Aşısı (FVRCP)',                   8, 1, 'doz',    47900, 32000, 1),
    (28, 'ASI-002', 'Kuduza Karşı Aşı',                           8, 1, 'doz',    39900, 26000, 1),
    (29, 'ASI-003', 'Köpek Karma Aşısı (DHPPi)',                  8, 1, 'doz',    52900, 35000, 1),
    (30, 'ASI-004', 'Kedi Lösemi Aşısı (FeLV)',                   8, 1, 'doz',    44900, 30000, 1),
    (31, 'ASI-005', 'Leptospiroz Aşısı',                          8, 5, 'doz',    36900, 24000, 1),
    -- Vitamin & mineral
    (32, 'TKV-001', 'Nutrivet Kedi Multivitamin 100 ml',         10, 3, 'şişe',   18900, 12000, 0),
    (33, 'TKV-002', 'B-Complex Damla 50 ml',                     10, 5, 'şişe',   13900,  8500, 0),
    (34, 'TKV-003', 'Balık Yağı Omega-3 250 ml',                 10, 3, 'şişe',   24900, 16000, 0),
    (35, 'TKV-004', 'Probiyotik Toz 30 Saşe',                    10, 5, 'kutu',   29900, 19000, 0),
    (36, 'TKV-005', 'Kalsiyum Takviyesi 200 Tablet',             10, 1, 'kutu',   15900,  9500, 0),
    -- Eklem & kemik
    (37, 'TKV-006', 'Glukozamin & Kondroitin 90 Tablet',          11, 3, 'kutu',   39900, 26000, 0),
    (38, 'TKV-007', 'Eklem Plus Şurup 200 ml',                   11, 5, 'şişe',   27900, 18000, 0),
    (39, 'TKV-008', 'MSM Kondroitin Köpek 60 Tablet',            11, 3, 'kutu',   34900, 23000, 0),
    -- Tasma & gezdirme
    (40, 'AKS-001', 'Deri Tasma Orta Boy',                       13, 4, 'adet',   34900, 21000, 0),
    (41, 'AKS-002', 'Göğüs Tasması Büyük Irk',                   13, 4, 'adet',   42900, 26000, 0),
    (42, 'AKS-003', 'Otomatik Gezdirme Tasması 5 m',             13, 4, 'adet',   57900, 37000, 0),
    (43, 'AKS-004', 'H Tipi Tasma Kedi',                         13, 4, 'adet',   19900, 11000, 0),
    (44, 'AKS-005', 'İsimlikli Künye',                           13, 4, 'adet',   14900,  7000, 0),
    -- Oyuncak
    (45, 'OYN-001', 'Tüylü Olta Kedi Oyuncağı',                  14, 4, 'adet',   12900,  6000, 0),
    (46, 'OYN-002', 'Kong Diş İpi',                              14, 4, 'adet',   18900,  9000, 0),
    (47, 'OYN-003', 'Zilli Top Seti (3 lü)',                     14, 4, 'set',     9900,  4500, 0),
    (48, 'OYN-004', 'Kedi Tırmalama Kartonu',                    14, 4, 'adet',   24900, 13000, 0),
    (49, 'OYN-005', 'Yavru Köpek Diş Halkası',                   14, 4, 'adet',   15900,  7500, 0),
    -- Kedi kumu
    (50, 'KUM-001', 'Bentonit Kedi Kumu 10 L',                   16, 3, 'torba',  24900, 15000, 0),
    (51, 'KUM-002', 'Silika Kristal Kum 5 L',                    16, 3, 'torba',  32900, 20000, 0),
    (52, 'KUM-003', 'Topaklanan Kedi Kumu 15 L',                 16, 3, 'torba',  34900, 22000, 0),
    -- Bakım & hijyen
    (53, 'BKM-001', 'Pet Şampuanı 500 ml',                       15, 4, 'şişe',   17900, 10000, 0),
    (54, 'BKM-002', 'Kulak Temizleme Solüsyonu 100 ml',          15, 5, 'şişe',   12900,  7500, 0),
    (55, 'BKM-003', 'Göz Temizleme Pedi (100 lü)',               15, 4, 'paket',   8900,  4500, 0),
    (56, 'BKM-004', 'Tüy Toplayıcı Rulo',                        15, 4, 'adet',   21900, 12000, 0),
    (57, 'BKM-005', 'Diş Fırçası & Macun Seti',                  15, 4, 'set',    26900, 15000, 0);

-- -----------------------------------------------------------------------------
-- Ürün-Tedarikçi (N-N): her ürünün birincil tedarikçisi
-- -----------------------------------------------------------------------------
INSERT INTO product_suppliers (product_id, supplier_id, supply_price, lead_time_days, is_primary)
SELECT p.id,
       p.supplier_id,
       p.cost_kurus,
       ((p.id * 3) % 7) + 1,
       1
  FROM products p
 WHERE p.supplier_id IS NOT NULL;

-- Bazı ürünlerin alternatif (ikincil) tedarikçisi de vardır
INSERT INTO product_suppliers (product_id, supplier_id, supply_price, lead_time_days, is_primary)
SELECT p.id, 3, CAST(p.cost_kurus * 1.08 AS INTEGER), 5, 0
  FROM products p
 WHERE p.id % 5 = 0 AND p.supplier_id <> 3;

INSERT INTO product_suppliers (product_id, supplier_id, supply_price, lead_time_days, is_primary)
SELECT p.id, 5, CAST(p.cost_kurus * 1.12 AS INTEGER), 2, 0
  FROM products p
 WHERE p.id % 7 = 0 AND p.supplier_id <> 5;

-- -----------------------------------------------------------------------------
-- Şube stokları (N-N): her ürün her şubede stoklanır.
-- Miktarlar deterministik bir formülle dağıtılır (tekrar üretilebilir).
-- -----------------------------------------------------------------------------
INSERT INTO inventory (product_id, branch_id, quantity, reorder_level)
SELECT p.id,
       b.id,
       60 + ((p.id * 17 + b.id * 29) % 140),
       CASE WHEN p.category_id IN (6, 7, 8) THEN 8 ELSE 15 END
  FROM products p
 CROSS JOIN branches b;

-- -----------------------------------------------------------------------------
-- Bilinçli olarak kritik stokta bırakılan ürünler (rapor demosu için)
-- -----------------------------------------------------------------------------
UPDATE inventory SET quantity = 4  WHERE product_id = 21 AND branch_id = 1;
UPDATE inventory SET quantity = 2  WHERE product_id = 27 AND branch_id = 2;
UPDATE inventory SET quantity = 6  WHERE product_id = 8  AND branch_id = 3;
UPDATE inventory SET quantity = 0  WHERE product_id = 31 AND branch_id = 1;
UPDATE inventory SET quantity = 3  WHERE product_id = 50 AND branch_id = 2;
UPDATE inventory SET quantity = 7  WHERE product_id = 16 AND branch_id = 3;
UPDATE inventory SET quantity = 5  WHERE product_id = 42 AND branch_id = 1;
UPDATE inventory SET quantity = 1  WHERE product_id = 24 AND branch_id = 2;

-- Irk kataloğu (Data/breeds.csv — dog.ceo API)
-- breeds: 169 satır
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (1, 'affenpinscher', 'Köpek', 'Affenpinscher', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (2, 'african/wild', 'Köpek', 'Wild African Wild Dog', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (3, 'airedale', 'Köpek', 'Airedale Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (4, 'akita', 'Köpek', 'Akita', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (5, 'appenzeller', 'Köpek', 'Appenzeller', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (6, 'australian/kelpie', 'Köpek', 'Kelpie Australian', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (7, 'australian/shepherd', 'Köpek', 'Shepherd Australian', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (8, 'bakharwal/indian', 'Köpek', 'Indian Bakharwal', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (9, 'basenji', 'Köpek', 'Basenji', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (10, 'beagle', 'Köpek', 'Beagle', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (11, 'bluetick', 'Köpek', 'Bluetick Coonhound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (12, 'bolognese', 'Köpek', 'Bolognese', 'kucuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (13, 'borzoi', 'Köpek', 'Borzoi', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (14, 'bouvier', 'Köpek', 'Bouvier des Flandres', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (15, 'boxer', 'Köpek', 'Boxer', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (16, 'brabancon', 'Köpek', 'Brabançon', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (17, 'briard', 'Köpek', 'Briard', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (18, 'buhund/norwegian', 'Köpek', 'Norwegian Buhund', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (19, 'bulldog/boston', 'Köpek', 'Boston Bulldog', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (20, 'bulldog/english', 'Köpek', 'English Bulldog', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (21, 'bulldog/french', 'Köpek', 'French Bulldog', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (22, 'bullterrier/staffordshire', 'Köpek', 'Staffordshire Bull Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (23, 'cattledog/australian', 'Köpek', 'Australian Cattle Dog', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (24, 'cavapoo', 'Köpek', 'Cavapoo', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (25, 'chihuahua', 'Köpek', 'Chihuahua', 'kucuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (26, 'chinook', 'Köpek', 'Chinook', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (27, 'chippiparai/indian', 'Köpek', 'Indian Chippiparai', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (28, 'chow', 'Köpek', 'Chow Chow', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (29, 'clumber', 'Köpek', 'Clumber Spaniel', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (30, 'cockapoo', 'Köpek', 'Cockapoo', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (31, 'collie/border', 'Köpek', 'Border Collie', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (32, 'coonhound', 'Köpek', 'Coonhound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (33, 'corgi/cardigan', 'Köpek', 'Cardigan Corgi', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (34, 'cotondetulear', 'Köpek', 'Coton de Tulear', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (35, 'dachshund', 'Köpek', 'Dachshund', 'kucuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (36, 'dalmatian', 'Köpek', 'Dalmatian', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (37, 'dane/great', 'Köpek', 'Great Great Dane', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (38, 'danishswedish/farmdog', 'Köpek', 'Farmdog Danishswedish', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (39, 'deerhound/scottish', 'Köpek', 'Scottish Deerhound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (40, 'dhole', 'Köpek', 'Dhole', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (41, 'dingo', 'Köpek', 'Dingo', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (42, 'doberman', 'Köpek', 'Doberman', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (43, 'elkhound/norwegian', 'Köpek', 'Norwegian Elkhound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (44, 'entlebucher', 'Köpek', 'Entlebucher', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (45, 'eskimo', 'Köpek', 'American Eskimo', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (46, 'finnish/lapphund', 'Köpek', 'Lapphund Finnish', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (47, 'frise/bichon', 'Köpek', 'Bichon Frise', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (48, 'gaddi/indian', 'Köpek', 'Indian Gaddi', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (49, 'german/shepherd', 'Köpek', 'Shepherd German', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (50, 'greyhound/indian', 'Köpek', 'Indian Greyhound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (51, 'greyhound/italian', 'Köpek', 'Italian Greyhound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (52, 'groenendael', 'Köpek', 'Groenendael', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (53, 'havanese', 'Köpek', 'Havanese', 'kucuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (54, 'hound/afghan', 'Köpek', 'Afghan Hound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (55, 'hound/basset', 'Köpek', 'Basset Hound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (56, 'hound/blood', 'Köpek', 'Blood Hound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (57, 'hound/english', 'Köpek', 'English Hound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (58, 'hound/ibizan', 'Köpek', 'Ibizan Hound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (59, 'hound/plott', 'Köpek', 'Plott Hound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (60, 'hound/walker', 'Köpek', 'Walker Hound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (61, 'husky', 'Köpek', 'Husky', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (62, 'keeshond', 'Köpek', 'Keeshond', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (63, 'kelpie', 'Köpek', 'Kelpie', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (64, 'kombai', 'Köpek', 'Kombai', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (65, 'komondor', 'Köpek', 'Komondor', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (66, 'kuvasz', 'Köpek', 'Kuvasz', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (67, 'labradoodle', 'Köpek', 'Labradoodle', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (68, 'labrador', 'Köpek', 'Labrador Retriever', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (69, 'leonberg', 'Köpek', 'Leonberger', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (70, 'lhasa', 'Köpek', 'Lhasa Apso', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (71, 'lundehund/norwegian', 'Köpek', 'Norwegian Lundehund', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (72, 'malamute', 'Köpek', 'Alaskan Malamute', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (73, 'malinois', 'Köpek', 'Belgian Malinois', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (74, 'maltese', 'Köpek', 'Maltese', 'kucuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (75, 'mastiff/bull', 'Köpek', 'Bull Mastiff', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (76, 'mastiff/english', 'Köpek', 'English Mastiff', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (77, 'mastiff/indian', 'Köpek', 'Indian Mastiff', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (78, 'mastiff/tibetan', 'Köpek', 'Tibetan Mastiff', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (79, 'mexicanhairless', 'Köpek', 'Mexican Hairless', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (80, 'mix', 'Köpek', 'Mixed Breed', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (81, 'mountain/bernese', 'Köpek', 'Bernese Mountain Dog', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (82, 'mountain/swiss', 'Köpek', 'Swiss Mountain Dog', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (83, 'mudhol/indian', 'Köpek', 'Indian Mudhol', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (84, 'mudi', 'Köpek', 'Mudi', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (85, 'newfoundland', 'Köpek', 'Newfoundland', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (86, 'otterhound', 'Köpek', 'Otterhound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (87, 'ovcharka/caucasian', 'Köpek', 'Caucasian Ovcharka', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (88, 'papillon', 'Köpek', 'Papillon', 'kucuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (89, 'pariah/indian', 'Köpek', 'Indian Pariah', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (90, 'pekinese', 'Köpek', 'Pekingese', 'kucuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (91, 'pembroke', 'Köpek', 'Pembroke Welsh Corgi', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (92, 'pinscher/miniature', 'Köpek', 'Miniature Pinscher', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (93, 'pitbull', 'Köpek', 'Pit Bull', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (94, 'pointer/german', 'Köpek', 'German Pointer', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (95, 'pointer/germanlonghair', 'Köpek', 'Germanlonghair Pointer', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (96, 'pomeranian', 'Köpek', 'Pomeranian', 'kucuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (97, 'poodle/medium', 'Köpek', 'Medium Poodle', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (98, 'poodle/miniature', 'Köpek', 'Miniature Poodle', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (99, 'poodle/standard', 'Köpek', 'Standard Poodle', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (100, 'poodle/toy', 'Köpek', 'Toy Poodle', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (101, 'pug', 'Köpek', 'Pug', 'kucuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (102, 'puggle', 'Köpek', 'Puggle', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (103, 'pyrenees', 'Köpek', 'Pyrenean', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (104, 'rajapalayam/indian', 'Köpek', 'Indian Rajapalayam', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (105, 'redbone', 'Köpek', 'Redbone Coonhound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (106, 'retriever/chesapeake', 'Köpek', 'Chesapeake Retriever', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (107, 'retriever/curly', 'Köpek', 'Curly Retriever', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (108, 'retriever/flatcoated', 'Köpek', 'Flatcoated Retriever', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (109, 'retriever/golden', 'Köpek', 'Golden Retriever', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (110, 'ridgeback/rhodesian', 'Köpek', 'Rhodesian Ridgeback', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (111, 'rottweiler', 'Köpek', 'Rottweiler', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (112, 'rough/collie', 'Köpek', 'Collie Rough', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (113, 'saluki', 'Köpek', 'Saluki', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (114, 'samoyed', 'Köpek', 'Samoyed', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (115, 'schipperke', 'Köpek', 'Schipperke', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (116, 'schnauzer/giant', 'Köpek', 'Giant Schnauzer', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (117, 'schnauzer/miniature', 'Köpek', 'Miniature Schnauzer', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (118, 'segugio/italian', 'Köpek', 'Italian Segugio', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (119, 'setter/english', 'Köpek', 'English Setter', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (120, 'setter/gordon', 'Köpek', 'Gordon Setter', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (121, 'setter/irish', 'Köpek', 'Irish Setter', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (122, 'sharpei', 'Köpek', 'Shar Pei', 'kucuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (123, 'sheepdog/english', 'Köpek', 'English Sheepdog', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (124, 'sheepdog/indian', 'Köpek', 'Indian Sheepdog', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (125, 'sheepdog/shetland', 'Köpek', 'Shetland Sheepdog', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (126, 'shiba', 'Köpek', 'Shiba Inu', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (127, 'shihtzu', 'Köpek', 'Shih Tzu', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (128, 'spaniel/blenheim', 'Köpek', 'Blenheim Spaniel', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (129, 'spaniel/brittany', 'Köpek', 'Brittany Spaniel', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (130, 'spaniel/cocker', 'Köpek', 'Cocker Spaniel', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (131, 'spaniel/irish', 'Köpek', 'Irish Spaniel', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (132, 'spaniel/japanese', 'Köpek', 'Japanese Spaniel', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (133, 'spaniel/sussex', 'Köpek', 'Sussex Spaniel', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (134, 'spaniel/welsh', 'Köpek', 'Welsh Spaniel', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (135, 'spitz/indian', 'Köpek', 'Indian Spitz', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (136, 'spitz/japanese', 'Köpek', 'Japanese Spitz', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (137, 'springer/english', 'Köpek', 'English Springer', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (138, 'stbernard', 'Köpek', 'St. Bernard', 'buyuk', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (139, 'terrier/american', 'Köpek', 'American Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (140, 'terrier/andalusian', 'Köpek', 'Andalusian Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (141, 'terrier/australian', 'Köpek', 'Australian Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (142, 'terrier/bedlington', 'Köpek', 'Bedlington Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (143, 'terrier/border', 'Köpek', 'Border Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (144, 'terrier/boston', 'Köpek', 'Boston Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (145, 'terrier/cairn', 'Köpek', 'Cairn Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (146, 'terrier/dandie', 'Köpek', 'Dandie Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (147, 'terrier/fox', 'Köpek', 'Fox Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (148, 'terrier/irish', 'Köpek', 'Irish Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (149, 'terrier/kerryblue', 'Köpek', 'Kerryblue Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (150, 'terrier/lakeland', 'Köpek', 'Lakeland Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (151, 'terrier/norfolk', 'Köpek', 'Norfolk Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (152, 'terrier/norwich', 'Köpek', 'Norwich Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (153, 'terrier/patterdale', 'Köpek', 'Patterdale Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (154, 'terrier/russell', 'Köpek', 'Russell Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (155, 'terrier/scottish', 'Köpek', 'Scottish Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (156, 'terrier/sealyham', 'Köpek', 'Sealyham Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (157, 'terrier/silky', 'Köpek', 'Silky Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (158, 'terrier/tibetan', 'Köpek', 'Tibetan Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (159, 'terrier/toy', 'Köpek', 'Toy Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (160, 'terrier/welsh', 'Köpek', 'Welsh Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (161, 'terrier/westhighland', 'Köpek', 'Westhighland Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (162, 'terrier/wheaten', 'Köpek', 'Wheaten Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (163, 'terrier/yorkshire', 'Köpek', 'Yorkshire Terrier', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (164, 'tervuren', 'Köpek', 'Tervuren', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (165, 'vizsla', 'Köpek', 'Vizsla', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (166, 'waterdog/spanish', 'Köpek', 'Spanish Water Dog', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (167, 'weimaraner', 'Köpek', 'Weimaraner', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (168, 'whippet', 'Köpek', 'Whippet', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');
INSERT INTO "breeds" ("id", "breed_key", "species", "name", "size_class", "source", "created_at") VALUES (169, 'wolfhound/irish', 'Köpek', 'Irish Wolfhound', 'orta', 'dog.ceo API', '2026-12-14 05:39:38');


-- =============================================================================
--  BÖLÜM 6  ÖRNEK VERİ (kullanıcı, hayvan, randevu, sipariş, satış, ödeme)
-- =============================================================================
-- Bu bölüm Scripts/seed.py tarafından üretilmiş gerçek veriyi yansıtır.
-- Rastgelelik sabit tohumla (random.seed(42)) üretildiği için tekrar
-- üretilebilir; tarihler üretim anına göre son 6 aya yayılmıştır.
-- NOT: roles, branches, categories, suppliers, products, product_suppliers,
-- inventory Bölüm 5'te zaten eklendi → tekrar eklenmez (UNIQUE ihlali olur).


-- Trigger'lar veri yüklerken stok düşürmesin: geçici olarak kaldır
DROP TRIGGER IF EXISTS trg_order_items_stock;
DROP TRIGGER IF EXISTS trg_order_items_stock_back;

-- users: 29 satır
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (1, 'admin@vetcare.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Sistem Yöneticisi', '0216 000 00 01', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (2, 'vet1@vetcare.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Dr. Aslı Vural', '0550 214 13 45', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (3, 'vet2@vetcare.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Dr. Tolga Şen', '0537 328 27 23', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (4, 'vet3@vetcare.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Dr. Burcu Ergin', '0551 858 79 21', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (5, 'kasiyer1@vetcare.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Cem Yalçın', '0548 532 14 13', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (6, 'kasiyer2@vetcare.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Hale Özkan', '0532 323 39 74', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (7, 'kasiyer3@vetcare.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Serdar Bozkurt', '0549 127 81 35', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (8, 'kasiyer4@vetcare.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Nilay Aksoy', '0552 765 99 79', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (9, 'kasiyer5@vetcare.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Uğur Şimşek', '0543 325 67 85', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (10, 'ayse.yilmaz@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Ayşe Yılmaz', '0555 990 10 30', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (11, 'mehmet.kaya@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Mehmet Kaya', '0543 448 45 29', 'Bursa', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (12, 'zeynep.demir@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Zeynep Demir', '0554 444 23 21', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (13, 'ahmet.celik@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Ahmet Çelik', '0533 467 54 87', 'Kocaeli', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (14, 'elif.sahin@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Elif Şahin', '0555 144 68 78', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (15, 'mustafa.aydin@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Mustafa Aydın', '0542 180 80 47', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (16, 'fatma.ozturk@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Fatma Öztürk', '0550 733 56 83', 'İzmir', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (17, 'emre.arslan@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Emre Arslan', '0552 171 15 94', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (18, 'merve.dogan@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Merve Doğan', '0554 396 20 39', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (19, 'burak.koc@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Burak Koç', '0533 489 45 68', 'İzmir', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (20, 'selin.kurt@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Selin Kurt', '0541 266 57 55', 'Bursa', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (21, 'cemal.yildiz@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Cemal Yıldız', '0551 373 99 97', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (22, 'derya.aslan@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Derya Aslan', '0532 723 91 31', 'Bursa', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (23, 'okan.tunc@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Okan Tunç', '0553 350 30 69', 'Ankara', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (24, 'pinar.gunes@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Pınar Güneş', '0538 755 98 81', 'Kocaeli', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (25, 'serkan.aktas@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Serkan Aktaş', '0551 432 17 39', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (26, 'deniz.polat@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Deniz Polat', '0531 924 50 61', 'İzmir', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (27, 'hakan.erdem@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Hakan Erdem', '0532 316 82 50', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (28, 'sibel.korkmaz@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Sibel Korkmaz', '0550 611 60 92', 'İstanbul', 1, '2026-12-14 05:39:38');
INSERT INTO "users" ("id", "email", "password_hash", "full_name", "phone", "city", "is_active", "created_at") VALUES (29, 'kerem.unal@ornek.com', 'scrypt:32768:8:1$54TNDxwIVYl6rVmB$e6e275869582eae5d9823e432f3f000b55ea8002927715106f036fb1dad6b492b6f26987369ab706ef89f5c7f79aaa96238c637182ff5e673007434651e451e8', 'Kerem Ünal', '0534 371 27 41', 'Kocaeli', 1, '2026-12-14 05:39:38');

-- user_roles: 29 satır
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (1, 2);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (2, 4);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (3, 4);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (4, 4);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (5, 3);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (6, 3);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (7, 3);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (8, 3);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (9, 3);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (10, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (11, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (12, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (13, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (14, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (15, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (16, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (17, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (18, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (19, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (20, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (21, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (22, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (23, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (24, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (25, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (26, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (27, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (28, 1);
INSERT INTO "user_roles" ("user_id", "role_id") VALUES (29, 1);

-- cashiers: 5 satır
INSERT INTO "cashiers" ("id", "user_id", "branch_id", "employee_no", "hired_at", "is_active") VALUES (1, 5, 1, 'KS-1000', '2024-08-28', 1);
INSERT INTO "cashiers" ("id", "user_id", "branch_id", "employee_no", "hired_at", "is_active") VALUES (2, 6, 2, 'KS-1001', '2023-09-24', 1);
INSERT INTO "cashiers" ("id", "user_id", "branch_id", "employee_no", "hired_at", "is_active") VALUES (3, 7, 3, 'KS-1002', '2023-11-23', 1);
INSERT INTO "cashiers" ("id", "user_id", "branch_id", "employee_no", "hired_at", "is_active") VALUES (4, 8, 1, 'KS-1003', '2024-02-07', 1);
INSERT INTO "cashiers" ("id", "user_id", "branch_id", "employee_no", "hired_at", "is_active") VALUES (5, 9, 2, 'KS-1004', '2024-11-25', 1);

-- pets: 25 satır
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (1, 10, 'Pamuk', 'Köpek', 'Beagle', NULL, '2020-09-09', 4.1, 'E', '900217734861', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (2, 11, 'Boncuk', 'Köpek', 'Labrador', NULL, '2019-05-15', 33.3, 'D', '900740389325', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (3, 12, 'Şeker', 'Kedi', 'Siamese', NULL, '2022-02-02', 25.1, 'D', '900668132202', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (4, 13, 'Zeytin', 'Kuş', 'Papağan', NULL, '2015-07-08', 36.2, 'E', '900830448745', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (5, 14, 'Karamel', 'Kedi', 'Scottish Fold', NULL, '2018-10-05', 31.6, 'D', '900219778234', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (6, 15, 'Mia', 'Kuş', 'Muhabbet Kuşu', NULL, '2021-07-13', 19.2, 'D', '900637500247', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (7, 16, 'Leo', 'Köpek', 'Golden Retriever', NULL, '2020-09-17', 36.6, 'D', '900786066793', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (8, 17, 'Tarçın', 'Diğer', 'Hamster', NULL, '2019-07-30', 6.7, 'E', '900679153816', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (9, 18, 'Fındık', 'Diğer', 'Hamster', NULL, '2016-02-08', 25.3, 'D', '900120912992', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (10, 19, 'Badem', 'Kedi', 'Van Kedisi', NULL, '2015-12-27', 36.9, 'D', '900357109965', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (11, 20, 'Fıstık', 'Kedi', 'Scottish Fold', NULL, '2023-09-15', 39.8, 'E', '900885879795', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (12, 21, 'Luna', 'Tavşan', 'Hollanda Lop', NULL, '2017-04-03', 41.1, 'E', '900237859287', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (13, 22, 'Max', 'Tavşan', 'Hollanda Lop', NULL, '2015-10-15', 11.4, 'D', '900327416584', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (14, 23, 'Duman', 'Diğer', 'Hamster', NULL, '2017-12-08', 30.0, 'D', '900821218382', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (15, 24, 'Gofret', 'Kuş', 'Papağan', NULL, '2021-06-29', 19.1, 'E', '900341266931', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (16, 25, 'Pati', 'Kedi', 'Tekir', NULL, '2022-08-13', 24.8, 'E', '900731832764', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (17, 26, 'Kiraz', 'Köpek', 'Golden Retriever', NULL, '2026-04-29', 29.8, 'E', '900345824373', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (18, 27, 'Mısır', 'Kedi', 'Tekir', NULL, '2016-04-02', 36.1, 'E', '900652070932', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (19, 28, 'Rüzgar', 'Köpek', 'Sokak Köpeği', NULL, '2023-04-14', 20.5, 'E', '900876693898', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (20, 29, 'Yıldız', 'Diğer', 'Kaplumbağa', NULL, '2019-12-11', 10.4, 'D', '900967043303', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (21, 10, 'Çakıl', 'Tavşan', 'Hollanda Lop', NULL, '2024-04-09', 4.3, 'D', '900480424119', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (22, 11, 'Köpük', 'Tavşan', 'Angora', NULL, '2021-10-18', 36.3, 'E', '900823019672', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (23, 12, 'Minnoş', 'Kedi', 'Siamese', NULL, '2025-09-22', 30.7, 'E', '900366992705', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (24, 13, 'Tosun', 'Köpek', 'Husky', NULL, '2024-04-09', 19.0, 'D', '900297018781', NULL, '2026-12-14 05:39:38');
INSERT INTO "pets" ("id", "owner_id", "name", "species", "breed", "breed_id", "birth_date", "weight_kg", "gender", "microchip_no", "notes", "created_at") VALUES (25, 14, 'Maviş', 'Kuş', 'Muhabbet Kuşu', NULL, '2021-03-21', 36.8, 'E', '900575808013', NULL, '2026-12-14 05:39:38');

-- appointments: 87 satır
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (1, 1, 4, 3, '2026-10-05 08:39:38', 'COMPLETED', 'Yıllık genel kontrol', 'Sağlıklı, aşı takvimi güncellendi', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (2, 1, 3, 2, '2026-11-23 02:39:38', 'COMPLETED', 'Kulak enfeksiyonu şüphesi', 'Gastroenterit', NULL, 75000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (3, 1, 2, 1, '2025-11-07 03:39:38', 'COMPLETED', 'Diş taşı temizliği', 'Hafif üst solunum yolu enfeksiyonu', NULL, 75000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (4, 2, 2, 3, '2026-07-27 02:39:38', 'COMPLETED', 'Deri döküntüsü', 'Hafif üst solunum yolu enfeksiyonu', NULL, 75000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (5, 2, 2, 2, '2026-08-12 03:39:38', 'COMPLETED', 'Kusma ve ishal', 'Orta kulak enfeksiyonu', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (6, 2, 2, 3, '2026-10-18 00:39:38', 'COMPLETED', 'Kulak enfeksiyonu şüphesi', 'Orta kulak enfeksiyonu', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (7, 2, 2, 2, '2025-03-29 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (8, 2, 4, 3, '2027-01-20 12:39:38', 'SCHEDULED', 'Kısırlaştırma öncesi muayene', NULL, NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (9, 3, 3, 3, '2025-12-18 00:39:38', 'COMPLETED', 'Aşı uygulaması', 'Orta kulak enfeksiyonu', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (10, 3, 4, 1, '2026-06-23 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (11, 3, 4, 2, '2027-01-26 12:39:38', 'SCHEDULED', 'Kulak enfeksiyonu şüphesi', NULL, NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (12, 4, 3, 1, '2026-10-08 02:39:38', 'COMPLETED', 'Yıllık genel kontrol', 'Alerjik dermatit', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (13, 5, 2, 2, '2026-09-09 00:39:38', 'COMPLETED', 'Kısırlaştırma öncesi muayene', 'Orta kulak enfeksiyonu', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (14, 5, 3, 3, '2026-05-27 00:39:38', 'COMPLETED', 'İştahsızlık şikayeti', 'Orta kulak enfeksiyonu', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (15, 5, 2, 1, '2026-08-26 02:39:38', 'COMPLETED', 'Topallama', 'Diş eti iltihabı', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (16, 5, 4, 1, '2025-04-02 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (17, 5, 2, 2, '2026-12-23 14:39:38', 'SCHEDULED', 'Deri döküntüsü', NULL, NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (18, 6, 3, 1, '2026-04-03 03:39:38', 'COMPLETED', 'Deri döküntüsü', 'Sağlıklı, aşı takvimi güncellendi', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (19, 6, 3, 1, '2026-09-16 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (20, 7, 4, 2, '2026-11-05 07:39:38', 'COMPLETED', 'Topallama', 'Obezite riski, diyet önerildi', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (21, 7, 2, 3, '2026-11-02 02:39:38', 'COMPLETED', 'Kısırlaştırma öncesi muayene', 'Obezite riski, diyet önerildi', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (22, 8, 4, 2, '2026-09-22 04:39:38', 'COMPLETED', 'Kusma ve ishal', 'Alerjik dermatit', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (23, 8, 4, 3, '2025-12-13 06:39:38', 'COMPLETED', 'Kulak enfeksiyonu şüphesi', 'Gastroenterit', NULL, 75000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (24, 8, 2, 2, '2026-06-22 04:39:38', 'COMPLETED', 'Topallama', 'Gastroenterit', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (25, 8, 2, 2, '2025-05-25 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (26, 9, 2, 3, '2026-06-06 07:39:38', 'COMPLETED', 'Kulak enfeksiyonu şüphesi', 'Orta kulak enfeksiyonu', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (27, 9, 4, 3, '2026-04-05 02:39:38', 'COMPLETED', 'Deri döküntüsü', 'Obezite riski, diyet önerildi', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (28, 9, 2, 1, '2025-10-22 02:39:38', 'COMPLETED', 'Kısırlaştırma öncesi muayene', 'Gastroenterit', NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (29, 9, 3, 3, '2026-06-05 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (30, 10, 4, 2, '2026-04-10 06:39:38', 'COMPLETED', 'Diş taşı temizliği', 'Alerjik dermatit', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (31, 10, 3, 3, '2026-07-06 00:39:38', 'COMPLETED', 'Deri döküntüsü', 'Alerjik dermatit', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (32, 10, 3, 3, '2026-09-08 05:39:38', 'COMPLETED', 'İştahsızlık şikayeti', 'Obezite riski, diyet önerildi', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (33, 11, 4, 2, '2026-05-09 08:39:38', 'COMPLETED', 'Diş taşı temizliği', 'Sağlıklı, aşı takvimi güncellendi', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (34, 11, 2, 2, '2026-04-15 01:39:38', 'COMPLETED', 'Topallama', 'Obezite riski, diyet önerildi', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (35, 11, 3, 1, '2025-04-08 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (36, 12, 2, 3, '2026-01-25 08:39:38', 'COMPLETED', 'Kusma ve ishal', 'Orta kulak enfeksiyonu', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (37, 12, 3, 2, '2025-10-31 02:39:38', 'COMPLETED', 'Kulak enfeksiyonu şüphesi', 'Diş eti iltihabı', NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (38, 12, 2, 1, '2026-10-25 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (39, 13, 2, 2, '2026-09-07 05:39:38', 'COMPLETED', 'Aşı uygulaması', 'Hafif üst solunum yolu enfeksiyonu', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (40, 13, 3, 3, '2026-02-01 08:39:38', 'COMPLETED', 'Kusma ve ishal', 'Gastroenterit', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (41, 13, 3, 3, '2026-02-08 08:39:38', 'COMPLETED', 'Kusma ve ishal', 'Obezite riski, diyet önerildi', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (42, 14, 3, 1, '2026-04-03 06:39:38', 'COMPLETED', 'Kısırlaştırma öncesi muayene', 'Obezite riski, diyet önerildi', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (43, 14, 2, 2, '2026-07-05 01:39:38', 'COMPLETED', 'Kusma ve ishal', 'Alerjik dermatit', NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (44, 14, 4, 1, '2026-07-04 04:39:38', 'COMPLETED', 'Kısırlaştırma öncesi muayene', 'Orta kulak enfeksiyonu', NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (45, 14, 2, 1, '2025-04-21 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (46, 14, 4, 3, '2027-01-01 12:39:38', 'SCHEDULED', 'Topallama', NULL, NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (47, 15, 3, 2, '2026-02-14 00:39:38', 'COMPLETED', 'Kısırlaştırma öncesi muayene', 'Alerjik dermatit', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (48, 15, 4, 1, '2026-09-24 00:39:38', 'COMPLETED', 'Deri döküntüsü', 'Orta kulak enfeksiyonu', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (49, 15, 2, 3, '2026-06-13 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (50, 15, 4, 2, '2026-12-19 08:39:38', 'SCHEDULED', 'İştahsızlık şikayeti', NULL, NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (51, 16, 2, 1, '2025-11-04 01:39:38', 'COMPLETED', 'Kulak enfeksiyonu şüphesi', 'Gastroenterit', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (52, 16, 3, 2, '2026-09-27 07:39:38', 'COMPLETED', 'Aşı uygulaması', 'Hafif üst solunum yolu enfeksiyonu', NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (53, 16, 3, 3, '2026-04-08 01:39:38', 'COMPLETED', 'Kusma ve ishal', 'Alerjik dermatit', NULL, 75000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (54, 17, 2, 1, '2026-10-14 06:39:38', 'COMPLETED', 'Kısırlaştırma öncesi muayene', 'Sağlıklı, aşı takvimi güncellendi', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (55, 17, 4, 2, '2025-11-28 04:39:38', 'COMPLETED', 'Aşı uygulaması', 'Obezite riski, diyet önerildi', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (56, 17, 3, 1, '2026-01-08 05:39:38', 'COMPLETED', 'Kısırlaştırma öncesi muayene', 'Orta kulak enfeksiyonu', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (57, 17, 2, 1, '2025-04-12 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (58, 17, 3, 1, '2027-01-05 12:39:38', 'SCHEDULED', 'Diş taşı temizliği', NULL, NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (59, 18, 3, 3, '2026-06-22 02:39:38', 'COMPLETED', 'Kısırlaştırma öncesi muayene', 'Gastroenterit', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (60, 18, 2, 3, '2026-11-11 07:39:38', 'COMPLETED', 'Yıllık genel kontrol', 'Diş eti iltihabı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (61, 18, 4, 2, '2026-08-24 02:39:38', 'COMPLETED', 'Aşı uygulaması', 'Gastroenterit', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (62, 18, 4, 2, '2026-06-20 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (63, 18, 3, 2, '2026-12-22 13:39:38', 'SCHEDULED', 'Aşı uygulaması', NULL, NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (64, 19, 4, 3, '2026-03-06 08:39:38', 'COMPLETED', 'Diş taşı temizliği', 'Gastroenterit', NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (65, 19, 3, 2, '2026-02-16 06:39:38', 'COMPLETED', 'Diş taşı temizliği', 'Sağlıklı, aşı takvimi güncellendi', NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (66, 20, 3, 3, '2026-07-25 06:39:38', 'COMPLETED', 'Yıllık genel kontrol', 'Hafif üst solunum yolu enfeksiyonu', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (67, 20, 4, 3, '2026-03-14 04:39:38', 'COMPLETED', 'Kulak enfeksiyonu şüphesi', 'Gastroenterit', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (68, 20, 4, 1, '2026-07-23 01:39:38', 'COMPLETED', 'Kusma ve ishal', 'Orta kulak enfeksiyonu', NULL, 75000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (69, 20, 4, 2, '2025-08-14 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (70, 20, 2, 2, '2027-01-05 15:39:38', 'SCHEDULED', 'Kısırlaştırma öncesi muayene', NULL, NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (71, 21, 4, 3, '2026-06-01 03:39:38', 'COMPLETED', 'Kusma ve ishal', 'Gastroenterit', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (72, 21, 4, 2, '2025-12-02 05:39:38', 'COMPLETED', 'Deri döküntüsü', 'Diş eti iltihabı', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (73, 21, 4, 2, '2026-03-02 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (74, 22, 3, 1, '2026-10-04 00:39:38', 'COMPLETED', 'İştahsızlık şikayeti', 'Gastroenterit', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (75, 22, 4, 1, '2026-06-15 01:39:38', 'COMPLETED', 'Aşı uygulaması', 'Orta kulak enfeksiyonu', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (76, 23, 2, 3, '2026-10-09 02:39:38', 'COMPLETED', 'Aşı uygulaması', 'Gastroenterit', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (77, 23, 3, 2, '2026-06-27 03:39:38', 'COMPLETED', 'İştahsızlık şikayeti', 'Orta kulak enfeksiyonu', NULL, 75000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (78, 23, 4, 3, '2026-01-16 02:39:38', 'COMPLETED', 'Deri döküntüsü', 'Gastroenterit', NULL, 75000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (79, 23, 3, 3, '2025-03-24 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (80, 23, 4, 2, '2027-01-14 13:39:38', 'SCHEDULED', 'Kusma ve ishal', NULL, NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (81, 24, 3, 1, '2026-07-19 01:39:38', 'COMPLETED', 'Kusma ve ishal', 'Diş eti iltihabı', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (82, 24, 4, 3, '2026-07-07 08:39:38', 'COMPLETED', 'Yıllık genel kontrol', 'Hafif üst solunum yolu enfeksiyonu', NULL, 60000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (83, 24, 4, 2, '2026-07-01 05:39:38', 'COMPLETED', 'Deri döküntüsü', 'Obezite riski, diyet önerildi', NULL, 35000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (84, 24, 3, 1, '2026-06-09 08:39:38', 'COMPLETED', 'Aşı uygulaması', 'Aşı takvimi uygulandı', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (85, 24, 3, 2, '2026-12-25 09:39:38', 'SCHEDULED', 'Kusma ve ishal', NULL, NULL, 0);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (86, 25, 4, 2, '2026-08-14 06:39:38', 'COMPLETED', 'Kısırlaştırma öncesi muayene', 'Hafif üst solunum yolu enfeksiyonu', NULL, 45000);
INSERT INTO "appointments" ("id", "pet_id", "vet_id", "branch_id", "scheduled_at", "status", "reason", "diagnosis", "notes", "fee_kurus") VALUES (87, 1, 2, 1, '2027-01-25 15:30:00', 'SCHEDULED', 'Yıllık aşı kontrolü', NULL, NULL, 0);

-- prescriptions: 62 satır
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (1, 1, '2026-10-05 08:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (2, 2, '2026-11-23 02:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (3, 3, '2025-11-07 03:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (4, 4, '2026-07-27 02:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (5, 5, '2026-08-12 03:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (6, 7, '2025-03-29 08:39:38', 'Aşı reçetesi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (7, 9, '2025-12-18 00:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (8, 10, '2026-06-23 08:39:38', 'Aşı reçetesi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (9, 12, '2026-10-08 02:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (10, 13, '2026-09-09 00:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (11, 16, '2025-04-02 08:39:38', 'Aşı reçetesi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (12, 18, '2026-04-03 03:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (13, 19, '2026-09-16 08:39:38', 'Aşı reçetesi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (14, 20, '2026-11-05 07:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (15, 21, '2026-11-02 02:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (16, 22, '2026-09-22 04:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (17, 24, '2026-06-22 04:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (18, 25, '2025-05-25 08:39:38', 'Aşı reçetesi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (19, 26, '2026-06-06 07:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (20, 27, '2026-04-05 02:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (21, 28, '2025-10-22 02:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (22, 29, '2026-06-05 08:39:38', 'Aşı reçetesi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (23, 31, '2026-07-06 00:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (24, 32, '2026-09-08 05:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (25, 33, '2026-05-09 08:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (26, 35, '2025-04-08 08:39:38', 'Aşı reçetesi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (27, 36, '2026-01-25 08:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (28, 37, '2025-10-31 02:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (29, 38, '2026-10-25 08:39:38', 'Aşı reçetesi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (30, 39, '2026-09-07 05:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (31, 40, '2026-02-01 08:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (32, 41, '2026-02-08 08:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (33, 42, '2026-04-03 06:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (34, 43, '2026-07-05 01:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (35, 44, '2026-07-04 04:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (36, 45, '2025-04-21 08:39:38', 'Aşı reçetesi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (37, 47, '2026-02-14 00:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (38, 48, '2026-09-24 00:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (39, 49, '2026-06-13 08:39:38', 'Aşı reçetesi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (40, 51, '2025-11-04 01:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (41, 52, '2026-09-27 07:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (42, 53, '2026-04-08 01:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (43, 54, '2026-10-14 06:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (44, 57, '2025-04-12 08:39:38', 'Aşı reçetesi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (45, 59, '2026-06-22 02:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (46, 60, '2026-11-11 07:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (47, 61, '2026-08-24 02:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (48, 62, '2026-06-20 08:39:38', 'Aşı reçetesi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (49, 64, '2026-03-06 08:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (50, 66, '2026-07-25 06:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (51, 68, '2026-07-23 01:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (52, 69, '2025-08-14 08:39:38', 'Aşı reçetesi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (53, 72, '2025-12-02 05:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (54, 73, '2026-03-02 08:39:38', 'Aşı reçetesi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (55, 74, '2026-10-04 00:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (56, 76, '2026-10-09 02:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (57, 77, '2026-06-27 03:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (58, 78, '2026-01-16 02:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (59, 79, '2025-03-24 08:39:38', 'Aşı reçetesi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (60, 81, '2026-07-19 01:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (61, 83, '2026-07-01 05:39:38', 'Reçete e-reçete sistemine işlendi');
INSERT INTO "prescriptions" ("id", "appointment_id", "issued_at", "notes") VALUES (62, 84, '2026-06-09 08:39:38', 'Aşı reçetesi');

-- prescription_items: 86 satır
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (1, 1, 19, '3 gün boyunca', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (2, 1, 23, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (3, 2, 18, '12 saatte bir', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (4, 2, 19, 'Günde 2 kez', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (5, 3, 18, 'Günde 2 kez', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (6, 4, 22, '12 saatte bir', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (7, 5, 16, '3 gün boyunca', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (8, 6, 29, 'Tek doz', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (9, 7, 24, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (10, 8, 29, 'Tek doz', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (11, 9, 18, '3 gün boyunca', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (12, 9, 23, 'Günde 2 kez', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (13, 10, 16, '12 saatte bir', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (14, 10, 21, 'Günde 1 kez', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (15, 11, 29, 'Tek doz', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (16, 12, 17, '12 saatte bir', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (17, 12, 20, '12 saatte bir', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (18, 13, 31, 'Tek doz', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (19, 14, 22, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (20, 15, 26, '12 saatte bir', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (21, 16, 19, '3 gün boyunca', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (22, 17, 24, '3 gün boyunca', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (23, 18, 31, 'Tek doz', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (24, 19, 19, '3 gün boyunca', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (25, 20, 18, 'Günde 2 kez', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (26, 21, 23, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (27, 22, 31, 'Tek doz', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (28, 23, 19, '12 saatte bir', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (29, 23, 20, 'Günde 2 kez', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (30, 24, 24, '3 gün boyunca', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (31, 24, 21, 'Günde 2 kez', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (32, 25, 24, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (33, 25, 22, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (34, 26, 31, 'Tek doz', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (35, 27, 21, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (36, 27, 22, '12 saatte bir', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (37, 28, 21, 'Günde 1 kez', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (38, 29, 28, 'Tek doz', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (39, 30, 18, 'Günde 2 kez', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (40, 30, 21, '12 saatte bir', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (41, 31, 17, '12 saatte bir', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (42, 32, 16, '3 gün boyunca', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (43, 32, 22, '3 gün boyunca', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (44, 33, 22, '12 saatte bir', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (45, 33, 23, 'Günde 1 kez', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (46, 34, 18, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (47, 34, 23, '12 saatte bir', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (48, 35, 24, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (49, 35, 23, '3 gün boyunca', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (50, 36, 29, 'Tek doz', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (51, 37, 26, 'Günde 1 kez', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (52, 37, 20, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (53, 38, 17, '12 saatte bir', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (54, 38, 19, '12 saatte bir', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (55, 39, 31, 'Tek doz', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (56, 40, 16, '12 saatte bir', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (57, 41, 17, 'Günde 2 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (58, 41, 19, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (59, 42, 19, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (60, 43, 25, '12 saatte bir', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (61, 43, 23, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (62, 44, 27, 'Tek doz', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (63, 45, 22, '12 saatte bir', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (64, 46, 23, '3 gün boyunca', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (65, 47, 17, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (66, 47, 26, '3 gün boyunca', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (67, 48, 31, 'Tek doz', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (68, 49, 25, '3 gün boyunca', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (69, 49, 23, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (70, 50, 23, 'Günde 2 kez', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (71, 51, 17, '12 saatte bir', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (72, 52, 27, 'Tek doz', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (73, 53, 26, 'Günde 1 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (74, 53, 22, 'Günde 2 kez', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (75, 54, 27, 'Tek doz', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (76, 55, 25, '3 gün boyunca', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (77, 55, 21, '12 saatte bir', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (78, 56, 16, '12 saatte bir', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (79, 57, 18, 'Günde 1 kez', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (80, 58, 26, '3 gün boyunca', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (81, 58, 20, 'Günde 2 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (82, 59, 31, 'Tek doz', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (83, 60, 25, '12 saatte bir', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (84, 60, 21, 'Günde 2 kez', 2);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (85, 61, 26, 'Günde 2 kez', 1);
INSERT INTO "prescription_items" ("id", "prescription_id", "product_id", "dose", "quantity") VALUES (86, 62, 31, 'Tek doz', 1);

-- orders: 336 satır
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (1, 'SIP-20261115-0001', 20, 2, NULL, 'ONLINE', 'COMPLETED', '2026-11-15 16:13:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (2, 'SIP-20261206-0002', 13, 2, 5, 'POS', 'COMPLETED', '2026-12-06 19:11:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (3, 'SIP-20260708-0003', 24, 3, NULL, 'ONLINE', 'PENDING', '2026-07-08 01:06:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (4, 'SIP-20261107-0004', 27, 2, 2, 'POS', 'COMPLETED', '2026-11-07 15:51:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (5, 'SIP-20260726-0005', 11, 3, 3, 'POS', 'PAID', '2026-07-26 11:39:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (6, 'SIP-20261209-0006', 24, 1, 1, 'POS', 'COMPLETED', '2026-12-09 23:14:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (7, 'SIP-20260806-0007', 16, 2, 5, 'POS', 'COMPLETED', '2026-08-06 01:39:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (8, 'SIP-20260620-0008', 13, 2, 2, 'POS', 'COMPLETED', '2026-06-20 14:13:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (9, 'SIP-20261213-0009', 26, 1, 4, 'POS', 'COMPLETED', '2026-12-13 23:36:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (10, 'SIP-20261014-0010', 26, 1, NULL, 'ONLINE', 'COMPLETED', '2026-10-14 01:06:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (11, 'SIP-20261006-0011', 20, 1, 1, 'POS', 'COMPLETED', '2026-10-06 17:31:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (12, 'SIP-20261026-0012', 26, 1, 4, 'POS', 'COMPLETED', '2026-10-26 12:16:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (13, 'SIP-20261018-0013', 22, 1, 4, 'POS', 'COMPLETED', '2026-10-18 00:52:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (14, 'SIP-20260827-0014', 12, 1, 1, 'POS', 'COMPLETED', '2026-08-27 16:28:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (15, 'SIP-20261030-0015', 11, 2, NULL, 'ONLINE', 'CANCELLED', '2026-10-30 09:57:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (16, 'SIP-20260723-0016', 13, 2, NULL, 'ONLINE', 'PAID', '2026-07-23 20:42:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (17, 'SIP-20261212-0017', 20, 2, NULL, 'ONLINE', 'COMPLETED', '2026-12-12 23:20:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (18, 'SIP-20261212-0018', 24, 1, 4, 'POS', 'COMPLETED', '2026-12-12 14:33:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (19, 'SIP-20261211-0019', 25, 1, 4, 'POS', 'COMPLETED', '2026-12-11 05:52:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (20, 'SIP-20260929-0020', 29, 1, 4, 'POS', 'COMPLETED', '2026-09-29 22:08:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (21, 'SIP-20261018-0021', 26, 2, 2, 'POS', 'COMPLETED', '2026-10-18 04:15:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (22, 'SIP-20260919-0022', 19, 1, 4, 'POS', 'COMPLETED', '2026-09-19 13:05:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (23, 'SIP-20261208-0023', 22, 2, 5, 'POS', 'COMPLETED', '2026-12-08 05:03:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (24, 'SIP-20260709-0024', 17, 2, 2, 'POS', 'COMPLETED', '2026-07-09 20:44:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (25, 'SIP-20261011-0025', 28, 2, NULL, 'ONLINE', 'COMPLETED', '2026-10-11 13:25:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (26, 'SIP-20261002-0026', 11, 1, 1, 'POS', 'COMPLETED', '2026-10-02 22:04:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (27, 'SIP-20261013-0027', 29, 2, NULL, 'ONLINE', 'COMPLETED', '2026-10-13 13:09:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (28, 'SIP-20261211-0028', 26, 3, NULL, 'ONLINE', 'COMPLETED', '2026-12-11 17:43:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (29, 'SIP-20261210-0029', 19, 1, 4, 'POS', 'COMPLETED', '2026-12-10 05:26:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (30, 'SIP-20261107-0030', 14, 2, NULL, 'ONLINE', 'COMPLETED', '2026-11-07 19:48:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (31, 'SIP-20261125-0031', 13, 3, 3, 'POS', 'COMPLETED', '2026-11-25 03:58:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (32, 'SIP-20260810-0032', 23, 1, NULL, 'ONLINE', 'COMPLETED', '2026-08-10 03:00:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (33, 'SIP-20261107-0033', 21, 1, NULL, 'ONLINE', 'COMPLETED', '2026-11-07 16:39:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (34, 'SIP-20260906-0034', 26, 1, 1, 'POS', 'SHIPPED', '2026-09-06 19:59:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (35, 'SIP-20260730-0035', 11, 2, NULL, 'ONLINE', 'COMPLETED', '2026-07-30 20:44:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (36, 'SIP-20261103-0036', 25, 3, 3, 'POS', 'PAID', '2026-11-03 03:40:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (37, 'SIP-20261116-0037', 26, 2, 5, 'POS', 'COMPLETED', '2026-11-16 03:33:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (38, 'SIP-20261204-0038', 26, 1, 1, 'POS', 'COMPLETED', '2026-12-04 15:36:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (39, 'SIP-20260902-0039', 12, 3, 3, 'POS', 'CANCELLED', '2026-09-02 05:44:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (40, 'SIP-20261116-0040', 21, 1, 1, 'POS', 'COMPLETED', '2026-11-16 08:06:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (41, 'SIP-20261030-0041', 24, 1, NULL, 'ONLINE', 'CANCELLED', '2026-10-30 21:06:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (42, 'SIP-20261110-0042', 20, 1, NULL, 'ONLINE', 'PENDING', '2026-11-10 07:10:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (43, 'SIP-20260720-0043', 18, 2, NULL, 'ONLINE', 'COMPLETED', '2026-07-20 07:02:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (44, 'SIP-20261028-0044', 23, 1, 1, 'POS', 'COMPLETED', '2026-10-28 14:56:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (45, 'SIP-20261127-0045', 21, 1, 1, 'POS', 'COMPLETED', '2026-11-27 17:30:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (46, 'SIP-20260629-0046', 24, 3, NULL, 'ONLINE', 'COMPLETED', '2026-06-29 03:47:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (47, 'SIP-20260913-0047', 21, 3, 3, 'POS', 'COMPLETED', '2026-09-13 09:29:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (48, 'SIP-20261117-0048', 25, 2, 2, 'POS', 'COMPLETED', '2026-11-17 04:47:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (49, 'SIP-20261127-0049', 20, 3, NULL, 'ONLINE', 'COMPLETED', '2026-11-27 17:28:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (50, 'SIP-20260822-0050', 26, 2, NULL, 'ONLINE', 'COMPLETED', '2026-08-22 08:45:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (51, 'SIP-20261010-0051', 12, 1, 1, 'POS', 'COMPLETED', '2026-10-10 13:50:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (52, 'SIP-20261202-0052', 14, 1, NULL, 'ONLINE', 'COMPLETED', '2026-12-02 13:50:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (53, 'SIP-20261105-0053', 19, 2, 5, 'POS', 'SHIPPED', '2026-11-05 00:58:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (54, 'SIP-20260916-0054', 29, 2, 5, 'POS', 'COMPLETED', '2026-09-16 12:50:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (55, 'SIP-20261004-0055', 25, 3, 3, 'POS', 'COMPLETED', '2026-10-04 11:15:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (56, 'SIP-20261106-0056', 22, 2, NULL, 'ONLINE', 'COMPLETED', '2026-11-06 21:46:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (57, 'SIP-20261206-0057', 23, 3, NULL, 'ONLINE', 'COMPLETED', '2026-12-06 22:45:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (58, 'SIP-20260617-0058', 25, 3, 3, 'POS', 'COMPLETED', '2026-06-17 16:43:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (59, 'SIP-20261111-0059', 14, 2, NULL, 'ONLINE', 'PENDING', '2026-11-11 08:23:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (60, 'SIP-20260921-0060', 12, 3, 3, 'POS', 'COMPLETED', '2026-09-21 02:01:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (61, 'SIP-20260620-0061', 16, 1, NULL, 'ONLINE', 'COMPLETED', '2026-06-20 13:37:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (62, 'SIP-20261104-0062', 29, 1, 4, 'POS', 'PAID', '2026-11-04 11:44:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (63, 'SIP-20261028-0063', 28, 1, 4, 'POS', 'COMPLETED', '2026-10-28 09:40:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (64, 'SIP-20260820-0064', 29, 2, 5, 'POS', 'PAID', '2026-08-20 12:44:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (65, 'SIP-20261129-0065', 29, 2, 5, 'POS', 'PENDING', '2026-11-29 09:05:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (66, 'SIP-20260930-0066', 26, 1, 4, 'POS', 'COMPLETED', '2026-09-30 13:31:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (67, 'SIP-20260913-0067', 27, 2, NULL, 'ONLINE', 'COMPLETED', '2026-09-13 02:06:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (68, 'SIP-20261110-0068', 22, 2, NULL, 'ONLINE', 'SHIPPED', '2026-11-10 13:05:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (69, 'SIP-20260815-0069', 18, 2, 5, 'POS', 'PENDING', '2026-08-15 01:21:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (70, 'SIP-20261117-0070', 17, 1, NULL, 'ONLINE', 'COMPLETED', '2026-11-17 09:48:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (71, 'SIP-20260715-0071', 19, 2, 2, 'POS', 'COMPLETED', '2026-07-15 16:25:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (72, 'SIP-20260708-0072', 11, 2, 2, 'POS', 'CANCELLED', '2026-07-08 02:41:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (73, 'SIP-20260922-0073', 19, 2, NULL, 'ONLINE', 'COMPLETED', '2026-09-22 05:00:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (74, 'SIP-20260821-0074', 28, 2, NULL, 'ONLINE', 'COMPLETED', '2026-08-21 08:11:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (75, 'SIP-20261023-0075', 25, 2, 2, 'POS', 'COMPLETED', '2026-10-23 05:24:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (76, 'SIP-20261108-0076', 17, 3, 3, 'POS', 'COMPLETED', '2026-11-08 13:06:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (77, 'SIP-20260826-0077', 21, 2, NULL, 'ONLINE', 'COMPLETED', '2026-08-26 10:51:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (78, 'SIP-20260824-0078', 16, 3, NULL, 'ONLINE', 'PAID', '2026-08-24 16:35:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (79, 'SIP-20260921-0079', 24, 2, 5, 'POS', 'COMPLETED', '2026-09-21 03:33:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (80, 'SIP-20261013-0080', 11, 2, 5, 'POS', 'COMPLETED', '2026-10-13 15:08:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (81, 'SIP-20260824-0081', 25, 1, NULL, 'ONLINE', 'COMPLETED', '2026-08-24 14:11:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (82, 'SIP-20261027-0082', 14, 3, NULL, 'ONLINE', 'COMPLETED', '2026-10-27 09:21:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (83, 'SIP-20260812-0083', 23, 2, 5, 'POS', 'COMPLETED', '2026-08-12 22:28:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (84, 'SIP-20261212-0084', 17, 1, 1, 'POS', 'COMPLETED', '2026-12-12 10:07:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (85, 'SIP-20261118-0085', 27, 2, 2, 'POS', 'COMPLETED', '2026-11-18 07:09:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (86, 'SIP-20260919-0086', 19, 1, NULL, 'ONLINE', 'SHIPPED', '2026-09-19 09:42:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (87, 'SIP-20260623-0087', 20, 3, NULL, 'ONLINE', 'PAID', '2026-06-23 10:42:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (88, 'SIP-20260707-0088', 27, 1, 4, 'POS', 'COMPLETED', '2026-07-07 13:28:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (89, 'SIP-20261210-0089', 11, 3, NULL, 'ONLINE', 'SHIPPED', '2026-12-10 19:47:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (90, 'SIP-20260709-0090', 16, 1, NULL, 'ONLINE', 'PENDING', '2026-07-09 22:19:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (91, 'SIP-20260707-0091', 22, 2, 2, 'POS', 'PENDING', '2026-07-07 08:55:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (92, 'SIP-20261029-0092', 20, 1, 4, 'POS', 'PENDING', '2026-10-29 15:41:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (93, 'SIP-20261130-0093', 28, 2, 5, 'POS', 'PAID', '2026-11-30 23:45:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (94, 'SIP-20261115-0094', 25, 3, NULL, 'ONLINE', 'COMPLETED', '2026-11-15 15:59:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (95, 'SIP-20260930-0095', 11, 3, NULL, 'ONLINE', 'PAID', '2026-09-30 06:07:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (96, 'SIP-20260911-0096', 25, 2, NULL, 'ONLINE', 'COMPLETED', '2026-09-11 09:54:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (97, 'SIP-20260802-0097', 26, 1, 1, 'POS', 'COMPLETED', '2026-08-02 02:32:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (98, 'SIP-20260626-0098', 19, 2, 2, 'POS', 'PAID', '2026-06-26 16:59:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (99, 'SIP-20260925-0099', 15, 3, NULL, 'ONLINE', 'COMPLETED', '2026-09-25 06:45:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (100, 'SIP-20261114-0100', 27, 2, NULL, 'ONLINE', 'COMPLETED', '2026-11-14 06:07:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (101, 'SIP-20260729-0101', 15, 2, NULL, 'ONLINE', 'COMPLETED', '2026-07-29 19:04:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (102, 'SIP-20261210-0102', 20, 1, 1, 'POS', 'COMPLETED', '2026-12-10 17:44:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (103, 'SIP-20261125-0103', 29, 1, NULL, 'ONLINE', 'COMPLETED', '2026-11-25 12:40:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (104, 'SIP-20260816-0104', 10, 1, 1, 'POS', 'PENDING', '2026-08-16 21:51:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (105, 'SIP-20261013-0105', 10, 1, 1, 'POS', 'COMPLETED', '2026-10-13 13:43:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (106, 'SIP-20260921-0106', 14, 1, NULL, 'ONLINE', 'COMPLETED', '2026-09-21 02:52:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (107, 'SIP-20261030-0107', 29, 2, NULL, 'ONLINE', 'COMPLETED', '2026-10-30 00:14:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (108, 'SIP-20261017-0108', 19, 1, NULL, 'ONLINE', 'COMPLETED', '2026-10-17 10:26:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (109, 'SIP-20260625-0109', 22, 3, 3, 'POS', 'COMPLETED', '2026-06-25 00:23:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (110, 'SIP-20260729-0110', 19, 1, NULL, 'ONLINE', 'COMPLETED', '2026-07-29 18:42:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (111, 'SIP-20260927-0111', 21, 1, 1, 'POS', 'PAID', '2026-09-27 09:03:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (112, 'SIP-20260829-0112', 23, 2, NULL, 'ONLINE', 'COMPLETED', '2026-08-29 19:01:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (113, 'SIP-20261014-0113', 26, 2, 5, 'POS', 'COMPLETED', '2026-10-14 19:18:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (114, 'SIP-20261205-0114', 24, 3, 3, 'POS', 'PAID', '2026-12-05 03:49:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (115, 'SIP-20260722-0115', 17, 2, 2, 'POS', 'COMPLETED', '2026-07-22 10:32:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (116, 'SIP-20260817-0116', 22, 1, 4, 'POS', 'COMPLETED', '2026-08-17 01:55:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (117, 'SIP-20261029-0117', 25, 3, 3, 'POS', 'COMPLETED', '2026-10-29 01:56:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (118, 'SIP-20260730-0118', 12, 3, NULL, 'ONLINE', 'COMPLETED', '2026-07-30 22:30:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (119, 'SIP-20260915-0119', 25, 2, 2, 'POS', 'COMPLETED', '2026-09-15 13:02:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (120, 'SIP-20260910-0120', 14, 2, NULL, 'ONLINE', 'COMPLETED', '2026-09-10 20:24:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (121, 'SIP-20261208-0121', 19, 1, NULL, 'ONLINE', 'COMPLETED', '2026-12-08 07:36:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (122, 'SIP-20260925-0122', 27, 3, 3, 'POS', 'SHIPPED', '2026-09-25 04:48:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (123, 'SIP-20260816-0123', 11, 2, NULL, 'ONLINE', 'COMPLETED', '2026-08-16 10:21:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (124, 'SIP-20260719-0124', 29, 1, NULL, 'ONLINE', 'COMPLETED', '2026-07-19 11:50:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (125, 'SIP-20261104-0125', 26, 3, 3, 'POS', 'CANCELLED', '2026-11-04 22:40:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (126, 'SIP-20260706-0126', 14, 1, NULL, 'ONLINE', 'COMPLETED', '2026-07-06 23:12:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (127, 'SIP-20261028-0127', 22, 1, NULL, 'ONLINE', 'COMPLETED', '2026-10-28 06:05:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (128, 'SIP-20260818-0128', 21, 3, NULL, 'ONLINE', 'SHIPPED', '2026-08-18 17:01:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (129, 'SIP-20260805-0129', 13, 1, NULL, 'ONLINE', 'COMPLETED', '2026-08-05 09:22:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (130, 'SIP-20260715-0130', 12, 3, 3, 'POS', 'COMPLETED', '2026-07-15 22:21:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (131, 'SIP-20261018-0131', 16, 1, NULL, 'ONLINE', 'COMPLETED', '2026-10-18 05:33:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (132, 'SIP-20261203-0132', 12, 2, NULL, 'ONLINE', 'COMPLETED', '2026-12-03 18:15:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (133, 'SIP-20261202-0133', 14, 3, NULL, 'ONLINE', 'COMPLETED', '2026-12-02 04:07:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (134, 'SIP-20260721-0134', 13, 1, NULL, 'ONLINE', 'COMPLETED', '2026-07-21 05:42:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (135, 'SIP-20260807-0135', 16, 3, 3, 'POS', 'COMPLETED', '2026-08-07 09:05:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (136, 'SIP-20260929-0136', 14, 2, NULL, 'ONLINE', 'COMPLETED', '2026-09-29 08:15:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (137, 'SIP-20260629-0137', 23, 2, 5, 'POS', 'COMPLETED', '2026-06-29 19:04:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (138, 'SIP-20260927-0138', 19, 1, 1, 'POS', 'PAID', '2026-09-27 19:19:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (139, 'SIP-20261107-0139', 10, 1, NULL, 'ONLINE', 'PAID', '2026-11-07 10:12:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (140, 'SIP-20261128-0140', 13, 2, NULL, 'ONLINE', 'PAID', '2026-11-28 04:20:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (141, 'SIP-20260920-0141', 21, 2, 5, 'POS', 'COMPLETED', '2026-09-20 06:02:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (142, 'SIP-20261214-0142', 14, 1, 4, 'POS', 'COMPLETED', '2026-12-14 07:05:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (143, 'SIP-20261116-0143', 28, 1, 1, 'POS', 'COMPLETED', '2026-11-16 21:44:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (144, 'SIP-20261104-0144', 16, 3, 3, 'POS', 'COMPLETED', '2026-11-04 13:47:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (145, 'SIP-20260817-0145', 14, 1, NULL, 'ONLINE', 'COMPLETED', '2026-08-17 14:00:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (146, 'SIP-20261205-0146', 25, 2, NULL, 'ONLINE', 'CANCELLED', '2026-12-05 14:34:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (147, 'SIP-20260705-0147', 24, 3, 3, 'POS', 'CANCELLED', '2026-07-05 14:55:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (148, 'SIP-20261003-0148', 28, 1, NULL, 'ONLINE', 'COMPLETED', '2026-10-03 10:54:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (149, 'SIP-20261113-0149', 28, 1, NULL, 'ONLINE', 'COMPLETED', '2026-11-13 06:07:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (150, 'SIP-20260626-0150', 18, 1, 4, 'POS', 'SHIPPED', '2026-06-26 01:34:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (151, 'SIP-20261121-0151', 21, 2, 2, 'POS', 'COMPLETED', '2026-11-21 21:28:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (152, 'SIP-20260628-0152', 17, 2, 5, 'POS', 'COMPLETED', '2026-06-28 17:13:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (153, 'SIP-20261121-0153', 12, 2, NULL, 'ONLINE', 'COMPLETED', '2026-11-21 01:54:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (154, 'SIP-20260727-0154', 11, 1, 4, 'POS', 'COMPLETED', '2026-07-27 21:20:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (155, 'SIP-20261112-0155', 29, 2, 5, 'POS', 'COMPLETED', '2026-11-12 03:35:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (156, 'SIP-20261123-0156', 10, 2, 5, 'POS', 'CANCELLED', '2026-11-23 14:43:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (157, 'SIP-20261003-0157', 20, 1, 1, 'POS', 'COMPLETED', '2026-10-03 19:24:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (158, 'SIP-20260811-0158', 17, 1, NULL, 'ONLINE', 'COMPLETED', '2026-08-11 00:43:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (159, 'SIP-20261031-0159', 20, 2, 5, 'POS', 'SHIPPED', '2026-10-31 02:44:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (160, 'SIP-20260725-0160', 25, 2, 2, 'POS', 'COMPLETED', '2026-07-25 15:51:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (161, 'SIP-20261103-0161', 20, 2, 2, 'POS', 'PAID', '2026-11-03 11:42:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (162, 'SIP-20260626-0162', 22, 3, NULL, 'ONLINE', 'COMPLETED', '2026-06-26 19:54:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (163, 'SIP-20261126-0163', 21, 3, NULL, 'ONLINE', 'COMPLETED', '2026-11-26 13:29:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (164, 'SIP-20260722-0164', 20, 2, 5, 'POS', 'PENDING', '2026-07-22 13:17:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (165, 'SIP-20261031-0165', 20, 1, 1, 'POS', 'COMPLETED', '2026-10-31 21:45:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (166, 'SIP-20261025-0166', 25, 2, NULL, 'ONLINE', 'PENDING', '2026-10-25 18:20:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (167, 'SIP-20260813-0167', 11, 1, 1, 'POS', 'COMPLETED', '2026-08-13 00:58:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (168, 'SIP-20260622-0168', 25, 2, 5, 'POS', 'PAID', '2026-06-22 21:07:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (169, 'SIP-20260825-0169', 19, 3, 3, 'POS', 'COMPLETED', '2026-08-25 14:13:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (170, 'SIP-20261029-0170', 25, 2, 5, 'POS', 'COMPLETED', '2026-10-29 18:04:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (171, 'SIP-20260723-0171', 25, 2, NULL, 'ONLINE', 'PENDING', '2026-07-23 22:08:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (172, 'SIP-20260714-0172', 18, 1, 1, 'POS', 'COMPLETED', '2026-07-14 20:03:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (173, 'SIP-20260831-0173', 17, 2, 5, 'POS', 'COMPLETED', '2026-08-31 14:11:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (174, 'SIP-20260821-0174', 28, 2, 5, 'POS', 'COMPLETED', '2026-08-21 15:31:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (175, 'SIP-20261123-0175', 18, 2, 5, 'POS', 'COMPLETED', '2026-11-23 11:15:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (176, 'SIP-20261001-0176', 28, 3, NULL, 'ONLINE', 'COMPLETED', '2026-10-01 08:14:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (177, 'SIP-20260927-0177', 22, 2, NULL, 'ONLINE', 'COMPLETED', '2026-09-27 20:55:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (178, 'SIP-20261104-0178', 18, 1, 4, 'POS', 'PENDING', '2026-11-04 00:33:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (179, 'SIP-20261106-0179', 13, 3, NULL, 'ONLINE', 'CANCELLED', '2026-11-06 15:53:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (180, 'SIP-20260808-0180', 29, 1, 4, 'POS', 'COMPLETED', '2026-08-08 21:42:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (181, 'SIP-20260729-0181', 19, 1, NULL, 'ONLINE', 'PAID', '2026-07-29 15:04:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (182, 'SIP-20261213-0182', 16, 3, NULL, 'ONLINE', 'COMPLETED', '2026-12-13 06:56:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (183, 'SIP-20260917-0183', 12, 3, 3, 'POS', 'COMPLETED', '2026-09-17 20:43:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (184, 'SIP-20261001-0184', 15, 2, 2, 'POS', 'COMPLETED', '2026-10-01 09:22:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (185, 'SIP-20261018-0185', 18, 2, NULL, 'ONLINE', 'COMPLETED', '2026-10-18 19:48:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (186, 'SIP-20260922-0186', 13, 3, 3, 'POS', 'COMPLETED', '2026-09-22 12:23:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (187, 'SIP-20261125-0187', 29, 1, NULL, 'ONLINE', 'COMPLETED', '2026-11-25 15:00:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (188, 'SIP-20261022-0188', 16, 2, 5, 'POS', 'COMPLETED', '2026-10-22 07:27:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (189, 'SIP-20260723-0189', 19, 1, NULL, 'ONLINE', 'COMPLETED', '2026-07-23 10:13:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (190, 'SIP-20261103-0190', 19, 2, 2, 'POS', 'COMPLETED', '2026-11-03 05:37:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (191, 'SIP-20261010-0191', 26, 1, 4, 'POS', 'COMPLETED', '2026-10-10 02:01:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (192, 'SIP-20260920-0192', 12, 2, 2, 'POS', 'COMPLETED', '2026-09-20 17:02:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (193, 'SIP-20260920-0193', 14, 1, 1, 'POS', 'COMPLETED', '2026-09-20 03:15:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (194, 'SIP-20260812-0194', 17, 1, 1, 'POS', 'COMPLETED', '2026-08-12 14:32:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (195, 'SIP-20260629-0195', 26, 3, NULL, 'ONLINE', 'COMPLETED', '2026-06-29 17:06:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (196, 'SIP-20261214-0196', 16, 1, NULL, 'ONLINE', 'PAID', '2026-12-14 01:00:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (197, 'SIP-20260901-0197', 13, 1, NULL, 'ONLINE', 'COMPLETED', '2026-09-01 10:21:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (198, 'SIP-20261205-0198', 14, 2, 5, 'POS', 'COMPLETED', '2026-12-05 14:54:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (199, 'SIP-20261004-0199', 26, 3, 3, 'POS', 'CANCELLED', '2026-10-04 11:52:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (200, 'SIP-20261006-0200', 20, 2, NULL, 'ONLINE', 'COMPLETED', '2026-10-06 01:34:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (201, 'SIP-20261201-0201', 13, 1, NULL, 'ONLINE', 'PENDING', '2026-12-01 05:35:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (202, 'SIP-20261211-0202', 21, 2, NULL, 'ONLINE', 'SHIPPED', '2026-12-11 02:42:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (203, 'SIP-20261103-0203', 12, 2, NULL, 'ONLINE', 'COMPLETED', '2026-11-03 17:43:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (204, 'SIP-20260802-0204', 13, 1, NULL, 'ONLINE', 'COMPLETED', '2026-08-02 10:31:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (205, 'SIP-20260802-0205', 22, 2, 5, 'POS', 'PAID', '2026-08-02 09:30:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (206, 'SIP-20261114-0206', 28, 2, 5, 'POS', 'PAID', '2026-11-14 21:56:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (207, 'SIP-20261017-0207', 14, 1, 4, 'POS', 'SHIPPED', '2026-10-17 00:10:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (208, 'SIP-20260625-0208', 22, 2, 5, 'POS', 'COMPLETED', '2026-06-25 06:56:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (209, 'SIP-20261105-0209', 13, 1, NULL, 'ONLINE', 'COMPLETED', '2026-11-05 15:41:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (210, 'SIP-20260910-0210', 16, 3, NULL, 'ONLINE', 'COMPLETED', '2026-09-10 22:16:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (211, 'SIP-20260822-0211', 10, 2, 2, 'POS', 'COMPLETED', '2026-08-22 04:46:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (212, 'SIP-20261205-0212', 22, 1, 1, 'POS', 'COMPLETED', '2026-12-05 11:48:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (213, 'SIP-20260809-0213', 26, 2, 5, 'POS', 'COMPLETED', '2026-08-09 17:17:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (214, 'SIP-20260827-0214', 13, 1, NULL, 'ONLINE', 'COMPLETED', '2026-08-27 02:44:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (215, 'SIP-20261014-0215', 26, 2, 5, 'POS', 'COMPLETED', '2026-10-14 04:06:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (216, 'SIP-20260621-0216', 26, 1, NULL, 'ONLINE', 'COMPLETED', '2026-06-21 10:28:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (217, 'SIP-20260830-0217', 10, 1, 4, 'POS', 'COMPLETED', '2026-08-30 14:26:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (218, 'SIP-20260806-0218', 11, 1, NULL, 'ONLINE', 'PAID', '2026-08-06 22:53:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (219, 'SIP-20260815-0219', 19, 2, 5, 'POS', 'PAID', '2026-08-15 13:30:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (220, 'SIP-20260626-0220', 16, 3, 3, 'POS', 'COMPLETED', '2026-06-26 06:49:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (221, 'SIP-20261110-0221', 15, 1, NULL, 'ONLINE', 'CANCELLED', '2026-11-10 02:36:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (222, 'SIP-20260724-0222', 11, 2, 2, 'POS', 'COMPLETED', '2026-07-24 08:28:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (223, 'SIP-20261208-0223', 26, 2, 2, 'POS', 'COMPLETED', '2026-12-08 21:49:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (224, 'SIP-20260617-0224', 24, 3, 3, 'POS', 'COMPLETED', '2026-06-17 10:30:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (225, 'SIP-20261001-0225', 19, 1, 1, 'POS', 'PENDING', '2026-10-01 15:18:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (226, 'SIP-20261127-0226', 16, 1, 1, 'POS', 'COMPLETED', '2026-11-27 14:18:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (227, 'SIP-20260906-0227', 10, 1, NULL, 'ONLINE', 'COMPLETED', '2026-09-06 06:12:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (228, 'SIP-20260708-0228', 23, 1, 4, 'POS', 'COMPLETED', '2026-07-08 18:45:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (229, 'SIP-20261030-0229', 29, 3, 3, 'POS', 'COMPLETED', '2026-10-30 15:30:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (230, 'SIP-20260627-0230', 10, 3, 3, 'POS', 'COMPLETED', '2026-06-27 03:44:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (231, 'SIP-20261121-0231', 15, 1, NULL, 'ONLINE', 'COMPLETED', '2026-11-21 10:37:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (232, 'SIP-20261117-0232', 20, 2, NULL, 'ONLINE', 'COMPLETED', '2026-11-17 01:55:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (233, 'SIP-20261103-0233', 14, 2, 5, 'POS', 'COMPLETED', '2026-11-03 10:09:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (234, 'SIP-20261112-0234', 25, 3, 3, 'POS', 'COMPLETED', '2026-11-12 20:23:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (235, 'SIP-20260727-0235', 12, 1, 1, 'POS', 'PENDING', '2026-07-27 14:16:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (236, 'SIP-20260925-0236', 21, 2, 2, 'POS', 'COMPLETED', '2026-09-25 14:14:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (237, 'SIP-20260813-0237', 28, 2, 2, 'POS', 'PENDING', '2026-08-13 03:52:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (238, 'SIP-20261211-0238', 21, 3, 3, 'POS', 'COMPLETED', '2026-12-11 16:01:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (239, 'SIP-20261211-0239', 18, 2, 5, 'POS', 'SHIPPED', '2026-12-11 10:31:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (240, 'SIP-20261001-0240', 26, 1, NULL, 'ONLINE', 'COMPLETED', '2026-10-01 19:49:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (241, 'SIP-20261208-0241', 15, 2, 2, 'POS', 'COMPLETED', '2026-12-08 10:42:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (242, 'SIP-20260904-0242', 14, 1, 1, 'POS', 'COMPLETED', '2026-09-04 18:38:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (243, 'SIP-20260705-0243', 28, 3, NULL, 'ONLINE', 'COMPLETED', '2026-07-05 15:01:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (244, 'SIP-20260805-0244', 18, 3, NULL, 'ONLINE', 'COMPLETED', '2026-08-05 02:27:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (245, 'SIP-20260720-0245', 29, 1, NULL, 'ONLINE', 'COMPLETED', '2026-07-20 15:27:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (246, 'SIP-20260727-0246', 23, 3, NULL, 'ONLINE', 'COMPLETED', '2026-07-27 09:30:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (247, 'SIP-20260805-0247', 13, 2, 5, 'POS', 'COMPLETED', '2026-08-05 19:39:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (248, 'SIP-20261214-0248', 26, 1, 1, 'POS', 'COMPLETED', '2026-12-14 08:25:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (249, 'SIP-20261115-0249', 29, 3, 3, 'POS', 'COMPLETED', '2026-11-15 14:22:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (250, 'SIP-20260919-0250', 13, 3, NULL, 'ONLINE', 'PAID', '2026-09-19 19:04:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (251, 'SIP-20261128-0251', 14, 1, 1, 'POS', 'COMPLETED', '2026-11-28 10:57:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (252, 'SIP-20260822-0252', 25, 2, 2, 'POS', 'COMPLETED', '2026-08-22 12:16:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (253, 'SIP-20260911-0253', 10, 2, 2, 'POS', 'CANCELLED', '2026-09-11 09:39:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (254, 'SIP-20261030-0254', 26, 2, 2, 'POS', 'COMPLETED', '2026-10-30 19:10:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (255, 'SIP-20261031-0255', 24, 2, 2, 'POS', 'PENDING', '2026-10-31 23:13:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (256, 'SIP-20261103-0256', 27, 2, NULL, 'ONLINE', 'SHIPPED', '2026-11-03 04:40:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (257, 'SIP-20261007-0257', 17, 2, 2, 'POS', 'SHIPPED', '2026-10-07 23:51:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (258, 'SIP-20261209-0258', 16, 3, 3, 'POS', 'PENDING', '2026-12-09 02:34:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (259, 'SIP-20261124-0259', 17, 1, NULL, 'ONLINE', 'COMPLETED', '2026-11-24 00:24:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (260, 'SIP-20260627-0260', 11, 2, 5, 'POS', 'SHIPPED', '2026-06-27 15:51:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (261, 'SIP-20261023-0261', 23, 2, 5, 'POS', 'COMPLETED', '2026-10-23 12:58:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (262, 'SIP-20261214-0262', 20, 1, 1, 'POS', 'COMPLETED', '2026-12-14 01:28:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (263, 'SIP-20261005-0263', 21, 3, 3, 'POS', 'SHIPPED', '2026-10-05 01:28:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (264, 'SIP-20261118-0264', 14, 1, NULL, 'ONLINE', 'SHIPPED', '2026-11-18 17:54:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (265, 'SIP-20260908-0265', 19, 2, NULL, 'ONLINE', 'COMPLETED', '2026-09-08 14:26:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (266, 'SIP-20261029-0266', 21, 3, 3, 'POS', 'COMPLETED', '2026-10-29 13:32:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (267, 'SIP-20260905-0267', 21, 2, NULL, 'ONLINE', 'COMPLETED', '2026-09-05 02:42:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (268, 'SIP-20260801-0268', 28, 2, 5, 'POS', 'COMPLETED', '2026-08-01 21:09:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (269, 'SIP-20260822-0269', 24, 2, NULL, 'ONLINE', 'PAID', '2026-08-22 12:00:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (270, 'SIP-20260901-0270', 15, 1, NULL, 'ONLINE', 'COMPLETED', '2026-09-01 08:44:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (271, 'SIP-20260811-0271', 14, 2, 5, 'POS', 'COMPLETED', '2026-08-11 05:49:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (272, 'SIP-20261212-0272', 25, 2, NULL, 'ONLINE', 'COMPLETED', '2026-12-12 20:29:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (273, 'SIP-20260929-0273', 25, 3, 3, 'POS', 'COMPLETED', '2026-09-29 10:50:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (274, 'SIP-20261213-0274', 21, 1, NULL, 'ONLINE', 'COMPLETED', '2026-12-13 14:48:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (275, 'SIP-20261020-0275', 15, 2, 2, 'POS', 'PAID', '2026-10-20 13:31:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (276, 'SIP-20261110-0276', 16, 2, NULL, 'ONLINE', 'SHIPPED', '2026-11-10 14:30:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (277, 'SIP-20261126-0277', 10, 2, 5, 'POS', 'COMPLETED', '2026-11-26 08:00:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (278, 'SIP-20261119-0278', 20, 2, 2, 'POS', 'COMPLETED', '2026-11-19 03:31:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (279, 'SIP-20260927-0279', 22, 3, 3, 'POS', 'SHIPPED', '2026-09-27 02:28:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (280, 'SIP-20261117-0280', 26, 1, 1, 'POS', 'COMPLETED', '2026-11-17 07:31:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (281, 'SIP-20260815-0281', 25, 3, 3, 'POS', 'COMPLETED', '2026-08-15 13:54:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (282, 'SIP-20261105-0282', 13, 3, NULL, 'ONLINE', 'COMPLETED', '2026-11-05 02:57:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (283, 'SIP-20260810-0283', 29, 1, 1, 'POS', 'COMPLETED', '2026-08-10 00:10:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (284, 'SIP-20261204-0284', 21, 2, 5, 'POS', 'SHIPPED', '2026-12-04 00:43:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (285, 'SIP-20260922-0285', 28, 1, NULL, 'ONLINE', 'COMPLETED', '2026-09-22 14:08:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (286, 'SIP-20261109-0286', 10, 1, 4, 'POS', 'PAID', '2026-11-09 23:40:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (287, 'SIP-20261124-0287', 14, 2, 5, 'POS', 'COMPLETED', '2026-11-24 09:20:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (288, 'SIP-20261127-0288', 16, 1, 4, 'POS', 'COMPLETED', '2026-11-27 07:35:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (289, 'SIP-20261214-0289', 24, 1, NULL, 'ONLINE', 'SHIPPED', '2026-12-14 01:32:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (290, 'SIP-20260805-0290', 26, 2, NULL, 'ONLINE', 'COMPLETED', '2026-08-05 06:40:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (291, 'SIP-20261206-0291', 16, 2, 2, 'POS', 'COMPLETED', '2026-12-06 00:46:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (292, 'SIP-20260810-0292', 23, 1, 4, 'POS', 'PENDING', '2026-08-10 12:59:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (293, 'SIP-20261003-0293', 24, 2, 5, 'POS', 'PENDING', '2026-10-03 10:13:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (294, 'SIP-20261017-0294', 27, 2, 5, 'POS', 'COMPLETED', '2026-10-17 21:37:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (295, 'SIP-20261214-0295', 10, 3, 3, 'POS', 'PAID', '2026-12-14 01:05:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (296, 'SIP-20261114-0296', 19, 3, 3, 'POS', 'COMPLETED', '2026-11-14 12:47:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (297, 'SIP-20260915-0297', 22, 2, 5, 'POS', 'COMPLETED', '2026-09-15 22:24:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (298, 'SIP-20260704-0298', 29, 1, NULL, 'ONLINE', 'PENDING', '2026-07-04 04:33:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (299, 'SIP-20261104-0299', 22, 1, 1, 'POS', 'CANCELLED', '2026-11-04 08:50:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (300, 'SIP-20261207-0300', 22, 3, NULL, 'ONLINE', 'COMPLETED', '2026-12-07 13:09:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (301, 'SIP-20260922-0301', 18, 1, 1, 'POS', 'PAID', '2026-09-22 14:46:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (302, 'SIP-20261101-0302', 15, 3, 3, 'POS', 'CANCELLED', '2026-11-01 10:17:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (303, 'SIP-20261028-0303', 17, 1, 1, 'POS', 'PENDING', '2026-10-28 05:44:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (304, 'SIP-20261102-0304', 10, 1, 4, 'POS', 'COMPLETED', '2026-11-02 04:52:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (305, 'SIP-20260918-0305', 15, 3, 3, 'POS', 'COMPLETED', '2026-09-18 10:01:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (306, 'SIP-20261209-0306', 13, 3, 3, 'POS', 'COMPLETED', '2026-12-09 10:07:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (307, 'SIP-20261013-0307', 19, 2, 5, 'POS', 'COMPLETED', '2026-10-13 07:55:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (308, 'SIP-20260731-0308', 10, 1, 4, 'POS', 'PENDING', '2026-07-31 11:18:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (309, 'SIP-20261207-0309', 17, 2, 5, 'POS', 'COMPLETED', '2026-12-07 19:37:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (310, 'SIP-20260719-0310', 14, 3, NULL, 'ONLINE', 'COMPLETED', '2026-07-19 22:07:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (311, 'SIP-20261126-0311', 23, 2, NULL, 'ONLINE', 'CANCELLED', '2026-11-26 03:41:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (312, 'SIP-20261130-0312', 10, 2, 2, 'POS', 'PAID', '2026-11-30 02:15:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (313, 'SIP-20261202-0313', 15, 3, 3, 'POS', 'SHIPPED', '2026-12-02 12:01:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (314, 'SIP-20260816-0314', 15, 1, NULL, 'ONLINE', 'PENDING', '2026-08-16 01:44:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (315, 'SIP-20261022-0315', 20, 1, 4, 'POS', 'COMPLETED', '2026-10-22 07:14:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (316, 'SIP-20260930-0316', 27, 1, NULL, 'ONLINE', 'COMPLETED', '2026-09-30 19:09:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (317, 'SIP-20261011-0317', 26, 1, 1, 'POS', 'PENDING', '2026-10-11 18:14:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (318, 'SIP-20260807-0318', 23, 1, 4, 'POS', 'COMPLETED', '2026-08-07 08:54:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (319, 'SIP-20260715-0319', 13, 2, 2, 'POS', 'COMPLETED', '2026-07-15 05:35:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (320, 'SIP-20261212-0320', 14, 3, NULL, 'ONLINE', 'COMPLETED', '2026-12-12 02:50:38', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (321, 'SIP-20261214-00321-436378', 10, 1, NULL, 'ONLINE', 'PAID', '2026-12-14 05:39:53', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (322, 'POS-20261214-00322', 10, 1, 1, 'POS', 'COMPLETED', '2026-12-14 08:39:53', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (323, 'SIP-20261214-00323-918720', 10, 1, NULL, 'ONLINE', 'PAID', '2026-12-14 05:43:34', 'demo sipariş');
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (324, 'POS-20261214-00324', 11, 1, 1, 'POS', 'COMPLETED', '2026-12-14 08:43:35', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (325, 'SIP-20261214-00325-694373', 10, 1, NULL, 'ONLINE', 'PAID', '2026-12-14 19:21:55', 'demo sipariş');
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (326, 'POS-20261214-00326', 11, 1, 1, 'POS', 'COMPLETED', '2026-12-14 22:22:11', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (327, 'SIP-20261214-00327-840334', 10, 1, NULL, 'ONLINE', 'PAID', '2026-12-14 19:22:16', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (328, 'POS-20261214-00328', 10, 1, 1, 'POS', 'COMPLETED', '2026-12-14 22:22:16', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (329, 'SIP-20261215-00329-429923', 10, 1, NULL, 'ONLINE', 'PAID', '2026-12-15 12:05:40', 'demo sipariş');
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (330, 'POS-20261215-00330', 11, 1, 1, 'POS', 'COMPLETED', '2026-12-15 15:05:40', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (331, 'SIP-20261215-00331-398338', 10, 1, NULL, 'ONLINE', 'PAID', '2026-12-15 12:05:42', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (332, 'POS-20261215-00332', 10, 1, 1, 'POS', 'COMPLETED', '2026-12-15 15:05:42', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (333, 'SIP-20261215-00333-906105', 10, 1, NULL, 'ONLINE', 'PAID', '2026-12-15 20:38:29', 'demo sipariş');
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (334, 'POS-20261215-00334', 11, 1, 1, 'POS', 'COMPLETED', '2026-12-15 23:38:43', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (335, 'SIP-20261215-00335-686618', 10, 1, NULL, 'ONLINE', 'PAID', '2026-12-15 20:38:46', NULL);
INSERT INTO "orders" ("id", "order_no", "customer_id", "branch_id", "cashier_id", "channel", "status", "order_date", "notes") VALUES (336, 'POS-20261215-00336', 10, 1, 1, 'POS', 'COMPLETED', '2026-12-15 23:38:46', NULL);

-- order_items: 979 satır
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (1, 1, 5, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (2, 1, 10, 3, 45900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (3, 1, 49, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (4, 1, 15, 2, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (5, 2, 38, 3, 27900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (6, 2, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (7, 2, 53, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (8, 3, 42, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (9, 3, 27, 1, 47900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (10, 3, 8, 1, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (11, 4, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (12, 4, 43, 2, 19900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (13, 4, 48, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (14, 4, 45, 3, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (15, 5, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (16, 5, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (17, 6, 42, 3, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (18, 6, 41, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (19, 7, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (20, 7, 50, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (21, 8, 9, 1, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (22, 9, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (23, 10, 4, 2, 79900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (24, 11, 9, 2, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (25, 12, 51, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (26, 13, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (27, 14, 52, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (28, 14, 9, 3, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (29, 14, 36, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (30, 15, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (31, 15, 23, 1, 51900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (32, 15, 7, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (33, 15, 37, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (34, 15, 33, 1, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (35, 16, 15, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (36, 16, 52, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (37, 16, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (38, 16, 55, 3, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (39, 16, 36, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (40, 17, 56, 3, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (41, 17, 10, 3, 45900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (42, 18, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (43, 18, 47, 3, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (44, 18, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (45, 19, 18, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (46, 19, 14, 2, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (47, 19, 49, 2, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (48, 19, 33, 1, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (49, 20, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (50, 20, 14, 2, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (51, 21, 5, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (52, 21, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (53, 21, 56, 2, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (54, 22, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (55, 23, 56, 1, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (56, 23, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (57, 23, 48, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (58, 23, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (59, 24, 13, 1, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (60, 24, 12, 3, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (61, 24, 39, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (62, 25, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (63, 25, 56, 2, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (64, 25, 41, 2, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (65, 25, 10, 3, 45900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (66, 25, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (67, 26, 5, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (68, 26, 42, 3, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (69, 26, 56, 3, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (70, 27, 4, 1, 79900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (71, 27, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (72, 28, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (73, 28, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (74, 28, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (75, 29, 56, 3, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (76, 29, 10, 1, 45900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (77, 29, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (78, 29, 6, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (79, 29, 38, 3, 27900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (80, 30, 6, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (81, 30, 42, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (82, 30, 43, 2, 19900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (83, 30, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (84, 30, 33, 1, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (85, 31, 54, 3, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (86, 31, 48, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (87, 31, 57, 3, 26900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (88, 31, 34, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (89, 31, 3, 3, 28900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (90, 32, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (91, 32, 40, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (92, 33, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (93, 33, 30, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (94, 33, 50, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (95, 33, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (96, 33, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (97, 34, 6, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (98, 34, 49, 2, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (99, 34, 11, 3, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (100, 35, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (101, 35, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (102, 35, 6, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (103, 36, 49, 2, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (104, 36, 46, 2, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (105, 37, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (106, 37, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (107, 37, 8, 2, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (108, 38, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (109, 38, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (110, 39, 33, 2, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (111, 39, 51, 1, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (112, 39, 36, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (113, 39, 2, 2, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (114, 39, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (115, 40, 50, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (116, 41, 41, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (117, 41, 12, 3, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (118, 41, 52, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (119, 41, 9, 1, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (120, 42, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (121, 42, 53, 3, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (122, 42, 35, 1, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (123, 42, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (124, 42, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (125, 43, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (126, 43, 57, 2, 26900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (127, 43, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (128, 44, 53, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (129, 44, 12, 1, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (130, 44, 35, 2, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (131, 44, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (132, 44, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (133, 45, 18, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (134, 45, 41, 3, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (135, 45, 51, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (136, 45, 4, 2, 79900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (137, 46, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (138, 47, 37, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (139, 48, 8, 1, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (140, 48, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (141, 48, 50, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (142, 48, 46, 3, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (143, 48, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (144, 49, 36, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (145, 50, 51, 1, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (146, 50, 9, 2, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (147, 51, 34, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (148, 51, 27, 1, 47900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (149, 51, 50, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (150, 51, 53, 2, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (151, 52, 54, 1, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (152, 53, 13, 2, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (153, 53, 41, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (154, 53, 36, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (155, 54, 3, 1, 28900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (156, 54, 53, 3, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (157, 54, 56, 3, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (158, 54, 2, 2, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (159, 54, 6, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (160, 55, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (161, 55, 30, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (162, 55, 5, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (163, 55, 45, 2, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (164, 56, 33, 2, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (165, 56, 36, 1, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (166, 56, 7, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (167, 57, 53, 3, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (168, 57, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (169, 58, 33, 3, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (170, 58, 30, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (171, 58, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (172, 58, 14, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (173, 59, 49, 1, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (174, 59, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (175, 59, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (176, 60, 49, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (177, 60, 36, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (178, 60, 18, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (179, 60, 53, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (180, 61, 33, 2, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (181, 61, 3, 2, 28900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (182, 61, 9, 3, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (183, 61, 46, 2, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (184, 62, 38, 3, 27900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (185, 62, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (186, 62, 33, 2, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (187, 63, 39, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (188, 64, 10, 1, 45900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (189, 64, 53, 3, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (190, 64, 44, 3, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (191, 64, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (192, 65, 46, 1, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (193, 66, 30, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (194, 66, 35, 3, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (195, 67, 50, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (196, 67, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (197, 67, 46, 3, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (198, 68, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (199, 68, 3, 3, 28900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (200, 69, 9, 3, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (201, 69, 7, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (202, 69, 40, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (203, 70, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (204, 70, 46, 1, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (205, 70, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (206, 70, 7, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (207, 71, 50, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (208, 72, 51, 2, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (209, 72, 32, 1, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (210, 72, 12, 1, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (211, 72, 48, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (212, 73, 34, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (213, 73, 32, 2, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (214, 73, 57, 2, 26900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (215, 73, 9, 1, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (216, 73, 55, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (217, 74, 12, 3, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (218, 74, 40, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (219, 75, 1, 2, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (220, 75, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (221, 76, 30, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (222, 77, 9, 1, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (223, 77, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (224, 78, 56, 3, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (225, 78, 51, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (226, 78, 6, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (227, 78, 34, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (228, 78, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (229, 79, 46, 2, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (230, 79, 38, 1, 27900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (231, 80, 47, 2, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (232, 80, 2, 1, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (233, 80, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (234, 81, 12, 3, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (235, 81, 50, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (236, 81, 9, 2, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (237, 81, 42, 2, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (238, 82, 8, 2, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (239, 82, 12, 3, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (240, 82, 35, 1, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (241, 83, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (242, 83, 30, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (243, 84, 39, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (244, 85, 9, 3, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (245, 86, 15, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (246, 86, 27, 1, 47900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (247, 86, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (248, 86, 18, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (249, 86, 4, 3, 79900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (250, 87, 10, 3, 45900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (251, 87, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (252, 87, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (253, 87, 12, 1, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (254, 88, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (255, 88, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (256, 88, 14, 2, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (257, 88, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (258, 89, 52, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (259, 89, 49, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (260, 90, 48, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (261, 91, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (262, 91, 50, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (263, 91, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (264, 91, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (265, 91, 30, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (266, 92, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (267, 92, 27, 1, 47900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (268, 92, 3, 3, 28900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (269, 93, 10, 1, 45900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (270, 93, 13, 2, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (271, 93, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (272, 94, 11, 3, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (273, 94, 9, 2, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (274, 94, 47, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (275, 95, 9, 1, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (276, 95, 54, 3, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (277, 95, 41, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (278, 95, 15, 1, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (279, 96, 36, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (280, 96, 27, 1, 47900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (281, 96, 1, 3, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (282, 96, 2, 2, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (283, 96, 34, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (284, 97, 40, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (285, 97, 34, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (286, 98, 42, 3, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (287, 99, 42, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (288, 99, 51, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (289, 99, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (290, 99, 37, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (291, 100, 12, 2, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (292, 101, 54, 2, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (293, 101, 55, 2, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (294, 101, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (295, 101, 44, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (296, 101, 35, 3, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (297, 102, 39, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (298, 102, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (299, 102, 50, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (300, 102, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (301, 102, 2, 1, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (302, 103, 46, 1, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (303, 103, 5, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (304, 104, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (305, 104, 49, 1, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (306, 104, 18, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (307, 104, 7, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (308, 105, 6, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (309, 105, 39, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (310, 105, 51, 2, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (311, 105, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (312, 105, 56, 2, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (313, 106, 32, 1, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (314, 106, 10, 2, 45900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (315, 106, 5, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (316, 107, 7, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (317, 107, 9, 2, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (318, 107, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (319, 107, 1, 2, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (320, 108, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (321, 108, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (322, 109, 13, 3, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (323, 109, 38, 1, 27900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (324, 109, 35, 3, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (325, 109, 12, 2, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (326, 109, 44, 3, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (327, 110, 46, 2, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (328, 110, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (329, 111, 39, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (330, 111, 41, 3, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (331, 111, 6, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (332, 111, 7, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (333, 111, 50, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (334, 112, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (335, 113, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (336, 114, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (337, 114, 23, 1, 51900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (338, 114, 7, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (339, 114, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (340, 114, 47, 2, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (341, 115, 11, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (342, 115, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (343, 115, 36, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (344, 115, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (345, 115, 30, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (346, 116, 14, 3, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (347, 116, 18, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (348, 117, 39, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (349, 117, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (350, 117, 40, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (351, 118, 8, 1, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (352, 118, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (353, 118, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (354, 119, 36, 2, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (355, 119, 11, 2, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (356, 120, 36, 2, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (357, 120, 33, 3, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (358, 120, 42, 2, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (359, 120, 32, 2, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (360, 121, 35, 1, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (361, 121, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (362, 122, 35, 1, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (363, 122, 53, 3, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (364, 122, 49, 2, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (365, 123, 56, 2, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (366, 123, 53, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (367, 123, 6, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (368, 124, 53, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (369, 124, 14, 3, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (370, 125, 9, 2, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (371, 126, 54, 3, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (372, 126, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (373, 126, 49, 2, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (374, 127, 45, 2, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (375, 127, 57, 2, 26900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (376, 127, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (377, 128, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (378, 128, 14, 2, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (379, 128, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (380, 128, 53, 2, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (381, 128, 32, 3, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (382, 129, 2, 2, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (383, 129, 8, 2, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (384, 129, 55, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (385, 129, 11, 2, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (386, 130, 6, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (387, 130, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (388, 130, 43, 1, 19900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (389, 131, 38, 3, 27900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (390, 131, 15, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (391, 132, 47, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (392, 133, 1, 2, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (393, 133, 40, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (394, 133, 42, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (395, 133, 11, 3, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (396, 133, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (397, 134, 23, 1, 51900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (398, 134, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (399, 134, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (400, 134, 51, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (401, 135, 13, 1, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (402, 135, 48, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (403, 135, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (404, 135, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (405, 135, 42, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (406, 136, 27, 1, 47900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (407, 136, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (408, 136, 35, 1, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (409, 136, 44, 3, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (410, 136, 12, 1, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (411, 137, 6, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (412, 137, 41, 2, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (413, 137, 35, 1, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (414, 137, 40, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (415, 138, 4, 1, 79900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (416, 138, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (417, 139, 11, 2, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (418, 140, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (419, 141, 11, 3, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (420, 141, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (421, 141, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (422, 141, 50, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (423, 141, 7, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (424, 142, 36, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (425, 143, 44, 3, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (426, 143, 4, 1, 79900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (427, 143, 12, 2, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (428, 143, 15, 1, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (429, 143, 52, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (430, 144, 48, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (431, 144, 40, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (432, 144, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (433, 145, 2, 3, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (434, 145, 15, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (435, 145, 35, 1, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (436, 145, 23, 1, 51900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (437, 146, 46, 1, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (438, 146, 18, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (439, 147, 38, 1, 27900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (440, 148, 43, 2, 19900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (441, 148, 9, 2, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (442, 148, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (443, 148, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (444, 149, 11, 2, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (445, 150, 11, 3, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (446, 151, 44, 2, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (447, 152, 52, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (448, 153, 53, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (449, 153, 5, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (450, 153, 2, 3, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (451, 154, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (452, 154, 53, 2, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (453, 154, 47, 3, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (454, 154, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (455, 154, 32, 1, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (456, 155, 32, 3, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (457, 155, 27, 1, 47900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (458, 155, 57, 1, 26900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (459, 156, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (460, 156, 35, 2, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (461, 156, 51, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (462, 157, 52, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (463, 158, 35, 3, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (464, 158, 53, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (465, 158, 51, 1, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (466, 159, 38, 3, 27900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (467, 159, 2, 2, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (468, 159, 46, 3, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (469, 160, 15, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (470, 161, 4, 3, 79900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (471, 161, 2, 3, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (472, 161, 10, 1, 45900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (473, 162, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (474, 162, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (475, 162, 9, 2, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (476, 163, 53, 3, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (477, 163, 12, 2, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (478, 163, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (479, 163, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (480, 163, 47, 3, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (481, 164, 15, 1, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (482, 164, 41, 2, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (483, 164, 37, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (484, 164, 7, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (485, 164, 32, 1, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (486, 165, 14, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (487, 165, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (488, 165, 45, 2, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (489, 166, 35, 2, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (490, 166, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (491, 166, 7, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (492, 167, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (493, 167, 7, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (494, 167, 5, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (495, 168, 42, 2, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (496, 168, 11, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (497, 168, 39, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (498, 168, 57, 1, 26900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (499, 169, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (500, 170, 14, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (501, 171, 6, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (502, 171, 42, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (503, 171, 35, 2, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (504, 172, 15, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (505, 172, 54, 1, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (506, 172, 18, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (507, 173, 53, 3, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (508, 173, 34, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (509, 173, 27, 1, 47900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (510, 173, 35, 1, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (511, 174, 10, 1, 45900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (512, 174, 8, 1, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (513, 174, 49, 1, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (514, 174, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (515, 174, 12, 1, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (516, 175, 6, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (517, 176, 8, 3, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (518, 176, 27, 1, 47900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (519, 176, 10, 1, 45900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (520, 176, 37, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (521, 177, 39, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (522, 177, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (523, 177, 3, 3, 28900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (524, 177, 12, 3, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (525, 177, 18, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (526, 178, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (527, 179, 9, 3, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (528, 179, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (529, 180, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (530, 180, 14, 3, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (531, 181, 9, 3, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (532, 181, 50, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (533, 181, 55, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (534, 181, 34, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (535, 182, 33, 3, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (536, 182, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (537, 182, 41, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (538, 182, 8, 2, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (539, 183, 4, 1, 79900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (540, 183, 11, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (541, 183, 55, 3, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (542, 183, 37, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (543, 184, 15, 2, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (544, 185, 44, 3, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (545, 185, 34, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (546, 185, 53, 3, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (547, 186, 18, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (548, 186, 41, 2, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (549, 186, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (550, 187, 44, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (551, 187, 9, 3, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (552, 187, 47, 2, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (553, 188, 44, 3, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (554, 188, 35, 2, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (555, 189, 48, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (556, 189, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (557, 190, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (558, 190, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (559, 190, 38, 1, 27900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (560, 191, 56, 1, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (561, 192, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (562, 192, 41, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (563, 193, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (564, 193, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (565, 193, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (566, 193, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (567, 194, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (568, 194, 9, 3, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (569, 194, 7, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (570, 195, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (571, 195, 32, 1, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (572, 196, 33, 3, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (573, 196, 11, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (574, 196, 8, 2, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (575, 196, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (576, 196, 46, 2, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (577, 197, 8, 3, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (578, 197, 36, 1, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (579, 197, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (580, 197, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (581, 198, 33, 3, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (582, 199, 46, 1, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (583, 199, 27, 1, 47900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (584, 199, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (585, 200, 43, 1, 19900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (586, 201, 30, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (587, 201, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (588, 202, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (589, 202, 48, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (590, 202, 8, 1, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (591, 203, 12, 2, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (592, 203, 8, 2, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (593, 203, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (594, 204, 55, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (595, 205, 2, 3, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (596, 205, 56, 1, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (597, 205, 44, 2, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (598, 205, 57, 2, 26900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (599, 205, 54, 1, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (600, 206, 43, 2, 19900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (601, 206, 56, 3, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (602, 207, 40, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (603, 207, 4, 2, 79900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (604, 207, 1, 2, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (605, 207, 42, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (606, 207, 11, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (607, 208, 6, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (608, 208, 30, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (609, 209, 36, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (610, 210, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (611, 210, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (612, 210, 53, 2, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (613, 210, 4, 3, 79900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (614, 211, 36, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (615, 211, 34, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (616, 211, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (617, 212, 46, 1, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (618, 212, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (619, 213, 1, 3, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (620, 213, 34, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (621, 213, 48, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (622, 213, 4, 2, 79900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (623, 214, 39, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (624, 214, 57, 3, 26900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (625, 214, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (626, 214, 33, 1, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (627, 214, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (628, 215, 56, 3, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (629, 215, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (630, 215, 46, 1, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (631, 215, 48, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (632, 215, 36, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (633, 216, 46, 2, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (634, 216, 8, 3, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (635, 216, 49, 2, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (636, 217, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (637, 218, 14, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (638, 218, 49, 2, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (639, 218, 35, 2, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (640, 219, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (641, 220, 54, 3, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (642, 220, 15, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (643, 220, 41, 2, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (644, 220, 46, 3, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (645, 221, 8, 3, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (646, 221, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (647, 221, 3, 1, 28900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (648, 221, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (649, 221, 18, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (650, 222, 39, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (651, 222, 4, 3, 79900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (652, 222, 50, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (653, 223, 11, 2, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (654, 223, 27, 1, 47900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (655, 223, 35, 1, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (656, 223, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (657, 223, 6, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (658, 224, 40, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (659, 224, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (660, 224, 3, 1, 28900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (661, 224, 44, 2, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (662, 224, 57, 2, 26900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (663, 225, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (664, 225, 33, 1, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (665, 226, 56, 2, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (666, 226, 44, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (667, 227, 3, 1, 28900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (668, 227, 6, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (669, 227, 5, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (670, 228, 44, 3, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (671, 228, 8, 3, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (672, 228, 35, 3, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (673, 228, 1, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (674, 229, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (675, 229, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (676, 229, 53, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (677, 229, 43, 3, 19900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (678, 230, 10, 3, 45900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (679, 230, 8, 2, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (680, 230, 3, 3, 28900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (681, 230, 1, 3, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (682, 230, 37, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (683, 231, 54, 3, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (684, 231, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (685, 231, 13, 1, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (686, 231, 8, 3, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (687, 231, 12, 2, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (688, 232, 7, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (689, 232, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (690, 233, 52, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (691, 233, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (692, 233, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (693, 234, 50, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (694, 234, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (695, 234, 32, 1, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (696, 235, 41, 3, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (697, 235, 2, 1, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (698, 235, 53, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (699, 235, 38, 3, 27900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (700, 235, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (701, 236, 47, 3, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (702, 236, 55, 3, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (703, 236, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (704, 236, 9, 2, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (705, 236, 30, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (706, 237, 48, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (707, 237, 47, 2, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (708, 238, 34, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (709, 238, 51, 2, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (710, 239, 38, 1, 27900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (711, 239, 35, 2, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (712, 239, 37, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (713, 240, 32, 3, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (714, 240, 51, 1, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (715, 240, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (716, 241, 46, 2, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (717, 241, 53, 2, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (718, 241, 8, 3, 94900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (719, 241, 43, 1, 19900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (720, 241, 15, 2, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (721, 242, 9, 3, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (722, 242, 41, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (723, 243, 6, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (724, 243, 14, 2, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (725, 243, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (726, 244, 30, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (727, 244, 39, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (728, 244, 38, 2, 27900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (729, 245, 40, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (730, 245, 39, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (731, 245, 3, 1, 28900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (732, 245, 57, 1, 26900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (733, 246, 45, 3, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (734, 247, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (735, 247, 50, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (736, 247, 15, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (737, 248, 45, 2, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (738, 248, 52, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (739, 249, 49, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (740, 249, 14, 2, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (741, 249, 27, 1, 47900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (742, 249, 36, 2, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (743, 250, 51, 1, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (744, 250, 45, 3, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (745, 250, 11, 2, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (746, 250, 7, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (747, 251, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (748, 251, 6, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (749, 251, 5, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (750, 251, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (751, 251, 15, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (752, 252, 55, 3, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (753, 252, 43, 2, 19900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (754, 253, 18, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (755, 254, 6, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (756, 255, 1, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (757, 255, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (758, 255, 12, 1, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (759, 255, 27, 1, 47900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (760, 255, 33, 2, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (761, 256, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (762, 256, 45, 1, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (763, 256, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (764, 256, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (765, 256, 37, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (766, 257, 23, 1, 51900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (767, 257, 34, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (768, 257, 35, 1, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (769, 257, 1, 2, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (770, 258, 12, 1, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (771, 258, 48, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (772, 258, 44, 3, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (773, 259, 54, 2, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (774, 259, 40, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (775, 260, 40, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (776, 260, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (777, 260, 32, 2, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (778, 261, 3, 3, 28900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (779, 261, 33, 1, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (780, 261, 23, 1, 51900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (781, 261, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (782, 261, 56, 3, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (783, 262, 12, 1, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (784, 262, 36, 2, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (785, 262, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (786, 263, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (787, 263, 12, 3, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (788, 263, 37, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (789, 264, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (790, 264, 52, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (791, 265, 4, 1, 79900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (792, 265, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (793, 265, 7, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (794, 265, 45, 2, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (795, 265, 11, 3, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (796, 266, 23, 1, 51900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (797, 267, 32, 1, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (798, 267, 50, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (799, 267, 48, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (800, 267, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (801, 267, 57, 2, 26900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (802, 268, 6, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (803, 269, 48, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (804, 269, 38, 2, 27900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (805, 269, 34, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (806, 270, 5, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (807, 271, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (808, 271, 15, 2, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (809, 271, 16, 1, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (810, 271, 48, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (811, 272, 18, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (812, 272, 36, 1, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (813, 272, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (814, 272, 9, 3, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (815, 272, 45, 2, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (816, 273, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (817, 274, 1, 2, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (818, 274, 45, 1, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (819, 274, 32, 2, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (820, 274, 49, 2, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (821, 274, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (822, 275, 54, 1, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (823, 275, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (824, 275, 15, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (825, 275, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (826, 276, 9, 1, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (827, 276, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (828, 277, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (829, 278, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (830, 278, 30, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (831, 278, 45, 1, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (832, 278, 51, 1, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (833, 279, 50, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (834, 280, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (835, 280, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (836, 281, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (837, 281, 57, 3, 26900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (838, 282, 1, 3, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (839, 282, 3, 3, 28900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (840, 283, 4, 2, 79900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (841, 284, 47, 2, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (842, 284, 13, 2, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (843, 284, 2, 3, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (844, 284, 45, 1, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (845, 285, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (846, 285, 47, 3, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (847, 285, 30, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (848, 286, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (849, 286, 47, 2, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (850, 286, 12, 3, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (851, 286, 57, 1, 26900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (852, 286, 2, 2, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (853, 287, 27, 1, 47900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (854, 287, 42, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (855, 287, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (856, 288, 42, 3, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (857, 288, 54, 3, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (858, 288, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (859, 288, 43, 3, 19900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (860, 288, 32, 2, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (861, 289, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (862, 290, 54, 2, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (863, 291, 37, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (864, 291, 41, 3, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (865, 292, 51, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (866, 292, 12, 2, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (867, 293, 36, 2, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (868, 293, 21, 1, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (869, 293, 55, 3, 8900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (870, 294, 48, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (871, 294, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (872, 294, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (873, 294, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (874, 294, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (875, 295, 36, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (876, 295, 33, 1, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (877, 295, 37, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (878, 296, 37, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (879, 296, 14, 2, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (880, 296, 47, 2, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (881, 296, 5, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (882, 297, 50, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (883, 298, 4, 2, 79900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (884, 298, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (885, 298, 34, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (886, 298, 3, 1, 28900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (887, 299, 37, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (888, 299, 33, 2, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (889, 299, 6, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (890, 299, 15, 1, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (891, 299, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (892, 300, 33, 1, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (893, 300, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (894, 300, 50, 2, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (895, 300, 45, 3, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (896, 301, 44, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (897, 301, 37, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (898, 301, 6, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (899, 302, 53, 2, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (900, 302, 52, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (901, 302, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (902, 302, 40, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (903, 302, 10, 3, 45900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (904, 303, 56, 2, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (905, 303, 54, 1, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (906, 304, 14, 3, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (907, 304, 35, 2, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (908, 304, 34, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (909, 304, 49, 3, 15900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (910, 304, 17, 1, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (911, 305, 51, 3, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (912, 305, 45, 2, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (913, 306, 15, 1, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (914, 306, 25, 1, 22900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (915, 306, 33, 2, 13900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (916, 306, 46, 3, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (917, 307, 48, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (918, 307, 11, 2, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (919, 307, 2, 2, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (920, 307, 23, 1, 51900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (921, 308, 15, 2, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (922, 308, 10, 3, 45900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (923, 308, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (924, 309, 10, 2, 45900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (925, 309, 28, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (926, 309, 20, 1, 7900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (927, 309, 39, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (928, 309, 22, 1, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (929, 310, 42, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (930, 310, 37, 2, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (931, 311, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (932, 311, 48, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (933, 311, 53, 2, 17900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (934, 312, 40, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (935, 312, 18, 1, 9900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (936, 312, 39, 1, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (937, 312, 37, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (938, 312, 15, 1, 32900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (939, 313, 31, 1, 36900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (940, 313, 9, 1, 72900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (941, 313, 11, 2, 89900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (942, 313, 13, 1, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (943, 314, 56, 2, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (944, 314, 40, 2, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (945, 314, 32, 1, 18900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (946, 314, 45, 2, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (947, 315, 39, 3, 34900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (948, 315, 35, 1, 29900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (949, 315, 34, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (950, 315, 42, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (951, 315, 57, 2, 26900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (952, 316, 13, 2, 21900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (953, 317, 54, 3, 12900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (954, 317, 42, 3, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (955, 317, 29, 1, 52900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (956, 317, 6, 1, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (957, 318, 12, 2, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (958, 319, 41, 3, 42900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (959, 319, 24, 1, 57900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (960, 319, 6, 3, 39900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (961, 319, 34, 3, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (962, 320, 12, 3, 61900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (963, 320, 50, 1, 24900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (964, 321, 1, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (965, 322, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (966, 323, 1, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (967, 324, 2, 2, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (968, 325, 1, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (969, 326, 2, 2, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (970, 327, 1, 1, 44900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (971, 328, 19, 1, 14900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (972, 329, 1, 1, 24500);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (973, 330, 2, 2, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (974, 331, 1, 1, 24500);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (975, 332, 26, 1, 31900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (976, 333, 1, 1, 24500);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (977, 334, 2, 2, 64900);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (978, 335, 1, 1, 24500);
INSERT INTO "order_items" ("id", "order_id", "product_id", "quantity", "unit_price_kurus") VALUES (979, 336, 12, 1, 61900);

-- sales: 295 satır
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (1, 1, 'FTR-2026-000001', '2026-11-15 16:13:38', 370900, 0, 370900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (2, 2, 'FTR-2026-000002', '2026-12-06 19:11:38', 124500, 0, 124500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (3, 4, 'FTR-2026-000003', '2026-11-07 15:51:38', 211100, 0, 211100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (4, 5, 'FTR-2026-000004', '2026-07-26 11:39:38', 61800, 0, 61800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (5, 6, 'FTR-2026-000005', '2026-12-09 23:14:38', 216600, 10830, 205770);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (6, 7, 'FTR-2026-000006', '2026-08-06 01:39:38', 117600, 5880, 111720);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (7, 8, 'FTR-2026-000007', '2026-06-20 14:13:38', 72900, 0, 72900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (8, 9, 'FTR-2026-000008', '2026-12-13 23:36:38', 36900, 0, 36900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (9, 10, 'FTR-2026-000009', '2026-10-14 01:06:38', 159800, 0, 159800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (10, 11, 'FTR-2026-000010', '2026-10-06 17:31:38', 145800, 0, 145800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (11, 12, 'FTR-2026-000011', '2026-10-26 12:16:38', 98700, 4935, 93765);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (12, 13, 'FTR-2026-000012', '2026-10-18 00:52:38', 89900, 0, 89900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (13, 14, 'FTR-2026-000013', '2026-08-27 16:28:38', 301300, 0, 301300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (14, 16, 'FTR-2026-000014', '2026-07-23 20:42:38', 317700, 15885, 301815);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (15, 17, 'FTR-2026-000015', '2026-12-12 23:20:38', 203400, 0, 203400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (16, 18, 'FTR-2026-000016', '2026-12-12 14:33:38', 127500, 0, 127500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (17, 19, 'FTR-2026-000017', '2026-12-11 05:52:38', 85400, 0, 85400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (18, 20, 'FTR-2026-000018', '2026-09-29 22:08:38', 37700, 0, 37700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (19, 21, 'FTR-2026-000019', '2026-10-18 04:15:38', 195400, 9770, 185630);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (20, 22, 'FTR-2026-000020', '2026-09-19 13:05:38', 89900, 0, 89900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (21, 23, 'FTR-2026-000021', '2026-12-08 05:03:38', 97600, 0, 97600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (22, 24, 'FTR-2026-000022', '2026-07-09 20:44:38', 242500, 12125, 230375);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (23, 25, 'FTR-2026-000023', '2026-10-11 13:25:38', 410100, 0, 410100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (24, 26, 'FTR-2026-000024', '2026-10-02 22:04:38', 279300, 0, 279300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (25, 27, 'FTR-2026-000025', '2026-10-13 13:09:38', 132800, 0, 132800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (26, 28, 'FTR-2026-000026', '2026-12-11 17:43:38', 95700, 0, 95700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (27, 29, 'FTR-2026-000027', '2026-12-10 05:26:38', 318000, 0, 318000);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (28, 30, 'FTR-2026-000028', '2026-11-07 19:48:38', 231300, 0, 231300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (29, 31, 'FTR-2026-000029', '2026-11-25 03:58:38', 280800, 0, 280800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (30, 32, 'FTR-2026-000030', '2026-08-10 03:00:38', 157600, 0, 157600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (31, 33, 'FTR-2026-000031', '2026-11-07 16:39:38', 185400, 0, 185400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (32, 34, 'FTR-2026-000032', '2026-09-06 19:59:38', 381300, 19065, 362235);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (33, 35, 'FTR-2026-000033', '2026-07-30 20:44:38', 71700, 0, 71700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (34, 36, 'FTR-2026-000034', '2026-11-03 03:40:38', 69600, 0, 69600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (35, 37, 'FTR-2026-000035', '2026-11-16 03:33:38', 206600, 0, 206600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (36, 38, 'FTR-2026-000036', '2026-12-04 15:36:38', 54800, 0, 54800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (37, 40, 'FTR-2026-000037', '2026-11-16 08:06:38', 74700, 0, 74700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (38, 43, 'FTR-2026-000038', '2026-07-20 07:02:38', 125600, 0, 125600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (39, 44, 'FTR-2026-000039', '2026-10-28 14:56:38', 244400, 0, 244400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (40, 45, 'FTR-2026-000040', '2026-11-27 17:30:38', 397100, 0, 397100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (41, 46, 'FTR-2026-000041', '2026-06-29 03:47:38', 8900, 0, 8900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (42, 47, 'FTR-2026-000042', '2026-09-13 09:29:38', 39900, 0, 39900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (43, 48, 'FTR-2026-000043', '2026-11-17 04:47:38', 272200, 0, 272200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (44, 49, 'FTR-2026-000044', '2026-11-27 17:28:38', 47700, 0, 47700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (45, 50, 'FTR-2026-000045', '2026-08-22 08:45:38', 178700, 8935, 169765);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (46, 51, 'FTR-2026-000046', '2026-10-10 13:50:38', 183300, 0, 183300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (47, 52, 'FTR-2026-000047', '2026-12-02 13:50:38', 12900, 0, 12900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (48, 53, 'FTR-2026-000048', '2026-11-05 00:58:38', 134400, 0, 134400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (49, 54, 'FTR-2026-000049', '2026-09-16 12:50:38', 397800, 0, 397800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (50, 55, 'FTR-2026-000050', '2026-10-04 11:15:38', 158400, 0, 158400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (51, 56, 'FTR-2026-000051', '2026-11-06 21:46:38', 113500, 5675, 107825);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (52, 57, 'FTR-2026-000052', '2026-12-06 22:45:38', 143600, 0, 143600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (53, 58, 'FTR-2026-000053', '2026-06-17 16:43:38', 110400, 0, 110400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (54, 60, 'FTR-2026-000054', '2026-09-21 02:01:38', 123200, 6160, 117040);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (55, 61, 'FTR-2026-000055', '2026-06-20 13:37:38', 342100, 17105, 324995);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (56, 62, 'FTR-2026-000056', '2026-11-04 11:44:38', 154400, 0, 154400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (57, 63, 'FTR-2026-000057', '2026-10-28 09:40:38', 69800, 0, 69800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (58, 64, 'FTR-2026-000058', '2026-08-20 12:44:38', 153200, 0, 153200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (59, 66, 'FTR-2026-000059', '2026-09-30 13:31:38', 134600, 0, 134600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (60, 67, 'FTR-2026-000060', '2026-09-13 02:06:38', 96500, 0, 96500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (61, 68, 'FTR-2026-000061', '2026-11-10 13:05:38', 101600, 5080, 96520);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (62, 70, 'FTR-2026-000062', '2026-11-17 09:48:38', 203400, 0, 203400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (63, 71, 'FTR-2026-000063', '2026-07-15 16:25:38', 24900, 0, 24900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (64, 73, 'FTR-2026-000064', '2026-09-22 05:00:38', 248100, 0, 248100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (65, 74, 'FTR-2026-000065', '2026-08-21 08:11:38', 255500, 0, 255500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (66, 75, 'FTR-2026-000066', '2026-10-23 05:24:38', 107700, 0, 107700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (67, 76, 'FTR-2026-000067', '2026-11-08 13:06:38', 44900, 2245, 42655);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (68, 77, 'FTR-2026-000068', '2026-08-26 10:51:38', 109800, 0, 109800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (69, 78, 'FTR-2026-000069', '2026-08-24 16:35:38', 322000, 16100, 305900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (70, 79, 'FTR-2026-000070', '2026-09-21 03:33:38', 65700, 0, 65700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (71, 80, 'FTR-2026-000071', '2026-10-13 15:08:38', 116600, 0, 116600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (72, 81, 'FTR-2026-000072', '2026-08-24 14:11:38', 522000, 0, 522000);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (73, 82, 'FTR-2026-000073', '2026-10-27 09:21:38', 405400, 0, 405400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (74, 83, 'FTR-2026-000074', '2026-08-12 22:28:38', 53800, 0, 53800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (75, 84, 'FTR-2026-000075', '2026-12-12 10:07:38', 34900, 0, 34900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (76, 85, 'FTR-2026-000076', '2026-11-18 07:09:38', 218700, 0, 218700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (77, 86, 'FTR-2026-000077', '2026-09-19 09:42:38', 404100, 0, 404100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (78, 87, 'FTR-2026-000078', '2026-06-23 10:42:38', 230400, 0, 230400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (79, 88, 'FTR-2026-000079', '2026-07-07 13:28:38', 99500, 4975, 94525);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (80, 89, 'FTR-2026-000080', '2026-12-10 19:47:38', 152400, 0, 152400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (81, 93, 'FTR-2026-000081', '2026-11-30 23:45:38', 132600, 0, 132600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (82, 94, 'FTR-2026-000082', '2026-11-15 15:59:38', 425400, 0, 425400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (83, 95, 'FTR-2026-000083', '2026-09-30 06:07:38', 187400, 0, 187400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (84, 96, 'FTR-2026-000084', '2026-09-11 09:54:38', 385000, 0, 385000);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (85, 97, 'FTR-2026-000085', '2026-08-02 02:32:38', 119600, 0, 119600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (86, 98, 'FTR-2026-000086', '2026-06-26 16:59:38', 173700, 0, 173700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (87, 99, 'FTR-2026-000087', '2026-09-25 06:45:38', 239400, 0, 239400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (88, 100, 'FTR-2026-000088', '2026-11-14 06:07:38', 123800, 6190, 117610);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (89, 101, 'FTR-2026-000089', '2026-07-29 19:04:38', 171100, 0, 171100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (90, 102, 'FTR-2026-000090', '2026-12-10 17:44:38', 341200, 0, 341200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (91, 103, 'FTR-2026-000091', '2026-11-25 12:40:38', 98700, 4935, 93765);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (92, 105, 'FTR-2026-000092', '2026-10-13 13:43:38', 314200, 0, 314200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (93, 106, 'FTR-2026-000093', '2026-09-21 02:52:38', 190500, 0, 190500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (94, 107, 'FTR-2026-000094', '2026-10-30 00:14:38', 313300, 0, 313300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (95, 108, 'FTR-2026-000095', '2026-10-17 10:26:38', 126800, 0, 126800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (96, 109, 'FTR-2026-000096', '2026-06-25 00:23:38', 351800, 0, 351800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (97, 110, 'FTR-2026-000097', '2026-07-29 18:42:38', 77700, 0, 77700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (98, 111, 'FTR-2026-000098', '2026-09-27 09:03:38', 378000, 0, 378000);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (99, 112, 'FTR-2026-000099', '2026-08-29 19:01:38', 17900, 0, 17900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (100, 113, 'FTR-2026-000100', '2026-10-14 19:18:38', 36900, 0, 36900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (101, 114, 'FTR-2026-000101', '2026-12-05 03:49:38', 231300, 11565, 219735);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (102, 115, 'FTR-2026-000102', '2026-07-22 10:32:38', 265300, 0, 265300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (103, 116, 'FTR-2026-000103', '2026-08-17 01:55:38', 54600, 0, 54600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (104, 117, 'FTR-2026-000104', '2026-10-29 01:56:38', 127600, 0, 127600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (105, 118, 'FTR-2026-000105', '2026-07-30 22:30:38', 111700, 0, 111700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (106, 119, 'FTR-2026-000106', '2026-09-15 13:02:38', 211600, 10580, 201020);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (107, 120, 'FTR-2026-000107', '2026-09-10 20:24:38', 227100, 0, 227100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (108, 121, 'FTR-2026-000108', '2026-12-08 07:36:38', 44800, 0, 44800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (109, 122, 'FTR-2026-000109', '2026-09-25 04:48:38', 115400, 0, 115400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (110, 123, 'FTR-2026-000110', '2026-08-16 10:21:38', 101600, 0, 101600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (111, 124, 'FTR-2026-000111', '2026-07-19 11:50:38', 62600, 0, 62600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (112, 126, 'FTR-2026-000112', '2026-07-06 23:12:38', 79400, 3970, 75430);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (113, 127, 'FTR-2026-000113', '2026-10-28 06:05:38', 137500, 0, 137500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (114, 128, 'FTR-2026-000114', '2026-08-18 17:01:38', 194100, 0, 194100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (115, 129, 'FTR-2026-000115', '2026-08-05 09:22:38', 508300, 0, 508300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (116, 130, 'FTR-2026-000116', '2026-07-15 22:21:38', 197500, 0, 197500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (117, 131, 'FTR-2026-000117', '2026-10-18 05:33:38', 182400, 0, 182400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (118, 132, 'FTR-2026-000118', '2026-12-03 18:15:38', 9900, 495, 9405);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (119, 133, 'FTR-2026-000119', '2026-12-02 04:07:38', 575000, 28750, 546250);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (120, 134, 'FTR-2026-000120', '2026-07-21 05:42:38', 280400, 14020, 266380);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (121, 135, 'FTR-2026-000121', '2026-08-07 09:05:38', 151500, 0, 151500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (122, 136, 'FTR-2026-000122', '2026-09-29 08:15:38', 242300, 12115, 230185);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (123, 137, 'FTR-2026-000123', '2026-06-29 19:04:38', 225400, 11270, 214130);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (124, 138, 'FTR-2026-000124', '2026-09-27 19:19:38', 88800, 4440, 84360);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (125, 139, 'FTR-2026-000125', '2026-11-07 10:12:38', 179800, 0, 179800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (126, 140, 'FTR-2026-000126', '2026-11-28 04:20:38', 42900, 0, 42900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (127, 141, 'FTR-2026-000127', '2026-09-20 06:02:38', 405300, 0, 405300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (128, 142, 'FTR-2026-000128', '2026-12-14 07:05:38', 47700, 0, 47700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (129, 143, 'FTR-2026-000129', '2026-11-16 21:44:38', 351100, 0, 351100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (130, 144, 'FTR-2026-000130', '2026-11-04 13:47:38', 128500, 0, 128500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (131, 145, 'FTR-2026-000131', '2026-08-17 14:00:38', 375200, 18760, 356440);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (132, 148, 'FTR-2026-000132', '2026-10-03 10:54:38', 209400, 0, 209400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (133, 149, 'FTR-2026-000133', '2026-11-13 06:07:38', 179800, 0, 179800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (134, 150, 'FTR-2026-000134', '2026-06-26 01:34:38', 269700, 0, 269700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (135, 151, 'FTR-2026-000135', '2026-11-21 21:28:38', 29800, 0, 29800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (136, 152, 'FTR-2026-000136', '2026-06-28 17:13:38', 34900, 1745, 33155);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (137, 153, 'FTR-2026-000137', '2026-11-21 01:54:38', 252500, 0, 252500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (138, 154, 'FTR-2026-000138', '2026-07-27 21:20:38', 156200, 0, 156200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (139, 155, 'FTR-2026-000139', '2026-11-12 03:35:38', 131500, 6575, 124925);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (140, 157, 'FTR-2026-000140', '2026-10-03 19:24:38', 69800, 3490, 66310);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (141, 158, 'FTR-2026-000141', '2026-08-11 00:43:38', 140500, 0, 140500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (142, 159, 'FTR-2026-000142', '2026-10-31 02:44:38', 270200, 0, 270200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (143, 160, 'FTR-2026-000143', '2026-07-25 15:51:38', 98700, 0, 98700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (144, 161, 'FTR-2026-000144', '2026-11-03 11:42:38', 480300, 0, 480300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (145, 162, 'FTR-2026-000145', '2026-06-26 19:54:38', 243600, 0, 243600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (146, 163, 'FTR-2026-000146', '2026-11-26 13:29:38', 238000, 11900, 226100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (147, 165, 'FTR-2026-000147', '2026-10-31 21:45:38', 49600, 0, 49600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (148, 167, 'FTR-2026-000148', '2026-08-13 00:58:38', 132600, 6630, 125970);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (149, 168, 'FTR-2026-000149', '2026-06-22 21:07:38', 267500, 0, 267500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (150, 169, 'FTR-2026-000150', '2026-08-25 14:13:38', 31900, 0, 31900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (151, 170, 'FTR-2026-000151', '2026-10-29 18:04:38', 14900, 0, 14900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (152, 172, 'FTR-2026-000152', '2026-07-14 20:03:38', 121500, 0, 121500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (153, 173, 'FTR-2026-000153', '2026-08-31 14:11:38', 181300, 0, 181300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (154, 174, 'FTR-2026-000154', '2026-08-21 15:31:38', 271500, 0, 271500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (155, 175, 'FTR-2026-000155', '2026-11-23 11:15:38', 79800, 0, 79800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (156, 176, 'FTR-2026-000156', '2026-10-01 08:14:38', 418400, 0, 418400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (157, 177, 'FTR-2026-000157', '2026-09-27 20:55:38', 389000, 0, 389000);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (158, 180, 'FTR-2026-000158', '2026-08-08 21:42:38', 97600, 0, 97600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (159, 181, 'FTR-2026-000159', '2026-07-29 15:04:38', 277400, 0, 277400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (160, 182, 'FTR-2026-000160', '2026-12-13 06:56:38', 306300, 0, 306300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (161, 183, 'FTR-2026-000161', '2026-09-17 20:43:38', 236400, 0, 236400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (162, 184, 'FTR-2026-000162', '2026-10-01 09:22:38', 65800, 0, 65800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (163, 185, 'FTR-2026-000163', '2026-10-18 19:48:38', 148200, 7410, 140790);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (164, 186, 'FTR-2026-000164', '2026-09-22 12:23:38', 185600, 0, 185600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (165, 187, 'FTR-2026-000165', '2026-11-25 15:00:38', 253400, 0, 253400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (166, 188, 'FTR-2026-000166', '2026-10-22 07:27:38', 104500, 0, 104500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (167, 189, 'FTR-2026-000167', '2026-07-23 10:13:38', 92600, 0, 92600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (168, 190, 'FTR-2026-000168', '2026-11-03 05:37:38', 103700, 0, 103700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (169, 191, 'FTR-2026-000169', '2026-10-10 02:01:38', 21900, 1095, 20805);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (170, 192, 'FTR-2026-000170', '2026-09-20 17:02:38', 132800, 0, 132800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (171, 193, 'FTR-2026-000171', '2026-09-20 03:15:38', 131600, 0, 131600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (172, 194, 'FTR-2026-000172', '2026-08-12 14:32:38', 331300, 0, 331300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (173, 195, 'FTR-2026-000173', '2026-06-29 17:06:38', 61800, 3090, 58710);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (174, 196, 'FTR-2026-000174', '2026-12-14 01:00:38', 417100, 0, 417100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (175, 197, 'FTR-2026-000175', '2026-09-01 10:21:38', 355400, 0, 355400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (176, 198, 'FTR-2026-000176', '2026-12-05 14:54:38', 41700, 0, 41700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (177, 200, 'FTR-2026-000177', '2026-10-06 01:34:38', 19900, 0, 19900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (178, 202, 'FTR-2026-000178', '2026-12-11 02:42:38', 159700, 0, 159700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (179, 203, 'FTR-2026-000179', '2026-11-03 17:43:38', 345500, 0, 345500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (180, 204, 'FTR-2026-000180', '2026-08-02 10:31:38', 8900, 445, 8455);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (181, 205, 'FTR-2026-000181', '2026-08-02 09:30:38', 313100, 0, 313100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (182, 206, 'FTR-2026-000182', '2026-11-14 21:56:38', 105500, 0, 105500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (183, 207, 'FTR-2026-000183', '2026-10-17 00:10:38', 502100, 0, 502100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (184, 208, 'FTR-2026-000184', '2026-06-25 06:56:38', 124700, 0, 124700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (185, 209, 'FTR-2026-000185', '2026-11-05 15:41:38', 47700, 2385, 45315);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (186, 210, 'FTR-2026-000186', '2026-09-10 22:16:38', 376300, 0, 376300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (187, 211, 'FTR-2026-000187', '2026-08-22 04:46:38', 130500, 0, 130500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (188, 212, 'FTR-2026-000188', '2026-12-05 11:48:38', 61800, 3090, 58710);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (189, 213, 'FTR-2026-000189', '2026-08-09 17:17:38', 419000, 0, 419000);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (190, 214, 'FTR-2026-000190', '2026-08-27 02:44:38', 277200, 0, 277200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (191, 215, 'FTR-2026-000191', '2026-10-14 04:06:38', 247100, 0, 247100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (192, 216, 'FTR-2026-000192', '2026-06-21 10:28:38', 354300, 0, 354300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (193, 217, 'FTR-2026-000193', '2026-08-30 14:26:38', 22900, 1145, 21755);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (194, 218, 'FTR-2026-000194', '2026-08-06 22:53:38', 106500, 5325, 101175);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (195, 219, 'FTR-2026-000195', '2026-08-15 13:30:38', 22900, 0, 22900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (196, 220, 'FTR-2026-000196', '2026-06-26 06:49:38', 279900, 0, 279900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (197, 222, 'FTR-2026-000197', '2026-07-24 08:28:38', 419100, 0, 419100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (198, 223, 'FTR-2026-000198', '2026-12-08 21:49:38', 369300, 0, 369300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (199, 224, 'FTR-2026-000199', '2026-06-17 10:30:38', 191200, 0, 191200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (200, 226, 'FTR-2026-000200', '2026-11-27 14:18:38', 58700, 0, 58700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (201, 227, 'FTR-2026-000201', '2026-09-06 06:12:38', 148600, 0, 148600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (202, 228, 'FTR-2026-000202', '2026-07-08 18:45:38', 464000, 0, 464000);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (203, 229, 'FTR-2026-000203', '2026-10-30 15:30:38', 132400, 0, 132400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (204, 230, 'FTR-2026-000204', '2026-06-27 03:44:38', 588800, 0, 588800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (205, 231, 'FTR-2026-000205', '2026-11-21 10:37:38', 487000, 0, 487000);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (206, 232, 'FTR-2026-000206', '2026-11-17 01:55:38', 119600, 0, 119600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (207, 233, 'FTR-2026-000207', '2026-11-03 10:09:38', 164700, 0, 164700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (208, 234, 'FTR-2026-000208', '2026-11-12 20:23:38', 101500, 0, 101500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (209, 236, 'FTR-2026-000209', '2026-09-25 14:14:38', 262000, 0, 262000);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (210, 238, 'FTR-2026-000210', '2026-12-11 16:01:38', 115600, 0, 115600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (211, 239, 'FTR-2026-000211', '2026-12-11 10:31:38', 207400, 0, 207400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (212, 240, 'FTR-2026-000212', '2026-10-01 19:49:38', 126500, 0, 126500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (213, 241, 'FTR-2026-000213', '2026-12-08 10:42:38', 444000, 0, 444000);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (214, 242, 'FTR-2026-000214', '2026-09-04 18:38:38', 261600, 0, 261600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (215, 243, 'FTR-2026-000215', '2026-07-05 15:01:38', 202400, 10120, 192280);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (216, 244, 'FTR-2026-000216', '2026-08-05 02:27:38', 135600, 0, 135600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (217, 245, 'FTR-2026-000217', '2026-07-20 15:27:38', 265200, 0, 265200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (218, 246, 'FTR-2026-000218', '2026-07-27 09:30:38', 38700, 0, 38700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (219, 247, 'FTR-2026-000219', '2026-08-05 19:39:38', 185400, 0, 185400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (220, 248, 'FTR-2026-000220', '2026-12-14 08:25:38', 95600, 0, 95600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (221, 249, 'FTR-2026-000221', '2026-11-15 14:22:38', 157200, 0, 157200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (222, 250, 'FTR-2026-000222', '2026-09-19 19:04:38', 321200, 0, 321200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (223, 251, 'FTR-2026-000223', '2026-11-28 10:57:38', 316100, 0, 316100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (224, 252, 'FTR-2026-000224', '2026-08-22 12:16:38', 66500, 0, 66500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (225, 254, 'FTR-2026-000225', '2026-10-30 19:10:38', 119700, 0, 119700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (226, 256, 'FTR-2026-000226', '2026-11-03 04:40:38', 226300, 0, 226300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (227, 257, 'FTR-2026-000227', '2026-10-07 23:51:38', 221400, 11070, 210330);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (228, 259, 'FTR-2026-000228', '2026-11-24 00:24:38', 60700, 0, 60700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (229, 260, 'FTR-2026-000229', '2026-06-27 15:51:38', 232400, 0, 232400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (230, 261, 'FTR-2026-000230', '2026-10-23 12:58:38', 250100, 0, 250100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (231, 262, 'FTR-2026-000231', '2026-12-14 01:28:38', 111600, 0, 111600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (232, 263, 'FTR-2026-000232', '2026-10-05 01:28:38', 358300, 0, 358300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (233, 264, 'FTR-2026-000233', '2026-11-18 17:54:38', 71800, 0, 71800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (234, 265, 'FTR-2026-000234', '2026-09-08 14:26:38', 477100, 23855, 453245);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (235, 266, 'FTR-2026-000235', '2026-10-29 13:32:38', 51900, 0, 51900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (236, 267, 'FTR-2026-000236', '2026-09-05 02:42:38', 250100, 0, 250100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (237, 268, 'FTR-2026-000237', '2026-08-01 21:09:38', 39900, 0, 39900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (238, 269, 'FTR-2026-000238', '2026-08-22 12:00:38', 130500, 0, 130500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (239, 270, 'FTR-2026-000239', '2026-09-01 08:44:38', 79800, 0, 79800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (240, 271, 'FTR-2026-000240', '2026-08-11 05:49:38', 107500, 5375, 102125);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (241, 272, 'FTR-2026-000241', '2026-12-12 20:29:38', 323200, 0, 323200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (242, 273, 'FTR-2026-000242', '2026-09-29 10:50:38', 52900, 0, 52900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (243, 274, 'FTR-2026-000243', '2026-12-13 14:48:38', 209200, 0, 209200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (244, 275, 'FTR-2026-000244', '2026-10-20 13:31:38', 152400, 0, 152400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (245, 276, 'FTR-2026-000245', '2026-11-10 14:30:38', 87800, 0, 87800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (246, 277, 'FTR-2026-000246', '2026-11-26 08:00:38', 14900, 745, 14155);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (247, 278, 'FTR-2026-000247', '2026-11-19 03:31:38', 148600, 7430, 141170);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (248, 279, 'FTR-2026-000248', '2026-09-27 02:28:38', 74700, 0, 74700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (249, 280, 'FTR-2026-000249', '2026-11-17 07:31:38', 59800, 0, 59800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (250, 281, 'FTR-2026-000250', '2026-08-15 13:54:38', 138600, 0, 138600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (251, 282, 'FTR-2026-000251', '2026-11-05 02:57:38', 221400, 0, 221400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (252, 283, 'FTR-2026-000252', '2026-08-10 00:10:38', 159800, 0, 159800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (253, 284, 'FTR-2026-000253', '2026-12-04 00:43:38', 271200, 0, 271200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (254, 285, 'FTR-2026-000254', '2026-09-22 14:08:38', 164500, 8225, 156275);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (255, 286, 'FTR-2026-000255', '2026-11-09 23:40:38', 385100, 0, 385100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (256, 287, 'FTR-2026-000256', '2026-11-24 09:20:38', 195700, 0, 195700);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (257, 288, 'FTR-2026-000257', '2026-11-27 07:35:38', 332800, 16640, 316160);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (258, 289, 'FTR-2026-000258', '2026-12-14 01:32:38', 57900, 0, 57900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (259, 290, 'FTR-2026-000259', '2026-08-05 06:40:38', 25800, 1290, 24510);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (260, 291, 'FTR-2026-000260', '2026-12-06 00:46:38', 168600, 0, 168600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (261, 294, 'FTR-2026-000261', '2026-10-17 21:37:38', 185500, 9275, 176225);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (262, 295, 'FTR-2026-000262', '2026-12-14 01:05:38', 101500, 5075, 96425);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (263, 296, 'FTR-2026-000263', '2026-11-14 12:47:38', 209200, 0, 209200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (264, 297, 'FTR-2026-000264', '2026-09-15 22:24:38', 49800, 0, 49800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (265, 300, 'FTR-2026-000265', '2026-12-07 13:09:38', 142300, 0, 142300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (266, 301, 'FTR-2026-000266', '2026-09-22 14:46:38', 214400, 0, 214400);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (267, 304, 'FTR-2026-000267', '2026-11-02 04:52:38', 244800, 0, 244800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (268, 305, 'FTR-2026-000268', '2026-09-18 10:01:38', 124500, 6225, 118275);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (269, 306, 'FTR-2026-000269', '2026-12-09 10:07:38', 140300, 0, 140300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (270, 307, 'FTR-2026-000270', '2026-10-13 07:55:38', 436200, 0, 436200);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (271, 309, 'FTR-2026-000271', '2026-12-07 19:37:38', 217400, 10870, 206530);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (272, 310, 'FTR-2026-000272', '2026-07-19 22:07:38', 137700, 6885, 130815);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (273, 312, 'FTR-2026-000273', '2026-11-30 02:15:38', 302100, 0, 302100);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (274, 313, 'FTR-2026-000274', '2026-12-02 12:01:38', 311500, 0, 311500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (275, 315, 'FTR-2026-000275', '2026-10-22 07:14:38', 321000, 0, 321000);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (276, 316, 'FTR-2026-000276', '2026-09-30 19:09:38', 43800, 0, 43800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (277, 318, 'FTR-2026-000277', '2026-08-07 08:54:38', 123800, 0, 123800);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (278, 319, 'FTR-2026-000278', '2026-07-15 05:35:38', 381000, 0, 381000);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (279, 320, 'FTR-2026-000279', '2026-12-12 02:50:38', 210600, 0, 210600);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (280, 321, 'FTR-20261214-000280-436685', '2026-12-14 05:39:53', 44900, 0, 44900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (281, 322, 'POSF-20261214083953487181-0281', '2026-12-14 08:39:53', 31900, 0, 31900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (282, 323, 'FTR-20261214-000282-919029', '2026-12-14 05:43:34', 44900, 0, 44900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (283, 324, 'POSF-20261214084335206095-0283', '2026-12-14 08:43:35', 129800, 500, 129300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (284, 325, 'FTR-20261214-000284-695135', '2026-12-14 19:21:55', 44900, 0, 44900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (285, 326, 'POSF-20261214222211861204-0285', '2026-12-14 22:22:11', 129800, 500, 129300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (286, 327, 'FTR-20261214-000286-840676', '2026-12-14 19:22:16', 44900, 0, 44900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (287, 328, 'POSF-20261214222216892894-0287', '2026-12-14 22:22:16', 14900, 0, 14900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (288, 329, 'FTR-20261215-000288-430915', '2026-12-15 12:05:40', 24500, 0, 24500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (289, 330, 'POSF-20261215150540737548-0289', '2026-12-15 15:05:40', 129800, 500, 129300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (290, 331, 'FTR-20261215-000290-398657', '2026-12-15 12:05:42', 24500, 0, 24500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (291, 332, 'POSF-20261215150542448155-0291', '2026-12-15 15:05:42', 31900, 0, 31900);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (292, 333, 'FTR-20261215-000292-907352', '2026-12-15 20:38:29', 24500, 0, 24500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (293, 334, 'POSF-20261215233843165654-0293', '2026-12-15 23:38:43', 129800, 500, 129300);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (294, 335, 'FTR-20261215-000294-686908', '2026-12-15 20:38:46', 24500, 0, 24500);
INSERT INTO "sales" ("id", "order_id", "invoice_no", "sale_date", "subtotal_kurus", "discount_kurus", "total_kurus") VALUES (295, 336, 'POSF-20261215233846734859-0295', '2026-12-15 23:38:46', 61900, 0, 61900);

-- payments: 353 satır
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (1, 1, 'CARD', 370900, '2026-11-15 16:13:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (2, 2, 'CARD', 124500, '2026-12-06 19:11:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (3, 3, 'CASH', 211100, '2026-11-07 15:51:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (4, 4, 'CARD', 61800, '2026-07-26 11:39:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (5, 5, 'CASH', 205770, '2026-12-09 23:14:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (6, 6, 'CASH', 111720, '2026-08-06 01:39:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (7, 7, 'CARD', 72900, '2026-06-20 14:13:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (8, 8, 'CASH', 36900, '2026-12-13 23:36:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (9, 9, 'ONLINE', 159800, '2026-10-14 01:06:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (10, 10, 'CARD', 145800, '2026-10-06 17:31:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (11, 11, 'CASH', 93765, '2026-10-26 12:16:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (12, 12, 'CASH', 89900, '2026-10-18 00:52:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (13, 13, 'CARD', 301300, '2026-08-27 16:28:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (14, 14, 'CARD', 301815, '2026-07-23 20:42:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (15, 15, 'ONLINE', 112534, '2026-12-12 23:20:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (16, 15, 'CARD', 90866, '2026-12-12 23:20:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (17, 16, 'CASH', 76726, '2026-12-12 14:33:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (18, 16, 'CARD', 50774, '2026-12-12 14:33:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (19, 17, 'CARD', 85400, '2026-12-11 05:52:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (20, 18, 'CASH', 18810, '2026-09-29 22:08:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (21, 18, 'CARD', 18890, '2026-09-29 22:08:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (22, 19, 'CARD', 185630, '2026-10-18 04:15:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (23, 20, 'CARD', 89900, '2026-09-19 13:05:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (24, 21, 'CASH', 49188, '2026-12-08 05:03:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (25, 21, 'CARD', 48412, '2026-12-08 05:03:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (26, 22, 'CARD', 230375, '2026-07-09 20:44:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (27, 23, 'CARD', 410100, '2026-10-11 13:25:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (28, 24, 'CASH', 279300, '2026-10-02 22:04:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (29, 25, 'ONLINE', 74162, '2026-10-13 13:09:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (30, 25, 'CARD', 58638, '2026-10-13 13:09:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (31, 26, 'CARD', 95700, '2026-12-11 17:43:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (32, 27, 'CASH', 318000, '2026-12-10 05:26:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (33, 28, 'CARD', 231300, '2026-11-07 19:48:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (34, 29, 'CASH', 177616, '2026-11-25 03:58:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (35, 29, 'CARD', 103184, '2026-11-25 03:58:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (36, 30, 'ONLINE', 157600, '2026-08-10 03:00:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (37, 31, 'ONLINE', 74160, '2026-11-07 16:39:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (38, 31, 'CARD', 111240, '2026-11-07 16:39:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (39, 32, 'CASH', 362235, '2026-09-06 19:59:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (40, 33, 'ONLINE', 42007, '2026-07-30 20:44:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (41, 33, 'CARD', 29693, '2026-07-30 20:44:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (42, 34, 'CASH', 69600, '2026-11-03 03:40:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (43, 35, 'CASH', 206600, '2026-11-16 03:33:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (44, 36, 'CASH', 54800, '2026-12-04 15:36:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (45, 37, 'CASH', 74700, '2026-11-16 08:06:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (46, 38, 'ONLINE', 72449, '2026-07-20 07:02:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (47, 38, 'CARD', 53151, '2026-07-20 07:02:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (48, 39, 'CARD', 244400, '2026-10-28 14:56:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (49, 40, 'CASH', 397100, '2026-11-27 17:30:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (50, 41, 'ONLINE', 8900, '2026-06-29 03:47:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (51, 42, 'CARD', 39900, '2026-09-13 09:29:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (52, 43, 'CASH', 89722, '2026-11-17 04:47:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (53, 43, 'CARD', 182478, '2026-11-17 04:47:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (54, 44, 'ONLINE', 47700, '2026-11-27 17:28:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (55, 45, 'CARD', 169765, '2026-08-22 08:45:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (56, 46, 'CARD', 183300, '2026-10-10 13:50:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (57, 47, 'ONLINE', 12900, '2026-12-02 13:50:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (58, 48, 'CASH', 134400, '2026-11-05 00:58:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (59, 49, 'CASH', 397800, '2026-09-16 12:50:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (60, 50, 'CASH', 85957, '2026-10-04 11:15:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (61, 50, 'CARD', 72443, '2026-10-04 11:15:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (62, 51, 'ONLINE', 107825, '2026-11-06 21:46:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (63, 52, 'CARD', 143600, '2026-12-06 22:45:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (64, 53, 'CARD', 110400, '2026-06-17 16:43:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (65, 54, 'CASH', 52583, '2026-09-21 02:01:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (66, 54, 'CARD', 64457, '2026-09-21 02:01:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (67, 55, 'ONLINE', 324995, '2026-06-20 13:37:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (68, 56, 'CASH', 154400, '2026-11-04 11:44:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (69, 57, 'CASH', 69800, '2026-10-28 09:40:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (70, 58, 'CARD', 153200, '2026-08-20 12:44:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (71, 59, 'CARD', 134600, '2026-09-30 13:31:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (72, 60, 'CARD', 96500, '2026-09-13 02:06:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (73, 61, 'CARD', 96520, '2026-11-10 13:05:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (74, 62, 'ONLINE', 114139, '2026-11-17 09:48:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (75, 62, 'CARD', 89261, '2026-11-17 09:48:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (76, 63, 'CASH', 24900, '2026-07-15 16:25:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (77, 64, 'CARD', 248100, '2026-09-22 05:00:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (78, 65, 'ONLINE', 255500, '2026-08-21 08:11:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (79, 66, 'CARD', 107700, '2026-10-23 05:24:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (80, 67, 'CARD', 42655, '2026-11-08 13:06:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (81, 68, 'CARD', 109800, '2026-08-26 10:51:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (82, 69, 'ONLINE', 305900, '2026-08-24 16:35:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (83, 70, 'CASH', 65700, '2026-09-21 03:33:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (84, 71, 'CASH', 54741, '2026-10-13 15:08:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (85, 71, 'CARD', 61859, '2026-10-13 15:08:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (86, 72, 'CARD', 522000, '2026-08-24 14:11:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (87, 73, 'ONLINE', 405400, '2026-10-27 09:21:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (88, 74, 'CASH', 53800, '2026-08-12 22:28:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (89, 75, 'CASH', 34900, '2026-12-12 10:07:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (90, 76, 'CARD', 218700, '2026-11-18 07:09:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (91, 77, 'ONLINE', 404100, '2026-09-19 09:42:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (92, 78, 'CARD', 230400, '2026-06-23 10:42:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (93, 79, 'CASH', 94525, '2026-07-07 13:28:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (94, 80, 'ONLINE', 58453, '2026-12-10 19:47:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (95, 80, 'CARD', 93947, '2026-12-10 19:47:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (96, 81, 'CARD', 132600, '2026-11-30 23:45:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (97, 82, 'ONLINE', 425400, '2026-11-15 15:59:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (98, 83, 'ONLINE', 187400, '2026-09-30 06:07:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (99, 84, 'CARD', 385000, '2026-09-11 09:54:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (100, 85, 'CARD', 119600, '2026-08-02 02:32:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (101, 86, 'CASH', 78461, '2026-06-26 16:59:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (102, 86, 'CARD', 95239, '2026-06-26 16:59:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (103, 87, 'CARD', 239400, '2026-09-25 06:45:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (104, 88, 'ONLINE', 42066, '2026-11-14 06:07:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (105, 88, 'CARD', 75544, '2026-11-14 06:07:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (106, 89, 'CARD', 171100, '2026-07-29 19:04:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (107, 90, 'CARD', 341200, '2026-12-10 17:44:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (108, 91, 'ONLINE', 93765, '2026-11-25 12:40:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (109, 92, 'CASH', 314200, '2026-10-13 13:43:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (110, 93, 'ONLINE', 190500, '2026-09-21 02:52:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (111, 94, 'CARD', 313300, '2026-10-30 00:14:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (112, 95, 'CARD', 126800, '2026-10-17 10:26:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (113, 96, 'CASH', 351800, '2026-06-25 00:23:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (114, 97, 'CARD', 77700, '2026-07-29 18:42:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (115, 98, 'CASH', 262121, '2026-09-27 09:03:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (116, 98, 'CARD', 115879, '2026-09-27 09:03:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (117, 99, 'ONLINE', 17900, '2026-08-29 19:01:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (118, 100, 'CASH', 36900, '2026-10-14 19:18:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (119, 101, 'CASH', 219735, '2026-12-05 03:49:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (120, 102, 'CASH', 265300, '2026-07-22 10:32:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (121, 103, 'CASH', 54600, '2026-08-17 01:55:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (122, 104, 'CASH', 127600, '2026-10-29 01:56:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (123, 105, 'CARD', 111700, '2026-07-30 22:30:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (124, 106, 'CARD', 201020, '2026-09-15 13:02:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (125, 107, 'ONLINE', 227100, '2026-09-10 20:24:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (126, 108, 'CARD', 44800, '2026-12-08 07:36:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (127, 109, 'CASH', 115400, '2026-09-25 04:48:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (128, 110, 'CARD', 101600, '2026-08-16 10:21:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (129, 111, 'ONLINE', 62600, '2026-07-19 11:50:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (130, 112, 'CARD', 75430, '2026-07-06 23:12:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (131, 113, 'ONLINE', 137500, '2026-10-28 06:05:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (132, 114, 'CARD', 194100, '2026-08-18 17:01:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (133, 115, 'ONLINE', 508300, '2026-08-05 09:22:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (134, 116, 'CASH', 197500, '2026-07-15 22:21:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (135, 117, 'ONLINE', 79787, '2026-10-18 05:33:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (136, 117, 'CARD', 102613, '2026-10-18 05:33:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (137, 118, 'CARD', 9405, '2026-12-03 18:15:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (138, 119, 'CARD', 546250, '2026-12-02 04:07:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (139, 120, 'CARD', 266380, '2026-07-21 05:42:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (140, 121, 'CASH', 151500, '2026-08-07 09:05:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (141, 122, 'ONLINE', 154001, '2026-09-29 08:15:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (142, 122, 'CARD', 76184, '2026-09-29 08:15:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (143, 123, 'CASH', 214130, '2026-06-29 19:04:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (144, 124, 'CASH', 84360, '2026-09-27 19:19:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (145, 125, 'CARD', 179800, '2026-11-07 10:12:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (146, 126, 'ONLINE', 25093, '2026-11-28 04:20:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (147, 126, 'CARD', 17807, '2026-11-28 04:20:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (148, 127, 'CASH', 260800, '2026-09-20 06:02:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (149, 127, 'CARD', 144500, '2026-09-20 06:02:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (150, 128, 'CARD', 47700, '2026-12-14 07:05:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (151, 129, 'CARD', 351100, '2026-11-16 21:44:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (152, 130, 'CASH', 128500, '2026-11-04 13:47:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (153, 131, 'CARD', 356440, '2026-08-17 14:00:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (154, 132, 'CARD', 209400, '2026-10-03 10:54:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (155, 133, 'CARD', 179800, '2026-11-13 06:07:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (156, 134, 'CASH', 269700, '2026-06-26 01:34:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (157, 135, 'CASH', 29800, '2026-11-21 21:28:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (158, 136, 'CASH', 20303, '2026-06-28 17:13:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (159, 136, 'CARD', 12852, '2026-06-28 17:13:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (160, 137, 'ONLINE', 167162, '2026-11-21 01:54:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (161, 137, 'CARD', 85338, '2026-11-21 01:54:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (162, 138, 'CARD', 156200, '2026-07-27 21:20:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (163, 139, 'CARD', 124925, '2026-11-12 03:35:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (164, 140, 'CARD', 66310, '2026-10-03 19:24:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (165, 141, 'CARD', 140500, '2026-08-11 00:43:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (166, 142, 'CASH', 270200, '2026-10-31 02:44:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (167, 143, 'CASH', 98700, '2026-07-25 15:51:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (168, 144, 'CARD', 480300, '2026-11-03 11:42:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (169, 145, 'CARD', 243600, '2026-06-26 19:54:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (170, 146, 'CARD', 226100, '2026-11-26 13:29:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (171, 147, 'CASH', 49600, '2026-10-31 21:45:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (172, 148, 'CASH', 85248, '2026-08-13 00:58:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (173, 148, 'CARD', 40722, '2026-08-13 00:58:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (174, 149, 'CARD', 267500, '2026-06-22 21:07:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (175, 150, 'CASH', 31900, '2026-08-25 14:13:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (176, 151, 'CARD', 14900, '2026-10-29 18:04:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (177, 152, 'CASH', 121500, '2026-07-14 20:03:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (178, 153, 'CASH', 119859, '2026-08-31 14:11:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (179, 153, 'CARD', 61441, '2026-08-31 14:11:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (180, 154, 'CARD', 271500, '2026-08-21 15:31:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (181, 155, 'CARD', 79800, '2026-11-23 11:15:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (182, 156, 'ONLINE', 173400, '2026-10-01 08:14:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (183, 156, 'CARD', 245000, '2026-10-01 08:14:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (184, 157, 'ONLINE', 255117, '2026-09-27 20:55:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (185, 157, 'CARD', 133883, '2026-09-27 20:55:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (186, 158, 'CARD', 97600, '2026-08-08 21:42:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (187, 159, 'ONLINE', 89614, '2026-07-29 15:04:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (188, 159, 'CARD', 187786, '2026-07-29 15:04:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (189, 160, 'CARD', 306300, '2026-12-13 06:56:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (190, 161, 'CARD', 236400, '2026-09-17 20:43:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (191, 162, 'CARD', 65800, '2026-10-01 09:22:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (192, 163, 'CARD', 140790, '2026-10-18 19:48:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (193, 164, 'CARD', 185600, '2026-09-22 12:23:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (194, 165, 'CARD', 253400, '2026-11-25 15:00:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (195, 166, 'CARD', 104500, '2026-10-22 07:27:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (196, 167, 'ONLINE', 52956, '2026-07-23 10:13:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (197, 167, 'CARD', 39644, '2026-07-23 10:13:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (198, 168, 'CASH', 103700, '2026-11-03 05:37:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (199, 169, 'CASH', 9646, '2026-10-10 02:01:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (200, 169, 'CARD', 11159, '2026-10-10 02:01:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (201, 170, 'CASH', 80930, '2026-09-20 17:02:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (202, 170, 'CARD', 51870, '2026-09-20 17:02:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (203, 171, 'CARD', 131600, '2026-09-20 03:15:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (204, 172, 'CASH', 105448, '2026-08-12 14:32:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (205, 172, 'CARD', 225852, '2026-08-12 14:32:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (206, 173, 'CARD', 58710, '2026-06-29 17:06:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (207, 174, 'ONLINE', 417100, '2026-12-14 01:00:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (208, 175, 'ONLINE', 166451, '2026-09-01 10:21:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (209, 175, 'CARD', 188949, '2026-09-01 10:21:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (210, 176, 'CASH', 41700, '2026-12-05 14:54:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (211, 177, 'CARD', 19900, '2026-10-06 01:34:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (212, 178, 'ONLINE', 159700, '2026-12-11 02:42:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (213, 179, 'CARD', 345500, '2026-11-03 17:43:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (214, 180, 'CARD', 8455, '2026-08-02 10:31:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (215, 181, 'CASH', 313100, '2026-08-02 09:30:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (216, 182, 'CASH', 105500, '2026-11-14 21:56:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (217, 183, 'CARD', 502100, '2026-10-17 00:10:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (218, 184, 'CARD', 124700, '2026-06-25 06:56:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (219, 185, 'ONLINE', 24546, '2026-11-05 15:41:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (220, 185, 'CARD', 20769, '2026-11-05 15:41:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (221, 186, 'CARD', 376300, '2026-09-10 22:16:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (222, 187, 'CARD', 130500, '2026-08-22 04:46:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (223, 188, 'CASH', 58710, '2026-12-05 11:48:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (224, 189, 'CASH', 419000, '2026-08-09 17:17:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (225, 190, 'CARD', 277200, '2026-08-27 02:44:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (226, 191, 'CASH', 247100, '2026-10-14 04:06:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (227, 192, 'CARD', 354300, '2026-06-21 10:28:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (228, 193, 'CASH', 8849, '2026-08-30 14:26:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (229, 193, 'CARD', 12906, '2026-08-30 14:26:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (230, 194, 'ONLINE', 101175, '2026-08-06 22:53:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (231, 195, 'CARD', 22900, '2026-08-15 13:30:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (232, 196, 'CASH', 279900, '2026-06-26 06:49:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (233, 197, 'CARD', 419100, '2026-07-24 08:28:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (234, 198, 'CARD', 369300, '2026-12-08 21:49:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (235, 199, 'CARD', 191200, '2026-06-17 10:30:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (236, 200, 'CARD', 58700, '2026-11-27 14:18:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (237, 201, 'ONLINE', 148600, '2026-09-06 06:12:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (238, 202, 'CASH', 464000, '2026-07-08 18:45:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (239, 203, 'CARD', 132400, '2026-10-30 15:30:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (240, 204, 'CARD', 588800, '2026-06-27 03:44:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (241, 205, 'ONLINE', 276944, '2026-11-21 10:37:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (242, 205, 'CARD', 210056, '2026-11-21 10:37:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (243, 206, 'CARD', 119600, '2026-11-17 01:55:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (244, 207, 'CARD', 164700, '2026-11-03 10:09:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (245, 208, 'CASH', 41843, '2026-11-12 20:23:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (246, 208, 'CARD', 59657, '2026-11-12 20:23:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (247, 209, 'CASH', 262000, '2026-09-25 14:14:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (248, 210, 'CASH', 115600, '2026-12-11 16:01:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (249, 211, 'CASH', 207400, '2026-12-11 10:31:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (250, 212, 'ONLINE', 126500, '2026-10-01 19:49:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (251, 213, 'CASH', 444000, '2026-12-08 10:42:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (252, 214, 'CASH', 95885, '2026-09-04 18:38:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (253, 214, 'CARD', 165715, '2026-09-04 18:38:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (254, 215, 'ONLINE', 192280, '2026-07-05 15:01:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (255, 216, 'ONLINE', 51655, '2026-08-05 02:27:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (256, 216, 'CARD', 83945, '2026-08-05 02:27:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (257, 217, 'ONLINE', 143576, '2026-07-20 15:27:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (258, 217, 'CARD', 121624, '2026-07-20 15:27:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (259, 218, 'CARD', 38700, '2026-07-27 09:30:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (260, 219, 'CASH', 185400, '2026-08-05 19:39:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (261, 220, 'CASH', 53596, '2026-12-14 08:25:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (262, 220, 'CARD', 42004, '2026-12-14 08:25:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (263, 221, 'CARD', 157200, '2026-11-15 14:22:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (264, 222, 'ONLINE', 321200, '2026-09-19 19:04:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (265, 223, 'CARD', 316100, '2026-11-28 10:57:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (266, 224, 'CASH', 66500, '2026-08-22 12:16:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (267, 225, 'CARD', 119700, '2026-10-30 19:10:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (268, 226, 'ONLINE', 226300, '2026-11-03 04:40:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (269, 227, 'CARD', 210330, '2026-10-07 23:51:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (270, 228, 'ONLINE', 20115, '2026-11-24 00:24:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (271, 228, 'CARD', 40585, '2026-11-24 00:24:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (272, 229, 'CARD', 232400, '2026-06-27 15:51:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (273, 230, 'CASH', 250100, '2026-10-23 12:58:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (274, 231, 'CASH', 111600, '2026-12-14 01:28:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (275, 232, 'CASH', 146179, '2026-10-05 01:28:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (276, 232, 'CARD', 212121, '2026-10-05 01:28:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (277, 233, 'ONLINE', 47194, '2026-11-18 17:54:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (278, 233, 'CARD', 24606, '2026-11-18 17:54:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (279, 234, 'CARD', 453245, '2026-09-08 14:26:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (280, 235, 'CASH', 27525, '2026-10-29 13:32:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (281, 235, 'CARD', 24375, '2026-10-29 13:32:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (282, 236, 'ONLINE', 91794, '2026-09-05 02:42:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (283, 236, 'CARD', 158306, '2026-09-05 02:42:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (284, 237, 'CARD', 39900, '2026-08-01 21:09:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (285, 238, 'ONLINE', 77139, '2026-08-22 12:00:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (286, 238, 'CARD', 53361, '2026-08-22 12:00:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (287, 239, 'ONLINE', 36612, '2026-09-01 08:44:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (288, 239, 'CARD', 43188, '2026-09-01 08:44:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (289, 240, 'CASH', 102125, '2026-08-11 05:49:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (290, 241, 'CARD', 323200, '2026-12-12 20:29:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (291, 242, 'CARD', 52900, '2026-09-29 10:50:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (292, 243, 'ONLINE', 94026, '2026-12-13 14:48:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (293, 243, 'CARD', 115174, '2026-12-13 14:48:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (294, 244, 'CARD', 152400, '2026-10-20 13:31:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (295, 245, 'CARD', 87800, '2026-11-10 14:30:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (296, 246, 'CASH', 14155, '2026-11-26 08:00:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (297, 247, 'CASH', 141170, '2026-11-19 03:31:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (298, 248, 'CARD', 74700, '2026-09-27 02:28:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (299, 249, 'CASH', 35359, '2026-11-17 07:31:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (300, 249, 'CARD', 24441, '2026-11-17 07:31:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (301, 250, 'CASH', 76668, '2026-08-15 13:54:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (302, 250, 'CARD', 61932, '2026-08-15 13:54:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (303, 251, 'CARD', 221400, '2026-11-05 02:57:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (304, 252, 'CASH', 159800, '2026-08-10 00:10:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (305, 253, 'CASH', 158014, '2026-12-04 00:43:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (306, 253, 'CARD', 113186, '2026-12-04 00:43:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (307, 254, 'CARD', 156275, '2026-09-22 14:08:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (308, 255, 'CARD', 385100, '2026-11-09 23:40:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (309, 256, 'CASH', 132120, '2026-11-24 09:20:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (310, 256, 'CARD', 63580, '2026-11-24 09:20:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (311, 257, 'CASH', 316160, '2026-11-27 07:35:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (312, 258, 'CARD', 57900, '2026-12-14 01:32:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (313, 259, 'ONLINE', 12446, '2026-08-05 06:40:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (314, 259, 'CARD', 12064, '2026-08-05 06:40:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (315, 260, 'CASH', 168600, '2026-12-06 00:46:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (316, 261, 'CASH', 115626, '2026-10-17 21:37:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (317, 261, 'CARD', 60599, '2026-10-17 21:37:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (318, 262, 'CASH', 96425, '2026-12-14 01:05:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (319, 263, 'CASH', 209200, '2026-11-14 12:47:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (320, 264, 'CARD', 49800, '2026-09-15 22:24:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (321, 265, 'ONLINE', 142300, '2026-12-07 13:09:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (322, 266, 'CARD', 214400, '2026-09-22 14:46:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (323, 267, 'CARD', 244800, '2026-11-02 04:52:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (324, 268, 'CASH', 118275, '2026-09-18 10:01:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (325, 269, 'CASH', 70186, '2026-12-09 10:07:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (326, 269, 'CARD', 70114, '2026-12-09 10:07:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (327, 270, 'CARD', 436200, '2026-10-13 07:55:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (328, 271, 'CASH', 206530, '2026-12-07 19:37:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (329, 272, 'ONLINE', 130815, '2026-07-19 22:07:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (330, 273, 'CARD', 302100, '2026-11-30 02:15:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (331, 274, 'CASH', 311500, '2026-12-02 12:01:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (332, 275, 'CASH', 321000, '2026-10-22 07:14:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (333, 276, 'CARD', 43800, '2026-09-30 19:09:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (334, 277, 'CASH', 123800, '2026-08-07 08:54:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (335, 278, 'CASH', 198172, '2026-07-15 05:35:38', 'POS-1');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (336, 278, 'CARD', 182828, '2026-07-15 05:35:38', 'POS-2');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (337, 279, 'CARD', 210600, '2026-12-12 02:50:38', 'TEK');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (338, 280, 'CARD', 44900, '2026-12-14 05:39:53', 'ONLINE-ODEME');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (339, 281, 'CASH', 31900, '2026-12-14 05:39:53', 'KASA-KS-1000');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (340, 282, 'CARD', 44900, '2026-12-14 05:43:34', 'ONLINE-ODEME');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (341, 283, 'CASH', 129300, '2026-12-14 05:43:35', 'KASA-KS-1000');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (342, 284, 'CARD', 44900, '2026-12-14 19:21:55', 'ONLINE-ODEME');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (343, 285, 'CASH', 129300, '2026-12-14 19:22:11', 'KASA-KS-1000');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (344, 286, 'CARD', 44900, '2026-12-14 19:22:16', 'ONLINE-ODEME');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (345, 287, 'CASH', 14900, '2026-12-14 19:22:16', 'KASA-KS-1000');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (346, 288, 'CARD', 24500, '2026-12-15 12:05:40', 'ONLINE-ODEME');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (347, 289, 'CASH', 129300, '2026-12-15 12:05:40', 'KASA-KS-1000');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (348, 290, 'CARD', 24500, '2026-12-15 12:05:42', 'ONLINE-ODEME');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (349, 291, 'CASH', 31900, '2026-12-15 12:05:42', 'KASA-KS-1000');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (350, 292, 'CARD', 24500, '2026-12-15 20:38:29', 'ONLINE-ODEME');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (351, 293, 'CASH', 129300, '2026-12-15 20:38:43', 'KASA-KS-1000');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (352, 294, 'CARD', 24500, '2026-12-15 20:38:46', 'ONLINE-ODEME');
INSERT INTO "payments" ("id", "sale_id", "method", "amount_kurus", "paid_at", "reference") VALUES (353, 295, 'CASH', 61900, '2026-12-15 20:38:46', 'KASA-KS-1000');

-- Trigger'ları geri yükle (uygulama çalışırken stok düşürecek)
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


-- AUTOINCREMENT sayaçlarını senkronize et
UPDATE sqlite_sequence SET seq = 29 WHERE name = 'users';
UPDATE sqlite_sequence SET seq = 5 WHERE name = 'cashiers';
UPDATE sqlite_sequence SET seq = 25 WHERE name = 'pets';
UPDATE sqlite_sequence SET seq = 87 WHERE name = 'appointments';
UPDATE sqlite_sequence SET seq = 62 WHERE name = 'prescriptions';
UPDATE sqlite_sequence SET seq = 336 WHERE name = 'orders';
UPDATE sqlite_sequence SET seq = 979 WHERE name = 'order_items';
UPDATE sqlite_sequence SET seq = 295 WHERE name = 'sales';
UPDATE sqlite_sequence SET seq = 353 WHERE name = 'payments';



-- =============================================================================
--  BÖLÜM 7  SELECT VE ANALİZ SORGULARI (73 adet)
-- =============================================================================
-- Her sorgu: numara, ad, amaç, kullanılan SQL tekniği ve sorgunun kendisi.
-- Ödev 6. bölümdeki tekniklerin tamamı karşılanır
-- (denetim: python Scripts/verify_sql.py).



-- -----------------------------------------------------------------------------
--  WHERE
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 1 : Aktif ürünlerin listesi
--  Amaç    : Satışta olan ürünleri kategorisi ve fiyatıyla listeler.
--  Teknik  : WHERE, INNER JOIN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 1 · Aktif ürünlerin listesi
-- ==========================================================================
-- Amaç    : Satışta olan ürünleri kategorisi ve fiyatıyla listeler.
-- Teknik  : WHERE, INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT p.sku, p.name, c.name AS kategori, p.price_kurus / 100 AS fiyat_tl,
       p.requires_prescription AS receteli
-- ↓ ana tablo
FROM products p
-- ↓ ilişkili tabloyu bağla
JOIN categories c ON c.id = p.category_id
-- ↓ filtre koşulu
WHERE p.is_active = 1
-- ↓ sıralama
ORDER BY p.name
-- ↓ satır sınırı
LIMIT 25;


-- -----------------------------------------------------------------------------
--  SORGU 2 : Kritik stoktaki ilaçlar
--  Amaç    : Stoğu kritik seviyenin altına düşmüş reçeteli ilaç ve aşıları bulur.
--  Teknik  : WHERE, INNER JOIN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 2 · Kritik stoktaki ilaçlar
-- ==========================================================================
-- Amaç    : Stoğu kritik seviyenin altına düşmüş reçeteli ilaç ve aşıları bulur.
-- Teknik  : WHERE, INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT p.name AS urun, b.name AS sube, i.quantity AS stok, i.reorder_level AS kritik
-- ↓ ana tablo
FROM inventory i
-- ↓ ilişkili tabloyu bağla
JOIN products p ON p.id = i.product_id
-- ↓ ilişkili tabloyu bağla
JOIN branches b ON b.id = i.branch_id
-- ↓ filtre koşulu
WHERE p.requires_prescription = 1
  AND i.quantity <= i.reorder_level
-- ↓ sıralama
ORDER BY i.quantity ASC;


-- -----------------------------------------------------------------------------
--  SORGU 3 : Bugün oluşturulan siparişler
--  Amaç    : Bugün girilen siparişleri müşteri ve durum bilgisiyle listeler.
--  Teknik  : WHERE, INNER JOIN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 3 · Bugün oluşturulan siparişler
-- ==========================================================================
-- Amaç    : Bugün girilen siparişleri müşteri ve durum bilgisiyle listeler.
-- Teknik  : WHERE, INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT o.order_no, o.order_date, u.full_name AS musteri,
       o.channel AS kanal, o.status AS durum
-- ↓ ana tablo
FROM orders o
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = o.customer_id
-- ↓ filtre koşulu
WHERE date(o.order_date) = date('now')
-- ↓ sıralama
ORDER BY o.order_date DESC;


-- -----------------------------------------------------------------------------
--  SORGU 4 : İptal edilen siparişler
--  Amaç    : İptal durumundaki siparişleri ve müşterilerini gösterir.
--  Teknik  : WHERE, INNER JOIN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 4 · İptal edilen siparişler
-- ==========================================================================
-- Amaç    : İptal durumundaki siparişleri ve müşterilerini gösterir.
-- Teknik  : WHERE, INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT o.order_no, o.order_date, u.full_name AS musteri,
       b.name AS sube, o.notes
-- ↓ ana tablo
FROM orders o
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = o.customer_id
-- ↓ ilişkili tabloyu bağla
JOIN branches b ON b.id = o.branch_id
-- ↓ filtre koşulu
WHERE o.status = 'CANCELLED'
-- ↓ sıralama
ORDER BY o.order_date DESC
-- ↓ satır sınırı
LIMIT 50;


-- -----------------------------------------------------------------------------
--  SORGU 5 : Kâr marjı %30 üzerindeki ürünler
--  Amaç    : Satış fiyatına göre kâr marjı yüksek ürünleri bulur (fiyatlandırma kontrolü).
--  Teknik  : WHERE, aritmetik ifade
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 5 · Kâr marjı %30 üzerindeki ürünler
-- ==========================================================================
-- Amaç    : Satış fiyatına göre kâr marjı yüksek ürünleri bulur (fiyatlandırma kontrolü).
-- Teknik  : WHERE, aritmetik ifade
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT p.sku, p.name, p.price_kurus / 100 AS fiyat,
       p.cost_kurus / 100 AS maliyet,
       ROUND(100.0 * (p.price_kurus - p.cost_kurus) / p.price_kurus, 1) AS marj_yuzde
-- ↓ ana tablo
FROM products p
-- ↓ filtre koşulu
WHERE p.price_kurus > 0
  AND 100.0 * (p.price_kurus - p.cost_kurus) / p.price_kurus >= 30
-- ↓ sıralama
ORDER BY marj_yuzde DESC;


-- -----------------------------------------------------------------------------
--  ORDER BY
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 6 : En pahalı 10 ürün
--  Amaç    : Katalogdaki en yüksek fiyatlı ürünleri sıralar.
--  Teknik  : ORDER BY, INNER JOIN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 6 · En pahalı 10 ürün
-- ==========================================================================
-- Amaç    : Katalogdaki en yüksek fiyatlı ürünleri sıralar.
-- Teknik  : ORDER BY, INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT p.name, c.name AS kategori, p.price_kurus / 100 AS fiyat_tl
-- ↓ ana tablo
FROM products p
-- ↓ ilişkili tabloyu bağla
JOIN categories c ON c.id = p.category_id
-- ↓ sıralama
ORDER BY p.price_kurus DESC
-- ↓ satır sınırı
LIMIT 10;


-- -----------------------------------------------------------------------------
--  SORGU 7 : En uzun süredir kayıtlı müşteriler
--  Amaç    : Kayıt tarihine göre en eski müşterileri listeler.
--  Teknik  : ORDER BY
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 7 · En uzun süredir kayıtlı müşteriler
-- ==========================================================================
-- Amaç    : Kayıt tarihine göre en eski müşterileri listeler.
-- Teknik  : ORDER BY
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT full_name, email, city, date(created_at) AS kayit_tarihi
-- ↓ ana tablo
FROM users u
-- ↓ ilişkili tabloyu bağla
JOIN user_roles ur ON ur.user_id = u.id
-- ↓ ilişkili tabloyu bağla
JOIN roles r ON r.id = ur.role_id
-- ↓ filtre koşulu
WHERE r.code = 'customer'
-- ↓ sıralama
ORDER BY u.created_at ASC
-- ↓ satır sınırı
LIMIT 10;


-- -----------------------------------------------------------------------------
--  SORGU 8 : Şubelerin açılış sırası
--  Amaç    : Şubeleri açılış tarihine göre sıralar.
--  Teknik  : ORDER BY
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 8 · Şubelerin açılış sırası
-- ==========================================================================
-- Amaç    : Şubeleri açılış tarihine göre sıralar.
-- Teknik  : ORDER BY
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT code, name, city, district, opened_at
-- ↓ ana tablo
FROM branches
-- ↓ sıralama
ORDER BY opened_at ASC;


-- -----------------------------------------------------------------------------
--  DISTINCT
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 9 : Farklı şehirlerdeki müşteriler
--  Amaç    : Müşterilerin kayıtlı olduğu şehirleri tekrarsız listeler.
--  Teknik  : DISTINCT
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 9 · Farklı şehirlerdeki müşteriler
-- ==========================================================================
-- Amaç    : Müşterilerin kayıtlı olduğu şehirleri tekrarsız listeler.
-- Teknik  : DISTINCT
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT DISTINCT city
-- ↓ ana tablo
FROM users u
-- ↓ ilişkili tabloyu bağla
JOIN user_roles ur ON ur.user_id = u.id
-- ↓ ilişkili tabloyu bağla
JOIN roles r ON r.id = ur.role_id
-- ↓ filtre koşulu
WHERE r.code = 'customer' AND city IS NOT NULL
-- ↓ sıralama
ORDER BY city;


-- -----------------------------------------------------------------------------
--  SORGU 10 : Sipariş veren farklı müşteri sayısı
--  Amaç    : Sipariş geçmişi olan benzersiz müşterileri sayar.
--  Teknik  : DISTINCT, COUNT
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 10 · Sipariş veren farklı müşteri sayısı
-- ==========================================================================
-- Amaç    : Sipariş geçmişi olan benzersiz müşterileri sayar.
-- Teknik  : DISTINCT, COUNT
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT COUNT(DISTINCT customer_id) AS farkli_musteri,
       COUNT(*) AS toplam_siparis
-- ↓ ana tablo
FROM orders;


-- -----------------------------------------------------------------------------
--  SORGU 11 : Her ürünün satıldığı farklı şube sayısı
--  Amaç    : Ürünlerin kaç ayrı şubede satıldığını gösterir (dağıtım analizi).
--  Teknik  : DISTINCT, COUNT, INNER JOIN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 11 · Her ürünün satıldığı farklı şube sayısı
-- ==========================================================================
-- Amaç    : Ürünlerin kaç ayrı şubede satıldığını gösterir (dağıtım analizi).
-- Teknik  : DISTINCT, COUNT, INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT p.name AS urun, COUNT(DISTINCT o.branch_id) AS sube_sayisi
-- ↓ ana tablo
FROM order_items oi
-- ↓ ilişkili tabloyu bağla
JOIN orders o ON o.id = oi.order_id
-- ↓ ilişkili tabloyu bağla
JOIN products p ON p.id = oi.product_id
-- ↓ gruplama
GROUP BY p.id
-- ↓ sıralama
ORDER BY sube_sayisi DESC, urun
-- ↓ satır sınırı
LIMIT 20;


-- -----------------------------------------------------------------------------
--  LIKE / BETWEEN / IN
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 12 : Adında 'Royal' geçen ürünler
--  Amaç    : Marka bazlı arama örneği (LIKE).
--  Teknik  : LIKE
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 12 · Adında 'Royal' geçen ürünler
-- ==========================================================================
-- Amaç    : Marka bazlı arama örneği (LIKE).
-- Teknik  : LIKE
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT sku, name, price_kurus / 100 AS fiyat
-- ↓ ana tablo
FROM products
-- ↓ filtre koşulu
WHERE name LIKE '%Royal%'
-- ↓ sıralama
ORDER BY name;


-- -----------------------------------------------------------------------------
--  SORGU 13 : Aşı ve parazit kategorilerindeki ürünler
--  Amaç    : IN ile çoklu kategori filtresi.
--  Teknik  : IN, INNER JOIN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 13 · Aşı ve parazit kategorilerindeki ürünler
-- ==========================================================================
-- Amaç    : IN ile çoklu kategori filtresi.
-- Teknik  : IN, INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT p.name, c.name AS kategori, p.price_kurus / 100 AS fiyat
-- ↓ ana tablo
FROM products p
-- ↓ ilişkili tabloyu bağla
JOIN categories c ON c.id = p.category_id
-- ↓ filtre koşulu
WHERE c.id IN (7, 8)
-- ↓ sıralama
ORDER BY c.name, p.name;


-- -----------------------------------------------------------------------------
--  SORGU 14 : 250–600 TL arası ürünler
--  Amaç    : Fiyat aralığı filtresi (BETWEEN, kuruş cinsinden).
--  Teknik  : BETWEEN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 14 · 250–600 TL arası ürünler
-- ==========================================================================
-- Amaç    : Fiyat aralığı filtresi (BETWEEN, kuruş cinsinden).
-- Teknik  : BETWEEN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT name, price_kurus / 100 AS fiyat
-- ↓ ana tablo
FROM products
-- ↓ filtre koşulu
WHERE price_kurus BETWEEN 25000 AND 60000
-- ↓ sıralama
ORDER BY price_kurus;


-- -----------------------------------------------------------------------------
--  SORGU 15 : Telefonu 0216 ile başlayan şubeler
--  Amaç    : LIKE ile başlangıç eşleşmesi.
--  Teknik  : LIKE
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 15 · Telefonu 0216 ile başlayan şubeler
-- ==========================================================================
-- Amaç    : LIKE ile başlangıç eşleşmesi.
-- Teknik  : LIKE
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT code, name, phone
-- ↓ ana tablo
FROM branches
-- ↓ filtre koşulu
WHERE phone LIKE '0216%';


-- -----------------------------------------------------------------------------
--  SORGU 16 : Belirli tarih aralığındaki siparişler
--  Amaç    : Son 30 günün siparişleri (BETWEEN ile tarih aralığı).
--  Teknik  : BETWEEN, INNER JOIN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 16 · Belirli tarih aralığındaki siparişler
-- ==========================================================================
-- Amaç    : Son 30 günün siparişleri (BETWEEN ile tarih aralığı).
-- Teknik  : BETWEEN, INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT o.order_no, date(o.order_date) AS tarih, u.full_name AS musteri
-- ↓ ana tablo
FROM orders o
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = o.customer_id
-- ↓ filtre koşulu
WHERE date(o.order_date) BETWEEN date('now', '-30 days') AND date('now')
-- ↓ sıralama
ORDER BY o.order_date DESC
-- ↓ satır sınırı
LIMIT 40;


-- -----------------------------------------------------------------------------
--  INNER JOIN
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 17 : Sipariş kalemleri ve ürün bilgisi
--  Amaç    : Sipariş kalemlerini ürün adıyla birleştirir.
--  Teknik  : INNER JOIN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 17 · Sipariş kalemleri ve ürün bilgisi
-- ==========================================================================
-- Amaç    : Sipariş kalemlerini ürün adıyla birleştirir.
-- Teknik  : INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT o.order_no, p.name AS urun, oi.quantity AS adet,
       oi.unit_price_kurus / 100 AS birim_fiyat
-- ↓ ana tablo
FROM order_items oi
-- ↓ ilişkili tabloyu bağla
JOIN orders o ON o.id = oi.order_id
-- ↓ ilişkili tabloyu bağla
JOIN products p ON p.id = oi.product_id
-- ↓ sıralama
ORDER BY o.order_date DESC
-- ↓ satır sınırı
LIMIT 30;


-- -----------------------------------------------------------------------------
--  SORGU 18 : Kasiyer ve şube eşleşmesi
--  Amaç    : Kasiyerleri bağlı oldukları şube ile listeler.
--  Teknik  : INNER JOIN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 18 · Kasiyer ve şube eşleşmesi
-- ==========================================================================
-- Amaç    : Kasiyerleri bağlı oldukları şube ile listeler.
-- Teknik  : INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT c.employee_no, u.full_name AS kasiyer, b.name AS sube, c.hired_at
-- ↓ ana tablo
FROM cashiers c
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = c.user_id
-- ↓ ilişkili tabloyu bağla
JOIN branches b ON b.id = c.branch_id
-- ↓ sıralama
ORDER BY b.name, u.full_name;


-- -----------------------------------------------------------------------------
--  SORGU 19 : Hayvan ve sahip bilgisi
--  Amaç    : Kayıtlı hayvanları sahipleriyle eşleştirir.
--  Teknik  : INNER JOIN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 19 · Hayvan ve sahip bilgisi
-- ==========================================================================
-- Amaç    : Kayıtlı hayvanları sahipleriyle eşleştirir.
-- Teknik  : INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT pet.name AS hayvan, pet.species AS tur, pet.breed AS irk,
       u.full_name AS sahip, pet.weight_kg AS kilo
-- ↓ ana tablo
FROM pets pet
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = pet.owner_id
-- ↓ sıralama
ORDER BY u.full_name, pet.name;


-- -----------------------------------------------------------------------------
--  SORGU 20 : Ödeme ve satış eşleşmesi
--  Amaç    : Ödemeleri ilgili fatura numarasıyla listeler.
--  Teknik  : INNER JOIN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 20 · Ödeme ve satış eşleşmesi
-- ==========================================================================
-- Amaç    : Ödemeleri ilgili fatura numarasıyla listeler.
-- Teknik  : INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT s.invoice_no, pm.method AS yontem,
       pm.amount_kurus / 100 AS tutar, date(pm.paid_at) AS tarih
-- ↓ ana tablo
FROM payments pm
-- ↓ ilişkili tabloyu bağla
JOIN sales s ON s.id = pm.sale_id
-- ↓ sıralama
ORDER BY pm.paid_at DESC
-- ↓ satır sınırı
LIMIT 30;


-- -----------------------------------------------------------------------------
--  SORGU 21 : Reçete kalemleri ve ilaçlar
--  Amaç    : Reçetelere yazılan ilaçları muayene bilgisiyle gösterir.
--  Teknik  : INNER JOIN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 21 · Reçete kalemleri ve ilaçlar
-- ==========================================================================
-- Amaç    : Reçetelere yazılan ilaçları muayene bilgisiyle gösterir.
-- Teknik  : INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT pr.id AS recete_no, p.name AS ilac, pi.dose AS doz,
       pi.quantity AS adet, date(pr.issued_at) AS tarih
-- ↓ ana tablo
FROM prescription_items pi
-- ↓ ilişkili tabloyu bağla
JOIN prescriptions pr ON pr.id = pi.prescription_id
-- ↓ ilişkili tabloyu bağla
JOIN products p ON p.id = pi.product_id
-- ↓ sıralama
ORDER BY pr.issued_at DESC
-- ↓ satır sınırı
LIMIT 30;


-- -----------------------------------------------------------------------------
--  LEFT JOIN
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 22 : Hiç sipariş vermeyen müşteriler
--  Amaç    : Kayıtlı olup hiç sipariş vermemiş müşterileri bulur (pazarlama hedefi).
--  Teknik  : LEFT JOIN, WHERE NULL
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 22 · Hiç sipariş vermeyen müşteriler
-- ==========================================================================
-- Amaç    : Kayıtlı olup hiç sipariş vermemiş müşterileri bulur (pazarlama hedefi).
-- Teknik  : LEFT JOIN, WHERE NULL
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT u.full_name AS musteri, u.email, u.city, date(u.created_at) AS kayit
-- ↓ ana tablo
FROM users u
-- ↓ ilişkili tabloyu bağla
JOIN user_roles ur ON ur.user_id = u.id
-- ↓ ilişkili tabloyu bağla
JOIN roles r ON r.id = ur.role_id
-- ↓ ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)
LEFT JOIN orders o ON o.customer_id = u.id
-- ↓ filtre koşulu
WHERE r.code = 'customer' AND o.id IS NULL
-- ↓ sıralama
ORDER BY u.full_name;


-- -----------------------------------------------------------------------------
--  SORGU 23 : Hiç satılmayan ürünler
--  Amaç    : Katalogda olup hiç sipariş almamış ürünler.
--  Teknik  : LEFT JOIN, WHERE NULL
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 23 · Hiç satılmayan ürünler
-- ==========================================================================
-- Amaç    : Katalogda olup hiç sipariş almamış ürünler.
-- Teknik  : LEFT JOIN, WHERE NULL
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT p.sku, p.name, c.name AS kategori, p.price_kurus / 100 AS fiyat
-- ↓ ana tablo
FROM products p
-- ↓ ilişkili tabloyu bağla
JOIN categories c ON c.id = p.category_id
-- ↓ ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)
LEFT JOIN order_items oi ON oi.product_id = p.id
-- ↓ filtre koşulu
WHERE oi.id IS NULL
-- ↓ sıralama
ORDER BY p.name;


-- -----------------------------------------------------------------------------
--  SORGU 24 : Muayenesi olmayan hayvanlar
--  Amaç    : Kayıtlı olup hiç muayeneye gelmemiş hayvanlar.
--  Teknik  : LEFT JOIN, WHERE NULL
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 24 · Muayenesi olmayan hayvanlar
-- ==========================================================================
-- Amaç    : Kayıtlı olup hiç muayeneye gelmemiş hayvanlar.
-- Teknik  : LEFT JOIN, WHERE NULL
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT pet.name AS hayvan, pet.species AS tur, u.full_name AS sahip
-- ↓ ana tablo
FROM pets pet
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = pet.owner_id
-- ↓ ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)
LEFT JOIN appointments a ON a.pet_id = pet.id
-- ↓ filtre koşulu
WHERE a.id IS NULL
-- ↓ sıralama
ORDER BY sahip, hayvan;


-- -----------------------------------------------------------------------------
--  3+ TABLO JOIN
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 25 : Sipariş–ürün–kategori–şube zinciri
--  Amaç    : Dört tabloyu birleştirerek sipariş bazlı kategori cirosu üretir.
--  Teknik  : INNER JOIN (4 tablo), GROUP BY, SUM
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 25 · Sipariş–ürün–kategori–şube zinciri
-- ==========================================================================
-- Amaç    : Dört tabloyu birleştirerek sipariş bazlı kategori cirosu üretir.
-- Teknik  : INNER JOIN (4 tablo), GROUP BY, SUM
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT b.name AS sube, c.name AS kategori,
       COUNT(DISTINCT o.id) AS siparis,
       SUM(oi.quantity * oi.unit_price_kurus) / 100 AS ciro_tl
-- ↓ ana tablo
FROM orders o
-- ↓ ilişkili tabloyu bağla
JOIN order_items oi ON oi.order_id = o.id
-- ↓ ilişkili tabloyu bağla
JOIN products p ON p.id = oi.product_id
-- ↓ ilişkili tabloyu bağla
JOIN categories c ON c.id = p.category_id
-- ↓ ilişkili tabloyu bağla
JOIN branches b ON b.id = o.branch_id
-- ↓ filtre koşulu
WHERE o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
-- ↓ gruplama
GROUP BY b.id, c.id
-- ↓ sıralama
ORDER BY ciro_tl DESC
-- ↓ satır sınırı
LIMIT 25;


-- -----------------------------------------------------------------------------
--  SORGU 26 : Kasiyer–şube–satış üçlüsü
--  Amaç    : Kasiyerin hangi şubede ne kadar sattığını üç tablodan üretir.
--  Teknik  : INNER JOIN (4 tablo), GROUP BY, SUM
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 26 · Kasiyer–şube–satış üçlüsü
-- ==========================================================================
-- Amaç    : Kasiyerin hangi şubede ne kadar sattığını üç tablodan üretir.
-- Teknik  : INNER JOIN (4 tablo), GROUP BY, SUM
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT u.full_name AS kasiyer, b.name AS sube,
       COUNT(s.id) AS satis_adedi,
       SUM(s.total_kurus) / 100 AS ciro_tl
-- ↓ ana tablo
FROM cashiers c
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = c.user_id
-- ↓ ilişkili tabloyu bağla
JOIN branches b ON b.id = c.branch_id
-- ↓ ilişkili tabloyu bağla
JOIN orders o ON o.cashier_id = c.id
-- ↓ ilişkili tabloyu bağla
JOIN sales s ON s.order_id = o.id
-- ↓ gruplama
GROUP BY c.id
-- ↓ sıralama
ORDER BY ciro_tl DESC;


-- -----------------------------------------------------------------------------
--  SORGU 27 : Hayvan–muayene–reçete–ilaç zinciri
--  Amaç    : Bir hayvanın muayene ve reçete geçmişini ilaç adlarıyla çıkarır.
--  Teknik  : INNER JOIN (4 tablo)
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 27 · Hayvan–muayene–reçete–ilaç zinciri
-- ==========================================================================
-- Amaç    : Bir hayvanın muayene ve reçete geçmişini ilaç adlarıyla çıkarır.
-- Teknik  : INNER JOIN (4 tablo)
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT pet.name AS hayvan, u.full_name AS sahip,
       date(a.scheduled_at) AS muayene_tarihi,
       p.name AS recete_ilaci, pi.dose AS doz
-- ↓ ana tablo
FROM pets pet
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = pet.owner_id
-- ↓ ilişkili tabloyu bağla
JOIN appointments a ON a.pet_id = pet.id
-- ↓ ilişkili tabloyu bağla
JOIN prescriptions pr ON pr.appointment_id = a.id
-- ↓ ilişkili tabloyu bağla
JOIN prescription_items pi ON pi.prescription_id = pr.id
-- ↓ ilişkili tabloyu bağla
JOIN products p ON p.id = pi.product_id
-- ↓ sıralama
ORDER BY a.scheduled_at DESC
-- ↓ satır sınırı
LIMIT 30;


-- -----------------------------------------------------------------------------
--  GROUP BY
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 28 : Kategori bazında ürün sayısı ve ortalama fiyat
--  Amaç    : Kategori başına ürün sayısı, ortalama fiyat ve fiyat aralığı.
--  Teknik  : GROUP BY, COUNT, AVG, MIN, MAX
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 28 · Kategori bazında ürün sayısı ve ortalama fiyat
-- ==========================================================================
-- Amaç    : Kategori başına ürün sayısı, ortalama fiyat ve fiyat aralığı.
-- Teknik  : GROUP BY, COUNT, AVG, MIN, MAX
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT c.name AS kategori,
       COUNT(*) AS urun_sayisi,
       ROUND(AVG(p.price_kurus) / 100.0, 2) AS ort_fiyat,
       MIN(p.price_kurus) / 100 AS en_dusuk,
       MAX(p.price_kurus) / 100 AS en_yuksek
-- ↓ ana tablo
FROM products p
-- ↓ ilişkili tabloyu bağla
JOIN categories c ON c.id = p.category_id
-- ↓ gruplama
GROUP BY c.id
-- ↓ sıralama
ORDER BY urun_sayisi DESC;


-- -----------------------------------------------------------------------------
--  SORGU 29 : Müşteri bazında toplam harcama
--  Amaç    : Her müşterinin sipariş sayısı ve toplam harcaması.
--  Teknik  : GROUP BY, COUNT, SUM
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 29 · Müşteri bazında toplam harcama
-- ==========================================================================
-- Amaç    : Her müşterinin sipariş sayısı ve toplam harcaması.
-- Teknik  : GROUP BY, COUNT, SUM
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT u.full_name AS musteri,
       COUNT(DISTINCT o.id) AS siparis,
       SUM(oi.quantity * oi.unit_price_kurus) / 100 AS harcama_tl
-- ↓ ana tablo
FROM orders o
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = o.customer_id
-- ↓ ilişkili tabloyu bağla
JOIN order_items oi ON oi.order_id = o.id
-- ↓ filtre koşulu
WHERE o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
-- ↓ gruplama
GROUP BY u.id
-- ↓ sıralama
ORDER BY harcama_tl DESC
-- ↓ satır sınırı
LIMIT 15;


-- -----------------------------------------------------------------------------
--  SORGU 30 : Aylık satış trendi
--  Amaç    : Ay bazında satış adedi ve ciro.
--  Teknik  : GROUP BY, COUNT, SUM
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 30 · Aylık satış trendi
-- ==========================================================================
-- Amaç    : Ay bazında satış adedi ve ciro.
-- Teknik  : GROUP BY, COUNT, SUM
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT strftime('%Y-%m', s.sale_date) AS ay,
       COUNT(*) AS satis,
       SUM(s.total_kurus) / 100 AS ciro_tl
-- ↓ ana tablo
FROM sales s
-- ↓ gruplama
GROUP BY ay
-- ↓ sıralama
ORDER BY ay DESC;


-- -----------------------------------------------------------------------------
--  SORGU 31 : Şube bazında ortalama sepet
--  Amaç    : Şubelerin ortalama sepet tutarını karşılaştırır.
--  Teknik  : GROUP BY, AVG
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 31 · Şube bazında ortalama sepet
-- ==========================================================================
-- Amaç    : Şubelerin ortalama sepet tutarını karşılaştırır.
-- Teknik  : GROUP BY, AVG
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT b.name AS sube,
       COUNT(s.id) AS satis,
       ROUND(AVG(s.total_kurus) / 100.0, 2) AS ort_sepet_tl
-- ↓ ana tablo
FROM sales s
-- ↓ ilişkili tabloyu bağla
JOIN orders o ON o.id = s.order_id
-- ↓ ilişkili tabloyu bağla
JOIN branches b ON b.id = o.branch_id
-- ↓ gruplama
GROUP BY b.id
-- ↓ sıralama
ORDER BY ort_sepet_tl DESC;


-- -----------------------------------------------------------------------------
--  SORGU 32 : Ödeme yöntemi dağılımı
--  Amaç    : Ödemelerin yöntem bazında adet ve tutarı.
--  Teknik  : GROUP BY, COUNT, SUM
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 32 · Ödeme yöntemi dağılımı
-- ==========================================================================
-- Amaç    : Ödemelerin yöntem bazında adet ve tutarı.
-- Teknik  : GROUP BY, COUNT, SUM
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT pm.method AS yontem, COUNT(*) AS islem,
       SUM(pm.amount_kurus) / 100 AS toplam_tl
-- ↓ ana tablo
FROM payments pm
-- ↓ gruplama
GROUP BY pm.method
-- ↓ sıralama
ORDER BY toplam_tl DESC;


-- -----------------------------------------------------------------------------
--  HAVING
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 33 : 10'dan fazla sipariş alan müşteriler
--  Amaç    : HAVING ile gruplama sonucunu filtreler.
--  Teknik  : GROUP BY, HAVING, COUNT
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 33 · 10'dan fazla sipariş alan müşteriler
-- ==========================================================================
-- Amaç    : HAVING ile gruplama sonucunu filtreler.
-- Teknik  : GROUP BY, HAVING, COUNT
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT u.full_name AS musteri, COUNT(*) AS siparis_sayisi
-- ↓ ana tablo
FROM orders o
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = o.customer_id
-- ↓ gruplama
GROUP BY u.id
-- ↓ grup filtresi
HAVING COUNT(*) > 10
-- ↓ sıralama
ORDER BY siparis_sayisi DESC;


-- -----------------------------------------------------------------------------
--  SORGU 34 : Ortalama üstü ciro yapan kategoriler
--  Amaç    : Kategori cirosu genel ortalamanın üzerinde olanları bulur.
--  Teknik  : GROUP BY, HAVING, AVG
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 34 · Ortalama üstü ciro yapan kategoriler
-- ==========================================================================
-- Amaç    : Kategori cirosu genel ortalamanın üzerinde olanları bulur.
-- Teknik  : GROUP BY, HAVING, AVG
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT c.name AS kategori, SUM(oi.quantity * oi.unit_price_kurus) / 100 AS ciro_tl
-- ↓ ana tablo
FROM order_items oi
-- ↓ ilişkili tabloyu bağla
JOIN products p ON p.id = oi.product_id
-- ↓ ilişkili tabloyu bağla
JOIN categories c ON c.id = p.category_id
-- ↓ gruplama
GROUP BY c.id
-- ↓ grup filtresi
HAVING SUM(oi.quantity * oi.unit_price_kurus) >
       (SELECT AVG(kategori_ciro) FROM (
            SELECT SUM(oi2.quantity * oi2.unit_price_kurus) AS kategori_ciro
            FROM order_items oi2
            JOIN products p2 ON p2.id = oi2.product_id
            GROUP BY p2.category_id))
-- ↓ sıralama
ORDER BY ciro_tl DESC;


-- -----------------------------------------------------------------------------
--  SORGU 35 : 3'ten fazla ürün çeşidi satan şubeler
--  Amaç    : Şube başına satılan farklı ürün sayısını HAVING ile filtreler.
--  Teknik  : GROUP BY, HAVING, COUNT DISTINCT
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 35 · 3'ten fazla ürün çeşidi satan şubeler
-- ==========================================================================
-- Amaç    : Şube başına satılan farklı ürün sayısını HAVING ile filtreler.
-- Teknik  : GROUP BY, HAVING, COUNT DISTINCT
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT b.name AS sube, COUNT(DISTINCT oi.product_id) AS urun_cesidi
-- ↓ ana tablo
FROM orders o
-- ↓ ilişkili tabloyu bağla
JOIN order_items oi ON oi.order_id = o.id
-- ↓ ilişkili tabloyu bağla
JOIN branches b ON b.id = o.branch_id
-- ↓ gruplama
GROUP BY b.id
-- ↓ grup filtresi
HAVING COUNT(DISTINCT oi.product_id) > 3
-- ↓ sıralama
ORDER BY urun_cesidi DESC;


-- -----------------------------------------------------------------------------
--  SUBQUERY
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 36 : Ortalama fiyatın üzerindeki ürünler
--  Amaç    : Fiyatı katalog ortalamasını aşan ürünler (skaler alt sorgu).
--  Teknik  : Subquery (skaler)
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 36 · Ortalama fiyatın üzerindeki ürünler
-- ==========================================================================
-- Amaç    : Fiyatı katalog ortalamasını aşan ürünler (skaler alt sorgu).
-- Teknik  : Subquery (skaler)
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT name, price_kurus / 100 AS fiyat
-- ↓ ana tablo
FROM products
-- ↓ filtre koşulu
WHERE price_kurus > (SELECT AVG(price_kurus) FROM products)
-- ↓ sıralama
ORDER BY price_kurus DESC;


-- -----------------------------------------------------------------------------
--  SORGU 37 : Hiç satış yapılmamış şubeler
--  Amaç    : Sipariş almamış şubeleri alt sorgu ile bulur.
--  Teknik  : Subquery (NOT IN)
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 37 · Hiç satış yapılmamış şubeler
-- ==========================================================================
-- Amaç    : Sipariş almamış şubeleri alt sorgu ile bulur.
-- Teknik  : Subquery (NOT IN)
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT b.code, b.name, b.city
-- ↓ ana tablo
FROM branches b
-- ↓ filtre koşulu
WHERE b.id NOT IN (SELECT DISTINCT branch_id FROM orders);


-- -----------------------------------------------------------------------------
--  SORGU 38 : En pahalı ürünün kategorisi
--  Amaç    : En yüksek fiyatlı ürünün kategorisini alt sorgu ile getirir.
--  Teknik  : Subquery (IN)
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 38 · En pahalı ürünün kategorisi
-- ==========================================================================
-- Amaç    : En yüksek fiyatlı ürünün kategorisini alt sorgu ile getirir.
-- Teknik  : Subquery (IN)
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT c.name AS kategori, p.name AS urun, p.price_kurus / 100 AS fiyat
-- ↓ ana tablo
FROM products p
-- ↓ ilişkili tabloyu bağla
JOIN categories c ON c.id = p.category_id
-- ↓ filtre koşulu
WHERE p.category_id IN (
    SELECT category_id FROM products
    WHERE price_kurus = (SELECT MAX(price_kurus) FROM products)
);


-- -----------------------------------------------------------------------------
--  SORGU 39 : Ortalama sipariş tutarını aşan siparişler
--  Amaç    : Sepet tutarı ortalamanın üzerinde olan siparişler.
--  Teknik  : Subquery (skaler), INNER JOIN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 39 · Ortalama sipariş tutarını aşan siparişler
-- ==========================================================================
-- Amaç    : Sepet tutarı ortalamanın üzerinde olan siparişler.
-- Teknik  : Subquery (skaler), INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT o.order_no, u.full_name AS musteri, s.total_kurus / 100 AS tutar
-- ↓ ana tablo
FROM sales s
-- ↓ ilişkili tabloyu bağla
JOIN orders o ON o.id = s.order_id
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = o.customer_id
-- ↓ filtre koşulu
WHERE s.total_kurus > (SELECT AVG(total_kurus) FROM sales)
-- ↓ sıralama
ORDER BY s.total_kurus DESC
-- ↓ satır sınırı
LIMIT 20;


-- -----------------------------------------------------------------------------
--  SORGU 40 : Reçetesinde aşı olan hayvanlar
--  Amaç    : Aşı ürünü reçete edilmiş hayvanları alt sorgu ile listeler.
--  Teknik  : Subquery (IN)
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 40 · Reçetesinde aşı olan hayvanlar
-- ==========================================================================
-- Amaç    : Aşı ürünü reçete edilmiş hayvanları alt sorgu ile listeler.
-- Teknik  : Subquery (IN)
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT DISTINCT pet.name AS hayvan, u.full_name AS sahip
-- ↓ ana tablo
FROM pets pet
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = pet.owner_id
-- ↓ filtre koşulu
WHERE pet.id IN (
    SELECT a.pet_id
    FROM appointments a
    JOIN prescriptions pr ON pr.appointment_id = a.id
    JOIN prescription_items pi ON pi.prescription_id = pr.id
    JOIN products p ON p.id = pi.product_id
    WHERE p.category_id = 8
)
-- ↓ sıralama
ORDER BY hayvan;


-- -----------------------------------------------------------------------------
--  CORRELATED SUBQUERY
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 41 : Her kategorinin en pahalı ürünü
--  Amaç    : Korelasyonlu alt sorgu ile kategori başına maksimum fiyatlı ürün.
--  Teknik  : Correlated Subquery
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 41 · Her kategorinin en pahalı ürünü
-- ==========================================================================
-- Amaç    : Korelasyonlu alt sorgu ile kategori başına maksimum fiyatlı ürün.
-- Teknik  : Correlated Subquery
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT c.name AS kategori, p.name AS urun, p.price_kurus / 100 AS fiyat
-- ↓ ana tablo
FROM products p
-- ↓ ilişkili tabloyu bağla
JOIN categories c ON c.id = p.category_id
-- ↓ filtre koşulu
WHERE p.price_kurus = (
    SELECT MAX(p2.price_kurus)
    FROM products p2
    WHERE p2.category_id = p.category_id
)
-- ↓ sıralama
ORDER BY c.name;


-- -----------------------------------------------------------------------------
--  SORGU 42 : Ortalama üstü harcayan müşteriler
--  Amaç    : Korelasyonlu alt sorgu: müşteri harcaması kendi şubesi ortalamasının üzerinde mi?
--  Teknik  : Correlated Subquery
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 42 · Ortalama üstü harcayan müşteriler
-- ==========================================================================
-- Amaç    : Korelasyonlu alt sorgu: müşteri harcaması kendi şubesi ortalamasının üzerinde mi?
-- Teknik  : Correlated Subquery
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT u.full_name AS musteri, b.name AS sube,
       SUM(s.total_kurus) / 100 AS harcama_tl
-- ↓ ana tablo
FROM orders o
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = o.customer_id
-- ↓ ilişkili tabloyu bağla
JOIN branches b ON b.id = o.branch_id
-- ↓ ilişkili tabloyu bağla
JOIN sales s ON s.order_id = o.id
-- ↓ gruplama
GROUP BY u.id, b.id
-- ↓ grup filtresi
HAVING SUM(s.total_kurus) > (
    SELECT AVG(s2.total_kurus)
    FROM sales s2
    JOIN orders o2 ON o2.id = s2.order_id
    WHERE o2.branch_id = b.id
)
-- ↓ sıralama
ORDER BY harcama_tl DESC;


-- -----------------------------------------------------------------------------
--  CASE WHEN
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 43 : Ürünleri fiyat segmentine ayırma
--  Amaç    : CASE WHEN ile bütçe / orta / premium segmentasyonu.
--  Teknik  : CASE WHEN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 43 · Ürünleri fiyat segmentine ayırma
-- ==========================================================================
-- Amaç    : CASE WHEN ile bütçe / orta / premium segmentasyonu.
-- Teknik  : CASE WHEN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT name, price_kurus / 100 AS fiyat,
       CASE
           WHEN price_kurus < 20000 THEN 'Bütçe'
           WHEN price_kurus < 50000 THEN 'Orta'
           ELSE 'Premium'
       END AS segment
-- ↓ ana tablo
FROM products
-- ↓ sıralama
ORDER BY price_kurus DESC;


-- -----------------------------------------------------------------------------
--  SORGU 44 : Stok durumu sınıflandırması
--  Amaç    : Stok miktarına göre durum etiketi üretir (kritik / az / yeterli).
--  Teknik  : CASE WHEN, INNER JOIN
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 44 · Stok durumu sınıflandırması
-- ==========================================================================
-- Amaç    : Stok miktarına göre durum etiketi üretir (kritik / az / yeterli).
-- Teknik  : CASE WHEN, INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT p.name AS urun, b.name AS sube, i.quantity AS stok,
       CASE
           WHEN i.quantity = 0 THEN 'Tükendi'
           WHEN i.quantity <= i.reorder_level THEN 'Kritik'
           WHEN i.quantity <= i.reorder_level * 2 THEN 'Az'
           ELSE 'Yeterli'
       END AS durum
-- ↓ ana tablo
FROM inventory i
-- ↓ ilişkili tabloyu bağla
JOIN products p ON p.id = i.product_id
-- ↓ ilişkili tabloyu bağla
JOIN branches b ON b.id = i.branch_id
-- ↓ sıralama
ORDER BY i.quantity ASC
-- ↓ satır sınırı
LIMIT 30;


-- -----------------------------------------------------------------------------
--  SORGU 45 : Sipariş kanalı bazında özet
--  Amaç    : Online ve mağaza satışlarını CASE WHEN ile yan yana gösterir.
--  Teknik  : CASE WHEN, SUM, GROUP BY
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 45 · Sipariş kanalı bazında özet
-- ==========================================================================
-- Amaç    : Online ve mağaza satışlarını CASE WHEN ile yan yana gösterir.
-- Teknik  : CASE WHEN, SUM, GROUP BY
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT strftime('%Y-%m', o.order_date) AS ay,
       SUM(CASE WHEN o.channel = 'ONLINE' THEN 1 ELSE 0 END) AS online,
       SUM(CASE WHEN o.channel = 'POS' THEN 1 ELSE 0 END) AS magaza,
       COUNT(*) AS toplam
-- ↓ ana tablo
FROM orders o
-- ↓ gruplama
GROUP BY ay
-- ↓ sıralama
ORDER BY ay DESC;


-- -----------------------------------------------------------------------------
--  VIEW
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 46 : View: sipariş özeti
--  Amaç    : v_order_summary görünümünden sipariş bazlı toplamlar.
--  Teknik  : View
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 46 · View: sipariş özeti
-- ==========================================================================
-- Amaç    : v_order_summary görünümünden sipariş bazlı toplamlar.
-- Teknik  : View
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT order_no, musteri, sube, status AS durum, kalem_sayisi, toplam_tl
-- ↓ ana tablo
FROM v_order_summary
-- ↓ sıralama
ORDER BY toplam_tl DESC
-- ↓ satır sınırı
LIMIT 20;


-- -----------------------------------------------------------------------------
--  SORGU 47 : View: ürün kârlılık raporu
--  Amaç    : v_product_profitability görünümünden kâr marjı sıralaması.
--  Teknik  : View
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 47 · View: ürün kârlılık raporu
-- ==========================================================================
-- Amaç    : v_product_profitability görünümünden kâr marjı sıralaması.
-- Teknik  : View
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT urun, kategori, fiyat_tl, maliyet_tl, birim_kar_tl, marj_yuzde, satilan_adet
-- ↓ ana tablo
FROM v_product_profitability
-- ↓ sıralama
ORDER BY toplam_kar_tl DESC
-- ↓ satır sınırı
LIMIT 20;


-- -----------------------------------------------------------------------------
--  SORGU 48 : View: müşteri yaşam boyu değeri
--  Amaç    : v_customer_value görünümünden müşteri değer analizi.
--  Teknik  : View
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 48 · View: müşteri yaşam boyu değeri
-- ==========================================================================
-- Amaç    : v_customer_value görünümünden müşteri değer analizi.
-- Teknik  : View
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT musteri, email, siparis_sayisi, toplam_harcama_tl, ilk_siparis, son_siparis
-- ↓ ana tablo
FROM v_customer_value
-- ↓ sıralama
ORDER BY toplam_harcama_tl DESC
-- ↓ satır sınırı
LIMIT 20;


-- -----------------------------------------------------------------------------
--  İLERİ ANALİZ
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 49 : Dönemin en yüksek performanslı ilk 10 kaydı
--  Amaç    : Son 90 günün en çok ciro yapan 10 müşterisi.
--  Teknik  : Analiz: ilk 10, GROUP BY, ORDER BY LIMIT
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 49 · Dönemin en yüksek performanslı ilk 10 kaydı
-- ==========================================================================
-- Amaç    : Son 90 günün en çok ciro yapan 10 müşterisi.
-- Teknik  : Analiz: ilk 10, GROUP BY, ORDER BY LIMIT
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT u.full_name AS musteri,
       COUNT(DISTINCT o.id) AS siparis,
       SUM(oi.quantity * oi.unit_price_kurus) / 100 AS ciro_tl
-- ↓ ana tablo
FROM orders o
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = o.customer_id
-- ↓ ilişkili tabloyu bağla
JOIN order_items oi ON oi.order_id = o.id
-- ↓ filtre koşulu
WHERE date(o.order_date) >= date('now', '-90 days')
-- ↓ gruplama
GROUP BY u.id
-- ↓ sıralama
ORDER BY ciro_tl DESC
-- ↓ satır sınırı
LIMIT 10;


-- -----------------------------------------------------------------------------
--  SORGU 50 : Kategori ortalamasının üzerindeki ürünler
--  Amaç    : Her ürünün fiyatını kendi kategorisinin ortalamasıyla karşılaştırır.
--  Teknik  : Analiz: kategori ortalaması, correlated subquery
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 50 · Kategori ortalamasının üzerindeki ürünler
-- ==========================================================================
-- Amaç    : Her ürünün fiyatını kendi kategorisinin ortalamasıyla karşılaştırır.
-- Teknik  : Analiz: kategori ortalaması, correlated subquery
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT c.name AS kategori, p.name AS urun, p.price_kurus / 100 AS fiyat,
       ROUND((SELECT AVG(p2.price_kurus) FROM products p2
               WHERE p2.category_id = p.category_id) / 100.0, 2) AS kategori_ort
-- ↓ ana tablo
FROM products p
-- ↓ ilişkili tabloyu bağla
JOIN categories c ON c.id = p.category_id
-- ↓ filtre koşulu
WHERE p.price_kurus > (SELECT AVG(p2.price_kurus) FROM products p2
                        WHERE p2.category_id = p.category_id)
-- ↓ sıralama
ORDER BY kategori, fiyat DESC;


-- -----------------------------------------------------------------------------
--  SORGU 51 : Her kategoride en başarılı ilk 3 ürün
--  Amaç    : Window function (ROW_NUMBER) ile kategori içi ilk 3.
--  Teknik  : Analiz: ROW_NUMBER, PARTITION BY
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 51 · Her kategoride en başarılı ilk 3 ürün
-- ==========================================================================
-- Amaç    : Window function (ROW_NUMBER) ile kategori içi ilk 3.
-- Teknik  : Analiz: ROW_NUMBER, PARTITION BY
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ geçici sonuç kümesi (CTE)
WITH siralama AS (
    SELECT c.name AS kategori, p.name AS urun,
           SUM(oi.quantity) AS adet,
           SUM(oi.quantity * oi.unit_price_kurus) / 100 AS ciro_tl,
           ROW_NUMBER() OVER (PARTITION BY c.id ORDER BY SUM(oi.quantity) DESC) AS sira
    FROM order_items oi
    JOIN products p ON p.id = oi.product_id
    JOIN categories c ON c.id = p.category_id
    GROUP BY c.id, p.id
)
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT kategori, sira, urun, adet, ciro_tl
-- ↓ ana tablo
FROM siralama
-- ↓ filtre koşulu
WHERE sira <= 3
-- ↓ sıralama
ORDER BY kategori, sira;


-- -----------------------------------------------------------------------------
--  SORGU 52 : Aylık değişim oranı
--  Amaç    : Ay bazında cironun bir önceki aya göre yüzde değişimi.
--  Teknik  : Analiz: window LAG, değişim oranı
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 52 · Aylık değişim oranı
-- ==========================================================================
-- Amaç    : Ay bazında cironun bir önceki aya göre yüzde değişimi.
-- Teknik  : Analiz: window LAG, değişim oranı
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ geçici sonuç kümesi (CTE)
WITH aylik AS (
    SELECT strftime('%Y-%m', sale_date) AS ay, SUM(total_kurus) AS ciro
    FROM sales
    GROUP BY ay
)
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT ay, ciro / 100 AS ciro_tl,
       LAG(ciro) OVER (ORDER BY ay) / 100 AS onceki_ay,
       ROUND(100.0 * (ciro - LAG(ciro) OVER (ORDER BY ay))
             / NULLIF(LAG(ciro) OVER (ORDER BY ay), 0), 1) AS degisim_yuzde
-- ↓ ana tablo
FROM aylik
-- ↓ sıralama
ORDER BY ay DESC;


-- -----------------------------------------------------------------------------
--  SORGU 53 : İki dönemin karşılaştırılması
--  Amaç    : Bu ay ile geçen ayın aynı dönemini yan yana kıyaslar.
--  Teknik  : Analiz: dönem karşılaştırma, koşullu toplam
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 53 · İki dönemin karşılaştırılması
-- ==========================================================================
-- Amaç    : Bu ay ile geçen ayın aynı dönemini yan yana kıyaslar.
-- Teknik  : Analiz: dönem karşılaştırma, koşullu toplam
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT b.name AS sube,
       SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
                THEN s.total_kurus ELSE 0 END) / 100 AS bu_ay,
       SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now', '-1 month')
                 AND CAST(strftime('%d', s.sale_date) AS INTEGER)
                     <= CAST(strftime('%d', 'now') AS INTEGER)
                THEN s.total_kurus ELSE 0 END) / 100 AS gecen_ay_ayni_donem
-- ↓ ana tablo
FROM sales s
-- ↓ ilişkili tabloyu bağla
JOIN orders o ON o.id = s.order_id
-- ↓ ilişkili tabloyu bağla
JOIN branches b ON b.id = o.branch_id
-- ↓ gruplama
GROUP BY b.id
-- ↓ sıralama
ORDER BY bu_ay DESC;


-- -----------------------------------------------------------------------------
--  SORGU 54 : Bir grubun toplam içindeki payı
--  Amaç    : Kategori cirosunun genel ciroya oranı (yüzdelik dağılım).
--  Teknik  : Analiz: toplam payı, alt sorgu
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 54 · Bir grubun toplam içindeki payı
-- ==========================================================================
-- Amaç    : Kategori cirosunun genel ciroya oranı (yüzdelik dağılım).
-- Teknik  : Analiz: toplam payı, alt sorgu
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT c.name AS kategori,
       SUM(oi.quantity * oi.unit_price_kurus) / 100 AS ciro_tl,
       ROUND(100.0 * SUM(oi.quantity * oi.unit_price_kurus)
             / (SELECT SUM(quantity * unit_price_kurus) FROM order_items), 1) AS pay_yuzde
-- ↓ ana tablo
FROM order_items oi
-- ↓ ilişkili tabloyu bağla
JOIN products p ON p.id = oi.product_id
-- ↓ ilişkili tabloyu bağla
JOIN categories c ON c.id = p.category_id
-- ↓ gruplama
GROUP BY c.id
-- ↓ sıralama
ORDER BY ciro_tl DESC;


-- -----------------------------------------------------------------------------
--  SORGU 55 : En sık birlikte alınan ürün çiftleri
--  Amaç    : Aynı siparişte birlikte satılan ürün ikilileri (market basket).
--  Teknik  : Analiz: self join, birlikte görülme
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 55 · En sık birlikte alınan ürün çiftleri
-- ==========================================================================
-- Amaç    : Aynı siparişte birlikte satılan ürün ikilileri (market basket).
-- Teknik  : Analiz: self join, birlikte görülme
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT p1.name AS urun_1, p2.name AS urun_2, COUNT(*) AS birlikte
-- ↓ ana tablo
FROM order_items oi1
-- ↓ ilişkili tabloyu bağla
JOIN order_items oi2 ON oi1.order_id = oi2.order_id AND oi1.product_id < oi2.product_id
-- ↓ ilişkili tabloyu bağla
JOIN products p1 ON p1.id = oi1.product_id
-- ↓ ilişkili tabloyu bağla
JOIN products p2 ON p2.id = oi2.product_id
-- ↓ gruplama
GROUP BY oi1.product_id, oi2.product_id
-- ↓ grup filtresi
HAVING COUNT(*) >= 3
-- ↓ sıralama
ORDER BY birlikte DESC
-- ↓ satır sınırı
LIMIT 15;


-- -----------------------------------------------------------------------------
--  SORGU 56 : Eşik değerin altındaki şubeler
--  Amaç    : Aylık cirosu belirlenen eşiğin altında kalan şubeler.
--  Teknik  : Analiz: eşik filtresi, HAVING
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 56 · Eşik değerin altındaki şubeler
-- ==========================================================================
-- Amaç    : Aylık cirosu belirlenen eşiğin altında kalan şubeler.
-- Teknik  : Analiz: eşik filtresi, HAVING
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT b.name AS sube,
       COALESCE(SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
                         THEN s.total_kurus END), 0) / 100 AS bu_ay_ciro
-- ↓ ana tablo
FROM branches b
-- ↓ ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)
LEFT JOIN orders o ON o.branch_id = b.id
-- ↓ ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)
LEFT JOIN sales s ON s.order_id = o.id
-- ↓ gruplama
GROUP BY b.id
-- ↓ grup filtresi
HAVING COALESCE(SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
                         THEN s.total_kurus END), 0) < 3000000
-- ↓ sıralama
ORDER BY bu_ay_ciro;


-- -----------------------------------------------------------------------------
--  SORGU 57 : Tekrarlanan kayıt kontrolü
--  Amaç    : Veri kalitesi: aynı e-posta veya aynı çip numarası birden fazla mı?
--  Teknik  : Analiz: veri kalitesi, HAVING COUNT>1
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 57 · Tekrarlanan kayıt kontrolü
-- ==========================================================================
-- Amaç    : Veri kalitesi: aynı e-posta veya aynı çip numarası birden fazla mı?
-- Teknik  : Analiz: veri kalitesi, HAVING COUNT>1
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT 'email' AS alan, email AS deger, COUNT(*) AS adet
-- ↓ ana tablo
FROM users
-- ↓ gruplama
GROUP BY email
-- ↓ grup filtresi
HAVING COUNT(*) > 1
-- ↓ ikinci sonuç kümesi
UNION ALL
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT 'microchip', microchip_no, COUNT(*)
-- ↓ ana tablo
FROM pets
-- ↓ filtre koşulu
WHERE microchip_no IS NOT NULL
-- ↓ gruplama
GROUP BY microchip_no
-- ↓ grup filtresi
HAVING COUNT(*) > 1;


-- -----------------------------------------------------------------------------
--  SORGU 58 : Eksik veri tespiti
--  Amaç    : Zorunlu olması gereken alanların doluluk oranı.
--  Teknik  : Analiz: NULL kontrolü, oran
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 58 · Eksik veri tespiti
-- ==========================================================================
-- Amaç    : Zorunlu olması gereken alanların doluluk oranı.
-- Teknik  : Analiz: NULL kontrolü, oran
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT 'users.phone' AS alan,
       SUM(CASE WHEN phone IS NULL THEN 1 ELSE 0 END) AS eksik,
       COUNT(*) AS toplam,
       ROUND(100.0 * SUM(CASE WHEN phone IS NULL THEN 1 ELSE 0 END) / COUNT(*), 1) AS eksik_yuzde
-- ↓ ana tablo
FROM users
-- ↓ ikinci sonuç kümesi
UNION ALL
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT 'pets.weight_kg',
       SUM(CASE WHEN weight_kg IS NULL THEN 1 ELSE 0 END), COUNT(*),
       ROUND(100.0 * SUM(CASE WHEN weight_kg IS NULL THEN 1 ELSE 0 END) / COUNT(*), 1)
-- ↓ ana tablo
FROM pets
-- ↓ ikinci sonuç kümesi
UNION ALL
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT 'appointments.diagnosis',
       SUM(CASE WHEN diagnosis IS NULL THEN 1 ELSE 0 END), COUNT(*),
       ROUND(100.0 * SUM(CASE WHEN diagnosis IS NULL THEN 1 ELSE 0 END) / COUNT(*), 1)
-- ↓ ana tablo
FROM appointments;


-- -----------------------------------------------------------------------------
--  DİNAMİK FİLTRE
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 59 : Tarih aralığında sipariş arama
--  Amaç    : Kullanıcının girdiği tarih aralığında siparişleri getirir (parametreli).
--  Teknik  : Parametreli sorgu, BETWEEN
--  Parametre: baslangic, bitis (uygulamada bağlanır)
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 59 · Tarih aralığında sipariş arama
-- ==========================================================================
-- Amaç    : Kullanıcının girdiği tarih aralığında siparişleri getirir (parametreli).
-- Teknik  : Parametreli sorgu, BETWEEN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT o.order_no, date(o.order_date) AS tarih, u.full_name AS musteri,
       o.status AS durum, s.total_kurus / 100 AS tutar
-- ↓ ana tablo
FROM orders o
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = o.customer_id
-- ↓ ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)
LEFT JOIN sales s ON s.order_id = o.id
-- ↓ filtre koşulu
WHERE date(o.order_date) BETWEEN ? AND ?
-- ↓ sıralama
ORDER BY o.order_date DESC
-- ↓ satır sınırı
LIMIT 100;


-- -----------------------------------------------------------------------------
--  SORGU 60 : Fiyat aralığında ürün arama
--  Amaç    : Minimum ve maksimum fiyat parametreleriyle ürün filtreler (TL).
--  Teknik  : Parametreli sorgu, BETWEEN
--  Parametre: min_fiyat, maks_fiyat (uygulamada bağlanır)
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 60 · Fiyat aralığında ürün arama
-- ==========================================================================
-- Amaç    : Minimum ve maksimum fiyat parametreleriyle ürün filtreler (TL).
-- Teknik  : Parametreli sorgu, BETWEEN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT p.sku, p.name, c.name AS kategori, p.price_kurus / 100 AS fiyat
-- ↓ ana tablo
FROM products p
-- ↓ ilişkili tabloyu bağla
JOIN categories c ON c.id = p.category_id
-- ↓ filtre koşulu
WHERE p.price_kurus BETWEEN ? * 100 AND ? * 100
-- ↓ sıralama
ORDER BY p.price_kurus;


-- -----------------------------------------------------------------------------
--  SORGU 61 : Kategoriye göre ürün listesi
--  Amaç    : Seçilen kategorideki ürünleri listeler (parametreli).
--  Teknik  : Parametreli sorgu, INNER JOIN
--  Parametre: kategori (uygulamada bağlanır)
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 61 · Kategoriye göre ürün listesi
-- ==========================================================================
-- Amaç    : Seçilen kategorideki ürünleri listeler (parametreli).
-- Teknik  : Parametreli sorgu, INNER JOIN
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT p.name, p.sku, p.price_kurus / 100 AS fiyat,
       COALESCE((SELECT SUM(quantity) FROM inventory WHERE product_id = p.id), 0) AS toplam_stok
-- ↓ ana tablo
FROM products p
-- ↓ ilişkili tabloyu bağla
JOIN categories c ON c.id = p.category_id
-- ↓ filtre koşulu
WHERE c.name = ?
-- ↓ sıralama
ORDER BY p.name;


-- -----------------------------------------------------------------------------
--  SORGU 62 : Müşteri adına göre sipariş arama
--  Amaç    : Müşteri adında geçen kelimeye göre siparişleri bulur (LIKE, parametreli).
--  Teknik  : Parametreli sorgu, LIKE
--  Parametre: isim (uygulamada bağlanır)
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 62 · Müşteri adına göre sipariş arama
-- ==========================================================================
-- Amaç    : Müşteri adında geçen kelimeye göre siparişleri bulur (LIKE, parametreli).
-- Teknik  : Parametreli sorgu, LIKE
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT u.full_name AS musteri, o.order_no, date(o.order_date) AS tarih,
       o.status AS durum, s.total_kurus / 100 AS tutar
-- ↓ ana tablo
FROM orders o
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = o.customer_id
-- ↓ ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)
LEFT JOIN sales s ON s.order_id = o.id
-- ↓ filtre koşulu
WHERE u.full_name LIKE '%' || ? || '%'
-- ↓ sıralama
ORDER BY o.order_date DESC
-- ↓ satır sınırı
LIMIT 50;


-- -----------------------------------------------------------------------------
--  SORGU 63 : Durum ve kanala göre siparişler
--  Amaç    : Sipariş durumu ve kanalı birlikte filtreler (parametreli).
--  Teknik  : Parametreli sorgu, WHERE
--  Parametre: durum, kanal (uygulamada bağlanır)
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 63 · Durum ve kanala göre siparişler
-- ==========================================================================
-- Amaç    : Sipariş durumu ve kanalı birlikte filtreler (parametreli).
-- Teknik  : Parametreli sorgu, WHERE
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT o.order_no, date(o.order_date) AS tarih, u.full_name AS musteri,
       o.channel AS kanal, o.status AS durum
-- ↓ ana tablo
FROM orders o
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = o.customer_id
-- ↓ filtre koşulu
WHERE o.status = ? AND o.channel = ?
-- ↓ sıralama
ORDER BY o.order_date DESC
-- ↓ satır sınırı
LIMIT 100;


-- -----------------------------------------------------------------------------
--  RAPOR
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
--  SORGU 64 : Bu ay en çok satılan ürünler
--  Amaç    : Ödev sorusu: Bu ay en çok hangi ürün satıldı?
--  Teknik  : JOIN, GROUP BY, SUM, ORDER BY
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 64 · Bu ay en çok satılan ürünler
-- ==========================================================================
-- Amaç    : Ödev sorusu: Bu ay en çok hangi ürün satıldı?
-- Teknik  : JOIN, GROUP BY, SUM, ORDER BY
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT p.sku, p.name AS urun, c.name AS kategori,
       SUM(oi.quantity) AS satilan_adet,
       SUM(oi.quantity * oi.unit_price_kurus) / 100 AS ciro_tl
-- ↓ ana tablo
FROM order_items oi
-- ↓ ilişkili tabloyu bağla
JOIN orders o ON o.id = oi.order_id
-- ↓ ilişkili tabloyu bağla
JOIN products p ON p.id = oi.product_id
-- ↓ ilişkili tabloyu bağla
JOIN categories c ON c.id = p.category_id
-- ↓ filtre koşulu
WHERE o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
  AND strftime('%Y-%m', o.order_date) = strftime('%Y-%m', 'now')
-- ↓ gruplama
GROUP BY p.id
-- ↓ sıralama
ORDER BY satilan_adet DESC, ciro_tl DESC
-- ↓ satır sınırı
LIMIT 10;


-- -----------------------------------------------------------------------------
--  SORGU 65 : Bu ay en çok alışveriş yapan müşteriler
--  Amaç    : Ödev sorusu: Bu ay en çok hangi müşteri alışveriş yaptı?
--  Teknik  : JOIN, GROUP BY, SUM, COUNT DISTINCT
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 65 · Bu ay en çok alışveriş yapan müşteriler
-- ==========================================================================
-- Amaç    : Ödev sorusu: Bu ay en çok hangi müşteri alışveriş yaptı?
-- Teknik  : JOIN, GROUP BY, SUM, COUNT DISTINCT
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT u.id AS musteri_no, u.full_name AS musteri, u.email,
       COUNT(DISTINCT o.id) AS siparis_sayisi,
       SUM(oi.quantity * oi.unit_price_kurus) / 100 AS harcama_tl
-- ↓ ana tablo
FROM orders o
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = o.customer_id
-- ↓ ilişkili tabloyu bağla
JOIN order_items oi ON oi.order_id = o.id
-- ↓ filtre koşulu
WHERE o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
  AND strftime('%Y-%m', o.order_date) = strftime('%Y-%m', 'now')
-- ↓ gruplama
GROUP BY u.id
-- ↓ sıralama
ORDER BY harcama_tl DESC
-- ↓ satır sınırı
LIMIT 10;


-- -----------------------------------------------------------------------------
--  SORGU 66 : Bu ayın satış özeti
--  Amaç    : Ödev sorusu: Bu ay toplam kaç satış yapıldı?
--  Teknik  : COUNT, SUM, AVG, ROUND
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 66 · Bu ayın satış özeti
-- ==========================================================================
-- Amaç    : Ödev sorusu: Bu ay toplam kaç satış yapıldı?
-- Teknik  : COUNT, SUM, AVG, ROUND
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT COUNT(*) AS satis_adedi,
       SUM(s.total_kurus) / 100 AS toplam_ciro_tl,
       SUM(s.discount_kurus) / 100 AS toplam_indirim_tl,
       ROUND(AVG(s.total_kurus) / 100.0, 2) AS ortalama_sepet_tl,
       COUNT(DISTINCT o.customer_id) AS farkli_musteri
-- ↓ ana tablo
FROM sales s
-- ↓ ilişkili tabloyu bağla
JOIN orders o ON o.id = s.order_id
-- ↓ filtre koşulu
WHERE strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now');


-- -----------------------------------------------------------------------------
--  SORGU 67 : Kasiyer performansı
--  Amaç    : Ödev sorusu: Hangi kasiyer en çok satış yaptı?
--  Teknik  : LEFT JOIN, koşullu SUM (CASE WHEN)
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 67 · Kasiyer performansı
-- ==========================================================================
-- Amaç    : Ödev sorusu: Hangi kasiyer en çok satış yaptı?
-- Teknik  : LEFT JOIN, koşullu SUM (CASE WHEN)
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT c.employee_no, u.full_name AS kasiyer, b.name AS sube,
       COUNT(s.id) AS toplam_satis,
       SUM(s.total_kurus) / 100 AS toplam_ciro_tl,
       SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
                THEN 1 ELSE 0 END) AS bu_ay_satis,
       SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
                THEN s.total_kurus ELSE 0 END) / 100 AS bu_ay_ciro_tl
-- ↓ ana tablo
FROM cashiers c
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = c.user_id
-- ↓ ilişkili tabloyu bağla
JOIN branches b ON b.id = c.branch_id
-- ↓ ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)
LEFT JOIN orders o ON o.cashier_id = c.id
-- ↓ ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)
LEFT JOIN sales s ON s.order_id = o.id
-- ↓ gruplama
GROUP BY c.id
-- ↓ sıralama
ORDER BY toplam_ciro_tl DESC;


-- -----------------------------------------------------------------------------
--  SORGU 68 : Kategori bazında en çok satılan ürün
--  Amaç    : Ödev sorusu: Kategori bazında en çok hangi ürün alındı?
--  Teknik  : Window ROW_NUMBER, PARTITION BY
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 68 · Kategori bazında en çok satılan ürün
-- ==========================================================================
-- Amaç    : Ödev sorusu: Kategori bazında en çok hangi ürün alındı?
-- Teknik  : Window ROW_NUMBER, PARTITION BY
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ geçici sonuç kümesi (CTE)
WITH kategori_satislari AS (
    SELECT COALESCE(ust.id, c.id) AS ust_kategori_id,
           COALESCE(ust.name, c.name) AS ust_kategori,
           p.name AS urun,
           SUM(oi.quantity) AS adet,
           ROW_NUMBER() OVER (PARTITION BY COALESCE(ust.id, c.id)
                              ORDER BY SUM(oi.quantity) DESC) AS sira
    FROM order_items oi
    JOIN orders o ON o.id = oi.order_id
    JOIN products p ON p.id = oi.product_id
    JOIN categories c ON c.id = p.category_id
    LEFT JOIN categories ust ON ust.id = c.parent_id
    WHERE o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
    GROUP BY COALESCE(ust.id, c.id), p.id
)
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT ust_kategori AS kategori, urun AS en_cok_satan, adet AS toplam_adet
-- ↓ ana tablo
FROM kategori_satislari
-- ↓ filtre koşulu
WHERE sira = 1
-- ↓ sıralama
ORDER BY adet DESC;


-- -----------------------------------------------------------------------------
--  SORGU 69 : Şube bazında ciro karşılaştırması
--  Amaç    : Ek rapor: Bu ay ve geçen ayın aynı dönemi şube bazında.
--  Teknik  : Koşullu SUM (CASE WHEN), GROUP BY
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 69 · Şube bazında ciro karşılaştırması
-- ==========================================================================
-- Amaç    : Ek rapor: Bu ay ve geçen ayın aynı dönemi şube bazında.
-- Teknik  : Koşullu SUM (CASE WHEN), GROUP BY
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT b.name AS sube,
       SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
                THEN s.total_kurus ELSE 0 END) / 100 AS bu_ay_tl,
       SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now', '-1 month')
                 AND CAST(strftime('%d', s.sale_date) AS INTEGER) <= CAST(strftime('%d', 'now') AS INTEGER)
                THEN s.total_kurus ELSE 0 END) / 100 AS gecen_ay_tl,
       COUNT(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now') THEN 1 END) AS bu_ay_satis
-- ↓ ana tablo
FROM branches b
-- ↓ ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)
LEFT JOIN orders o ON o.branch_id = b.id
-- ↓ ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)
LEFT JOIN sales s ON s.order_id = o.id
-- ↓ gruplama
GROUP BY b.id
-- ↓ sıralama
ORDER BY bu_ay_tl DESC;


-- -----------------------------------------------------------------------------
--  SORGU 70 : Kritik stok seviyesindeki ürünler
--  Amaç    : Ek rapor: tedarik uyarısı listesi.
--  Teknik  : WHERE, INNER JOIN, türetilmiş sütun
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 70 · Kritik stok seviyesindeki ürünler
-- ==========================================================================
-- Amaç    : Ek rapor: tedarik uyarısı listesi.
-- Teknik  : WHERE, INNER JOIN, türetilmiş sütun
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT b.name AS sube, p.sku, p.name AS urun,
       i.quantity AS mevcut_stok, i.reorder_level AS kritik_seviye,
       (i.reorder_level - i.quantity) AS eksik_miktar,
       sup.name AS tedarikci
-- ↓ ana tablo
FROM inventory i
-- ↓ ilişkili tabloyu bağla
JOIN products p ON p.id = i.product_id
-- ↓ ilişkili tabloyu bağla
JOIN branches b ON b.id = i.branch_id
-- ↓ ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)
LEFT JOIN suppliers sup ON sup.id = p.supplier_id
-- ↓ filtre koşulu
WHERE i.quantity <= i.reorder_level
-- ↓ sıralama
ORDER BY eksik_miktar DESC, p.name;


-- -----------------------------------------------------------------------------
--  SORGU 71 : En kârlı ürünler
--  Amaç    : Ek rapor: birim kâr ve toplam kâr sıralaması.
--  Teknik  : LEFT JOIN, aritmetik, GROUP BY
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 71 · En kârlı ürünler
-- ==========================================================================
-- Amaç    : Ek rapor: birim kâr ve toplam kâr sıralaması.
-- Teknik  : LEFT JOIN, aritmetik, GROUP BY
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT p.name AS urun, c.name AS kategori,
       p.price_kurus / 100 AS fiyat_tl, p.cost_kurus / 100 AS maliyet_tl,
       (p.price_kurus - p.cost_kurus) / 100 AS birim_kar_tl,
       ROUND(100.0 * (p.price_kurus - p.cost_kurus) / p.price_kurus, 1) AS marj_yuzde,
       COALESCE(SUM(oi.quantity), 0) AS satilan_adet,
       COALESCE(SUM(oi.quantity * (oi.unit_price_kurus - p.cost_kurus)), 0) / 100 AS toplam_kar_tl
-- ↓ ana tablo
FROM products p
-- ↓ ilişkili tabloyu bağla
JOIN categories c ON c.id = p.category_id
-- ↓ ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)
LEFT JOIN order_items oi ON oi.product_id = p.id
-- ↓ ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)
LEFT JOIN orders o ON o.id = oi.order_id AND o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
-- ↓ gruplama
GROUP BY p.id
-- ↓ sıralama
ORDER BY toplam_kar_tl DESC
-- ↓ satır sınırı
LIMIT 10;


-- -----------------------------------------------------------------------------
--  SORGU 72 : Ödeme yöntemi dağılımı
--  Amaç    : Ek rapor: nakit/kart/online oranları.
--  Teknik  : CASE WHEN, skaler alt sorgu, yüzde
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 72 · Ödeme yöntemi dağılımı
-- ==========================================================================
-- Amaç    : Ek rapor: nakit/kart/online oranları.
-- Teknik  : CASE WHEN, skaler alt sorgu, yüzde
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT CASE pm.method
           WHEN 'CASH' THEN 'Nakit'
           WHEN 'CARD' THEN 'Kredi/Banka Kartı'
           WHEN 'TRANSFER' THEN 'Havale/EFT'
           WHEN 'ONLINE' THEN 'Online Ödeme'
       END AS odeme_yontemi,
       COUNT(*) AS islem_sayisi,
       SUM(pm.amount_kurus) / 100 AS toplam_tl,
       ROUND(100.0 * SUM(pm.amount_kurus) /
             (SELECT SUM(amount_kurus) FROM payments
               WHERE strftime('%Y-%m', paid_at) = strftime('%Y-%m', 'now')), 1) AS pay_yuzde
-- ↓ ana tablo
FROM payments pm
-- ↓ filtre koşulu
WHERE strftime('%Y-%m', pm.paid_at) = strftime('%Y-%m', 'now')
-- ↓ gruplama
GROUP BY pm.method
-- ↓ sıralama
ORDER BY toplam_tl DESC;


-- -----------------------------------------------------------------------------
--  SORGU 73 : Aşısı geciken hayvanlar
--  Amaç    : Ek rapor (klinik): son aşısı 365 günden eski veya hiç aşısı olmayanlar.
--  Teknik  : CTE, LEFT JOIN, julianday tarih farkı
-- -----------------------------------------------------------------------------
-- ==========================================================================
-- SORGU 73 · Aşısı geciken hayvanlar
-- ==========================================================================
-- Amaç    : Ek rapor (klinik): son aşısı 365 günden eski veya hiç aşısı olmayanlar.
-- Teknik  : CTE, LEFT JOIN, julianday tarih farkı
-- Tip     : SELECT — panelden çalıştırılabilir
-- ↓ geçici sonuç kümesi (CTE)
WITH son_asi AS (
    SELECT ap.pet_id, MAX(ap.scheduled_at) AS son_tarih
    FROM prescriptions pr
    JOIN appointments ap ON ap.id = pr.appointment_id
    JOIN prescription_items pi ON pi.prescription_id = pr.id
    JOIN products p ON p.id = pi.product_id
    WHERE p.category_id = 8
    GROUP BY ap.pet_id
)
-- ↓ döndürülecek sütunlar ve hesaplanan alanlar
SELECT u.full_name AS sahip, pet.name AS hayvan, pet.species AS tur, pet.breed AS irk,
       COALESCE(date(sa.son_tarih), 'Hiç aşı kaydı yok') AS son_asi,
       CASE WHEN sa.son_tarih IS NULL THEN 'Aşı kaydı yok'
            ELSE CAST(julianday('now') - julianday(sa.son_tarih) AS INTEGER) || ' gün geçti'
       END AS durum
-- ↓ ana tablo
FROM pets pet
-- ↓ ilişkili tabloyu bağla
JOIN users u ON u.id = pet.owner_id
-- ↓ ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)
LEFT JOIN son_asi sa ON sa.pet_id = pet.id
-- ↓ filtre koşulu
WHERE sa.son_tarih IS NULL
   OR julianday('now') - julianday(sa.son_tarih) > 365
-- ↓ sıralama
ORDER BY sa.son_tarih ASC NULLS FIRST;



-- =============================================================================
--  BÖLÜM 8  INSERT / UPDATE / DELETE KOMUTLARI (15 adet)
-- =============================================================================
-- Bu komutlar web uygulamasının yönetim ekranlarında çalışır.
-- Ödev şartı: kontrolsüz SQL komutu çalıştırılmamalı → bu ifadeler
-- SQL sorgulama panelinden değil, ilgili ekrandan tetiklenir.



-- -----------------------------------------------------------------------------
--  KOMUT 74 : INSERT — yeni ürün kaydı
--  Amaç    : Admin > Ürünler > Yeni ürün ekranında çalışır.
--  Teknik  : INSERT
--  Ekran   : Yönetim > Ürünler > Yeni ürün
-- -----------------------------------------------------------------------------
--   -- ==========================================================================
--   -- SORGU 74 · INSERT — yeni ürün kaydı
--   -- ==========================================================================
--   -- Amaç    : Admin > Ürünler > Yeni ürün ekranında çalışır.
--   -- Teknik  : INSERT
--   -- Tip     : INSERT — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)
--   -- Not     : Bu ifade yönetim ekranındaki form tarafından çalıştırılır; SQL panelinden doğrudan çalıştırılamaz.
--   -- ↓ yeni kayıt eklenecek tablo
--   INSERT INTO products (sku, name, category_id, supplier_id, unit,
--                         price_kurus, cost_kurus, requires_prescription, is_active)
--   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)


-- -----------------------------------------------------------------------------
--  KOMUT 75 : INSERT — yeni şube stok satırı
--  Amaç    : Ürün eklendiğinde her şube için stok satırı açılır (aynı transaction).
--  Teknik  : INSERT ... SELECT
--  Ekran   : Yönetim > Ürünler > Yeni ürün
-- -----------------------------------------------------------------------------
--   -- ==========================================================================
--   -- SORGU 75 · INSERT — yeni şube stok satırı
--   -- ==========================================================================
--   -- Amaç    : Ürün eklendiğinde her şube için stok satırı açılır (aynı transaction).
--   -- Teknik  : INSERT ... SELECT
--   -- Tip     : INSERT — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)
--   -- Not     : Bu ifade yönetim ekranındaki form tarafından çalıştırılır; SQL panelinden doğrudan çalıştırılamaz.
--   -- ↓ yeni kayıt eklenecek tablo
--   INSERT INTO inventory (product_id, branch_id, quantity, reorder_level)
--   -- ↓ döndürülecek sütunlar ve hesaplanan alanlar
--   SELECT ?, id, 0, 15 FROM branches


-- -----------------------------------------------------------------------------
--  KOMUT 76 : INSERT — yeni sipariş başlığı
--  Amaç    : Müşteri siparişi verdiğinde çalışır.
--  Teknik  : INSERT
--  Ekran   : Mağaza > Siparişi tamamla
-- -----------------------------------------------------------------------------
--   -- ==========================================================================
--   -- SORGU 76 · INSERT — yeni sipariş başlığı
--   -- ==========================================================================
--   -- Amaç    : Müşteri siparişi verdiğinde çalışır.
--   -- Teknik  : INSERT
--   -- Tip     : INSERT — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)
--   -- Not     : Bu ifade yönetim ekranındaki form tarafından çalıştırılır; SQL panelinden doğrudan çalıştırılamaz.
--   -- ↓ yeni kayıt eklenecek tablo
--   INSERT INTO orders (order_no, customer_id, branch_id, cashier_id,
--                       channel, status, notes)
--   VALUES (?, ?, ?, NULL, 'ONLINE', 'PAID', ?)


-- -----------------------------------------------------------------------------
--  KOMUT 77 : INSERT — sipariş kalemleri (toplu)
--  Amaç    : Sepetteki tüm kalemler tek executemany ile yazılır.
--  Teknik  : INSERT (toplu)
--  Ekran   : Mağaza > Siparişi tamamla / POS
-- -----------------------------------------------------------------------------
--   -- ==========================================================================
--   -- SORGU 77 · INSERT — sipariş kalemleri (toplu)
--   -- ==========================================================================
--   -- Amaç    : Sepetteki tüm kalemler tek executemany ile yazılır.
--   -- Teknik  : INSERT (toplu)
--   -- Tip     : INSERT — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)
--   -- Not     : Bu ifade yönetim ekranındaki form tarafından çalıştırılır; SQL panelinden doğrudan çalıştırılamaz.
--   -- ↓ yeni kayıt eklenecek tablo
--   INSERT INTO order_items (order_id, product_id, quantity, unit_price_kurus)
--   VALUES (?, ?, ?, ?)
--   -- executemany: sepetteki her kalem için tekrarlanır


-- -----------------------------------------------------------------------------
--  KOMUT 78 : INSERT — satış ve ödeme kaydı
--  Amaç    : Sipariş onaylanınca fatura ve ödeme satırı oluşur.
--  Teknik  : INSERT
--  Ekran   : Mağaza > Siparişi tamamla / POS
-- -----------------------------------------------------------------------------
--   -- ==========================================================================
--   -- SORGU 78 · INSERT — satış ve ödeme kaydı
--   -- ==========================================================================
--   -- Amaç    : Sipariş onaylanınca fatura ve ödeme satırı oluşur.
--   -- Teknik  : INSERT
--   -- Tip     : INSERT — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)
--   -- Not     : Bu ifade yönetim ekranındaki form tarafından çalıştırılır; SQL panelinden doğrudan çalıştırılamaz.
--   -- ↓ yeni kayıt eklenecek tablo
--   INSERT INTO sales (order_id, invoice_no, subtotal_kurus, discount_kurus, total_kurus)
--   VALUES (?, ?, ?, ?, ?);
--   -- ↓ yeni kayıt eklenecek tablo
--   INSERT INTO payments (sale_id, method, amount_kurus, reference)
--   VALUES (?, ?, ?, ?)


-- -----------------------------------------------------------------------------
--  KOMUT 79 : UPDATE — ürün fiyat ve bilgisi güncelleme
--  Amaç    : Yönetim > Ürünler > Düzenle ekranında çalışır.
--  Teknik  : UPDATE
--  Ekran   : Yönetim > Ürünler > Düzenle
-- -----------------------------------------------------------------------------
--   -- ==========================================================================
--   -- SORGU 79 · UPDATE — ürün fiyat ve bilgisi güncelleme
--   -- ==========================================================================
--   -- Amaç    : Yönetim > Ürünler > Düzenle ekranında çalışır.
--   -- Teknik  : UPDATE
--   -- Tip     : UPDATE — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)
--   -- Not     : Bu ifade yönetim ekranında çalışır; WHERE koşulu kaydı tekilleştirir.
--   -- ↓ güncellenecek tablo
--   UPDATE products
--      SET sku = ?, name = ?, category_id = ?, supplier_id = ?, unit = ?,
--          price_kurus = ?, cost_kurus = ?, requires_prescription = ?, is_active = ?
--    WHERE id = ?


-- -----------------------------------------------------------------------------
--  KOMUT 80 : UPDATE — stok miktarı güncelleme
--  Amaç    : Yönetim > Stok ekranında miktar ve kritik seviye güncellenir.
--  Teknik  : UPDATE
--  Ekran   : Yönetim > Stok
-- -----------------------------------------------------------------------------
--   -- ==========================================================================
--   -- SORGU 80 · UPDATE — stok miktarı güncelleme
--   -- ==========================================================================
--   -- Amaç    : Yönetim > Stok ekranında miktar ve kritik seviye güncellenir.
--   -- Teknik  : UPDATE
--   -- Tip     : UPDATE — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)
--   -- Not     : Bu ifade yönetim ekranında çalışır; WHERE koşulu kaydı tekilleştirir.
--   -- ↓ güncellenecek tablo
--   UPDATE inventory
--      SET quantity = ?, reorder_level = COALESCE(?, reorder_level),
--          updated_at = datetime('now')
--    WHERE product_id = ? AND branch_id = ?


-- -----------------------------------------------------------------------------
--  KOMUT 81 : UPDATE — sipariş durumu değiştirme
--  Amaç    : Yönetim > Sipariş detayı ekranında durum güncellenir.
--  Teknik  : UPDATE
--  Ekran   : Yönetim > Sipariş detayı
-- -----------------------------------------------------------------------------
--   -- ==========================================================================
--   -- SORGU 81 · UPDATE — sipariş durumu değiştirme
--   -- ==========================================================================
--   -- Amaç    : Yönetim > Sipariş detayı ekranında durum güncellenir.
--   -- Teknik  : UPDATE
--   -- Tip     : UPDATE — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)
--   -- Not     : Bu ifade yönetim ekranında çalışır; WHERE koşulu kaydı tekilleştirir.
--   -- ↓ güncellenecek tablo
--   UPDATE orders SET status = ? WHERE id = ?


-- -----------------------------------------------------------------------------
--  KOMUT 82 : UPDATE — kullanıcıyı pasife alma
--  Amaç    : Yönetim > Kullanıcılar ekranında hesap durumu ters çevrilir.
--  Teknik  : UPDATE
--  Ekran   : Yönetim > Kullanıcılar
-- -----------------------------------------------------------------------------
--   -- ==========================================================================
--   -- SORGU 82 · UPDATE — kullanıcıyı pasife alma
--   -- ==========================================================================
--   -- Amaç    : Yönetim > Kullanıcılar ekranında hesap durumu ters çevrilir.
--   -- Teknik  : UPDATE
--   -- Tip     : UPDATE — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)
--   -- Not     : Bu ifade yönetim ekranında çalışır; WHERE koşulu kaydı tekilleştirir.
--   -- ↓ güncellenecek tablo
--   UPDATE users SET is_active = 1 - is_active WHERE id = ?


-- -----------------------------------------------------------------------------
--  KOMUT 83 : UPDATE — muayene kaydı
--  Amaç    : Veteriner ekranında teşhis, not ve ücret kaydedilir.
--  Teknik  : UPDATE
--  Ekran   : Veteriner > Muayene
-- -----------------------------------------------------------------------------
--   -- ==========================================================================
--   -- SORGU 83 · UPDATE — muayene kaydı
--   -- ==========================================================================
--   -- Amaç    : Veteriner ekranında teşhis, not ve ücret kaydedilir.
--   -- Teknik  : UPDATE
--   -- Tip     : UPDATE — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)
--   -- Not     : Bu ifade yönetim ekranında çalışır; WHERE koşulu kaydı tekilleştirir.
--   -- ↓ güncellenecek tablo
--   UPDATE appointments
--      SET status = ?, diagnosis = ?, notes = ?, fee_kurus = ?
--    WHERE id = ?


-- -----------------------------------------------------------------------------
--  KOMUT 84 : DELETE — kategori silme
--  Amaç    : Yönetim > Kategoriler ekranında çalışır (FK RESTRICT korumalı).
--  Teknik  : DELETE
--  Ekran   : Yönetim > Kategoriler
-- -----------------------------------------------------------------------------
--   -- ==========================================================================
--   -- SORGU 84 · DELETE — kategori silme
--   -- ==========================================================================
--   -- Amaç    : Yönetim > Kategoriler ekranında çalışır (FK RESTRICT korumalı).
--   -- Teknik  : DELETE
--   -- Tip     : DELETE — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)
--   -- Not     : Bu ifade yönetim ekranında çalışır; şartname gereği silme işlemi yalnızca yetkili formdan yapılır.
--   -- ↓ silinecek kayıtların tablosu
--   DELETE FROM categories WHERE id = ?


-- -----------------------------------------------------------------------------
--  KOMUT 85 : DELETE — ürün silme / pasife alma
--  Amaç    : Ürün silinir; geçmiş siparişte varsa FK hatası yakalanıp pasife alınır.
--  Teknik  : DELETE, UPDATE (fallback)
--  Ekran   : Yönetim > Ürünler > Sil
-- -----------------------------------------------------------------------------
--   -- ==========================================================================
--   -- SORGU 85 · DELETE — ürün silme / pasife alma
--   -- ==========================================================================
--   -- Amaç    : Ürün silinir; geçmiş siparişte varsa FK hatası yakalanıp pasife alınır.
--   -- Teknik  : DELETE, UPDATE (fallback)
--   -- Tip     : DELETE — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)
--   -- Not     : Bu ifade yönetim ekranında çalışır; şartname gereği silme işlemi yalnızca yetkili formdan yapılır.
--   -- ↓ silinecek kayıtların tablosu
--   DELETE FROM products WHERE id = ?;
--   -- FOREIGN KEY hatası durumunda:
--   -- ↓ güncellenecek tablo
--   UPDATE products SET is_active = 0 WHERE id = ?


-- -----------------------------------------------------------------------------
--  KOMUT 86 : DELETE — sipariş kalemi silme (stok iadesi)
--  Amaç    : Kalem silindiğinde stok geri eklenir (trigger).
--  Teknik  : DELETE, trigger
--  Ekran   : Yönetim > Sipariş detayı
-- -----------------------------------------------------------------------------
--   -- ==========================================================================
--   -- SORGU 86 · DELETE — sipariş kalemi silme (stok iadesi)
--   -- ==========================================================================
--   -- Amaç    : Kalem silindiğinde stok geri eklenir (trigger).
--   -- Teknik  : DELETE, trigger
--   -- Tip     : DELETE — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)
--   -- Not     : Bu ifade yönetim ekranında çalışır; şartname gereği silme işlemi yalnızca yetkili formdan yapılır.
--   -- ↓ silinecek kayıtların tablosu
--   DELETE FROM order_items WHERE id = ?;
--   -- trg_order_items_stock_back trigger'ı stoğu geri ekler


-- -----------------------------------------------------------------------------
--  KOMUT 87 : DELETE — ürünü bir şubeden çıkarma
--  Amaç    : Şube stok listesinden bir ürünün kaydı kaldırılır (şube kapanışı / ürün çıkarma). orders/order_items geçmişi etkilenmez (ON DELETE CASCADE yalnızca bu köprü satırını siler).
--  Teknik  : DELETE, WHERE
--  Ekran   : Yönetim > Stok (ürün çıkarma)
-- -----------------------------------------------------------------------------
--   -- ==========================================================================
--   -- SORGU 87 · DELETE — ürünü bir şubeden çıkarma
--   -- ==========================================================================
--   -- Amaç    : Şube stok listesinden bir ürünün kaydı kaldırılır (şube kapanışı / ürün çıkarma). orders/order_items geçmişi etkilenmez (ON DELETE CASCADE yalnızca bu köprü satırını siler).
--   -- Teknik  : DELETE, WHERE
--   -- Tip     : DELETE — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)
--   -- Not     : Bu ifade yönetim ekranında çalışır; şartname gereği silme işlemi yalnızca yetkili formdan yapılır.
--   -- ↓ silinecek kayıtların tablosu
--   DELETE FROM inventory WHERE product_id = ? AND branch_id = ?


-- -----------------------------------------------------------------------------
--  KOMUT 88 : DELETE — süresi geçmiş SQL günlüğü
--  Amaç    : query_log arşivleme: 90 günden eski denetim kayıtları temizlenir.
--  Teknik  : DELETE, WHERE (tarih koşulu)
--  Ekran   : Bakım betiği (Scripts/archive_log.py)
-- -----------------------------------------------------------------------------
--   -- ==========================================================================
--   -- SORGU 88 · DELETE — süresi geçmiş SQL günlüğü
--   -- ==========================================================================
--   -- Amaç    : query_log arşivleme: 90 günden eski denetim kayıtları temizlenir.
--   -- Teknik  : DELETE, WHERE (tarih koşulu)
--   -- Tip     : DELETE — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)
--   -- Not     : Bu ifade yönetim ekranında çalışır; şartname gereği silme işlemi yalnızca yetkili formdan yapılır.
--   -- ↓ silinecek kayıtların tablosu
--   DELETE FROM query_log
--    WHERE executed_at < datetime('now', '-90 days')


-- =============================================================================
--  DOSYA SONU
--  Bütünlük kontrolü:
--      PRAGMA foreign_key_check;
--      PRAGMA integrity_check;
-- =============================================================================
