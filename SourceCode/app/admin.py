"""Yönetici paneli: ürün, kategori, stok, sipariş, rapor ve SQL günlüğü."""
from __future__ import annotations

import csv
import io
import sqlite3

from flask import (Blueprint, Response, abort, flash, g, redirect,
                   render_template, request, url_for)

from . import db
from .auth import role_required
from .charts import build_chart
from .reports import REPORTS, get_report

bp = Blueprint("admin", __name__, url_prefix="/admin")

PER_PAGE = 25


# ---------------------------------------------------------------------------
# Yardımcılar
# ---------------------------------------------------------------------------
def parse_money(text, default: int | None = None) -> int | None:
    """'1.234,56' / '1234.56' / '1234' -> kuruş (int)"""
    if text is None or str(text).strip() == "":
        return default
    value = str(text).strip().replace("₺", "").replace(" ", "")
    if "," in value:
        value = value.replace(".", "").replace(",", ".")
    try:
        return int(round(float(value) * 100))
    except ValueError:
        return default


def _page() -> int:
    try:
        return max(1, int(request.args.get("sayfa", 1)))
    except ValueError:
        return 1


def _csv_response(rows, headers, filename: str) -> Response:
    buffer = io.StringIO()
    buffer.write("\ufeff")          # Excel'in Türkçe karakterleri tanıması için BOM
    writer = csv.writer(buffer, delimiter=";")
    writer.writerow(headers)
    for row in rows:
        writer.writerow(list(row))
    return Response(
        buffer.getvalue(),
        mimetype="text/csv; charset=utf-8",
        headers={"Content-Disposition": f'attachment; filename="{filename}"'},
    )


def _build_chart(rows, days: int = 7) -> dict:
    """Son N günün cirosunu SVG çizimine hazır seriye çevirir.

    Boş günler sıfırla doldurulur; böylece grafik her zaman `days` nokta içerir
    ve genişlik ne olursa olsun taşmaz (koordinatlar viewBox içinde hesaplanır).
    """
    import datetime as _dt

    values = {row["gun"]: row["tutar"] or 0 for row in rows}
    today = _dt.date.today()
    labels, series = [], []
    for offset in range(days - 1, -1, -1):
        day = today - _dt.timedelta(days=offset)
        key = day.isoformat()
        labels.append(day.strftime("%d.%m"))
        series.append(values.get(key, 0))

    peak = max(series) or 1
    width, height = 720, 300
    pad_l, pad_r, pad_t, pad_b = 56, 12, 14, 30
    plot_w = width - pad_l - pad_r
    plot_h = height - pad_t - pad_b
    step = plot_w / max(len(series) - 1, 1)

    points = []
    for index, value in enumerate(series):
        x = pad_l + index * step
        y = pad_t + plot_h * (1 - value / peak)
        points.append({
            "x": round(x, 1), "y": round(y, 1),
            "label": labels[index], "value": value,
            "value_fmt": f"{value / 100:,.0f}".replace(",", "."),
        })

    # Yumuşak (monotone benzeri) çizgi: kontrol noktaları aradaki boşluğun 1/3'ü
    path = f"M{points[0]['x']},{points[0]['y']}"
    for i in range(1, len(points)):
        prev, cur = points[i - 1], points[i]
        cx = (cur["x"] - prev["x"]) / 3
        path += (f" C{prev['x'] + cx:.1f},{prev['y']:.1f}"
                 f" {cur['x'] - cx:.1f},{cur['y']:.1f}"
                 f" {cur['x']:.1f},{cur['y']:.1f}")
    area = f"{path} L{points[-1]['x']},{pad_t + plot_h} L{points[0]['x']},{pad_t + plot_h} Z"

    ticks = []
    for frac in (0, 0.5, 1):
        value = peak * frac
        ticks.append({
            "y": round(pad_t + plot_h * (1 - frac), 1),
            "label": f"{value / 100:,.0f}".replace(",", "."),
        })

    total = sum(series)
    return {
        "width": width, "height": height,
        "pad_l": pad_l, "pad_r": pad_r, "pad_t": pad_t, "pad_b": pad_b,
        "plot_bottom": pad_t + plot_h,
        "points": points, "line": path, "area": area, "ticks": ticks,
        "total_fmt": f"{total / 100:,.2f}".replace(",", "@").replace(".", ",").replace("@", "."),
        "peak_fmt": f"{peak / 100:,.0f}".replace(",", "."),
        "days": days,
    }


def _delta(current: int, previous: int) -> dict:
    """İki dönemi karşılaştırıp yüzde değişim ve yön döndürür."""
    if not previous:
        return {"pct": None, "dir": "flat", "text": "önceki dönem yok"}
    change = (current - previous) / previous * 100
    direction = "up" if change > 0.05 else "down" if change < -0.05 else "flat"
    sign = "+" if change > 0 else ""
    return {"pct": round(change, 1), "dir": direction,
            "text": f"{sign}{change:.1f}%"}


# ---------------------------------------------------------------------------
# Panel
# ---------------------------------------------------------------------------
@bp.route("/")
@role_required("admin")
def dashboard():
    kpi = db.fetch_one(
        """SELECT
             (SELECT COUNT(*) FROM sales WHERE date(sale_date) = date('now'))          AS today_sales,
             (SELECT COALESCE(SUM(total_kurus), 0) FROM sales
               WHERE date(sale_date) = date('now'))                                     AS today_revenue,
             (SELECT COALESCE(SUM(total_kurus), 0) FROM sales
               WHERE date(sale_date) = date('now', '-1 day'))                            AS yesterday_revenue,
             (SELECT COUNT(*) FROM sales
               WHERE strftime('%Y-%m', sale_date) = strftime('%Y-%m', 'now'))           AS month_sales,
             (SELECT COALESCE(SUM(total_kurus), 0) FROM sales
               WHERE strftime('%Y-%m', sale_date) = strftime('%Y-%m', 'now'))           AS month_revenue,
             (SELECT COALESCE(SUM(total_kurus), 0) FROM sales
               WHERE strftime('%Y-%m', sale_date) = strftime('%Y-%m', 'now', '-1 month')
                 AND CAST(strftime('%d', sale_date) AS INTEGER)
                     <= CAST(strftime('%d', 'now') AS INTEGER))                        AS last_month_revenue,
             (SELECT COALESCE(AVG(total_kurus), 0) FROM sales
               WHERE strftime('%Y-%m', sale_date) = strftime('%Y-%m', 'now'))           AS avg_basket,
             (SELECT COUNT(*) FROM orders WHERE status = 'PENDING')                      AS pending_orders,
             (SELECT COUNT(*) FROM inventory WHERE quantity <= reorder_level)            AS critical_stock,
             (SELECT COUNT(*) FROM users u JOIN user_roles ur ON ur.user_id = u.id
               JOIN roles r ON r.id = ur.role_id WHERE r.code = 'customer')              AS customers,
             (SELECT COUNT(*) FROM products WHERE is_active = 1)                         AS products,
             (SELECT COUNT(*) FROM pets)                                                AS pets,
             (SELECT COUNT(*) FROM appointments WHERE status = 'SCHEDULED'
               AND scheduled_at >= datetime('now'))                                     AS upcoming_appointments""",
        page="admin.dashboard_kpi",
    )

    daily = db.fetch_all(
        """SELECT date(sale_date) AS gun, COUNT(*) AS adet, SUM(total_kurus) AS tutar
             FROM sales
            WHERE date(sale_date) >= date('now', '-6 days')
            GROUP BY date(sale_date)
            ORDER BY gun""",
        page="admin.dashboard_daily",
    )

    recent_orders = db.fetch_all(
        """SELECT o.id, o.order_no, o.status, o.order_date, o.channel,
                  u.full_name AS customer_name, b.name AS branch_name,
                  s.total_kurus
             FROM orders o
             JOIN users u ON u.id = o.customer_id
             JOIN branches b ON b.id = o.branch_id
             LEFT JOIN sales s ON s.order_id = o.id
            ORDER BY o.order_date DESC LIMIT 7""",
        page="admin.dashboard_recent_orders",
    )

    top_products = db.fetch_all(
        """SELECT p.name, SUM(oi.quantity) AS adet
             FROM order_items oi
             JOIN orders o ON o.id = oi.order_id
             JOIN products p ON p.id = oi.product_id
            WHERE o.status IN ('PAID', 'SHIPPED', 'COMPLETED')
              AND strftime('%Y-%m', o.order_date) = strftime('%Y-%m', 'now')
            GROUP BY p.id ORDER BY adet DESC LIMIT 5""",
        page="admin.dashboard_top_products",
    )

    chart = _build_chart(daily)
    deltas = {
        "today": _delta(kpi["today_revenue"], kpi["yesterday_revenue"]),
        "month": _delta(kpi["month_revenue"], kpi["last_month_revenue"]),
    }

    critical_items = db.fetch_all(
        """SELECT i.quantity, i.reorder_level,
                  p.name AS product_name, b.name AS branch_name
             FROM inventory i
             JOIN products p ON p.id = i.product_id
             JOIN branches b ON b.id = i.branch_id
            WHERE i.quantity <= i.reorder_level
            ORDER BY (i.reorder_level - i.quantity) DESC
            LIMIT 4""",
        page="admin.dashboard_critical",
    )

    # ---------------------------------------------------------------- grafikler
    # Ödev 9.2: SQL sonuçlarından en az 5 farklı grafik tipi.
    # Her grafik canlı sorgudan beslenir, sabit değer yok.
    charts = {}

    # 1) Çizgi/alan: son 14 günün günlük cirosu
    daily14 = db.fetch_all(
        """SELECT date(sale_date) AS gun, SUM(total_kurus) AS tutar
             FROM sales
            WHERE date(sale_date) >= date('now', '-13 days')
            GROUP BY gun ORDER BY gun""",
        page="admin.chart_daily14",
    )
    charts["trend"] = build_chart(
        {"type": "area", "label": 0, "value": 1, "title": "Son 14 günün günlük cirosu"},
        ["gun", "tutar_tl"],
        [(r["gun"], (r["tutar"] or 0) / 100.0) for r in daily14])

    # 2) Donut: ödeme yöntemi dağılımı
    pay = db.fetch_all(
        """SELECT CASE method WHEN 'CASH' THEN 'Nakit' WHEN 'CARD' THEN 'Kart'
                             WHEN 'TRANSFER' THEN 'Havale' ELSE 'Online' END AS yontem,
                  SUM(amount_kurus) AS tutar
             FROM payments GROUP BY method ORDER BY tutar DESC""",
        page="admin.chart_payments",
    )
    charts["payments"] = build_chart(
        {"type": "donut", "label": 0, "value": 1, "title": "Ödeme yöntemi dağılımı (TL)"},
        ["yontem", "tutar_tl"],
        [(r["yontem"], (r["tutar"] or 0) / 100.0) for r in pay])

    # 3) Yatay çubuk: en çok satan 8 ürün (bu ay)
    best = db.fetch_all(
        """SELECT p.name AS urun, SUM(oi.quantity) AS adet
             FROM order_items oi
             JOIN orders o ON o.id = oi.order_id
             JOIN products p ON p.id = oi.product_id
            WHERE o.status IN ('PAID','SHIPPED','COMPLETED')
              AND strftime('%Y-%m', o.order_date) = strftime('%Y-%m','now')
            GROUP BY p.id ORDER BY adet DESC LIMIT 8""",
        page="admin.chart_best",
    )
    charts["best"] = build_chart(
        {"type": "hbar", "label": 0, "value": 1, "title": "Bu ay en çok satılan ürünler (adet)"},
        ["urun", "adet"], [tuple(r) for r in best])

    # 4) Dikey çubuk: kategori bazında ciro
    cat = db.fetch_all(
        """SELECT c.name AS kategori,
                  SUM(oi.quantity * oi.unit_price_kurus) / 100 AS ciro
             FROM order_items oi
             JOIN orders o ON o.id = oi.order_id
             JOIN products p ON p.id = oi.product_id
             JOIN categories c ON c.id = p.category_id
            WHERE o.status IN ('PAID','SHIPPED','COMPLETED')
            GROUP BY c.id ORDER BY ciro DESC LIMIT 8""",
        page="admin.chart_category",
    )
    charts["category"] = build_chart(
        {"type": "bar", "label": 0, "value": 1, "title": "Kategori bazında ciro (TL)"},
        ["kategori", "ciro"], [tuple(r) for r in cat])

    # 5) Histogram: sipariş tutarı dağılımı
    baskets = db.fetch_all(
        """SELECT total_kurus / 100.0 AS sepet FROM sales""",
        page="admin.chart_baskets",
    )
    charts["basket"] = build_chart(
        {"type": "histogram", "label": 0, "value": 0, "title": "Sepet tutarı dağılımı (TL)"},
        ["sepet"], [tuple(r) for r in baskets])

    return render_template("admin/dashboard.html", kpi=kpi, daily=daily, chart=chart,
                           deltas=deltas, recent_orders=recent_orders[:4],
                           top_products=top_products, critical_items=critical_items,
                           charts=charts)


# ---------------------------------------------------------------------------
# Ürünler
# ---------------------------------------------------------------------------
@bp.route("/urunler")
@role_required("admin")
def products():
    q = (request.args.get("q") or "").strip()
    active = request.args.get("pasif", "0") == "1"
    page_no = _page()

    where = "WHERE (? = '' OR p.name LIKE '%' || ? || '%' OR p.sku = ?)"
    params = [q, q, q]
    if not active:
        where += " AND p.is_active = 1"

    total = db.scalar(f"SELECT COUNT(*) FROM products p {where}", params,
                      page="admin.products_count")
    rows = db.fetch_all(
        f"""SELECT p.*, c.name AS category_name, s.name AS supplier_name,
                   COALESCE((SELECT SUM(quantity) FROM inventory WHERE product_id = p.id), 0) AS total_stock
              FROM products p
              JOIN categories c ON c.id = p.category_id
              LEFT JOIN suppliers s ON s.id = p.supplier_id
              {where}
             ORDER BY p.id DESC
             LIMIT ? OFFSET ?""",
        params + [PER_PAGE, (page_no - 1) * PER_PAGE],
        page="admin.products_list",
    )
    pages = max(1, (total + PER_PAGE - 1) // PER_PAGE)
    return render_template("admin/products.html", products=rows, q=q, show_inactive=active,
                           page_no=page_no, pages=pages, total=total)


def _product_form_data():
    return {
        "categories": db.fetch_all("SELECT id, name FROM categories ORDER BY name",
                                   page="admin.form_categories"),
        "suppliers": db.fetch_all("SELECT id, name FROM suppliers ORDER BY name",
                                  page="admin.form_suppliers"),
    }


@bp.route("/urunler/yeni", methods=("GET", "POST"))
@role_required("admin")
def product_new():
    if request.method == "POST":
        error = _save_product(None)
        if error:
            flash(error, "danger")
        else:
            flash("Ürün eklendi.", "success")
            return redirect(url_for("admin.products"))
    return render_template("admin/product_form.html", product=None,
                           **_product_form_data())


@bp.route("/urunler/<int:product_id>/duzenle", methods=("GET", "POST"))
@role_required("admin")
def product_edit(product_id: int):
    product = db.fetch_one("SELECT * FROM products WHERE id = ?", (product_id,),
                           page="admin.product_get")
    if product is None:
        abort(404)

    if request.method == "POST":
        error = _save_product(product_id)
        if error:
            flash(error, "danger")
        else:
            flash("Ürün güncellendi.", "success")
            return redirect(url_for("admin.products"))
    return render_template("admin/product_form.html", product=product,
                           **_product_form_data())


def _save_product(product_id: int | None) -> str | None:
    form = request.form
    sku = (form.get("sku") or "").strip().upper()
    name = (form.get("name") or "").strip()
    category_id = form.get("category_id", type=int)
    supplier_id = form.get("supplier_id", type=int) or None
    unit = (form.get("unit") or "adet").strip()
    price = parse_money(form.get("price"))
    cost = parse_money(form.get("cost"), 0)
    requires_rx = 1 if form.get("requires_prescription") else 0
    is_active = 1 if form.get("is_active") else 0

    if not sku or not name:
        return "Stok kodu ve ürün adı zorunludur."
    if price is None or price < 0:
        return "Geçerli bir satış fiyatı girin."
    if cost is None or cost < 0:
        return "Geçerli bir maliyet girin."
    if not category_id:
        return "Kategori seçin."

    try:
        if product_id is None:
            # Ürün ve şube stok satırları tek transaction'da yazılır: biri
            # başarısız olursa ürün de eklenmez (kısmi kayıt kalmaz).
            with db.transaction():
                # lastrowid, log INSERT'inden ÖNCE yakalandığı için doğru id'yi verir.
                new_id = db.execute(
                    """INSERT INTO products (sku, name, category_id, supplier_id, unit,
                                             price_kurus, cost_kurus, requires_prescription, is_active)
                       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                    (sku, name, category_id, supplier_id, unit, price, cost,
                     requires_rx, is_active),
                    page="admin.product_insert",
                )
                # Yeni ürün her şubede sıfır stokla açılır
                db.execute(
                    """INSERT INTO inventory (product_id, branch_id, quantity, reorder_level)
                       SELECT ?, id, 0, 15 FROM branches""",
                    (new_id,),
                    page="admin.product_inventory_init",
                )
        else:
            db.execute(
                """UPDATE products
                      SET sku = ?, name = ?, category_id = ?, supplier_id = ?, unit = ?,
                          price_kurus = ?, cost_kurus = ?, requires_prescription = ?,
                          is_active = ?
                    WHERE id = ?""",
                (sku, name, category_id, supplier_id, unit, price, cost,
                 requires_rx, is_active, product_id),
                page="admin.product_update",
            )
    except sqlite3.IntegrityError as exc:
        if "UNIQUE" in str(exc):
            return f"'{sku}' stok kodu zaten kullanılıyor."
        return f"Kayıt hatası: {exc}"
    return None


@bp.route("/urunler/<int:product_id>/sil", methods=("POST",))
@role_required("admin")
def product_delete(product_id: int):
    try:
        db.execute("DELETE FROM products WHERE id = ?", (product_id,),
                   page="admin.product_delete")
        flash("Ürün silindi.", "success")
    except sqlite3.IntegrityError:
        # Geçmiş siparişlerde kullanılan ürün fiziksel olarak silinemez (ON DELETE RESTRICT).
        db.execute("UPDATE products SET is_active = 0 WHERE id = ?", (product_id,),
                   page="admin.product_deactivate")
        flash("Bu ürün geçmiş siparişlerde kullanıldığı için silinemedi; "
              "pasife alındı.", "warning")
    return redirect(url_for("admin.products"))


# ---------------------------------------------------------------------------
# Kategoriler
# ---------------------------------------------------------------------------
@bp.route("/kategoriler", methods=("GET", "POST"))
@role_required("admin")
def categories():
    if request.method == "POST":
        name = (request.form.get("name") or "").strip()
        parent_id = request.form.get("parent_id", type=int) or None
        description = (request.form.get("description") or "").strip() or None
        if len(name) < 2:
            flash("Kategori adı en az 2 karakter olmalı.", "danger")
        else:
            try:
                db.execute(
                    "INSERT INTO categories (name, parent_id, description) VALUES (?, ?, ?)",
                    (name, parent_id, description), page="admin.category_insert",
                )
                flash("Kategori eklendi.", "success")
            except sqlite3.IntegrityError:
                flash("Bu isimde bir kategori zaten var.", "danger")
        return redirect(url_for("admin.categories"))

    rows = db.fetch_all(
        """SELECT c.*, ust.name AS parent_name,
                  (SELECT COUNT(*) FROM products p WHERE p.category_id = c.id) AS product_count
             FROM categories c
             LEFT JOIN categories ust ON ust.id = c.parent_id
            ORDER BY COALESCE(c.parent_id, c.id), c.name""",
        page="admin.categories_list",
    )
    return render_template("admin/categories.html", categories=rows)


@bp.route("/kategoriler/<int:category_id>/sil", methods=("POST",))
@role_required("admin")
def category_delete(category_id: int):
    try:
        db.execute("DELETE FROM categories WHERE id = ?", (category_id,),
                   page="admin.category_delete")
        flash("Kategori silindi.", "success")
    except sqlite3.IntegrityError:
        flash("Kategoriye bağlı ürün veya alt kategori olduğu için silinemedi.", "danger")
    return redirect(url_for("admin.categories"))


# ---------------------------------------------------------------------------
# Stok
# ---------------------------------------------------------------------------
@bp.route("/stok", methods=("GET", "POST"))
@role_required("admin")
def inventory():
    if request.method == "POST":
        product_id = request.form.get("product_id", type=int)
        branch_id = request.form.get("branch_id", type=int)
        quantity = request.form.get("quantity", type=int)
        reorder = request.form.get("reorder_level", type=int)
        if None in (product_id, branch_id, quantity) or quantity < 0:
            flash("Geçersiz stok değeri.", "danger")
        else:
            db.execute(
                """UPDATE inventory
                      SET quantity = ?, reorder_level = COALESCE(?, reorder_level),
                          updated_at = datetime('now')
                    WHERE product_id = ? AND branch_id = ?""",
                (quantity, reorder, product_id, branch_id), page="admin.inventory_update",
            )
            flash("Stok güncellendi.", "success")
        return redirect(url_for("admin.inventory", sube=branch_id, dusuk=request.form.get("dusuk", "")))

    branch_id = request.args.get("sube", type=int) or 0
    low_only = request.args.get("dusuk") == "1"

    branches = db.fetch_all("SELECT id, name FROM branches ORDER BY id",
                            page="admin.inventory_branches")
    where, params = "WHERE 1 = 1", []
    if branch_id:
        where += " AND i.branch_id = ?"
        params.append(branch_id)
    if low_only:
        where += " AND i.quantity <= i.reorder_level"

    rows = db.fetch_all(
        f"""SELECT i.*, p.sku, p.name AS product_name, b.name AS branch_name
              FROM inventory i
              JOIN products p ON p.id = i.product_id
              JOIN branches b ON b.id = i.branch_id
              {where}
             ORDER BY (i.quantity <= i.reorder_level) DESC, i.quantity ASC, p.name
             LIMIT 200""",
        params, page="admin.inventory_list",
    )
    return render_template("admin/inventory.html", rows=rows, branches=branches,
                           branch_id=branch_id, low_only=low_only)


# ---------------------------------------------------------------------------
# Tedarikçiler
# ---------------------------------------------------------------------------
@bp.route("/tedarikciler", methods=("GET", "POST"))
@role_required("admin")
def suppliers():
    if request.method == "POST":
        name = (request.form.get("name") or "").strip()
        if len(name) < 2:
            flash("Tedarikçi adı gerekli.", "danger")
        else:
            try:
                db.execute(
                    """INSERT INTO suppliers (name, contact_name, phone, email, city)
                       VALUES (?, ?, ?, ?, ?)""",
                    (name, (request.form.get("contact_name") or "").strip() or None,
                     (request.form.get("phone") or "").strip() or None,
                     (request.form.get("email") or "").strip() or None,
                     (request.form.get("city") or "").strip() or None),
                    page="admin.supplier_insert",
                )
                flash("Tedarikçi eklendi.", "success")
            except sqlite3.IntegrityError:
                flash("Bu isimde tedarikçi zaten var.", "danger")
        return redirect(url_for("admin.suppliers"))

    rows = db.fetch_all(
        """SELECT s.*,
                  (SELECT COUNT(*) FROM products p WHERE p.supplier_id = s.id) AS product_count
             FROM suppliers s ORDER BY s.name""",
        page="admin.suppliers_list",
    )
    return render_template("admin/suppliers.html", suppliers=rows)


@bp.route("/tedarikciler/<int:supplier_id>/sil", methods=("POST",))
@role_required("admin")
def supplier_delete(supplier_id: int):
    """DELETE örneği: bağlı ürün varsa silme engellenir.

    Şemadaki FK `ON DELETE SET NULL` olduğu için veritabanı silmeye izin verir
    ve ürünlerin tedarikçi bağını boşaltır. Kayıt sahipliğini korumak için
    uygulama katmanında bağlı ürün kontrolü yapıyoruz: ürünü olan tedarikçi
    silinemez, önce ürünlerin tedarikçisi değiştirilmelidir.
    """
    product_count = db.scalar(
        "SELECT COUNT(*) FROM products WHERE supplier_id = ?",
        (supplier_id,), page="admin.supplier_product_count")
    if product_count:
        flash(f"Bu tedarikçiye bağlı {product_count} ürün var; silinemedi. "
              "Önce ürünlerin tedarikçisini değiştirin.", "danger")
        return redirect(url_for("admin.suppliers"))
    try:
        db.execute("DELETE FROM suppliers WHERE id = ?", (supplier_id,),
                   page="admin.supplier_delete")
        flash("Tedarikçi silindi.", "success")
    except sqlite3.IntegrityError:
        flash("Tedarikçi silinemedi: bağlı kayıt var.", "danger")
    return redirect(url_for("admin.suppliers"))


# ---------------------------------------------------------------------------
# Kullanıcılar
# ---------------------------------------------------------------------------
@bp.route("/kullanicilar")
@role_required("admin")
def users():
    q = (request.args.get("q") or "").strip()
    rows = db.fetch_all(
        """SELECT u.*,
                  (SELECT GROUP_CONCAT(r.code, ', ') FROM user_roles ur
                    JOIN roles r ON r.id = ur.role_id WHERE ur.user_id = u.id) AS role_codes,
                  (SELECT COUNT(*) FROM orders o WHERE o.customer_id = u.id) AS order_count
             FROM users u
            WHERE (? = '' OR u.full_name LIKE '%' || ? || '%' OR u.email LIKE '%' || ? || '%')
            ORDER BY u.id""",
        (q, q, q), page="admin.users_list",
    )
    return render_template("admin/users.html", users=rows, q=q)


@bp.route("/kullanicilar/<int:user_id>/durum", methods=("POST",))
@role_required("admin")
def toggle_user(user_id: int):
    if user_id == g.user["id"]:
        flash("Kendi hesabınızı devre dışı bırakamazsınız.", "warning")
        return redirect(url_for("admin.users"))
    db.execute("UPDATE users SET is_active = 1 - is_active WHERE id = ?", (user_id,),
               page="admin.user_toggle")
    flash("Kullanıcı durumu güncellendi.", "success")
    return redirect(url_for("admin.users"))


# ---------------------------------------------------------------------------
# Siparişler
# ---------------------------------------------------------------------------
@bp.route("/siparisler")
@role_required("admin")
def orders():
    status = request.args.get("durum") or ""
    channel = request.args.get("kanal") or ""
    q = (request.args.get("q") or "").strip()
    page_no = _page()

    where, params = "WHERE 1 = 1", []
    if status in ("PENDING", "PAID", "SHIPPED", "COMPLETED", "CANCELLED"):
        where += " AND o.status = ?"
        params.append(status)
    if channel in ("ONLINE", "POS"):
        where += " AND o.channel = ?"
        params.append(channel)
    if q:
        where += " AND (o.order_no LIKE '%' || ? || '%' OR u.full_name LIKE '%' || ? || '%')"
        params += [q, q]

    total = db.scalar(
        f"""SELECT COUNT(*) FROM orders o JOIN users u ON u.id = o.customer_id {where}""",
        params, page="admin.orders_count")
    rows = db.fetch_all(
        f"""SELECT o.*, u.full_name AS customer_name, b.name AS branch_name,
                   cs_u.full_name AS cashier_name,
                   (SELECT COALESCE(SUM(quantity * unit_price_kurus), 0)
                      FROM order_items WHERE order_id = o.id) AS subtotal_kurus,
                   s.total_kurus, s.invoice_no
              FROM orders o
              JOIN users u ON u.id = o.customer_id
              JOIN branches b ON b.id = o.branch_id
              LEFT JOIN cashiers cs ON cs.id = o.cashier_id
              LEFT JOIN users cs_u ON cs_u.id = cs.user_id
              LEFT JOIN sales s ON s.order_id = o.id
              {where}
             ORDER BY o.order_date DESC
             LIMIT ? OFFSET ?""",
        params + [PER_PAGE, (page_no - 1) * PER_PAGE], page="admin.orders_list",
    )
    pages = max(1, (total + PER_PAGE - 1) // PER_PAGE)
    return render_template("admin/orders.html", orders=rows, status=status,
                           channel=channel, q=q, page_no=page_no, pages=pages, total=total)


@bp.route("/siparisler/<int:order_id>")
@role_required("admin")
def order_detail(order_id: int):
    order = db.fetch_one(
        """SELECT o.*, u.full_name AS customer_name, u.email AS customer_email,
                  b.name AS branch_name, cs_u.full_name AS cashier_name,
                  s.invoice_no, s.subtotal_kurus, s.discount_kurus, s.total_kurus, s.sale_date
             FROM orders o
             JOIN users u ON u.id = o.customer_id
             JOIN branches b ON b.id = o.branch_id
             LEFT JOIN cashiers cs ON cs.id = o.cashier_id
             LEFT JOIN users cs_u ON cs_u.id = cs.user_id
             LEFT JOIN sales s ON s.order_id = o.id
            WHERE o.id = ?""",
        (order_id,), page="admin.order_detail",
    )
    if order is None:
        abort(404)
    items = db.fetch_all(
        """SELECT oi.*, p.name, p.sku FROM order_items oi
             JOIN products p ON p.id = oi.product_id WHERE oi.order_id = ?""",
        (order_id,), page="admin.order_items",
    )
    payments = db.fetch_all(
        "SELECT * FROM payments WHERE sale_id = (SELECT id FROM sales WHERE order_id = ?)",
        (order_id,), page="admin.order_payments",
    )
    return render_template("admin/order_detail.html", order=order, items=items,
                           payments=payments)


@bp.route("/siparisler/<int:order_id>/durum", methods=("POST",))
@role_required("admin")
def order_status(order_id: int):
    new_status = request.form.get("status")
    if new_status not in ("PENDING", "PAID", "SHIPPED", "COMPLETED", "CANCELLED"):
        flash("Geçersiz durum.", "danger")
    else:
        db.execute("UPDATE orders SET status = ? WHERE id = ?", (new_status, order_id),
                   page="admin.order_status_update")
        flash("Sipariş durumu güncellendi.", "success")
    return redirect(url_for("admin.order_detail", order_id=order_id))


# ---------------------------------------------------------------------------
# Hayvanlar & randevular
# ---------------------------------------------------------------------------
@bp.route("/hayvanlar")
@role_required("admin")
def pets():
    q = (request.args.get("q") or "").strip()
    rows = db.fetch_all(
        """SELECT pet.*, u.full_name AS owner_name,
                  (SELECT COUNT(*) FROM appointments a WHERE a.pet_id = pet.id) AS visit_count,
                  (SELECT MAX(scheduled_at) FROM appointments a WHERE a.pet_id = pet.id) AS last_visit
             FROM pets pet JOIN users u ON u.id = pet.owner_id
            WHERE (? = '' OR pet.name LIKE '%' || ? || '%' OR u.full_name LIKE '%' || ? || '%')
            ORDER BY pet.name""",
        (q, q, q), page="admin.pets_list",
    )
    return render_template("admin/pets.html", pets=rows, q=q)


@bp.route("/randevular")
@role_required("admin")
def appointments():
    status = request.args.get("durum") or ""
    where, params = "WHERE 1 = 1", []
    if status in ("SCHEDULED", "COMPLETED", "CANCELLED", "NO_SHOW"):
        where += " AND a.status = ?"
        params.append(status)
    rows = db.fetch_all(
        f"""SELECT a.*, pet.name AS pet_name, pet.species, u.full_name AS owner_name,
                   v.full_name AS vet_name, b.name AS branch_name
              FROM appointments a
              JOIN pets pet ON pet.id = a.pet_id
              JOIN users u ON u.id = pet.owner_id
              JOIN users v ON v.id = a.vet_id
              JOIN branches b ON b.id = a.branch_id
              {where}
             ORDER BY a.scheduled_at DESC LIMIT 200""",
        params, page="admin.appointments_list",
    )
    return render_template("admin/appointments.html", appointments=rows, status=status)


# ---------------------------------------------------------------------------
# Raporlar
# ---------------------------------------------------------------------------
@bp.route("/raporlar")
@role_required("admin")
def reports():
    return render_template("admin/reports.html", reports=REPORTS)


@bp.route("/raporlar/<key>")
@role_required("admin")
def report_detail(key: str):
    report = get_report(key)
    if report is None:
        abort(404)

    cur_rows = db.fetch_all(report["sql"], report["params"], page=f"report.{key}")
    headers, rows = [], []
    if cur_rows:
        headers = list(cur_rows[0].keys())
        rows = [tuple(r) for r in cur_rows]
    elif key == "r03_aylik_satis_ozeti":
        headers = ["Satış Adedi", "Toplam Ciro (TL)", "Toplam İndirim (TL)",
                   "Ortalama Sepet (TL)", "Farklı Müşteri"]

    return render_template("admin/report_detail.html", report=report,
                           headers=headers, rows=rows)


@bp.route("/raporlar/<key>/csv")
@role_required("admin")
def report_csv(key: str):
    report = get_report(key)
    if report is None:
        abort(404)
    cur_rows = db.fetch_all(report["sql"], report["params"], page=f"report.{key}")
    headers = list(cur_rows[0].keys()) if cur_rows else []
    rows = [tuple(r) for r in cur_rows]
    return _csv_response(rows, headers, f"vetcare_{key}.csv")


# ---------------------------------------------------------------------------
# SQL günlüğü  (hocanın görmek istediği sorgu/komut kayıtları)
# ---------------------------------------------------------------------------
@bp.route("/sql-gunlugu")
@role_required("admin")
def sql_log():
    stmt = (request.args.get("tip") or "").upper()
    page_filter = request.args.get("sayfa_adi") or ""
    q = (request.args.get("q") or "").strip()
    # Oturum sorguları her sayfa yüklemesinde tekrarlandığı için varsayılan olarak gizlenir.
    hide_session = request.args.get("oturum", "0") != "1"
    page_no = _page()

    where, params = "WHERE 1 = 1", []
    if hide_session:
        where += " AND (page IS NULL OR page NOT LIKE 'auth.session%')"
    if stmt in ("SELECT", "INSERT", "UPDATE", "DELETE", "CREATE", "DROP", "PRAGMA", "BEGIN", "COMMIT"):
        where += " AND statement_type = ?"
        params.append(stmt)
    if page_filter:
        where += " AND page LIKE ?"
        params.append(f"%{page_filter}%")
    if q:
        where += " AND (sql_text LIKE '%' || ? || '%' OR params_json LIKE '%' || ? || '%'"
        where += " OR user_email LIKE '%' || ? || '%')"
        params += [q, q, q]

    total = db.scalar(f"SELECT COUNT(*) FROM query_log {where}", params,
                      page="admin.sql_log_count")
    rows = db.fetch_all(
        f"""SELECT ql.*, u.full_name AS user_name
              FROM query_log ql
              LEFT JOIN users u ON u.id = ql.user_id
              {where}
             ORDER BY ql.id DESC
             LIMIT ? OFFSET ?""",
        params + [PER_PAGE, (page_no - 1) * PER_PAGE], page="admin.sql_log_list",
    )

    pages = max(1, (total + PER_PAGE - 1) // PER_PAGE)
    stats = db.fetch_one(
        """SELECT COUNT(*) AS total,
                  SUM(CASE WHEN statement_type = 'SELECT' THEN 1 ELSE 0 END) AS selects,
                  SUM(CASE WHEN statement_type = 'INSERT' THEN 1 ELSE 0 END) AS inserts,
                  SUM(CASE WHEN statement_type = 'UPDATE' THEN 1 ELSE 0 END) AS updates,
                  SUM(CASE WHEN statement_type = 'DELETE' THEN 1 ELSE 0 END) AS deletes,
                  ROUND(AVG(duration_ms), 2) AS avg_ms
             FROM query_log""",
        page="admin.sql_log_stats",
    )

    return render_template("admin/sql_log.html", rows=rows, stats=stats, stmt=stmt,
                           page_filter=page_filter, q=q, page_no=page_no, pages=pages,
                           total=total, hide_session=hide_session)


@bp.route("/sql-gunlugu.csv")
@role_required("admin")
def sql_log_csv():
    rows = db.fetch_all(
        """SELECT id, executed_at, user_email, role_code, page, statement_type,
                  row_count, duration_ms, sql_text, params_json
             FROM query_log ORDER BY id DESC LIMIT 5000""",
        page="admin.sql_log_csv",
    )
    headers = ["ID", "Zaman", "Kullanıcı", "Rol", "Sayfa", "Tip", "Satır",
               "Süre (ms)", "SQL", "Parametreler"]
    return _csv_response([tuple(r) for r in rows], headers, "vetcare_sql_gunlugu.csv")


# ---------------------------------------------------------------------------
# İşlem kapsamı: ekleme / silme / güncelleme / listeleme / sorgulama /
# analiz / görselleştirme / raporlama — her biri ekran + SQL + canlı kanıt
# ---------------------------------------------------------------------------
OPERATIONS = [
    {
        "key": "insert", "no": 1, "title": "Veri ekleme",
        "statement": "INSERT",
        "desc": "Yeni kayıt oluşturan tüm formlar. Her ekleme tek transaction "
                "içinde çalışır, birleşik kayıtlar (ürün + şube stoğu) birlikte yazılır.",
        "sql": """INSERT INTO products (sku, name, category_id, price_kurus, is_active)
VALUES ('KTM-099', 'Yetişkin Kedi Maması 2 kg', 2, 24500, 1);""",
        "screens": [
            ("admin.product_new", "Ürün ekle"),
            ("admin.categories", "Kategori ekle"),
            ("admin.suppliers", "Tedarikçi ekle"),
            ("admin.inventory", "Stok girişi"),
            ("shop.appointment_new", "Randevu al"),
            ("shop.my_pets", "Hayvan kaydı"),
            ("staff.pos", "POS satışı"),
        ],
        "pages": ["admin.product_insert", "admin.product_inventory_init",
                  "admin.category_insert", "admin.supplier_insert",
                  "shop.appointment_insert", "shop.pet_insert",
                  "shop.checkout_order", "staff.pos_order"],
    },
    {
        "key": "update", "no": 2, "title": "Veri güncelleme",
        "statement": "UPDATE",
        "desc": "Kayıt düzenleme, stok düzeltme, durum değiştirme ve randevu "
                "erteleme. UPDATE'lerin WHERE koşulunda sahiplik/rol filtresi vardır.",
        "sql": """UPDATE products
   SET price_kurus = 25900, is_active = 1
 WHERE id = 42;""",
        "screens": [
            ("admin.product_edit", "Ürün düzenle", {"product_id": "$product_id"}),
            ("admin.inventory", "Stok düzelt"),
            ("admin.toggle_user", "Kullanıcı durumu", {"user_id": "$user_id"}),
            ("admin.order_status", "Sipariş durumu", {"order_id": "$order_id"}),
            ("staff.vet_appointment_detail", "Muayene kaydı", {"appointment_id": "$appointment_id"}),
            ("shop.appointment_reschedule", "Randevu ertele"),
            ("shop.pet_edit", "Hayvan düzenle"),
        ],
        "pages": ["admin.product_update", "admin.inventory_update",
                  "admin.user_toggle", "admin.order_status",
                  "staff.vet_update_appointment", "shop.appointment_reschedule",
                  "shop.pet_update"],
    },
    {
        "key": "delete", "no": 3, "title": "Veri silme",
        "statement": "DELETE",
        "desc": "Fiziksel silme ve iptal. Geçmiş satışı olan ürün FK kısıtı "
                "nedeniyle silinmez, otomatik olarak pasife alınır.",
        "sql": """DELETE FROM suppliers
 WHERE id = 12;      -- bağlı ürün varsa FK hatası verir""",
        "screens": [
            ("admin.products", "Ürün sil / pasife al"),
            ("admin.categories", "Kategori sil"),
            ("admin.suppliers", "Tedarikçi sil"),
            ("shop.my_pets", "Hayvan sil"),
            ("shop.my_appointments", "Randevu iptal"),
        ],
        "pages": ["admin.product_delete", "admin.product_deactivate",
                  "admin.category_delete", "admin.supplier_delete",
                  "shop.pet_delete", "shop.appointment_cancel"],
    },
    {
        "key": "list", "no": 4, "title": "Veri listeleme",
        "statement": "SELECT",
        "desc": "Tüm tablolar için sayfalı listeler, arama, kategori filtresi "
                "ve rol bazlı sahiplik filtresi (? parametreli, injection'a kapalı).",
        "sql": """SELECT p.sku, p.name, c.name AS kategori, p.price_kurus
  FROM products p
  JOIN categories c ON c.id = p.category_id
 WHERE p.is_active = 1
 ORDER BY p.name
 LIMIT 24 OFFSET 0;""",
        "screens": [
            ("shop.index", "Ürün vitrini"),
            ("admin.products", "Ürün listesi"),
            ("admin.orders", "Siparişler"),
            ("admin.appointments", "Randevular"),
            ("admin.users", "Kullanıcılar"),
            ("admin.sql_log", "SQL günlüğü"),
        ],
        "pages": ["shop.catalog", "admin.products_list", "admin.orders_list",
                  "admin.appointments_list", "admin.users_list"],
    },
    {
        "key": "query", "no": 5, "title": "Sorgulama",
        "statement": "SELECT",
        "desc": "88 sorguluk katalog: numara, ad, amaç, teknik, SQL kodu, "
                "çalıştırma, parametre girişi, sonuç tablosu ve kayıt sayısı. "
                "Serbest SQL yazılamaz (kontrolsüz komut engelli).",
        "sql": """SELECT a.scheduled_at, pet.name, u.full_name AS sahip
  FROM appointments a
  JOIN pets  pet ON pet.id = a.pet_id
  JOIN users u   ON u.id  = pet.owner_id
 WHERE a.status = ?          -- parametre
 ORDER BY a.scheduled_at;""",
        "screens": [("explorer.index", "SQL sorgu paneli")],
        "pages": ["explorer."],
        "count_sql": "SELECT COUNT(*) FROM query_log WHERE page LIKE 'explorer.%'",
    },
    {
        "key": "analysis", "no": 6, "title": "Analiz",
        "statement": "SELECT",
        "desc": "10 ileri düzey analiz: müşteri yaşam boyu değeri, RFM, stok "
                "devir hızı, ürün kârlılığı, aylık büyüme, hekim iş yükü, "
                "reçete dönüşümü, şube kıyaslaması, sadakat ve iade oranı.",
        "sql": """-- Müşteri yaşam boyu değeri (CLV) ve segment
SELECT u.full_name,
       SUM(s.total_kurus) / 100.0                       AS clv_tl,
       COUNT(DISTINCT o.id)                             AS siparis,
       CASE WHEN SUM(s.total_kurus) > 500000 THEN 'VIP'
            WHEN SUM(s.total_kurus) > 200000 THEN 'Sadık'
            ELSE 'Yeni' END                             AS segment
  FROM users u
  JOIN orders o ON o.customer_id = u.id
  JOIN sales  s ON s.order_id   = o.id
 GROUP BY u.id
 ORDER BY clv_tl DESC;""",
        "screens": [("admin.reports", "Analiz raporları")],
        "pages": ["admin.report_", "report."],
    },
    {
        "key": "chart", "no": 7, "title": "Görselleştirme",
        "statement": "SELECT",
        "desc": "Sunucu tarafında üretilen SVG grafikler: çubuk, yatay çubuk, "
                "çizgi, alan, halka, dağılım, ısı haritası ve histogram. "
                "Harici JS/CDN gerekmez, çevrimdışı çalışır.",
        "sql": """-- Grafiğe veri sağlayan toplulaştırma (halka grafik)
SELECT c.name AS kategori,
       SUM(oi.quantity * oi.unit_price_kurus) / 100.0 AS ciro_tl
  FROM order_items oi
  JOIN products   p ON p.id = oi.product_id
  JOIN categories c ON c.id = p.category_id
 GROUP BY c.id
 ORDER BY ciro_tl DESC;""",
        "screens": [("admin.dashboard", "Panel grafikleri"),
                    ("admin.reports", "Rapor grafikleri"),
                    ("explorer.detail", "Sorgu grafiği", {"query_id": 1})],
        "pages": ["admin.dashboard_", "admin.chart_"],
    },
    {
        "key": "report", "no": 8, "title": "Raporlama",
        "statement": "SELECT",
        "desc": "10 hazır rapor, CSV dışa aktarma, SQL çalışma günlüğü ve "
                "teslim edilen PDF proje raporu (ekran görüntüleriyle).",
        "sql": """-- R07: kritik stok raporu
SELECT p.name AS urun, b.name AS sube,
       i.quantity AS mevcut, i.reorder_level AS kritik
  FROM inventory i
  JOIN products p ON p.id = i.product_id
  JOIN branches b ON b.id = i.branch_id
 WHERE i.quantity <= i.reorder_level
 ORDER BY i.quantity;""",
        "screens": [("admin.reports", "Raporlar"),
                    ("admin.report_detail", "Rapor detayı + CSV", {"key": "r07_kritik_stok"}),
                    ("admin.sql_log", "SQL günlüğü")],
        "pages": ["admin.report_", "report.", "admin.sql_log"],
    },
]


def _link_samples() -> dict:
    """Dinamik ekranlar için örnek kayıt kimlikleri (linkler 404 vermesin)."""
    return {
        "product_id": db.scalar("SELECT MIN(id) FROM products",
                                page="admin.operations_sample"),
        "appointment_id": db.scalar(
            "SELECT MIN(id) FROM appointments WHERE status = 'COMPLETED'",
            page="admin.operations_sample"),
        "user_id": db.scalar("SELECT MIN(id) FROM users",
                             page="admin.operations_sample"),
        "order_id": db.scalar("SELECT MIN(id) FROM orders",
                              page="admin.operations_sample"),
    }


def _resolve_screens(screens, samples):
    out = []
    for entry in screens:
        endpoint, label = entry[0], entry[1]
        values = entry[2] if len(entry) > 2 else {}
        resolved = {}
        for key, value in values.items():
            if isinstance(value, str) and value.startswith("$"):
                resolved[key] = samples.get(value[1:])
            else:
                resolved[key] = value
        try:
            href = url_for(endpoint, **resolved)
        except Exception:                     # link kurulamazsa gizle
            continue
        out.append({"label": label, "href": href})
    return out


def _operation_evidence(op):
    """Her işlem için canlı kanıt: ekranlarda kaç kez çalıştığı."""
    if op.get("count_sql"):
        total = db.scalar(op["count_sql"], page="admin.operations_evidence")
    else:
        clauses, params = [], []
        for prefix in op["pages"]:
            if prefix.endswith((".", "_")):
                clauses.append("page LIKE ?")
                params.append(prefix + "%")
            else:
                clauses.append("page = ?")
                params.append(prefix)
        total = db.scalar(
            f"SELECT COUNT(*) FROM query_log WHERE ({' OR '.join(clauses)})",
            params, page="admin.operations_evidence",
        )
    statements = db.scalar(
        "SELECT COUNT(*) FROM query_log WHERE statement_type = ?",
        (op["statement"],), page="admin.operations_evidence2",
    )
    return int(total or 0), int(statements or 0)


@bp.route("/islemler")
@role_required("admin")
def operations():
    samples = _link_samples()
    rows = []
    for op in OPERATIONS:
        runs, statement_total = _operation_evidence(op)
        rows.append({**op, "runs": runs, "statement_total": statement_total,
                     "links": _resolve_screens(op["screens"], samples)})

    totals = db.fetch_one(
        """SELECT COUNT(*)                                                   AS total,
                  SUM(statement_type = 'SELECT')                             AS selects,
                  SUM(statement_type = 'INSERT')                             AS inserts,
                  SUM(statement_type = 'UPDATE')                             AS updates,
                  SUM(statement_type = 'DELETE')                             AS deletes,
                  COUNT(DISTINCT page)                                       AS pages
             FROM query_log""",
        page="admin.operations_totals",
    )
    return render_template("admin/operations.html", operations=rows, totals=totals)
