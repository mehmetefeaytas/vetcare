# 🐾 VetCare — Veteriner Klinik & Pet Shop Yönetim Sistemi

Veritabanı Yönetim Sistemleri dönem projesi. SQLite + Flask ile yazılmış,
müşteri vitrini, kasiyer POS'u, veteriner muayene ekranı ve admin paneli olan
tam işlevli satış/sipariş sistemi.

**Öne çıkan özellik:** Uygulamanın çalıştırdığı **her SQL ifadesi** `query_log`
tablosuna yazılır ve web arayüzünden görüntülenebilir → *Admin → SQL Günlüğü*.

Bunun yanında her yönetici sayfasının altında **"Bu sayfada çalışan sorgular"**
şeridi vardır: o sayfa yüklenirken veritabanına gönderilen tüm SQL ifadelerini,
parametreleriyle ve süreleriyle gösterir. Rapor sayfalarında ise raporu üreten
SQL paneli açık gelir.

---

## Hızlı başlangıç

```bash
# 1) Sanal ortam
uv venv .venv.nosync
uv pip install --python .venv.nosync/bin/python flask

# 2) Veritabanını oluştur (DDL + katalog verisi)
.venv.nosync/bin/python scripts/init_db.py --force

# 3) Örnek verileri üret (20 müşteri, 5 kasiyer, 320 sipariş)
.venv.nosync/bin/python scripts/seed.py

# 4) Uygulamayı başlat
.venv.nosync/bin/python run.py
```

→ http://127.0.0.1:5001

---

## Demo hesapları

Tüm hesapların şifresi: **`Vetcare123!`**

| Rol | E-posta | Nereye gider |
|---|---|---|
| Yönetici | `admin@vetcare.com` | Ürün/stok yönetimi, 10 rapor, SQL günlüğü |
| Kasiyer | `kasiyer1@vetcare.com` | POS satış ekranı |
| Veteriner | `vet1@vetcare.com` | Randevu ve reçete |
| Müşteri | `ayse.yilmaz@ornek.com` | Sipariş verme, hayvan kaydı |

Giriş sayfasındaki kartlara tıklayınca form otomatik dolar.

---

## Raporları terminalde çalıştırma

```bash
.venv.nosync/bin/python scripts/run_reports.py          # 10 rapor, SQL'iyle
.venv.nosync/bin/python scripts/run_reports.py R05 R10  # seçili raporlar
.venv.nosync/bin/python scripts/run_reports.py --list   # liste
```

Bu çıktı, web arayüzündeki raporların **aynı sorgulardan** üretildiğinin kanıtı.

---

## Test

```bash
# Uygulama akışı ve yetki kontrolleri (70 kontrol)
.venv.nosync/bin/python scripts/smoke_test.py
# → Sonuç: 70 geçti, 0 başarısız

# Ödev gereksinimleri + veritabanı bütünlüğü (41 kontrol)
.venv.nosync/bin/python scripts/verify.py
# → Sonuç: 41 geçti, 0 başarısız
```

`verify.py` ödevde istenen minimumları tek tek doğrular: 50+ ürün, 20 müşteri,
5 kasiyer, yüzlerce sipariş, 1-1 / 1-N / N-N ilişkilerin kurulu olması, FK ihlali
olmaması, negatif stok olmaması, fatura matematiğinin tutarlılığı, şifrelerin
hash'lenmiş olması ve 10 raporun tamamının çalışması.

---

## Yapı

```
sql/
  01_schema.sql          DDL: 19 tablo, 1 view, 3 trigger, indeksler
  02_seed_reference.sql  Katalog: 57 ürün, 16 kategori, 6 tedarikçi, stoklar
  03_reports.sql         10 raporlama sorgusu (yorumlu)
scripts/
  init_db.py             Veritabanını sıfırdan kurar
  seed.py                Kullanıcı/hayvan/sipariş verisi üretir
  run_reports.py         Raporları SQL'iyle terminalde gösterir
  smoke_test.py          Uçtan uca test (70 kontrol)
  verify.py              Ödev gereksinimleri + bütünlük doğrulaması (41 kontrol)
app/
  db.py                  Tek SQL erişim kapısı + query_log denetimi
  auth.py                Giriş, kayıt, rol dekoratörleri
  shop.py                Vitrin, sepet, sipariş, hayvan kayıtları
  admin.py               Ürün, stok, sipariş, kullanıcı, rapor, SQL günlüğü
  staff.py               Kasiyer POS + veteriner muayene
  reports.py             10 rapor tanımı (SQL + başlık)
  templates/             36 Jinja2 şablonu
  static/                Bootstrap 5 + özel CSS
docs/
  ER.md                  ER diyagramı (Mermaid) ve tasarım dokümanı
  RAPOR.md               Tasarım kararları, sorunlar ve çözümler
data/vetcare.db          Üretilen veritabanı (git'e girmez)
```

---

## Veritabanı özeti

**19 tablo · 1 view · 3 trigger · 5 N-N köprü tablosu**

| İlişki tipi | Nerede |
|---|---|
| **1-1** | `users↔cashiers`, `orders↔sales`, `appointments↔prescriptions` |
| **1-N** | `categories→products`, `users→pets`, `orders→order_items`, `sales→payments`, `branches→cashiers` … |
| **N-N** | `users↔roles`, `orders↔products`, `products↔suppliers`, `products↔branches`, `prescriptions↔products` |

Detaylı ER diyagramı: [docs/ER.md](docs/ER.md)

---

## 10 dakikalık demo akışı

**1. Müşteri tarafı (2 dk)**
`ayse.yilmaz@ornek.com` ile giriş → katalogda ara → sepete ekle →
*Siparişi tamamla* → `/siparislerim` → kendi siparişleri.
*"Başka müşterinin sipariş URL'sini elle girmeyi deneyin"* → 404.

**2. Admin: ürün ve stok (2 dk)**
`admin@vetcare.com` → *Ürünler* → yeni ürün ekle → fiyatı düzenle →
*Stok* → kritik seviye filtresi → miktar güncelle (trigger ile `updated_at`).

**3. Raporlar (3 dk)**
*Raporlar* → R01 "Bu ay en çok satılan ürün" → **"Sorguyu göster"** panelini aç →
SQL'i göster → R05 kategori raporu → R07 kritik stok → CSV indir.

**4. SQL Günlüğü (2 dk) ← hocanın asıl istediği**
*SQL Günlüğü* → az önce yapılan `INSERT`, `UPDATE`, `SELECT` kayıtları:
kullanıcı, rol, sayfa etiketi, süre, etkilenen satır, **tam SQL + parametreler**.
Filtre: tip = INSERT → ürün ekleme kaydını göster.

> Demo ipucu: yönetici sayfalarının en altındaki **"Bu sayfada çalışan sorgular"**
> düğmesine basın. O sayfa yüklenirken çalışan tüm SQL ifadeleri orada.
> Rapor sayfalarında SQL paneli zaten açık gelir.

**5. Terminal kanıtı (1 dk)**
```bash
python scripts/run_reports.py R01
```
Ekranda gördüğümüz rakamların aynı SQL'den geldiğini terminalde göster.

---

## Güvenlik kontrol listesi

- [x] Tüm sorgular parametreli (`?`), string birleştirme yok
- [x] Şifreler scrypt hash (`generate_password_hash`)
- [x] Rol bazlı yetkilendirme (`@role_required`)
- [x] Sahiplik kontrolü (müşteri yalnızca kendi siparişini görür)
- [x] Brute-force kilidi (5 deneme / 30 saniye)
- [x] Şifre parametreleri SQL günlüğünde maskeli (`***`)
- [x] XSS'e karşı Jinja2 autoescape
- [ ] CSRF token (Flask-WTF ile eklenebilir — üretim için gerekli)
