"""
Proje kimlik bilgileri (rapor kapağı ve görev dağılımı için).

Bu dosyayı doldurun; `Scripts/build_report.py` raporu üretirken bu değerleri
kullanır. Boş bırakılan alanlar raporda "—" olarak görünür.

Ödev şablonu 12. bölüm: "Kapak, grup üyeleri, proje adı, amaç ve kapsam."
Ödev şablonu 13. bölüm: "GitHub repository bağlantısı paylaşılmalıdır."
"""
from __future__ import annotations

#: Ders bilgisi
COURSE = "Veritabanı Yönetim Sistemleri"
TERM = "2026 Güz"

#: Proje adı (kapakta büyük başlık)
PROJECT_TITLE = "VetCare"
PROJECT_SUBTITLE = "Veteriner Klinik & Pet Shop<br>Satış ve Sipariş Yönetim Sistemi"

#: Grup üyeleri — ödev 2 kişilik grup istiyor.
#: Her üye: ad soyad ve (varsa) öğrenci numarası.
GROUP_MEMBERS = [
    {"name": "Mehmet Efe Aytaş", "student_no": "—"},
]

#: GitHub repository bağlantısı (teslimde doldurulmalı)
GITHUB_URL = "https://github.com/mehmetefeaytas/vetcare"

#: Canlı uygulama adresi (Vercel dağıtımı)
LIVE_URL = "https://vetcare-delta-lemon.vercel.app"

#: Öğretim elemanı (kapakta gösterilir, isteğe bağlı)
INSTRUCTOR = "—"


def member_lines() -> list[str]:
    """Kapakta gösterilecek üye satırları."""
    lines = []
    for member in GROUP_MEMBERS:
        name = (member.get("name") or "").strip()
        number = (member.get("student_no") or "").strip()
        if not name:
            continue
        if number and number != "—":
            lines.append(f"{name} ({number})")
        else:
            lines.append(name)
    return lines or ["—"]
