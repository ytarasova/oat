import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))

NUTRIENTS = "key\tusda_nutrient_id\tname\tunit\tgroup\tkind\ttarget\tcolour\nprotein\t1003\tProtein\tg\tMacros\treach\t50\tprotein\niron\t1089\tIron\tmg\tMinerals\treach\t18\t\n"
FILES = {
    "food.csv": "fdc_id,data_type,description\n2,sr_legacy_food,Oats\n1,sr_legacy_food,\"Egg, whole\"\n",
    "food_nutrient.csv": "id,fdc_id,nutrient_id,amount\n1,1,1003,12.5\n2,2,1089,4.2\n3,2,9999,7\n",
    "food_portion.csv": (
        "id,fdc_id,seq_num,amount,measure_unit_id,portion_description,modifier,gram_weight\n"
        "1,1,1,1,9,,large,50\n"
        "2,2,1,0.5,9,,cup,40.5\n"
        "3,2,2,1,9,1 bowl,,60\n"
        "4,2,3,1,9,,slice,\n"
        "5,2,4,1,9,,,70\n"
    ),
}


def run():
    csvs, data = tempfile.mkdtemp(), tempfile.mkdtemp()
    for name, text in FILES.items():
        with open(os.path.join(csvs, name), "w", encoding="utf-8") as f:
            f.write(text)
    with open(os.path.join(data, "nutrients.tsv"), "w", encoding="utf-8") as f:
        f.write(NUTRIENTS)
    result = subprocess.run([sys.executable, os.path.join(HERE, "build_foods.py"), csvs, data], capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    texts = []
    for name in ("foods.tsv", "portions.tsv"):
        with open(os.path.join(data, name), encoding="utf-8") as f:
            texts.append(f.read())
    return texts


class BuildFoods(unittest.TestCase):
    def test_columns_follow_nutrients_tsv(self):
        foods, _ = run()
        self.assertEqual(foods, "id\tname\tprotein\tiron\n1\tEgg, whole\t12.5\t\n2\tOats\t\t4.2\n")

    def test_portions_are_named_from_amount_and_modifier(self):
        _, portions = run()
        self.assertEqual(portions, "food\tname\tgrams\n1\t1 large\t50\n2\t0.5 cup\t40.5\n2\t1 bowl\t60\n")


if __name__ == "__main__":
    unittest.main()
