"""Перевірка нормалізації tools/maps/official_pois.py без мережі:
python3 -m unittest tools/maps/test_official_pois.py"""
import json
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import official_pois as op  # noqa: E402

HERE = os.path.dirname(__file__)

STANDARD_HEADER = ("uid,type,CATUTTC,addressPostName,addressThoroughfare,addressLocatorDesignator,"
                   "lat,lon,balanceHolderName,responsiblePersonName")


def src(**kw):
    s = {"id": "t", "title": "t", "publisher": "p", "kind": "file", "url": "u",
         "license": "CC-BY-4.0", "category": "shelter", "default_kind": "Укриття",
         "columns": "standard"}
    s.update(kw)
    with open(os.path.join(HERE, "official", "sources.json"), encoding="utf-8") as fh:
        cfg = json.load(fh)
    cfg["sources"] = [s]
    return op.prepare(cfg)["sources"][0]


def items_from_csv(text, encoding="utf-8", **kw):
    recs = op.parse_file(text.encode(encoding))
    return op.normalize_records(recs, src(**kw))


class Coords(unittest.TestCase):
    def test_swap_fix(self):
        self.assertEqual(op.fix_coords(30.52, 50.45), (30.52, 50.45))  # переставлені
        self.assertEqual(op.fix_coords(50.45, 30.52), (30.52, 50.45))  # правильні
        self.assertIsNone(op.fix_coords(35.48, 25.41))  # не виправити: відкидаємо
        self.assertIsNone(op.fix_coords(0.0, 0.0))
        self.assertIsNone(op.fix_coords(None, 30.5))
        self.assertEqual(op.fix_coords(50.1234567, 30.7654321), (30.765432, 50.123457))

    def test_swap_in_row(self):
        its = items_from_csv(STANDARD_HEADER + "\n1,сховище,UA1,Київ,вул. Хрещатик,1,30.52,50.45,,\n")
        self.assertEqual(its[0][:2], [30.52, 50.45])

    def test_decimal_comma(self):
        self.assertEqual(op.to_float("50,4501"), 50.4501)
        self.assertEqual(op.to_float(" 30.52 "), 30.52)
        self.assertIsNone(op.to_float("null"))
        self.assertEqual(op.split_pair("50,45, 30,52"), (50.45, 30.52))
        self.assertEqual(op.split_pair("50.45 30.52"), (50.45, 30.52))
        text = ("uid;type;addressThoroughfare;addressLocatorDesignator;lat;lon\n"
                '1;ПРУ;вул. Шевченка;5;"49,8397";"24,0297"\n')
        its = items_from_csv(text)
        self.assertEqual(its[0][:2], [24.0297, 49.8397])
        self.assertEqual(its[0][4], "Протирадіаційне укриття")

    def test_cp1251_csv(self):
        text = ("uid;type;addressPostName;addressThoroughfare;addressLocatorDesignator;lat;lon\n"
                "7;найпростіше укриття;Стрий;вул. Шевченка;12;49.26;23.85\n")
        its = items_from_csv(text, encoding="cp1251")
        self.assertEqual(len(its), 1)
        self.assertEqual(its[0][4], "Найпростіше укриття")
        self.assertEqual(its[0][5], "вул. Шевченка, 12, Стрий")

    def test_template_row_skipped(self):
        text = (STANDARD_HEADER + "\n"
                "Обліковий номер,Тип споруди,Код,Населений пункт,Вулиця,Номер,"
                "Географічна широта місця розміщення споруди,Географічна довгота,Назва,ПІБ\n"
                "2,сховище,UA1,Львів,вул. Зелена,3,49.83,24.03,,\n"
                "3,сховище,UA1,Львів,вул. Зелена,4,null,null,,\n")
        its = items_from_csv(text)
        self.assertEqual(len(its), 1)
        self.assertEqual(its[0][5], "вул. Зелена, 3, Львів")

    def test_personal_data_dropped(self):
        text = (STANDARD_HEADER + "\n"
                "1,сховище,UA1,Дніпро,вул. Універсальна,10,48.5,35.05,"
                "Іваненко Петро Іванович,Олександр Шевченко\n"
                "2,сховище,UA1,Дніпро,вул. Універсальна,12,48.51,35.05,"
                "ФОП Петренко І.І.,Марія Коваль\n"
                '3,сховище,UA1,Дніпро,вул. Універсальна,14,48.52,35.05,'
                '"ПАТ ""Дніпровагонрембуд""",Марія Коваль\n')
        its = items_from_csv(text)
        blob = json.dumps(its, ensure_ascii=False)
        for bad in ("Іваненко", "Петренко", "Шевченко", "Коваль", "Марія"):
            self.assertNotIn(bad, blob)
        self.assertEqual(its[0][8], "")
        self.assertEqual(its[2][8], 'ПАТ "Дніпровагонрембуд"')
        self.assertTrue(all(it[7] == "" for it in its))

    def test_phone_stripped(self):
        self.assertEqual(op.strip_phones("Корпус 2, тел. 063-619-36-01"), "Корпус 2, тел.")
        self.assertEqual(op.org_name("КП ШЕУ, 044 123 45 67"), "КП ШЕУ")


class Kinds(unittest.TestCase):
    def test_kinds(self):
        k = op.normalize_kind
        self.assertEqual(k("Протиадіаційне укриття"), "Протирадіаційне укриття")
        self.assertEqual(k("протирадійаційне"), "Протирадіаційне укриття")
        self.assertEqual(k("ПРУ"), "Протирадіаційне укриття")
        self.assertEqual(k("НУ"), "Найпростіше укриття")
        self.assertEqual(k("Найпростіші укриття "), "Найпростіше укриття")
        self.assertEqual(k("Споруди подвійного призначення"), "Споруда подвійного призначення")
        self.assertEqual(k("Вхід в станцію метро"), "Станція метро")
        self.assertEqual(k("Опорний пункт обігріву"), "Пункт обігріву")
        self.assertEqual(k(""), "Укриття")
        self.assertEqual(k("щось інше"), "Укриття")

    def test_hours(self):
        self.assertEqual(op.hours_and_notes("Цілодобово"), ("цілодобово", ""))
        self.assertEqual(op.hours_and_notes("Пн-Пт 09:00-17:30 (при необхідності цілодобово)"),
                         ("Пн-Пт 09:00-17:30 (при необхідності цілодобово)", ""))
        self.assertEqual(op.hours_and_notes("Укриття доступне лише для учасників освітнього процесу"),
                         ("", "лише для учасників освітнього процесу"))


class Files(unittest.TestCase):
    def test_json_shapes(self):
        rows = [{"lat": "50.4", "lon": "30.5"}]
        self.assertEqual(op.read_json(json.dumps(rows).encode()), rows)
        self.assertEqual(op.read_json(json.dumps({"shelters": rows}).encode()), rows)
        self.assertEqual(op.read_json(b'{"lat": "50.4", "lon": "30.5"},\n{"lat": "1", "lon": "2"}')[0],
                         rows[0])
        gj = {"type": "FeatureCollection", "features": [
            {"type": "Feature", "properties": {"a": 1},
             "geometry": {"type": "Point", "coordinates": [30.5, 50.4]}}]}
        self.assertEqual(op.read_json(json.dumps(gj).encode())[0]["__geom_lat"], 50.4)

    def test_html_and_xls_skipped(self):
        with self.assertRaises(op.SkipFile):
            op.parse_file(b"<!DOCTYPE html><html><body>404</body></html>")
        with self.assertRaises(op.SkipFile):
            op.parse_file(b"\xd0\xcf\x11\xe0" + b"\0" * 100)

    def test_dedupe_and_sort(self):
        a = [30.5, 50.4, "shelter", "", "Сховище", "вул. А, 1", "", "", "", "s1"]
        b = [30.5, 50.4, "shelter", "", "Сховище", "вул.  а 1", "", "", "", "s2"]
        c = [30.6, 50.3, "resilience", "", "Пункт незламності", "", "", "", "", "s1"]
        d = [30.6, 50.3, "shelter", "", "Сховище", "вул. Б, 2", "", "", "", "s1"]
        out = op.sort_items(op.dedupe([c, a, b, d]))
        self.assertEqual(out, [d, a, c])


class Addresses(unittest.TestCase):
    """Укриття без координат: прив'язка за адресою з OSM (geocode_osm.py)."""

    def tearDown(self):
        op.GEO, op.UNLOCATED = None, None

    def test_address_keys(self):
        self.assertEqual(op.address_keys("Луцьк", "вул. Т.Шевченка", "12-А"),
                         ["луцьк|вул т шевченка|12а", "луцьк|вул шевченка|12а"])
        self.assertEqual(op.address_keys("Луцьк", "просп. Волі", "9"), ["луцьк|просп волі|9"])
        self.assertEqual(op.address_keys("місто Тернопіль", "майдан Перемоги", "1"),
                         ["тернопіль|майдан перемоги|1"])
        self.assertEqual(op.address_keys("Луцьк", "вулиця", ""), [])

    def test_lutsk_street_type_column_and_free_address(self):
        cols = src()["_columns"]
        # Луцьк: addressThoroughfare містить лише «вулиця», назва - у streetName.
        row = op.Row({"addressPostName": "Луцьк", "addressThoroughfare": "вулиця",
                      "streetName": "Рівненська", "addressLocatorDesignator": "76"})
        self.assertEqual(op.address_parts(row, cols), ("Луцьк", "вулиця Рівненська", "76"))
        # Полтава: одна клітинка «м. Полтава, вул. Р.Кириченко, 72».
        row = op.Row({"Адреса розташування": "м. Полтава, вул. Р.Кириченко, 72"})
        self.assertEqual(op.address_parts(row, cols), ("м. Полтава", "вул. Р.Кириченко", "72"))

    def test_geocoded_row_gets_note(self):
        text = ("uid,type,addressPostName,addressThoroughfare,addressLocatorDesignator,lat,lon\n"
                "1,Сховище,Луцьк,вул. Рівненська,76а,,\n"
                "2,Сховище,Луцьк,вул. Невідома,1,,\n")
        self.assertEqual(items_from_csv(text), [])
        op.UNLOCATED = []
        op.GEO = {"луцьк|вул рівненська|76а": [25.3, 50.75]}
        its = items_from_csv(text)
        self.assertEqual(len(its), 1)
        self.assertEqual(its[0][:2], [25.3, 50.75])
        self.assertIn(op.GEO_NOTE, its[0][8])
        self.assertEqual(op.UNLOCATED, [["луцьк|вул невідома|1"]])

    def test_placeholder_points(self):
        def it(cat, addr, lon=30.0):
            return [lon, 46.0, cat, "", "", addr, "", "", "", "a"]

        streets = ["вул. Миру, 1, Луцьк", "вул. Нова, 2, Луцьк", "вул. Стара, 3, Луцьк"]
        three = [it("shelter", s) for s in streets]
        # Три вулиці в одній точці ще можуть бути сусідніми будинками.
        self.assertEqual(op.fix_placeholders(three), (three, 0, 0))
        # Чотири під'їзди одного будинку не заглушка.
        one = [it("shelter", f"вул. Миру, 1, корп. біля {i}-го під'їзду, Луцьк") for i in range(5)]
        self.assertEqual(op.fix_placeholders(one), (one, 0, 0))
        old = op.GEO
        try:
            op.GEO = {"луцьк|вул миру|1": [30.5, 46.5]}
            out, found, dropped = op.fix_placeholders(
                three + [it("resilience", "вул. Садова, Луцьк"), it("shelter", "вул. Інша, 9, Луцьк", 31.0)])
        finally:
            op.GEO = old
        self.assertEqual((found, dropped), (1, 2))
        self.assertEqual([x[:2] for x in out], [[30.5, 46.5], [30.0, 46.0], [31.0, 46.0]])
        self.assertIn(op.GEO_NOTE, out[0][8])
        self.assertIn(op.CENTER_NOTE, out[1][8])
        self.assertEqual(out[2][8], "")

    def test_osm_resolve_is_strict(self):
        import geocode_osm as g
        places = {"луцьк": ("city", (25.33, 50.75))}
        objs = [
            ("вулиця Рівненська", "76а", "", (25.31, 50.76)),
            # Дві різні вулиці «...Стрільців»: коротка назва неоднозначна.
            ("вулиця Січових Стрільців", "5", "луцьк", (25.34, 50.74)),
            ("вулиця Українських Стрільців", "5", "луцьк", (25.35, 50.74)),
            # Та сама адреса за 40 км - інше місто, не беремо.
            ("вулиця Рівненська", "9", "", (25.9, 50.75)),
            # Проспект і вулиця Волі - різні вулиці.
            ("проспект Волі", "6", "луцьк", (25.33, 50.746)),
            ("вулиця Волі", "6", "луцьк", (25.30, 50.70)),
        ]
        unloc = [["луцьк|вул рівненська|76а"], ["луцьк|вул стрільців|5"],
                 ["луцьк|вул січових стрільців|5", "луцьк|вул стрільців|5"],
                 ["луцьк|вул рівненська|9"], ["луцьк|просп волі|6"], ["луцьк|волі|6"]]
        out = g.resolve(unloc, objs, places)
        self.assertEqual(out, {"луцьк|вул рівненська|76а": [25.31, 50.76],
                               "луцьк|вул січових стрільців|5": [25.34, 50.74],
                               "луцьк|просп волі|6": [25.33, 50.746]})
        # Без addr:city будинок належить найближчому населеному пункту: тут селу.
        grid = g.Grid([("луцьк", "city", (25.33, 50.75)), ("підгайці", "village", (25.27, 50.76))])
        self.assertIsNone(g.assign("", (25.265, 50.755), places, grid))
        self.assertEqual(g.assign("", (25.32, 50.75), places, grid), "луцьк")
        # Два міста з однією назвою далеко одне від одного - назву відкидаємо.
        pl, bad = g.places_from([("миколаївка", "town", (30.0, 48.0)),
                                 ("миколаївка", "town", (35.0, 48.0))], {"миколаївка"})
        self.assertEqual((pl, bad), ({}, {"миколаївка"}))
        # Джерело обласне: рахуємо лише місто цієї області.
        pl, bad = g.places_from([("миколаїв", "city", (31.99, 46.97)),
                                 ("миколаїв", "town", (23.98, 49.52))],
                                {"миколаїв", "миколаїв (миколаївська)"})
        self.assertEqual((set(pl), bad), ({"миколаїв (миколаївська)"}, {"миколаїв"}))
        out = g.resolve([["миколаїв (миколаївська)|вул морехідна|2а"]], [
            ("вулиця Морехідна", "2а", "", (31.96, 46.965)),
            ("вулиця Морехідна", "2а", "миколаїв", (23.98, 49.52))], pl)
        self.assertEqual(out, {"миколаїв (миколаївська)|вул морехідна|2а": [31.96, 46.965]})

    def test_canon_street(self):
        """Різне написання однієї вулиці збігається, різні вулиці - ні."""
        c = op.canon_street
        for a, b in [("вул. 28 бригади", "вулиця 28-ї бригади"),
                     ("вул. 7-а Пересипська", "7-ма Пересипська вулиця"),
                     ("вул. Старопорто-Франківська", "Старопортофранківська вулиця"),
                     ("вул Овідіопольська дорога", "Овідіопольська дорога"),
                     ("Ольгіївський увіз", "Ольгіївський узвіз"),
                     ("площа Соборна", "Соборна площа")]:
            self.assertEqual(c(a), c(b))
        for a, b in [("1-а Садова", "2-а Садова"), ("вул. Мала Садова", "вул. Садова"),
                     ("вул. 10 Квітня", "площа 10 Квітня"), ("вул. 8 Березня", "вул. Березня")]:
            self.assertNotEqual(c(a), c(b))

    def test_house_forms_and_blocks(self):
        for raw, want in {"59-в/1": "59в/1", "61/а": "61а", "29,к.1": "29к1", "12-а,к.1": "12ак1",
                          "39/1к2": "39/1к2", "61/1": "61/1"}.items():
            self.assertEqual(op.norm_house(raw), want, raw)
        self.assertEqual(op.split_address("вул. Миру, 61/а")[2], "61/а")
        # Корпус - окремий будинок: без нього адреси немає.
        s = src(blocks=True, city="Одеса", columns={"address": ["a"]},
                street_names={"Шелухина": "Шелухіна"})
        op.GEO = {"одеса|вул франка|40к1": [30.7, 46.4], "одеса|вул франка|40": [30.8, 46.5],
                  "одеса|вул шелухіна|47а": [30.71, 46.41]}
        self.assertEqual(op.normalize({"a": "вул. Франка, 40, корп. 1"}, s)[:2], [30.7, 46.4])
        self.assertIsNone(op.normalize({"a": "вул. Франка, 40, корп. 2"}, s))
        it = op.normalize({"a": "вул. Шелухина, 47-а"}, s)
        self.assertEqual((it[:2], it[5]), ([30.71, 46.41], "вул. Шелухина, 47-а"))

    def test_osm_city_boundary_and_old_names(self):
        import geocode_osm as g
        city = "одеса (одеська)"
        places = {city: ("city", (30.73, 46.48))}
        # Село ближче, ніж центр міста, але будинок у межах міста.
        grid = g.Grid([("одеса", "city", (30.73, 46.48)), ("крижанівка", "village", (30.80, 46.56))])
        square = [(30.6, 46.3), (30.6, 46.6), (30.85, 46.6), (30.85, 46.3), (30.6, 46.3)]
        border = {city: g.Boundary([square[2:], square[:3]])}
        streets = {city: g.Streets([
            ("вулиця Георгія Липського", {"вулиця Толбухіна"}), ("вулиця Георгія Липського", set()),
            # Об'єднана з двох вулиць: номери могли змінитися.
            ("вулиця Нова", {"вулиця Перша"}), ("вулиця Нова", {"вулиця Друга"}),
            # Стару назву тепер носить інша вулиця.
            ("вулиця Південна", {"вулиця Північна"}), ("вулиця Північна", set()),
            ("Садова вулиця", set()), ("1-ша Садова вулиця", set()), ("2-й Морський провулок", set()),
            ("вулиця Михайла Єфремова", set()),
        ])}
        pt = (30.80, 46.55)
        objs = [("вулиця Толбухіна", "1", "", pt), ("вулиця Перша", "1", "", pt),
                ("вулиця Північна", "1", "", pt), ("Садова вулиця", "1", "", pt),
                ("1-ша Садова вулиця", "1", "", (30.7, 46.4)), ("2-й Морський провулок", "1", "", pt),
                ("вулиця Михайла Єфремова", "1", "", pt),
                ("вулиця Георгія Липського", "9", "", (30.80, 46.65)),  # поза межею
                ("вулиця Георгія Липського", "3", "", (30.71, 46.41), True),
                ("вулиця Георгія Липського", "3", "", (30.72, 46.42), False),  # точка крамниці
                ("вулиця Георгія Липського", "5", "", (30.71, 46.41)),
                ("вулиця Георгія Липського", "5", "", (30.712, 46.41))]  # за 150 м
        def find(street, house):
            keys = op.address_keys("Одеса", street, house, "Одеська")
            out = g.resolve([keys], objs, places, grid, border, streets)
            return next((out[k] for k in keys if k in out), None)
        self.assertEqual(find("вул. Георгія Липського", "1"), list(pt))
        self.assertEqual(find("вул. Толбухіна", "1"), list(pt))
        self.assertEqual(find("вул. Північна", "1"), list(pt))
        self.assertEqual(find("вул. Садова", "1"), list(pt))
        self.assertEqual(find("вул. 1-а Садова", "1"), [30.7, 46.4])
        self.assertEqual(find("вул. Георгія Липського", "3"), [30.71, 46.41])
        for street, house in [("вул. Нова", "1"), ("вул. Південна", "1"), ("пров. 3-й Морський", "1"),
                              ("вул. Сергія Єфремова", "1"), ("вул. Георгія Липського", "9"),
                              ("вул. Георгія Липського", "5"), ("вул. Георгія Липського", "1а")]:
            self.assertIsNone(find(street, house), (street, house))


class NewSources(unittest.TestCase):
    """Обласні мапи, сторінки й PDF: що додали заради міст без наборів."""

    def tearDown(self):
        op.GEO = None
        op.UNLOCATED = None

    def test_split_address(self):
        for text, want in {
            "Дніпропетровська область м. Дніпро вул. Прапорна, буд. 23":
                ("м. Дніпро", "вул. Прапорна", "23", ""),
            "м. Миколаїв, вул. Чайковського,30": ("м. Миколаїв", "вул. Чайковського", "30", ""),
            "м. Кам'янське Проспект Свободи 12а": ("м. Кам'янське", "Проспект Свободи", "12а", ""),
            "с. Покутниці": ("с. Покутниці", "", "", ""),
        }.items():
            self.assertEqual(op.split_address(text), want, text)

    def test_houses(self):
        for raw, want in {"12-а": "12а", "12, А": "12а", "буд. 8": "8", "34Б під'їзд 2": "34б",
                          "7, корп. 3": "7", "23/16": "23/16", "б/н": ""}.items():
            self.assertEqual(op.norm_house(raw), want, raw)

    def test_keys_village_parentheses_and_area(self):
        self.assertEqual(op.address_keys("с. Калинівка", "вул. Миру", "1"), [])
        keys = op.address_keys("Шостка", "вул. Берегова (Некрасова)", "20А", "Сумська")
        self.assertIn("шостка (сумська)|вул берегова|20а", keys)
        self.assertIn("шостка (сумська)|вул некрасова|20а", keys)
        self.assertEqual(op.swap_name("Петлюри Симона"), "Симона Петлюри")
        self.assertEqual(op.swap_name("вул. Миру"), "")

    def test_org_name_keeps_only_institution(self):
        self.assertEqual(op.org_name("КОЗИНСЬКА СЕЛИЩНА РАДА (ЄДРПОУ: 04054613); номер телефону: "
                                     "+38 (044) 000-00-00; електронна пошта: a@b.ua"),
                         "КОЗИНСЬКА СЕЛИЩНА РАДА")
        self.assertEqual(op.org_name("ШЕВЧЕНКО ТАРАС ГРИГОРОВИЧ"), "")

    def test_html_table(self):
        page = """<html><table><tr><td>меню</td></tr></table><table>
            <tr><th>type</th><th>address</th><th>capacity</th></tr>
            <tr><td>ПРУ</td><td>вул.&nbsp;Миру, 1</td><td>50</td></tr></table>"""
        self.assertEqual(op.parse_file(page.encode()),
                         [{"type": "ПРУ", "address": "вул. Миру, 1", "capacity": "50"}])

    def test_pdf_rows(self):
        head = ["№ з/п", "Тип споруди (СХ, НУ)", "Адреса розташування"]
        rows = op.pdf_table_rows([[head, ["1", "2", "3"], ["1.", "НУ", "вул. Миру, 1"]],
                                  [["", "", "корпус 2"], ["2.", "СХ", "вул. Миру, 3"]]])
        self.assertEqual([(r["Тип"], r["Адреса"]) for r in rows],
                         [("НУ", "вул. Миру, 1 корпус 2"), ("СХ", "вул. Миру, 3")])
        rows = op.pdf_list_rows("Протирадіаційні укриття\n1.\nвул. Миру, 1\n2.\nвул. Рідна,\n68\n")
        self.assertEqual(rows[0], {"Тип": "Протирадіаційні укриття", "Адреса": "вул. Миру, 1"})

    def test_drop_area_and_bad_points(self):
        s = src(area="Черкаська", columns={"address": ["a"], "lat": ["lat"], "lon": ["lon"]},
                drop={"стан": "непридатн"}, bad_points=[[49.4, 32.1, "Черкаси"]])
        row = {"a": "вул. Миру, 1, Черкаси", "lat": "49.44", "lon": "32.06", "стан": "придатна"}
        self.assertIsNotNone(op.normalize(row, s))
        self.assertIsNone(op.normalize({**row, "стан": "Непридатна"}, s))
        self.assertIsNone(op.normalize({**row, "lat": "50.45", "lon": "30.52"}, s))  # Київ
        self.assertIsNone(op.normalize({**row, "lat": "49.4", "lon": "32.1"}, s))
        other = {**row, "a": "вул. Миру, 1, Сміла", "lat": "49.4", "lon": "32.1"}
        self.assertIsNotNone(op.normalize(other, s))  # та сама точка, але свого міста

    def test_renamed_town(self):
        s = src(area="Дніпропетровська", columns={"address": ["a"]},
                renamed={"Першотравенськ": "Шахтарське"})
        op.GEO = {"шахтарське (дніпропетровська)|вул шкільна|39": [36.4, 48.35]}
        it = op.normalize({"a": "м. Першотравенськ, вул. Шкільна, 39"}, s)
        self.assertEqual(it[:2], [36.4, 48.35])

    def test_known_shelters(self):
        old = [32.06, 49.44, "shelter", "", "Сховище", "вул. Миру, 1, Черкаси", "", "", "", "a"]
        known = op.Known([old])
        same = [32.0601, 49.4401, *old[2:4], "Укриття", "вулиця Миру, 1", "", "", "", "b"]
        self.assertTrue(known.has(same))                                       # та сама адреса
        self.assertTrue(known.has([32.06, 49.4401, *old[2:5], "інша", "", "", "", "b"]))
        self.assertFalse(known.has([*same[:5], "вулиця Миру, 3", "", "", "", "b"]))

    def test_keep_lost(self):
        def item(n, sid):
            return [30 + n / 100, 50.0, "shelter", "", "Укриття", f"вул. Миру, {n}", "", "", "", sid]
        old = {"sources": [{"id": i} for i in "abcd"],
               "items": [item(n, "a") for n in range(10)] + [item(n, "b") for n in range(20, 30)]
               + [item(40, "c"), item(41, "d")]}
        items = [item(n, "a") for n in range(9)] + [item(n, "b") for n in range(20, 25)] + [item(40, "x")]
        out, sources, kept = op.keep_lost(items, [{"id": i} for i in "abx"], old, {"d"})
        self.assertEqual(kept, [("b", 10, 5)])  # a втратило рівно 10 %, c є в x, d замінено
        self.assertEqual(sum(i[9] == "b" for i in out), 10)
        self.assertEqual([s["id"] for s in sources], ["a", "b", "x"])

    def test_replace_source(self):
        def item(n, sid):
            return [30 + n / 100, 50.0, "shelter", "", "Укриття", f"вул. Миру, {n}", "", "", "", sid]
        old = {"sources": [{"id": "a"}, {"id": "b"}], "items": [item(1, "a"), item(2, "b")]}
        sources, items = op.replace_source(old, "b", [{"id": "b"}], [item(3, "b")])
        self.assertEqual([s["id"] for s in sources], ["a", "b"])
        self.assertEqual(items, [item(1, "a"), item(3, "b")])

    def test_odesa_table(self):
        """Таблиця Одеси лежить у репозиторії й читається без мережі."""
        with open(os.path.join(op.OFFICIAL_DIR, "sources.json"), encoding="utf-8") as fh:
            cfg = json.load(fh)
        cfg["sources"] = [s for s in cfg["sources"] if s["id"] == "odesa"]
        op.GEO = {"одеса (одеська)|вул ланжеронівська|26": [30.745, 46.486]}
        _, items, _, _ = op.build(cfg, None, lambda *_: None)
        self.assertEqual(len(items), 1)
        self.assertEqual(items[0][4:6], ["Сховище", "вул. Ланжеронівська, 26, Одеса"])


if __name__ == "__main__":
    unittest.main()
