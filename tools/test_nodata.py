import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)

# The last row stops before its empty colour cell, as an editor that trims trailing tabs saves it.
NUTRIENTS = ("key\tusda_nutrient_id\tname\tunit\tgroup\tkind\ttarget\tcolour\n"
             "protein\t1003\tProtein\tg\tMain\treach\t50\tgreen\n"
             "sodium\t1093\tSodium\tmg\tLimits\tlimit\t2300\t\n"
             "calories\t1008\tCalories\tkcal\tMain\treference\t2000\n")
FOODS = "id\tname\tprotein\tsodium\tcalories\n1\tPeanut butter, smooth\t25\t400\t590\n2\tOats\t13\t2\t380\n3\tBananas, raw\t1\t1\t89\n4\tDates, medjool\t1\t1\t277\n5\tPopovers, dry mix\t1\t1\t300\n"
SETTINGS = ("key\tvalue\nmost_grams_of_one_food_in_a_meal\t5000\nfoods_returned_per_search\t12\nfood_amount_unit\tg\n"
            "grams_the_nutrient_values_are_for\t100\nlearned_items_sent_to_the_model\t50\nreader_model\tsome/model\n")
# A measure word is one that starts 100 or more portion names; "rare" starts one.
PORTIONS = "food\tname\tgrams\n" + "".join(f"1\t1 {w}\t10\n" for w in ("cup", "tbsp", "slice") for _ in range(100)) + "1\t1 rare\t10\n"
# The layer rules read type names from these declarations.
STORE = "import Foundation\nfinal class FoodStore {}\n@MainActor struct MealStore {}\n"
SERVICE = "import Foundation\nstruct HostedReader {}\n"
CLEAN = {
    "Oat/Persistence/FoodStore.swift": STORE,
    "Oat/Services/HostedReader.swift": SERVICE,
    "Oat/Model/Thing.swift": "import Foundation\nstruct Thing { var grams: Double }\n",
    "Oat/Views/DayView.swift": "import SwiftUI\nstruct DayView: View { var body: some View { Text(\"Hello\").padding(50) } }\n",
}


# A phrase that only that kind of finding says.
KIND = {"name": "is a nutrient's", "unit": "is a unit", "group": "is a nutrient group", "colour": "is a bar colour",
        "measure": "is a household measure", "food": "is a food's name", "number": "Limits and targets live in",
        "layer": "may not"}


def check(files):
    """Write a scratch repo (fixture data plus the given Swift files) and run the check; return the result."""
    root = tempfile.mkdtemp()
    data = {"data/nutrients.tsv": NUTRIENTS, "data/foods.tsv": FOODS, "data/settings.tsv": SETTINGS, "data/portions.tsv": PORTIONS, **files}
    for path, text in data.items():
        os.makedirs(os.path.dirname(os.path.join(root, path)), exist_ok=True)
        with open(os.path.join(root, path), "w", encoding="utf-8") as f:
            f.write(text)
    return subprocess.run([sys.executable, os.path.join(HERE, "nodata.py"), root], capture_output=True, text=True)


def plant(path, line, header="import SwiftUI\n"):
    return check({**CLEAN, path: header + line + "\n"})


class NoData(unittest.TestCase):
    def assertFinds(self, result, rule):
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn(KIND[rule], result.stdout)

    def assertPasses(self, result):
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("Oat/", "".join(l for l in result.stdout.splitlines() if not l.startswith("allowed:")))

    def test_clean_scratch_passes_and_prints_the_three_exceptions(self):
        result = check(CLEAN)
        self.assertPasses(result)
        self.assertEqual(len([l for l in result.stdout.splitlines() if l.startswith("allowed:")]), 3)

    def test_rule1_key_as_identifier(self):
        self.assertFinds(plant("Oat/Views/A.swift", "let x = amounts.protein"), "name")

    def test_rule1_key_or_name_in_string(self):
        self.assertFinds(plant("Oat/Views/A.swift", 'let x = "sodium"'), "name")
        self.assertFinds(plant("Oat/Views/A.swift", 'let x = "Calories left"'), "name")

    def test_rule1_comment_is_not_code(self):
        self.assertPasses(plant("Oat/Views/A.swift", "// protein comes from the table"))

    def test_rule2_unit_literal(self):
        for unit in ("mg", "kcal", "g"):
            self.assertFinds(plant("Oat/Views/A.swift", f'let x = "{unit}"'), "unit")

    def test_rule2_unit_inside_longer_text_is_fine(self):
        self.assertPasses(plant("Oat/Views/A.swift", 'let x = "Add a meal"'))

    def test_rule3_group_literal(self):
        self.assertFinds(plant("Oat/Views/A.swift", 'let x = "Limits"'), "group")

    def test_rule4_food_name_and_first_part_ignoring_case(self):
        self.assertFinds(plant("Oat/Views/A.swift", 'let x = "Peanut butter, smooth"'), "food")
        self.assertFinds(plant("Oat/Views/A.swift", 'let x = "peanut BUTTER"'), "food")
        self.assertFinds(plant("Oat/Views/A.swift", 'let x = "Oats"'), "food")

    def test_rule5_limit_in_arithmetic_or_comparison(self):
        for line in ("if grams > 5000 { return }", "let n = rows.prefix(12)", "let k = x * 50", "let p = a / 100"):
            self.assertFinds(plant("Oat/Views/A.swift", line), "number")

    def test_rule5_layout_numbers_are_fine(self):
        for line in (".frame(width: 100)", ".padding(12)", "VStack(spacing: 50) {"):
            self.assertPasses(plant("Oat/Views/A.swift", line))
        self.assertPasses(plant("Oat/Theme.swift", "static let cardGap: CGFloat = 12"))

    def test_rule5_number_in_a_string_or_longer_number_is_fine(self):
        self.assertPasses(plant("Oat/Views/A.swift", 'let x = "Top 12" ; let y = 120 ; let z = 0.5'))

    def test_rule8_default_target_in_arithmetic_comparison_or_assignment(self):
        for line in ("let goal = 2300", "if kcal > 2000 { }", "let t = x * 2300.0"):
            self.assertFinds(plant("Oat/Views/A.swift", line), "number")

    def test_rule8_nodata_comment_silences_and_is_printed(self):
        result = plant("Oat/Views/A.swift", "let alpha = 2300  // nodata: an opacity step, not a target")
        self.assertPasses(result)
        self.assertIn("allowed: Oat/Views/A.swift:2: an opacity step, not a target (silences: 2300)", result.stdout)

    def test_rule8_other_comment_does_not_silence(self):
        self.assertFinds(plant("Oat/Views/A.swift", "let alpha = 2300  // fine"), "number")

    def test_rule9_measure_word_literal(self):
        for word in ("cup", "Tbsp", "SLICE"):
            self.assertFinds(plant("Oat/Views/A.swift", f'let m = "{word}"'), "measure")
        self.assertPasses(plant("Oat/Views/A.swift", 'let m = "Add a cup"'))
        self.assertPasses(plant("Oat/Views/A.swift", 'let m = "rare"'))

    def test_rule10_food_name_inside_a_triple_quote_block(self):
        self.assertFinds(plant("Oat/Views/A.swift", 'let p = """\n    Oats\n    """'), "food")
        self.assertPasses(plant("Oat/Views/A.swift", 'let p = """\n    Say what you ate\n    """'))

    def test_marker_inside_a_string_does_not_silence(self):
        self.assertFinds(plant("Oat/Views/A.swift", 'let u = "// nodata: fine"; let t = 2000'), "number")

    def test_code_inside_interpolation_is_checked_as_code(self):
        self.assertFinds(plant("Oat/Views/A.swift", 'let s = "x\\(protein)"'), "name")
        self.assertFinds(plant("Oat/Views/A.swift", 'let s = "x\\(a * 2300)"'), "number")
        self.assertFinds(plant("Oat/Views/A.swift", 'let s = "x\\(f("mg"))"'), "unit")
        self.assertPasses(plant("Oat/Model/B.swift", 'let s = "x\\(grams.formatted())"', header="import Foundation\n"))

    def test_views_forbid_database_forms(self):
        for line in ("@Environment(\\.modelContext) var c", "let c: ModelContext", "let c: ModelContainer", "import SQLite3",
                     "import struct SwiftData.Foo", "import SwiftUI; import SwiftData", "@_exported import SwiftData",
                     "import SwiftData // x"):
            self.assertFinds(plant("Oat/Views/A.swift", line), "layer")

    def test_triple_quote_open_and_close_on_one_line(self):
        self.assertFinds(plant("Oat/Views/A.swift", 'let a = """x"""; let t = 2000'), "number")

    def test_number_forms(self):
        for line in ("let t = 2_000", "let t = 2.3e3", "let t = 5e3"):
            self.assertFinds(plant("Oat/Views/A.swift", line), "number")
        self.assertFinds(plant("Oat/Views/A.swift", ".frame(width: 1); let t = 5000"), "number")
        for line in (".frame(width: 50, height: 100)", ".padding(.horizontal, 50)", "VStack(spacing: 12) { Text(a) }"):
            self.assertPasses(plant("Oat/Views/A.swift", line))

    def test_model_imports_foundation_only(self):
        for module in ("UIKit", "SwiftUI", "Combine"):
            self.assertFinds(plant("Oat/Model/A.swift", "let x = 1", header=f"import {module}\n"), "layer")
        self.assertPasses(plant("Oat/Model/A.swift", "let x = 1", header="import Foundation\n"))
        self.assertFinds(plant("Oat/Persistence/A.swift", "let x = 1", header="import UIKit\n"), "layer")

    def test_top_level_files_get_the_data_rules(self):
        self.assertFinds(check({**CLEAN, "Oat/OatApp.swift": 'import SwiftUI\nlet a = "protein"\n'}), "name")
        self.assertFinds(check({**CLEAN, "Oat/Theme.swift": 'import SwiftUI\nlet a = "protein"\n'}), "name")
        self.assertFinds(check({**CLEAN, "Oat/Theme.swift": 'import SwiftUI\nlet a = "cup"\n'}), "measure")

    def test_exceptions_printed_come_from_the_table(self):
        sys.path.insert(0, HERE)
        import nodata
        result = check(CLEAN)
        for what, why, _ in nodata.EXCEPTIONS.values():
            self.assertIn(f"allowed: {what}: {why}", result.stdout)
        self.assertEqual(len(nodata.EXCEPTIONS), 3)

    def test_block_comments_are_not_code(self):
        self.assertPasses(plant("Oat/Views/A.swift", '/* protein 2300 "mg" */'))
        self.assertPasses(plant("Oat/Views/A.swift", '/*\nlet a = "protein"\nimport SwiftData\n*/'))
        self.assertFinds(plant("Oat/Views/A.swift", '/* c */ let a = "protein"'), "name")
        self.assertFinds(plant("Oat/Views/A.swift", '/*\nc\n*/ let a = "protein"'), "name")

    def test_rule9_food_plural_singular_and_list_punctuation(self):
        for line in ('let a = "Banana"', 'let a = "Bananas"', 'let a = "Oat"', 'let a = "Peanut butters"'):
            self.assertFinds(plant("Oat/Views/A.swift", line), "food")
        for line in ('let p = """\n    - Peanut butter, smooth\n    """', 'let p = """\n    Peanut butter,\n    """',
                     'let p = """\n    * oats;\n    """', 'let p = """\n    1. Oats.\n    """'):
            self.assertFinds(plant("Oat/Views/A.swift", line), "food")
        self.assertPasses(plant("Oat/Views/A.swift", 'let a = "add some oats to it"'))
        self.assertPasses(plant("Oat/Views/A.swift", 'let a = "Oatmeal"'))
        self.assertPasses(plant("Oat/Views/A.swift", 'let a = "Oatsz"'))  # one letter more is not a plural

    def test_a_short_name_is_a_food_name_as_text_and_not_as_an_identifier(self):
        short = {"data/short_names.tsv": "id\tshort_name\n1\tSmooth peanut butter\n2\tWater\n"}
        found = check({**CLEAN, **short, "Oat/Views/A.swift": 'import SwiftUI\nlet a = "Smooth peanut butter"\n'})
        self.assertIn('"Smooth peanut butter" is a food\'s name', found.stdout)
        self.assertPasses(check({**CLEAN, **short, "Oat/Views/A.swift": "import SwiftUI\nlet water = 1\n"}))

    def test_a_nutrients_health_type_and_health_unit_are_data_too(self):
        nutrients = {"data/nutrients.tsv": NUTRIENTS.replace("\tcolour\n", "\tcolour\thealth_type\thealth_unit\n")
                     .replace("\tgreen\n", "\tgreen\tHKQuantityTypeIdentifierDietaryProtein\tmcg\n")}
        out = check({**CLEAN, **nutrients, "Oat/Services/A.swift": 'import Foundation\nlet a = "HKQuantityTypeIdentifierDietaryProtein"\nlet b = "mcg"\n'}).stdout
        self.assertIn('Oat/Services/A.swift:2: "HKQuantityTypeIdentifierDietaryProtein" is a nutrient\'s Apple Health type', out)
        self.assertIn('Oat/Services/A.swift:3: "mcg" is a unit', out)

    def test_findings_are_plain_english_with_the_word_and_the_file(self):
        cases = [
            ('let b = "Calories"', '"Calories" is a nutrient\'s name', "data/nutrients.tsv"),
            ('let b = amounts.sodium', '"sodium" is a nutrient\'s key', "data/nutrients.tsv"),
            ('let c = "mg"', '"mg" is a unit', "data/nutrients.tsv"),
            ('let d = "Limits"', '"Limits" is a nutrient group', "data/nutrients.tsv"),
            ('let e = "Peanut butter, smooth"', '"Peanut butter, smooth" is a food\'s name', "data/foods.tsv"),
            ('let i = "cup"', '"cup" is a household measure', "data/portions.tsv"),
            ('let j = "green"', '"green" is a bar colour', "data/nutrients.tsv"),
        ]
        for line, words, move_to in cases:
            out = plant("Oat/Views/A.swift", line).stdout
            self.assertIn("Oat/Views/A.swift:2: " + words, out)
            self.assertIn(move_to, out)
            self.assertIn("\n    " + line + "\n", out)  # the source line, indented beneath
        out = plant("Oat/Views/A.swift", "let t = x * 5000").stdout
        self.assertIn("5000 equals the setting `most_grams_of_one_food_in_a_meal`", out)
        self.assertIn("data/settings.tsv", out)
        out = plant("Oat/Views/A.swift", "let t = x * 2300").stdout
        self.assertIn("2300 equals the default target of Sodium", out)
        self.assertIn("data/nutrients.tsv", out)

    def test_layer_findings_say_which_layer_and_where_the_code_belongs(self):
        out = plant("Oat/Views/A.swift", "import SwiftData").stdout
        self.assertIn("Oat/Views may not import or name \"SwiftData\"", out)
        self.assertIn("Oat/Persistence", out)
        out = plant("Oat/Services/A.swift", "let x = 1").stdout
        self.assertIn("Oat/Services may not import \"SwiftUI\"", out)
        self.assertIn("Oat/Views", out)
        out = plant("Oat/Model/A.swift", "let x = 1", header="import UIKit\n").stdout
        self.assertIn("Oat/Model may not import \"UIKit\"", out)
        self.assertIn("only Foundation", out)

    def test_a_failing_run_ends_with_a_count_and_the_readme(self):
        lines = plant("Oat/Views/A.swift", 'let b = "Calories"\nlet c = "mg"').stdout.splitlines()
        self.assertEqual(lines[-1], "2 findings. data/README.md explains where each kind of data lives.")
        self.assertEqual(plant("Oat/Views/A.swift", 'let b = "Calories"').stdout.splitlines()[-1],
                         "1 finding. data/README.md explains where each kind of data lives.")
        self.assertNotIn("README", check(CLEAN).stdout)

    def test_units_and_foods_as_bare_identifiers(self):
        for line in ("case mg", "let x = Amount.kcal", "let banana = 1", "var oats: Int", "let Oat = 2"):
            self.assertFinds(plant("Oat/Views/A.swift", line), "unit" if "mg" in line or "kcal" in line else "food")

    def test_identifiers_that_are_not_units_or_foods(self):
        for line in ("let g = 1", "case cup", "let bananaCount = 3", "let smooth = 1", "let mgs = 2", "func peanut() {}"):
            self.assertPasses(plant("Oat/Views/A.swift", line))

    def test_marker_never_silences_a_layer_break(self):
        result = plant("Oat/Views/A.swift", "import SwiftData  // nodata: it is fine")
        self.assertFinds(result, "layer")
        self.assertIn("allowed: Oat/Views/A.swift:2: it is fine (silences: nothing)", result.stdout)

    def test_marker_line_prints_what_it_silences(self):
        result = plant("Oat/Views/A.swift", 'let a = "protein"; let t = 2000  // nodata: a test value')
        self.assertPasses(result)
        self.assertIn('allowed: Oat/Views/A.swift:2: a test value (silences: "protein", 2000)', result.stdout)

    def test_exception_swift_names_equal_to_foods_as_identifiers_only(self):
        for line in ("let date = Date()", "var d: Date", "x.popover(a)", ".date"):
            self.assertPasses(plant("Oat/Views/A.swift", line))
        for word in ("Dates", "date", "popover", "Date"):
            self.assertFinds(plant("Oat/Views/A.swift", f'let a = "{word}"'), "food")
        self.assertFinds(plant("Oat/Views/A.swift", "let banana = 1"), "food")
        self.assertFinds(plant("Oat/Views/A.swift", "let dates = 1"), "food")  # only the exact words are excused
        out = check(CLEAN).stdout
        self.assertIn("allowed: Swift and SwiftUI names that equal a food's name, as identifiers only (`Date`, `date`, `popover`):", out)

    def test_exception_grams_identifier(self):
        self.assertPasses(plant("Oat/Model/B.swift", "let grams: Double = 1", header="import Foundation\n"))
        self.assertFinds(plant("Oat/Views/A.swift", 'let x = "grams"'), "unit")

    def test_grams_in_a_literal_is_found_in_every_file(self):
        prompt = 'let p = "list each food with its weight in grams"'
        for path in ("Oat/Services/HostedReader.swift", "Oat/Services/Other.swift"):
            self.assertFinds(plant(path, prompt, header="import Foundation\n"), "unit")

    def test_exception_bar_colour_names(self):
        self.assertPasses(check({**CLEAN, "Oat/Theme.swift": 'import SwiftUI\nlet bars = ["green": 1]\n'}))
        self.assertFinds(plant("Oat/Views/A.swift", 'let c = "green"'), "colour")

    def test_layer_views_import_swiftdata_or_use_query(self):
        self.assertFinds(plant("Oat/Views/A.swift", "import SwiftData"), "layer")
        self.assertFinds(plant("Oat/Views/A.swift", "@Query var meals: [Int]"), "layer")

    def test_layer_views_name_a_store_or_service_type(self):
        for line in ("let s: FoodStore", "var m = MealStore()", "let r: HostedReader"):
            self.assertFinds(plant("Oat/Views/A.swift", line), "layer")
        self.assertPasses(plant("Oat/Views/A.swift", 'Text("Reading your meal") // the Reading type'))

    def test_layer_non_view_folders_do_not_import_swiftui(self):
        for folder in ("Model", "Persistence", "Services", "Screens"):
            self.assertFinds(plant(f"Oat/{folder}/A.swift", "let x = 1"), "layer")

    def test_layer_model_does_not_import_swiftdata(self):
        self.assertFinds(plant("Oat/Model/A.swift", "let x = 1", header="import SwiftData\n"), "layer")
        self.assertPasses(plant("Oat/Persistence/A.swift", "let x = 1", header="import SwiftData\n"))

    def test_the_repo_itself_is_clean(self):
        result = subprocess.run([sys.executable, os.path.join(HERE, "nodata.py"), REPO], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout)

    def test_make_test_runs_nodata(self):
        with open(os.path.join(REPO, "Makefile"), encoding="utf-8") as f:
            text = f.read()
        self.assertIn("nodata:", text)
        test_rule = text.split("\ntest:")[1].split("\n\n")[0]
        self.assertIn("$(MAKE) nodata", test_rule)
        self.assertLess(test_rule.index("$(MAKE) nodata"), test_rule.index("xcodebuild"))


if __name__ == "__main__":
    unittest.main()
