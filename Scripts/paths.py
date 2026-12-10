"""Ortak yol tanımları.

Dizin yapısı (ödev şablonuna uygun):

    <repo kökü>/
        SourceCode/     web uygulaması + sql/ betikleri
        Scripts/        veri toplama, üretme ve doğrulama betikleri
        Data/           paylaşıma açık veri setleri (CSV)
        db/             SQLite veritabanı dosyası
        docs/           tasarım dokümanı ve test sonuçları
        TumKodlar.sql   tüm SQL kodu (şema + veri + sorgular)

NOT: macOS dosya sistemi büyük/küçük harfe duyarsız olduğu için `Data/` (veri
setleri) ile `data/` aynı klasördür. Bu yüzden veritabanı `db/` altında tutulur.
"""
from __future__ import annotations

import sys
from pathlib import Path

#: Repo kökü (Scripts/ bir üst dizini)
ROOT = Path(__file__).resolve().parent.parent

#: Uygulama kaynak kodunun kökü
APP_DIR = ROOT / "SourceCode"

#: SQL betiklerinin bulunduğu dizin
SQL_DIR = APP_DIR / "sql"

#: Veritabanı dosyası
DATA_DIR = ROOT / "db"
DB_PATH = DATA_DIR / "vetcare.db"

#: CSV veri setleri (ödev: Data/ klasörü)
EXPORT_DATA_DIR = ROOT / "Data"


def bootstrap_path() -> None:
    """SourceCode/ dizinini import yoluna ekler (app paketi için)."""
    if str(APP_DIR) not in sys.path:
        sys.path.insert(0, str(APP_DIR))
