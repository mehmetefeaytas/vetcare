"""
Vercel serverless giriş noktası (WSGI).

Vercel'de dosya sistemi salt-okunurdur; yalnızca /tmp yazılabilir. Bu yüzden
paketlenmiş veritabanı (db/vetcare.db) ilk çalıştırmada /tmp'ye kopyalanır ve
uygulama orayı kullanır.

ÖNEMLİ (demo notu): /tmp her sunucu örneğine özeldir. Yeni bir örnek (cold
start) başladığında veritabanı tohum verisiyle sıfırlanır. Bu, canlı bir demo
için kabul edilebilir; kalıcı veri gerekiyorsa yönetilen bir PostgreSQL'e
geçilmelidir (bkz. README > Dağıtım).
"""
from __future__ import annotations

import os
import shutil
import sys
import tempfile
from pathlib import Path

# --- Proje kökü ve uygulama paketi import yolu ---
ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "SourceCode"

if str(SOURCE) not in sys.path:
    sys.path.insert(0, str(SOURCE))

# --- Veritabanını /tmp'ye kopyala (yazılabilir olması için) ---
BUNDLED_DB = ROOT / "db" / "vetcare.db"
TMP_DB = Path(tempfile.gettempdir()) / "vetcare.db"

if BUNDLED_DB.exists():
    # Dosya yoksa veya paketlenmiş sürüm daha yeniyse kopyala
    needs_copy = (
        not TMP_DB.exists()
        or BUNDLED_DB.stat().st_mtime > TMP_DB.stat().st_mtime
    )
    if needs_copy:
        shutil.copyfile(BUNDLED_DB, TMP_DB)
    os.environ.setdefault("VETCARE_DB", str(TMP_DB))

from app import create_app  # noqa: E402

# Vercel WSGI uygulaması: değişken adı `app` olmalı
app = create_app()
