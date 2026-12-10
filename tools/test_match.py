import os
import sqlite3
import subprocess
import sys
import tempfile
import unittest

import match
from match import Food, judge, wants, words

HERE = os.path.dirname(os.path.abspath(__file__))

TEA = Food(173227, "Beverages, tea, black, brewed, prepared with tap water", 250)
MILK = Food(171265, "Milk, whole, 3.25% milkfat, with added vitamin D", 30)
DRY_MILK = Food(171280, "Milk, dry, whole, with added vitamin D", 30)
SUGAR = Food(169655, "Sugars, granulated", 8)
TEA_WITH_MILK = wants("tea black brewed 150-350; milk -dry -powder 10-60")


class Words(unittest.TestCase):
    def test_whole_words_ignoring_case(self):
        self.assertTrue({"cola"} <= words("Beverages, The COCA-COLA company"))

    def test_no_part_of_a_word(self):
        self.assertNotIn("milk", words("Buttermilk, fluid"))
        self.assertNotIn("milk", words("Milkshake, vanilla"))
        self.assertIn("milk", words(MILK.name))

    def test_no_stemming(self):
        self.assertNotIn("banana", words("Bananas, raw"))
        self.assertIsNotNone(judge(wants("banana 90-150"), [Food(173944, "Bananas, raw", 118)]))


class Judge(unittest.TestCase):
    def test_right_answer(self):
        self.assertIsNone(judge(TEA_WITH_MILK, [MILK, TEA]))

    def test_must_word_missing(self):
        self.assertIn("nothing came back for", judge(TEA_WITH_MILK, [TEA._replace(name="Beverages, tea, green, brewed"), MILK]))

    def test_must_not_word(self):
        self.assertIn("nothing came back for", judge(TEA_WITH_MILK, [TEA, DRY_MILK]))

    def test_grams_below(self):
        self.assertIn("is 5 g", judge(TEA_WITH_MILK, [TEA, MILK._replace(grams=5)]))

    def test_grams_above(self):
        self.assertIn("is 250 g", judge(TEA_WITH_MILK, [TEA, MILK._replace(grams=250)]))

    def test_grams_at_both_ends(self):
        self.assertIsNone(judge(TEA_WITH_MILK, [TEA._replace(grams=150), MILK._replace(grams=60)]))

    def test_exact_grams(self):
        self.assertIsNone(judge(wants("#173227 300"), [TEA._replace(grams=300)]))
        self.assertIn("is 300.5 g", judge(wants("#173227 300"), [TEA._replace(grams=300.5)]))

    def test_exact_food(self):
        self.assertIn("nothing came back for", judge(wants("#173227 250"), [TEA._replace(id=174155)]))

    def test_extra_food(self):
        self.assertIn("extra food: Sugars, granulated", judge(TEA_WITH_MILK, [TEA, MILK, SUGAR]))

    def test_missing_food(self):
        self.assertIn("nothing came back for milk", judge(TEA_WITH_MILK, [TEA]))

    def test_optional_food_absent(self):
        self.assertIsNone(judge(wants("tea black brewed 150-350; sugars ? 4-15"), [TEA]))

    def test_optional_food_present(self):
        self.assertIsNone(judge(wants("tea black brewed 150-350; sugars ? 4-15"), [TEA, SUGAR]))
        self.assertIn("is 40 g", judge(wants("tea black brewed 150-350; sugars ? 4-15"), [TEA, SUGAR._replace(grams=40)]))

    def test_expects_nothing(self):
        self.assertIsNone(judge(wants(""), []))
        self.assertIn("extra food", judge(wants(""), [TEA]))

    def test_reader_reason_is_the_miss(self):
        self.assertEqual(judge(TEA_WITH_MILK, "this reader takes no waiting meal"), "this reader takes no waiting meal")

    def test_a_food_with_no_grams_is_refused(self):
        with self.assertRaises(ValueError):
            wants("tea black brewed")


class Command(unittest.TestCase):
    def setUp(self):
        folder = tempfile.mkdtemp()
        self.db = os.path.join(folder, "oat.sqlite")
        db = sqlite3.connect(self.db)
        db.execute("create table food (id integer primary key, name text not null)")
        db.executemany("insert into food values (?, ?)", [(TEA.id, TEA.name), (MILK.id, MILK.name), (SUGAR.id, SUGAR.name)])
        db.commit()
        db.close()
        self.rows = os.path.join(folder, "match.tsv")
        with open(self.rows, "w", encoding="utf-8") as f:
            f.write("sentence\ttaught\twaiting\texpect\twhy\n"
                    "tea with milk\tmilk = 171265; my tea = 173227 250 + 171265 30\t\ttea black brewed 150-350; milk -dry 10-60\t\n"
                    "no sugar\t\t173227 250; 169655 8\t#173227 250\t\n")

    def run_check(self, *args, answers=""):
        return subprocess.run([sys.executable, os.path.join(HERE, "match.py"), self.rows, self.db, *args],
                              input=answers, capture_output=True, text=True)

    def test_all_right_passes(self):
        result = self.run_check(answers="173227:250.0\t171265:30.0\n173227:250.0\n")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("got: Beverages, tea, black, brewed, prepared with tap water 250 g; Milk, whole, 3.25% milkfat, with added vitamin D 30 g", result.stdout)
        self.assertTrue(result.stdout.endswith("2 of 2\n"))

    def test_a_miss_fails_and_says_why(self):
        result = self.run_check(answers="171265:250.0\n!this reader takes no waiting meal\n")
        self.assertEqual(result.returncode, 1)
        self.assertIn("miss: nothing came back for tea black brewed 150-350", result.stdout)
        self.assertIn("miss: this reader takes no waiting meal", result.stdout)
        self.assertTrue(result.stdout.endswith("0 of 2\n"))

    def test_a_row_with_no_answer_is_a_miss(self):
        result = self.run_check(answers="173227:250.0\t171265:30.0\n")
        self.assertEqual(result.returncode, 1)
        self.assertIn("miss: the reader gave no answer", result.stdout)

    def test_foods_counts_matching_database_foods(self):
        result = self.run_check("--foods")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("1  tea black brewed 150-350", result.stdout)
        self.assertIn("1  milk -dry 10-60", result.stdout)
        self.assertIn("waiting 169655: Sugars, granulated", result.stdout)
        self.assertEqual(result.stdout.count("taught 171265: Milk, whole"), 2)
        self.assertIn("taught 173227: Beverages, tea", result.stdout)

    def test_foods_refuses_an_id_not_in_the_database(self):
        with open(self.rows, "a", encoding="utf-8") as f:
            f.write("a pear\t\t999 10\t#999 10\t\n")
        result = self.run_check("--foods")
        self.assertEqual(result.returncode, 1)
        self.assertIn("999 is not in the database", result.stdout)


if __name__ == "__main__":
    unittest.main()
