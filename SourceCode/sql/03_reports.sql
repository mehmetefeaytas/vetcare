-- =============================================================================
--  VetCare - 03_reports.sql
--  Raporlama sorguları (10 adet)
--
--  Zorunlu 5 rapor:
--    R01  Bu ay en çok hangi ürün satıldı?              (adet bazında)
--    R02  Bu ay en çok hangi müşteri alışveriş yaptı?   (tutar bazında)
--    R03  Bu ay toplam kaç satış yapıldı?
--    R04  Hangi kasiyer en çok satış yaptı?
--    R05  Kategori bazında en çok hangi ürün alındı?
--
--  Ek 5 rapor:
--    R06  Şube bazında bu ay / geçen ay ciro karşılaştırması
--    R07  Kritik stok seviyesine düşen ürünler
--    R08  En kârlı ürünler (satış fiyatı - tedarik maliyeti)
--    R09  Ödeme yöntemi dağılımı
--    R10  Aşısı geciken hayvanlar (klinik tarafı)
--
--  NOT: "Bu ay" filtresi sabit bir tarih değildir; çalıştırıldığı anda
--  strftime('%Y-%m', 'now') ile hesaplanır. Hiçbir sonuç sabit yazılmamıştır.
-- =============================================================================

------------------------------------------------------------------------------
-- R01 | Bu ay en çok satılan ürünler (adet)
------------------------------------------------------------------------------
SELECT
    p.sku                                        AS "Stok Kodu",
    p.name                                       AS "Ürün",
    c.name                                       AS "Kategori",
    SUM(oi.quantity)                             AS "Satılan Adet",
    SUM(oi.quantity * oi.unit_price_kurus) / 100 AS "Ciro (TL)"
FROM order_items oi
JOIN orders   o ON o.id = oi.order_id
JOIN products p ON p.id = oi.product_id
JOIN categories c ON c.id = p.category_id
WHERE o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
  AND strftime('%Y-%m', o.order_date) = strftime('%Y-%m', 'now')
GROUP BY p.id
ORDER BY "Satılan Adet" DESC, "Ciro (TL)" DESC
LIMIT 10;

------------------------------------------------------------------------------
-- R02 | Bu ay en çok alışveriş yapan müşteriler (tutar)
------------------------------------------------------------------------------
SELECT
    u.id                                     AS "Müşteri No",
    u.full_name                              AS "Müşteri",
    u.email                                  AS "E-posta",
    COUNT(DISTINCT o.id)                     AS "Sipariş Sayısı",
    SUM(oi.quantity * oi.unit_price_kurus) / 100 AS "Toplam Harcama (TL)"
FROM orders o
JOIN users u        ON u.id = o.customer_id
JOIN order_items oi ON oi.order_id = o.id
WHERE o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
  AND strftime('%Y-%m', o.order_date) = strftime('%Y-%m', 'now')
GROUP BY u.id
ORDER BY "Toplam Harcama (TL)" DESC
LIMIT 10;

------------------------------------------------------------------------------
-- R03 | Bu ayın genel satış özeti
------------------------------------------------------------------------------
SELECT
    COUNT(*)                                   AS "Satış Adedi",
    SUM(s.total_kurus) / 100                   AS "Toplam Ciro (TL)",
    SUM(s.discount_kurus) / 100                AS "Toplam İndirim (TL)",
    ROUND(AVG(s.total_kurus) / 100.0, 2)       AS "Ortalama Sepet (TL)",
    COUNT(DISTINCT o.customer_id)              AS "Farklı Müşteri"
FROM sales s
JOIN orders o ON o.id = s.order_id
WHERE strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now');

------------------------------------------------------------------------------
-- R04 | Kasiyer performansı (tüm zamanlar + bu ay)
------------------------------------------------------------------------------
SELECT
    c.employee_no                              AS "Personel No",
    u.full_name                                AS "Kasiyer",
    b.name                                     AS "Şube",
    COUNT(s.id)                                AS "Toplam Satış",
    SUM(s.total_kurus) / 100                   AS "Toplam Ciro (TL)",
    SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
             THEN 1 ELSE 0 END)                AS "Bu Ay Satış",
    SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
             THEN s.total_kurus ELSE 0 END) / 100 AS "Bu Ay Ciro (TL)"
FROM cashiers c
JOIN users u    ON u.id = c.user_id
JOIN branches b ON b.id = c.branch_id
LEFT JOIN orders o ON o.cashier_id = c.id
LEFT JOIN sales  s ON s.order_id = o.id
GROUP BY c.id
ORDER BY "Toplam Ciro (TL)" DESC NULLS LAST;

------------------------------------------------------------------------------
-- R05 | Her üst kategoride en çok satılan ürün (window function)
--      (Ödevdeki "en çok süt ürünü tüketen müşteri" sorusunun kategori karşılığı)
------------------------------------------------------------------------------
WITH kategori_satislari AS (
    SELECT
        COALESCE(ust.id, c.id)    AS ust_kategori_id,
        COALESCE(ust.name, c.name) AS ust_kategori,
        p.name                    AS urun,
        SUM(oi.quantity)          AS adet,
        ROW_NUMBER() OVER (
            PARTITION BY COALESCE(ust.id, c.id)
            ORDER BY SUM(oi.quantity) DESC
        ) AS sira
    FROM order_items oi
    JOIN orders     o ON o.id = oi.order_id
    JOIN products   p ON p.id = oi.product_id
    JOIN categories c ON c.id = p.category_id
    LEFT JOIN categories ust ON ust.id = c.parent_id
    WHERE o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
    GROUP BY COALESCE(ust.id, c.id), p.id
)
SELECT
    ust_kategori AS "Kategori",
    urun         AS "En Çok Satan Ürün",
    adet         AS "Toplam Adet"
FROM kategori_satislari
WHERE sira = 1
ORDER BY adet DESC;

------------------------------------------------------------------------------
-- R06 | Şube bazında bu ay / geçen ay ciro karşılaştırması
------------------------------------------------------------------------------
SELECT
    b.name                                     AS "Şube",
    SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
             THEN s.total_kurus ELSE 0 END) / 100 AS "Bu Ay (TL)",
    SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now', '-1 month')
             THEN s.total_kurus ELSE 0 END) / 100 AS "Geçen Ay (TL)",
    COUNT(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
               THEN 1 END)                     AS "Bu Ay Satış"
FROM branches b
LEFT JOIN orders o ON o.branch_id = b.id
LEFT JOIN sales  s ON s.order_id = o.id
GROUP BY b.id
ORDER BY "Bu Ay (TL)" DESC;

------------------------------------------------------------------------------
-- R07 | Kritik stok seviyesine düşen ürünler (tedarik uyarısı)
------------------------------------------------------------------------------
SELECT
    b.name                                     AS "Şube",
    p.sku                                      AS "Stok Kodu",
    p.name                                     AS "Ürün",
    i.quantity                                 AS "Mevcut Stok",
    i.reorder_level                            AS "Kritik Seviye",
    (i.reorder_level - i.quantity)             AS "Eksik Miktar",
    sup.name                                   AS "Tedarikçi",
    datetime(i.updated_at)                     AS "Son Güncelleme"
FROM inventory i
JOIN products  p   ON p.id = i.product_id
JOIN branches  b   ON b.id = i.branch_id
LEFT JOIN suppliers sup ON sup.id = p.supplier_id
WHERE i.quantity <= i.reorder_level
ORDER BY (i.reorder_level - i.quantity) DESC, p.name;

------------------------------------------------------------------------------
-- R08 | En kârlı ürünler (birim kâr marjı ve toplam kâr)
------------------------------------------------------------------------------
SELECT
    p.name                                     AS "Ürün",
    c.name                                     AS "Kategori",
    p.price_kurus / 100                        AS "Satış Fiyatı (TL)",
    p.cost_kurus / 100                         AS "Maliyet (TL)",
    (p.price_kurus - p.cost_kurus) / 100       AS "Birim Kâr (TL)",
    ROUND(100.0 * (p.price_kurus - p.cost_kurus) / p.price_kurus, 1) AS "Kâr Marjı (%)",
    COALESCE(SUM(oi.quantity), 0)              AS "Satılan Adet",
    COALESCE(SUM(oi.quantity * (oi.unit_price_kurus - p.cost_kurus)), 0) / 100 AS "Toplam Kâr (TL)"
FROM products p
JOIN categories c ON c.id = p.category_id
LEFT JOIN order_items oi ON oi.product_id = p.id
LEFT JOIN orders o ON o.id = oi.order_id AND o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
GROUP BY p.id
ORDER BY "Toplam Kâr (TL)" DESC
LIMIT 10;

------------------------------------------------------------------------------
-- R09 | Ödeme yöntemi dağılımı (bu ay)
------------------------------------------------------------------------------
SELECT
    CASE pm.method
        WHEN 'CASH'     THEN 'Nakit'
        WHEN 'CARD'     THEN 'Kredi/Banka Kartı'
        WHEN 'TRANSFER' THEN 'Havale/EFT'
        WHEN 'ONLINE'   THEN 'Online Ödeme'
    END                                        AS "Ödeme Yöntemi",
    COUNT(*)                                   AS "İşlem Sayısı",
    SUM(pm.amount_kurus) / 100                 AS "Toplam (TL)",
    ROUND(100.0 * SUM(pm.amount_kurus) /
          (SELECT SUM(amount_kurus) FROM payments
            WHERE strftime('%Y-%m', paid_at) = strftime('%Y-%m', 'now')), 1) AS "Pay (%)"
FROM payments pm
WHERE strftime('%Y-%m', pm.paid_at) = strftime('%Y-%m', 'now')
GROUP BY pm.method
ORDER BY "Toplam (TL)" DESC;

------------------------------------------------------------------------------
-- R10 | Aşısı geciken hayvanlar (son aşı 365 günden eski veya hiç yok)
------------------------------------------------------------------------------
WITH son_asi AS (
    SELECT
        ap.pet_id,
        MAX(ap.scheduled_at) AS son_tarih
    FROM prescriptions pr
    JOIN appointments      ap ON ap.id = pr.appointment_id
    JOIN prescription_items pi ON pi.prescription_id = pr.id
    JOIN products          p  ON p.id = pi.product_id
    JOIN categories        c  ON c.id = p.category_id
    WHERE c.id = 8 OR c.parent_id = 8
    GROUP BY ap.pet_id
)
SELECT
    u.full_name                                AS "Sahip",
    pet.name                                   AS "Hayvan",
    pet.species                                AS "Tür",
    pet.breed                                  AS "Irk",
    COALESCE(date(sa.son_tarih), 'Hiç aşı kaydı yok') AS "Son Aşı",
    CASE
        WHEN sa.son_tarih IS NULL THEN 'Aşı kaydı yok'
        ELSE CAST(julianday('now') - julianday(sa.son_tarih) AS INTEGER) || ' gün geçti'
    END                                        AS "Durum"
FROM pets pet
JOIN users u ON u.id = pet.owner_id
LEFT JOIN son_asi sa ON sa.pet_id = pet.id
WHERE sa.son_tarih IS NULL
   OR julianday('now') - julianday(sa.son_tarih) > 365
ORDER BY sa.son_tarih ASC NULLS FIRST;
