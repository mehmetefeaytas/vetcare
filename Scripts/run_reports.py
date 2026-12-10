"""
Raporları terminalde, SQL'leriyle birlikte çalıştırır.

    python Scripts/run_reports.py            # 10 raporun tamamı
    python Scripts/run_reports.py R03 R07    # seçili raporlar
    python Scripts/run_reports.py --list     # rapor listesi

Canlı demoda "sorgular gerçekten veritabanından mı geliyor?" sorusunun
terminaldeki kanıtıdır: ekranda gösterilen SQL burada birebir çalışır.
"""
from __future__ import annotations

import argparse
import sys
import textwrap
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import DB_PATH, bootstrap_path  # noqa: E402

bootstrap_path()

from app.db import connect          # noqa: E402
from app.reports import REPORTS     # noqa: E402


def print_table(headers, rows, max_width=38):
    cells = [[("" if v is None else str(v)) for v in row] for row in rows]
    widths = []
    for i, h in enumerate(headers):
        longest = max([len(str(h))] + [len(c[i]) for c in cells]) if cells else len(str(h))
        widths.append(min(longest, max_width))

    line = "+".join("-" * (w + 2) for w in widths)
    print("+" + line + "+")
    print("| " + " | ".join(str(h)[:w].ljust(w) for h, w in zip(headers, widths)) + " |")
    print("+" + line + "+")
    for row in cells:
        print("| " + " | ".join(v[:w].ljust(w) for v, w in zip(row, widths)) + " |")
    print("+" + line + "+")


def main() -> None:
    parser = argparse.ArgumentParser(description="VetCare raporlarını çalıştır")
    parser.add_argument("codes", nargs="*", help="R01 R02 ... (boşsa tümü)")
    parser.add_argument("--list", action="store_true", help="raporları listele")
    parser.add_argument("--sql-only", action="store_true", help="sonuç yerine yalnızca SQL yazdır")
    args = parser.parse_args()

    if args.list:
        for r in REPORTS:
            print(f"{r['code']}  {r['title']:<45} {r['question']}")
        return

    selected = REPORTS
    if args.codes:
        wanted = {c.upper() for c in args.codes}
        selected = [r for r in REPORTS if r["code"].upper() in wanted]
        if not selected:
            sys.exit(f"Rapor bulunamadı: {', '.join(args.codes)}")

    conn = connect(DB_PATH)
    try:
        for report in selected:
            print("\n" + "=" * 100)
            print(f"{report['code']} | {report['title']}")
            print(f"Soru : {report['question']}")
            print("-" * 100)
            print("SQL  :")
            print(textwrap.indent(report["sql"].strip(), "       "))

            if args.sql_only:
                continue

            cur = conn.execute(report["sql"], report["params"])
            rows = cur.fetchall()
            headers = [d[0] for d in cur.description] if cur.description else []
            print("-" * 100)
            if not rows:
                print("  (kayıt yok)")
            else:
                print_table(headers, [tuple(r) for r in rows])
                print(f"  {len(rows)} satır")
    finally:
        conn.close()


if __name__ == "__main__":
    main()
