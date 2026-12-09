"""Judges a meal reader's answers against data/match.tsv; data/README.md says what its columns hold.

    match.py <match.tsv> <oat.sqlite>          reads one answer per row on stdin (what tools/match-check prints),
                                               prints each row with ok or miss, then "N of M"; exits 1 on any miss
    match.py <match.tsv> <oat.sqlite> --foods  prints, for each food a row expects, how many database foods it accepts

This is only a yardstick for the reader: nothing here ships in the app.
"""
import re
import sqlite3
import sys
from collections import namedtuple

Want = namedtuple("Want", "text must never food low high optional")
Food = namedtuple("Food", "id name grams")


def words(name):
    """The whole words of a food's name, lower case. No stemming and no synonyms, so the check stays dumb."""
    return set(re.findall(r"[^\W_]+", name.lower()))


def wants(cell):
    """The foods one `expect` cell asks for, in its order."""
    found = []
    for text in (part.strip() for part in cell.split(";")):
        if not text:
            continue
        must, never, food, low, high, optional = [], [], None, None, None, False
        for token in text.split():
            if token == "?":
                optional = True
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
        found.append(Want(text, must, never, food, low, high, optional))
    return found


def fits(want, food):
    name = words(food.name)
    return (want.food is None or want.food == food.id) and set(want.must) <= name and not set(want.never) & name


def judge(wanted, answer):
    """None when the answer is what the row accepts, else the reason it is not. An answer is the foods the reader
    gave, or the reader's own reason for giving none."""
    if isinstance(answer, str):
        return answer
    left = list(answer)
    for want in wanted:
        # ponytail: the first food that fits is taken; rows whose foods could fit each other's words would need a matching.
        food = next((food for food in left if fits(want, food)), None)
        if food is None:
            if want.optional:
                continue
            return f"nothing came back for {want.text}"
        left.remove(food)
        if not want.low <= food.grams <= want.high:
            wanted_grams = f"{want.low:g}" if want.low == want.high else f"{want.low:g} to {want.high:g}"
            return f"{food.name} is {food.grams:g} g, not {wanted_grams}"
    if left:
        return "extra food: " + "; ".join(food.name for food in left)
    return None


def read_rows(path):
    with open(path, encoding="utf-8") as f:
        lines = [line.rstrip("\n") for line in f if line.strip()]
    header = lines[0].split("\t")
    return [dict(zip(header, line.split("\t"))) for line in lines[1:]]


def ids(row):
    """The food ids of a row's waiting meal and of what it says the person taught, with where each came from."""
    for part in filter(str.strip, row.get("waiting", "").split(";")):
        yield "waiting", int(part.split()[0])
    for entry in filter(str.strip, row.get("taught", "").split(";")):
        for part in entry.partition("=")[2].split("+"):
            yield "taught", int(part.split()[0])


def main(argv):
    rows, db = read_rows(argv[1]), sqlite3.connect(argv[2])
    names = dict(db.execute("select id, name from food"))
    if argv[3:] == ["--foods"]:
        broken = False
        for number, row in enumerate(rows, 1):
            print(f"{number}. {row['sentence']}")
            for want in wants(row["expect"]):
                print(f"   {sum(fits(want, Food(id, name, 0)) for id, name in names.items())}  {want.text}")
            for where, food in ids(row):
                broken |= food not in names
                print(f"   {where} {food}: {names[food]}" if food in names else f"   {where} {food} is not in the database")
        return 1 if broken else 0
    answers = sys.stdin.read().splitlines()
    passed = 0
    for number, row in enumerate(rows, 1):
        line = answers[number - 1] if number <= len(answers) else "!the reader gave no answer"
        if line.startswith("!"):
            answer = line[1:]
        else:
            answer = [Food(int(id), names.get(int(id), f"food {id}, not in the database"), float(grams))
                      for id, grams in (part.split(":") for part in line.split("\t") if part)]
        print(f"{number}. {row['sentence']}")
        if not isinstance(answer, str):
            print("   got: " + ("; ".join(f"{food.name} {food.grams:g} g" for food in answer) or "no food"))
        reason = judge(wants(row["expect"]), answer)
        passed += reason is None
        print("   ok" if reason is None else f"   miss: {reason}")
    print(f"{passed} of {len(rows)}")
    return 0 if passed == len(rows) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
