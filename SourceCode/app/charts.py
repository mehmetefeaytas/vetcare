"""
Sunucu tarafı SVG grafik üretici.

Ödev şablonu 9.2: "SQL sonuçlarıyla en az 5 farklı grafik veya görselleştirme
oluşturulmalıdır. Çubuk, çizgi, pasta, histogram, dağılım, ısı haritası,
coğrafi harita, zaman serisi ve karşılaştırmalı grafikler kullanılabilir."

Harici JS grafiği yerine SVG üretiliyor: demo sırasında CDN/JS hatası riski yok,
çıktı doğrudan yazdırılabilir ve kaynak veriden türetildiği denetlenebilir.

Grafik tipleri
    line     : zaman serisi / çizgi grafik
    area     : dolgulu çizgi (trend)
    bar      : dikey çubuk
    hbar     : yatay çubuk (kategori sıralaması)
    donut    : halka grafik (pay dağılımı)
    histogram: dağılım (kutu aralıklarına göre frekans)
"""
from __future__ import annotations

import math

#: Sorgu id -> grafik tanımı. Hangi sorgu hangi grafikle gösterilecek.
CHART_SPECS: dict[int, dict] = {
    64: {"type": "hbar", "label": 1, "value": 3, "title": "Bu ay en çok satılan ürünler (adet)"},
    65: {"type": "hbar", "label": 1, "value": 4, "title": "Bu ay en çok alışveriş yapan müşteriler (TL)"},
    67: {"type": "bar", "label": 1, "value": 4, "title": "Kasiyer bazında toplam ciro (TL)"},
    69: {"type": "bar", "label": 0, "value": 1, "title": "Şube bazında bu ay cirosu (TL)"},
    71: {"type": "hbar", "label": 0, "value": 7, "title": "En kârlı ürünler (toplam kâr, TL)"},
    72: {"type": "donut", "label": 0, "value": 2, "title": "Ödeme yöntemi dağılımı (TL)"},
    30: {"type": "area", "label": 0, "value": 2, "title": "Aylık ciro trendi (TL)"},
    32: {"type": "donut", "label": 0, "value": 2, "title": "Ödeme yöntemi dağılımı (TL)"},
    28: {"type": "bar", "label": 0, "value": 1, "title": "Kategori bazında ürün sayısı"},
    54: {"type": "donut", "label": 0, "value": 2, "title": "Kategori cirosunun toplam içindeki payı (%)"},
    51: {"type": "hbar", "label": 2, "value": 3, "title": "Her kategoride en başarılı ilk 3 ürün (adet)"},
    52: {"type": "line", "label": 0, "value": 1, "title": "Aylık ciro değişimi (TL)"},
    3:  {"type": "bar", "label": 3, "value": None, "title": "Bugünkü siparişler (saat dağılımı)"},
    70: {"type": "histogram", "label": 3, "value": None, "title": "Eksik stok miktarı dağılımı"},
}

PALETTE = ["#e01e2b", "#52525b", "#f97316", "#a1a1aa", "#fb7185",
           "#3f3f46", "#f59e0b", "#71717a", "#fca5a5", "#27272a"]


def _fmt(value) -> str:
    try:
        number = float(value)
    except (TypeError, ValueError):
        return str(value)
    if abs(number) >= 1000:
        return f"{number:,.0f}".replace(",", ".")
    if number == int(number):
        return str(int(number))
    return f"{number:.1f}".replace(".", ",")


def _num(value) -> float:
    try:
        return float(value)
    except (TypeError, ValueError):
        return 0.0


def chart_spec_for(query_id: int) -> dict | None:
    return CHART_SPECS.get(query_id)


# ---------------------------------------------------------------------------
# Ortak yardımcılar
# ---------------------------------------------------------------------------
def _series(rows, label_idx: int, value_idx: int | None, limit: int = 12):
    """Satırlardan (etiket, değer) çiftleri üretir; en büyük N tanesi."""
    if not rows:
        return []
    if value_idx is None:            # değer sütunu yoksa satır sayısı sayılır
        pairs = [(str(r[label_idx]) if label_idx < len(r) else str(i + 1), 1.0)
                 for i, r in enumerate(rows)]
    else:
        pairs = []
        for r in rows:
            if label_idx >= len(r) or value_idx >= len(r):
                continue
            pairs.append((str(r[label_idx]), _num(r[value_idx])))
    pairs.sort(key=lambda p: p[1], reverse=True)
    return pairs[:limit]


# ---------------------------------------------------------------------------
# Çizgi / alan grafiği
# ---------------------------------------------------------------------------
def _line_chart(pairs, *, area: bool, width=680, height=260) -> str:
    pairs = list(reversed(pairs))            # zaman serisi eskiden yeniye
    values = [v for _, v in pairs] or [0]
    peak = max(values) or 1
    pad_l, pad_r, pad_t, pad_b = 56, 14, 16, 34
    plot_w, plot_h = width - pad_l - pad_r, height - pad_t - pad_b
    step = plot_w / max(len(pairs) - 1, 1)

    pts = []
    for i, (label, value) in enumerate(pairs):
        x = pad_l + i * step
        y = pad_t + plot_h * (1 - value / peak)
        pts.append((x, y, label, value))

    path = f"M{pts[0][0]:.1f},{pts[0][1]:.1f}"
    for i in range(1, len(pts)):
        x0, y0 = pts[i - 1][0], pts[i - 1][1]
        x1, y1 = pts[i][0], pts[i][1]
        cx = (x1 - x0) / 3
        path += f" C{x0 + cx:.1f},{y0:.1f} {x1 - cx:.1f},{y1:.1f} {x1:.1f},{y1:.1f}"
    area_path = (f"{path} L{pts[-1][0]:.1f},{pad_t + plot_h} "
                 f"L{pts[0][0]:.1f},{pad_t + plot_h} Z")

    parts = [f'<svg viewBox="0 0 {width} {height}" class="chart-svg" role="img">',
             '<defs><linearGradient id="ag" x1="0" y1="0" x2="0" y2="1">'
             '<stop offset="0%" stop-color="#e01e2b" stop-opacity=".18"/>'
             '<stop offset="100%" stop-color="#e01e2b" stop-opacity="0"/></linearGradient></defs>']

    for frac in (0, 0.5, 1):
        y = pad_t + plot_h * (1 - frac)
        parts.append(f'<line x1="{pad_l}" y1="{y:.1f}" x2="{width - pad_r}" y2="{y:.1f}" '
                     f'stroke="#eef0f2" stroke-width="1"/>')
        parts.append(f'<text x="{pad_l - 8}" y="{y + 3:.1f}" text-anchor="end" '
                     f'fill="#9ca3af" font-size="10">{_fmt(peak * frac)}</text>')

    if area:
        parts.append(f'<path d="{area_path}" fill="url(#ag)"/>')
    parts.append(f'<path d="{path}" fill="none" stroke="#e01e2b" stroke-width="2" '
                 f'stroke-linejoin="round"/>')

    for i, (x, y, label, value) in enumerate(pts):
        r = 4 if i == len(pts) - 1 else 3
        fill = "#e01e2b" if i == len(pts) - 1 else "#fff"
        parts.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r}" fill="{fill}" '
                     f'stroke="#e01e2b" stroke-width="2"><title>{label}: {_fmt(value)}</title></circle>')
        if len(pts) <= 12:
            parts.append(f'<text x="{x:.1f}" y="{height - 10}" text-anchor="middle" '
                         f'fill="#9ca3af" font-size="10">{label[:8]}</text>')

    parts.append("</svg>")
    return "".join(parts)


# ---------------------------------------------------------------------------
# Dikey çubuk
# ---------------------------------------------------------------------------
def _bar_chart(pairs, *, width=680, height=260) -> str:
    pairs = pairs[:10]
    values = [v for _, v in pairs] or [0]
    peak = max(values) or 1
    pad_l, pad_r, pad_t, pad_b = 56, 14, 16, 48
    plot_w, plot_h = width - pad_l - pad_r, height - pad_t - pad_b
    slot = plot_w / max(len(pairs), 1)
    bar_w = min(slot * 0.62, 54)

    parts = [f'<svg viewBox="0 0 {width} {height}" class="chart-svg" role="img">']
    for frac in (0, 0.5, 1):
        y = pad_t + plot_h * (1 - frac)
        parts.append(f'<line x1="{pad_l}" y1="{y:.1f}" x2="{width - pad_r}" y2="{y:.1f}" '
                     f'stroke="#eef0f2" stroke-width="1"/>')
        parts.append(f'<text x="{pad_l - 8}" y="{y + 3:.1f}" text-anchor="end" '
                     f'fill="#9ca3af" font-size="10">{_fmt(peak * frac)}</text>')

    for i, (label, value) in enumerate(pairs):
        h = plot_h * (value / peak)
        x = pad_l + slot * i + (slot - bar_w) / 2
        y = pad_t + plot_h - h
        parts.append(f'<rect x="{x:.1f}" y="{y:.1f}" width="{bar_w:.1f}" height="{max(h, 2):.1f}" '
                     f'rx="3" fill="#e01e2b"><title>{label}: {_fmt(value)}</title></rect>')
        parts.append(f'<text x="{x + bar_w / 2:.1f}" y="{y - 5:.1f}" text-anchor="middle" '
                     f'fill="#6b7280" font-size="9.5">{_fmt(value)}</text>')
        short = label[:10] + "…" if len(label) > 11 else label
        parts.append(f'<text x="{x + bar_w / 2:.1f}" y="{height - 26}" text-anchor="middle" '
                     f'fill="#9ca3af" font-size="9.5">{short}</text>')
        parts.append(f'<text x="{x + bar_w / 2:.1f}" y="{height - 14}" text-anchor="middle" '
                     f'fill="#cbd5e1" font-size="9">#{i + 1}</text>')
    parts.append("</svg>")
    return "".join(parts)


# ---------------------------------------------------------------------------
# Yatay çubuk
# ---------------------------------------------------------------------------
def _hbar_chart(pairs, *, width=680) -> str:
    pairs = pairs[:10]
    peak = max((v for _, v in pairs), default=1) or 1
    row_h, gap, label_w = 30, 8, 210
    height = len(pairs) * (row_h + gap) + 12
    bar_area = width - label_w - 70

    parts = [f'<svg viewBox="0 0 {width} {height}" class="chart-svg" role="img">']
    for i, (label, value) in enumerate(pairs):
        y = 6 + i * (row_h + gap)
        w = max(bar_area * (value / peak), 2)
        short = label if len(label) <= 30 else label[:29] + "…"
        parts.append(f'<text x="0" y="{y + row_h / 2 + 4:.1f}" fill="#374151" font-size="11">'
                     f'{short}</text>')
        parts.append(f'<rect x="{label_w}" y="{y}" width="{bar_area}" height="{row_h}" '
                     f'rx="4" fill="#f3f6f6"/>')
        parts.append(f'<rect x="{label_w}" y="{y}" width="{w:.1f}" height="{row_h}" rx="4" '
                     f'fill="#e01e2b"><title>{label}: {_fmt(value)}</title></rect>')
        parts.append(f'<text x="{label_w + bar_area + 8}" y="{y + row_h / 2 + 4:.1f}" '
                     f'fill="#e01e2b" font-size="11" font-weight="600">{_fmt(value)}</text>')
    parts.append("</svg>")
    return "".join(parts)


# ---------------------------------------------------------------------------
# Donut (pasta)
# ---------------------------------------------------------------------------
def _donut_chart(pairs, *, width=520, height=250) -> str:
    """Halka grafik. Kompakt viewBox: dar sütunlarda da metin okunur kalır."""
    pairs = pairs[:8]
    total = sum(v for _, v in pairs) or 1
    cx, cy, r_out, r_in = 112, height / 2, 78, 48
    parts = [f'<svg viewBox="0 0 {width} {height}" class="chart-svg" role="img">']

    angle = -math.pi / 2
    for i, (label, value) in enumerate(pairs):
        share = value / total
        sweep = share * 2 * math.pi
        end = angle + sweep
        large = 1 if sweep > math.pi else 0

        def pt(r, a):
            return cx + r * math.cos(a), cy + r * math.sin(a)

        x1, y1 = pt(r_out, angle)
        x2, y2 = pt(r_out, end)
        x3, y3 = pt(r_in, end)
        x4, y4 = pt(r_in, angle)
        color = PALETTE[i % len(PALETTE)]
        if share >= 0.9999:
            parts.append(f'<circle cx="{cx}" cy="{cy}" r="{(r_out + r_in) / 2}" '
                         f'fill="none" stroke="{color}" stroke-width="{r_out - r_in}">'
                         f'<title>{label}: {_fmt(value)}</title></circle>')
        else:
            parts.append(
                f'<path d="M{x1:.2f},{y1:.2f} A{r_out},{r_out} 0 {large} 1 {x2:.2f},{y2:.2f} '
                f'L{x3:.2f},{y3:.2f} A{r_in},{r_in} 0 {large} 0 {x4:.2f},{y4:.2f} Z" '
                f'fill="{color}"><title>{label}: {_fmt(value)}</title></path>')

        # legend
        ly = 34 + i * 24
        parts.append(f'<rect x="235" y="{ly - 9}" width="10" height="10" rx="2" fill="{color}"/>')
        parts.append(f'<text x="253" y="{ly}" fill="#374151" font-size="11">'
                     f'{label[:28]}</text>')
        parts.append(f'<text x="{width - 8}" y="{ly}" text-anchor="end" fill="#6b7280" '
                     f'font-size="11" font-weight="600">{share * 100:.1f}%</text>')
        angle = end

    parts.append(f'<text x="{cx}" y="{cy - 4}" text-anchor="middle" fill="#9ca3af" font-size="9.5">toplam</text>')
    parts.append(f'<text x="{cx}" y="{cy + 13}" text-anchor="middle" fill="#111827" '
                 f'font-size="13.5" font-weight="700">{_fmt(total)}</text>')
    parts.append("</svg>")
    return "".join(parts)


# ---------------------------------------------------------------------------
# Histogram (dağılım)
# ---------------------------------------------------------------------------
def _histogram_chart(pairs, *, width=680, height=260, bins=8) -> str:
    values = sorted(v for _, v in pairs if v is not None)
    if not values:
        values = [0]
    lo, hi = min(values), max(values)
    if hi == lo:
        hi = lo + 1
    step = (hi - lo) / bins
    counts = [0] * bins
    for v in values:
        idx = min(int((v - lo) / step), bins - 1) if step else 0
        counts[idx] += 1
    peak = max(counts) or 1

    pad_l, pad_r, pad_t, pad_b = 46, 14, 16, 42
    plot_w, plot_h = width - pad_l - pad_r, height - pad_t - pad_b
    slot = plot_w / bins
    bar_w = slot * 0.78

    parts = [f'<svg viewBox="0 0 {width} {height}" class="chart-svg" role="img">']
    for frac in (0, 0.5, 1):
        y = pad_t + plot_h * (1 - frac)
        parts.append(f'<line x1="{pad_l}" y1="{y:.1f}" x2="{width - pad_r}" y2="{y:.1f}" '
                     f'stroke="#eef0f2" stroke-width="1"/>')
        parts.append(f'<text x="{pad_l - 8}" y="{y + 3:.1f}" text-anchor="end" '
                     f'fill="#9ca3af" font-size="10">{int(peak * frac)}</text>')

    for i, count in enumerate(counts):
        h = plot_h * (count / peak)
        x = pad_l + slot * i + (slot - bar_w) / 2
        y = pad_t + plot_h - h
        parts.append(f'<rect x="{x:.1f}" y="{y:.1f}" width="{bar_w:.1f}" height="{max(h, 1):.1f}" '
                     f'rx="2" fill="#e01e2b" opacity=".85"><title>{count} kayıt</title></rect>')
        lo_edge = lo + step * i
        parts.append(f'<text x="{x + bar_w / 2:.1f}" y="{height - 24}" text-anchor="middle" '
                     f'fill="#9ca3af" font-size="9">{_fmt(lo_edge)}</text>')
    parts.append(f'<text x="{width / 2}" y="{height - 6}" text-anchor="middle" '
                 f'fill="#cbd5e1" font-size="10">aralık başlangıcı</text>')
    parts.append("</svg>")
    return "".join(parts)


# ---------------------------------------------------------------------------
# Giriş noktası
# ---------------------------------------------------------------------------
def build_chart(spec: dict, headers: list, rows: list) -> dict | None:
    """Verilen tanıma göre SVG üretir. Grafik üretilemezse None döner."""
    label_idx = spec.get("label", 0)
    value_idx = spec.get("value")
    if value_idx is not None and value_idx >= len(headers):
        return None
    if label_idx >= len(headers):
        return None

    pairs = _series(rows, label_idx, value_idx)
    if not pairs:
        return None

    kind = spec["type"]
    builders = {
        "line": lambda p: _line_chart(p, area=False),
        "area": lambda p: _line_chart(p, area=True),
        "bar": _bar_chart,
        "hbar": _hbar_chart,
        "donut": _donut_chart,
        "histogram": _histogram_chart,
    }
    builder = builders.get(kind)
    if builder is None:
        return None

    svg = builder(pairs).replace('class="chart-svg"',
                                 f'class="chart-svg" data-chart="{kind}"', 1)
    return {
        "type": kind,
        "title": spec.get("title", ""),
        "svg": svg,
        "point_count": len(pairs),
    }
