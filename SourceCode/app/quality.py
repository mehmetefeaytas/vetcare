"""İş kuralları ve test senaryoları ekranları.

Ödev şablonu 10. ve 11. bölümleri: iş kuralları canlı gösterilmeli, test
senaryolarının beklenen/gerçekleşen sonuçları listelenmeli.
"""
from __future__ import annotations

import json

from flask import Blueprint, current_app, render_template

from .auth import role_required
from .business_rules import BUSINESS_RULES, TEST_SCENARIOS

bp = Blueprint("quality", __name__, url_prefix="/admin/kalite")


def _load_test_results() -> dict:
    """Scripts/test_scenarios.py çıktısını okur (yoksa boş sonuç)."""
    path = current_app.config.get("TEST_RESULTS_PATH")
    if not path:
        return {}
    try:
        with open(path, encoding="utf-8") as handle:
            return json.load(handle)
    except (OSError, json.JSONDecodeError):
        return {}


@bp.route("/is-kurallari")
@role_required("admin")
def business_rules():
    return render_template("admin/business_rules.html", rules=BUSINESS_RULES)


@bp.route("/test-senaryolari")
@role_required("admin")
def test_scenarios():
    results = _load_test_results()
    by_no = {row["no"]: row for row in results.get("results", [])}
    rows = []
    for scenario in TEST_SCENARIOS:
        actual = by_no.get(scenario["no"])
        rows.append({
            **scenario,
            "actual": actual["actual"] if actual else "Henüz çalıştırılmadı",
            "status": actual["status"] if actual else "ÇALIŞTIRILMADI",
            "ok": actual["ok"] if actual else None,
        })
    summary = {
        "total": len(rows),
        "passed": sum(1 for r in rows if r["ok"]),
        "failed": sum(1 for r in rows if r["ok"] is False),
        "generated_at": results.get("generated_at"),
    }
    return render_template("admin/test_scenarios.html", rows=rows, summary=summary)
