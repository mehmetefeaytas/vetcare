"""SQL sorgulama, raporlama ve grafik paneli.

Ödev şablonu 9.3: "Dashboard üzerinden tüm SELECT ve analiz sorgularına
erişilebilen ayrı bir bölüm bulunmalıdır. Her sorgu için numara, ad, amaç,
SQL tekniği, SQL kodu, çalıştırma butonu, varsa parametre girişleri, sonuç
tablosu ve kayıt sayısı gösterilmelidir."

Bu blueprint o ekranı sağlar. Sorgular `app/sql_queries.py` katalogundan gelir;
hiçbir SQL metni şablonda sabit değildir ve kullanıcı serbest SQL yazamaz
(kontrolsüz SQL komutu çalıştırılmaz). DML kayıtları yalnızca kod olarak
gösterilir; gerçek işlem yönetim ekranlarında yapılır.
"""
from __future__ import annotations

import csv
import io
import sqlite3

from flask import Blueprint, Response, abort, flash, render_template, request

from . import db
from .auth import role_required
from .charts import build_chart, chart_spec_for
from .sql_queries import CATEGORIES, QUERIES, get_query, stats

bp = Blueprint("explorer", __name__, url_prefix="/admin/sorgular")


def _typed_params(item) -> list:
    """Parametre varsayılanlarını SQLite'ın beklediği tipe çevirir."""
    values = []
    for spec in item["params"]:
        raw = request.args.get(spec["name"], spec.get("default", "")).strip()
        if spec["type"] == "number":
            try:
                values.append(float(raw) if "." in raw else int(raw))
            except (TypeError, ValueError):
                values.append(0)
        else:
            values.append(raw)
    return values


@bp.route("/", strict_slashes=False)
@role_required("admin")
def index():
    category = request.args.get("kategori") or ""
    keyword = (request.args.get("q") or "").strip().lower()

    items = QUERIES
    if category:
        items = [item for item in items if item["category"] == category]
    if keyword:
        items = [item for item in items
                 if keyword in item["title"].lower() or keyword in item["purpose"].lower()
                 or keyword in item["technique"].lower()]

    coverage = stats()
    return render_template("admin/sql_explorer.html", items=items, categories=CATEGORIES,
                           category=category, q=request.args.get("q", ""),
                           total_all=len(QUERIES), coverage=coverage)


@bp.route("/<int:query_id>")
@role_required("admin")
def detail(query_id: int):
    item = get_query(query_id)
    if item is None:
        abort(404)

    params = _typed_params(item)
    rows, headers, error = [], [], None

    if item["runnable"]:
        try:
            cur_rows = db.fetch_all(item["sql"], params, page=f"explorer.{query_id}")
            if cur_rows:
                headers = list(cur_rows[0].keys())
                rows = [tuple(r) for r in cur_rows]
            else:
                # Sonuç boş olsa da başlıkları gösterebilmek için açıklamayı al
                conn = db.get_db()
                cur = conn.execute(item["sql"], params)
                headers = [d[0] for d in cur.description]
        except sqlite3.Error as exc:
            error = str(exc)
    else:
        flash("Bu ifade yalnızca kod olarak gösterilir; yönetim ekranında çalışır.", "info")

    chart = None
    spec = chart_spec_for(item["id"])
    if spec and rows and not error:
        chart = build_chart(spec, headers, rows)

    return render_template("admin/sql_query_detail.html", item=item, rows=rows,
                           headers=headers, params=params, error=error, chart=chart)


@bp.route("/<int:query_id>.csv")
@role_required("admin")
def export_csv(query_id: int):
    item = get_query(query_id)
    if item is None or not item["runnable"]:
        abort(404)

    params = _typed_params(item)
    cur_rows = db.fetch_all(item["sql"], params, page=f"explorer.{query_id}")
    headers = list(cur_rows[0].keys()) if cur_rows else []

    buffer = io.StringIO()
    buffer.write("\ufeff")
    writer = csv.writer(buffer, delimiter=";")
    writer.writerow(headers)
    for row in cur_rows:
        writer.writerow(list(row))
    return Response(
        buffer.getvalue(), mimetype="text/csv; charset=utf-8",
        headers={"Content-Disposition": f'attachment; filename="sorgu_{query_id}.csv"'},
    )
