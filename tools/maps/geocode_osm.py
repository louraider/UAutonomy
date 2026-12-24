#!/usr/bin/env python3
"""Координати для укриттів, про які громади публікують лише адресу.

    python3 tools/maps/official_pois.py tools/maps/official/sources.json out.json \
        --cache DIR --unlocated unlocated.json
    python3 tools/maps/geocode_osm.py ukraine-latest.osm.pbf unlocated.json \
        tools/maps/official/geocoded.json
    python3 tools/maps/official_pois.py tools/maps/official/sources.json \
        tools/maps/official/pois-official.json --cache DIR \
        --geocode tools/maps/official/geocoded.json

Потрібен pyosmium (pip install osmium) і витяг OSM України
(https://download.geofabrik.de/europe/ukraine-latest.osm.pbf).

Беремо лише точний збіг: та сама вулиця (з типом, якщо джерело його вказує)
й номер будинку в межах того самого міста чи селища (place=city/town). Села
не беремо: однакових назв сіл в Україні багато, і укриття могло б опинитися
в іншій області. Будинок належить місту, якщо в нього addr:city з назвою
міста, а без addr:city - якщо найближчий до нього населений пункт (з
поправкою на розмір: місто «важить» більше за село) саме це місто. Так
вулиця Волі в селі під Луцьком не стане проспектом Волі в Луцьку.
Ключ відкидаємо, якщо:
- місто з такою назвою не одне (два place=city/town далі ніж 30 км); якщо
  джерело обласне, рахуємо лише міста цієї області;
- назва вулиці без типу чи без імені («шевченка») у місті відповідає кільком
  вулицям;
- будинки з такою адресою лежать далі ніж 300 м один від одного.

Вихід: {"v": 1, "osm": "<дата витягу>", "addresses": {ключ: [lon, lat]}}.
Якщо файл уже є, старі адреси в ньому лишаються.
Ключ має вигляд «місто|вулиця|будинок», як його будує official_pois.address_keys.
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from official_pois import (  # noqa: E402
    in_area, norm_house, norm_settlement, norm_street, street_type, street_variants)

# Скільки від центру міста ще вважаємо «тим самим містом».
RADIUS_KM = {"city": 15.0, "town": 6.0}
# «Вага» населеного пункту, коли шукаємо найближчий до будинку.
PLACE_WEIGHT = {"city": 4.0, "town": 2.0, "village": 1.0, "hamlet": 0.6}
SAME_PLACE_KM = 30.0
CLUSTER_M = 300.0


def km(a, b):
    """Відстань між (lon, lat) у кілометрах."""
    (lo1, la1), (lo2, la2) = a, b
    x = math.radians(lo2 - lo1) * math.cos(math.radians((la1 + la2) / 2))
    y = math.radians(la2 - la1)
    return 6371.0 * math.hypot(x, y)


def wanted_sets(unlocated):
    settlements, streets = set(), set()
    for keys in unlocated:
        for k in keys:
            s, st, _ = k.split("|")
            settlements.add(s)
            streets.add(st)
    return settlements, streets


def osm_street_keys(street):
    """(повна назва з типом, ключі вулиці: з типом і без)."""
    t = street_type(street)
    full = f"{t} {norm_street(street)}".strip()
    vs = street_variants(street)
    keys = [f"{t} {v}" for v in vs] if t else []
    return full, list(dict.fromkeys(keys + vs))


class Grid:
    """Населені пункти в сітці 0.1°, щоб швидко шукати найближчий."""

    def __init__(self, all_places):
        self.cells = {}
        for name, kind, pt in all_places:
            self.cells.setdefault(self.cell(pt), []).append((name, kind, pt))

    @staticmethod
    def cell(pt):
        return int(pt[0] * 10), int(pt[1] * 10)

    def nearest(self, pt):
        cx, cy = self.cell(pt)
        best = None
        for dx in range(-2, 3):
            for dy in range(-2, 3):
                for name, kind, c in self.cells.get((cx + dx, cy + dy), ()):
                    score = km(c, pt) / PLACE_WEIGHT[kind]
                    if best is None or score < best[0]:
                        best = (score, name, c)
        return best


def split_area(settlement):
    """«миколаїв (миколаївська)» -> («миколаїв», «Миколаївська»)."""
    name, _, area = settlement.partition(" (")
    return name, area.rstrip(")").capitalize()


def places_from(found, settlements):
    """{назва: (тип, (lon, lat))}; назви з кількома далекими містами - геть.

    Назві з областю підходить лише місто в цій області.
    """
    out, bad = {}, set()
    wanted = {}
    for s in settlements:
        wanted.setdefault(split_area(s)[0], []).append(s)
    pairs = [(s, kind, pt) for name, kind, pt in found for s in wanted.get(name, ())
             if not split_area(s)[1] or in_area(*pt, split_area(s)[1])]
    for name, kind, pt in pairs:
        if name in out and km(out[name][1], pt) > SAME_PLACE_KM:
            bad.add(name)
        if name not in out or kind == "city":
            out[name] = (kind, pt)
    for n in bad:
        out.pop(n, None)
    return out, bad


def assign(addr_city, pt, places, grid=None, near=None):
    """До якого міста належить адреса: addr:city або найближчий населений пункт.

    places - міста без області або лише одної області, тож назви в них єдині.
    """
    if addr_city:
        if addr_city not in places:
            return None
        kind, c = places[addr_city]
        return addr_city if km(c, pt) <= RADIUS_KM[kind] * 2 else None
    if grid is not None:
        near = near or grid.nearest(pt)
        if not near or near[1] not in places or places[near[1]][1] != near[2]:
            return None
        name = near[1]
        kind, c = places[name]
        return name if km(c, pt) <= RADIUS_KM[kind] else None
    best = None
    for name, (kind, c) in places.items():
        d = km(c, pt)
        if d <= RADIUS_KM[kind] and (best is None or d < best[0]):
            best = (d, name)
    return best[1] if best else None


def resolve(unlocated, objects, places, grid=None):
    """objects: [(вулиця з OSM як є, будинок, addr:city, (lon, lat))]."""
    hits, streets_of, by_area = {}, {}, {}
    for s, place in places.items():
        name, area = split_area(s)
        by_area.setdefault(area, {})[name] = place
    for street, house, city, pt in objects:
        found = []
        near = None if city or grid is None else grid.nearest(pt)
        for area, group in by_area.items():
            name = assign(city, pt, group, grid, near)
            if name:
                found.append(f"{name} ({area.lower()})" if area else name)
        if not found:
            continue
        full, variants = osm_street_keys(street)
        for s in found:
            for v in variants:
                key = f"{s}|{v}|{house}"
                hits.setdefault(key, []).append(pt)
                streets_of.setdefault(f"{s}|{v}", set()).add(full)
    out = {}
    for keys in unlocated:
        for k in keys:
            if k in out or k not in hits:
                continue
            s, v, _ = k.split("|")
            if len(streets_of.get(f"{s}|{v}", ())) != 1:
                continue  # «шевченка» - кілька різних вулиць у місті
            pts = hits[k]
            c = (sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts))
            if any(km(c, p) * 1000 > CLUSTER_M for p in pts):
                continue
            out[k] = [round(c[0], 6), round(c[1], 6)]
    return out


def scan(pbf, settlements, streets):
    import osmium

    found, all_places, objects = [], [], []
    names = {split_area(s)[0] for s in settlements}
    fp = osmium.FileProcessor(pbf).with_locations().with_filter(
        osmium.filter.KeyFilter("place", "addr:housenumber"))
    for o in fp:
        t = o.tags
        place = t.get("place")
        if o.is_node() and place in PLACE_WEIGHT:
            pt = (o.location.lon, o.location.lat)
            name = norm_settlement(t.get("name:uk") or t.get("name", ""))
            all_places.append((name, place, pt))
            if place in RADIUS_KM:
                for nk in ("name", "name:uk"):
                    n = norm_settlement(t.get(nk, ""))
                    if n in names:
                        found.append((n, place, pt))
                        break
        house = norm_house(t.get("addr:housenumber", ""))
        street = t.get("addr:street", "")
        if not (house and street):
            continue
        if not any(v in streets for v in osm_street_keys(street)[1]):
            continue
        if o.is_node():
            pt = (o.location.lon, o.location.lat)
        elif o.is_way():
            locs = [(n.lon, n.lat) for n in o.nodes if n.location.valid()]
            if not locs:
                continue
            pt = (sum(x for x, _ in locs) / len(locs), sum(y for _, y in locs) / len(locs))
        else:
            continue
        city = norm_settlement(t.get("addr:city", ""))
        objects.append((street, house, city, pt))
    return found, all_places, objects


def main(argv):
    if len(argv) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    pbf, src, dst = argv[1:]
    with open(src, encoding="utf-8") as fh:
        unlocated = json.load(fh)
    settlements, streets = wanted_sets(unlocated)
    found, all_places, objects = scan(pbf, settlements, streets)
    places, bad = places_from(found, settlements)
    out = resolve(unlocated, objects, places, Grid(all_places))
    located = sum(1 for keys in unlocated if any(k in out for k in keys))
    if os.path.exists(dst):  # раніше знайдені адреси лишаємо, нові точки мають перевагу
        with open(dst, encoding="utf-8") as fh:
            out = {**json.load(fh)["addresses"], **out}
    import osmium
    stamp = osmium.io.Reader(pbf, osmium.osm.osm_entity_bits.NOTHING)
    osm_date = (stamp.header().get("osmosis_replication_timestamp") or "")[:10]
    stamp.close()
    with open(dst, "w", encoding="utf-8", newline="\n") as fh:
        json.dump({"v": 1, "osm": osm_date, "addresses": dict(sorted(out.items()))},
                  fh, ensure_ascii=False, separators=(",", ":"))
        fh.write("\n")
    print(f"адрес: {len(unlocated)}, знайдено в OSM: {located}; "
          f"міст: {len(places)}, неоднозначних назв: {len(bad)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
