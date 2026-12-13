"""
README.md'deki grup bilgilerini `project_meta.py` ile senkronlar.

Böylece grup üyeleri / GitHub adresi tek yerden (project_meta.py) güncellenir;
hem rapor hem README tutarlı kalır.

Kullanım:
    python Scripts/sync_meta.py
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import ROOT  # noqa: E402

import project_meta as meta  # noqa: E402

README = ROOT / "README.md"

GROUP_BLOCK = """## Grup üyeleri

| Üye | Öğrenci no |
|---|---|
{rows}

**Ders:** {course} · {term}
**GitHub:** {github}
**Canlı uygulama:** {live}
"""


def build_block() -> str:
    rows = []
    for member in meta.GROUP_MEMBERS:
        name = (member.get("name") or "").strip()
        number = (member.get("student_no") or "").strip()
        if not name:
            continue
        rows.append(f"| {name} | {number or '—'} |")
    if not rows:
        rows = ["| — | — |"]
    return GROUP_BLOCK.format(
        rows="\n".join(rows),
        course=meta.COURSE,
        term=meta.TERM,
        github=meta.GITHUB_URL,
        live=getattr(meta, "LIVE_URL", "—"),
    )


def main() -> None:
    if not README.exists():
        sys.exit(f"README bulunamadı: {README}")

    text = README.read_text(encoding="utf-8")
    block = build_block()

    pattern = re.compile(
        r"## Grup üyeleri\n.*?\*\*Canlı uygulama:\*\*[^\n]*\n",
        re.DOTALL,
    )
    if not pattern.search(text):
        sys.exit("README'de '## Grup üyeleri' bölümü bulunamadı.")

    updated = pattern.sub(block, text, count=1)
    README.write_text(updated, encoding="utf-8")

    print("✓ README grup bilgileri güncellendi")
    for member in meta.GROUP_MEMBERS:
        print(f"  · {member.get('name')} ({member.get('student_no') or '—'})")
    print(f"  GitHub: {meta.GITHUB_URL}")


if __name__ == "__main__":
    main()
