"""Kimlik doğrulama ve rol bazlı yetkilendirme."""
from __future__ import annotations

import time
from functools import wraps

from flask import (Blueprint, flash, g, redirect, render_template, request,
                   session, url_for)
from werkzeug.security import check_password_hash, generate_password_hash

from . import db

bp = Blueprint("auth", __name__)

MAX_ATTEMPTS = 5
LOCK_SECONDS = 30


# ---------------------------------------------------------------------------
# İstek öncesi: oturumdaki kullanıcıyı ve rollerini yükle
# ---------------------------------------------------------------------------
def load_logged_in_user() -> None:
    g.user = None
    g.roles = []
    g._user_hint = None
    user_id = session.get("user_id")
    if user_id is None:
        return

    # Aşağıdaki oturum sorguları da doğru kullanıcıya yazılsın diye ipucu bırakılır.
    g._user_hint = {"id": user_id, "email": session.get("user_email"), "role": None}

    user = db.fetch_one(
        "SELECT id, email, full_name, phone, city, is_active, created_at "
        "FROM users WHERE id = ? AND is_active = 1",
        (user_id,), page="auth.session_user",
    )
    if user is None:
        session.clear()
        return

    g.user = user
    g.roles = [
        row["code"] for row in db.fetch_all(
            """SELECT r.code
                 FROM user_roles ur
                 JOIN roles r ON r.id = ur.role_id
                WHERE ur.user_id = ?
                ORDER BY r.id""",
            (user_id,), page="auth.session_roles",
        )
    ]
    g._user_hint = None


def init_app(app) -> None:
    @app.before_request
    def _before():
        load_logged_in_user()
        db.mark_request_start()


# ---------------------------------------------------------------------------
# Dekoratörler
# ---------------------------------------------------------------------------
def login_required(view):
    @wraps(view)
    def wrapped(**kwargs):
        if g.get("user") is None:
            flash("Bu sayfayı görmek için giriş yapmalısınız.", "warning")
            return redirect(url_for("auth.login", next=request.path))
        return view(**kwargs)
    return wrapped


def role_required(*codes):
    """Kullanıcının verilen rollerden en az birine sahip olmasını zorunlu kılar."""
    def decorator(view):
        @wraps(view)
        def wrapped(**kwargs):
            if g.get("user") is None:
                flash("Bu sayfayı görmek için giriş yapmalısınız.", "warning")
                return redirect(url_for("auth.login", next=request.path))
            if not set(codes) & set(g.get("roles", [])):
                flash("Bu işlem için yetkiniz yok.", "danger")
                return redirect(url_for("shop.index"))
            return view(**kwargs)
        return wrapped
    return decorator


def has_role(code: str) -> bool:
    return code in (g.get("roles") or [])


def home_for(user_roles: list[str]) -> str:
    if "admin" in user_roles:
        return url_for("admin.dashboard")
    if "cashier" in user_roles:
        return url_for("staff.pos")
    if "vet" in user_roles:
        return url_for("staff.vet_appointments")
    return url_for("shop.index")


# ---------------------------------------------------------------------------
# Giriş / kayıt / çıkış
# ---------------------------------------------------------------------------
@bp.route("/login", methods=("GET", "POST"))
def login():
    if g.get("user") is not None:
        return redirect(home_for(g.roles))

    if request.method == "POST":
        email = (request.form.get("email") or "").strip().lower()
        password = request.form.get("password") or ""

        locked_until = session.get("locked_until", 0)
        if locked_until > time.time():
            flash(f"Çok fazla hatalı deneme. {int(locked_until - time.time())} saniye sonra tekrar deneyin.", "danger")
            return render_template("auth/login.html"), 429

        user = db.fetch_one(
            "SELECT id, email, full_name, password_hash, is_active FROM users WHERE email = ?",
            (email,), page="auth.login_lookup",
        )

        # Kullanıcı yoksa da şifre yanlışsa da aynı mesaj (kullanıcı enumerasyonunu önler)
        if user is None or not check_password_hash(user["password_hash"], password):
            fails = session.get("login_fails", 0) + 1
            session["login_fails"] = fails
            if fails >= MAX_ATTEMPTS:
                session["locked_until"] = time.time() + LOCK_SECONDS
                session["login_fails"] = 0
                flash("Çok fazla hatalı deneme. Hesap 30 saniye kilitlendi.", "danger")
                return render_template("auth/login.html"), 429
            flash("E-posta veya şifre hatalı.", "danger")
            return render_template("auth/login.html"), 401

        if not user["is_active"]:
            flash("Hesabınız devre dışı bırakılmış.", "danger")
            return render_template("auth/login.html"), 403

        session.clear()
        session["user_id"] = user["id"]
        session["user_email"] = user["email"]
        session.permanent = True
        flash(f"Hoş geldiniz, {user['full_name']}.", "success")

        next_url = request.args.get("next") or ""
        if next_url.startswith("/") and not next_url.startswith("//"):
            return redirect(next_url)
        roles = [r["code"] for r in db.fetch_all(
            """SELECT r.code FROM user_roles ur JOIN roles r ON r.id = ur.role_id
                WHERE ur.user_id = ? ORDER BY r.id""", (user["id"],), page="auth.login_roles")]
        return redirect(home_for(roles))

    return render_template("auth/login.html")


@bp.route("/register", methods=("GET", "POST"))
def register():
    if g.get("user") is not None:
        return redirect(home_for(g.roles))

    if request.method == "POST":
        full_name = (request.form.get("full_name") or "").strip()
        email = (request.form.get("email") or "").strip().lower()
        phone = (request.form.get("phone") or "").strip() or None
        city = (request.form.get("city") or "").strip() or None
        password = request.form.get("password") or ""
        password2 = request.form.get("password2") or ""

        errors = []
        if len(full_name) < 3:
            errors.append("Ad soyad en az 3 karakter olmalı.")
        if "@" not in email or "." not in email:
            errors.append("Geçerli bir e-posta adresi girin.")
        if len(password) < 6:
            errors.append("Şifre en az 6 karakter olmalı.")
        if password != password2:
            errors.append("Şifreler birbiriyle uyuşmuyor.")

        if not errors and db.fetch_one("SELECT 1 FROM users WHERE email = ?", (email,),
                                       page="auth.register_check"):
            errors.append("Bu e-posta ile kayıtlı bir hesap zaten var.")

        if errors:
            for message in errors:
                flash(message, "danger")
            return render_template("auth/register.html"), 400

        # Yeni kayıtlar her zaman "customer" rolüyle başlar.
        db.execute(
            """INSERT INTO users (email, password_hash, full_name, phone, city)
               VALUES (?, ?, ?, ?, ?)""",
            (email, generate_password_hash(password), full_name, phone, city),
            page="auth.register_insert",
        )
        user_id = db.scalar("SELECT id FROM users WHERE email = ?", (email,),
                            page="auth.register_id")
        role_id = db.scalar("SELECT id FROM roles WHERE code = 'customer'",
                            page="auth.register_role")
        db.execute("INSERT INTO user_roles (user_id, role_id) VALUES (?, ?)",
                   (user_id, role_id), page="auth.register_user_role")

        session.clear()
        session["user_id"] = user_id
        session["user_email"] = email
        flash("Kaydınız oluşturuldu. Hoş geldiniz!", "success")
        return redirect(url_for("shop.index"))

    return render_template("auth/register.html")


@bp.route("/logout", methods=("POST", "GET"))
def logout():
    session.clear()
    flash("Çıkış yapıldı.", "info")
    return redirect(url_for("shop.index"))
