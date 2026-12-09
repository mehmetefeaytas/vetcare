"""
Veritabanı erişim katmanı.

Tasarım kararı
--------------
Uygulamadaki **tüm** SQL ifadeleri bu modülden geçer. Böylece:

1. Her sorgu parametreli olarak çalıştırılır  -> SQL injection'a kapalı.
2. Çalıştırılan her ifade (SELECT/INSERT/UPDATE/DELETE) `query_log` tablosuna
   yazılır -> hocanın "yaptığınız sorguları görmek istiyorum" isteği
   veritabanı seviyesinde karşılanır.
3. Tek bir yerde süre ölçümü, satır sayısı ve kullanıcı bilgisi tutulur.
"""
from __future__ import annotations

import json
import re
import sqlite3
import time
from contextlib import contextmanager

from flask import g, has_request_context, request

from .config import DB_PATH

# Şifre taşıyan sorgularda parametrelerin günlüğe yazılmaması için maske.
_MASK = "***"
_SENSITIVE = re.compile(r"password", re.IGNORECASE)


def connect(path=DB_PATH) -> sqlite3.Connection:
    """Yeni bir SQLite bağlantısı açar (autocommit; işlemler açıkça yönetilir)."""
    conn = sqlite3.connect(path, timeout=15)
    conn.row_factory = sqlite3.Row
    conn.isolation_level = None          # BEGIN/COMMIT'i biz yönetiyoruz
    conn.execute("PRAGMA foreign_keys = ON")
    conn.execute("PRAGMA busy_timeout = 15000")
    return conn


def get_db() -> sqlite3.Connection:
    """İstek başına tek bağlantı (Flask `g` üzerinde saklanır)."""
    if "db" not in g:
        g.db = connect()
    return g.db


def close_db(exc=None):
    conn = g.pop("db", None)
    if conn is not None:
        conn.close()


# ---------------------------------------------------------------------------
# Günlük kaydı
# ---------------------------------------------------------------------------
def _request_context() -> tuple[str | None, str | None]:
    """Aktif isteğin sayfa adını ve HTTP metodunu döndürür."""
    if not has_request_context():
        return None, None
    endpoint = request.endpoint or request.path
    return endpoint, request.method


def _current_user() -> tuple[int | None, str | None, str | None]:
    user = g.get("user") if has_request_context() else None
    if not user:
        # Oturum kullanıcısı yüklenirken yapılan sorgular da doğru kişiye yazılsın
        hint = g.get("_user_hint") if has_request_context() else None
        if hint:
            return hint["id"], hint["email"], hint.get("role")
        return None, None, None
    roles = g.get("roles") or []
    return user["id"], user["email"], (roles[0] if roles else None)


def _log(conn, sql, params, *, page, statement_type, row_count, duration_ms, error=None):
    """Sorguyu query_log tablosuna yazar. Kendi INSERT'ini loglamaz."""
    normalized = " ".join(sql.lstrip().upper().split())
    if normalized.startswith("INSERT INTO QUERY_LOG"):
        return

    user_id, email, role = _current_user()
    sql_for_log = sql if error is None else f"-- HATA: {error}\n{sql}"

    safe_params = params
    if _SENSITIVE.search(sql):
        safe_params = _MASK
    try:
        params_json = json.dumps(safe_params, ensure_ascii=False, default=str)
    except TypeError:
        params_json = repr(safe_params)

    conn.execute(
        """INSERT INTO query_log
               (user_id, user_email, role_code, page, statement_type,
                sql_text, params_json, row_count, duration_ms)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)""",
        (user_id, email, role, page, statement_type, sql_for_log,
         params_json, row_count, round(duration_ms, 3)),
    )


def _statement_type(sql: str) -> str:
    return sql.lstrip().split(None, 1)[0].upper() if sql.strip() else "?"


# ---------------------------------------------------------------------------
# Sorgu yardımcıları
# ---------------------------------------------------------------------------
def _run(sql, params, page, *, fetch):
    conn = get_db()
    if page is None:
        page = _request_context()[0]
    started = time.perf_counter()
    try:
        cur = conn.execute(sql, tuple(params) if isinstance(params, (list, tuple)) else params)
        rows = cur.fetchall() if fetch else None
    except sqlite3.Error as exc:
        elapsed = (time.perf_counter() - started) * 1000
        try:
            _log(conn, sql, params, page=page, statement_type=_statement_type(sql),
                 row_count=-1, duration_ms=elapsed, error=str(exc))
        except sqlite3.Error:
            pass
        raise
    elapsed = (time.perf_counter() - started) * 1000
    row_count = len(rows) if rows is not None else cur.rowcount
    _log(conn, sql, params, page=page, statement_type=_statement_type(sql),
         row_count=row_count, duration_ms=elapsed)
    return rows if fetch else cur


def fetch_all(sql: str, params=(), *, page: str | None = None) -> list[sqlite3.Row]:
    """SELECT - tüm satırları döndürür."""
    return _run(sql, params, page, fetch=True)


def fetch_one(sql: str, params=(), *, page: str | None = None) -> sqlite3.Row | None:
    """SELECT - ilk satırı döndürür (yoksa None)."""
    rows = fetch_all(sql, params, page=page)
    return rows[0] if rows else None


def scalar(sql: str, params=(), *, page: str | None = None):
    """SELECT - ilk satırın ilk sütununu döndürür."""
    row = fetch_one(sql, params, page=page)
    return row[0] if row is not None else None


def execute(sql: str, params=(), *, page: str | None = None) -> int:
    """INSERT/UPDATE/DELETE - lastrowid döndürür."""
    cur = _run(sql, params, page, fetch=False)
    return cur.lastrowid


def execute_many(sql: str, seq, *, page: str | None = None) -> int:
    """Toplu INSERT/UPDATE - etkilenen satır sayısını döndürür."""
    conn = get_db()
    if page is None:
        page = _request_context()[0]
    started = time.perf_counter()
    try:
        cur = conn.executemany(sql, seq)
    except sqlite3.Error as exc:
        elapsed = (time.perf_counter() - started) * 1000
        try:
            _log(conn, sql, "(toplu)", page=page, statement_type=_statement_type(sql),
                 row_count=-1, duration_ms=elapsed, error=str(exc))
        except sqlite3.Error:
            pass
        raise
    elapsed = (time.perf_counter() - started) * 1000
    _log(conn, sql, f"(toplu: {len(seq)} satır)", page=page,
         statement_type=_statement_type(sql), row_count=cur.rowcount, duration_ms=elapsed)
    return cur.rowcount


@contextmanager
def transaction():
    """Birden fazla ifadeyi tek bir işlemde toplar (hata olursa geri alır)."""
    conn = get_db()
    conn.execute("BEGIN")
    try:
        yield conn
    except Exception:
        conn.execute("ROLLBACK")
        raise
    else:
        conn.execute("COMMIT")


def total_of(*pairs) -> int:
    """(miktar, birim fiyat) çiftlerinin toplamını kuruş cinsinden hesaplar."""
    return sum(qty * price for qty, price in pairs)


# ---------------------------------------------------------------------------
# Canlı SQL izi: yönetici sayfalarının altında "bu sayfada çalışan sorgular"
# ---------------------------------------------------------------------------
def mark_request_start() -> None:
    """İstek başında query_log'un son id'sini işaretler."""
    if not has_request_context():
        return
    try:
        conn = get_db()
        row = conn.execute("SELECT COALESCE(MAX(id), 0) FROM query_log").fetchone()
        g._log_marker = row[0] if row else 0
    except sqlite3.Error:
        g._log_marker = 0


def request_trace(limit: int = 40) -> list:
    """Bu istek sırasında yazılan günlük satırlarını döndürür (yeniden eskiye)."""
    marker = g.get("_log_marker")
    if marker is None:
        return []
    return fetch_all(
        """SELECT id, page, statement_type, sql_text, params_json,
                  row_count, duration_ms
             FROM query_log
            WHERE id > ?
            ORDER BY id
            LIMIT ?""",
        (marker, limit),
        page="trace.read",
    )
