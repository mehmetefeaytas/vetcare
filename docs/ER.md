# VetCare — Veritabanı Tasarım Dokümanı

**Proje:** Veteriner Klinik & Pet Shop Satış / Sipariş Yönetim Sistemi
**DBMS:** SQLite 3 (standart SQL; PostgreSQL'e taşınabilir)
**Ders:** Veritabanı Yönetim Sistemleri

---

## 1. Tasarımın amacı

Tek bir sistemde iki iş süreci birleştirildi:

1. **Ticari süreç** — ürün kataloğu, şube stoğu, sipariş, satış, ödeme.
2. **Klinik süreç** — hayvan kaydı, muayene randevusu, reçete.

Bu iki süreç aynı `products`, `users` ve `branches` tablolarını paylaşır. Örneğin
muayenede yazılan ilaç bir `products` kaydıdır; aynı ürün satışta da kullanılır ve
şube stoğundan düşer. Bu yüzden model, ayrı iki veritabanı yerine tek ve tutarlı bir
şema olarak tasarlandı.

---

## 2. ER diyagramı

```mermaid
erDiagram
    ROLES ||--o{ USER_ROLES : "atanır"
    USERS ||--o{ USER_ROLES : "sahip"
    USERS ||--o| CASHIERS : "1-1 kasiyer profili"
    BRANCHES ||--o{ CASHIERS : "çalışır"
    BRANCHES ||--o{ ORDERS : "düzenlenir"
    BRANCHES ||--o{ APPOINTMENTS : "yapılır"
    BRANCHES ||--o{ INVENTORY : "stoklar"

    CATEGORIES ||--o{ CATEGORIES : "alt kategori"
    CATEGORIES ||--o{ PRODUCTS : "sınıflandırır"

    SUPPLIERS ||--o{ PRODUCTS : "ana tedarikçi"
    PRODUCTS ||--o{ PRODUCT_SUPPLIERS : "tedarik"
    SUPPLIERS ||--o{ PRODUCT_SUPPLIERS : "sağlar"

    PRODUCTS ||--o{ INVENTORY : "şube stoğu"
    PRODUCTS ||--o{ ORDER_ITEMS : "satılır"
    PRODUCTS ||--o{ PRESCRIPTION_ITEMS : "reçetelenir"

    USERS ||--o{ PETS : "sahip olur"
    PETS ||--o{ APPOINTMENTS : "muayene"
    USERS ||--o{ APPOINTMENTS : "hekim"
    APPOINTMENTS ||--o| PRESCRIPTIONS : "1-1 reçete"
    PRESCRIPTIONS ||--o{ PRESCRIPTION_ITEMS : "içerir"

    USERS ||--o{ ORDERS : "sipariş verir"
    CASHIERS ||--o{ ORDERS : "kaydeder"
    ORDERS ||--o{ ORDER_ITEMS : "kalem"
    ORDERS ||--o| SALES : "1-1 fatura"
    SALES ||--o{ PAYMENTS : "ödenir"

    ROLES {
        int id PK
        text code UK
        text name
    }
    USERS {
        int id PK
        text email UK
        text password_hash
        text full_name
        text phone
        text city
        int is_active
        text created_at
    }
    USER_ROLES {
        int user_id FK
        int role_id FK
    }
    BRANCHES {
        int id PK
        text code UK
        text name
        text city
        text district
        text address
        text phone
        text opened_at
    }
    CASHIERS {
        int id PK
        int user_id FK,UK
        int branch_id FK
        text employee_no UK
        text hired_at
        int is_active
    }
    CATEGORIES {
        int id PK
        text name UK
        int parent_id FK
        text description
    }
    SUPPLIERS {
        int id PK
        text name UK
        text contact_name
        text phone
        text email
        text city
        text tax_no
    }
    PRODUCTS {
        int id PK
        text sku UK
        text name
        int category_id FK
        int supplier_id FK
        text unit
        int price_kurus
        int cost_kurus
        int requires_prescription
        int is_active
        text created_at
    }
    PRODUCT_SUPPLIERS {
        int product_id FK
        int supplier_id FK
        int supply_price
        int lead_time_days
        int is_primary
    }
    INVENTORY {
        int product_id FK
        int branch_id FK
        int quantity
        int reorder_level
        text updated_at
    }
    PETS {
        int id PK
        int owner_id FK
        text name
        text species
        text breed
        text birth_date
        real weight_kg
        text gender
        text microchip_no UK
        text notes
        text created_at
    }
    APPOINTMENTS {
        int id PK
        int pet_id FK
        int vet_id FK
        int branch_id FK
        text scheduled_at
        text status
        text reason
        text diagnosis
        text notes
        int fee_kurus
    }
    PRESCRIPTIONS {
        int id PK
        int appointment_id FK,UK
        text issued_at
        text notes
    }
    PRESCRIPTION_ITEMS {
        int id PK
        int prescription_id FK
        int product_id FK
        text dose
        int quantity
    }
    ORDERS {
        int id PK
        text order_no UK
        int customer_id FK
        int branch_id FK
        int cashier_id FK
        text channel
        text status
        text order_date
        text notes
    }
    ORDER_ITEMS {
        int id PK
        int order_id FK
        int product_id FK
        int quantity
        int unit_price_kurus
    }
    SALES {
        int id PK
        int order_id FK,UK
        text invoice_no UK
        text sale_date
        int subtotal_kurus
        int discount_kurus
        int total_kurus
    }
    PAYMENTS {
        int id PK
        int sale_id FK
        text method
        int amount_kurus
        text paid_at
        text reference
    }
    QUERY_LOG {
        int id PK
        int user_id FK
        text user_email
        text role_code
        text page
        text statement_type
        text sql_text
        text params_json
        int row_count
        real duration_ms
        text executed_at
    }
```

---

## 3. Tablolar ve ilişki tipleri

**Toplam 20 tablo + 5 view + 3 trigger.** (Ödevde istenen alt sınır 10 tablo.)

### 3.1 1-1 ilişkiler

| İlişki | Neden 1-1 |
|---|---|
| `users` ↔ `cashiers` | Kasiyer profili olmayan kullanıcılar var (müşteri, hekim). Profil açılınca tek satır. `cashiers.user_id` **UNIQUE**. |
| `orders` ↔ `sales` | Sipariş her zaman satışa dönüşmez (iptal/bekleyen). Satışa dönüşünce tek fatura. `sales.order_id` **UNIQUE**. |
| `appointments` ↔ `prescriptions` | Her muayene reçete üretmez, üretirse tek reçete. `prescriptions.appointment_id` **UNIQUE**. |

### 3.2 1-N ilişkiler

`categories → categories` (öz-referans, 2 seviye hiyerarşi), `categories → products`,
`users → pets`, `users → orders`, `branches → cashiers`, `branches → orders`,
`branches → appointments`, `orders → order_items`, `sales → payments`,
`pets → appointments`, `users → appointments` (hekim), `prescriptions → prescription_items`.

### 3.3 N-N ilişkiler

| İlişki | Köprü tablo | Köprüde taşınan özellik |
|---|---|---|
| `users` ↔ `roles` | `user_roles` | — (saf çoktan-çoğa). Bir kullanıcı aynı anda hem admin hem hekim olabilir. |
| `orders` ↔ `products` | `order_items` | `quantity`, `unit_price_kurus` (fiyat sipariş anında dondurulur) |
| `products` ↔ `suppliers` | `product_suppliers` | `supply_price`, `lead_time_days`, `is_primary` |
| `products` ↔ `branches` | `inventory` | `quantity`, `reorder_level` |
| `prescriptions` ↔ `products` | `prescription_items` | `dose`, `quantity` |

> `order_items.unit_price_kurus` bilinçli bir karardır: ürün fiyatı sonradan
> değişse bile geçmiş siparişlerin tutarı bozulmaz. Aynı mantık `sales` tablosunda
> ara toplam / indirim / genel toplam olarak da saklanır.

---

## 4. Kısıtlar (constraint) ve iş kuralları

| Kısıt | Amaç |
|---|---|
| `users.email UNIQUE` | Aynı e-posta ile iki hesap açılamaz. |
| `products.sku UNIQUE` | Stok kodu tekil. |
| `inventory.quantity CHECK (quantity >= 0)` | Stok eksiye düşemez. |
| `orders.CHECK (channel='ONLINE' AND cashier_id IS NULL) OR (channel='POS' AND cashier_id IS NOT NULL)` | Online siparişte kasiyer yoktur; POS satışında kasiyer zorunludur. |
| `sales.CHECK (total = subtotal - discount)` | Fatura matematiği tutarlı olmalı. |
| `payments.amount_kurus CHECK (> 0)` | Sıfır/negatif ödeme yok. |
| `products.price_kurus`, `cost_kurus >= 0` | Negatif fiyat yok. |
| `pets.species CHECK` | Tür kapalı liste. |
| `pets.microchip_no UNIQUE` | Çip numarası tekil. |
| `appointments.status CHECK` | Durumlar: SCHEDULED / COMPLETED / CANCELLED / NO_SHOW. |
| `order_items.UNIQUE (order_id, product_id)` | Aynı ürün tek siparişte tek satırda toplanır. |
| `ON DELETE RESTRICT` (products, categories, orders) | Geçmiş satışı olan ürün/kategori silinemez → veri kaybı engellenir. |
| `ON DELETE CASCADE` (order_items, payments, pets, user_roles) | Ana kayıt silinince bağımlı kayıtlar temizlenir. |

---

## 5. Para birimi kararı

Tüm parasal alanlar **kuruş cinsinden INTEGER** olarak saklanır:

```
44900  →  449,00 TL
```

**Neden?** `REAL/FLOAT` ile 0.1 + 0.2 = 0.30000000000000004 sorunu raporlarda
kuruş farklarına yol açar. `INTEGER` ile toplama/çarpma tam sayı aritmetiğidir,
sonuç kesindir. Gösterimde `app/__init__.py:money()` filtresi 100'e bölüp
Türkçe biçime çevirir.

---

## 6. Stok yönetimi: neden trigger?

Sipariş kalemi eklendiğinde stok düşürmenin iki yolu var:

1. **Uygulama kodu:** `INSERT order_items` → `UPDATE inventory SET quantity = quantity - ?`
2. **Veritabanı trigger'ı:** aynı işi DBMS yapar.

Trigger seçildi, çünkü stok tutarlılığı **iş kuralıdır**, uygulama detayı değildir.
Bugün web arayüzü, yarın mobil uygulama veya doğrudan SQL ile veri giren biri
olsa bile stok doğru güncellenir. `inventory.quantity CHECK (>= 0)` ile birleşince
"stoktan fazla satış" veritabanı seviyesinde imkânsız hale gelir.

```sql
CREATE TRIGGER trg_order_items_stock
AFTER INSERT ON order_items
BEGIN
    UPDATE inventory
       SET quantity = quantity - NEW.quantity
     WHERE product_id = NEW.product_id
       AND branch_id  = (SELECT branch_id FROM orders WHERE id = NEW.order_id);
END;
```

Silme için ters trigger (`trg_order_items_stock_back`) stoğu geri ekler.

---

## 7. `query_log` — ödevin özel gereksinimi

Hocanın "yaptığınız sorguları ve komutları görmek istiyorum" isteği iki katmanda
karşılandı:

1. **Statik dosyalar:** `sql/01_schema.sql` (DDL), `sql/02_seed_reference.sql`,
   `sql/03_reports.sql` (10 rapor sorgusu). Bunlar okunabilir, yorumlu, sıralı.
2. **Dinamik kayıt:** Çalışan uygulamanın **her** SQL ifadesi `query_log` tablosuna
   yazılır.

`app/db.py` içindeki `fetch_all / fetch_one / execute / execute_many` fonksiyonları
tek kapıdır (single choke point). Hiçbir route doğrudan `conn.execute` çağırmaz.

Loglanan alanlar:

| Alan | İçerik |
|---|---|
| `user_id`, `user_email`, `role_code` | İfadeyi çalıştıran kişi ve rolü |
| `page` | Kaynak sayfa etiketi (`shop.my_orders`, `report.r01_...`) |
| `statement_type` | SELECT / INSERT / UPDATE / DELETE |
| `sql_text` | Tam SQL |
| `params_json` | Bağlanan parametreler (JSON) |
| `row_count`, `duration_ms` | Etkilenen satır, çalışma süresi |
| `executed_at` | Zaman damgası |

**Güvenlik detayı:** Şifre içeren ifadelerde `params_json` alanına `"***"` yazılır
(`_SENSITIVE = re.compile(r"password", re.IGNORECASE)`). Böylece log dosyası
sızsa bile şifre/hash açığa çıkmaz.

**Sonsuz döngü koruması:** `_log()` fonksiyonu `INSERT INTO query_log` ile başlayan
ifadeleri loglamaz.

---

## 8. İndeksleme kararları

| İndeks | Gerekçe |
|---|---|
| `orders(order_date)`, `sales(sale_date)` | "Bu ay" raporları tarih aralığı tarar. |
| `orders(customer_id)` | Müşterinin kendi siparişleri (sahiplik filtresi). |
| `orders(branch_id)`, `cashiers(branch_id)` | Şube bazlı raporlar. |
| `order_items(order_id)`, `order_items(product_id)` | Sipariş detayı ve ürün satış toplamları. |
| `products(category_id)`, `products(is_active)` | Katalog filtreleme. |
| `pets(owner_id)` | Sahibin hayvan listesi. |
| `appointments(pet_id)`, `appointments(scheduled_at)` | Aşı geçmişi ve randevu listesi. |
| `query_log(executed_at)`, `query_log(user_id)` | SQL günlüğü filtreleme. |

`categories.parent_id` ve `payments(sale_id)` da indekslidir.

---

## 9. Denormalize edilmiş alanlar ve gerekçeleri

| Alan | Normalizasyon ihlali mi? | Gerekçe |
|---|---|---|
| `order_items.unit_price_kurus` | Evet (products.price ile türetilebilir) | Tarihsel doğruluk: fiyat değişince geçmiş sipariş bozulmamalı. |
| `sales.subtotal_kurus / total_kurus` | Evet | Fatura, kesildiği andaki tutarı taşımalı. |
| `orders.status` | Hayır | İş akışı durumu; `sales` varlığından türetmek her sorguda JOIN gerektirir. |
| `v_order_totals` (VIEW) | — | Sipariş toplamlarını tekrar tekrar hesaplamamak için sanal tablo; fiziksel veri tutmaz. |

---

## 10. Ölçek ve performans notları

- 57 ürün, 29 kullanıcı, 320 sipariş, 963 sipariş kalemi, 279 satış, 337 ödeme,
  25 hayvan, 86 randevu, 62 reçete ile test edildi.
- 10 raporun tamamı 10 ms altında yanıt veriyor (SQLite, yerel disk).
- `query_log` büyüdükçe arşivleme stratejisi: `executed_at < date('now','-90 days')`
  kayıtlarını ayrı tabloya taşımak yeterli; mevcut indeksler bunu destekler.
- PostgreSQL'e geçişte değişecek tek şey: `AUTOINCREMENT` → `GENERATED ALWAYS AS IDENTITY`,
  `strftime('%Y-%m', …)` → `to_char(…, 'YYYY-MM')`, `datetime('now')` → `now()`.
  Tablo yapısı ve ilişkiler aynı kalır.
