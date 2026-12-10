"""
CSV dosyasından ırk kataloğunu veritabanına yükler.

Akış:
    Scripts/fetch_breeds.py  -> Data/breeds.csv   (REST API'den)
    Scripts/load_breeds.py   -> breeds tablosu    (CSV -> veritabanı)

Ödev şartı (5. bölüm): "CSV dosyalarını otomatik işleme" ve "veri temizleme,
ön işleme". Bu betik CSV'yi okur, eksik/tekrarlı satırları ayıklar, alanları
doğrular ve `INSERT ... ON CONFLICT` ile tekrar çalıştırılabilir biçimde yazar.

Kullanım:
    python Scripts/load_breeds.py
"""
from __future__ import annotations

import csv
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import EXPORT_DATA_DIR, DB_PATH, bootstrap_path  # noqa: E402

bootstrap_path()

from app.db import connect  # noqa: E402

CSV_PATH = EXPORT_DATA_DIR / "breeds.csv"
VALID_SPECIES = {"Köpek", "Kedi", "Kuş", "Tavşan", "Diğer"}
VALID_SIZES = {"kucuk", "orta", "buyuk", ""}


def main() -> None:
    if not CSV_PATH.exists():
        sys.exit(f"CSV bulunamadı: {CSV_PATH}\nÖnce: python Scripts/fetch_breeds.py")
    if not DB_PATH.exists():
        sys.exit(f"Veritabanı yok: {DB_PATH}\nÖnce: python Scripts/init_db.py --force")

    conn = connect(DB_PATH)
    inserted = skipped = cleaned = 0
    seen = set()

    with CSV_PATH.open(encoding="utf-8", newline="") as handle:
        reader = csv.DictReader(handle)
        required = {"breed_key", "species", "name"}
        if not required.issubset(reader.fieldnames or []):
            sys.exit(f"CSV başlıkları eksik. Beklenen: {sorted(required)}")

        for row in reader:
            key = (row.get("breed_key") or "").strip()
            name = (row.get("name") or "").strip()
            species = (row.get("species") or "").strip()
            size = (row.get("size_class") or "").strip()

            # --- veri temizleme / doğrulama ---
            if not key or not name:
                skipped += 1
                continue
            if species not in VALID_SPECIES:
                species = "Köpek"
                cleaned += 1
            if size not in VALID_SIZES:
                size = "orta"
                cleaned += 1
            if key in seen:
                skipped += 1
                continue
            seen.add(key)

            conn.execute(
                """INSERT INTO breeds (breed_key, species, name, size_class, source)
                   VALUES (?, ?, ?, ?, ?)
                   ON CONFLICT (breed_key) DO UPDATE SET
                       name = excluded.name,
                       species = excluded.species,
                       size_class = excluded.size_class
                """,
                (key, species, name, size or None, row.get("source") or "csv"),
            )
            inserted += 1

    conn.commit()
    total = conn.execute("SELECT COUNT(*) FROM breeds").fetchone()[0]
    conn.close()

    print(f"CSV: {CSV_PATH}")
    print(f"  işlenen : {inserted}")
    print(f"  atlanan : {skipped} (eksik/tekrar)")
    print(f"  düzeltilen alan: {cleaned}")
    print(f"  tablodaki toplam ırk: {total}")


if __name__ == "__main__":
    main()
