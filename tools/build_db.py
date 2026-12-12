"""Build the app's reference database from the data folder.

usage: build_db.py <data folder> <out.sqlite>

Tables: nutrient_group (a card on the day: its name, its order and how many nutrients sit side by side on it),
nutrient (what Oat can track, with its default daily target and the Apple Health type and unit it is saved as), food (its table name and the short name a person reads), food_nutrient (per 100 g;
no row means USDA has no value, which is unknown, not zero), portion (a named amount of one food in grams),
setting (the limits, the food amount label, the model's name and the limits on asking it), and food_search, a full-text index of food names. The app opens the file read-only.
"""
import csv
import os
import re
import sqlite3
import sys
import tempfile

KINDS = ("reach", "limit", "reference")
# The unit strings a nutrient may be written to Apple Health in. HealthKit stops the app on one it does not know.
HEALTH_UNITS = ("g", "mg", "mcg", "kcal")
# A unit HealthKit spells another way than the data does; every other unit is spelled the same.
HEALTH_SPELLING = {"µg": "mcg"}
# Every setting that must be present: its kind (a positive number, whole or not, or any text) and who reads it.
# A missing or bad one would only show as a crash once read, so the build refuses it here.
APP = "the app reads it"
READER = "the hosted reader reads it"
SETTINGS = {"most_grams_of_one_food_in_a_meal": (float, APP), "foods_returned_per_search": (int, APP), "food_amount_unit": (str, APP),
            "grams_the_nutrient_values_are_for": (float, APP),
            # Describes meals already stored, so it never follows the row above.
            "grams_the_values_of_earlier_meals_are_for": (float, APP), "most_words_in_one_search": (int, APP),
            "most_times_its_default_a_target_may_be": (float, APP),
            "learned_items_sent_to_the_model": (int, READER), "reader_model": (str, READER),
            "most_requests_to_the_model_for_one_meal": (int, READER), "seconds_to_wait_for_the_model": (float, READER),
            "seconds_to_wait_for_one_meal": (float, READER),
            "most_tokens_the_model_may_answer_with": (int, READER), "most_foods_in_one_answer": (int, READER),
            "most_characters_in_one_meal": (int, READER), "most_characters_in_one_reply": (int, READER),
            "most_characters_in_one_title": (int, READER)}
# A short name is one line of a meal's card; `tools/short_names.py`, which writes them, holds the model to the same length.
MOST_CHARACTERS_IN_A_SHORT_NAME = 40


def positive(text, kind):
    """The number `text` holds if it is a positive `kind` (int or float) written in plain digits, else None.
    Python alone would also take " 12", "1_000", "1e3" and "inf", which the app reads differently or not at all."""
    # [0-9], not \d: \d takes any script's digits, which the app's number readers refuse.
    pattern = r"[0-9]+" if kind is int else r"[0-9]+(\.[0-9]+)?"
    if text is None or not re.fullmatch(pattern, text):
        return None
    number = kind(text)
    return number if number > 0 else None


def rows(path, columns, optional=(), filled=()):
    """The (line number, row) pairs of a data file, after checking its shape: the header has every one of `columns`,
    and every row has a cell for each of them except `optional` ones (a short row leaves those unknown). A cell
    in `filled` may not be empty either. Anything else stops the build with the file and line."""
    # Checked before parsing, not on an exception: Python's own message names neither file nor line, and
    # newer Pythons read a NUL byte without complaint.
    with open(path, "rb") as f:
        for line, raw in enumerate(f, 1):
            try:
                raw.decode("utf-8")
            except UnicodeDecodeError:
                sys.exit(f"{os.path.basename(path)} line {line}: a byte that is not UTF-8 text")
            if b"\0" in raw:
                sys.exit(f"{os.path.basename(path)} line {line}: a NUL byte, which is not text")
    try:
        return read_rows(path, columns, optional, filled)
    except csv.Error:
        sys.exit(f"{os.path.basename(path)}: cannot be read as a tab-separated text file")


def read_rows(path, columns, optional, filled):
    name = os.path.basename(path)
    with open(path, newline="", encoding="utf-8") as f:
        # Plain tabs, no quoting: food names carry quote marks.
        reader = csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE)
        for column in columns:
            if column not in (reader.fieldnames or []):
                sys.exit(f"{name} line 1: the header has no column {column}")
        result = []
        for line, row in enumerate(reader, 2):
            for column in columns:
                missing = row[column] is None and column not in optional
                if missing or (column in filled and not row[column]):
                    sys.exit(f"{name} line {line}: no {column} (the row starts '{row[reader.fieldnames[0]]}')")
            result.append((line, row))
        return result


def main(src, out):
    """Builds beside `out` and moves the result into place only when the whole build worked, so a failed run
    leaves the old database as it was."""
    fd, temporary = tempfile.mkstemp(dir=os.path.dirname(os.path.abspath(out)), prefix=".oat-build-")
    os.close(fd)
    try:
        build(src, temporary)
        os.chmod(temporary, 0o644)  # mkstemp makes it private to the owner
        os.replace(temporary, out)
    except BaseException:  # sys.exit and Ctrl-C too: nothing half-built stays behind
        if os.path.exists(temporary):
            os.remove(temporary)
        raise


def build(src, out):
    db = sqlite3.connect(out)
    try:
        fill(src, db)
    finally:
        db.close()


def fill(src, db):
    db.executescript("""
        pragma foreign_keys = on;
        create table nutrient_group (name text primary key, position integer not null, per_row integer not null,
            in_ring integer not null check (in_ring in (0, 1)));
        create table nutrient (key text primary key, name text not null, unit text not null, grp text not null references nutrient_group,
            position integer not null, kind text not null check (kind in ('reach', 'limit', 'reference')),
            target real not null, colour text not null, health_type text not null, health_unit text not null);
        create table food (id integer primary key, name text not null, short_name text not null);
        create table food_nutrient (food integer not null references food, nutrient text not null references nutrient,
            amount real not null, primary key (food, nutrient)) without rowid;
        create table portion (food integer not null references food, name text not null, grams real not null);
        create table setting (key text primary key, value text not null);
        create index portion_food on portion (food);
        create virtual table food_search using fts5(name, content='food', content_rowid='id', tokenize='porter unicode61');
    """)
    nutrient_rows = rows(f"{src}/nutrients.tsv", ("key", "name", "unit", "group", "kind", "target", "colour", "health_type", "health_unit"),
                         optional=("colour", "health_type", "health_unit"), filled=("key", "name", "unit", "group"))
    nutrients = [n for _, n in nutrient_rows]
    groups = {}
    for position, (line, g) in enumerate(rows(f"{src}/groups.tsv", ("name", "per_row", "in_ring"), filled=("name", "per_row", "in_ring"))):
        if g["name"] in groups:
            sys.exit(f"groups.tsv line {line}: group {g['name']} is already listed on an earlier line")
        if positive(g["per_row"], int) is None:
            sys.exit(f"groups.tsv line {line}: {g['name']} has per_row '{g['per_row']}', not a whole number of 1 or more")
        if g["in_ring"] not in ("0", "1"):
            sys.exit(f"groups.tsv line {line}: {g['name']} has in_ring '{g['in_ring']}', not 0 or 1")
        groups[g["name"]] = (position, int(g["per_row"]), int(g["in_ring"]))
    db.executemany("insert into nutrient_group values (?, ?, ?, ?)", [(name, *place) for name, place in groups.items()])
    seen_keys = set()
    for line, n in nutrient_rows:
        if n["group"] not in groups:
            sys.exit(f"nutrients.tsv line {line}: {n['key']} is in group '{n['group']}', which is not in groups.tsv")
        if n["key"] in seen_keys:
            sys.exit(f"nutrients.tsv line {line}: key {n['key']} is already used on an earlier line")
        seen_keys.add(n["key"])
        if n["kind"] not in KINDS:
            sys.exit(f"nutrients.tsv line {line}: {n['key']} has kind '{n['kind']}', not reach, limit or reference")
        # A target of zero makes every share of it meaningless.
        if positive(n["target"], float) is None:
            sys.exit(f"nutrients.tsv line {line}: {n['key']} has target '{n['target']}', not a number above zero")
<<<<<<< HEAD
        # Both, or neither: a type with no unit, or a unit with no type, cannot be written to Health.
        health_type, health_unit = n["health_type"] or "", n["health_unit"] or ""
        if bool(health_type) != bool(health_unit):
            sys.exit(f"nutrients.tsv line {line}: {n['key']} has health_type '{health_type}' and health_unit '{health_unit}'; give both or neither")
        if health_unit and health_unit not in HEALTH_UNITS:
            sys.exit(f"nutrients.tsv line {line}: {n['key']} has health_unit '{health_unit}', not one of {', '.join(HEALTH_UNITS)}")
        # The amount goes to Health as it is, so the two units must be the same size: a row in mg written as g
        # would put a thousand times too much in Health.
        same_size = HEALTH_SPELLING.get(n["unit"], n["unit"])
        if health_unit and health_unit != same_size:
            sys.exit(f"nutrients.tsv line {line}: {n['key']} has unit '{n['unit']}' and health_unit '{health_unit}'; "
                     f"they must be the same size, so health_unit must be '{same_size}'")
    # A ring with nothing to count is empty on every day.
    if not any(groups[n["group"]][2] and n["kind"] != "reference" for n in nutrients):
        sys.exit("groups.tsv: no group with in_ring 1 holds a nutrient to reach or limit, so a day's ring would count nothing")
    db.executemany("insert into nutrient values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                   [(n["key"], n["name"], n["unit"], n["group"], i, n["kind"], float(n["target"]), n["colour"] or "",
                     n["health_type"] or "", n["health_unit"] or "") for i, n in enumerate(nutrients)])
=======
    # A ring with nothing to count is empty on every day.
    if not any(groups[n["group"]][2] and n["kind"] != "reference" for n in nutrients):
        sys.exit("groups.tsv: no group with in_ring 1 holds a nutrient to reach or limit, so a day's ring would count nothing")
    db.executemany("insert into nutrient values (?, ?, ?, ?, ?, ?, ?, ?)",
                   [(n["key"], n["name"], n["unit"], n["group"], i, n["kind"], float(n["target"]), n["colour"] or "") for i, n in enumerate(nutrients)])
>>>>>>> origin/main
    keys = [n["key"] for n in nutrients]
    ids = set()
    names, amounts = {}, []
    for line, food in rows(f"{src}/foods.tsv", ["id", "name"] + keys, optional=keys, filled=("name",)):
        if not re.fullmatch(r"[0-9]+", food["id"] or ""):
            sys.exit(f"foods.tsv line {line}: id '{food['id']}' is not a whole number")
        food_id = int(food["id"])
        if food_id in ids:
            sys.exit(f"foods.tsv line {line}: id {food_id} is already used on an earlier line")
        ids.add(food_id)
        names[food_id] = food["name"]
        for key in keys:
            if food[key]:
                # Zero is a real amount; a sign, a comma or text is a typing mistake.
                if not re.fullmatch(r"[0-9]+(\.[0-9]+)?", food[key]):
                    sys.exit(f"foods.tsv line {line}: {key} is '{food[key]}', not a number of zero or more")
                amounts.append((food_id, key, float(food[key])))
    # The name a person reads for each food. Every food has one and every row is a food's, so no food is shown by its
    # table name by accident and no row outlives its food.
    short = {}
    lines = {}  # the line of each short name, without regard to case: two foods under one name could not be told apart
    for line, s in rows(f"{src}/short_names.tsv", ("id", "short_name"), filled=("short_name",)):
        if not re.fullmatch(r"[0-9]+", s["id"] or "") or int(s["id"]) not in ids:
            sys.exit(f"short_names.tsv line {line}: food '{s['id']}' is not in foods.tsv")
        if int(s["id"]) in short:
            sys.exit(f"short_names.tsv line {line}: food {s['id']} already has a short name on an earlier line")
        name = s["short_name"].strip()
        if not name or len(name) > MOST_CHARACTERS_IN_A_SHORT_NAME:
            sys.exit(f"short_names.tsv line {line}: the short name of food {s['id']} is '{s['short_name']}', "
                     f"not 1 to {MOST_CHARACTERS_IN_A_SHORT_NAME} characters")
        if name.casefold() in lines:
            sys.exit(f"short_names.tsv line {line}: the short name '{name}' of food {s['id']} is already "
                     f"another food's on line {lines[name.casefold()]}")
        lines[name.casefold()] = line
        short[int(s["id"])] = name
    for food_id, name in names.items():
        if food_id not in short:
            sys.exit(f"short_names.tsv: no row for food {food_id} ({name}); add its short name")
    db.executemany("insert into food values (?, ?, ?)", [(food_id, name, short[food_id]) for food_id, name in names.items()])
    db.executemany("insert into food_nutrient values (?, ?, ?)", amounts)
    for line, p in rows(f"{src}/portions.tsv", ("food", "name", "grams"), filled=("name",)):
        if not re.fullmatch(r"[0-9]+", p["food"] or "") or int(p["food"]) not in ids:
            sys.exit(f"portions.tsv line {line}: food '{p['food']}' is not in foods.tsv")
        grams = positive(p["grams"], float)
        if grams is None:
            sys.exit(f"portions.tsv line {line}: grams is '{p['grams']}', not a number above zero")
        db.execute("insert into portion values (?, ?, ?)", (int(p["food"]), p["name"], grams))
    seen = set()
    for line, s in rows(f"{src}/settings.tsv", ("key", "value"), filled=("key", "value")):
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
    print(f"{len(ids)} foods, {len(keys)} nutrients")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
