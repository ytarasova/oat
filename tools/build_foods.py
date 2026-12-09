"""Build Oat/foods.tsv from a USDA FoodData Central SR Legacy CSV folder.

usage: build_foods.py <csv folder> <out.tsv>

One row per food: id, name, then one value per 100 g for each nutrient below,
empty when USDA has no value. Empty means unknown, not zero.
"""
import csv
import sys

# Column order is Nutrient.allCases in Oat/Nutrient.swift; the app checks the header.
NUTRIENTS = [
    ("protein", "1003"),
    ("carbohydrate", "1005"),
    ("fat", "1004"),
    ("fibre", "1079"),
    ("calories", "1008"),
    ("sodium", "1093"),
    ("saturatedFat", "1258"),
    ("sugars", "2000"),
    ("vitaminA", "1106"),
    ("vitaminC", "1162"),
    ("vitaminD", "1114"),
    ("vitaminE", "1109"),
    ("vitaminK", "1185"),
    ("vitaminB6", "1175"),
    ("vitaminB12", "1178"),
    ("folate", "1190"),
    ("calcium", "1087"),
    ("iron", "1089"),
    ("magnesium", "1090"),
    ("potassium", "1092"),
    ("zinc", "1095"),
]
SUFFIX = " (Includes foods for USDA's Food Distribution Program)"


def main(src, out):
    column = {usda: i for i, (_, usda) in enumerate(NUTRIENTS)}
    values = {}
    with open(f"{src}/food_nutrient.csv", newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            i = column.get(row["nutrient_id"])
            if i is not None:
                values.setdefault(row["fdc_id"], [""] * len(NUTRIENTS))[i] = row["amount"]
    with open(f"{src}/food.csv", newline="", encoding="utf-8") as f:
        foods = sorted(csv.DictReader(f), key=lambda r: int(r["fdc_id"]))
    # Plain joins, no quoting: the app splits on tabs, and food names carry quote marks.
    with open(out, "w", encoding="utf-8") as f:
        f.write("\t".join(["id", "name"] + [name for name, _ in NUTRIENTS]) + "\n")
        for food in foods:
            name = food["description"].removesuffix(SUFFIX).replace("\t", " ")
            f.write("\t".join([food["fdc_id"], name] + values.get(food["fdc_id"], [""] * len(NUTRIENTS))) + "\n")
    print(f"{len(foods)} foods")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
