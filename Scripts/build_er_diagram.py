"""
ER diyagramını SVG/HTML olarak üretir.

Ödev şablonu: "ER diyagramı, en az 10 ilişkili tablo, ilişki kardinaliteleri."

Diyagram elle çizilmemiştir: tablo tanımları ve ilişkiler bu dosyadaki veri
yapısından üretilir; şema değişirse tek yerden güncellenir.

Kullanım:
    python Scripts/build_er_diagram.py
Çıktı:
    ER_Diagram.svg, ER_Diagram.html (Chrome ile PDF'e çevrilir)
"""
from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from paths import ROOT  # noqa: E402

OUTPUT_SVG = ROOT / "ER_Diagram.svg"
OUTPUT_HTML = ROOT / "ER_Diagram.html"

#: (ad, x, y, [(sütun, tip, anahtar)], vurgu_rengi) — anahtar: "PK" | "FK" | ""
ENTITIES = [
    ("roles", 40, 40, [
        ("id", "INTEGER", "PK"), ("code", "TEXT UNIQUE", ""), ("name", "TEXT", ""),
    ], "#0f766e"),
    ("users", 40, 230, [
        ("id", "INTEGER", "PK"), ("email", "TEXT UNIQUE", ""),
        ("password_hash", "TEXT", ""), ("full_name", "TEXT", ""),
        ("phone", "TEXT", ""), ("city", "TEXT", ""),
        ("is_active", "INTEGER", ""), ("created_at", "TEXT", ""),
    ], "#0f766e"),
    ("user_roles", 330, 40, [
        ("user_id", "INTEGER", "FK"), ("role_id", "INTEGER", "FK"),
    ], "#0ea5e9"),
    ("branches", 330, 160, [
        ("id", "INTEGER", "PK"), ("code", "TEXT UNIQUE", ""),
        ("name", "TEXT", ""), ("city", "TEXT", ""),
        ("district", "TEXT", ""), ("phone", "TEXT", ""),
    ], "#0f766e"),
    ("cashiers", 330, 330, [
        ("id", "INTEGER", "PK"), ("user_id", "INTEGER UNIQUE", "FK"),
        ("branch_id", "INTEGER", "FK"), ("employee_no", "TEXT UNIQUE", ""),
        ("hired_at", "TEXT", ""),
    ], "#0ea5e9"),
    ("categories", 620, 40, [
        ("id", "INTEGER", "PK"), ("name", "TEXT UNIQUE", ""),
        ("parent_id", "INTEGER", "FK"), ("description", "TEXT", ""),
    ], "#8b5cf6"),
    ("suppliers", 620, 200, [
        ("id", "INTEGER", "PK"), ("name", "TEXT UNIQUE", ""),
        ("contact_name", "TEXT", ""), ("phone", "TEXT", ""), ("city", "TEXT", ""),
    ], "#0f766e"),
    ("products", 620, 370, [
        ("id", "INTEGER", "PK"), ("sku", "TEXT UNIQUE", ""),
        ("name", "TEXT", ""), ("category_id", "INTEGER", "FK"),
        ("supplier_id", "INTEGER", "FK"), ("price_kurus", "INTEGER", ""),
        ("cost_kurus", "INTEGER", ""), ("requires_prescription", "INTEGER", ""),
    ], "#8b5cf6"),
    ("product_suppliers", 930, 40, [
        ("product_id", "INTEGER", "FK"), ("supplier_id", "INTEGER", "FK"),
        ("supply_price", "INTEGER", ""), ("lead_time_days", "INTEGER", ""),
    ], "#0ea5e9"),
    ("inventory", 930, 180, [
        ("product_id", "INTEGER", "FK"), ("branch_id", "INTEGER", "FK"),
        ("quantity", "INTEGER CHECK>=0", ""), ("reorder_level", "INTEGER", ""),
    ], "#0ea5e9"),
    ("breeds", 930, 330, [
        ("id", "INTEGER", "PK"), ("breed_key", "TEXT UNIQUE", ""),
        ("species", "TEXT", ""), ("name", "TEXT UNIQUE", ""),
        ("size_class", "TEXT", ""),
    ], "#f59e0b"),
    ("pets", 1200, 40, [
        ("id", "INTEGER", "PK"), ("owner_id", "INTEGER", "FK"),
        ("name", "TEXT", ""), ("species", "TEXT", ""),
        ("breed", "TEXT", ""), ("breed_id", "INTEGER", "FK"),
        ("weight_kg", "REAL", ""), ("microchip_no", "TEXT UNIQUE", ""),
    ], "#f59e0b"),
    ("appointments", 1200, 290, [
        ("id", "INTEGER", "PK"), ("pet_id", "INTEGER", "FK"),
        ("vet_id", "INTEGER", "FK"), ("branch_id", "INTEGER", "FK"),
        ("scheduled_at", "TEXT", ""), ("status", "TEXT", ""),
        ("diagnosis", "TEXT", ""), ("fee_kurus", "INTEGER", ""),
    ], "#f59e0b"),
    ("prescriptions", 1200, 530, [
        ("id", "INTEGER", "PK"), ("appointment_id", "INTEGER UNIQUE", "FK"),
        ("issued_at", "TEXT", ""), ("notes", "TEXT", ""),
    ], "#f59e0b"),
    ("prescription_items", 1490, 530, [
        ("id", "INTEGER", "PK"), ("prescription_id", "INTEGER", "FK"),
        ("product_id", "INTEGER", "FK"), ("dose", "TEXT", ""),
        ("quantity", "INTEGER", ""),
    ], "#f59e0b"),
    ("orders", 930, 560, [
        ("id", "INTEGER", "PK"), ("order_no", "TEXT UNIQUE", ""),
        ("customer_id", "INTEGER", "FK"), ("branch_id", "INTEGER", "FK"),
        ("cashier_id", "INTEGER", "FK"), ("channel", "TEXT", ""),
        ("status", "TEXT", ""), ("order_date", "TEXT", ""),
    ], "#0f766e"),
    ("order_items", 620, 700, [
        ("id", "INTEGER", "PK"), ("order_id", "INTEGER", "FK"),
        ("product_id", "INTEGER", "FK"), ("quantity", "INTEGER", ""),
        ("unit_price_kurus", "INTEGER", ""),
    ], "#0f766e"),
    ("sales", 330, 700, [
        ("id", "INTEGER", "PK"), ("order_id", "INTEGER UNIQUE", "FK"),
        ("invoice_no", "TEXT UNIQUE", ""), ("sale_date", "TEXT", ""),
        ("subtotal_kurus", "INTEGER", ""), ("total_kurus", "INTEGER", ""),
    ], "#0f766e"),
    ("payments", 40, 700, [
        ("id", "INTEGER", "PK"), ("sale_id", "INTEGER", "FK"),
        ("method", "TEXT", ""), ("amount_kurus", "INTEGER", ""),
        ("paid_at", "TEXT", ""),
    ], "#0f766e"),
    ("query_log", 1490, 40, [
        ("id", "INTEGER", "PK"), ("user_id", "INTEGER", "FK"),
        ("page", "TEXT", ""), ("statement_type", "TEXT", ""),
        ("sql_text", "TEXT", ""), ("duration_ms", "REAL", ""),
        ("executed_at", "TEXT", ""),
    ], "#6b7280"),
]

#: (kaynak_tablo, hedef_tablo, kardinalite, etiket)
RELATIONS = [
    ("user_roles", "users", "N:1", ""),
    ("user_roles", "roles", "N:1", ""),
    ("cashiers", "users", "1:1", ""),
    ("cashiers", "branches", "N:1", ""),
    ("categories", "categories", "1:N", "parent"),
    ("products", "categories", "N:1", ""),
    ("products", "suppliers", "N:1", ""),
    ("product_suppliers", "products", "N:1", ""),
    ("product_suppliers", "suppliers", "N:1", ""),
    ("inventory", "products", "N:1", ""),
    ("inventory", "branches", "N:1", ""),
    ("pets", "users", "N:1", "sahip"),
    ("pets", "breeds", "N:1", ""),
    ("appointments", "pets", "N:1", ""),
    ("appointments", "users", "N:1", "vet"),
    ("appointments", "branches", "N:1", ""),
    ("prescriptions", "appointments", "1:1", ""),
    ("prescription_items", "prescriptions", "N:1", ""),
    ("prescription_items", "products", "N:1", ""),
    ("orders", "users", "N:1", "müşteri"),
    ("orders", "branches", "N:1", ""),
    ("orders", "cashiers", "N:1", ""),
    ("order_items", "orders", "N:1", ""),
    ("order_items", "products", "N:1", ""),
    ("sales", "orders", "1:1", ""),
    ("payments", "sales", "N:1", ""),
    ("query_log", "users", "N:1", ""),
]

CARD_W = 250
HEADER_H = 34
ROW_H = 19
PAD = 10
Y_OFFSET = 34        # başlık için üst boşluk
EDGE = "#dbe2e8"
LINE = "#cbd5e1"


def card_height(entity) -> int:
    return HEADER_H + len(entity[3]) * ROW_H + PAD


def build_svg() -> str:
    max_x = max(e[1] for e in ENTITIES) + CARD_W + 60
    max_y = max(e[2] + Y_OFFSET + card_height(e) for e in ENTITIES) + 130
    by_name = {e[0]: e for e in ENTITIES}

    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {max_x} {max_y}" '
        f'width="{max_x}" height="{max_y}" '
        f'font-family="Inter, -apple-system, Helvetica, Arial, sans-serif">',
        f'<rect width="{max_x}" height="{max_y}" fill="#ffffff"/>',
        '<text x="40" y="26" font-size="17" font-weight="700" fill="#111827">'
        'VetCare — Varlık-İlişki (ER) Diyagramı</text>',
        '<text x="40" y="44" font-size="11" fill="#6b7280">'
        f'{len(ENTITIES)} tablo · 1-1, 1-N ve N-N ilişkiler · '
        'PK / FK / UNIQUE / CHECK kısıtları</text>',
    ]

    # --- ilişki çizgileri ---
    for src, dst, card, label in RELATIONS:
        if src not in by_name or dst not in by_name:
            continue
        s, d = by_name[src], by_name[dst]
        sx = s[1] + CARD_W / 2
        sy = s[2] + Y_OFFSET + card_height(s) / 2
        dx = d[1] + CARD_W / 2
        dy = d[2] + Y_OFFSET + card_height(d) / 2

        mid_y = (sy + dy) / 2
        path = (f"M{sx:.0f},{sy:.0f} L{sx:.0f},{mid_y:.0f} "
                f"L{dx:.0f},{mid_y:.0f} L{dx:.0f},{dy:.0f}")
        parts.append(f'<path d="{path}" fill="none" stroke="{LINE}" stroke-width="1.2" '
                     f'stroke-dasharray="4 3"/>')
        parts.append(f'<path d="M{dx - 4:.0f},{dy - 7:.0f} L{dx:.0f},{dy:.0f} '
                     f'L{dx + 4:.0f},{dy - 7:.0f}" fill="none" stroke="#94a3b8" '
                     f'stroke-width="1.2"/>')

        if label:
            lx = (sx + dx) / 2
            ly = mid_y - 4
            parts.append(f'<rect x="{lx - 22:.0f}" y="{ly - 9:.0f}" width="44" '
                         f'height="13" rx="3" fill="#ffffff"/>')
            parts.append(f'<text x="{lx:.0f}" y="{ly:.0f}" font-size="8.5" '
                         f'fill="#6b7280" text-anchor="middle">{label}</text>')

        # kardinalite etiketi: dikey segment üzerinde, kart kenarının dışında
        cx = sx
        cy = (sy + mid_y) / 2 if abs(dy - sy) > 60 else mid_y + 8
        parts.append(f'<rect x="{cx + 4:.0f}" y="{cy - 7:.0f}" width="28" height="13" '
                     f'rx="3" fill="#ffffff" stroke="#e2e8f0"/>')
        parts.append(f'<text x="{cx + 18:.0f}" y="{cy + 2.5:.0f}" font-size="8" '
                     f'fill="#475569" text-anchor="middle">{card}</text>')

    # --- kartlar ---
    for name, x, y0, cols, color in ENTITIES:
        y = y0 + Y_OFFSET
        h = card_height((name, x, y, cols, color))
        parts.append('<g>')
        parts.append(f'<rect x="{x}" y="{y}" width="{CARD_W}" height="{h}" rx="7" '
                     f'fill="#ffffff" stroke="{EDGE}" stroke-width="1.2"/>')
        parts.append(f'<path d="M{x},{y + 7} a7,7 0 0 1 7,-7 h{CARD_W - 14} '
                     f'a7,7 0 0 1 7,7 v{HEADER_H - 7} h-{CARD_W} z" fill="{color}"/>')
        parts.append(f'<text x="{x + 11}" y="{y + 21}" font-size="12" '
                     f'font-weight="700" fill="#ffffff">{name}</text>')

        for i, (col, typ, key) in enumerate(cols):
            cy = y + HEADER_H + 14 + i * ROW_H
            if key == "PK":
                parts.append(f'<rect x="{x + 8}" y="{cy - 9}" width="19" height="12" '
                             f'rx="2" fill="#fef3c7"/>')
                parts.append(f'<text x="{x + 17.5}" y="{cy}" font-size="7.5" '
                             f'font-weight="700" fill="#92400e" '
                             f'text-anchor="middle">PK</text>')
            elif key == "FK":
                parts.append(f'<rect x="{x + 8}" y="{cy - 9}" width="19" height="12" '
                             f'rx="2" fill="#e0f2fe"/>')
                parts.append(f'<text x="{x + 17.5}" y="{cy}" font-size="7.5" '
                             f'font-weight="700" fill="#075985" '
                             f'text-anchor="middle">FK</text>')
            weight = 600 if key else 400
            parts.append(f'<text x="{x + 32}" y="{cy}" font-size="9.5" '
                         f'fill="#111827" font-weight="{weight}">{col}</text>')
            parts.append(f'<text x="{x + CARD_W - 9}" y="{cy}" font-size="8" '
                         f'fill="#94a3b8" text-anchor="end">{typ}</text>')
        parts.append('</g>')

    # --- lejant ---
    ly = max_y - 96
    parts.append('<g>')
    parts.append(f'<rect x="40" y="{ly}" width="{max_x - 80}" height="76" rx="8" '
                 f'fill="#f8fafc" stroke="#e2e8f0"/>')
    legend = [
        ("#0f766e", "Ticari süreç", "users, branches, orders, sales, payments"),
        ("#8b5cf6", "Katalog", "categories, products"),
        ("#0ea5e9", "İlişki / köprü tabloları",
         "user_roles, cashiers, inventory, product_suppliers"),
        ("#f59e0b", "Klinik süreç", "pets, breeds, appointments, prescriptions"),
    ]
    for i, (color, title, detail) in enumerate(legend):
        cx = 60 + (i % 2) * 640
        cy = ly + 24 + (i // 2) * 26
        parts.append(f'<rect x="{cx}" y="{cy - 8}" width="12" height="12" rx="3" '
                     f'fill="{color}"/>')
        parts.append(f'<text x="{cx + 19}" y="{cy + 1}" font-size="10" '
                     f'font-weight="600" fill="#374151">{title}</text>')
        parts.append(f'<text x="{cx + 19}" y="{cy + 13}" font-size="8.5" '
                     f'fill="#9ca3af">{detail}</text>')
    parts.append(f'<text x="{max_x - 60}" y="{ly + 66}" font-size="8.5" '
                 f'fill="#9ca3af" text-anchor="end">PK = birincil anahtar · '
                 f'FK = yabancı anahtar · kesikli çizgi = ilişki yönü</text>')
    parts.append('</g>')

    parts.append('</svg>')
    return "\n".join(parts)


def main() -> None:
    svg = build_svg()
    OUTPUT_SVG.write_text(svg, encoding="utf-8")
    print(f"✓ {OUTPUT_SVG.name} üretildi ({len(svg) / 1024:.0f} KB)")
    print(f"  {len(ENTITIES)} tablo, {len(RELATIONS)} ilişki")

    html = (
        '<!doctype html>\n<html lang="tr"><head><meta charset="utf-8">\n'
        '<title>VetCare — ER Diyagramı</title>\n<style>\n'
        '  @page { size: A3 landscape; margin: 12mm; }\n'
        '  body { margin: 0; font-family: Inter, -apple-system, Helvetica, Arial, sans-serif; }\n'
        '  svg { width: 100%; height: auto; }\n</style></head>\n'
        f'<body>{svg}</body></html>'
    )
    OUTPUT_HTML.write_text(html, encoding="utf-8")
    print("✓ ER_Diagram.html üretildi (PDF'e çevirmek için)")


if __name__ == "__main__":
    main()
