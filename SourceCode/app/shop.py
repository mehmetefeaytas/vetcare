"""Müşteri tarafı: vitrin, sepet, sipariş, hayvan kayıtları."""
from __future__ import annotations

import datetime
import sqlite3

from flask import (Blueprint, abort, flash, g, redirect, render_template,
                   request, session, url_for)

from . import db
from .auth import login_required
from .image_credits import PHOTO_CREDITS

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
        next_url = request.form.get("next") or ""
        if next_url.startswith("/") and not next_url.startswith("//"):
            return redirect(next_url)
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


# ---------------------------------------------------------------------------
# Görsel kaynakları (lisans atıfları)
# ---------------------------------------------------------------------------
@bp.route("/gorsel-kaynaklari")
def image_credits():
    return render_template("shop/image_credits.html", credits=PHOTO_CREDITS)


# ---------------------------------------------------------------------------
# Randevu alma  (INSERT) / listeleme (SELECT) / iptal (UPDATE)
# ---------------------------------------------------------------------------
def _vets():
    """Randevu alınabilecek veterinerler (rol tablosundan gelir)."""
    return db.fetch_all(
        """SELECT u.id, u.full_name
             FROM users u
             JOIN user_roles ur ON ur.user_id = u.id
             JOIN roles r       ON r.id = ur.role_id
            WHERE r.code = 'vet' AND u.is_active = 1
            ORDER BY u.full_name""",
        page="shop.vet_list",
    )


def _my_pets():
    """Oturumdaki müşterinin hayvanları (sahiplik filtresi)."""
    return db.fetch_all(
        """SELECT id, name, species, breed
             FROM pets
            WHERE owner_id = ?        -- sahiplik filtresi
            ORDER BY name""",
        (g.user["id"],), page="shop.my_pets_options",
    )


def _slot_error(pet_id, branch_id, vet_id, date_s, time_s) -> str | None:
    """Randevu kurallarını denetler; hata varsa mesaj, yoksa None döner.

    Kurallar (iş kuralı olarak da belgelenir):
      · Tarih/saat geçmişte olamaz
      · Pazar kapalı; Cumartesi 10:00-18:00, hafta içi 09:00-20:00
      · Aynı hekim aynı saatte iki randevu alamaz
      · Hayvan yalnızca kendi sahibi adına randevu alabilir
    """
    try:
        when = datetime.datetime.strptime(f"{date_s} {time_s}", "%Y-%m-%d %H:%M")
    except (TypeError, ValueError):
        return "Geçerli bir tarih ve saat seçin."

    if when < datetime.datetime.now():
        return "Geçmiş bir tarihe randevu alınamaz."
    if when.weekday() == 6:                       # 0 = Pazartesi, 6 = Pazar
        return "Pazar günleri kapalıyız."
    if when.weekday() == 5 and not (10 <= when.hour < 18):
        return "Cumartesi çalışma saatleri 10:00–18:00."
    if when.weekday() != 5 and not (9 <= when.hour < 20):
        return "Hafta içi çalışma saatleri 09:00–20:00."

    owner = db.scalar("SELECT owner_id FROM pets WHERE id = ?", (pet_id,),
                      page="shop.appointment_pet_owner")
    if owner is None:
        return "Hayvan kaydı bulunamadı."
    if owner != g.user["id"]:
        return "Bu hayvan adına randevu alamazsınız."

    if db.scalar("SELECT 1 FROM branches WHERE id = ?", (branch_id,),
                 page="shop.appointment_branch_check") is None:
        return "Geçerli bir şube seçin."

    is_vet = db.scalar(
        """SELECT 1 FROM user_roles ur JOIN roles r ON r.id = ur.role_id
            WHERE ur.user_id = ? AND r.code = 'vet'""",
        (vet_id,), page="shop.appointment_vet_check")
    if not is_vet:
        return "Geçerli bir veteriner seçin."

    busy = db.scalar(
        """SELECT 1 FROM appointments
            WHERE vet_id = ? AND scheduled_at = ?
              AND status IN ('SCHEDULED', 'COMPLETED')""",
        (vet_id, when.strftime("%Y-%m-%d %H:%M:%S")),
        page="shop.appointment_conflict",
    )
    if busy:
        return "Seçtiğiniz hekimin bu saatte başka randevusu var. Farklı bir saat seçin."
    return None


@bp.route("/randevu-al", methods=("GET", "POST"))
@login_required
def appointment_new():
    pets = _my_pets()
    branches = db.fetch_all("SELECT id, name, district FROM branches ORDER BY name",
                            page="shop.appointment_branches")
    vets = _vets()

    if request.method == "POST":
        pet_id = request.form.get("pet_id", type=int)
        branch_id = request.form.get("branch_id", type=int)
        vet_id = request.form.get("vet_id", type=int)
        date_s = (request.form.get("date") or "").strip()
        time_s = (request.form.get("time") or "").strip()
        reason = (request.form.get("reason") or "").strip()

        if not pets:
            flash("Önce bir hayvan kaydı oluşturmalısınız.", "warning")
            return redirect(url_for("shop.my_pets"))
        if len(reason) < 5:
            flash("Muayene nedenini en az 5 karakterle yazın.", "danger")
        else:
            error = _slot_error(pet_id, branch_id, vet_id, date_s, time_s)
            if error:
                flash(error, "danger")
            else:
                new_id = db.execute(
                    """INSERT INTO appointments (pet_id, vet_id, branch_id,
                                                 scheduled_at, status, reason)
                       VALUES (?, ?, ?, ?, 'SCHEDULED', ?)""",
                    (pet_id, vet_id, branch_id, f"{date_s} {time_s}:00", reason),
                    page="shop.appointment_insert",
                )
                flash("Randevunuz oluşturuldu.", "success")
                return redirect(url_for("shop.my_appointments",
                                        yeni=new_id))

    return render_template("shop/appointment_form.html", pets=pets,
                           branches=branches, vets=vets,
                           today=datetime.date.today().isoformat(),
                           max_date=(datetime.date.today()
                                     + datetime.timedelta(days=120)).isoformat())


@bp.route("/randevularim")
@login_required
def my_appointments():
    rows = db.fetch_all(
        """SELECT a.id, a.scheduled_at, a.status, a.reason, a.diagnosis,
                  a.fee_kurus,
                  pet.name AS pet_name, pet.species,
                  b.name   AS branch_name, b.district,
                  v.full_name AS vet_name,
                  (SELECT COUNT(*) FROM prescriptions pr
                    WHERE pr.appointment_id = a.id) AS rx_count
             FROM appointments a
             JOIN pets pet     ON pet.id = a.pet_id
             JOIN branches b   ON b.id = a.branch_id
             JOIN users v      ON v.id = a.vet_id
            WHERE pet.owner_id = ?            -- sahiplik filtresi
            ORDER BY a.scheduled_at DESC""",
        (g.user["id"],), page="shop.my_appointments",
    )
    return render_template("shop/my_appointments.html", appointments=rows,
                           yeni=request.args.get("yeni", type=int))


@bp.route("/randevularim/<int:appointment_id>/iptal", methods=("POST",))
@login_required
def appointment_cancel(appointment_id: int):
    # UPDATE'in WHERE koşulunda sahiplik var: başkasının randevusu iptal edilemez.
    row = db.fetch_one(
        """SELECT a.id, a.status, a.scheduled_at
             FROM appointments a
             JOIN pets pet ON pet.id = a.pet_id
            WHERE a.id = ? AND pet.owner_id = ?""",
        (appointment_id, g.user["id"]), page="shop.appointment_owner_check",
    )
    if row is None:
        abort(404)
    if row["status"] != "SCHEDULED":
        flash("Yalnızca planlanmış randevular iptal edilebilir.", "warning")
        return redirect(url_for("shop.my_appointments"))

    db.execute(
        """UPDATE appointments SET status = 'CANCELLED'
            WHERE id = ? AND status = 'SCHEDULED'""",
        (appointment_id,), page="shop.appointment_cancel",
    )
    flash("Randevu iptal edildi.", "info")
    return redirect(url_for("shop.my_appointments"))


@bp.route("/randevularim/<int:appointment_id>/ertele", methods=("POST",))
@login_required
def appointment_reschedule(appointment_id: int):
    row = db.fetch_one(
        """SELECT a.id, a.status, a.vet_id, a.branch_id, a.pet_id
             FROM appointments a
             JOIN pets pet ON pet.id = a.pet_id
            WHERE a.id = ? AND pet.owner_id = ?""",
        (appointment_id, g.user["id"]), page="shop.appointment_reschedule_get",
    )
    if row is None:
        abort(404)
    if row["status"] != "SCHEDULED":
        flash("Yalnızca planlanmış randevular ertelenebilir.", "warning")
        return redirect(url_for("shop.my_appointments"))

    date_s = (request.form.get("date") or "").strip()
    time_s = (request.form.get("time") or "").strip()
    error = _slot_error(row["pet_id"], row["branch_id"], row["vet_id"], date_s, time_s)
    if error:
        flash(error, "danger")
    else:
        db.execute(
            """UPDATE appointments SET scheduled_at = ?
                WHERE id = ? AND status = 'SCHEDULED'""",
            (f"{date_s} {time_s}:00", appointment_id),
            page="shop.appointment_reschedule",
        )
        flash("Randevu yeni saate taşındı.", "success")
    return redirect(url_for("shop.my_appointments"))


# ---------------------------------------------------------------------------
# Hayvan kaydı düzenleme (UPDATE) / silme (DELETE)
# ---------------------------------------------------------------------------
@bp.route("/hayvanlarim/<int:pet_id>/duzenle", methods=("GET", "POST"))
@login_required
def pet_edit(pet_id: int):
    pet = db.fetch_one("SELECT * FROM pets WHERE id = ? AND owner_id = ?",
                       (pet_id, g.user["id"]), page="shop.pet_get")
    if pet is None:
        abort(404)

    if request.method == "POST":
        name = (request.form.get("name") or "").strip()
        species = request.form.get("species") or "Kedi"
        if len(name) < 2:
            flash("Hayvan adı en az 2 karakter olmalı.", "danger")
        elif species not in ("Kedi", "Köpek", "Kuş", "Tavşan", "Diğer"):
            flash("Geçersiz tür.", "danger")
        else:
            db.execute(
                """UPDATE pets
                      SET name = ?, species = ?, breed = ?, birth_date = ?,
                          weight_kg = ?, gender = ?, microchip_no = ?, notes = ?
                    WHERE id = ? AND owner_id = ?""",
                (name, species,
                 (request.form.get("breed") or "").strip() or None,
                 request.form.get("birth_date") or None,
                 request.form.get("weight_kg", type=float),
                 request.form.get("gender") or None,
                 (request.form.get("microchip_no") or "").strip() or None,
                 (request.form.get("notes") or "").strip() or None,
                 pet_id, g.user["id"]),
                page="shop.pet_update",
            )
            flash(f"{name} güncellendi.", "success")
            return redirect(url_for("shop.my_pets"))

    return render_template("shop/pet_form.html", pet=pet)


@bp.route("/hayvanlarim/<int:pet_id>/sil", methods=("POST",))
@login_required
def pet_delete(pet_id: int):
    try:
        # ON DELETE CASCADE: randevular ve reçeteler de silinir.
        db.execute("DELETE FROM pets WHERE id = ? AND owner_id = ?",
                   (pet_id, g.user["id"]), page="shop.pet_delete")
        flash("Hayvan kaydı silindi.", "success")
    except sqlite3.IntegrityError:
        flash("Kayıt silinemedi: bağlı muayene kaydı var.", "danger")
    return redirect(url_for("shop.my_pets"))
