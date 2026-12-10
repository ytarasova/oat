"""Judges a meal reader's answers against data/match.tsv; data/README.md says what its columns hold.

    match.py <match.tsv> <oat.sqlite>          reads one answer line per row on stdin (what tools/match-check prints),
                                               prints each row with ok or miss, then "N of M"; exits 1 on any miss
    match.py <match.tsv> <oat.sqlite> --foods  prints, for each food a row expects, how many database foods it takes;
                                               exits 1 if one takes none, or an id is not in the database or has no
                                               [name] beside it, or its name is not the database's

This is only a yardstick for the reader: nothing here ships in the app.
"""
import re
import sqlite3
import sys
from collections import namedtuple

Want = namedtuple("Want", "text must never food not_foods low high optional")
Food = namedtuple("Food", "id name grams")

# A food's database name written in brackets beside its id, so a person can read the row; --foods checks it.
NAME = re.compile(r"\[[^\]]*\]")
NAMED_ID = re.compile(r"(\d+)\s*\[([^\]]*)\]")

# An exact weight passes within this either side: a reader's grams come back as decimals, and 125 read back as
# 124.999 is still the 125 a person said. It is far below any weight a person could tell apart.
GRAMS_TOLERANCE = 0.01


def words(name):
    """The whole words of a food's name, lower case. No stemming and no synonyms, so the check stays dumb."""
    return set(re.findall(r"[^\W_]+", name.lower()))


def spec(text):
    """One way a food may be written: words, -words, #id, -#id, grams and ? (see data/README.md)."""
    must, never, food, not_foods, low, high, optional = [], [], None, [], None, None, False
    for token in text.split():
        if token == "?":
            optional = True
        elif token.startswith("-#"):
            not_foods.append(int(token[2:]))
        elif token.startswith("-"):
            never.append(token[1:].lower())
        elif token.startswith("#"):
            food = int(token[1:])
        elif token[0].isdigit():
            first, _, last = token.partition("-")
            low, high = float(first), float(last or first)
        else:
            must.append(token.lower())
    if low is None or (not must and food is None):
        raise ValueError(f"'{text}' needs words or a #id, and grams")
    return Want(" ".join(text.split()), must, never, food, not_foods, low, high, optional)


def wants(cell):
    """The foods one `expect` cell asks for, in its order. Each food is a list of specs, any one of which may take it."""
    cell = NAME.sub("", cell)  # first: a database name may hold ; or + (170693 "Fast foods, hamburger; single, ...")
    if cell.strip() == "nothing":
        return []
    if not cell.strip():
        raise ValueError("an empty expect cell; a row that expects no food says nothing")
    return [[spec(text.strip()) for text in food.split("|")] for food in cell.split(";") if food.strip()]


def fits(want, food):
    name = words(food.name)
    return ((want.food is None or want.food == food.id) and food.id not in want.not_foods
            and set(want.must) <= name and not set(want.never) & name)


def in_range(want, food):
    return want.low - GRAMS_TOLERANCE <= food.grams <= want.high + GRAMS_TOLERANCE


def judge(wanted, answer):
    """None when the answer is what the row accepts, else the reason it is not. An answer is the foods the reader
    gave, or the reader's own reason for giving none."""
    if isinstance(answer, str):
        return answer
    left = list(answer)
    for ways in wanted:
        # ponytail: first fit, preferring one in range; rows whose foods could take each other's names would need a matching.
        pairs = [(want, food) for want in ways for food in left if fits(want, food)]
        if not pairs:
            if any(want.optional for want in ways):
                continue
            return "nothing came back for " + " | ".join(want.text for want in ways)
        want, food = next((pair for pair in pairs if in_range(*pair)), pairs[0])
        left.remove(food)
        if not in_range(want, food):
            wanted_grams = f"{want.low:g}" if want.low == want.high else f"{want.low:g} to {want.high:g}"
            return f"{food.name} is {food.grams:g} g, not {wanted_grams}"
    if left:
        return "extra food: " + "; ".join(food.name for food in left)
    return None


def judge_row(cell, answer):
    """None when the answer fits any reading of the row (whole readings are separated by ||), else why it fits none."""
    reasons = [judge(wants(reading), answer) for reading in cell.split("||")]
    return None if None in reasons else " / or: ".join(dict.fromkeys(reasons))


def specs(cell):
    """Every spec of every reading of an `expect` cell."""
    return [want for reading in cell.split("||") for food in wants(reading) for want in food]


def name_faults(where, cell, used, names):
    """What is wrong with the ids one cell uses: not in the database, no name beside it, or a name that has drifted."""
    written = NAMED_ID.findall(cell)
    for id, name in written:
        if int(id) in names and name != names[int(id)]:
            yield f"{where} {id} is written [{name}], the database says [{names[int(id)]}]"
    for id in dict.fromkeys(used):
        if id not in names:
            yield f"{where} {id} is not in the database"
        elif id not in {int(written_id) for written_id, _ in written}:
            yield f"{where} {id} has no [name] beside it"


def read_rows(path):
    with open(path, encoding="utf-8") as f:
        lines = [(number, line.rstrip("\n").split("\t")) for number, line in enumerate(f, 1) if line.strip()]
    header = lines[0][1]
    for number, cells in lines[1:]:
        if len(cells) != len(header):
            raise ValueError(f"{path} line {number}: {len(cells)} cells, the header has {len(header)}")
    return [dict(zip(header, cells)) for _, cells in lines[1:]]


def ids(row):
    """The food ids of a row's waiting meal and of what it says the person taught, with where each came from."""
    for part in filter(str.strip, NAME.sub("", row["waiting"]).split(";")):
        yield "waiting", int(part.split()[0])
    for entry in filter(str.strip, NAME.sub("", row["taught"]).split(";")):
        for part in entry.partition("=")[2].split("+"):
            yield "taught", int(part.split()[0])


def main(argv):
    rows, db = read_rows(argv[1]), sqlite3.connect(argv[2])
    names = dict(db.execute("select id, name from food"))
    if argv[3:] == ["--foods"]:
        broken = False
        for number, row in enumerate(rows, 1):
            print(f"{number}. {row['sentence']}")
            for want in specs(row["expect"]):
                count = sum(fits(want, Food(id, name, 0)) for id, name in names.items())
                broken |= count == 0
                print(f"   {count}  {want.text}")
            for where, food in ids(row):
                if food in names:
                    print(f"   {where} {food}: {names[food]}")
            used = {"expect": [id for want in specs(row["expect"]) for id in [want.food] + want.not_foods if id is not None]}
            for where, food in ids(row):
                used.setdefault(where, []).append(food)
            for where, foods in used.items():
                for fault in name_faults(where, row[where], foods, names):
                    broken = True
                    print(f"   {fault}")
        return 1 if broken else 0
    answers = sys.stdin.read().splitlines()
    if len(answers) != len(rows):
        raise ValueError(f"the reader gave {len(answers)} answer lines for {len(rows)} rows")
    passed = 0
    for number, (row, line) in enumerate(zip(rows, answers), 1):
        if line.startswith("!"):
            answer = line[1:]
        else:
            answer = [Food(int(id), names.get(int(id), f"food {id}, not in the database"), float(grams))
                      for id, grams in (part.split(":") for part in line.split("\t") if part)]
        print(f"{number}. {row['sentence']}")
        if not isinstance(answer, str):
            print("   got: " + ("; ".join(f"{food.name} {food.grams:g} g" for food in answer) or "no food"))
        reason = judge_row(row["expect"], answer)
        passed += reason is None
        print("   ok" if reason is None else f"   miss: {reason}")
    print(f"{passed} of {len(rows)}")
    return 0 if passed == len(rows) else 1


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except ValueError as refused:
        sys.exit(f"match.py: {refused}")
