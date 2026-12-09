"""Uygulama yapılandırması."""
from __future__ import annotations

import os
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent

# Veritabanı yolu ortam değişkeniyle değiştirilebilir (test/demo için kullanışlı).
DB_PATH = Path(os.environ.get("VETCARE_DB", BASE_DIR / "data" / "vetcare.db"))

SECRET_KEY = os.environ.get("VETCARE_SECRET", "vetcare-demo-secret-key-2026")

# Demo hesaplarının ortak şifresi (yalnızca örnek veri üretiminde kullanılır).
DEMO_PASSWORD = "Vetcare123!"
