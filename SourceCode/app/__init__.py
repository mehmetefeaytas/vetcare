"""VetCare - Flask uygulama fabrikası."""
from __future__ import annotations

import datetime as _dt
from decimal import Decimal
from pathlib import Path

from flask import Flask, g, render_template, session

from . import db
from .config import DB_PATH, SECRET_KEY

STATUS_TR = {
    "PENDING": "Bekliyor",
    "PAID": "Ödendi",
    "SHIPPED": "Kargoda",
    "COMPLETED": "Tamamlandı",
    "CANCELLED": "İptal",
    "SCHEDULED": "Planlandı",
    "NO_SHOW": "Gelmedi",
}

STATUS_CLASS = {
    "PENDING": "muted",
    "PAID": "info",
    "SHIPPED": "info",
    "COMPLETED": "success",
    "CANCELLED": "danger",
    "SCHEDULED": "warn",
    "NO_SHOW": "muted",
}

ROLE_TR = {
    "customer": "Müşteri",
    "admin": "Yönetici",
    "cashier": "Kasiyer",
    "vet": "Veteriner",
}

PAYMENT_TR = {
    "CASH": "Nakit",
    "CARD": "Kredi/Banka Kartı",
    "TRANSFER": "Havale/EFT",
    "ONLINE": "Online Ödeme",
}


def money(value) -> str:
    """Kuruş -> '1.234,56 ₺'"""
    if value is None:
        return "-"
    try:
        amount = Decimal(int(value)) / Decimal(100)
    except (TypeError, ValueError):
        return str(value)
    text = f"{amount:,.2f}".replace(",", "X").replace(".", ",").replace("X", ".")
    return f"{text} ₺"


def dt(value, fmt="%d.%m.%Y %H:%M") -> str:
    if not value:
        return "-"
    if isinstance(value, _dt.datetime):
        return value.strftime(fmt)
    text = str(value).replace("T", " ")
    for pattern in ("%Y-%m-%d %H:%M:%S", "%Y-%m-%d %H:%M", "%Y-%m-%d"):
        try:
            return _dt.datetime.strptime(text[:19], pattern).strftime(fmt)
        except ValueError:
            continue
    return text


def date_only(value) -> str:
    return dt(value, "%d.%m.%Y")


def dedent_sql(text: str) -> str:
    """SQL metnini blok içinde okunur hale getirir.

    1. Ortak sol girinti kırpılır.
    2. `AS "..."` hizalaması için kullanılan geniş boşluk dizileri iki boşluğa
       indirilir; böylece uzun satırlar yatay kaydırma gerektirmez, hizalama
       yine korunur.
    """
    import re
    import textwrap

    text = textwrap.dedent(text).strip()
    return re.sub(r"[ \t]{2,}(?=AS\s+\")", "  ", text)


def create_app() -> Flask:
    app = Flask(__name__)
    app.config.update(
        SECRET_KEY=SECRET_KEY,
        DB_PATH=str(DB_PATH),
        MAX_CONTENT_LENGTH=4 * 1024 * 1024,
    )

    # Test senaryoları sonuç dosyası (Scripts/test_scenarios.py üretir)
    app.config.setdefault(
        "TEST_RESULTS_PATH",
        str(Path(__file__).resolve().parent.parent.parent / "docs" / "test_results.json"))

    app.teardown_appcontext(db.close_db)

    from . import admin, auth, explorer, quality, shop, staff

    app.register_blueprint(auth.bp)
    app.register_blueprint(shop.bp)
    app.register_blueprint(admin.bp)
    app.register_blueprint(explorer.bp)
    app.register_blueprint(quality.bp)
    app.register_blueprint(staff.bp)
    auth.init_app(app)

    app.jinja_env.filters["money"] = money
    app.jinja_env.filters["dt"] = dt
    app.jinja_env.filters["date_only"] = date_only
    app.jinja_env.filters["sqlfmt"] = dedent_sql
    app.jinja_env.globals.update(
        STATUS_TR=STATUS_TR,
        STATUS_CLASS=STATUS_CLASS,
        ROLE_TR=ROLE_TR,
        PAYMENT_TR=PAYMENT_TR,
    )

    @app.context_processor
    def inject_globals():
        cart = session.get("cart") or {}
        # Üst menüdeki kategori şeridi tüm sayfalarda görünsün (16 satır, ucuz).
        try:
            nav_categories = db.fetch_all(
                """SELECT id, name FROM categories
                    WHERE parent_id IS NULL ORDER BY id""",
                page="nav.categories")
        except Exception:
            nav_categories = []
        return {
            "categories": nav_categories,
            "current_user": g.get("user"),
            "current_roles": g.get("roles", []),
            "cart_count": sum(int(q) for q in cart.values()),  # toplam ürün adedi
            "today": _dt.date.today(),
            "request_trace": db.request_trace,
        }

    @app.errorhandler(403)
    def forbidden(_e):
        return render_template("errors/403.html"), 403

    @app.errorhandler(404)
    def not_found(_e):
        return render_template("errors/404.html"), 404

    @app.errorhandler(500)
    def server_error(_e):
        return render_template("errors/500.html"), 500

    return app
