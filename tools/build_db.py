"""Build the app's reference database from the data folder.

usage: build_db.py <data folder> <out.sqlite>

Tables: nutrient (what Oat can track, with its default daily target), food, food_nutrient (per 100 g;
no row means USDA has no value, which is unknown, not zero), portion (a named amount of one food in grams),
and food_search, a full-text index of food names. The app opens the file read-only.
"""
import csv
import os
import sqlite3
import sys


def rows(path):
    with open(path, newline="", encoding="utf-8") as f:
        # Plain tabs, no quoting: food names carry quote marks.
        yield from csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE)


def main(src, out):
    if os.path.exists(out):
        os.remove(out)
    db = sqlite3.connect(out)
    db.executescript("""
        create table nutrient (key text primary key, name text not null, unit text not null, grp text not null,
            position integer not null, kind text not null check (kind in ('reach', 'limit', 'reference')),
            target real not null, colour text not null);
        create table food (id integer primary key, name text not null);
        create table food_nutrient (food integer not null references food, nutrient text not null references nutrient,
            amount real not null, primary key (food, nutrient)) without rowid;
        create table portion (food integer not null references food, name text not null, grams real not null);
        create index portion_food on portion (food);
        create virtual table food_search using fts5(name, content='food', content_rowid='id', tokenize='porter unicode61');
    """)
    nutrients = list(rows(f"{src}/nutrients.tsv"))
    db.executemany("insert into nutrient values (?, ?, ?, ?, ?, ?, ?, ?)",
                   [(n["key"], n["name"], n["unit"], n["grp"], i, n["kind"], float(n["target"]), n["colour"] or "") for i, n in enumerate(nutrients)])
    keys = [n["key"] for n in nutrients]
    foods = 0
    for food in rows(f"{src}/foods.tsv"):
        foods += 1
        db.execute("insert into food values (?, ?)", (int(food["id"]), food["name"]))
        db.executemany("insert into food_nutrient values (?, ?, ?)",
                       [(int(food["id"]), key, float(food[key])) for key in keys if food[key] != ""])
    db.executemany("insert into portion values (?, ?, ?)", [(int(p["food"]), p["name"], float(p["grams"])) for p in rows(f"{src}/portions.tsv")])
    db.execute("insert into food_search (rowid, name) select id, name from food")
    db.commit()
    db.execute("vacuum")
    db.close()
    print(f"{foods} foods, {len(keys)} nutrients")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
