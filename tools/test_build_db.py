import os
import sqlite3
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))

PROTEIN_IN_HEALTH = "green\tHKQuantityTypeIdentifierDietaryProtein\tg\n"
NUTRIENTS = "key\tusda_nutrient_id\tname\tunit\tgroup\tkind\ttarget\tcolour\thealth_type\thealth_unit\nprotein\t1003\tProtein\tg\tMain\treach\t50\t" + PROTEIN_IN_HEALTH + "sodium\t1093\tSodium\tmg\tLimits\tlimit\t2300\t\n"
IRON = "iron\t1089\tIron\tmg\tMinerals\treach\t18\t\n"
GROUPS = "name\tper_row\tin_ring\nMain\t1\t1\nLimits\t1\t1\nMinerals\t2\t0\n"
FOODS = "id\tname\tprotein\tsodium\n1\tEgg, whole\t12.5\t\n2\tOats\t\t5\n"
SETTINGS = ("key\tvalue\nmost_grams_of_one_food_in_a_meal\t5000\nfoods_returned_per_search\t12\nfood_amount_unit\tg\n"
            "grams_the_nutrient_values_are_for\t100\ngrams_the_values_of_earlier_meals_are_for\t100\n"
            "learned_items_sent_to_the_model\t50\nreader_model\tsome/model\nmost_requests_to_the_model_for_one_meal\t6\n"
            "seconds_to_wait_for_the_model\t30\nseconds_to_wait_for_one_meal\t45\nmost_tokens_the_model_may_answer_with\t2000\nmost_foods_in_one_answer\t40\n"
            "most_characters_in_one_meal\t2000\nmost_words_in_one_search\t8\nmost_characters_in_one_reply\t160\n"
            "most_characters_in_one_title\t40\nmost_times_its_default_a_target_may_be\t10\n")
READER = ("learned_items_sent_to_the_model", "reader_model", "most_requests_to_the_model_for_one_meal",
          "seconds_to_wait_for_the_model", "seconds_to_wait_for_one_meal", "most_tokens_the_model_may_answer_with", "most_foods_in_one_answer",
          "most_characters_in_one_meal", "most_characters_in_one_reply", "most_characters_in_one_title")
APP_SETTINGS = ("most_grams_of_one_food_in_a_meal", "foods_returned_per_search", "food_amount_unit",
                "grams_the_nutrient_values_are_for", "grams_the_values_of_earlier_meals_are_for", "most_words_in_one_search",
                "most_times_its_default_a_target_may_be")
PORTIONS = "food\tname\tgrams\n1\t1 egg\t50\n"
SHORT = "id\tshort_name\n1\tEgg\n2\tOats, dry\n"
ONLY_EGG = "id\tshort_name\n1\tEgg\n"


def build(files):
    """Write the given data files to a temporary folder and run the build; return (result, database path)."""
    folder = tempfile.mkdtemp()
    data = {"nutrients.tsv": NUTRIENTS, "groups.tsv": GROUPS, "foods.tsv": FOODS, "settings.tsv": SETTINGS, "portions.tsv": PORTIONS,
            "short_names.tsv": SHORT, **files}
    for name, text in data.items():
        with open(os.path.join(folder, name), "w", encoding="utf-8") as f:
            f.write(text)
    out = os.path.join(folder, "out.sqlite")
    result = subprocess.run([sys.executable, os.path.join(HERE, "build_db.py"), folder, out], capture_output=True, text=True)
    return result, out


def query(files, sql):
    result, out = build(files)
    assert result.returncode == 0, result.stderr
    db = sqlite3.connect(out)
    try:
        return db.execute(sql).fetchall()
    finally:
        db.close()


class BuildDb(unittest.TestCase):
    def test_changed_target_name_and_unit_reach_the_table(self):
        changed = NUTRIENTS.replace("Protein\tg\tMain\treach\t50", "Eiweiss\tmg\tMain\treach\t60").replace(PROTEIN_IN_HEALTH, PROTEIN_IN_HEALTH.replace("\tg\n", "\tmg\n"))
        self.assertEqual(query({"nutrients.tsv": changed}, "select name, unit, target from nutrient where key='protein'"), [("Eiweiss", "mg", 60.0)])

    def test_the_health_type_and_unit_reach_the_table_and_a_row_without_them_has_none(self):
        self.assertEqual(query({}, "select key, health_type, health_unit from nutrient order by position"),
                         [("protein", "HKQuantityTypeIdentifierDietaryProtein", "g"), ("sodium", "", "")])

    def test_a_health_type_without_its_unit_or_a_unit_health_does_not_know_names_file_and_line(self):
        for cells in ("green\tHKQuantityTypeIdentifierDietaryProtein\n", "green\tHKQuantityTypeIdentifierDietaryProtein\t\n", "green\t\tg\n",
                      "green\tHKQuantityTypeIdentifierDietaryProtein\tgrams\n"):
            with self.subTest(cells=cells):
                self.assert_names({"nutrients.tsv": NUTRIENTS.replace(PROTEIN_IN_HEALTH, cells)}, "nutrients.tsv line 2", "protein", "health_unit")

    def test_a_health_unit_of_another_size_than_the_unit_names_file_and_line(self):
        self.assert_names({"nutrients.tsv": NUTRIENTS.replace(PROTEIN_IN_HEALTH, PROTEIN_IN_HEALTH.replace("\tg\n", "\tmg\n"))},
                          "nutrients.tsv line 2", "protein", "same size", "health_unit must be 'g'")
        vitamin = "vitaminA\t1106\tVitamin A\tµg\tMain\treach\t900\t\tHKQuantityTypeIdentifierDietaryVitaminA\t"
        foods = {"foods.tsv": "id\tname\tprotein\tsodium\tvitaminA\n1\tEgg, whole\t12.5\t\t1\n", "short_names.tsv": ONLY_EGG}
        self.assert_names({"nutrients.tsv": NUTRIENTS + vitamin + "mg\n", **foods}, "nutrients.tsv line 4", "vitaminA", "health_unit must be 'mcg'")
        self.assertEqual(query({"nutrients.tsv": NUTRIENTS + vitamin + "mcg\n", **foods}, "select unit, health_unit from nutrient where key='vitaminA'"),
                         [("µg", "mcg")])

    def test_added_nutrient_appears_in_file_order(self):
        nutrients = NUTRIENTS + IRON
        foods = "id\tname\tprotein\tsodium\tiron\n1\tEgg, whole\t12.5\t\t1.2\n"
        files = {"nutrients.tsv": nutrients, "foods.tsv": foods, "short_names.tsv": ONLY_EGG}
        self.assertEqual(query(files, "select key from nutrient order by position"), [("protein",), ("sodium",), ("iron",)])
        self.assertEqual(query(files, "select amount from food_nutrient where nutrient='iron'"), [(1.2,)])

    def test_empty_cell_makes_no_row(self):
        self.assertEqual(query({}, "select food, nutrient from food_nutrient order by food"), [(1, "protein"), (2, "sodium")])

    def test_short_row_means_unknown(self):
        foods = "id\tname\tprotein\tsodium\n1\tEgg, whole\t12.5\n"
        self.assertEqual(query({"foods.tsv": foods, "short_names.tsv": ONLY_EGG}, "select nutrient from food_nutrient"), [("protein",)])

    def test_bad_kind_fails(self):
        result, _ = build({"nutrients.tsv": NUTRIENTS.replace("reach", "goal")})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("protein", result.stderr)
        self.assertIn("goal", result.stderr)

    def test_groups_reach_the_table_in_file_order_with_their_per_row(self):
        self.assertEqual(query({}, "select name, position, per_row, in_ring from nutrient_group order by position"),
                         [("Main", 0, 1, 1), ("Limits", 1, 1, 1), ("Minerals", 2, 2, 0)])
        self.assertEqual([c[1] for c in query({}, "select * from pragma_table_info('nutrient')")].count("per_row"), 0, "per_row is repeated on nutrient rows")

    def test_a_nutrient_in_a_group_that_does_not_exist_names_file_and_line(self):
        self.assert_names({"nutrients.tsv": NUTRIENTS + IRON.replace("Minerals", "Metals")}, "nutrients.tsv line 4", "iron", "Metals", "groups.tsv")

    def test_a_bad_group_names_file_and_line(self):
        self.assert_names({"groups.tsv": GROUPS + "Main\t1\t1\n"}, "groups.tsv line 5", "Main")
        self.assert_names({"groups.tsv": GROUPS.replace("\t1\t1", "\t1\t0")}, "groups.tsv", "in_ring 1")
        for in_ring in ("2", "yes", ""):
            with self.subTest(in_ring=in_ring):
                self.assert_names({"groups.tsv": GROUPS.replace("Minerals\t2\t0", f"Minerals\t2\t{in_ring}")}, "groups.tsv line 4", "Minerals")
        for per_row in ("0", "x", "1.5", ""):
            with self.subTest(per_row=per_row):
                self.assert_names({"groups.tsv": GROUPS.replace("Minerals\t2", f"Minerals\t{per_row}")}, "groups.tsv line 4", "Minerals")
        self.assert_names({"groups.tsv": GROUPS.replace("\tper_row", "")}, "groups.tsv line 1", "per_row")

    def test_settings_become_a_table(self):
        self.assertEqual(query({}, "select key, value from setting order by key"),
                         [("food_amount_unit", "g"), ("foods_returned_per_search", "12"), ("grams_the_nutrient_values_are_for", "100"),
                          ("grams_the_values_of_earlier_meals_are_for", "100"), ("learned_items_sent_to_the_model", "50"),
                          ("most_characters_in_one_meal", "2000"), ("most_characters_in_one_reply", "160"), ("most_characters_in_one_title", "40"), ("most_foods_in_one_answer", "40"), ("most_grams_of_one_food_in_a_meal", "5000"), ("most_requests_to_the_model_for_one_meal", "6"),
                          ("most_times_its_default_a_target_may_be", "10"),
                          ("most_tokens_the_model_may_answer_with", "2000"), ("most_words_in_one_search", "8"), ("reader_model", "some/model"),
                          ("seconds_to_wait_for_one_meal", "45"), ("seconds_to_wait_for_the_model", "30")])
        self.assertEqual(query({}, "select name, type, [notnull], pk from pragma_table_info('setting') order by cid"), [("key", "TEXT", 0, 1), ("value", "TEXT", 1, 0)])

    def test_a_missing_setting_fails(self):
        for key in APP_SETTINGS + READER:
            with self.subTest(key=key):
                settings = "".join(line + "\n" for line in SETTINGS.splitlines() if not line.startswith(key + "\t"))
                result, _ = build({"settings.tsv": settings})
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("settings.tsv", result.stderr)
                self.assertIn(key, result.stderr)
                # Says truly who reads it: the app, or the hosted reader.
                self.assertIn("the hosted reader reads it" if key in READER else "the app reads it", result.stderr)

    def test_a_limit_that_is_not_a_positive_number_fails(self):
        for key, value in (("most_grams_of_one_food_in_a_meal", "0"), ("most_grams_of_one_food_in_a_meal", "-5"),
                           ("most_grams_of_one_food_in_a_meal", "lots"), ("foods_returned_per_search", "0"),
                           ("foods_returned_per_search", "2.5"), ("foods_returned_per_search", "many"),
                           ("learned_items_sent_to_the_model", "0"), ("learned_items_sent_to_the_model", "1.5"),
                           ("grams_the_nutrient_values_are_for", "0"), ("grams_the_nutrient_values_are_for", "hundred"),
                           ("grams_the_values_of_earlier_meals_are_for", "0"), ("grams_the_values_of_earlier_meals_are_for", "hundred"),
                           ("most_requests_to_the_model_for_one_meal", "0"), ("most_requests_to_the_model_for_one_meal", "2.5"),
                           ("seconds_to_wait_for_the_model", "0"), ("seconds_to_wait_for_the_model", "soon"),
                           ("seconds_to_wait_for_one_meal", "0"), ("seconds_to_wait_for_one_meal", "soon"),
                           ("most_tokens_the_model_may_answer_with", "0"), ("most_tokens_the_model_may_answer_with", "1.5"),
                           ("most_foods_in_one_answer", "0"), ("most_foods_in_one_answer", "2.5"),
                           ("most_words_in_one_search", "0"), ("most_words_in_one_search", "2.5"),
                           ("most_characters_in_one_meal", "0"), ("most_characters_in_one_meal", "2.5"),
                           ("most_times_its_default_a_target_may_be", "0"), ("most_times_its_default_a_target_may_be", "ten")):
            with self.subTest(key=key, value=value):
                settings = "".join(f"{key}\t{value}\n" if line.startswith(key + "\t") else line + "\n" for line in SETTINGS.splitlines())
                result, _ = build({"settings.tsv": settings})
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("settings.tsv", result.stderr)
                self.assertIn(key, result.stderr)

    def test_a_target_not_above_zero_fails(self):
        for target in ("0", "-1"):
            with self.subTest(target=target):
                result, _ = build({"nutrients.tsv": NUTRIENTS.replace("reach\t50", f"reach\t{target}")})
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("nutrients.tsv", result.stderr)
                self.assertIn("protein", result.stderr)

    def test_a_number_python_reads_but_swift_does_not_fails(self):
        # Python's int and float take spaces, underscores and "inf"; the app's readers do not, and "inf" would lift the limit.
        for odd in (" 12", "1_000", "inf", "1e3", "+5", "nan", "١٢"):  # the last is 12 in Arabic-Indic digits
            with self.subTest(setting=odd):
                settings = "".join(f"most_grams_of_one_food_in_a_meal\t{odd}\n" if line.startswith("most_grams") else line + "\n" for line in SETTINGS.splitlines())
                result, _ = build({"settings.tsv": settings})
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("most_grams_of_one_food_in_a_meal", result.stderr)
            with self.subTest(target=odd):
                result, _ = build({"nutrients.tsv": NUTRIENTS.replace("reach\t50", f"reach\t{odd}")})
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("protein", result.stderr)
            with self.subTest(per_row=odd):
                result, _ = build({"groups.tsv": GROUPS.replace("Main\t1", f"Main\t{odd}")})
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Main", result.stderr)
        # A decimal part is allowed where a decimal is: a target and the gram limit.
        self.assertEqual(query({"nutrients.tsv": NUTRIENTS.replace("reach\t50", "reach\t1.7")}, "select target from nutrient where key='protein'"), [(1.7,)])

    def test_duplicate_setting_fails(self):
        result, _ = build({"settings.tsv": SETTINGS + "foods_returned_per_search\t99\n"})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("foods_returned_per_search", result.stderr)

    def test_portion_is_in_the_table(self):
        self.assertEqual(query({}, "select food, name, grams from portion"), [(1, "1 egg", 50.0)])

    def test_search_finds_plural_for_singular(self):
        self.assertEqual(query({}, "select rowid from food_search where food_search match 'eggs'"), [(1,)])

    def test_rebuild_replaces_the_file(self):
        _, out = build({})
        again = subprocess.run([sys.executable, os.path.join(HERE, "build_db.py"), os.path.dirname(out), out], capture_output=True, text=True)
        self.assertEqual(again.returncode, 0, again.stderr)

    def test_the_earlier_meals_weight_does_not_follow_the_main_setting(self):
        settings = SETTINGS.replace("grams_the_nutrient_values_are_for\t100", "grams_the_nutrient_values_are_for\t50")
        self.assertEqual(query({"settings.tsv": settings}, "select key, value from setting where key like 'grams%' order by key"),
                         [("grams_the_nutrient_values_are_for", "50"), ("grams_the_values_of_earlier_meals_are_for", "100")])

    def assert_names(self, files, *words):
        result, _ = build(files)
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("Traceback", result.stderr)
        for word in words:
            self.assertIn(word, result.stderr)

    def test_a_bad_food_number_names_file_and_line(self):
        for foods in ("id\tname\tprotein\tsodium\n1\tEgg, whole\t12.5\t\n2\tOats\tlots\t5\n", "id\tname\tprotein\tsodium\n1\tEgg, whole\t12.5\t\n2\tOats\t-1\t5\n",
                      "id\tname\tprotein\tsodium\nabc\tEgg, whole\t12.5\t\n"):
            with self.subTest(foods=foods):
                self.assert_names({"foods.tsv": foods}, "foods.tsv line ")

    def test_a_bad_food_number_gives_its_line(self):
        self.assert_names({"foods.tsv": "id\tname\tprotein\tsodium\n1\tEgg, whole\t12.5\t\n2\tOats\tlots\t5\n"}, "foods.tsv line 3", "protein", "lots")

    def test_a_duplicate_food_id_names_file_and_line(self):
        self.assert_names({"foods.tsv": FOODS + "1\tEgg again\t1\t1\n"}, "foods.tsv line 4", "1")

    def test_a_missing_nutrient_column_names_file_and_line(self):
        self.assert_names({"foods.tsv": "id\tname\tprotein\n1\tEgg, whole\t12.5\n"}, "foods.tsv line 1", "sodium")

    def test_a_missing_header_column_in_any_file_names_file_line_and_column(self):
        for name, text, column in (("nutrients.tsv", NUTRIENTS.replace("\tcolour", ""), "colour"),
                                   ("settings.tsv", SETTINGS.replace("\tvalue", ""), "value"),
                                   ("portions.tsv", PORTIONS.replace("\tgrams", ""), "grams"),
                                   ("foods.tsv", FOODS.replace("name\t", "", 1), "name"),
                                   ("short_names.tsv", SHORT.replace("\tshort_name", ""), "short_name")):
            with self.subTest(file=name):
                self.assert_names({name: text}, f"{name} line 1", column)

    def test_a_row_cut_short_names_file_line_and_cell(self):
        self.assert_names({"settings.tsv": SETTINGS + "extra_key\n"}, "settings.tsv line 19", "value")
        self.assert_names({"foods.tsv": FOODS + "3\n"}, "foods.tsv line 4", "name")
        self.assert_names({"portions.tsv": PORTIONS + "1\t1 cup\n"}, "portions.tsv line 3", "grams")
        self.assert_names({"nutrients.tsv": NUTRIENTS + "iron\t1089\tIron\tmg\n"}, "nutrients.tsv line 4", "group")
        self.assert_names({"groups.tsv": GROUPS + "Other\n"}, "groups.tsv line 5", "per_row")

    def test_a_byte_that_is_not_utf8_or_is_nul_names_file_and_line(self):
        for what, raw in (("not UTF-8", b"id\tname\tprotein\tsodium\n1\tEgg\t1\t\n2\tOa\xffts\t1\t\n"), ("NUL", b"id\tname\tprotein\tsodium\n1\tEgg\t1\t\n2\tOa\x00ts\t1\t\n")):
            with self.subTest(what=what):
                folder = tempfile.mkdtemp()
                for name, text in {"nutrients.tsv": NUTRIENTS, "groups.tsv": GROUPS, "settings.tsv": SETTINGS, "portions.tsv": PORTIONS,
                                   "short_names.tsv": SHORT}.items():
                    with open(os.path.join(folder, name), "w", encoding="utf-8") as f:
                        f.write(text)
                with open(os.path.join(folder, "foods.tsv"), "wb") as f:
                    f.write(raw)
                result = subprocess.run([sys.executable, os.path.join(HERE, "build_db.py"), folder, os.path.join(folder, "o.sqlite")], capture_output=True, text=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("Traceback", result.stderr)
                self.assertIn("foods.tsv line 3", result.stderr)

    def test_an_empty_food_or_portion_name_names_file_and_line(self):
        self.assert_names({"foods.tsv": FOODS + "3\t\t1\t1\n"}, "foods.tsv line 4", "name")
        self.assert_names({"portions.tsv": PORTIONS + "1\t\t5\n"}, "portions.tsv line 3", "name")

    def test_a_duplicate_nutrient_key_names_file_and_line(self):
        self.assert_names({"nutrients.tsv": NUTRIENTS + "protein\t1003\tProtein\tg\tMain\treach\t50\tgreen\n"}, "nutrients.tsv line 4", "protein")

    def test_an_empty_unit_name_or_group_names_file_and_line(self):
        for field, bad in (("unit", NUTRIENTS.replace("Protein\tg\t", "Protein\t\t")), ("name", NUTRIENTS.replace("Protein\tg\t", "\tg\t")),
                           ("group", NUTRIENTS.replace("g\tMain\t", "g\t\t"))):
            with self.subTest(field=field):
                self.assert_names({"nutrients.tsv": bad}, "nutrients.tsv line 2", "protein", field)

    def test_a_bad_portion_names_file_and_line(self):
        for portions in (PORTIONS + "x\t1 cup\t200\n", PORTIONS + "1\t1 cup\tlots\n", PORTIONS + "1\t1 cup\t0\n"):
            with self.subTest(portions=portions):
                self.assert_names({"portions.tsv": portions}, "portions.tsv line 3")

    def test_a_failed_build_leaves_the_old_database_and_no_temporary_file(self):
        result, out = build({})
        self.assertEqual(result.returncode, 0, result.stderr)
        with open(out, "rb") as f:
            before = f.read()
        folder = os.path.dirname(out)
        with open(os.path.join(folder, "foods.tsv"), "w", encoding="utf-8") as f:
            f.write("id\tname\tprotein\tsodium\n1\tEgg\tlots\t\n")
        failed = subprocess.run([sys.executable, os.path.join(HERE, "build_db.py"), folder, out], capture_output=True, text=True)
        self.assertNotEqual(failed.returncode, 0)
        with open(out, "rb") as f:
            self.assertEqual(f.read(), before)
        self.assertEqual(sorted(os.listdir(folder)), ["foods.tsv", "groups.tsv", "nutrients.tsv", "out.sqlite", "portions.tsv", "settings.tsv", "short_names.tsv"])

    def test_a_failed_first_build_leaves_no_database(self):
        result, out = build({"foods.tsv": "id\tname\tprotein\tsodium\n1\tEgg\tlots\t\n"})
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(sorted(os.listdir(os.path.dirname(out))), ["foods.tsv", "groups.tsv", "nutrients.tsv", "portions.tsv", "settings.tsv", "short_names.tsv"])

    def test_each_food_has_its_short_name_beside_its_table_name(self):
        self.assertEqual(query({}, "select id, name, short_name from food order by id"), [(1, "Egg, whole", "Egg"), (2, "Oats", "Oats, dry")])
        # The search reads the table's names, not the short ones: the model looks foods up by the table's words.
        self.assertEqual(query({}, "select rowid from food_search where food_search match 'dry'"), [])

    def test_a_bad_short_name_names_file_and_line(self):
        long = "x" * 41
        for what, short, words in (("a food with none", ONLY_EGG, ("short_names.tsv", "food 2", "Oats")),
                                   ("an empty one", SHORT.replace("Oats, dry", ""), ("short_names.tsv line 3", "short_name")),
                                   ("only spaces", SHORT.replace("Oats, dry", "  "), ("short_names.tsv line 3", "food 2")),
                                   ("too long", SHORT.replace("Oats, dry", long), ("short_names.tsv line 3", long, "40")),
                                   ("not a food", SHORT + "3\tHoney\n", ("short_names.tsv line 4", "'3'", "foods.tsv")),
                                   ("not a number", SHORT + "x\tHoney\n", ("short_names.tsv line 4", "'x'")),
                                   ("a food twice", SHORT + "1\tEgg again\n", ("short_names.tsv line 4", "food 1")),
                                   ("two foods under one name", SHORT.replace("Oats, dry", "EGG"), ("short_names.tsv line 3", "'EGG'", "food 2", "line 2")),
                                   ("a row cut short", SHORT.replace("2\tOats, dry", "2"), ("short_names.tsv line 3", "short_name"))):
            with self.subTest(what=what):
                self.assert_names({"short_names.tsv": short}, *words)
        self.assertEqual(query({"short_names.tsv": SHORT.replace("Oats, dry", "x" * 40)}, "select length(short_name) from food where id = 2"), [(40,)])
        # A name holding an inch mark is read as it stands: no cell of the file is quoted.
        self.assertEqual(query({"short_names.tsv": SHORT.replace("Oats, dry", 'Oats, 1/8" cut')}, "select short_name from food where id = 2"), [('Oats, 1/8" cut',)])

    def test_portion_for_unknown_food_fails(self):
        result, _ = build({"portions.tsv": PORTIONS + "99\t1 cup\t200\n"})
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("portions.tsv", result.stderr)
        self.assertIn("99", result.stderr)


if __name__ == "__main__":
    unittest.main()
