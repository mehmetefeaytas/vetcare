# VetCare — Proje Raporu

**Konu:** Veri Tabanı Tabanlı Satış ve Sipariş Yönetim Sistemi
**Konsept:** Veteriner klinik + pet shop (ilaç satışı, hayvan kayıtları, reçete)
**Teknoloji:** SQLite 3 · Python 3.12 · Flask 3 · Bootstrap 5
**Şema:** 19 tablo, 1 view, 3 trigger, 5 N-N köprü tablosu

---

## 1. Neden veterinerlik konsepti?

Ödevde verilen beş konu başlığı (kütüphane, restoran, otel, kargo, öğrenci işleri)
birbirine benzer şemalar üretiyor: bir ana varlık, birkaç ilişkili tablo, sipariş
benzeri bir işlem tablosu. Veterinerlik konsepti aynı ödev gereksinimlerini
**karşıladığı gibi** modele iki ayrı iş alanı katıyor:

1. **Perakende satış** — ürün, kategori, stok, sipariş, satış, ödeme.
2. **Klinik** — hayvan, muayene randevusu, reçete.

Bu ikisinin kesişimi gerçek bir iş kuralı doğuruyor: **reçeteli ilaç**. Bir ilaç
hem satılan bir üründür (`products`) hem reçeteye yazılan bir kalemdir
(`prescription_items`). Aynı ürün stoktan düşer, aynı ürün "Bu ay en çok satılan
ürün" raporunda görünür. Bu yüzden şema, birbirinden kopuk iki modül değil,
tek bir tutarlı model.

Ayrıca model, ödevde istenen üç ilişki tipinin (1-1, 1-N, N-N) her birini
**birden fazla yerde** kullanıyor — hangi ilişki tipinin nerede ve neden
kullanıldığını savunmak kolay.

---

## 2. Tasarım kararları

### 2.1 Rol yönetimi: N-N ile çoklu rol

Başlangıçta `users.role` sütunu tek bir metin alanı olarak düşünüldü. Sonra şu
senaryo ortaya çıktı: bir veteriner hekim aynı zamanda klinik müdürü olabilir,
yani hem `vet` hem `admin`. Tek sütun bunu ifade edemez. Bu yüzden `roles` kataloğu
ve `user_roles` köprü tablosu kullanıldı.

Sonuç: `g.roles` bir **liste**. Yetki kontrolü `set(codes) & set(g.roles)` ile
yapılıyor, yani "en az bir rol yeterli" mantığı. Yeni bir rol eklemek tek INSERT.

### 2.2 Kasiyer profili: 1-1 ilişki ile ayrı tablo

`cashiers` tablosu `users` ile 1-1 bağlı (`user_id UNIQUE`). Neden `users`
tablosuna `employee_no` ve `branch_id` eklemedik?

- Müşteri ve hekim kayıtlarında bu iki alan **her zaman NULL** olurdu (seyrek sütun).
- Kasiyerin şubesi değişebilir; bu bir profil özelliği, kimlik özelliği değil.
- `ON DELETE CASCADE` ile kullanıcı silinince profil de gider, yetim satır kalmaz.

### 2.3 Sipariş → Satış dönüşümü: 1-1 ve ayrı tablo

`orders` ve `sales` ayrı tutuldu çünkü:

- Her sipariş satışa dönüşmez (iptal, bekleyen, kargoda).
- Satışın kendi kimliği var: **fatura numarası**. Fatura numarası sıralı ve
  tekil olmalı; sipariş numarasından bağımsız üretilir.
- `sales.total_kurus` üzerinde `CHECK (total = subtotal - discount)` kısıtı var —
  bu kural sipariş aşamasında anlamsız (henüz ödeme yok), satış aşamasında kritik.

### 2.4 Ödeme: 1-N ile parçalı ödeme

Bir satış tek ödeme ile kapanmak zorunda değil. 500 TL'lik sepetin 200 TL'si nakit,
300 TL'si kart olabilir. `payments` tablosu `sales` ile 1-N ilişkili ve her satır
ayrı yöntem/tutar taşıyor. Bu, gerçek POS davranışını modelliyor.

Rapor R09 (ödeme yöntemi dağılımı) doğrudan bu tablodan besleniyor; tek ödeme
varsayılsaydı parçalı ödemeler yanlış sayılırdı.

### 2.5 Para birimi: INTEGER kuruş

`REAL` yerine `INTEGER` (kuruş) kullanıldı. Gerekçe:

```
>>> 0.1 + 0.2
0.30000000000000004
```

Rapor toplamlarında bu hata kuruş farkına dönüşür. `44900` (kuruş) değerinde
toplama/çarpma tam sayı aritmetiğidir; 100'e bölme yalnızca gösterimde yapılır.

### 2.6 Stok: trigger + CHECK

Stok düşürme işi uygulama koduna bırakılsaydı, POS ekranından yapılan satış ile
web'den yapılan satışın ayrı kod yolları olurdu ve biri unutulabilirdi. Trigger
ile kural veritabanında: `order_items`'a her INSERT stoktan düşer. `inventory`
üzerindeki `CHECK (quantity >= 0)` ile stok eksiye inemez — bu ikisi birlikte
"stoktan fazla satış" ihtimalini sıfırlıyor.

Testte doğrulandı: 5000 stoklu üründen 5001 adet satılmaya çalışıldığında
`CHECK constraint failed: quantity >= 0` hatası alınıyor ve tüm transaction
geri alınıyor.

### 2.7 Kategori hiyerarşisi: öz-referans

`categories.parent_id → categories.id` ile 2 seviyeli hiyerarşi kuruldu:
`Mama → Kedi Maması`, `İlaç → Antibiyotik`, `Bakım & Hijyen → Kedi Kumu`.

Rapor R05 bu hiyerarşiyi kullanıyor: satışları **üst kategoriye** yuvarlayıp her
üst kategori içinde `ROW_NUMBER() OVER (PARTITION BY …)` ile en çok satan ürünü
buluyor. Ödevdeki "en çok süt ürünü tüketen müşteri" sorusunun kategori bazlı
karşılığı bu.

---

## 3. Karşılaşılan sorunlar ve çözümleri

### Sorun 1 — Şema yeniden oluşturulurken FK hatası

`python scripts/init_db.py --force` ikinci kez çalıştırıldığında
`FOREIGN KEY constraint failed` hatası alındı.

**Neden:** `categories` tablosu kendine referans veriyor (`parent_id`).
`DROP TABLE` sırasında SQLite, FK denetimi açıkken alt kategorileri olan bir
üst kategoriyi silmeye çalışınca kısıt ihlali bildiriyor.

**Çözüm:** `01_schema.sql` başında `PRAGMA foreign_keys = OFF`, tüm DROP'lardan
sonra `PRAGMA foreign_keys = ON`. Yeniden oluşturma bir bakım işlemidir; bu süre
boyunca bütünlük denetimini kapatmak doğru davranış.

### Sorun 2 — Seed sırasında stok 0'ın altına indi

320 sipariş üretilirken trigger doğru çalıştı ve stokları tüketti;
`CHECK (quantity >= 0)` ihlal edildi.

**Çözüm:** Seed sırasında geçici olarak `UPDATE inventory SET quantity = 5000`
yapıldı, siparişler üretildikten sonra gerçekçi stok seviyeleri
`_fix_inventory()` ile geri yazıldı. Bu, üretim verisi ile test verisi arasındaki
farkı açıkça gösteren bir çözüm: gerçek sistemde böyle bir toplu müdahale yapılmaz.

### Sorun 3 — Sayfa yüklemesinde 3 sorgu tekrarı

Her istekte `load_logged_in_user()` kullanıcıyı ve rollerini yeniden çekiyordu.
Bu sorgular `query_log`'u doldurup gerçek iş sorgularını gölgeliyordu
(sayfa başına 2 oturum sorgusu × yüzlerce istek).

**Çözümleri:**
1. SQL günlüğü ekranına "Oturum sorguları" filtresi eklendi; `auth.session%`
   sayfa etiketleri varsayılan olarak gizli.
2. Kullanıcı ipucu (`g._user_hint`) ile oturum sorguları da doğru kişiye
   atfedildi — önceden bu kayıtlar "anonim" görünüyordu.

### Sorun 4 — Başka müşterinin siparişine erişim

İlk sürümde `/siparislerim/<id>` yalnızca `order_id` ile sorguluyordu. Müşteri
URL'deki id'yi değiştirerek başkasının siparişini görebilirdi.

**Çözüm:** Sorguya sahiplik koşulu eklendi:

```sql
WHERE o.id = ? AND o.customer_id = ?
```

Eşleşme yoksa 404 döner (403 değil — siparişin varlığını sızdırmamak için).
Smoke testte bu senaryo otomatik doğrulanıyor.

### Sorun 5 — Şifrelerin log'a sızması

Login sorgusu parametre olarak e-posta taşıyor; kayıt sorgusu ise **hash** taşıyor.
Log tablosunda parametreler JSON olarak yazıldığı için hash'ler görünür hale gelmişti.

**Çözüm:** `_log()` içinde SQL metni `password` kelimesi içeriyorsa parametreler
`"***"` olarak maskeleniyor. Düz metin şifre hiçbir zaman veritabanına yazılmıyor
(`generate_password_hash`, scrypt).

### Sorun 6 — Kategori filtresi alt kategorileri kapsamıyordu

"Mama" filtresine tıklanınca 0 ürün görünüyordu çünkü ürünler `Kedi Maması` gibi
alt kategorilere bağlıydı.

**Çözüm:** Sorguya `OR c.parent_id = ?` eklendi; kategori sayacı da alt
kategorileri toplayacak şekilde düzeltildi (ilişkili alt sorgu).

---

## 4. Güvenlik

| Gereksinim | Nasıl karşılandı |
|---|---|
| **SQL injection** | Tüm sorgular parametreli (`?` placeholder). Hiçbir yerde f-string ile SQL birleştirme yok. `db.py` tek erişim kapısı. |
| **Şifre saklama** | `werkzeug.security.generate_password_hash` (scrypt). Doğrulama `check_password_hash`. Düz metin yok. |
| **Rol bazlı yetkilendirme** | `@role_required("admin")` dekoratörü; oturum rolleri her istekte DB'den. |
| **Sahiplik kontrolü** | Müşteri sorgularında `WHERE customer_id = ?`; başkasının kaydı 404. |
| **Kullanıcı enumerasyonu** | Login'de "kullanıcı yok" ve "şifre yanlış" aynı mesajı verir. |
| **Brute-force** | 5 hatalı denemede 30 saniye kilit (`session["locked_until"]`). |
| **Şifre log sızıntısı** | `query_log`'da `password` içeren parametreler `***`. |
| **XSS** | Jinja2 otomatik kaçış (autoescape) açık; kullanıcı girdisi `|safe` ile basılmıyor. |
| **Yetkisiz rota** | Admin/POS/vet rotaları dekoratörle korunuyor; smoke testte doğrulandı. |
| **CSRF** | Oturum çerezleri `HttpOnly`; tüm durum değiştiren işlemler POST. *(Ek iyileştirme: Flask-WTF.)* |

---

## 5. Raporlama sorguları

| Kod | Rapor | Kullanılan SQL tekniği |
|---|---|---|
| R01 | Bu ay en çok satılan ürün | `JOIN` + `SUM` + `strftime` + `ORDER BY` |
| R02 | Bu ay en çok alışveriş yapan müşteri | `COUNT(DISTINCT)` + alt toplam |
| R03 | Bu ayın satış özeti | `COUNT`, `SUM`, `AVG`, `ROUND` — tek satır |
| R04 | Kasiyer performansı | `LEFT JOIN` + koşullu `SUM(CASE WHEN …)` |
| R05 | Kategori bazında en çok satan | `CTE` + `ROW_NUMBER() OVER (PARTITION BY …)` |
| R06 | Şube ciro karşılaştırması | Koşullu toplam + geçen ay karşılaştırması |
| R07 | Kritik stok | `WHERE quantity <= reorder_level` + türetilmiş eksik miktar |
| R08 | En kârlı ürünler | Marj hesabı + `LEFT JOIN` ile satış toplamı |
| R09 | Ödeme yöntemi dağılımı | `CASE` + yüzde için skaler alt sorgu |
| R10 | Aşısı geciken hayvanlar | `CTE` + `LEFT JOIN` + `julianday` tarih farkı |

Hiçbir raporda sabit değer yok: "bu ay" `strftime('%Y-%m','now')` ile dinamik
hesaplanıyor, tüm sayılar `SUM/COUNT/AVG` ile üretiliyor.

---

## 6. Test ve doğrulama

`scripts/smoke_test.py` — Flask test istemcisiyle 70 kontrol:

- Anonim erişim (5 kontrol)
- Müşteri akışı: giriş, sepete ekleme, sipariş, sahiplik ihlali (10)
- Admin paneli: 15 sayfa + 10 rapor + 10 CSV + ürün CRUD + stok güncelleme (41)
- Kasiyer POS: sepet, satış, yetki reddi (5)
- Veteriner: randevu listesi ve detayı (2)
- SQL günlüğü: kayıt sayısı, tip dağılımı, maskeleme, sayfa etiketi (5)

```
Sonuç: 70 geçti, 0 başarısız
```

`scripts/verify.py` — 41 kontrol, ödev gereksinimlerini ve veri bütünlüğünü
doğrular: minimum veri sayıları, üç ilişki tipinin kurulu olması, FK ihlali
olmaması, negatif stok olmaması, fatura matematiği, ödeme toplamlarının satışla
eşleşmesi, şifrelerin hash'li olması ve 10 raporun tamamının çalışması.

```
Sonuç: 41 geçti, 0 başarısız
```

`scripts/run_reports.py` — 10 raporu SQL'iyle birlikte terminalde çalıştırır.
Canlı demoda "sonuçlar gerçekten sorgudan mı geliyor?" sorusunun kanıtı.

### Testte bulunan gerçek hata

Ürün ekleme akışında ciddi bir hata yakalandı: `SELECT last_insert_rowid()`
çağrısı, araya giren `query_log` INSERT'i yüzünden **log satırının** id'sini
döndürüyordu. Sonuç: yeni ürünün stok satırları yanlış ürün id'sine yazılmaya
çalışılıyor ve `FOREIGN KEY constraint failed` alınıyordu.

**Çözüm:** `db.execute()` zaten `cursor.lastrowid` döndürüyor — bu değer log
INSERT'inden **önce** yakalanıyor. Ürün + stok satırları tek `transaction()`
içine alındı, böylece kısmi kayıt da imkânsız hale geldi. Bu senaryo smoke
testine regresyon kontrolü olarak eklendi (`yeni ürün tüm şubelerde stoklandı`).

---

## 7. Sınırlar ve geliştirme önerileri

Bilinçli olarak kapsam dışı bırakılanlar:

- **Ödeme entegrasyonu:** Ödeme kaydı oluşturuluyor, gerçek POS/sanal POS
  bağlantısı yok (ödev kapsamı dışı).
- **Kargo takibi:** `orders.status` içinde `SHIPPED` var, kargo firması tablosu yok.
- **E-posta/SMS bildirimi:** Randevu hatırlatması yok.
- **CSRF token:** Formlarda henüz Flask-WTF yok; üretim için eklenmeli.
- **Şifre politikası:** Yalnızca uzunluk kontrolü var; karmaşıklık kuralı yok.

Sonraki adımlar: Flask-WTF ile CSRF, `pytest` ile birim testleri, CSV yerine
Excel (openpyxl) dışa aktarma, randevu hatırlatma için zamanlanmış görev.

---

## 8. Dosya yapısı

```
sql/01_schema.sql          DDL — 19 tablo, view, trigger, indeks
sql/02_seed_reference.sql  Katalog verisi (57 ürün, 16 kategori, 6 tedarikçi)
sql/03_reports.sql         10 rapor sorgusu (yorumlu)
scripts/init_db.py         Veritabanını sıfırdan oluşturur
scripts/seed.py            20 müşteri, 5 kasiyer, 25 hayvan, 320 sipariş
scripts/run_reports.py     Raporları SQL'iyle terminalde çalıştırır
scripts/smoke_test.py      70 kontrollük uçtan uca test
scripts/verify.py          Ödev gereksinimleri + bütünlük doğrulaması (41 kontrol)
app/db.py                  Tek SQL kapısı + query_log denetimi
app/auth.py                Giriş/kayıt, rol dekoratörleri
app/shop.py                Vitrin, sepet, sipariş, hayvan kayıtları
app/admin.py               Ürün/stok/sipariş/kullanıcı/rapor/SQL günlüğü
app/staff.py               Kasiyer POS + veteriner muayene ekranı
app/reports.py             10 rapor tanımı (SQL + başlık + iş sorusu)
app/templates/             36 Jinja2 şablonu
docs/ER.md                 ER diyagramı ve tasarım dokümanı
docs/RAPOR.md              Bu rapor
```
