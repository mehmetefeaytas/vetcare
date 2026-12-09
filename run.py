"""
VetCare uygulamasını başlatır.

    python run.py
    # veya
    flask --app run run --debug

Varsayılan adres: http://127.0.0.1:5001
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from app import create_app
from app.config import DB_PATH

app = create_app()


if __name__ == "__main__":
    if not DB_PATH.exists():
        print(f"! Veritabanı bulunamadı: {DB_PATH}")
        print("  Önce şu komutları çalıştırın:")
        print("    python scripts/init_db.py --force")
        print("    python scripts/seed.py")
        sys.exit(1)

    print(f"VetCare başlıyor → http://127.0.0.1:5001")
    print(f"Veritabanı: {DB_PATH}")
    app.run(host="127.0.0.1", port=5001, debug=True)
