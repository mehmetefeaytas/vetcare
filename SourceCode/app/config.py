"""Uygulama yapılandırması."""
from __future__ import annotations

import os
from pathlib import Path

# SourceCode/app/config.py -> SourceCode/app -> SourceCode -> repo kökü
BASE_DIR = Path(__file__).resolve().parent.parent
ROOT_DIR = BASE_DIR.parent

# Veritabanı yolu ortam değişkeniyle değiştirilebilir (test/demo için kullanışlı).
# NOT: macOS büyük/küçük harfe duyarsız olduğu için veritabanı `db/` altında
# tutulur; `Data/` klasörü yalnızca veri setleri içindir.
DB_PATH = Path(os.environ.get("VETCARE_DB", ROOT_DIR / "db" / "vetcare.db"))

SECRET_KEY = os.environ.get("VETCARE_SECRET", "vetcare-demo-secret-key-2026")

# Demo hesaplarının ortak şifresi (yalnızca örnek veri üretiminde kullanılır).
DEMO_PASSWORD = "Vetcare123!"
