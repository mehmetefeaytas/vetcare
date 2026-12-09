"""
Veritabanını sıfırdan oluşturur.

    python scripts/init_db.py            # şema + katalog verisi
    python scripts/init_db.py --schema   # yalnızca şema (boş veritabanı)

Tablolar elle değil, `sql/01_schema.sql` ve `sql/02_seed_reference.sql`
dosyalarındaki DDL / INSERT komutlarıyla oluşturulur.
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from app.config import DB_PATH  # noqa: E402
from app.db import connect       # noqa: E402

SQL_DIR = ROOT / "sql"


def run_script(conn, filename: str) -> None:
    path = SQL_DIR / filename
    sql = path.read_text(encoding="utf-8")
    conn.executescript(sql)
    print(f"  ✓ {filename}")


def main() -> None:
    parser = argparse.ArgumentParser(description="VetCare veritabanını oluştur")
    parser.add_argument("--schema", action="store_true",
                        help="yalnızca şemayı oluştur, katalog verisini ekleme")
    parser.add_argument("--force", action="store_true",
                        help="mevcut veritabanının üzerine yaz (onay sormaz)")
    args = parser.parse_args()

    DB_PATH.parent.mkdir(parents=True, exist_ok=True)

    if DB_PATH.exists() and not args.force and not args.schema:
        print(f"! {DB_PATH} zaten var.")
        answer = input("  Silip yeniden oluşturmak istiyor musunuz? [e/H] ").strip().lower()
        if answer not in ("e", "y", "evet", "yes"):
            print("  İptal edildi.")
            return

    print(f"Veritabanı: {DB_PATH}")
    conn = connect(DB_PATH)
    try:
        run_script(conn, "01_schema.sql")
        if not args.schema:
            run_script(conn, "02_seed_reference.sql")
    finally:
        conn.close()

    tables = _count_tables()
    print("\nOluşturulan tablolar:")
    for name, count in tables:
        print(f"  {name:<22} {count:>6} satır")


def _count_tables():
    conn = connect(DB_PATH)
    try:
        names = [r[0] for r in conn.execute(
            "SELECT name FROM sqlite_master WHERE type='table' "
            "AND name NOT LIKE 'sqlite_%' ORDER BY name")]
        return [(n, conn.execute(f'SELECT COUNT(*) FROM "{n}"').fetchone()[0]) for n in names]
    finally:
        conn.close()


if __name__ == "__main__":
    main()
