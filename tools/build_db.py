"""Build the app's reference database from the data folder.

usage: build_db.py <data folder> <out.sqlite>

Tables: nutrient (what Oat can track, with its default daily target), food, food_nutrient (per 100 g;
no row means USDA has no value, which is unknown, not zero), portion (a named amount of one food in grams),
setting (the limits, the food amount label and the model's name), and food_search, a full-text index of food names. The app opens the file read-only.
"""
import csv
import os
import re
import sqlite3
import sys

KINDS = ("reach", "limit", "reference")
# Every setting that must be present: its kind (a positive number, whole or not, or any text) and who reads it.
# A missing or bad one would only show as a crash once read, so the build refuses it here.
APP = "the app reads it"
NEXT = "the hosted reader that comes next reads it"
SETTINGS = {"most_grams_of_one_food_in_a_meal": (float, APP), "foods_returned_per_search": (int, APP), "food_amount_unit": (str, APP),
            "grams_the_nutrient_values_are_for": (float, APP),
            "learned_items_sent_to_the_model": (int, NEXT), "reader_model": (str, NEXT)}


def positive(text, kind):
    """The number `text` holds if it is a positive `kind` (int or float) written in plain digits, else None.
    Python alone would also take " 12", "1_000", "1e3" and "inf", which the app reads differently or not at all."""
    # [0-9], not \d: \d takes any script's digits, which the app's number readers refuse.
    pattern = r"[0-9]+" if kind is int else r"[0-9]+(\.[0-9]+)?"
    if text is None or not re.fullmatch(pattern, text):
        return None
    number = kind(text)
    return number if number > 0 else None


def rows(path):
    with open(path, newline="", encoding="utf-8") as f:
        # Plain tabs, no quoting: food names carry quote marks.
        yield from csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE)


def main(src, out):
    if os.path.exists(out):
        os.remove(out)
    db = sqlite3.connect(out)
    db.executescript("""
        pragma foreign_keys = on;
        create table nutrient (key text primary key, name text not null, unit text not null, grp text not null,
            position integer not null, kind text not null check (kind in ('reach', 'limit', 'reference')),
            target real not null, colour text not null, per_row integer not null);
        create table food (id integer primary key, name text not null);
        create table food_nutrient (food integer not null references food, nutrient text not null references nutrient,
            amount real not null, primary key (food, nutrient)) without rowid;
        create table portion (food integer not null references food, name text not null, grams real not null);
        create table setting (key text primary key, value text not null);
        create index portion_food on portion (food);
        create virtual table food_search using fts5(name, content='food', content_rowid='id', tokenize='porter unicode61');
    """)
    nutrients = list(rows(f"{src}/nutrients.tsv"))
    per_row = {}
    for line, n in enumerate(nutrients, 2):
        if n["kind"] not in KINDS:
            sys.exit(f"nutrients.tsv line {line}: {n['key']} has kind '{n['kind']}', not reach, limit or reference")
        # A target of zero makes every share of it meaningless.
        if positive(n["target"], float) is None:
            sys.exit(f"nutrients.tsv line {line}: {n['key']} has target '{n['target']}', not a number above zero")
        if positive(n["per_row"], int) is None:
            sys.exit(f"nutrients.tsv line {line}: {n['key']} has per_row '{n['per_row']}', not a whole number of 1 or more")
        # The app lays out a group's card from its rows; two answers for one card is a typing mistake.
        if per_row.setdefault(n["group"], n["per_row"]) != n["per_row"]:
            sys.exit(f"nutrients.tsv line {line}: {n['key']} has per_row {n['per_row']}, but group {n['group']} has {per_row[n['group']]}")
    db.executemany("insert into nutrient values (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                   [(n["key"], n["name"], n["unit"], n["group"], i, n["kind"], float(n["target"]), n["colour"] or "", int(n["per_row"])) for i, n in enumerate(nutrients)])
    keys = [n["key"] for n in nutrients]
    ids = set()
    for food in rows(f"{src}/foods.tsv"):
        ids.add(int(food["id"]))
        db.execute("insert into food values (?, ?)", (int(food["id"]), food["name"]))
        db.executemany("insert into food_nutrient values (?, ?, ?)",
                       [(int(food["id"]), key, float(food[key])) for key in keys if food[key]])
    for line, p in enumerate(rows(f"{src}/portions.tsv"), 2):
        if int(p["food"]) not in ids:
            sys.exit(f"portions.tsv line {line}: food {p['food']} is not in foods.tsv")
        db.execute("insert into portion values (?, ?, ?)", (int(p["food"]), p["name"], float(p["grams"])))
    seen = set()
    for line, s in enumerate(rows(f"{src}/settings.tsv"), 2):
        if s["key"] in seen:
            sys.exit(f"settings.tsv line {line}: key {s['key']} is set twice")
        seen.add(s["key"])
        kind, reader = SETTINGS.get(s["key"], (str, None))
        if kind is not str and positive(s["value"], kind) is None:
            sys.exit(f"settings.tsv line {line}: {s['key']} is '{s['value']}', not a positive {'whole ' if kind is int else ''}number ({reader})")
        db.execute("insert into setting values (?, ?)", (s["key"], s["value"]))
    for key, (_, reader) in SETTINGS.items():
        if key not in seen:
            sys.exit(f"settings.tsv: no row for {key}; {reader}")
    db.execute("insert into food_search (rowid, name) select id, name from food")
    db.commit()
    db.execute("vacuum")
    db.close()
    print(f"{len(ids)} foods, {len(keys)} nutrients")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
