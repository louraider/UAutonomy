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


if __name__ == "__main__":
    unittest.main()
