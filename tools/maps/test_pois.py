"""Перевірка правил tools/maps/pois.py: python3 -m unittest tools/maps/test_pois.py"""
import json
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import pois  # noqa: E402


def feat(fid, tags, geom=None):
    return json.dumps({
        "type": "Feature", "id": fid, "properties": tags,
        "geometry": geom or {"type": "Point", "coordinates": [30.5, 50.4]},
    })


class Rules(unittest.TestCase):
    def test_classify(self):
        c = pois.classify
        self.assertEqual(c({"amenity": "shelter", "shelter_type": "bomb_shelter"})[0], "shelter")
        self.assertEqual(c({"military": "bunker", "bunker_type": "bomb_shelter"})[0], "shelter")
        self.assertEqual(c({"railway": "station", "station": "subway"}), ("shelter", "Станція метро"))
        self.assertEqual(c({"name": "Пункт Незламності", "amenity": "school"})[0], "resilience")
        self.assertIsNone(c({"name": "вулиця Незламна", "highway": "residential"}))
        self.assertIsNone(c({"amenity": "shelter", "shelter_type": "public_transport"}))
        self.assertEqual(c({"amenity": "hospital"})[0], "medical")
        self.assertEqual(c({"healthcare": "pharmacy"})[0], "pharmacy")
        self.assertIsNone(c({"man_made": "water_well", "drinking_water": "no"}))
        self.assertEqual(c({"amenity": "fuel"})[0], "fuel")

    def test_build_dedupes_way_area_and_centers(self):
        square = {"type": "MultiPolygon", "coordinates": [[[[30, 50], [31, 50], [31, 51], [30, 50]]]]}
        items = pois.build([
            feat("a20", {"amenity": "hospital", "name": "Лікарня"}, square),
            feat("w10", {"amenity": "hospital", "name": "Лікарня"}, square),
            feat("n1", {"amenity": "pharmacy", "opening_hours": "24/7"}),
            feat("n2", {"amenity": "shelter", "shelter_type": "bomb_shelter", "capacity": "50",
                        "addr:street": "вулиця Хрещатик", "addr:housenumber": "1"}),
            feat("n3", {"shop": "bakery"}),
        ])
        self.assertEqual([x[2] for x in items], ["shelter", "medical", "pharmacy"])
        self.assertEqual(items[0][5], "вулиця Хрещатик, 1")
        self.assertEqual(items[0][8], "місткість 50")
        self.assertEqual(items[1][:2], [30.5, 50.5])
        self.assertEqual(items[2][6], "24/7")

    def test_osm_key(self):
        self.assertEqual(pois.osm_key("a20"), ("w", 10))
        self.assertEqual(pois.osm_key("a21"), ("r", 10))
        self.assertEqual(pois.osm_key("n5"), ("n", 5))


if __name__ == "__main__":
    unittest.main()
