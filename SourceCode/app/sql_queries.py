"""
SQL sorgu kataloğu.

Ödev şablonunun 6. bölümündeki her teknik için belgelenmiş sorgular ve
7. bölümdeki ileri düzey analiz problemleri. Her sorgu:

    id       : numara (arayüzde "No" sütunu)
    title    : sorgu adı
    purpose  : iş problemi / amaç
    technique: kullanılan SQL teknikleri (ödev tablosundaki adlarla)
    category : teknik grubu
    sql      : çalıştırılacak sorgu
    params   : varsa kullanıcıdan alınacak parametreler (dinamik filtreleme)

Sorgular `app.db.fetch_all` üzerinden çalıştırılır; parametreler her zaman
bağlanır (SQL injection'a kapalı).
"""
from __future__ import annotations

from typing import Any



# ---------------------------------------------------------------------------
# SQL yorumlayıcı
# ---------------------------------------------------------------------------
# Her sorgunun başına ne yaptığını anlatan bir blok, gövdesine de satır satır
# açıklama ekler. Böylece arayüzdeki "SQL kodu" alanı ve TumKodlar.sql
# kendi kendini açıklayan bir dokümana dönüşür.
#
# Sözlük: anahtar kelime -> (üst satır yorumu, satır sonu yorumu)
_LINE_HINTS = {
    "SELECT":   ("döndürülecek sütunlar ve hesaplanan alanlar", "hangi bilgiler listelenecek"),
    "FROM":     ("ana tablo", "kayıtların geldiği tablo"),
    "JOIN":     ("ilişkili tabloyu bağla", "aradaki anahtar/yabancı anahtar eşleşmesi"),
    "LEFT JOIN": ("ilişkili tabloyu bağla (eşleşme olmasa da satır kalsın)", "LEFT JOIN: boş taraf NULL döner"),
    "INNER JOIN": ("ilişkili tabloyu bağla (yalnızca eşleşenler)", "INNER JOIN: iki tarafta da kayıt şart"),
    "WHERE":    ("filtre koşulu", "hangi kayıtlar seçilecek"),
    "GROUP BY": ("gruplama", "her grup için tek satır üretilir"),
    "HAVING":   ("grup filtresi", "gruplandıktan sonra eleme"),
    "ORDER BY": ("sıralama", "sonuç sırası"),
    "LIMIT":    ("satır sınırı", "fazla kaydı kırp"),
    "UNION":    ("ikinci sonuç kümesi", "iki sonucu alt alta birleştir"),
    "WITH":     ("geçici sonuç kümesi (CTE)", "alt sorguya isim ver"),
    "INSERT INTO": ("yeni kayıt eklenecek tablo", "INSERT: kayıt oluşturma"),
    "UPDATE":   ("güncellenecek tablo", "UPDATE: mevcut kaydı değiştirme"),
    "DELETE FROM": ("silinecek kayıtların tablosu", "DELETE: kayıt silme"),
}

_DML_NOTES = {
    "INSERT": "Bu ifade yönetim ekranındaki form tarafından çalıştırılır; "
              "SQL panelinden doğrudan çalıştırılamaz.",
    "UPDATE": "Bu ifade yönetim ekranında çalışır; WHERE koşulu kaydı tekilleştirir.",
    "DELETE": "Bu ifade yönetim ekranında çalışır; şartname gereği silme işlemi "
              "yalnızca yetkili formdan yapılır.",
}


def _strip_comments(sql: str) -> str:
    """Teknik sayımı yorumlardan etkilenmesin diye yorumları temizler."""
    out = []
    for line in sql.splitlines():
        code = line.split("--", 1)[0]
        if code.strip():
            out.append(code)
    return "\n".join(out)


def annotate_sql(sql: str, *, title: str, purpose: str, technique: str,
                 qid: int, kind: str = "SELECT",
                 statement: str = "SELECT") -> str:
    """Sorguya açıklayıcı yorumlar ekler.

    · Baş sorgu bloğu: numara, ad, amaç, kullanılan teknik
    · Gövdedeki her üst düzey anahtar kelimenin üstüne ne yaptığını söyleyen yorum
    · DML ifadelerinde nerede çalıştığını belirten ek not
    Satırların girintisi korunur; iç içe (girintili) satırlara dokunulmaz ki
    alt sorgular dağınık görünmesin.
    """
    body = sql.strip("\n")
    # zaten yorum eklenmişse tekrar ekleme
    if body.lstrip().startswith("--"):
        return body

    lines = body.splitlines()
    out = [
        f"-- {'=' * 74}",
        f"-- SORGU {qid} · {title}",
        f"-- {'=' * 74}",
        f"-- Amaç    : {purpose}",
        f"-- Teknik  : {technique}",
        f"-- Tip     : {'SELECT — panelden çalıştırılabilir' if kind == 'SELECT' else statement + ' — yalnızca kod olarak gösterilir (yönetim ekranında çalışır)'}",
    ]
    if kind != "SELECT":
        out.append(f"-- Not     : {_DML_NOTES.get(statement, '')}")

    for raw in lines:
        stripped = raw.strip()
        if not stripped:
            out.append(raw)
            continue

        # yalnızca girintisiz (üst düzey) anahtar kelimeler için yorum ekle
        top_level = raw == raw.lstrip()
        hint = None
        for key in ("LEFT JOIN", "INNER JOIN", "INSERT INTO", "DELETE FROM",
                    "SELECT", "FROM", "JOIN", "WHERE", "GROUP BY", "HAVING",
                    "ORDER BY", "LIMIT", "UNION", "WITH", "UPDATE"):
            if stripped.upper().startswith(key):
                hint = _LINE_HINTS.get(key)
                break

        if hint and top_level:
            indent = raw[:len(raw) - len(raw.lstrip())]
            out.append(f"{indent}-- ↓ {hint[0]}")
        out.append(raw)

    return "\n".join(out)


def q(id: int, title: str, purpose: str, technique: str, category: str,
      sql: str, params: list[dict[str, Any]] | None = None,
      *, kind: str = "SELECT", screen: str | None = None) -> dict:
    """Katalog kaydı üretir.

    kind    : SELECT  -> panelden çalıştırılabilir
              DML     -> yalnızca kod gösterilir (yönetim ekranında çalışır)
    screen  : DML'in gerçekleştiği arayüz ekranı
    """
    return {
        "id": id, "title": title, "purpose": purpose, "technique": technique,
        "category": category,
        "sql": annotate_sql(sql, title=title, purpose=purpose,
                            technique=technique, qid=id, kind=kind,
                            statement=category),
        "params": params or [],
        "kind": kind, "screen": screen,
        "runnable": kind == "SELECT",
    }


QUERIES: list[dict] = [

    # =====================================================================
    # 1) WHERE
    # =====================================================================
    q(1, "Aktif ürünlerin listesi",
      "Satışta olan ürünleri kategorisi ve fiyatıyla listeler.",
      "WHERE, INNER JOIN", "WHERE", """
SELECT p.sku, p.name, c.name AS kategori, p.price_kurus / 100 AS fiyat_tl,
       p.requires_prescription AS receteli
FROM products p
JOIN categories c ON c.id = p.category_id
WHERE p.is_active = 1
ORDER BY p.name
LIMIT 25
"""),

    q(2, "Kritik stoktaki ilaçlar",
      "Stoğu kritik seviyenin altına düşmüş reçeteli ilaç ve aşıları bulur.",
      "WHERE, INNER JOIN", "WHERE", """
SELECT p.name AS urun, b.name AS sube, i.quantity AS stok, i.reorder_level AS kritik
FROM inventory i
JOIN products p ON p.id = i.product_id
JOIN branches b ON b.id = i.branch_id
WHERE p.requires_prescription = 1
  AND i.quantity <= i.reorder_level
ORDER BY i.quantity ASC
"""),

    q(3, "Bugün oluşturulan siparişler",
      "Bugün girilen siparişleri müşteri ve durum bilgisiyle listeler.",
      "WHERE, INNER JOIN", "WHERE", """
SELECT o.order_no, o.order_date, u.full_name AS musteri,
       o.channel AS kanal, o.status AS durum
FROM orders o
JOIN users u ON u.id = o.customer_id
WHERE date(o.order_date) = date('now')
ORDER BY o.order_date DESC
"""),

    q(4, "İptal edilen siparişler",
      "İptal durumundaki siparişleri ve müşterilerini gösterir.",
      "WHERE, INNER JOIN", "WHERE", """
SELECT o.order_no, o.order_date, u.full_name AS musteri,
       b.name AS sube, o.notes
FROM orders o
JOIN users u ON u.id = o.customer_id
JOIN branches b ON b.id = o.branch_id
WHERE o.status = 'CANCELLED'
ORDER BY o.order_date DESC
LIMIT 50
"""),

    q(5, "Kâr marjı %30 üzerindeki ürünler",
      "Satış fiyatına göre kâr marjı yüksek ürünleri bulur (fiyatlandırma kontrolü).",
      "WHERE, aritmetik ifade", "WHERE", """
SELECT p.sku, p.name, p.price_kurus / 100 AS fiyat,
       p.cost_kurus / 100 AS maliyet,
       ROUND(100.0 * (p.price_kurus - p.cost_kurus) / p.price_kurus, 1) AS marj_yuzde
FROM products p
WHERE p.price_kurus > 0
  AND 100.0 * (p.price_kurus - p.cost_kurus) / p.price_kurus >= 30
ORDER BY marj_yuzde DESC
"""),

    # =====================================================================
    # 2) ORDER BY / DISTINCT
    # =====================================================================
    q(6, "En pahalı 10 ürün",
      "Katalogdaki en yüksek fiyatlı ürünleri sıralar.",
      "ORDER BY, INNER JOIN", "ORDER BY", """
SELECT p.name, c.name AS kategori, p.price_kurus / 100 AS fiyat_tl
FROM products p
JOIN categories c ON c.id = p.category_id
ORDER BY p.price_kurus DESC
LIMIT 10
"""),

    q(7, "En uzun süredir kayıtlı müşteriler",
      "Kayıt tarihine göre en eski müşterileri listeler.",
      "ORDER BY", "ORDER BY", """
SELECT full_name, email, city, date(created_at) AS kayit_tarihi
FROM users u
JOIN user_roles ur ON ur.user_id = u.id
JOIN roles r ON r.id = ur.role_id
WHERE r.code = 'customer'
ORDER BY u.created_at ASC
LIMIT 10
"""),

    q(8, "Şubelerin açılış sırası",
      "Şubeleri açılış tarihine göre sıralar.",
      "ORDER BY", "ORDER BY", """
SELECT code, name, city, district, opened_at
FROM branches
ORDER BY opened_at ASC
"""),

    q(9, "Farklı şehirlerdeki müşteriler",
      "Müşterilerin kayıtlı olduğu şehirleri tekrarsız listeler.",
      "DISTINCT", "DISTINCT", """
SELECT DISTINCT city
FROM users u
JOIN user_roles ur ON ur.user_id = u.id
JOIN roles r ON r.id = ur.role_id
WHERE r.code = 'customer' AND city IS NOT NULL
ORDER BY city
"""),

    q(10, "Sipariş veren farklı müşteri sayısı",
      "Sipariş geçmişi olan benzersiz müşterileri sayar.",
      "DISTINCT, COUNT", "DISTINCT", """
SELECT COUNT(DISTINCT customer_id) AS farkli_musteri,
       COUNT(*) AS toplam_siparis
FROM orders
"""),

    q(11, "Her ürünün satıldığı farklı şube sayısı",
      "Ürünlerin kaç ayrı şubede satıldığını gösterir (dağıtım analizi).",
      "DISTINCT, COUNT, INNER JOIN", "DISTINCT", """
SELECT p.name AS urun, COUNT(DISTINCT o.branch_id) AS sube_sayisi
FROM order_items oi
JOIN orders o ON o.id = oi.order_id
JOIN products p ON p.id = oi.product_id
GROUP BY p.id
ORDER BY sube_sayisi DESC, urun
LIMIT 20
"""),

    # =====================================================================
    # 3) LIKE / BETWEEN / IN
    # =====================================================================
    q(12, "Adında 'Royal' geçen ürünler",
      "Marka bazlı arama örneği (LIKE).",
      "LIKE", "LIKE / BETWEEN / IN", """
SELECT sku, name, price_kurus / 100 AS fiyat
FROM products
WHERE name LIKE '%Royal%'
ORDER BY name
"""),

    q(13, "Aşı ve parazit kategorilerindeki ürünler",
      "IN ile çoklu kategori filtresi.",
      "IN, INNER JOIN", "LIKE / BETWEEN / IN", """
SELECT p.name, c.name AS kategori, p.price_kurus / 100 AS fiyat
FROM products p
JOIN categories c ON c.id = p.category_id
WHERE c.id IN (7, 8)
ORDER BY c.name, p.name
"""),

    q(14, "250–600 TL arası ürünler",
      "Fiyat aralığı filtresi (BETWEEN, kuruş cinsinden).",
      "BETWEEN", "LIKE / BETWEEN / IN", """
SELECT name, price_kurus / 100 AS fiyat
FROM products
WHERE price_kurus BETWEEN 25000 AND 60000
ORDER BY price_kurus
"""),

    q(15, "Telefonu 0216 ile başlayan şubeler",
      "LIKE ile başlangıç eşleşmesi.",
      "LIKE", "LIKE / BETWEEN / IN", """
SELECT code, name, phone
FROM branches
WHERE phone LIKE '0216%'
"""),

    q(16, "Belirli tarih aralığındaki siparişler",
      "Son 30 günün siparişleri (BETWEEN ile tarih aralığı).",
      "BETWEEN, INNER JOIN", "LIKE / BETWEEN / IN", """
SELECT o.order_no, date(o.order_date) AS tarih, u.full_name AS musteri
FROM orders o
JOIN users u ON u.id = o.customer_id
WHERE date(o.order_date) BETWEEN date('now', '-30 days') AND date('now')
ORDER BY o.order_date DESC
LIMIT 40
"""),

    # =====================================================================
    # 4) INNER JOIN
    # =====================================================================
    q(17, "Sipariş kalemleri ve ürün bilgisi",
      "Sipariş kalemlerini ürün adıyla birleştirir.",
      "INNER JOIN", "INNER JOIN", """
SELECT o.order_no, p.name AS urun, oi.quantity AS adet,
       oi.unit_price_kurus / 100 AS birim_fiyat
FROM order_items oi
JOIN orders o ON o.id = oi.order_id
JOIN products p ON p.id = oi.product_id
ORDER BY o.order_date DESC
LIMIT 30
"""),

    q(18, "Kasiyer ve şube eşleşmesi",
      "Kasiyerleri bağlı oldukları şube ile listeler.",
      "INNER JOIN", "INNER JOIN", """
SELECT c.employee_no, u.full_name AS kasiyer, b.name AS sube, c.hired_at
FROM cashiers c
JOIN users u ON u.id = c.user_id
JOIN branches b ON b.id = c.branch_id
ORDER BY b.name, u.full_name
"""),

    q(19, "Hayvan ve sahip bilgisi",
      "Kayıtlı hayvanları sahipleriyle eşleştirir.",
      "INNER JOIN", "INNER JOIN", """
SELECT pet.name AS hayvan, pet.species AS tur, pet.breed AS irk,
       u.full_name AS sahip, pet.weight_kg AS kilo
FROM pets pet
JOIN users u ON u.id = pet.owner_id
ORDER BY u.full_name, pet.name
"""),

    q(20, "Ödeme ve satış eşleşmesi",
      "Ödemeleri ilgili fatura numarasıyla listeler.",
      "INNER JOIN", "INNER JOIN", """
SELECT s.invoice_no, pm.method AS yontem,
       pm.amount_kurus / 100 AS tutar, date(pm.paid_at) AS tarih
FROM payments pm
JOIN sales s ON s.id = pm.sale_id
ORDER BY pm.paid_at DESC
LIMIT 30
"""),

    q(21, "Reçete kalemleri ve ilaçlar",
      "Reçetelere yazılan ilaçları muayene bilgisiyle gösterir.",
      "INNER JOIN", "INNER JOIN", """
SELECT pr.id AS recete_no, p.name AS ilac, pi.dose AS doz,
       pi.quantity AS adet, date(pr.issued_at) AS tarih
FROM prescription_items pi
JOIN prescriptions pr ON pr.id = pi.prescription_id
JOIN products p ON p.id = pi.product_id
ORDER BY pr.issued_at DESC
LIMIT 30
"""),

    # =====================================================================
    # 5) LEFT JOIN
    # =====================================================================
    q(22, "Hiç sipariş vermeyen müşteriler",
      "Kayıtlı olup hiç sipariş vermemiş müşterileri bulur (pazarlama hedefi).",
      "LEFT JOIN, WHERE NULL", "LEFT JOIN", """
SELECT u.full_name AS musteri, u.email, u.city, date(u.created_at) AS kayit
FROM users u
JOIN user_roles ur ON ur.user_id = u.id
JOIN roles r ON r.id = ur.role_id
LEFT JOIN orders o ON o.customer_id = u.id
WHERE r.code = 'customer' AND o.id IS NULL
ORDER BY u.full_name
"""),

    q(23, "Hiç satılmayan ürünler",
      "Katalogda olup hiç sipariş almamış ürünler.",
      "LEFT JOIN, WHERE NULL", "LEFT JOIN", """
SELECT p.sku, p.name, c.name AS kategori, p.price_kurus / 100 AS fiyat
FROM products p
JOIN categories c ON c.id = p.category_id
LEFT JOIN order_items oi ON oi.product_id = p.id
WHERE oi.id IS NULL
ORDER BY p.name
"""),

    q(24, "Muayenesi olmayan hayvanlar",
      "Kayıtlı olup hiç muayeneye gelmemiş hayvanlar.",
      "LEFT JOIN, WHERE NULL", "LEFT JOIN", """
SELECT pet.name AS hayvan, pet.species AS tur, u.full_name AS sahip
FROM pets pet
JOIN users u ON u.id = pet.owner_id
LEFT JOIN appointments a ON a.pet_id = pet.id
WHERE a.id IS NULL
ORDER BY sahip, hayvan
"""),

    # =====================================================================
    # 6) Üç veya daha fazla tablo JOIN
    # =====================================================================
    q(25, "Sipariş–ürün–kategori–şube zinciri",
      "Dört tabloyu birleştirerek sipariş bazlı kategori cirosu üretir.",
      "INNER JOIN (4 tablo), GROUP BY, SUM", "3+ TABLO JOIN", """
SELECT b.name AS sube, c.name AS kategori,
       COUNT(DISTINCT o.id) AS siparis,
       SUM(oi.quantity * oi.unit_price_kurus) / 100 AS ciro_tl
FROM orders o
JOIN order_items oi ON oi.order_id = o.id
JOIN products p ON p.id = oi.product_id
JOIN categories c ON c.id = p.category_id
JOIN branches b ON b.id = o.branch_id
WHERE o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
GROUP BY b.id, c.id
ORDER BY ciro_tl DESC
LIMIT 25
"""),

    q(26, "Kasiyer–şube–satış üçlüsü",
      "Kasiyerin hangi şubede ne kadar sattığını üç tablodan üretir.",
      "INNER JOIN (4 tablo), GROUP BY, SUM", "3+ TABLO JOIN", """
SELECT u.full_name AS kasiyer, b.name AS sube,
       COUNT(s.id) AS satis_adedi,
       SUM(s.total_kurus) / 100 AS ciro_tl
FROM cashiers c
JOIN users u ON u.id = c.user_id
JOIN branches b ON b.id = c.branch_id
JOIN orders o ON o.cashier_id = c.id
JOIN sales s ON s.order_id = o.id
GROUP BY c.id
ORDER BY ciro_tl DESC
"""),

    q(27, "Hayvan–muayene–reçete–ilaç zinciri",
      "Bir hayvanın muayene ve reçete geçmişini ilaç adlarıyla çıkarır.",
      "INNER JOIN (4 tablo)", "3+ TABLO JOIN", """
SELECT pet.name AS hayvan, u.full_name AS sahip,
       date(a.scheduled_at) AS muayene_tarihi,
       p.name AS recete_ilaci, pi.dose AS doz
FROM pets pet
JOIN users u ON u.id = pet.owner_id
JOIN appointments a ON a.pet_id = pet.id
JOIN prescriptions pr ON pr.appointment_id = a.id
JOIN prescription_items pi ON pi.prescription_id = pr.id
JOIN products p ON p.id = pi.product_id
ORDER BY a.scheduled_at DESC
LIMIT 30
"""),

    # =====================================================================
    # 7) GROUP BY / HAVING / toplama fonksiyonları
    # =====================================================================
    q(28, "Kategori bazında ürün sayısı ve ortalama fiyat",
      "Kategori başına ürün sayısı, ortalama fiyat ve fiyat aralığı.",
      "GROUP BY, COUNT, AVG, MIN, MAX", "GROUP BY", """
SELECT c.name AS kategori,
       COUNT(*) AS urun_sayisi,
       ROUND(AVG(p.price_kurus) / 100.0, 2) AS ort_fiyat,
       MIN(p.price_kurus) / 100 AS en_dusuk,
       MAX(p.price_kurus) / 100 AS en_yuksek
FROM products p
JOIN categories c ON c.id = p.category_id
GROUP BY c.id
ORDER BY urun_sayisi DESC
"""),

    q(29, "Müşteri bazında toplam harcama",
      "Her müşterinin sipariş sayısı ve toplam harcaması.",
      "GROUP BY, COUNT, SUM", "GROUP BY", """
SELECT u.full_name AS musteri,
       COUNT(DISTINCT o.id) AS siparis,
       SUM(oi.quantity * oi.unit_price_kurus) / 100 AS harcama_tl
FROM orders o
JOIN users u ON u.id = o.customer_id
JOIN order_items oi ON oi.order_id = o.id
WHERE o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
GROUP BY u.id
ORDER BY harcama_tl DESC
LIMIT 15
"""),

    q(30, "Aylık satış trendi",
      "Ay bazında satış adedi ve ciro.",
      "GROUP BY, COUNT, SUM", "GROUP BY", """
SELECT strftime('%Y-%m', s.sale_date) AS ay,
       COUNT(*) AS satis,
       SUM(s.total_kurus) / 100 AS ciro_tl
FROM sales s
GROUP BY ay
ORDER BY ay DESC
"""),

    q(31, "Şube bazında ortalama sepet",
      "Şubelerin ortalama sepet tutarını karşılaştırır.",
      "GROUP BY, AVG", "GROUP BY", """
SELECT b.name AS sube,
       COUNT(s.id) AS satis,
       ROUND(AVG(s.total_kurus) / 100.0, 2) AS ort_sepet_tl
FROM sales s
JOIN orders o ON o.id = s.order_id
JOIN branches b ON b.id = o.branch_id
GROUP BY b.id
ORDER BY ort_sepet_tl DESC
"""),

    q(32, "Ödeme yöntemi dağılımı",
      "Ödemelerin yöntem bazında adet ve tutarı.",
      "GROUP BY, COUNT, SUM", "GROUP BY", """
SELECT pm.method AS yontem, COUNT(*) AS islem,
       SUM(pm.amount_kurus) / 100 AS toplam_tl
FROM payments pm
GROUP BY pm.method
ORDER BY toplam_tl DESC
"""),

    q(33, "10'dan fazla sipariş alan müşteriler",
      "HAVING ile gruplama sonucunu filtreler.",
      "GROUP BY, HAVING, COUNT", "HAVING", """
SELECT u.full_name AS musteri, COUNT(*) AS siparis_sayisi
FROM orders o
JOIN users u ON u.id = o.customer_id
GROUP BY u.id
HAVING COUNT(*) > 10
ORDER BY siparis_sayisi DESC
"""),

    q(34, "Ortalama üstü ciro yapan kategoriler",
      "Kategori cirosu genel ortalamanın üzerinde olanları bulur.",
      "GROUP BY, HAVING, AVG", "HAVING", """
SELECT c.name AS kategori, SUM(oi.quantity * oi.unit_price_kurus) / 100 AS ciro_tl
FROM order_items oi
JOIN products p ON p.id = oi.product_id
JOIN categories c ON c.id = p.category_id
GROUP BY c.id
HAVING SUM(oi.quantity * oi.unit_price_kurus) >
       (SELECT AVG(kategori_ciro) FROM (
            SELECT SUM(oi2.quantity * oi2.unit_price_kurus) AS kategori_ciro
            FROM order_items oi2
            JOIN products p2 ON p2.id = oi2.product_id
            GROUP BY p2.category_id))
ORDER BY ciro_tl DESC
"""),

    q(35, "3'ten fazla ürün çeşidi satan şubeler",
      "Şube başına satılan farklı ürün sayısını HAVING ile filtreler.",
      "GROUP BY, HAVING, COUNT DISTINCT", "HAVING", """
SELECT b.name AS sube, COUNT(DISTINCT oi.product_id) AS urun_cesidi
FROM orders o
JOIN order_items oi ON oi.order_id = o.id
JOIN branches b ON b.id = o.branch_id
GROUP BY b.id
HAVING COUNT(DISTINCT oi.product_id) > 3
ORDER BY urun_cesidi DESC
"""),

    # =====================================================================
    # 8) Alt sorgular (subquery)
    # =====================================================================
    q(36, "Ortalama fiyatın üzerindeki ürünler",
      "Fiyatı katalog ortalamasını aşan ürünler (skaler alt sorgu).",
      "Subquery (skaler)", "SUBQUERY", """
SELECT name, price_kurus / 100 AS fiyat
FROM products
WHERE price_kurus > (SELECT AVG(price_kurus) FROM products)
ORDER BY price_kurus DESC
"""),

    q(37, "Hiç satış yapılmamış şubeler",
      "Sipariş almamış şubeleri alt sorgu ile bulur.",
      "Subquery (NOT IN)", "SUBQUERY", """
SELECT b.code, b.name, b.city
FROM branches b
WHERE b.id NOT IN (SELECT DISTINCT branch_id FROM orders)
"""),

    q(38, "En pahalı ürünün kategorisi",
      "En yüksek fiyatlı ürünün kategorisini alt sorgu ile getirir.",
      "Subquery (IN)", "SUBQUERY", """
SELECT c.name AS kategori, p.name AS urun, p.price_kurus / 100 AS fiyat
FROM products p
JOIN categories c ON c.id = p.category_id
WHERE p.category_id IN (
    SELECT category_id FROM products
    WHERE price_kurus = (SELECT MAX(price_kurus) FROM products)
)
"""),

    q(39, "Ortalama sipariş tutarını aşan siparişler",
      "Sepet tutarı ortalamanın üzerinde olan siparişler.",
      "Subquery (skaler), INNER JOIN", "SUBQUERY", """
SELECT o.order_no, u.full_name AS musteri, s.total_kurus / 100 AS tutar
FROM sales s
JOIN orders o ON o.id = s.order_id
JOIN users u ON u.id = o.customer_id
WHERE s.total_kurus > (SELECT AVG(total_kurus) FROM sales)
ORDER BY s.total_kurus DESC
LIMIT 20
"""),

    q(40, "Reçetesinde aşı olan hayvanlar",
      "Aşı ürünü reçete edilmiş hayvanları alt sorgu ile listeler.",
      "Subquery (IN)", "SUBQUERY", """
SELECT DISTINCT pet.name AS hayvan, u.full_name AS sahip
FROM pets pet
JOIN users u ON u.id = pet.owner_id
WHERE pet.id IN (
    SELECT a.pet_id
    FROM appointments a
    JOIN prescriptions pr ON pr.appointment_id = a.id
    JOIN prescription_items pi ON pi.prescription_id = pr.id
    JOIN products p ON p.id = pi.product_id
    WHERE p.category_id = 8
)
ORDER BY hayvan
"""),

    # =====================================================================
    # 9) Korelasyonlu alt sorgular (correlated)
    # =====================================================================
    q(41, "Her kategorinin en pahalı ürünü",
      "Korelasyonlu alt sorgu ile kategori başına maksimum fiyatlı ürün.",
      "Correlated Subquery", "CORRELATED SUBQUERY", """
SELECT c.name AS kategori, p.name AS urun, p.price_kurus / 100 AS fiyat
FROM products p
JOIN categories c ON c.id = p.category_id
WHERE p.price_kurus = (
    SELECT MAX(p2.price_kurus)
    FROM products p2
    WHERE p2.category_id = p.category_id
)
ORDER BY c.name
"""),

    q(42, "Ortalama üstü harcayan müşteriler",
      "Korelasyonlu alt sorgu: müşteri harcaması kendi şubesi ortalamasının üzerinde mi?",
      "Correlated Subquery", "CORRELATED SUBQUERY", """
SELECT u.full_name AS musteri, b.name AS sube,
       SUM(s.total_kurus) / 100 AS harcama_tl
FROM orders o
JOIN users u ON u.id = o.customer_id
JOIN branches b ON b.id = o.branch_id
JOIN sales s ON s.order_id = o.id
GROUP BY u.id, b.id
HAVING SUM(s.total_kurus) > (
    SELECT AVG(s2.total_kurus)
    FROM sales s2
    JOIN orders o2 ON o2.id = s2.order_id
    WHERE o2.branch_id = b.id
)
ORDER BY harcama_tl DESC
"""),

    # =====================================================================
    # 10) CASE WHEN
    # =====================================================================
    q(43, "Ürünleri fiyat segmentine ayırma",
      "CASE WHEN ile bütçe / orta / premium segmentasyonu.",
      "CASE WHEN", "CASE WHEN", """
SELECT name, price_kurus / 100 AS fiyat,
       CASE
           WHEN price_kurus < 20000 THEN 'Bütçe'
           WHEN price_kurus < 50000 THEN 'Orta'
           ELSE 'Premium'
       END AS segment
FROM products
ORDER BY price_kurus DESC
"""),

    q(44, "Stok durumu sınıflandırması",
      "Stok miktarına göre durum etiketi üretir (kritik / az / yeterli).",
      "CASE WHEN, INNER JOIN", "CASE WHEN", """
SELECT p.name AS urun, b.name AS sube, i.quantity AS stok,
       CASE
           WHEN i.quantity = 0 THEN 'Tükendi'
           WHEN i.quantity <= i.reorder_level THEN 'Kritik'
           WHEN i.quantity <= i.reorder_level * 2 THEN 'Az'
           ELSE 'Yeterli'
       END AS durum
FROM inventory i
JOIN products p ON p.id = i.product_id
JOIN branches b ON b.id = i.branch_id
ORDER BY i.quantity ASC
LIMIT 30
"""),

    q(45, "Sipariş kanalı bazında özet",
      "Online ve mağaza satışlarını CASE WHEN ile yan yana gösterir.",
      "CASE WHEN, SUM, GROUP BY", "CASE WHEN", """
SELECT strftime('%Y-%m', o.order_date) AS ay,
       SUM(CASE WHEN o.channel = 'ONLINE' THEN 1 ELSE 0 END) AS online,
       SUM(CASE WHEN o.channel = 'POS' THEN 1 ELSE 0 END) AS magaza,
       COUNT(*) AS toplam
FROM orders o
GROUP BY ay
ORDER BY ay DESC
"""),

    # =====================================================================
    # 11) View'lar
    # =====================================================================
    q(46, "View: sipariş özeti",
      "v_order_summary görünümünden sipariş bazlı toplamlar.",
      "View", "VIEW", """
SELECT order_no, musteri, sube, status AS durum, kalem_sayisi, toplam_tl
FROM v_order_summary
ORDER BY toplam_tl DESC
LIMIT 20
"""),

    q(47, "View: ürün kârlılık raporu",
      "v_product_profitability görünümünden kâr marjı sıralaması.",
      "View", "VIEW", """
SELECT urun, kategori, fiyat_tl, maliyet_tl, birim_kar_tl, marj_yuzde, satilan_adet
FROM v_product_profitability
ORDER BY toplam_kar_tl DESC
LIMIT 20
"""),

    q(48, "View: müşteri yaşam boyu değeri",
      "v_customer_value görünümünden müşteri değer analizi.",
      "View", "VIEW", """
SELECT musteri, email, siparis_sayisi, toplam_harcama_tl, ilk_siparis, son_siparis
FROM v_customer_value
ORDER BY toplam_harcama_tl DESC
LIMIT 20
"""),

    # =====================================================================
    # 12) İleri düzey analiz problemleri (7. bölüm)
    # =====================================================================
    q(49, "Dönemin en yüksek performanslı ilk 10 kaydı",
      "Son 90 günün en çok ciro yapan 10 müşterisi.",
      "Analiz: ilk 10, GROUP BY, ORDER BY LIMIT", "İLERİ ANALİZ", """
SELECT u.full_name AS musteri,
       COUNT(DISTINCT o.id) AS siparis,
       SUM(oi.quantity * oi.unit_price_kurus) / 100 AS ciro_tl
FROM orders o
JOIN users u ON u.id = o.customer_id
JOIN order_items oi ON oi.order_id = o.id
WHERE date(o.order_date) >= date('now', '-90 days')
GROUP BY u.id
ORDER BY ciro_tl DESC
LIMIT 10
"""),

    q(50, "Kategori ortalamasının üzerindeki ürünler",
      "Her ürünün fiyatını kendi kategorisinin ortalamasıyla karşılaştırır.",
      "Analiz: kategori ortalaması, correlated subquery", "İLERİ ANALİZ", """
SELECT c.name AS kategori, p.name AS urun, p.price_kurus / 100 AS fiyat,
       ROUND((SELECT AVG(p2.price_kurus) FROM products p2
               WHERE p2.category_id = p.category_id) / 100.0, 2) AS kategori_ort
FROM products p
JOIN categories c ON c.id = p.category_id
WHERE p.price_kurus > (SELECT AVG(p2.price_kurus) FROM products p2
                        WHERE p2.category_id = p.category_id)
ORDER BY kategori, fiyat DESC
"""),

    q(51, "Her kategoride en başarılı ilk 3 ürün",
      "Window function (ROW_NUMBER) ile kategori içi ilk 3.",
      "Analiz: ROW_NUMBER, PARTITION BY", "İLERİ ANALİZ", """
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
SELECT kategori, sira, urun, adet, ciro_tl
FROM siralama
WHERE sira <= 3
ORDER BY kategori, sira
"""),

    q(52, "Aylık değişim oranı",
      "Ay bazında cironun bir önceki aya göre yüzde değişimi.",
      "Analiz: window LAG, değişim oranı", "İLERİ ANALİZ", """
WITH aylik AS (
    SELECT strftime('%Y-%m', sale_date) AS ay, SUM(total_kurus) AS ciro
    FROM sales
    GROUP BY ay
)
SELECT ay, ciro / 100 AS ciro_tl,
       LAG(ciro) OVER (ORDER BY ay) / 100 AS onceki_ay,
       ROUND(100.0 * (ciro - LAG(ciro) OVER (ORDER BY ay))
             / NULLIF(LAG(ciro) OVER (ORDER BY ay), 0), 1) AS degisim_yuzde
FROM aylik
ORDER BY ay DESC
"""),

    q(53, "İki dönemin karşılaştırılması",
      "Bu ay ile geçen ayın aynı dönemini yan yana kıyaslar.",
      "Analiz: dönem karşılaştırma, koşullu toplam", "İLERİ ANALİZ", """
SELECT b.name AS sube,
       SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
                THEN s.total_kurus ELSE 0 END) / 100 AS bu_ay,
       SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now', '-1 month')
                 AND CAST(strftime('%d', s.sale_date) AS INTEGER)
                     <= CAST(strftime('%d', 'now') AS INTEGER)
                THEN s.total_kurus ELSE 0 END) / 100 AS gecen_ay_ayni_donem
FROM sales s
JOIN orders o ON o.id = s.order_id
JOIN branches b ON b.id = o.branch_id
GROUP BY b.id
ORDER BY bu_ay DESC
"""),

    q(54, "Bir grubun toplam içindeki payı",
      "Kategori cirosunun genel ciroya oranı (yüzdelik dağılım).",
      "Analiz: toplam payı, alt sorgu", "İLERİ ANALİZ", """
SELECT c.name AS kategori,
       SUM(oi.quantity * oi.unit_price_kurus) / 100 AS ciro_tl,
       ROUND(100.0 * SUM(oi.quantity * oi.unit_price_kurus)
             / (SELECT SUM(quantity * unit_price_kurus) FROM order_items), 1) AS pay_yuzde
FROM order_items oi
JOIN products p ON p.id = oi.product_id
JOIN categories c ON c.id = p.category_id
GROUP BY c.id
ORDER BY ciro_tl DESC
"""),

    q(55, "En sık birlikte alınan ürün çiftleri",
      "Aynı siparişte birlikte satılan ürün ikilileri (market basket).",
      "Analiz: self join, birlikte görülme", "İLERİ ANALİZ", """
SELECT p1.name AS urun_1, p2.name AS urun_2, COUNT(*) AS birlikte
FROM order_items oi1
JOIN order_items oi2 ON oi1.order_id = oi2.order_id AND oi1.product_id < oi2.product_id
JOIN products p1 ON p1.id = oi1.product_id
JOIN products p2 ON p2.id = oi2.product_id
GROUP BY oi1.product_id, oi2.product_id
HAVING COUNT(*) >= 3
ORDER BY birlikte DESC
LIMIT 15
"""),

    q(56, "Eşik değerin altındaki şubeler",
      "Aylık cirosu belirlenen eşiğin altında kalan şubeler.",
      "Analiz: eşik filtresi, HAVING", "İLERİ ANALİZ", """
SELECT b.name AS sube,
       COALESCE(SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
                         THEN s.total_kurus END), 0) / 100 AS bu_ay_ciro
FROM branches b
LEFT JOIN orders o ON o.branch_id = b.id
LEFT JOIN sales s ON s.order_id = o.id
GROUP BY b.id
HAVING COALESCE(SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
                         THEN s.total_kurus END), 0) < 3000000
ORDER BY bu_ay_ciro
"""),

    q(57, "Tekrarlanan kayıt kontrolü",
      "Veri kalitesi: aynı e-posta veya aynı çip numarası birden fazla mı?",
      "Analiz: veri kalitesi, HAVING COUNT>1", "İLERİ ANALİZ", """
SELECT 'email' AS alan, email AS deger, COUNT(*) AS adet
FROM users
GROUP BY email
HAVING COUNT(*) > 1
UNION ALL
SELECT 'microchip', microchip_no, COUNT(*)
FROM pets
WHERE microchip_no IS NOT NULL
GROUP BY microchip_no
HAVING COUNT(*) > 1
"""),

    q(58, "Eksik veri tespiti",
      "Zorunlu olması gereken alanların doluluk oranı.",
      "Analiz: NULL kontrolü, oran", "İLERİ ANALİZ", """
SELECT 'users.phone' AS alan,
       SUM(CASE WHEN phone IS NULL THEN 1 ELSE 0 END) AS eksik,
       COUNT(*) AS toplam,
       ROUND(100.0 * SUM(CASE WHEN phone IS NULL THEN 1 ELSE 0 END) / COUNT(*), 1) AS eksik_yuzde
FROM users
UNION ALL
SELECT 'pets.weight_kg',
       SUM(CASE WHEN weight_kg IS NULL THEN 1 ELSE 0 END), COUNT(*),
       ROUND(100.0 * SUM(CASE WHEN weight_kg IS NULL THEN 1 ELSE 0 END) / COUNT(*), 1)
FROM pets
UNION ALL
SELECT 'appointments.diagnosis',
       SUM(CASE WHEN diagnosis IS NULL THEN 1 ELSE 0 END), COUNT(*),
       ROUND(100.0 * SUM(CASE WHEN diagnosis IS NULL THEN 1 ELSE 0 END) / COUNT(*), 1)
FROM appointments
"""),

    # =====================================================================
    # 13) Dinamik filtreleme (parametreli)
    # =====================================================================
    q(59, "Tarih aralığında sipariş arama",
      "Kullanıcının girdiği tarih aralığında siparişleri getirir (parametreli).",
      "Parametreli sorgu, BETWEEN", "DİNAMİK FİLTRE", """
SELECT o.order_no, date(o.order_date) AS tarih, u.full_name AS musteri,
       o.status AS durum, s.total_kurus / 100 AS tutar
FROM orders o
JOIN users u ON u.id = o.customer_id
LEFT JOIN sales s ON s.order_id = o.id
WHERE date(o.order_date) BETWEEN ? AND ?
ORDER BY o.order_date DESC
LIMIT 100
""",
      params=[
          {"name": "baslangic", "label": "Başlangıç tarihi", "type": "date",
           "default": "2020-01-01"},
          {"name": "bitis", "label": "Bitiş tarihi", "type": "date", "default": "2030-12-31"},
      ]),

    q(60, "Fiyat aralığında ürün arama",
      "Minimum ve maksimum fiyat parametreleriyle ürün filtreler (TL).",
      "Parametreli sorgu, BETWEEN", "DİNAMİK FİLTRE", """
SELECT p.sku, p.name, c.name AS kategori, p.price_kurus / 100 AS fiyat
FROM products p
JOIN categories c ON c.id = p.category_id
WHERE p.price_kurus BETWEEN ? * 100 AND ? * 100
ORDER BY p.price_kurus
""",
      params=[
          {"name": "min_fiyat", "label": "Min fiyat (TL)", "type": "number", "default": "0"},
          {"name": "maks_fiyat", "label": "Maks fiyat (TL)", "type": "number", "default": "2000"},
      ]),

    q(61, "Kategoriye göre ürün listesi",
      "Seçilen kategorideki ürünleri listeler (parametreli).",
      "Parametreli sorgu, INNER JOIN", "DİNAMİK FİLTRE", """
SELECT p.name, p.sku, p.price_kurus / 100 AS fiyat,
       COALESCE((SELECT SUM(quantity) FROM inventory WHERE product_id = p.id), 0) AS toplam_stok
FROM products p
JOIN categories c ON c.id = p.category_id
WHERE c.name = ?
ORDER BY p.name
""",
      params=[{"name": "kategori", "label": "Kategori adı", "type": "text",
               "default": "Kedi Maması"}]),

    q(62, "Müşteri adına göre sipariş arama",
      "Müşteri adında geçen kelimeye göre siparişleri bulur (LIKE, parametreli).",
      "Parametreli sorgu, LIKE", "DİNAMİK FİLTRE", """
SELECT u.full_name AS musteri, o.order_no, date(o.order_date) AS tarih,
       o.status AS durum, s.total_kurus / 100 AS tutar
FROM orders o
JOIN users u ON u.id = o.customer_id
LEFT JOIN sales s ON s.order_id = o.id
WHERE u.full_name LIKE '%' || ? || '%'
ORDER BY o.order_date DESC
LIMIT 50
""",
      params=[{"name": "isim", "label": "Müşteri adı", "type": "text", "default": "Ayşe"}]),

    q(63, "Durum ve kanala göre siparişler",
      "Sipariş durumu ve kanalı birlikte filtreler (parametreli).",
      "Parametreli sorgu, WHERE", "DİNAMİK FİLTRE", """
SELECT o.order_no, date(o.order_date) AS tarih, u.full_name AS musteri,
       o.channel AS kanal, o.status AS durum
FROM orders o
JOIN users u ON u.id = o.customer_id
WHERE o.status = ? AND o.channel = ?
ORDER BY o.order_date DESC
LIMIT 100
""",
      params=[
          {"name": "durum", "label": "Durum", "type": "select",
           "options": ["PAID", "SHIPPED", "COMPLETED", "PENDING", "CANCELLED"],
           "default": "COMPLETED"},
          {"name": "kanal", "label": "Kanal", "type": "select",
           "options": ["ONLINE", "POS"], "default": "ONLINE"},
      ]),

    # =====================================================================
    # 14) Zorunlu raporlar (önceki 10 rapor, numaralandırılmış)
    # =====================================================================
    q(64, "Bu ay en çok satılan ürünler",
      "Ödev sorusu: Bu ay en çok hangi ürün satıldı?",
      "JOIN, GROUP BY, SUM, ORDER BY", "RAPOR", """
SELECT p.sku, p.name AS urun, c.name AS kategori,
       SUM(oi.quantity) AS satilan_adet,
       SUM(oi.quantity * oi.unit_price_kurus) / 100 AS ciro_tl
FROM order_items oi
JOIN orders o ON o.id = oi.order_id
JOIN products p ON p.id = oi.product_id
JOIN categories c ON c.id = p.category_id
WHERE o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
  AND strftime('%Y-%m', o.order_date) = strftime('%Y-%m', 'now')
GROUP BY p.id
ORDER BY satilan_adet DESC, ciro_tl DESC
LIMIT 10
"""),

    q(65, "Bu ay en çok alışveriş yapan müşteriler",
      "Ödev sorusu: Bu ay en çok hangi müşteri alışveriş yaptı?",
      "JOIN, GROUP BY, SUM, COUNT DISTINCT", "RAPOR", """
SELECT u.id AS musteri_no, u.full_name AS musteri, u.email,
       COUNT(DISTINCT o.id) AS siparis_sayisi,
       SUM(oi.quantity * oi.unit_price_kurus) / 100 AS harcama_tl
FROM orders o
JOIN users u ON u.id = o.customer_id
JOIN order_items oi ON oi.order_id = o.id
WHERE o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
  AND strftime('%Y-%m', o.order_date) = strftime('%Y-%m', 'now')
GROUP BY u.id
ORDER BY harcama_tl DESC
LIMIT 10
"""),

    q(66, "Bu ayın satış özeti",
      "Ödev sorusu: Bu ay toplam kaç satış yapıldı?",
      "COUNT, SUM, AVG, ROUND", "RAPOR", """
SELECT COUNT(*) AS satis_adedi,
       SUM(s.total_kurus) / 100 AS toplam_ciro_tl,
       SUM(s.discount_kurus) / 100 AS toplam_indirim_tl,
       ROUND(AVG(s.total_kurus) / 100.0, 2) AS ortalama_sepet_tl,
       COUNT(DISTINCT o.customer_id) AS farkli_musteri
FROM sales s
JOIN orders o ON o.id = s.order_id
WHERE strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
"""),

    q(67, "Kasiyer performansı",
      "Ödev sorusu: Hangi kasiyer en çok satış yaptı?",
      "LEFT JOIN, koşullu SUM (CASE WHEN)", "RAPOR", """
SELECT c.employee_no, u.full_name AS kasiyer, b.name AS sube,
       COUNT(s.id) AS toplam_satis,
       SUM(s.total_kurus) / 100 AS toplam_ciro_tl,
       SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
                THEN 1 ELSE 0 END) AS bu_ay_satis,
       SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
                THEN s.total_kurus ELSE 0 END) / 100 AS bu_ay_ciro_tl
FROM cashiers c
JOIN users u ON u.id = c.user_id
JOIN branches b ON b.id = c.branch_id
LEFT JOIN orders o ON o.cashier_id = c.id
LEFT JOIN sales s ON s.order_id = o.id
GROUP BY c.id
ORDER BY toplam_ciro_tl DESC
"""),

    q(68, "Kategori bazında en çok satılan ürün",
      "Ödev sorusu: Kategori bazında en çok hangi ürün alındı?",
      "Window ROW_NUMBER, PARTITION BY", "RAPOR", """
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
SELECT ust_kategori AS kategori, urun AS en_cok_satan, adet AS toplam_adet
FROM kategori_satislari
WHERE sira = 1
ORDER BY adet DESC
"""),

    q(69, "Şube bazında ciro karşılaştırması",
      "Ek rapor: Bu ay ve geçen ayın aynı dönemi şube bazında.",
      "Koşullu SUM (CASE WHEN), GROUP BY", "RAPOR", """
SELECT b.name AS sube,
       SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now')
                THEN s.total_kurus ELSE 0 END) / 100 AS bu_ay_tl,
       SUM(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now', '-1 month')
                 AND CAST(strftime('%d', s.sale_date) AS INTEGER) <= CAST(strftime('%d', 'now') AS INTEGER)
                THEN s.total_kurus ELSE 0 END) / 100 AS gecen_ay_tl,
       COUNT(CASE WHEN strftime('%Y-%m', s.sale_date) = strftime('%Y-%m', 'now') THEN 1 END) AS bu_ay_satis
FROM branches b
LEFT JOIN orders o ON o.branch_id = b.id
LEFT JOIN sales s ON s.order_id = o.id
GROUP BY b.id
ORDER BY bu_ay_tl DESC
"""),

    q(70, "Kritik stok seviyesindeki ürünler",
      "Ek rapor: tedarik uyarısı listesi.",
      "WHERE, INNER JOIN, türetilmiş sütun", "RAPOR", """
SELECT b.name AS sube, p.sku, p.name AS urun,
       i.quantity AS mevcut_stok, i.reorder_level AS kritik_seviye,
       (i.reorder_level - i.quantity) AS eksik_miktar,
       sup.name AS tedarikci
FROM inventory i
JOIN products p ON p.id = i.product_id
JOIN branches b ON b.id = i.branch_id
LEFT JOIN suppliers sup ON sup.id = p.supplier_id
WHERE i.quantity <= i.reorder_level
ORDER BY eksik_miktar DESC, p.name
"""),

    q(71, "En kârlı ürünler",
      "Ek rapor: birim kâr ve toplam kâr sıralaması.",
      "LEFT JOIN, aritmetik, GROUP BY", "RAPOR", """
SELECT p.name AS urun, c.name AS kategori,
       p.price_kurus / 100 AS fiyat_tl, p.cost_kurus / 100 AS maliyet_tl,
       (p.price_kurus - p.cost_kurus) / 100 AS birim_kar_tl,
       ROUND(100.0 * (p.price_kurus - p.cost_kurus) / p.price_kurus, 1) AS marj_yuzde,
       COALESCE(SUM(oi.quantity), 0) AS satilan_adet,
       COALESCE(SUM(oi.quantity * (oi.unit_price_kurus - p.cost_kurus)), 0) / 100 AS toplam_kar_tl
FROM products p
JOIN categories c ON c.id = p.category_id
LEFT JOIN order_items oi ON oi.product_id = p.id
LEFT JOIN orders o ON o.id = oi.order_id AND o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
GROUP BY p.id
ORDER BY toplam_kar_tl DESC
LIMIT 10
"""),

    q(72, "Ödeme yöntemi dağılımı",
      "Ek rapor: nakit/kart/online oranları.",
      "CASE WHEN, skaler alt sorgu, yüzde", "RAPOR", """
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
FROM payments pm
WHERE strftime('%Y-%m', pm.paid_at) = strftime('%Y-%m', 'now')
GROUP BY pm.method
ORDER BY toplam_tl DESC
"""),

    q(73, "Aşısı geciken hayvanlar",
      "Ek rapor (klinik): son aşısı 365 günden eski veya hiç aşısı olmayanlar.",
      "CTE, LEFT JOIN, julianday tarih farkı", "RAPOR", """
WITH son_asi AS (
    SELECT ap.pet_id, MAX(ap.scheduled_at) AS son_tarih
    FROM prescriptions pr
    JOIN appointments ap ON ap.id = pr.appointment_id
    JOIN prescription_items pi ON pi.prescription_id = pr.id
    JOIN products p ON p.id = pi.product_id
    WHERE p.category_id = 8
    GROUP BY ap.pet_id
)
SELECT u.full_name AS sahip, pet.name AS hayvan, pet.species AS tur, pet.breed AS irk,
       COALESCE(date(sa.son_tarih), 'Hiç aşı kaydı yok') AS son_asi,
       CASE WHEN sa.son_tarih IS NULL THEN 'Aşı kaydı yok'
            ELSE CAST(julianday('now') - julianday(sa.son_tarih) AS INTEGER) || ' gün geçti'
       END AS durum
FROM pets pet
JOIN users u ON u.id = pet.owner_id
LEFT JOIN son_asi sa ON sa.pet_id = pet.id
WHERE sa.son_tarih IS NULL
   OR julianday('now') - julianday(sa.son_tarih) > 365
ORDER BY sa.son_tarih ASC NULLS FIRST
"""),

    # =====================================================================
    # 15) INSERT / UPDATE / DELETE
    #     Ödev şartı: bu komutlar yönetim ekranlarında çalışır, kodları
    #     dokümante edilir. Bu yüzden panelde yalnızca kod gösterilir;
    #     "Çalıştır" butonu bilinçli olarak yoktur (kontrolsüz DML engeli).
    # =====================================================================
    q(74, "INSERT — yeni ürün kaydı",
      "Admin > Ürünler > Yeni ürün ekranında çalışır.",
      "INSERT", "INSERT", """
INSERT INTO products (sku, name, category_id, supplier_id, unit,
                      price_kurus, cost_kurus, requires_prescription, is_active)
VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
""", kind="DML", screen="Yönetim > Ürünler > Yeni ürün"),

    q(75, "INSERT — yeni şube stok satırı",
      "Ürün eklendiğinde her şube için stok satırı açılır (aynı transaction).",
      "INSERT ... SELECT", "INSERT", """
INSERT INTO inventory (product_id, branch_id, quantity, reorder_level)
SELECT ?, id, 0, 15 FROM branches
""", kind="DML", screen="Yönetim > Ürünler > Yeni ürün"),

    q(76, "INSERT — yeni sipariş başlığı",
      "Müşteri siparişi verdiğinde çalışır.",
      "INSERT", "INSERT", """
INSERT INTO orders (order_no, customer_id, branch_id, cashier_id,
                    channel, status, notes)
VALUES (?, ?, ?, NULL, 'ONLINE', 'PAID', ?)
""", kind="DML", screen="Mağaza > Siparişi tamamla"),

    q(77, "INSERT — sipariş kalemleri (toplu)",
      "Sepetteki tüm kalemler tek executemany ile yazılır.",
      "INSERT (toplu)", "INSERT", """
INSERT INTO order_items (order_id, product_id, quantity, unit_price_kurus)
VALUES (?, ?, ?, ?)
-- executemany: sepetteki her kalem için tekrarlanır
""", kind="DML", screen="Mağaza > Siparişi tamamla / POS"),

    q(78, "INSERT — satış ve ödeme kaydı",
      "Sipariş onaylanınca fatura ve ödeme satırı oluşur.",
      "INSERT", "INSERT", """
INSERT INTO sales (order_id, invoice_no, subtotal_kurus, discount_kurus, total_kurus)
VALUES (?, ?, ?, ?, ?);
INSERT INTO payments (sale_id, method, amount_kurus, reference)
VALUES (?, ?, ?, ?)
""", kind="DML", screen="Mağaza > Siparişi tamamla / POS"),

    q(79, "UPDATE — ürün fiyat ve bilgisi güncelleme",
      "Yönetim > Ürünler > Düzenle ekranında çalışır.",
      "UPDATE", "UPDATE", """
UPDATE products
   SET sku = ?, name = ?, category_id = ?, supplier_id = ?, unit = ?,
       price_kurus = ?, cost_kurus = ?, requires_prescription = ?, is_active = ?
 WHERE id = ?
""", kind="DML", screen="Yönetim > Ürünler > Düzenle"),

    q(80, "UPDATE — stok miktarı güncelleme",
      "Yönetim > Stok ekranında miktar ve kritik seviye güncellenir.",
      "UPDATE", "UPDATE", """
UPDATE inventory
   SET quantity = ?, reorder_level = COALESCE(?, reorder_level),
       updated_at = datetime('now')
 WHERE product_id = ? AND branch_id = ?
""", kind="DML", screen="Yönetim > Stok"),

    q(81, "UPDATE — sipariş durumu değiştirme",
      "Yönetim > Sipariş detayı ekranında durum güncellenir.",
      "UPDATE", "UPDATE", """
UPDATE orders SET status = ? WHERE id = ?
""", kind="DML", screen="Yönetim > Sipariş detayı"),

    q(82, "UPDATE — kullanıcıyı pasife alma",
      "Yönetim > Kullanıcılar ekranında hesap durumu ters çevrilir.",
      "UPDATE", "UPDATE", """
UPDATE users SET is_active = 1 - is_active WHERE id = ?
""", kind="DML", screen="Yönetim > Kullanıcılar"),

    q(83, "UPDATE — muayene kaydı",
      "Veteriner ekranında teşhis, not ve ücret kaydedilir.",
      "UPDATE", "UPDATE", """
UPDATE appointments
   SET status = ?, diagnosis = ?, notes = ?, fee_kurus = ?
 WHERE id = ?
""", kind="DML", screen="Veteriner > Muayene"),

    q(84, "DELETE — kategori silme",
      "Yönetim > Kategoriler ekranında çalışır (FK RESTRICT korumalı).",
      "DELETE", "DELETE", """
DELETE FROM categories WHERE id = ?
""", kind="DML", screen="Yönetim > Kategoriler"),

    q(85, "DELETE — ürün silme / pasife alma",
      "Ürün silinir; geçmiş siparişte varsa FK hatası yakalanıp pasife alınır.",
      "DELETE, UPDATE (fallback)", "DELETE", """
DELETE FROM products WHERE id = ?;
-- FOREIGN KEY hatası durumunda:
UPDATE products SET is_active = 0 WHERE id = ?
""", kind="DML", screen="Yönetim > Ürünler > Sil"),

    q(86, "DELETE — sipariş kalemi silme (stok iadesi)",
      "Kalem silindiğinde stok geri eklenir (trigger).",
      "DELETE, trigger", "DELETE", """
DELETE FROM order_items WHERE id = ?;
-- trg_order_items_stock_back trigger'ı stoğu geri ekler
""", kind="DML", screen="Yönetim > Sipariş detayı"),

    q(87, "DELETE — ürünü bir şubeden çıkarma",
      "Şube stok listesinden bir ürünün kaydı kaldırılır (şube kapanışı / "
      "ürün çıkarma). orders/order_items geçmişi etkilenmez (ON DELETE CASCADE "
      "yalnızca bu köprü satırını siler).",
      "DELETE, WHERE", "DELETE", """
DELETE FROM inventory WHERE product_id = ? AND branch_id = ?
""", kind="DML", screen="Yönetim > Stok (ürün çıkarma)"),

    q(88, "DELETE — süresi geçmiş SQL günlüğü",
      "query_log arşivleme: 90 günden eski denetim kayıtları temizlenir.",
      "DELETE, WHERE (tarih koşulu)", "DELETE", """
DELETE FROM query_log
 WHERE executed_at < datetime('now', '-90 days')
""", kind="DML", screen="Bakım betiği (Scripts/archive_log.py)"),
]

QUERIES_BY_ID = {item["id"]: item for item in QUERIES}

#: Ödev tablosundaki teknik kategorileri (arayüzde filtre olarak kullanılır)
CATEGORIES = [
    "WHERE", "ORDER BY", "DISTINCT", "LIKE / BETWEEN / IN", "INNER JOIN",
    "LEFT JOIN", "3+ TABLO JOIN", "GROUP BY", "HAVING", "SUBQUERY",
    "CORRELATED SUBQUERY", "CASE WHEN", "VIEW", "İLERİ ANALİZ",
    "DİNAMİK FİLTRE", "RAPOR",
]


def get_query(query_id: int) -> dict | None:
    return QUERIES_BY_ID.get(query_id)


def stats(conn=None) -> dict:
    """Katalogdaki teknik kapsama özeti (ödev tablosuna karşı denetim).

    Ödev şablonu 6. bölümde her teknik için minimum sayı istiyor. Bu fonksiyon
    katalogu tarayıp gereksinimleri karşılayıp karşılamadığını döndürür.
    """
    required = {
        "INSERT": 5, "UPDATE": 5, "DELETE": 5, "WHERE": 5, "ORDER BY": 3,
        "DISTINCT": 3, "LIKE / BETWEEN / IN": 5, "INNER JOIN": 5, "LEFT JOIN": 3,
        "3+ TABLO JOIN": 3, "GROUP BY": 5, "HAVING": 3,
        "COUNT": 1, "SUM": 1, "AVG": 1, "MIN": 1, "MAX": 1,
        "SUBQUERY": 5, "CORRELATED SUBQUERY": 2, "CASE WHEN": 3, "VIEW": 3,
    }
    found = {key: 0 for key in required}

    for item in QUERIES:
        sql = _strip_comments(item["sql"]).upper()
        tech = item["technique"].upper()
        category = item["category"]

        if item.get("kind") == "DML":
            found[category] = found.get(category, 0) + 1
            continue

        def bump(key, condition):
            if condition:
                found[key] = found.get(key, 0) + 1

        bump("WHERE", "WHERE" in sql)
        bump("ORDER BY", "ORDER BY" in sql)
        bump("DISTINCT", "DISTINCT" in sql)
        bump("LIKE / BETWEEN / IN",
             "LIKE " in sql or "BETWEEN" in sql or " IN (" in sql or " IN(" in sql)
        bump("INNER JOIN",
             "INNER JOIN" in sql or ("JOIN" in sql and "LEFT JOIN" not in sql))
        bump("LEFT JOIN", "LEFT JOIN" in sql)
        bump("3+ TABLO JOIN", sql.count("JOIN") >= 3)
        bump("GROUP BY", "GROUP BY" in sql)
        bump("HAVING", "HAVING" in sql)
        bump("COUNT", "COUNT(" in sql)
        bump("SUM", "SUM(" in sql)
        bump("AVG", "AVG(" in sql)
        bump("MIN", "MIN(" in sql)
        bump("MAX", "MAX(" in sql)
        bump("CASE WHEN", "CASE " in sql)
        bump("SUBQUERY", "SUBQUERY" in tech)
        bump("CORRELATED SUBQUERY", "CORRELATED" in tech)
        bump("VIEW", "VIEW" in tech)

    rows = []
    for key, minimum in required.items():
        achieved = found.get(key, 0)
        rows.append({
            "technique": key, "required": minimum, "found": achieved,
            "ok": achieved >= minimum,
        })
    return {"rows": rows, "all_ok": all(r["ok"] for r in rows)}
