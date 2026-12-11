"""Оглядова карта України для вкладки «Карти»: межі областей.

Береться з Natural Earth (admin 1, масштаб 1:10m; суспільне надбання,
https://www.naturalearthdata.com), спрощується й пишеться компактним JSON,
який застосунок вбудовує як asset. Межі приблизні: вони лише показують, де
яка область, щоб людина могла натиснути свою. Справжні карти приходять
пакетами.

    curl -LO https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_10m_admin_1_states_provinces.geojson
    python3 tools/maps/build_overview.py ne_10m_admin_1_states_provinces.geojson app/assets/maps/ukraine_regions.json
"""

import json
import sys

# Код ISO 3166-2 → ідентифікатор області в core/.../regions.rs.
# Севастополь малюється як частина Криму: окремого пакета карти в нього немає.
ISO = {
    "UA-05": "vinnytska", "UA-07": "volynska", "UA-12": "dnipropetrovska",
    "UA-14": "donetska", "UA-18": "zhytomyrska", "UA-21": "zakarpatska",
    "UA-23": "zaporizka", "UA-26": "ivano-frankivska", "UA-32": "kyivska",
    "UA-30": "kyiv", "UA-35": "kirovohradska", "UA-09": "luhanska",
    "UA-46": "lvivska", "UA-48": "mykolaivska", "UA-51": "odeska",
    "UA-53": "poltavska", "UA-56": "rivnenska", "UA-59": "sumska",
    "UA-61": "ternopilska", "UA-63": "kharkivska", "UA-65": "khersonska",
    "UA-68": "khmelnytska", "UA-71": "cherkaska", "UA-77": "chernivetska",
    "UA-74": "chernihivska", "UA-43": "krym", "UA-40": "krym",
}

TOLERANCE = 0.012  # градуса, близько кілометра
MIN_AREA = 0.004  # дрібні острови не потрібні


def _dist(p, a, b):
    (x, y), (x1, y1), (x2, y2) = p, a, b
    dx, dy = x2 - x1, y2 - y1
    if dx == 0 and dy == 0:
        return ((x - x1) ** 2 + (y - y1) ** 2) ** 0.5
    t = max(0, min(1, ((x - x1) * dx + (y - y1) * dy) / (dx * dx + dy * dy)))
    return ((x - x1 - t * dx) ** 2 + (y - y1 - t * dy) ** 2) ** 0.5


def simplify(pts, tol):
    """Дуглас — Пекер без рекурсії."""
    keep = [False] * len(pts)
    keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        i, j = stack.pop()
        best, idx = 0.0, None
        for k in range(i + 1, j):
            d = _dist(pts[k], pts[i], pts[j])
            if d > best:
                best, idx = d, k
        if idx is not None and best > tol:
            keep[idx] = True
            stack += [(i, idx), (idx, j)]
    return [p for p, k in zip(pts, keep) if k]


def area(ring):
    return abs(sum(x1 * y2 - x2 * y1 for (x1, y1), (x2, y2) in zip(ring, ring[1:]))) / 2


def main(src, dst):
    doc = json.load(open(src, encoding="utf-8"))
    out = {}
    for f in doc["features"]:
        rid = ISO.get(f["properties"].get("iso_3166_2"))
        if not rid:
            continue
        g = f["geometry"]
        polys = g["coordinates"] if g["type"] == "MultiPolygon" else [g["coordinates"]]
        for poly in polys:
            outer = poly[0]  # отвори в областях не потрібні для огляду
            if area(outer) < MIN_AREA:
                continue
            ring = simplify(outer, TOLERANCE)
            if len(ring) < 4:
                continue
            out.setdefault(rid, []).append(
                [[round(x, 3), round(y, 3)] for x, y in ring]
            )
    missing = sorted(set(ISO.values()) - set(out))
    if missing:
        sys.exit(f"немає меж для: {', '.join(missing)}")
    with open(dst, "w", encoding="utf-8") as fh:
        json.dump(dict(sorted(out.items())), fh, separators=(",", ":"))
        fh.write("\n")
    pts = sum(len(r) for rings in out.values() for r in rings)
    print(f"{dst}: {len(out)} областей, {pts} точок")


if __name__ == "__main__":
    main(*sys.argv[1:3])
