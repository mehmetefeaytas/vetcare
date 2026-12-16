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
import re
import sqlite3
import time

from flask import Blueprint, Response, abort, flash, render_template, request

from . import db
from .auth import role_required
from .charts import build_chart, chart_spec_for
from .sql_queries import CATEGORIES, QUERIES, get_query, stats

bp = Blueprint("explorer", __name__, url_prefix="/admin/sorgular")

# ---------------------------------------------------------------------------
# Serbest SELECT konsolu — kullanıcının kendi yazdığı sorguyu çalıştırması için
# ---------------------------------------------------------------------------
# Şartname "kontrolsüz SQL komutu çalıştırılmamalıdır" diyor; bu yüzden serbest
# alan yalnızca **okuma** yapar: tek bir SELECT/WITH ifadesi kabul edilir,
# veri değiştiren anahtar kelimeler reddedilir, sonuç 200 satırla sınırlanır
# ve sorgu belirli bir süreyi aşarsa iptal edilir.
FREE_ROW_LIMIT = 200
FREE_TIME_LIMIT = 3.0          # saniye

_FORBIDDEN = re.compile(
    r"\b(INSERT|UPDATE|DELETE|REPLACE|DROP|ALTER|CREATE|PRAGMA|ATTACH|DETACH|"
    r"VACUUM|REINDEX|ANALYZE|BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE)\b",
    re.IGNORECASE,
)


def _strip_sql_noise(sql: str) -> str:
    """Yorumları ve metin sabitlerini temizler; anahtar kelime taraması için."""
    out, i, n = [], 0, len(sql)
    while i < n:
        ch = sql[i]
        if ch == "-" and sql[i:i + 2] == "--":
            j = sql.find("\n", i)
            i = n if j == -1 else j
        elif ch == "/" and sql[i:i + 2] == "/*":
            j = sql.find("*/", i + 2)
            i = n if j == -1 else j + 2
        elif ch in ("'", '"'):
            quote = ch
            i += 1
            while i < n and sql[i] != quote:
                if sql[i] == quote and i + 1 < n and sql[i + 1] == quote:
                    i += 2
                else:
                    i += 1
            i += 1
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def _validate_free_sql(raw: str) -> tuple[str | None, str | None]:
    """(temiz_sql, hata) döndürür. Hata varsa temiz_sql None olur."""
    sql = (raw or "").strip()
    if not sql:
        return None, "Çalıştırmak için bir SELECT sorgusu yazın."
    # sonda tek noktalı virgül olabilir; gövdede noktalı virgül = çok ifade
    sql = sql.rstrip(";").strip()
    cleaned = _strip_sql_noise(sql)
    if ";" in cleaned:
        return None, "Tek seferde yalnızca bir SELECT ifadesi çalıştırılabilir."
    if not sqlite3.complete_statement(sql + ";"):
        return None, "SQL ifadesi eksik görünüyor (tırnak veya parantez kapanmamış olabilir)."
    words = re.sub(r"\s+", " ", cleaned).strip()
    first = words.split(" ", 1)[0].upper() if words else ""
    if first not in ("SELECT", "WITH"):
        return None, "Serbest alanda yalnızca SELECT (veya WITH ... SELECT) çalıştırılabilir."
    bad = _FORBIDDEN.search(cleaned)
    if bad:
        return None, (f"'{bad.group(1).upper()}' bu alanda kullanılamaz — burası yalnızca "
                      "okuma (SELECT) alanıdır. Veri değiştirme işlemleri yönetim "
                      "ekranlarındaki formlardan yapılır.")
    return sql, None


def _run_free_sql(sql: str) -> tuple[list, list, str | None, bool, float]:
    """SELECT'i zaman ve satır sınırıyla çalıştırır (query_log'a da yazar)."""
    conn = db.get_db()
    deadline = time.perf_counter() + FREE_TIME_LIMIT
    conn.set_progress_handler(
        lambda: 1 if time.perf_counter() > deadline else 0, 2000)
    started = time.perf_counter()
    try:
        rows = db.fetch_all(sql, (), page="explorer.serbest")
        headers = list(rows[0].keys()) if rows else []
        truncated = len(rows) > FREE_ROW_LIMIT
        rows = rows[:FREE_ROW_LIMIT]
        elapsed = (time.perf_counter() - started) * 1000
        return rows, headers, None, truncated, elapsed
    except sqlite3.OperationalError as exc:
        if "interrupted" in str(exc).lower():
            return [], [], (f"Sorgu {FREE_TIME_LIMIT:.0f} saniye içinde bitmediği için "
                            "durduruldu. Birleştirmelere filtre (WHERE) ekleyin."), False, 0
        return [], [], f"SQL hatası: {exc}", False, 0
    except sqlite3.Error as exc:
        return [], [], f"SQL hatası: {exc}", False, 0
    finally:
        conn.set_progress_handler(None, 0)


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


@bp.route("/serbest", methods=("GET", "POST"))
@role_required("admin")
def free_query():
    sql_text = ""
    rows, headers, error, truncated, elapsed = [], [], None, False, 0.0
    ran = False
    if request.method == "POST":
        sql_text = request.form.get("sql") or ""
        valid, error = _validate_free_sql(sql_text)
        if valid:
            rows, headers, error, truncated, elapsed = _run_free_sql(valid)
            ran = True
    return render_template("admin/sql_free.html", sql_text=sql_text, rows=rows,
                           headers=headers, error=error, truncated=truncated,
                           elapsed=elapsed, ran=ran)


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
