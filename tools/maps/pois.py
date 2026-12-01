#!/usr/bin/env python3
"""Важливі місця для офлайн-карти області: укриття, пункти незламності,
лікарні, аптеки, вода, поліція, пожежні, АЗС.

    python3 tools/maps/pois.py --filters filters.txt
    osmium tags-filter <область.osm.pbf> -e filters.txt -o f.pbf
    osmium export f.pbf -f geojsonseq --geometry-types=point,polygon --add-unique-id=type_id -o f.geojsonseq
    python3 tools/maps/pois.py f.geojsonseq <тека-пакета>/pois.json \
        [--official tools/maps/official/pois-official.json --bbox захід,південь,схід,північ]

Дані: OpenStreetMap (ODbL-1.0), ті самі, що й у тайлах карти, плюс
офіційні відкриті набори громад про укриття й пункти незламності
(tools/maps/official/, здебільшого CC BY 4.0). Офіційна точка в радіусі
50 м заміняє таку саму точку з OSM, щоб значки не дублювалися.

Формат pois.json (компактний, застосунок читає його сам):
    {"v": 1, "source": "...", "categories": {id: назва},
     "sources": {id: {"title", "license", "url"}},
     "items": [[lon, lat, cat, name, kind, address, hours, phone, note, source], ...]}
Поле source - ключ у "sources" ("osm" для OpenStreetMap).
Порожні поля - "". Координати округлені до 6 знаків (~10 см).
"""
import json
import math
import os
import re
import sys

# Порядок важливий: перша категорія, що підійшла, виграє.
CATEGORIES = {
    "shelter": "Укриття",
    "resilience": "Пункти незламності",
    "medical": "Лікарні",
    "pharmacy": "Аптеки",
    "water": "Вода",
    "police": "Поліція",
    "fire": "Пожежні",
    "fuel": "АЗС",
}

# Вирази для `osmium tags-filter`: грубий відбір, точні правила нижче.
FILTERS = [
    "nwr/shelter_type=bomb_shelter",
    "nwr/bunker_type=bomb_shelter",
    "nwr/station=subway",
    "nwr/name=*езламн*",
    "nwr/amenity=hospital,clinic,pharmacy,police,fire_station,"
    "drinking_water,water_point,fuel",
    "nwr/healthcare=hospital,clinic,pharmacy",
    "nwr/emergency=ambulance_station",
    "nwr/man_made=water_well,water_tap",
    "nwr/natural=spring",
]

RESILIENCE = re.compile(r"пункт\w*\s+незламн", re.IGNORECASE)


def classify(t):
    """(категорія, вид) для тегів OSM або None."""
    name = t.get("name:uk") or t.get("name") or ""
    amenity = t.get("amenity")
    healthcare = t.get("healthcare")
    if RESILIENCE.search(name) or RESILIENCE.search(t.get("description", "")):
        return "resilience", "Пункт незламності"
    if t.get("shelter_type") == "bomb_shelter" or t.get("bunker_type") == "bomb_shelter":
        return "shelter", "Укриття"
    if t.get("station") == "subway" and t.get("railway") == "station":
        return "shelter", "Станція метро"
    if amenity == "hospital" or healthcare == "hospital":
        return "medical", "Лікарня"
    if amenity == "clinic" or healthcare == "clinic":
        return "medical", "Поліклініка, амбулаторія"
    if t.get("emergency") == "ambulance_station":
        return "medical", "Станція швидкої допомоги"
    if amenity == "pharmacy" or healthcare == "pharmacy":
        return "pharmacy", "Аптека"
    if amenity == "drinking_water" or t.get("man_made") == "water_tap":
        return "water", "Питна вода"
    if amenity == "water_point":
        return "water", "Пункт води"
    if t.get("man_made") == "water_well":
        if t.get("drinking_water") == "no":
            return None
        return "water", "Колодязь"
    if t.get("natural") == "spring":
        if t.get("drinking_water") == "no":
            return None
        return "water", "Джерело"
    if amenity == "police":
        return "police", "Поліція"
    if amenity == "fire_station":
        return "fire", "Пожежна частина"
    if amenity == "fuel":
        return "fuel", "АЗС"
    return None


def note(t, cat):
    """Короткі важливі подробиці: доступ, місткість, питна чи ні."""
    out = []
    if t.get("access") in ("private", "no"):
        out.append("доступ обмежений")
    cap = t.get("capacity") or t.get("capacity:persons")
    if cap and cat in ("shelter", "resilience"):
        out.append(f"місткість {cap}")
    if cat == "water":
        dw = t.get("drinking_water")
        if dw == "yes":
            out.append("питна")
        elif dw in (None, "") and t.get("man_made") == "water_well":
            out.append("чи питна, невідомо: кип'ятіть")
        elif dw in (None, "") and t.get("natural") == "spring":
            out.append("чи питна, невідомо: кип'ятіть")
    if t.get("wheelchair") == "yes":
        out.append("доступно на візку")
    if t.get("generator") == "yes" or t.get("power_supply") == "yes":
        out.append("є генератор")
    op = t.get("operator")
    if op and cat in ("medical", "shelter", "resilience"):
        out.append(op)
    return "; ".join(out)


def address(t):
    street = t.get("addr:street") or t.get("addr:place") or ""
    num = t.get("addr:housenumber") or ""
    s = f"{street}, {num}" if street and num else street or num
    city = t.get("addr:city") or ""
    return f"{s}, {city}" if s and city else s or city


def centroid(geom):
    """Центр точки або середина рамки полігона (для будівлі досить)."""
    if geom["type"] == "Point":
        return geom["coordinates"]
    xs, ys = [], []

    def walk(c):
        if isinstance(c[0], (int, float)):
            xs.append(c[0])
            ys.append(c[1])
        else:
            for x in c:
                walk(x)

    walk(geom["coordinates"])
    if not xs:
        return None
    return [(min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2]


def osm_key(fid):
    """Ідентифікатор вихідного об'єкта: a-ідентифікатори osmium export
    (області) - це 2*way або 2*relation+1."""
    kind, num = fid[0], int(fid[1:])
    if kind == "a":
        return ("w", num // 2) if num % 2 == 0 else ("r", num // 2)
    return (kind, num)


def build(lines):
    seen = set()
    items = []
    for line in lines:
        line = line.strip().lstrip("\x1e")
        if not line:
            continue
        f = json.loads(line)
        t = f.get("properties") or {}
        c = classify(t)
        if not c or not f.get("geometry"):
            continue
        key = osm_key(f["id"]) if f.get("id") else None
        if key is not None:
            if key in seen:
                continue
            seen.add(key)
        p = centroid(f["geometry"])
        if p is None:
            continue
        cat, kind = c
        name = t.get("name:uk") or t.get("name") or ""
        phone = t.get("phone") or t.get("contact:phone") or ""
        items.append([
            round(p[0], 6), round(p[1], 6), cat, name, kind, address(t),
            t.get("opening_hours", ""), phone, note(t, cat), "osm",
        ])
    # Стабільний порядок: однаковий вхід - однаковий файл (і SHA-256).
    items.sort(key=lambda x: (list(CATEGORIES).index(x[2]), x[1], x[0], x[3]))
    return items


OSM_SOURCE = {
    "title": "OpenStreetMap",
    "publisher": "учасники OpenStreetMap",
    "license": "ODbL-1.0",
    "url": "https://www.openstreetmap.org/copyright",
}

# Офіційні дані бувають лише для цих видів.
OFFICIAL_CATEGORIES = ("shelter", "resilience")
NEAR_M = 50.0


def _near_key(lon, lat):
    # Комірки ~0.001° (~70-110 м): сусідні комірки покривають радіус 50 м.
    return (int(lon * 1000), int(lat * 1000))


def _dist_m(a, b):
    dx = (a[0] - b[0]) * 111_320 * math.cos(math.radians((a[1] + b[1]) / 2))
    dy = (a[1] - b[1]) * 110_540
    return math.hypot(dx, dy)


def merge_official(items, official, bbox):
    """Додає офіційні точки з рамки bbox [захід, південь, схід, північ];
    точки OSM того самого виду ближче за 50 м до офіційної прибирає.
    Повертає (items, використані джерела)."""
    w, s, e, n = bbox
    known = {x.get("id"): x for x in official.get("sources", [])}
    picked, used = [], {}
    for x in official.get("items", []):
        lon, lat, cat = x[0], x[1], x[2]
        if cat not in OFFICIAL_CATEGORIES or not (w <= lon <= e and s <= lat <= n):
            continue
        src = x[9] if len(x) > 9 else ""
        if src not in known:
            continue
        row = (list(x[:9]) + [""] * 9)[:9] + [src]
        picked.append(row)
        info = known[src]
        used[src] = {k: info.get(k, "") for k in ("title", "publisher", "license", "url")}
    grid = {}
    for x in picked:
        grid.setdefault((x[2],) + _near_key(x[0], x[1]), []).append(x)

    def covered(x):
        kx, ky = _near_key(x[0], x[1])
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for o in grid.get((x[2], kx + dx, ky + dy), ()):
                    if _dist_m(x, o) <= NEAR_M:
                        return True
        return False

    kept = [x for x in items if x[2] not in OFFICIAL_CATEGORIES or not covered(x)]
    out = kept + picked
    out.sort(key=lambda x: (list(CATEGORIES).index(x[2]), x[1], x[0], x[3], x[9]))
    return out, used


def opt(argv, name):
    if name in argv:
        i = argv.index(name)
        if i + 1 < len(argv):
            return argv[i + 1]
    return None


def main(argv):
    if len(argv) == 3 and argv[1] == "--filters":
        with open(argv[2], "w", encoding="utf-8") as fh:
            fh.write("\n".join(FILTERS) + "\n")
        return 0
    if len(argv) < 3:
        print(__doc__, file=sys.stderr)
        return 2
    with open(argv[1], encoding="utf-8") as fh:
        items = build(fh)
    sources = {"osm": OSM_SOURCE}
    official, bbox = opt(argv, "--official"), opt(argv, "--bbox")
    if official and bbox and os.path.exists(official):
        with open(official, encoding="utf-8") as fh:
            doc = json.load(fh)
        items, used = merge_official(items, doc, [float(v) for v in bbox.split(",")])
        sources.update(used)
    doc = {
        "v": 1,
        "source": "© учасники OpenStreetMap, ODbL-1.0"
        + "".join(f"; {x['publisher'] or x['title']}, {x['license']}" for k, x in sources.items() if k != "osm"),
        "sources": sources,
        "categories": CATEGORIES,
        "items": items,
    }
    with open(argv[2], "w", encoding="utf-8") as fh:
        json.dump(doc, fh, ensure_ascii=False, separators=(",", ":"))
    counts = {}
    for x in items:
        counts[x[2]] = counts.get(x[2], 0) + 1
    off = sum(1 for x in items if x[9] != "osm")
    line = f"{argv[2]}: " + ", ".join(f"{CATEGORIES[k]} {counts.get(k, 0)}" for k in CATEGORIES)
    line += f" (з них з офіційних наборів: {off})"
    print(line)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as fh:
            fh.write(f"- {line}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
