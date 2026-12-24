#!/usr/bin/env python3
"""Спрощені межі областей для перевірки обласних переліків укриттів.

    python3 tools/maps/oblast_areas.py ukraine-latest.osm.pbf \
        tools/maps/official/oblasts.json

official_pois.py відкидає точку, яка лежить поза областю свого джерела: це або
помилка в координатах, або однойменне місто в іншій області. Межі беремо з
OpenStreetMap (boundary=administrative, admin_level=4) і спрощуємо до ~500 м.
Потрібен pyosmium (pip install osmium).

Вихід: {"v": 1, "areas": {"Черкаська": [[[lon, lat], ...], ...]}}; кільця
зовнішні й внутрішні разом, точка всередині - непарна кількість перетинів.
"""
import json
import math
import sys

TOLERANCE_DEG = 0.005


def simplify(pts, tol):
    """Дуглас - Пекер без рекурсії."""
    keep = {0, len(pts) - 1}
    stack = [(0, len(pts) - 1)]
    while stack:
        a, b = stack.pop()
        (x1, y1), (x2, y2) = pts[a], pts[b]
        dx, dy = x2 - x1, y2 - y1
        length = math.hypot(dx, dy)
        best, far = tol, None
        for i in range(a + 1, b):
            x, y = pts[i]
            if length:
                d = abs(dy * (x - x1) - dx * (y - y1)) / length
            else:
                d = math.hypot(x - x1, y - y1)
            if d > best:
                best, far = d, i
        if far is not None:
            keep.add(far)
            stack += [(a, far), (far, b)]
    return [[round(pts[i][0], 3), round(pts[i][1], 3)] for i in sorted(keep)]


def ring_points(ring):
    pts = [(n.lon, n.lat) for n in ring]
    half = len(pts) // 2  # замкнене кільце ділимо навпіл, інакше перша й остання точки збігаються
    for tol in (TOLERANCE_DEG, TOLERANCE_DEG / 10):  # малі анклави (Коцюбинське) точніше
        out = simplify(pts[:half + 1], tol)[:-1] + simplify(pts[half:], tol)[:-1]
        if len(out) > 5:
            break
    return out


def main(argv):
    if len(argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    import osmium

    areas = {}
    fp = osmium.FileProcessor(argv[1]).with_areas(
        osmium.filter.TagFilter(("admin_level", "4"))).with_filter(
        osmium.filter.EntityFilter(osmium.osm.AREA))
    for o in fp:
        name = o.tags.get("name:uk") or o.tags.get("name", "")
        if o.tags.get("boundary") != "administrative" or not name.endswith(" область"):
            continue
        rings = []
        for outer in o.outer_rings():
            rings.append(ring_points(outer))
            rings += [ring_points(inner) for inner in o.inner_rings(outer)]
        areas[name.split()[0]] = [r for r in rings if len(r) > 3]
    with open(argv[2], "w", encoding="utf-8", newline="\n") as fh:
        json.dump({"v": 1, "areas": dict(sorted(areas.items()))}, fh,
                  ensure_ascii=False, separators=(",", ":"))
        fh.write("\n")
    print(f"областей: {len(areas)}")
    return 0 if areas else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
