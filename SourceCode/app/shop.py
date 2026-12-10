"""Müşteri tarafı: vitrin, sepet, sipariş, hayvan kayıtları."""
from __future__ import annotations

import datetime
import sqlite3

from flask import (Blueprint, abort, flash, g, redirect, render_template,
                   request, session, url_for)

from . import db
from .auth import login_required

bp = Blueprint("shop", __name__)

PER_PAGE = 24


def _page() -> int:
    try:
        return max(1, int(request.args.get("sayfa", 1)))
    except ValueError:
        return 1


# ---------------------------------------------------------------------------
# Yardımcılar
# ---------------------------------------------------------------------------
def _cart() -> dict:
    return session.setdefault("cart", {})


def _cart_items():
    """Sepetteki ürünleri veritabanından tazeler (fiyat/stok güncel kalsın)."""
    cart = _cart()
    if not cart:
        return [], 0
    ids = [int(pid) for pid in cart.keys()]
    placeholders = ",".join("?" * len(ids))
    rows = db.fetch_all(
        f"""SELECT p.id, p.sku, p.name, p.price_kurus, p.unit,
                   c.name AS category_name,
                   COALESCE((SELECT SUM(quantity) FROM inventory
                              WHERE product_id = p.id), 0) AS stock
              FROM products p
              JOIN categories c ON c.id = p.category_id
             WHERE p.id IN ({placeholders})""",
        ids, page="shop.cart_items",
    )
    items, total = [], 0
    for row in rows:
        qty = int(cart.get(str(row["id"]), 0))
        if qty <= 0:
            continue
        line = qty * row["price_kurus"]
        total += line
        items.append({"product": row, "quantity": qty, "line_total": line})
    items.sort(key=lambda x: x["product"]["name"])
    return items, total


# ---------------------------------------------------------------------------
# Vitrin
# ---------------------------------------------------------------------------
@bp.route("/")
def index():
    q = (request.args.get("q") or "").strip()
    category_id = request.args.get("kategori", type=int) or 0
    page_no = _page()

    where = """WHERE p.is_active = 1
                 AND (? = '' OR p.name LIKE '%' || ? || '%' OR p.sku = ?)
                 AND (? = 0 OR c.id = ? OR c.parent_id = ?)"""
    params = [q, q, q, category_id, category_id, category_id]

    total = db.scalar(
        f"""SELECT COUNT(*) FROM products p JOIN categories c ON c.id = p.category_id {where}""",
        params, page="shop.catalog_count")

    products = db.fetch_all(
        f"""SELECT p.id, p.sku, p.name, p.price_kurus, p.unit,
                   p.requires_prescription,
                   c.name AS category_name,
                   COALESCE((SELECT SUM(quantity) FROM inventory
                              WHERE product_id = p.id), 0) AS stock
              FROM products p
              JOIN categories c ON c.id = p.category_id
              {where}
             ORDER BY c.id, p.name
             LIMIT ? OFFSET ?""",
        params + [PER_PAGE, (page_no - 1) * PER_PAGE],
        page="shop.catalog",
    )

    categories = db.fetch_all(
        """SELECT c.id, c.name, c.parent_id,
                  (SELECT COUNT(*) FROM products p
                    JOIN categories cc ON cc.id = p.category_id
                   WHERE cc.id = c.id OR cc.parent_id = c.id) AS product_count
             FROM categories c
            ORDER BY COALESCE(c.parent_id, c.id), c.parent_id IS NOT NULL, c.name""",
        page="shop.categories",
    )

    all_count = db.scalar("SELECT COUNT(*) FROM products WHERE is_active = 1",
                          page="shop.all_count")

    return render_template("shop/index.html", products=products, categories=categories,
                           q=q, category_id=category_id, total=total, page_no=page_no,
                           all_count=all_count,
                           pages=max(1, (total + PER_PAGE - 1) // PER_PAGE))


@bp.route("/urun/<int:product_id>")
def product_detail(product_id: int):
    product = db.fetch_one(
        """SELECT p.*, c.name AS category_name, s.name AS supplier_name
             FROM products p
             JOIN categories c ON c.id = p.category_id
             LEFT JOIN suppliers s ON s.id = p.supplier_id
            WHERE p.id = ?""",
        (product_id,), page="shop.product_detail",
    )
    if product is None:
        abort(404)

    stock = db.fetch_all(
        """SELECT b.name, i.quantity
             FROM inventory i JOIN branches b ON b.id = i.branch_id
            WHERE i.product_id = ?
            ORDER BY b.id""",
        (product_id,), page="shop.product_stock",
    )
    return render_template("shop/product.html", product=product, stock=stock)


# ---------------------------------------------------------------------------
# Sepet
# ---------------------------------------------------------------------------
@bp.route("/sepet")
def cart():
    items, total = _cart_items()
    return render_template("shop/cart.html", items=items, total=total)


@bp.route("/sepet/ekle", methods=("POST",))
def add_to_cart():
    product_id = request.form.get("product_id", type=int)
    quantity = max(1, request.form.get("quantity", 1, type=int) or 1)
    if not product_id:
        abort(400)

    product = db.fetch_one(
        "SELECT id, name, is_active FROM products WHERE id = ?", (product_id,),
        page="shop.add_lookup",
    )
    if product is None or not product["is_active"]:
        flash("Ürün bulunamadı.", "danger")
        return redirect(url_for("shop.index"))

    cart_data = _cart()
    key = str(product_id)
    cart_data[key] = min(int(cart_data.get(key, 0)) + quantity, 99)
    session["cart"] = cart_data
    flash(f"{product['name']} sepete eklendi.", "success")

    if g.get("user") is None:
        flash("Siparişi tamamlamak için giriş yapmalısınız.", "warning")
        return redirect(url_for("auth.login", next=url_for("shop.cart")))
    return redirect(request.form.get("next") or request.referrer or url_for("shop.index"))


@bp.route("/sepet/guncelle", methods=("POST",))
def update_cart():
    cart_data = _cart()
    for key, value in request.form.items():
        if not key.startswith("qty_"):
            continue
        pid = key[4:]
        try:
            qty = int(value)
        except ValueError:
            continue
        if qty <= 0:
            cart_data.pop(pid, None)
        else:
            cart_data[pid] = min(qty, 99)
    session["cart"] = cart_data
    flash("Sepet güncellendi.", "info")
    return redirect(url_for("shop.cart"))


@bp.route("/sepet/cikar/<int:product_id>", methods=("POST",))
def remove_from_cart(product_id: int):
    cart_data = _cart()
    cart_data.pop(str(product_id), None)
    session["cart"] = cart_data
    flash("Ürün sepetten çıkarıldı.", "info")
    return redirect(url_for("shop.cart"))


# ---------------------------------------------------------------------------
# Sipariş tamamlama
# ---------------------------------------------------------------------------
@bp.route("/siparis-ver", methods=("GET", "POST"))
@login_required
def checkout():
    items, subtotal = _cart_items()
    if not items:
        flash("Sepetiniz boş.", "warning")
        return redirect(url_for("shop.index"))

    branches = db.fetch_all("SELECT id, name, district FROM branches ORDER BY id",
                            page="shop.checkout_branches")

    if request.method == "POST":
        branch_id = request.form.get("branch_id", type=int)
        payment_method = request.form.get("payment_method", "CARD")
        notes = (request.form.get("notes") or "").strip() or None

        if branch_id not in {b["id"] for b in branches}:
            flash("Geçerli bir şube seçin.", "danger")
            return redirect(url_for("shop.checkout"))
        if payment_method not in ("CARD", "ONLINE", "TRANSFER"):
            payment_method = "CARD"

        # Stok ön kontrolü (trigger yine de son sözü söyler)
        for item in items:
            pid = item["product"]["id"]
            available = db.scalar(
                "SELECT quantity FROM inventory WHERE product_id = ? AND branch_id = ?",
                (pid, branch_id), page="shop.stock_check",
            ) or 0
            if available < item["quantity"]:
                flash(f"'{item['product']['name']}' için yeterli stok yok "
                      f"(mevcut: {available}).", "danger")
                return redirect(url_for("shop.cart"))

        discount = 0
        total = subtotal - discount

        try:
            with db.transaction():
                order_id = db.execute(
                    """INSERT INTO orders (order_no, customer_id, branch_id, cashier_id,
                                           channel, status, notes)
                       VALUES (?, ?, ?, NULL, 'ONLINE', 'PAID', ?)""",
                    (_next_order_no(), g.user["id"], branch_id, notes),
                    page="shop.checkout_order",
                )
                db.execute_many(
                    """INSERT INTO order_items (order_id, product_id, quantity, unit_price_kurus)
                       VALUES (?, ?, ?, ?)""",
                    [(order_id, item["product"]["id"], item["quantity"],
                      item["product"]["price_kurus"]) for item in items],
                    page="shop.checkout_items",
                )
                sale_id = db.execute(
                    """INSERT INTO sales (order_id, invoice_no, subtotal_kurus,
                                          discount_kurus, total_kurus)
                       VALUES (?, ?, ?, ?, ?)""",
                    (order_id, _next_invoice_no(), subtotal, discount, total),
                    page="shop.checkout_sale",
                )
                db.execute(
                    """INSERT INTO payments (sale_id, method, amount_kurus, reference)
                       VALUES (?, ?, ?, ?)""",
                    (sale_id, payment_method, total, "ONLINE-ODEME"),
                    page="shop.checkout_payment",
                )
        except sqlite3.IntegrityError as exc:
            flash(f"Sipariş oluşturulamadı (stok/kısıt hatası): {exc}", "danger")
            return redirect(url_for("shop.cart"))

        session["cart"] = {}
        flash("Siparişiniz alındı. Teşekkürler!", "success")
        return redirect(url_for("shop.order_detail", order_id=order_id))

    return render_template("shop/checkout.html", items=items, subtotal=subtotal,
                           branches=branches)


def _next_order_no() -> str:
    """Sipariş numarası: tarih + sıra + mikrosaniye eki (UNIQUE güvenli)."""
    now = datetime.datetime.now()
    seq = db.scalar("SELECT COALESCE(MAX(id), 0) + 1 FROM orders",
                    page="shop.next_order_no")
    return f"SIP-{now:%Y%m%d}-{seq:05d}-{now.microsecond:06d}"


def _next_invoice_no() -> str:
    """Fatura numarası: tarih + sıra + mikrosaniye eki (UNIQUE güvenli)."""
    now = datetime.datetime.now()
    seq = db.scalar("SELECT COALESCE(MAX(id), 0) + 1 FROM sales",
                    page="shop.next_invoice_no")
    return f"FTR-{now:%Y%m%d}-{seq:06d}-{now.microsecond:06d}"


# ---------------------------------------------------------------------------
# Müşterinin kendi siparişleri  (rol bazlı sahiplik kontrolü)
# ---------------------------------------------------------------------------
@bp.route("/siparislerim")
@login_required
def my_orders():
    orders = db.fetch_all(
        """SELECT o.id, o.order_no, o.status, o.order_date, o.channel,
                  b.name AS branch_name,
                  COUNT(oi.id)                                AS line_count,
                  COALESCE(SUM(oi.quantity), 0)               AS item_count,
                  COALESCE(SUM(oi.quantity * oi.unit_price_kurus), 0) AS subtotal_kurus,
                  s.total_kurus, s.invoice_no
             FROM orders o
             JOIN branches b ON b.id = o.branch_id
             LEFT JOIN order_items oi ON oi.order_id = o.id
             LEFT JOIN sales s ON s.order_id = o.id
            WHERE o.customer_id = ?          -- sahiplik filtresi
            GROUP BY o.id
            ORDER BY o.order_date DESC""",
        (g.user["id"],), page="shop.my_orders",
    )
    return render_template("shop/my_orders.html", orders=orders)


@bp.route("/siparislerim/<int:order_id>")
@login_required
def order_detail(order_id: int):
    # WHERE koşulunda customer_id olması, başka müşterinin siparişine
    # erişimi veritabanı seviyesinde engeller.
    order = db.fetch_one(
        """SELECT o.*, b.name AS branch_name, s.invoice_no, s.subtotal_kurus,
                  s.discount_kurus, s.total_kurus, s.sale_date
             FROM orders o
             JOIN branches b ON b.id = o.branch_id
             LEFT JOIN sales s ON s.order_id = o.id
            WHERE o.id = ? AND o.customer_id = ?""",
        (order_id, g.user["id"]), page="shop.order_detail",
    )
    if order is None:
        abort(404)

    items = db.fetch_all(
        """SELECT oi.*, p.name, p.sku, p.unit
             FROM order_items oi JOIN products p ON p.id = oi.product_id
            WHERE oi.order_id = ?""",
        (order_id,), page="shop.order_items",
    )
    payments = db.fetch_all(
        "SELECT * FROM payments WHERE sale_id = (SELECT id FROM sales WHERE order_id = ?)",
        (order_id,), page="shop.order_payments",
    )
    return render_template("shop/order_detail.html", order=order, items=items,
                           payments=payments)


# ---------------------------------------------------------------------------
# Hayvan kayıtları
# ---------------------------------------------------------------------------
@bp.route("/hayvanlarim", methods=("GET", "POST"))
@login_required
def my_pets():
    if request.method == "POST":
        name = (request.form.get("name") or "").strip()
        species = request.form.get("species") or "Kedi"
        breed = (request.form.get("breed") or "").strip() or None
        birth_date = request.form.get("birth_date") or None
        weight = request.form.get("weight_kg", type=float)
        gender = request.form.get("gender") or None
        notes = (request.form.get("notes") or "").strip() or None

        if len(name) < 2:
            flash("Hayvan adı en az 2 karakter olmalı.", "danger")
        elif species not in ("Kedi", "Köpek", "Kuş", "Tavşan", "Diğer"):
            flash("Geçersiz tür.", "danger")
        else:
            db.execute(
                """INSERT INTO pets (owner_id, name, species, breed, birth_date,
                                     weight_kg, gender, notes)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?)""",
                (g.user["id"], name, species, breed, birth_date, weight, gender, notes),
                page="shop.pet_insert",
            )
            flash(f"{name} kaydı oluşturuldu.", "success")
        return redirect(url_for("shop.my_pets"))

    pets = db.fetch_all(
        """SELECT pet.*,
                  (SELECT COUNT(*) FROM appointments a WHERE a.pet_id = pet.id) AS visit_count
             FROM pets pet
            WHERE pet.owner_id = ?          -- sahiplik filtresi
            ORDER BY pet.name""",
        (g.user["id"],), page="shop.my_pets",
    )
    return render_template("shop/my_pets.html", pets=pets)
