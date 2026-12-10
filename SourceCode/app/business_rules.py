"""
İş kuralları ve test senaryoları.

Ödev şablonu:
    10. bölüm — "En az 10 iş kuralı veya sistem gereksinimi belirlenmeli ve
                 canlı olarak gösterilmelidir."
    11. bölüm — "En az 10 test senaryosu hazırlanmalıdır. Her testte numara,
                 amaç, işlem, beklenen sonuç, gerçekleşen sonuç ve
                 başarılı/başarısız durumu belirtilmelidir."

İş kuralları hem burada dokümante edilir hem de uygulamada gerçekten uygulanır
(CHECK kısıtları, UNIQUE, FK, trigger'lar, parametreli sorgular, rol kontrolü).
Test senaryoları `Scripts/test_scenarios.py` tarafından otomatik çalıştırılır;
sonuçlar arayüzde bu tanımlarla eşleştirilir.
"""
from __future__ import annotations

# ---------------------------------------------------------------------------
# İş kuralları
# ---------------------------------------------------------------------------
BUSINESS_RULES = [
    {
        "id": "BR-01",
        "title": "Tekrarlanan e-posta engellenir",
        "rule": "Aynı e-posta ile iki kullanıcı açılamaz.",
        "where": "users.email UNIQUE",
        "demo": "Kayıt formunda var olan e-postayı girmeyi deneyin.",
    },
    {
        "id": "BR-02",
        "title": "Tekrarlanan stok kodu engellenir",
        "rule": "Her ürünün SKU'su benzersiz olmalıdır.",
        "where": "products.sku UNIQUE",
        "demo": "Ürünler > Yeni ürün: var olan SKU'yu girin.",
    },
    {
        "id": "BR-03",
        "title": "Stok negatife düşemez",
        "rule": "Şube stoğu hiçbir işlemde 0'ın altına inemez.",
        "where": "inventory.quantity CHECK (quantity >= 0) + stok trigger'ı",
        "demo": "Stok 0 olan ürünü sepete ekleyip siparişi onaylayın.",
    },
    {
        "id": "BR-04",
        "title": "Stoktan fazla satış yapılamaz",
        "rule": "Sipariş miktarı mevcut şube stoğunu aşamaz.",
        "where": "trg_order_items_stock + CHECK kısıtı",
        "demo": "POS'ta stoktan fazla adet girip satışı tamamlamayı deneyin.",
    },
    {
        "id": "BR-05",
        "title": "Fatura matematiği tutarlı olmalı",
        "rule": "Genel toplam = ara toplam − indirim.",
        "where": "sales.CHECK (total_kurus = subtotal_kurus - discount_kurus)",
        "demo": "Rapor R03'te toplamların tutarlılığını gösterin.",
    },
    {
        "id": "BR-06",
        "title": "Online siparişte kasiyer olmaz",
        "rule": "ONLINE siparişte cashier_id NULL, POS siparişte zorunlu.",
        "where": "orders.CHECK (channel / cashier_id uyumu)",
        "demo": "Online ve POS siparişlerini siparişler listesinde karşılaştırın.",
    },
    {
        "id": "BR-07",
        "title": "Geçmiş satışı olan ürün silinemez",
        "rule": "Siparişlerde kullanılmış ürün fiziksel olarak silinmez, pasife alınır.",
        "where": "ON DELETE RESTRICT + uygulama fallback",
        "demo": "Satılmış bir ürünü silmeyi deneyin → pasife alınır.",
    },
    {
        "id": "BR-08",
        "title": "Zorunlu alanlar kontrol edilir",
        "rule": "Ürün adı, SKU, kategori ve fiyat olmadan kayıt açılamaz.",
        "where": "NOT NULL + uygulama doğrulaması",
        "demo": "Yeni ürün formunu boş gönderin.",
    },
    {
        "id": "BR-09",
        "title": "Şifreler düz metin saklanmaz",
        "rule": "Tüm şifreler scrypt hash olarak tutulur.",
        "where": "users.password_hash + werkzeug generate_password_hash",
        "demo": "Veritabanında password_hash sütununu gösterin.",
    },
    {
        "id": "BR-10",
        "title": "Rol bazlı erişim",
        "rule": "Müşteri yalnızca kendi siparişini görür; admin paneli ve POS role kapalıdır.",
        "where": "@role_required + sorguda customer_id filtresi",
        "demo": "Müşteri hesabıyla başka sipariş numarasını açmayı deneyin → 404.",
    },
    {
        "id": "BR-11",
        "title": "Randevu durumu kapalı liste",
        "rule": "Randevu durumu yalnızca SCHEDULED/COMPLETED/CANCELLED/NO_SHOW olabilir.",
        "where": "appointments.status CHECK",
        "demo": "Veteriner ekranından durumu değiştirin.",
    },
    {
        "id": "BR-12",
        "title": "Bir muayene en fazla bir reçete",
        "rule": "Aynı randevuya ikinci reçete açılamaz.",
        "where": "prescriptions.appointment_id UNIQUE",
        "demo": "Aynı randevuda ikinci kez reçete oluşturmayı deneyin.",
    },
    {
        "id": "BR-13",
        "title": "Çip numarası tekil",
        "rule": "Aynı mikroçip numarası iki hayvana atanamaz.",
        "where": "pets.microchip_no UNIQUE",
        "demo": "Hayvan kaydında var olan çipi girin.",
    },
    {
        "id": "BR-14",
        "title": "Hatalı girişlerde hesap kilitlenir",
        "rule": "5 hatalı girişten sonra 30 saniye kilit.",
        "where": "auth.py oturum sayacı",
        "demo": "Yanlış şifreyi 5 kez girin.",
    },
    {
        "id": "BR-15",
        "title": "Tüm sorgular parametreli",
        "rule": "Kullanıcı girdisi hiçbir zaman SQL metnine eklenmez.",
        "where": "db.py tek erişim kapısı + ? yer tutucuları",
        "demo": "SQL günlüğünde params_json sütununu gösterin.",
    },
]

# ---------------------------------------------------------------------------
# Test senaryoları
# ---------------------------------------------------------------------------
#: Her senaryo: (no, amaç, işlem, beklenen, tür)
#: `tür` alanı Scripts/test_scenarios.py içinde gerçek test fonksiyonuyla eşleşir.
TEST_SCENARIOS = [
    {
        "no": 1, "area": "CRUD",
        "goal": "Yeni ürün ekleme",
        "action": "Admin > Ürünler > Yeni ürün: benzersiz SKU ile kaydet",
        "expected": "Ürün kaydedilir, her şubede stok satırı oluşur",
        "check": "product_create",
    },
    {
        "no": 2, "area": "CRUD",
        "goal": "Ürün güncelleme",
        "action": "Mevcut ürünün fiyatını değiştirip kaydet",
        "expected": "Fiyat güncellenir, eski siparişler etkilenmez",
        "check": "product_update",
    },
    {
        "no": 3, "area": "CRUD",
        "goal": "Ürün silme / pasife alma",
        "action": "Siparişte kullanılmış ürünü silmeyi dene",
        "expected": "Silinmez, is_active = 0 olur",
        "check": "product_delete_restrict",
    },
    {
        "no": 4, "area": "Kısıt",
        "goal": "Tekrarlanan e-posta",
        "action": "Var olan e-posta ile yeni kayıt dene",
        "expected": "Kayıt reddedilir, hata mesajı gösterilir",
        "check": "duplicate_email",
    },
    {
        "no": 5, "area": "Kısıt",
        "goal": "Stok yetersizliği",
        "action": "Stoktan fazla miktarda sipariş kalemi ekle",
        "expected": "CHECK kısıtı işlemi reddeder, transaction geri alınır",
        "check": "stock_negative_blocked",
    },
    {
        "no": 6, "area": "Filtreleme",
        "goal": "Kategori filtresi",
        "action": "Mağazada 'Mama' kategorisini seç",
        "expected": "Yalnızca mama ürünleri listelenir",
        "check": "category_filter",
    },
    {
        "no": 7, "area": "Filtreleme",
        "goal": "Tarih aralığı filtresi",
        "action": "SQL paneli S59: tarih aralığı parametreleriyle çalıştır",
        "expected": "Aralıktaki siparişler gelir",
        "check": "date_range_filter",
    },
    {
        "no": 8, "area": "Sorgulama",
        "goal": "Korelasyonlu alt sorgu",
        "action": "SQL paneli S41: her kategorinin en pahalı ürünü",
        "expected": "Her kategori için tek ürün döner",
        "check": "query_correlated",
    },
    {
        "no": 9, "area": "Sorgulama",
        "goal": "Window function",
        "action": "SQL paneli S51: her kategoride ilk 3 ürün",
        "expected": "Kategori başına en fazla 3 satır",
        "check": "query_window",
    },
    {
        "no": 10, "area": "Raporlama",
        "goal": "Aylık satış raporu",
        "action": "R03 bu ayın satış özeti",
        "expected": "Satış adedi, ciro, ortalama sepet sayısal döner",
        "check": "report_monthly",
    },
    {
        "no": 11, "area": "Güvenlik",
        "goal": "Yetkisiz erişim",
        "action": "Müşteri hesabıyla /admin/ adresini aç",
        "expected": "Giriş sayfasına yönlendirilir",
        "check": "authz_admin_blocked",
    },
    {
        "no": 12, "area": "Güvenlik",
        "goal": "Başka müşterinin siparişi",
        "action": "Müşteri, başka bir sipariş id'sini açmayı dene",
        "expected": "404 döner, veri sızmaz",
        "check": "authz_order_blocked",
    },
    {
        "no": 13, "area": "Güvenlik",
        "goal": "SQL injection",
        "action": "Arama alanına ' OR '1'='1 gir",
        "expected": "Sonuç dönmez, tablo silinmez",
        "check": "injection_blocked",
    },
    {
        "no": 14, "area": "Hatalı giriş",
        "goal": "Boş sonuç",
        "action": "Hiç sonuç getirmeyen arama yap",
        "expected": "Boş durum mesajı gösterilir, hata değil",
        "check": "empty_result",
    },
    {
        "no": 15, "area": "Hatalı giriş",
        "goal": "Geçersiz fiyat",
        "action": "Ürün formuna negatif fiyat gir",
        "expected": "Doğrulama hatası, kayıt oluşmaz",
        "check": "invalid_price",
    },
    {
        "no": 16, "area": "CRUD",
        "goal": "Sipariş oluşturma (uçtan uca)",
        "action": "Müşteri olarak sepete ekle ve siparişi onayla",
        "expected": "orders + order_items + sales + payments yazılır, stok düşer",
        "check": "checkout_flow",
    },
    {
        "no": 17, "area": "CRUD",
        "goal": "POS satışı",
        "action": "Kasiyer olarak kasadan satış tamamla",
        "expected": "POS kanallı sipariş ve fatura oluşur",
        "check": "pos_sale",
    },
    {
        "no": 18, "area": "Kısıt",
        "goal": "Sipariş durumu güncelleme",
        "action": "Admin sipariş durumunu COMPLETED yap",
        "expected": "Durum güncellenir, SQL günlüğüne yazılır",
        "check": "order_status_update",
    },
    {
        "no": 19, "area": "Sorgulama",
        "goal": "Boş veri kümesinde grafik",
        "action": "Parametreyle sonuç dönmeyen sorgu çalıştır",
        "expected": "Grafik üretilmez, 'kayıt bulunamadı' gösterilir",
        "check": "chart_empty_safe",
    },
    {
        "no": 20, "area": "Veri",
        "goal": "Yabancı anahtar bütünlüğü",
        "action": "Olmayan kategori id'siyle ürün ekle",
        "expected": "FK kısıtı reddeder",
        "check": "fk_integrity",
    },
]
