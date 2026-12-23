import unittest

import notes

OLD = "# Зміни\n\n## 20 грудня\n\n- Перше.\n"
NEW = "# Зміни\n\n## 23 грудня\n\n- Друге, довге\n  на два рядки.\n\n## 20 грудня\n\n- Перше.\n- Дописане пізніше.\n"


class Notes(unittest.TestCase):
    def test_only_new_items(self):
        self.assertEqual(notes.new_items(NEW, OLD), ["Друге, довге на два рядки.", "Дописане пізніше."])

    def test_first_release_takes_latest_section(self):
        self.assertEqual(notes.new_items(NEW, None), ["Друге, довге на два рядки."])

    def test_nothing_new(self):
        self.assertEqual(notes.new_items(OLD, OLD), [])


if __name__ == "__main__":
    unittest.main()
