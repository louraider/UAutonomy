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
- будинки з такою адресою лежать далі ніж 100 м один від одного.

Якщо громада складається з одного міста (Одеса), її межа в OSM точніша за
відстань: беремо все всередині й нічого зовні. Для такого міста читаємо ще й
самі вулиці (highway): їхні колишні назви (old_name) і те, які назви схожі.
Вулицю з addr:street за старою назвою прив'язуємо до нової, див. Streets.

Вихід: {"v": 1, "osm": "<дата витягу>", "addresses": {ключ: [lon, lat]}}.
Якщо файл уже є, старі адреси в ньому лишаються.
Ключ має вигляд «місто|вулиця|будинок», як його будує official_pois.address_keys.
"""
import json
import math
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from official_pois import (  # noqa: E402
    _TYPE_CANON, canon_street, in_area, norm_house, norm_settlement, street_type, street_variants)

# Скільки від центру міста ще вважаємо «тим самим містом».
RADIUS_KM = {"city": 15.0, "town": 6.0}
# «Вага» населеного пункту, коли шукаємо найближчий до будинку.
PLACE_WEIGHT = {"city": 4.0, "town": 2.0, "village": 1.0, "hamlet": 0.6}
SAME_PLACE_KM = 30.0
CLUSTER_M = 100.0
TYPES = set(_TYPE_CANON.values())
# Назви, що змінилися до 2022 року («old_name:-2012»), давно ніхто не вживає.
OLD_NAME = re.compile(r"(old_name|alt_name|name)(:uk)?(:[-\d]*202[2-9][-\d]*)?")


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
    """(канонічна назва з типом, ключі вулиці: з типом і без)."""
    t = street_type(street)
    full = canon_street(street)
    vs = street_variants(street)
    keys = [f"{t} {v}" for v in vs] if t else []
    return full, list(dict.fromkeys(keys + vs + [full]))


class Boundary:
    """Межа міста з відрізків, порядок і напрям яких не важливі."""

    BAND = 0.005  # смуги широти, щоб не перебирати всю межу

    def __init__(self, lines):
        self.bands = {}
        xs = [x for line in lines for x, _ in line]
        ys = [y for line in lines for _, y in line]
        self.box = (min(xs), min(ys), max(xs), max(ys))
        for line in lines:
            for a, b in zip(line, line[1:]):
                lo, hi = sorted((a[1], b[1]))
                for i in range(int(lo / self.BAND), int(hi / self.BAND) + 1):
                    self.bands.setdefault(i, []).append((a, b))

    def contains(self, pt):
        x, y = pt
        if not (self.box[0] <= x <= self.box[2] and self.box[1] <= y <= self.box[3]):
            return False
        inside = False
        for (x1, y1), (x2, y2) in self.bands.get(int(y / self.BAND), ()):
            if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
                inside = not inside
        return inside


class Streets:
    """Вулиці одного міста з тегів самих вулиць (highway): чинні й колишні назви.

    ways: [(назва, {колишні чи інші назви})], по одному запису на відрізок.
    Колишня назва веде до чинної, лише якщо її не носить інша вулиця, вона
    належить одній вулиці й записана на всіх її відрізках, де є старі назви:
    інакше вулицю об'єднали з кількох, і номери могли змінитися.
    """

    def __init__(self, ways):
        self.names = {}
        olds = {}
        for name, old in ways:
            full = canon_street(name)
            self.names.setdefault(full, name)
            old = {canon_street(o) for o in old} - {full, ""}
            if old:
                olds.setdefault(full, []).append(old)
        owners = {}
        for full, sets in olds.items():
            for o in set().union(*sets):
                owners.setdefault(o, {})[full] = all(o in x for x in sets)
        self.current = {o: next(iter(w)) for o, w in owners.items()
                        if o not in self.names and len(w) == 1 and all(w.values())}
        self.former = {}
        for o, full in self.current.items():
            self.former.setdefault(full, []).append(o)

    def resolve(self, street):
        """(чинна назва канонічно, усі ключі вулиці)."""
        full, keys = osm_street_keys(street)
        if full in self.current:
            full = self.current[full]
            keys = keys + osm_street_keys(self.names[full])[1]
        return full, list(dict.fromkeys(keys + self.former.get(full, [])))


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


def words_of(street):
    return set(canon_street(street).split()) - TYPES


def same_street(wanted, full):
    """Чи може wanted бути вулицею full: «вул. Єфремова» - так, а «вул. Сергія
    Єфремова» й «вулиця Михайла Єфремова» - різні. Номер («3-й Водопровідний»)
    теж має збігатися."""
    a, b = words_of(wanted), words_of(full)
    if {w for w in a if w.isdigit()} != {w for w in b if w.isdigit()}:
        return False
    extra_a, extra_b = a - b, b - a
    return not extra_a or not extra_b or all(
        any(x[0] == y[0] and 1 in (len(x), len(y)) for y in extra_b) for x in extra_a)


def full_names(keys):
    """Назви вулиці з ключів без тих, що є скороченням іншої."""
    names = [k.split("|")[1] for k in keys]
    return [n for n in names if not any(words_of(n) < words_of(m) for m in names)]


def resolve(unlocated, objects, places, grid=None, boundaries=None, streets=None):
    """objects: [(вулиця з OSM як є, будинок, addr:city, (lon, lat)[, чи це будівля])].

    Коли адресу мають і будівля, і точки (крамниця, під'їзд), беремо будівлю.
    boundaries: {місто: Boundary} - де межа відома, вирішує вона, а не відстань.
    streets: {місто: Streets}.
    """
    hits, streets_of, by_area = {}, {}, {}
    boundaries, streets = boundaries or {}, streets or {}
    for s, known in streets.items():
        for name in known.names.values():
            full, variants = osm_street_keys(name)
            for v in variants:
                streets_of.setdefault(f"{s}|{v}", set()).add(full)
    for s, place in places.items():
        name, area = split_area(s)
        by_area.setdefault(area, {})[name] = place
    for street, house, city, pt, *solid in objects:
        found = []
        near = None if city or grid is None else grid.nearest(pt)
        for area, group in by_area.items():
            name = assign(city, pt, group, grid, near)
            if name:
                found.append(f"{name} ({area.lower()})" if area else name)
        found = [s for s in found if s not in boundaries]
        for s, line in boundaries.items():
            if city in ("", split_area(s)[0]) and line.contains(pt):
                found = [s]
                break
        if not found:
            continue
        for s in found:
            full, variants = streets[s].resolve(street) if s in streets else osm_street_keys(street)
            for v in variants:
                key = f"{s}|{v}|{house}"
                hits.setdefault(key, []).append((full, pt, solid != [False]))
                streets_of.setdefault(f"{s}|{v}", set()).add(full)
    out = {}
    for keys in unlocated:
        for k in keys:
            if k in out or k not in hits:
                continue
            s, v, _ = k.split("|")
            full = streets_of.get(f"{s}|{v}", ())
            found = hits[k]
            if s in streets and canon_street(v) in streets[s].names:
                # Точна назва: «Садова», хоч у місті є й «1-а Садова».
                full = {canon_street(v)}
                found = [x for x in found if x[0] in full]
            if len(full) != 1 or not found:
                continue  # «шевченка» - кілька різних вулиць у місті
            old = streets[s].former.get(next(iter(full)), ()) if s in streets else ()
            if not any(same_street(n, f) for n in full_names(keys) for f in (*full, *old)):
                continue
            pts = [p for _, p, solid in found if solid] or [p for _, p, _ in found]
            if any(km(a, b) * 1000 > CLUSTER_M for a in pts for b in pts):
                continue
            # Не середина між будинками, а той з них, що ближче до неї.
            mid = centre(pts)
            c = min(pts, key=lambda p: (km(mid, p), p))
            out[k] = [round(c[0], 6), round(c[1], 6)]
    return out


def centre(locs):
    return sum(x for x, _ in locs) / len(locs), sum(y for _, y in locs) / len(locs)


def scan_borders(pbf):
    """Межі громад {вузол центру: [лінії]}."""
    import osmium

    borders = {}
    for o in osmium.FileProcessor(pbf, osmium.osm.RELATION).with_filter(
            osmium.filter.TagFilter(("place", "municipality"))):
        if o.tags.get("boundary") == "administrative":
            for m in o.members:
                if m.type == "n" and m.role == "admin_centre":
                    borders[m.ref] = [x.ref for x in o.members if x.type == "w"]
    return borders


def scan_multipolygons(pbf, streets):
    """Будинки з двором: адреса у відношення, а не в лінії."""
    import osmium

    houses = []
    for o in osmium.FileProcessor(pbf, osmium.osm.RELATION).with_filter(
            osmium.filter.KeyFilter("addr:housenumber")):
        t = o.tags
        house, street = norm_house(t.get("addr:housenumber", "")), t.get("addr:street", "")
        if house and street and any(v in streets for v in osm_street_keys(street)[1]):
            houses.append((street, house, norm_settlement(t.get("addr:city", "")),
                           [m.ref for m in o.members if m.type == "w" and m.role != "inner"]))
    lines = scan_ways(pbf, {w for *_, ways in houses for w in ways})
    out = []
    for street, house, city, ways in houses:
        locs = [p for w in ways for p in lines.get(w, ())]
        if locs:
            out.append((street, house, city, centre(locs), True))
    return out


def scan_ways(pbf, ids):
    """{id: [(lon, lat)]} для вказаних ліній."""
    import osmium

    if not ids:
        return {}
    fp = osmium.FileProcessor(pbf, osmium.osm.NODE | osmium.osm.WAY).with_locations().with_filter(
        osmium.filter.EntityFilter(osmium.osm.WAY)).with_filter(osmium.filter.IdFilter(ids))
    return {o.id: [(n.lon, n.lat) for n in o.nodes if n.location.valid()] for o in fp}


def scan_streets(pbf, boundaries):
    """{місто: Streets} за лініями highway у відомих межах міст."""
    import osmium

    ways = {s: [] for s in boundaries}
    if not ways:
        return {}
    fp = osmium.FileProcessor(pbf, osmium.osm.NODE | osmium.osm.WAY).with_locations().with_filter(
        osmium.filter.EntityFilter(osmium.osm.WAY)).with_filter(
        osmium.filter.KeyFilter("highway")).with_filter(osmium.filter.KeyFilter("name"))
    for o in fp:
        locs = [(n.lon, n.lat) for n in o.nodes if n.location.valid()]
        for s, line in boundaries.items():
            if locs and line.contains(centre(locs)):
                old = {x.strip() for t in o.tags if OLD_NAME.fullmatch(t.k) for x in t.v.split(";")}
                ways[s].append((o.tags["name"], old))
    return {s: Streets(w) for s, w in ways.items()}


def boundaries_from(places, all_places, nodes, borders, lines):
    """Межі громад, у яких лише одне поселення: уся їхня площа - це місто."""
    out = {}
    for s, (_, pt) in places.items():
        ways = [lines[w] for w in borders.get(nodes.get(pt), ()) if w in lines]
        if not ways or len(ways) != len(borders[nodes[pt]]):
            continue
        b = Boundary(ways)
        if sum(b.contains(p) for _, _, p in all_places) == 1 and b.contains(pt):
            out[s] = b
    return out


def scan_places(pbf, settlements):
    import osmium

    found, all_places, nodes = [], [], {}
    names = {split_area(s)[0] for s in settlements}
    for o in osmium.FileProcessor(pbf, osmium.osm.NODE).with_filter(osmium.filter.KeyFilter("place")):
        t = o.tags
        place = t.get("place")
        if place in PLACE_WEIGHT:
            pt = (o.location.lon, o.location.lat)
            name = norm_settlement(t.get("name:uk") or t.get("name", ""))
            all_places.append((name, place, pt))
            if place in RADIUS_KM:
                for nk in ("name", "name:uk"):
                    n = norm_settlement(t.get(nk, ""))
                    if n in names:
                        found.append((n, place, pt))
                        nodes[pt] = o.id
                        break
    return found, all_places, nodes


def scan_addresses(pbf, streets):
    import osmium

    objects = []
    fp = osmium.FileProcessor(pbf, osmium.osm.NODE | osmium.osm.WAY).with_locations().with_filter(
        osmium.filter.KeyFilter("addr:housenumber"))
    for o in fp:
        t = o.tags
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
            pt = centre(locs)
        else:
            continue
        city = norm_settlement(t.get("addr:city", ""))
        objects.append((street, house, city, pt, o.is_way()))
    return objects


def main(argv):
    if len(argv) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    pbf, src, dst = argv[1:]
    with open(src, encoding="utf-8") as fh:
        unlocated = json.load(fh)
    settlements, streets = wanted_sets(unlocated)
    found, all_places, nodes = scan_places(pbf, settlements)
    places, bad = places_from(found, settlements)
    borders = scan_borders(pbf)
    borders = {nodes[pt]: borders[nodes[pt]] for _, pt in places.values() if nodes[pt] in borders}
    boundaries = boundaries_from(places, all_places, nodes, borders,
                                 scan_ways(pbf, {w for ways in borders.values() for w in ways}))
    known = scan_streets(pbf, boundaries)
    for x in known.values():  # будинок може мати в адресі іншу назву вулиці
        streets |= {k for name in [*x.current, *x.names] if set(x.resolve(name)[1]) & streets
                    for k in x.resolve(name)[1]}
    objects = scan_addresses(pbf, streets) + scan_multipolygons(pbf, streets)
    out = resolve(unlocated, objects, places, Grid(all_places), boundaries, known)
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
