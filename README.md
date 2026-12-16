# VetCare — Veteriner Klinik & Pet Shop Yönetim Sistemi

Veritabanı Yönetim Sistemleri dönem projesi. İlişkisel veritabanı tasarımı,
88 SQL sorgusu, çok katmanlı web uygulaması ve **canlı SQL sorgulama paneli**
içeren uçtan uca bir sistem.

## Grup üyeleri

| Üye | Öğrenci no |
|---|---|
| Mehmet Efe Aytaş | — |

**Ders:** Veritabanı Yönetim Sistemleri · 2026 Güz
**GitHub:** https://github.com/mehmetefeaytas/vetcare
**Canlı uygulama:** https://vetcare-delta-lemon.vercel.app

> Yukarıdaki grup üyeleri ve GitHub adresi `Scripts/project_meta.py` dosyasından
> gelir; oradan güncelleyip `Scripts/build_report.py` ile raporu yeniden üretin.

| | |
|---|---|
| **Proje adı** | VetCare — Veteriner Klinik & Pet Shop Satış ve Sipariş Yönetim Sistemi |
| **DBMS** | SQLite 3 (standart SQL; PostgreSQL'e taşınabilir) |
| **Backend** | Python 3.12 + Flask 3 |
| **Frontend** | Jinja2 + Bootstrap 5 + sunucu tarafı SVG grafikler |
| **Şema** | 20 tablo · 5 view · 3 trigger · 20+ indeks |
| **SQL** | 73 SELECT + 15 INSERT/UPDATE/DELETE |
| **Veri** | 2.767 kayıt (API'den çekilen 169 ırk + üretilen işlem verisi) |

---

## Teslim edilenler (ödev şablonu 13. bölüm)

| Dosya / klasör | Açıklama | Durum |
|---|---|---|
| `README.md` | Açıklama, kurulum, kullanım | ✓ |
| `Project_Report.pdf` | Proje raporu (29 sayfa, 11 bölüm) | ✓ |
| `ER_Diagram.pdf` | ER diyagramı (20 tablo, 27 ilişki) | ✓ |
| `TumKodlar.sql` | Şema + veri + 88 sorgu, tek dosya | ✓ |
| `Database.bak` | Veritabanı yedeği (SQLite) | ✓ |
| `SourceCode/` | Web uygulaması ve SQL betikleri | ✓ |
| `Data/breeds.csv` | API'den çekilen veri seti (169 ırk) | ✓ |
| `Scripts/` | Veri toplama, seed, test, doküman betikleri | ✓ |

---

## Kurulum ve çalıştırma

```bash
# 1) Sanal ortam
uv venv .venv.nosync
uv pip install --python .venv.nosync/bin/python flask

# 2) Veritabanını oluştur (DDL + katalog verisi)
.venv.nosync/bin/python Scripts/init_db.py --force

# 3) Açık veriyi API'den çek ve yükle (ırk kataloğu)
.venv.nosync/bin/python Scripts/fetch_breeds.py
.venv.nosync/bin/python Scripts/load_breeds.py

# 4) İşlem verisini üret (kullanıcı, hayvan, sipariş, satış, ödeme)
.venv.nosync/bin/python Scripts/seed.py

# 5) Uygulamayı başlat
.venv.nosync/bin/python SourceCode/run.py
```

→ http://127.0.0.1:5001

> **Tek komut alternatifi:** veritabanını `TumKodlar.sql` ile de kurabilirsiniz:
> ```bash
> sqlite3 db/vetcare.db < TumKodlar.sql
> ```

---

---

## Ekran görüntüleri

| Yönetim paneli | SQL sorgulama paneli |
|---|---|
| ![Panel](docs/screenshots/01-dashboard.png) | ![SQL paneli](docs/screenshots/02-sql-panel.png) |

| Sorgu detayı + grafik | SQL günlüğü |
|---|---|
| ![Sorgu detayı](docs/screenshots/03-sql-query-detail.png) | ![SQL günlüğü](docs/screenshots/07-sql-log.png) |

| Ürünler | Stok |
|---|---|
| ![Ürünler](docs/screenshots/04-products.png) | ![Stok](docs/screenshots/05-inventory.png) |

| Siparişler | İş kuralları |
|---|---|
| ![Siparişler](docs/screenshots/06-orders.png) | ![İş kuralları](docs/screenshots/08-business-rules.png) |

| Test senaryoları | Mağaza |
|---|---|
| ![Testler](docs/screenshots/09-tests.png) | ![Mağaza](docs/screenshots/10-storefront.png) |

| Ürün detayı | Giriş |
|---|---|
| ![Ürün detayı](docs/screenshots/11-product-detail.png) | ![Giriş](docs/screenshots/13-login.png) |

Tüm görüntüler `docs/screenshots/` altındadır ve çalışan uygulamadan alınmıştır.

---

## Dağıtım (Vercel)

Canlı adres: **https://vetcare-delta-lemon.vercel.app**

```bash
vercel --prod --name vetcare
```

**Nasıl çalışıyor:** `api/index.py` WSGI giriş noktasıdır. Vercel'de dosya
sistemi salt-okunur olduğu için paketlenmiş `db/vetcare.db` ilk çalıştırmada
`/tmp`'ye kopyalanır (`vercel.json` → `includeFiles`).

> ⚠️ **Demo sınırı:** `/tmp` her sunucu örneğine özeldir; yeni bir örnek
> (cold start) başladığında veritabanı tohum verisiyle sıfırlanır. Yani canlıda
> yapılan ekleme/güncellemeler kalıcı değildir. Bu, ders demosu için kabul
> edilebilir; kalıcı veri gerekiyorsa yönetilen PostgreSQL'e geçilmelidir.

**Kalıcı veri istenirse:** Render'da ücretli plan + persistent disk, ya da
Vercel Marketplace üzerinden Neon Postgres. PostgreSQL'e geçişte değişecek
SQL yerleri `docs/ER.md` §10'da listelenmiştir.

---

## Demo hesapları

Tüm hesapların şifresi: **`Vetcare123!`**

| Rol | E-posta | Nereye gider |
|---|---|---|
| Yönetici | `admin@vetcare.com` | Ürün/stok yönetimi, 88 SQL sorgusu, raporlar, test sonuçları |
| Kasiyer | `kasiyer1@vetcare.com` | POS satış ekranı |
| Veteriner | `vet1@vetcare.com` | Randevu ve reçete |
| Müşteri | `ayse.yilmaz@ornek.com` | Sipariş verme, hayvan kaydı |

Giriş sayfasındaki kartlara tıklayınca form otomatik dolar.

---

## Öne çıkan özellik: SQL sorgulama paneli

**Admin → SQL sorguları** (ödev 9.3). Her sorgu için:

- numara, ad, amaç, SQL tekniği
- tam SQL kodu (kopyalanabilir)
- **Çalıştır** butonu ve canlı sonuç tablosu
- varsa **parametre girişleri** (tarih aralığı, fiyat aralığı, kategori, müşteri adı, durum+kanal)
- kayıt sayısı, CSV dışa aktarma
- sonuç kümesine göre otomatik **grafik** (çubuk / yatay çubuk / halka / alan / histogram)

Üstte **21 teknik için kapsama tablosu** vardır — ödev şablonunun 6. bölümündeki
her minimum sayı karşılanır ve bu otomatik denetlenir.

INSERT / UPDATE / DELETE komutları **yalnızca kod olarak** gösterilir; bunlar
yönetim ekranlarında çalışır (ödev: "kontrolsüz SQL komutları çalıştırılmamalıdır").

### Serbest SELECT konsolu (`/admin/sorgular/serbest`)

Hocanın kendi yazdığı SELECT sorgusunu çalıştırabilmesi için ayrı bir okuma
alanı vardır:

- Yalnızca **tek bir `SELECT` / `WITH ... SELECT`** ifadesi kabul edilir.
- `INSERT / UPDATE / DELETE / DROP / ALTER / CREATE / PRAGMA / ATTACH / VACUUM`
  gibi yazma ve şema ifadeleri, çoklu ifadeler (`;` ile ayrılmış) reddedilir.
- Metin sabiti içindeki kelimeler (`SELECT 'DELETE FROM ...' AS metin`)
  yanlışlıkla reddedilmez (yorumlar ve tırnaklı sabitler taranmadan önce temizlenir).
- Sonuç en fazla **200 satır** gösterilir; **3 saniyeyi** aşan sorgular
  `set_progress_handler` ile durdurulur.
- Her çalıştırma `query_log` tablosuna `explorer.serbest` sayfası olarak yazılır.
- Yalnızca yönetici rolü erişebilir; kasiyer / veteriner / müşteri yönlendirilir.

### SQL günlüğü

Uygulamanın çalıştırdığı **her** SQL ifadesi `query_log` tablosuna yazılır:
kullanıcı, rol, sayfa etiketi, ifade tipi, etkilenen satır, süre, tam SQL ve
bağlanan parametreler. **Admin → SQL günlüğü** ekranından filtrelenebilir.
Ayrıca her yönetici sayfasının altında "Bu sayfada çalışan sorgular" şeridi vardır.

---

## Betikler

| Betik | Görev |
|---|---|
| `Scripts/fetch_breeds.py` | dog.ceo API'sinden ırk verisi çeker, temizler, `Data/breeds.csv` yazar |
| `Scripts/load_breeds.py` | CSV'yi doğrular, `breeds` tablosuna yükler |
| `Scripts/init_db.py` | Şemayı DDL ile kurar, katalog verisini ekler |
| `Scripts/seed.py` | Kullanıcı, hayvan, sipariş, satış, ödeme üretir (sabit tohum) |
| `Scripts/build_tumkodlar.py` | `TumKodlar.sql` üretir |
| `Scripts/build_er_diagram.py` | `ER_Diagram.svg` / `.html` üretir |
| `Scripts/build_report.py` | `Project_Report.html` üretir (canlı veriden) |
| `Scripts/run_reports.py` | 10 raporu SQL'iyle terminalde çalıştırır |
| `Scripts/test_scenarios.py` | 20 test senaryosunu çalıştırır → `docs/test_results.json` |
| `Scripts/smoke_test.py` | 70 kontrollük uçtan uca test |
| `Scripts/verify.py` | 41 kontrollük gereksinim + bütünlük denetimi |
| `Scripts/verify_sql.py` | 21 SQL tekniği kapsamasını denetler |
| `Scripts/audit.py` | Hoca denetimi: şartname · rol×sayfa matrisi · bağlantı taraması · form/işlem akışları · serbest SELECT (83 kontrol) → `docs/audit_results.json` |
| `Scripts/build_presentation.py` | `Sunum/VetCare_Sunum.pptx` sunum destesi |
| `Scripts/build_guide.py` | `Proje_Anlatimi.pdf` — sade + teknik anlatım |
| `Scripts/build_talk.py` | `Sunum_Metni.pdf` — konuşma metni + soru-cevap |

---

## Test

```bash
# Ödev gereksinimleri + veritabanı bütünlüğü (41 kontrol)
.venv.nosync/bin/python Scripts/verify.py

# Uygulama akışı ve yetki kontrolleri (70 kontrol)
.venv.nosync/bin/python Scripts/smoke_test.py

# Ödev test senaryoları (20 senaryo, arayüzde görünür)
.venv.nosync/bin/python Scripts/test_scenarios.py
```

Test sonuçları **Admin → Test senaryoları** ekranında beklenen/gerçekleşen
sütunlarıyla listelenir.

---

## Veritabanı tasarımı

**20 tablo · 5 view · 3 trigger**

| İlişki tipi | Nerede |
|---|---|
| **1-1** | `users↔cashiers`, `orders↔sales`, `appointments↔prescriptions` |
| **1-N** | `categories→products`, `users→pets`, `orders→order_items`, `sales→payments`, `branches→cashiers` … |
| **N-N** | `users↔roles`, `orders↔products`, `products↔suppliers`, `products↔branches`, `prescriptions↔products` |

Detaylı ER diyagramı: `ER_Diagram.pdf` · tasarım dokümanı: `docs/ER.md`

### Para birimi

Tüm parasal alanlar kuruş cinsinden `INTEGER` (44900 = 449,00 TL). `REAL` ile
`0.1 + 0.2 = 0.30000000000000004` sorunu rapor toplamlarında kuruş farkına yol
açar; tam sayı aritmetiği bunu ortadan kaldırır.

### Stok tutarlılığı

`order_items`'a her INSERT `trg_order_items_stock` trigger'ı ile şube stoğundan
düşer; `inventory.quantity CHECK (quantity >= 0)` stok eksiye inerse işlemi
reddeder. Yani "stoktan fazla satış" veritabanı düzeyinde imkânsızdır.

---

## 10 dakikalık demo akışı

1. **Müşteri (2 dk)** — Giriş → katalog → sepete ekle → siparişi tamamla →
   `/siparislerim`. Başka müşterinin sipariş URL'sini deneyin → 404.
2. **Admin ürün/stok (2 dk)** — Yeni ürün ekle (her şubede stok satırı oluşur) →
   stok güncelle → kritik seviye filtresi.
3. **SQL sorguları (2 dk)** — SQL sorguları → kapsama tablosu → S64 çalıştır
   (sonuç + grafik) → S59 parametreli sorgu.
4. **SQL günlüğü (2 dk)** — Yeni ürün ekleme kaydını INSERT filtresiyle göster:
   kim, hangi sayfadan, ne kadar sürede, hangi parametrelerle.
5. **Kalite (2 dk)** — İş kuralları tablosu → test senaryoları (20/20) →
   `python Scripts/run_reports.py R01` ile terminal kanıtı.

---

## Güvenlik

- Tüm sorgular parametreli (`?`) — string birleştirme yok, `db.py` tek kapı
- Şifreler scrypt hash, düz metin yok
- Rol bazlı yetkilendirme (`@role_required`) ve sahiplik filtresi
- 5 hatalı girişte 30 saniye kilit
- SQL günlüğünde şifre parametreleri `***` maskeli
- Jinja2 otomatik kaçış (XSS)
- SQL injection ve yetki ihlali testleri otomatik (senaryo 11–14)

---

## Öne çıkan özellikler

- **Randevu sistemi** — müşteri hayvanını seçip şube, hekim, tarih ve saat
  belirliyor. Geçmiş tarih, Pazar günü, mesai dışı saat, aynı hekimde çakışma
  ve sahiplik kuralları denetleniyor; planlanmış randevu iptal/ertele edilebiliyor.
- **Ürün fotoğrafları** — 10 kategoride Wikimedia Commons/Openverse'tan alınmış
  açık lisanslı fotoğraflar (her ürüne 3 kırpım varyasyonu), fotoğrafı olmayan
  kategorilerde SVG illüstrasyon. Lisans ve atıflar `/gorsel-kaynaklari`
  sayfasında (`app/image_credits.py`).
- **İşlem kapsamı sayfası** — `/admin/islemler` ekleme, silme, güncelleme,
  listeleme, sorgulama, analiz, görselleştirme ve raporlamanın her birini
  ekranı, örnek SQL'i ve `query_log`'dan canlı okunan çalışma sayısıyla eşleştirir.
- **SQL yorumları** — katalogdaki her sorgunun başına numara, ad, amaç ve
  teknik; gövdesine satır satır ne yaptığını anlatan yorum eklenir
  (`sql_queries.annotate_sql`).

## Sunum ve anlatım belgeleri

Bu belgeler `.gitignore` kapsamındadır (kişisel çalışma dosyaları); betiklerle
yeniden üretilir:

| Dosya | Betik | İçerik |
|---|---|---|
| `Sunum/VetCare_Sunum.pptx` · `.pdf` | `Scripts/build_presentation.py` | 21 slayt, 16:9, ekran görüntüleriyle |
| `Proje_Anlatimi.pdf` | `Scripts/build_guide.py` | Sade anlatım + teknik anlatım + grafikler |
| `Sunum_Metni.pdf` | `Scripts/build_talk.py` | Slayt slayt konuşma metni + 34 soru-cevap |

---

## Lisans ve kaynaklar

- Kod: proje teslimi için yazıldı, MIT benzeri serbest kullanım
- Irk verisi: [Dog CEO API](https://dog.ceo/dog-api/) — açık veri
- Ürün fotoğrafları: Wikimedia Commons / Openverse (CC0, CC BY, CC BY-SA) —
  ayrıntı `app/image_credits.py` ve `/gorsel-kaynaklari`
- İkonlar: Lucide (MIT)
- Bootstrap 5 (MIT)
