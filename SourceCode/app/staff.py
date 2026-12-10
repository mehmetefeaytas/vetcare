"""Kasiyer (POS) ve veteriner ekranları."""
from __future__ import annotations

import datetime
import sqlite3

from flask import (Blueprint, abort, flash, g, redirect, render_template,
                   request, session, url_for)

from . import db
from .admin import parse_money
from .auth import role_required

bp = Blueprint("staff", __name__)


# ===========================================================================
# KASİYER
# ===========================================================================
def _cashier_profile():
    return db.fetch_one(
        """SELECT c.id, c.employee_no, c.branch_id, b.name AS branch_name
             FROM cashiers c JOIN branches b ON b.id = c.branch_id
            WHERE c.user_id = ?""",
        (g.user["id"],), page="staff.cashier_profile",
    )


def _pos_cart() -> dict:
    return session.setdefault("pos_cart", {})


@bp.route("/pos")
@role_required("cashier", "admin")
def pos():
    cashier = _cashier_profile()
    if cashier is None:
        flash("Kasiyer profiliniz bulunamadı.", "danger")
        return redirect(url_for("shop.index"))

    q = (request.args.get("q") or "").strip()
    products = db.fetch_all(
        """SELECT p.id, p.sku, p.name, p.price_kurus, p.requires_prescription,
                  COALESCE(i.quantity, 0) AS stock
             FROM products p
             LEFT JOIN inventory i ON i.product_id = p.id AND i.branch_id = ?
            WHERE p.is_active = 1
              AND (? = '' OR p.name LIKE '%' || ? || '%' OR p.sku = ?)
            ORDER BY p.name
            LIMIT 60""",
        (cashier["branch_id"], q, q, q), page="staff.pos_products",
    )

    cart = _pos_cart()
    items, total = [], 0
    if cart:
        ids = [int(k) for k in cart]
        placeholders = ",".join("?" * len(ids))
        rows = db.fetch_all(
            f"""SELECT p.id, p.name, p.price_kurus,
                       COALESCE(i.quantity, 0) AS stock
                  FROM products p
                  LEFT JOIN inventory i ON i.product_id = p.id AND i.branch_id = ?
                 WHERE p.id IN ({placeholders})""",
            [cashier["branch_id"]] + ids, page="staff.pos_cart_items",
        )
        for row in rows:
            qty = int(cart.get(str(row["id"]), 0))
            if qty <= 0:
                continue
            items.append({"product": row, "quantity": qty,
                          "line_total": qty * row["price_kurus"]})
            total += qty * row["price_kurus"]

    customers = db.fetch_all(
        """SELECT u.id, u.full_name, u.email FROM users u
             JOIN user_roles ur ON ur.user_id = u.id
             JOIN roles r ON r.id = ur.role_id
            WHERE r.code = 'customer' AND u.is_active = 1
            ORDER BY u.full_name""",
        page="staff.pos_customers",
    )

    return render_template("staff/pos.html", cashier=cashier, products=products,
                           items=items, total=total, q=q, customers=customers)


@bp.route("/pos/ekle", methods=("POST",))
@role_required("cashier", "admin")
def pos_add():
    product_id = request.form.get("product_id", type=int)
    if product_id:
        cart = _pos_cart()
        key = str(product_id)
        cart[key] = min(int(cart.get(key, 0)) + 1, 99)
        session["pos_cart"] = cart
    return redirect(url_for("staff.pos", q=request.form.get("q", "")))


@bp.route("/pos/adet", methods=("POST",))
@role_required("cashier", "admin")
def pos_qty():
    cart = _pos_cart()
    for key, value in request.form.items():
        if key.startswith("qty_"):
            pid = key[4:]
            try:
                qty = int(value)
            except ValueError:
                continue
            if qty <= 0:
                cart.pop(pid, None)
            else:
                cart[pid] = min(qty, 99)
    session["pos_cart"] = cart
    return redirect(url_for("staff.pos"))


@bp.route("/pos/temizle", methods=("POST",))
@role_required("cashier", "admin")
def pos_clear():
    session["pos_cart"] = {}
    flash("Kasa temizlendi.", "info")
    return redirect(url_for("staff.pos"))


@bp.route("/pos/satis", methods=("POST",))
@role_required("cashier", "admin")
def pos_checkout():
    cashier = _cashier_profile()
    if cashier is None:
        flash("Kasiyer profili bulunamadı.", "danger")
        return redirect(url_for("shop.index"))

    cart = _pos_cart()
    if not cart:
        flash("Kasa boş.", "warning")
        return redirect(url_for("staff.pos"))

    customer_id = request.form.get("customer_id", type=int)
    method = request.form.get("method", "CASH")
    discount = parse_money(request.form.get("discount"), 0) or 0

    if method not in ("CASH", "CARD", "TRANSFER"):
        method = "CASH"
    if customer_id is None:
        flash("Müşteri seçin.", "danger")
        return redirect(url_for("staff.pos"))

    ids = [int(k) for k in cart]
    placeholders = ",".join("?" * len(ids))
    products = db.fetch_all(
        f"""SELECT p.id, p.name, p.price_kurus, COALESCE(i.quantity, 0) AS stock
              FROM products p
              LEFT JOIN inventory i ON i.product_id = p.id AND i.branch_id = ?
             WHERE p.id IN ({placeholders})""",
        [cashier["branch_id"]] + ids, page="staff.pos_checkout_products",
    )

    lines, subtotal = [], 0
    for product in products:
        qty = int(cart.get(str(product["id"]), 0))
        if qty <= 0:
            continue
        if product["stock"] < qty:
            flash(f"'{product['name']}' için yeterli stok yok "
                  f"(mevcut: {product['stock']}).", "danger")
            return redirect(url_for("staff.pos"))
        lines.append((product["id"], qty, product["price_kurus"]))
        subtotal += qty * product["price_kurus"]

    if discount > subtotal:
        flash("İndirim tutarı sepet tutarını aşamaz.", "danger")
        return redirect(url_for("staff.pos"))
    total = subtotal - discount

    now = datetime.datetime.now()
    # Fiş/sipariş numarası saniye hassasiyetinde olsaydı aynı saniyedeki iki
    # satış UNIQUE kısıtını ihlal ederdi. Mikrosaniye + sıra eki kullanılır.
    sale_seq = db.scalar("SELECT COALESCE(MAX(id), 0) + 1 FROM sales",
                         page="staff.pos_sale_seq") or 1
    order_seq = db.scalar("SELECT COALESCE(MAX(id), 0) + 1 FROM orders",
                          page="staff.pos_order_seq") or 1
    stamp = now.strftime("%Y%m%d%H%M%S") + f"{now.microsecond:06d}"
    order_no = f"POS-{now:%Y%m%d}-{order_seq:05d}"
    invoice_no = f"POSF-{stamp}-{sale_seq:04d}"

    try:
        with db.transaction():
            order_id = db.execute(
                """INSERT INTO orders (order_no, customer_id, branch_id, cashier_id,
                                       channel, status, order_date)
                   VALUES (?, ?, ?, ?, 'POS', 'COMPLETED', ?)""",
                (order_no, customer_id, cashier["branch_id"],
                 cashier["id"], now.strftime("%Y-%m-%d %H:%M:%S")),
                page="staff.pos_order",
            )
            db.execute_many(
                """INSERT INTO order_items (order_id, product_id, quantity, unit_price_kurus)
                   VALUES (?, ?, ?, ?)""",
                [(order_id, pid, qty, price) for pid, qty, price in lines],
                page="staff.pos_order_items",
            )
            sale_id = db.execute(
                """INSERT INTO sales (order_id, invoice_no, sale_date, subtotal_kurus,
                                      discount_kurus, total_kurus)
                   VALUES (?, ?, ?, ?, ?, ?)""",
                (order_id, invoice_no, now.strftime("%Y-%m-%d %H:%M:%S"),
                 subtotal, discount, total),
                page="staff.pos_sale",
            )
            db.execute(
                """INSERT INTO payments (sale_id, method, amount_kurus, reference)
                   VALUES (?, ?, ?, ?)""",
                (sale_id, method, total, f"KASA-{cashier['employee_no']}"),
                page="staff.pos_payment",
            )
    except sqlite3.IntegrityError as exc:
        flash(f"Satış kaydedilemedi: {exc}", "danger")
        return redirect(url_for("staff.pos"))

    session["pos_cart"] = {}
    flash(f"Satış tamamlandı. Fiş: {invoice_no} — Tutar: {total / 100:.2f} TL",
          "success")
    return redirect(url_for("staff.pos"))


# ===========================================================================
# VETERİNER
# ===========================================================================
@bp.route("/vet")
@role_required("vet", "admin")
def vet_appointments():
    status = request.args.get("durum") or ""
    where, params = "WHERE a.vet_id = ?", [g.user["id"]]
    if g.roles and "admin" in g.roles:
        where, params = "WHERE 1 = 1", []
    if status in ("SCHEDULED", "COMPLETED", "CANCELLED", "NO_SHOW"):
        where += " AND a.status = ?"
        params.append(status)

    rows = db.fetch_all(
        f"""SELECT a.*, pet.name AS pet_name, pet.species, pet.breed,
                   u.full_name AS owner_name,
                   (SELECT COUNT(*) FROM prescriptions p WHERE p.appointment_id = a.id) AS has_rx
              FROM appointments a
              JOIN pets pet ON pet.id = a.pet_id
              JOIN users u ON u.id = pet.owner_id
              {where}
             ORDER BY a.scheduled_at DESC
             LIMIT 100""",
        params, page="staff.vet_appointments",
    )
    return render_template("staff/vet_appointments.html", appointments=rows, status=status)


@bp.route("/vet/randevu/<int:appointment_id>", methods=("GET", "POST"))
@role_required("vet", "admin")
def vet_appointment_detail(appointment_id: int):
    appointment = db.fetch_one(
        """SELECT a.*, pet.name AS pet_name, pet.species, pet.breed, pet.birth_date,
                  pet.weight_kg, u.full_name AS owner_name, u.phone AS owner_phone
             FROM appointments a
             JOIN pets pet ON pet.id = a.pet_id
             JOIN users u ON u.id = pet.owner_id
            WHERE a.id = ?""",
        (appointment_id,), page="staff.vet_appointment_detail",
    )
    if appointment is None:
        abort(404)

    if request.method == "POST":
        action = request.form.get("action", "save")

        if action == "save":
            status = request.form.get("status")
            if status not in ("SCHEDULED", "COMPLETED", "CANCELLED", "NO_SHOW"):
                status = appointment["status"]
            db.execute(
                """UPDATE appointments
                      SET status = ?, diagnosis = ?, notes = ?, fee_kurus = ?
                    WHERE id = ?""",
                (status,
                 (request.form.get("diagnosis") or "").strip() or None,
                 (request.form.get("notes") or "").strip() or None,
                 parse_money(request.form.get("fee"), 0) or 0,
                 appointment_id),
                page="staff.vet_update_appointment",
            )
            flash("Muayene kaydedildi.", "success")

        elif action == "prescribe":
            product_id = request.form.get("product_id", type=int)
            quantity = max(1, request.form.get("quantity", 1, type=int) or 1)
            dose = (request.form.get("dose") or "").strip() or None
            if product_id:
                rx_id = db.scalar(
                    "SELECT id FROM prescriptions WHERE appointment_id = ?",
                    (appointment_id,), page="staff.vet_get_rx")
                if rx_id is None:
                    rx_id = db.execute(
                        """INSERT INTO prescriptions (appointment_id, issued_at, notes)
                           VALUES (?, datetime('now'), 'Muayene reçetesi')""",
                        (appointment_id,), page="staff.vet_create_rx")
                try:
                    db.execute(
                        """INSERT INTO prescription_items
                               (prescription_id, product_id, dose, quantity)
                           VALUES (?, ?, ?, ?)""",
                        (rx_id, product_id, dose, quantity),
                        page="staff.vet_add_rx_item")
                    flash("İlaç reçeteye eklendi.", "success")
                except sqlite3.IntegrityError:
                    flash("Bu ilaç reçetede zaten var.", "warning")
        return redirect(url_for("staff.vet_appointment_detail", appointment_id=appointment_id))

    prescription = db.fetch_one(
        "SELECT * FROM prescriptions WHERE appointment_id = ?", (appointment_id,),
        page="staff.vet_rx")
    rx_items = []
    if prescription:
        rx_items = db.fetch_all(
            """SELECT pi.*, p.name, p.sku, p.requires_prescription
                 FROM prescription_items pi JOIN products p ON p.id = pi.product_id
                WHERE pi.prescription_id = ?""",
            (prescription["id"],), page="staff.vet_rx_items")

    rx_products = db.fetch_all(
        """SELECT p.id, p.name, p.price_kurus FROM products p
             JOIN categories c ON c.id = p.category_id
            WHERE p.is_active = 1 AND (c.id IN (6, 7, 8) OR c.parent_id IN (6, 7, 8))
            ORDER BY p.name""",
        page="staff.vet_rx_products")

    history = db.fetch_all(
        """SELECT a.id, a.scheduled_at, a.diagnosis, a.status
             FROM appointments a
            WHERE a.pet_id = ? AND a.id <> ?
            ORDER BY a.scheduled_at DESC LIMIT 10""",
        (appointment["pet_id"], appointment_id), page="staff.vet_history")

    return render_template("staff/vet_detail.html", appointment=appointment,
                           prescription=prescription, rx_items=rx_items,
                           rx_products=rx_products, history=history)
