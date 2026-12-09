"""Build data/foods.tsv and data/portions.tsv from a USDA FoodData Central SR Legacy CSV folder.

usage: build_foods.py <csv folder> <data folder>

The nutrients (keys and USDA ids) are read from <data folder>/nutrients.tsv.
foods.tsv has one row per food: id, name, then one value per 100 g for each nutrient,
empty when USDA has no value. Empty means unknown, not zero.
portions.tsv has one row per household measure with a known weight: food id, name, grams.
"""
import csv
import sys

SUFFIX = " (Includes foods for USDA's Food Distribution Program)"


def read(path, delimiter=","):
    with open(path, newline="", encoding="utf-8") as f:
        # Plain tabs, no quoting, for our own files: food names carry quote marks.
        yield from csv.DictReader(f, delimiter=delimiter, quoting=csv.QUOTE_NONE if delimiter == "\t" else csv.QUOTE_MINIMAL)


def main(src, data):
    nutrients = [(n["key"], n["usda"]) for n in read(f"{data}/nutrients.tsv", "\t")]
    column = {usda: i for i, (_, usda) in enumerate(nutrients)}
    values = {}
    for row in read(f"{src}/food_nutrient.csv"):
        i = column.get(row["nutrient_id"])
        if i is not None:
            values.setdefault(row["fdc_id"], [""] * len(nutrients))[i] = row["amount"]
    foods = sorted(read(f"{src}/food.csv"), key=lambda r: int(r["fdc_id"]))
    # Plain joins, no quoting: the app splits on tabs, and food names carry quote marks.
    with open(f"{data}/foods.tsv", "w", encoding="utf-8") as f:
        f.write("\t".join(["id", "name"] + [key for key, _ in nutrients]) + "\n")
        for food in foods:
            name = food["description"].removesuffix(SUFFIX).replace("\t", " ")
            f.write("\t".join([food["fdc_id"], name] + values.get(food["fdc_id"], [""] * len(nutrients))) + "\n")
    # USDA gives either a modifier ("cup") to put after the amount, or a whole description ("1 bowl").
    portions = 0
    with open(f"{data}/portions.tsv", "w", encoding="utf-8") as f:
        f.write("food\tname\tgrams\n")
        for p in read(f"{src}/food_portion.csv"):
            name = f"{float(p['amount']):g} {p['modifier']}" if p["modifier"] else p["portion_description"]
            if p["gram_weight"] and name:
                portions += 1
                f.write(f"{p['fdc_id']}\t{name.replace(chr(9), ' ')}\t{float(p['gram_weight']):g}\n")
    print(f"{len(foods)} foods, {portions} portions")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
