"""
SQL teknik kapsamını denetler.

Ödev şablonu 6. bölümdeki her SQL tekniği için minimum sayı ister. Bu betik
katalogu tarar, istenen/bulunan sayıları yazdırır ve eksik varsa çıkış kodu 1
döndürür (CI'da kullanılabilir).

Kullanım:
    python Scripts/verify_sql.py
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import bootstrap_path  # noqa: E402

bootstrap_path()

from app.sql_queries import QUERIES, stats  # noqa: E402


def main() -> None:
    coverage = stats()
    print(f"Katalogdaki sorgu sayısı: {len(QUERIES)}")
    print(f"{'Teknik':<24}{'İstenen':>9}{'Bulunan':>9}  Durum")
    print("-" * 52)
    for row in coverage["rows"]:
        mark = "✓" if row["ok"] else "✗"
        print(f"{row['technique']:<24}{row['required']:>9}{row['found']:>9}  {mark}")

    missing = [r for r in coverage["rows"] if not r["ok"]]
    print()
    if missing:
        print(f"EKSİK: {len(missing)} teknik gereksinimi karşılanmadı")
        for row in missing:
            print(f"  - {row['technique']}: {row['found']}/{row['required']}")
        sys.exit(1)

    print(f"TAMAM: {len(coverage['rows'])} teknik gereksiniminin tamamı karşılandı")


if __name__ == "__main__":
    main()
