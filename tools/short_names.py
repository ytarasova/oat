"""Writes a short display name for every food in data/foods.tsv, by asking a model once.

Usage: OPENROUTER_API_KEY=... python3 tools/short_names.py data/foods.tsv data/short_names.tsv <model>

The result is a data file: `id`, `short_name`, one row per food. Run by hand when foods are added; rows already in the
output are kept and not asked for again, so a stopped run goes on where it stopped. Only the food table's own names are
sent, which are public; nothing about a person. The key is read from the environment and never printed.
"""
import csv
import json
import os
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor

URL = "https://openrouter.ai/api/v1/chat/completions"
BATCH = 60
MOST_CHARACTERS = 40  # the model is asked for 32; a brand's own name may run a little over
TRIES = 4

INSTRUCTIONS = """You write short display names for foods in a food diary app. You are given names as a food table writes them. For each, write the name a person would use for that food in a diary.

Rules:
- One to four words, at most 32 characters, plain English, sentence case (a capital first letter only, and on brands and proper names).
- Keep what tells the food apart for someone eating it: whole or skim, diet or regular, cooked or raw or dry, fried or boiled or roasted, white or whole wheat, sweetened or unsweetened, the cut of meat, the flavour.
- Drop the table's own qualifiers: enriched, unenriched, with added vitamins, commercially prepared, includes, year round average, all grades, separable lean, NFS, without salt, and the like.
- Keep a brand only when the food is a branded product, and then keep it.
- Say nothing that is not in the given name. No amounts.
- Put the food first when a trait would otherwise hide it; otherwise write it as people say it.

Examples:
Milk, whole, 3.25% milkfat, with added vitamin D -> Whole milk
Milk, nonfat, fluid, with added vitamin A and vitamin D (fat free or skim) -> Skim milk
Cereals, oats, regular and quick, unenriched, cooked with water (includes boiling and microwaving), without salt -> Oatmeal, cooked
Oats -> Oats, dry
Beverages, carbonated, low calorie, cola or pepper-type, with aspartame, contains caffeine -> Diet cola
Beverages, carbonated, cola, regular -> Cola
Bread, white, commercially prepared, toasted -> White toast
Chicken, broilers or fryers, breast, meat only, cooked, roasted -> Roast chicken breast
Egg, whole, cooked, hard-boiled -> Hard-boiled egg
Beverages, coffee, brewed, prepared with tap water -> Coffee
Fast foods, potato, french fried in vegetable oil -> French fries
Pillsbury, Cinnamon Rolls with Icing, refrigerated dough -> Pillsbury cinnamon roll dough

Answer with one entry for every id given, each id once."""

SCHEMA = {
    "type": "json_schema",
    "json_schema": {
        "name": "short_names",
        "strict": True,
        "schema": {
            "type": "object",
            "properties": {
                "names": {
                    "type": "array",
                    "items": {
                        "type": "object",
                        "properties": {"id": {"type": "integer"}, "short": {"type": "string"}},
                        "required": ["id", "short"],
                        "additionalProperties": False,
                    },
                }
            },
            "required": ["names"],
            "additionalProperties": False,
        },
    },
}


def fault(short):
    """Why a short name is refused, or None."""
    if not short or short != short.strip():
        return "empty or padded"
    if len(short) > MOST_CHARACTERS:
        return "too long"
    if any(c in short for c in "\t\n\r"):
        return "holds a tab or a line break"
    return None


def ask(batch, model, key, instructions=INSTRUCTIONS):
    """The short names for one batch, as {id: short}; raises when the answer does not fit."""
    body = {
        "model": model,
        "max_tokens": 4000,
        "provider": {"data_collection": "deny"},
        "response_format": SCHEMA,
        "messages": [
            {"role": "system", "content": instructions},
            {"role": "user", "content": json.dumps([{"id": i, "name": n} for i, n in batch])},
        ],
    }
    request = urllib.request.Request(URL, json.dumps(body).encode(), {"Authorization": "Bearer " + key, "Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=120) as response:
        answer = json.load(response)
    names = json.loads(answer["choices"][0]["message"]["content"])["names"]
    got = {entry["id"]: entry["short"].strip() for entry in names}
    wanted = {i for i, _ in batch}
    if set(got) != wanted or len(names) != len(batch):
        raise ValueError("ids do not match the batch")
    for i, short in got.items():
        why = fault(short)
        if why:
            raise ValueError(f"{i}: {why}: {short!r}")
    return got


APART = """

These foods were all given the same short name. Write a different short name for each, at most 40 characters, adding only what tells it apart from the others in this list: lean only or lean and fat, the trim, the grade, salted, canned or frozen, for babies, the brand. Two foods in the list must never get the same name."""


def apart(foods, done, model, key):
    """Asks again for every group of foods that share a short name, until no two share one or the rounds run out."""
    names = dict(foods)
    for _ in range(TRIES):
        groups = {}
        for i, short in done.items():
            groups.setdefault(short.lower(), []).append(i)
        shared = [ids for ids in groups.values() if len(ids) > 1]
        if not shared:
            break
        print(f"{len(shared)} short names are shared", file=sys.stderr)

        def tell(ids):
            try:
                got = ask([(i, names[i]) for i in ids], model, key, INSTRUCTIONS + APART)
            except Exception:  # asked again on the next round
                return {}
            return got if len({short.lower() for short in got.values()}) == len(ids) else {}

        with ThreadPoolExecutor(max_workers=6) as pool:
            for got in pool.map(tell, [ids[:BATCH] for ids in shared]):
                done.update(got)


def one(batch, model, key):
    last = None
    for _ in range(TRIES):
        try:
            return ask(batch, model, key)
        except Exception as error:  # a refused answer or a failed request: asked again
            last = error
    # Halves find the food a whole batch fails on.
    if len(batch) > 1:
        middle = len(batch) // 2
        return {**one(batch[:middle], model, key), **one(batch[middle:], model, key)}
    print(f"no short name for {batch[0][0]} {batch[0][1]!r}: {last}", file=sys.stderr)
    return {}


def main(argv):
    foods_path, out_path, model = argv[1], argv[2], argv[3]
    key = os.environ.get("OPENROUTER_API_KEY", "").strip()
    if not key:
        sys.exit("no key: set OPENROUTER_API_KEY")
    with open(foods_path, newline="") as file:
        foods = [(int(row["id"]), row["name"]) for row in csv.DictReader(file, delimiter="\t", quoting=csv.QUOTE_NONE)]
    done = {}
    if os.path.exists(out_path):
        with open(out_path, newline="") as file:
            done = {int(row["id"]): row["short_name"] for row in csv.DictReader(file, delimiter="\t", quoting=csv.QUOTE_NONE)}
    left = [food for food in foods if food[0] not in done]
    batches = [left[start:start + BATCH] for start in range(0, len(left), BATCH)]
    with ThreadPoolExecutor(max_workers=6) as pool:
        for got in pool.map(lambda batch: one(batch, model, key), batches):
            done.update(got)
            print(f"{len(done)} of {len(foods)}", file=sys.stderr)
    apart(foods, done, model, key)
    # In the foods file's order, so the file reads beside it and a rerun changes no line it need not.
    with open(out_path, "w", newline="") as file:
        # No quoting: the build reads the file as plain tab-separated lines, and a name holds neither tab nor line break.
        writer = csv.writer(file, delimiter="\t", lineterminator="\n", quoting=csv.QUOTE_NONE, quotechar=None)
        writer.writerow(["id", "short_name"])
        for i, _ in foods:
            if i in done:
                writer.writerow([i, done[i]])
    missing = len(foods) - sum(1 for i, _ in foods if i in done)
    print(f"{len(foods) - missing} of {len(foods)} foods have a short name", file=sys.stderr)
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
