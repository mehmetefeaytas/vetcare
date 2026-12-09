-- =============================================================================
--  VetCare - 02_seed_reference.sql
--  Katalog / referans verileri: roller, şubeler, kategoriler, tedarikçiler,
--  ürünler, ürün-tedarikçi ilişkileri ve şube stokları.
--
--  Kullanıcılar, hayvanlar, randevular ve yüzlerce sipariş scripts/seed.py
--  tarafından üretilir (şifre hash'leri Python tarafında oluşturulmalıdır).
--
--  Çalıştırma:  sqlite3 data/vetcare.db < sql/02_seed_reference.sql
-- =============================================================================

PRAGMA foreign_keys = ON;

BEGIN TRANSACTION;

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

COMMIT;
