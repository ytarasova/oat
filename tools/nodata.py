"""Fail when domain data or a layer break is written in Swift. Usage: nodata.py [repo root]

Foods, nutrients, trackers, units and limits belong in data/ and the database built from it, not in Oat/*.swift.
This reads the names at run time from data/*.tsv and scans every Swift file under Oat/ line by line. It does not
parse Swift: a line is split into code (comments cut, string contents blanked) and its string literals.

Data rules, each finding is printed as `path:line: rule: text`:
  name    a nutrient key as a word in code or a literal; a key or a name as a word inside a literal
  unit    a literal that equals a unit from nutrients.tsv or food_amount_unit; the word "grams" in code or a literal
  group   a literal that equals a group name
  colour  a literal that equals a colour name from nutrients.tsv
  food    a literal that equals a food name or its first comma-separated part (case does not matter)
  measure a literal that equals a measure word (ignoring case): the first word after the leading quantity of a name
          in portions.tsv, kept when it starts MEASURE_USES or more names ("1 cup", "2 tbsp", "1 slice")
  number  a number in code that equals a numeric value of settings.tsv or a default target in nutrients.tsv

How a limit is told from a layout number: a number that equals one of those values is a finding, unless the line is
in Oat/Theme.swift or the line contains `.frame`, `.padding` or `spacing:`. Nothing else is skipped. Any other true
false positive (a rule on a line that is not data) is silenced only by a trailing `// nodata: <reason>` on that line;
every such line is printed on an `allowed:` line each run, with its reason.

What the food rule cannot see: a food word inside a longer sentence ("add some oats"), because it compares a whole
literal, or one whole line of a triple-quoted block, with a food name. It also sees nothing in a name built from parts
at run time. The measure rule has the same limit: only a literal that is the measure word alone.

Layer rules (the Views know no store, service or database; the other layers know no SwiftUI):
  layer   Oat/Views imports SwiftData, uses @Query or names a type declared in Oat/Persistence or Oat/Services;
          Oat/Model, Oat/Persistence, Oat/Services and Oat/Screens import SwiftUI; Oat/Model imports SwiftData.

Exceptions: the three in ALLOWED. Each is printed on an `allowed:` line every run.
Known ceiling: block comments (/* */) are not recognised; a literal may not span lines except in triple quotes.
"""
import collections
import os
import re
import sys

MEASURE_USES = 100  # a word is a measure when it starts this many portion names in portions.tsv
MARKER = re.compile(r"//\s*nodata:\s*(\S.*)$")

ALLOWED = [
    ("the field and parameter name `grams`",
     "the stored meal shape and the model name the amount in grams; the label a person sees is the food_amount_unit row"),
    ("the prompt text in Oat/Services/MealReader.swift",
     "it tells the on-device model to answer in grams; that reader is deleted in the next plan and this goes with it"),
    ("the bar colour names in Oat/Theme.swift",
     "design tokens from DESIGN.md; which tracker has which colour is data"),
]
READER = "Oat/Services/MealReader.swift"
THEME = "Oat/Theme.swift"
LAYOUT = re.compile(r"\.frame|\.padding|spacing:")
LITERAL = re.compile(r'"(?:[^"\\]|\\.)*"|//.*')
DECLARATION = re.compile(r"^(?:@\w+\s+)*(?:(?:final|public|private|internal|fileprivate)\s+)*(?:struct|class|enum|actor|protocol)\s+(\w+)")


def table(path):
    with open(path, encoding="utf-8") as f:
        lines = [l.rstrip("\n").split("\t") for l in f if l.strip()]
    return [dict(zip(lines[0], row)) for row in lines[1:]]


def word(text):
    return re.compile(r"(?<![\w])" + re.escape(text) + r"(?![\w])")


def without_interpolation(text):
    """Cut `\\( ... )` out of a literal: it is code, not text."""
    out, depth, i = "", 0, 0
    while i < len(text):
        if depth == 0 and text.startswith("\\(", i):
            depth, i = 1, i + 2
            continue
        if depth:
            depth += {"(": 1, ")": -1}.get(text[i], 0)
        else:
            out += text[i]
        i += 1
    return out


def split(lines):
    """Yield (number, raw, code, literals). Code has comments cut and string contents blanked."""
    in_block = False
    for n, raw in enumerate(lines, 1):
        if '"""' in raw:
            in_block = not in_block if raw.count('"""') == 1 else in_block
            yield n, raw, "", [raw.replace('"""', "").strip()]
        elif in_block:
            yield n, raw, "", [raw.strip()]
        else:
            literals = []

            def take(m):
                if m.group(0).startswith("//"):
                    return ""
                literals.append(without_interpolation(m.group(0)[1:-1]))
                return '""'
            yield n, raw, LITERAL.sub(take, raw), literals


def swift_files(root):
    for folder, _, names in os.walk(os.path.join(root, "Oat")):
        for name in sorted(names):
            if name.endswith(".swift"):
                full = os.path.join(folder, name)
                yield os.path.relpath(full, root).replace(os.sep, "/"), full


def read_lines(full):
    with open(full, encoding="utf-8") as f:
        return f.read().splitlines()


def main(root):
    nutrients = table(os.path.join(root, "data", "nutrients.tsv"))
    foods = table(os.path.join(root, "data", "foods.tsv"))
    settings = {r["key"]: r["value"] for r in table(os.path.join(root, "data", "settings.tsv"))}
    keys = [word(r["key"]) for r in nutrients]
    names = [re.compile(r"(?<![\w])" + re.escape(r["name"]) + r"(?![\w])", re.I) for r in nutrients]
    units = {r["unit"] for r in nutrients} | {settings["food_amount_unit"]}
    groups = {r["group"].lower() for r in nutrients}
    colours = {r["colour"].lower() for r in nutrients if r["colour"]}
    food_names = set()
    for r in foods:
        food_names.add(r["name"].strip().lower())
        food_names.add(r["name"].split(",")[0].strip().lower())
    measures = collections.Counter()
    portions = os.path.join(root, "data", "portions.tsv")
    for r in table(portions) if os.path.exists(portions) else []:
        m = re.match(r"[\d./ ]+\s*([a-zA-Z]+)", r["name"])
        if m:
            measures[m.group(1).lower()] += 1
    measures = {w for w, uses in measures.items() if uses >= MEASURE_USES}
    limits = set()
    for value in list(settings.values()) + [r["target"] for r in nutrients]:
        try:
            limits.add(float(value))
        except ValueError:
            pass
    grams = word("grams")
    number = re.compile(r"(?<![\w.])\d+(?:\.\d+)?(?![\w.])")

    files = {rel: read_lines(full) for rel, full in swift_files(root)}
    layer_types = set()
    for rel, lines in files.items():
        if rel.startswith(("Oat/Persistence/", "Oat/Services/")):
            layer_types |= {m.group(1) for m in (DECLARATION.match(l) for l in lines) if m}
    type_words = [word(t) for t in sorted(layer_types)]

    found, silenced = [], []
    for rel, lines in files.items():
        folder = rel.split("/")[1] if rel.count("/") > 1 else ""
        for n, raw, code, literals in split(lines):
            marked = MARKER.search(raw)
            if marked:
                silenced.append("allowed: %s:%d: %s" % (rel, n, marked.group(1).strip()))
                continue
            def hit(rule):
                found.append("%s:%d: %s: %s" % (rel, n, rule, raw.strip()))

            if any(k.search(code) for k in keys) or any(k.search(s) for k in keys for s in literals) \
                    or any(k.search(s) for k in names for s in literals):
                hit("name")
            text = [s.strip() for s in literals]
            if any(s in units for s in text):
                hit("unit")
            elif rel != READER and any(grams.search(s) for s in literals):  # only literals: `grams` in code is the allowed name
                hit("unit")
            if any(s.lower() in groups for s in text):
                hit("group")
            if rel != THEME and any(s.lower() in colours for s in text):
                hit("colour")
            if any(s.lower() in measures for s in text):
                hit("measure")
            if any(s.lower() in food_names for s in text if s):
                hit("food")
            if rel != THEME and not LAYOUT.search(code) and any(float(m) in limits for m in number.findall(code)):
                hit("number")
            imports = re.findall(r"^\s*import\s+(\w+)", code)
            if folder == "Views" and ("SwiftData" in imports or "@Query" in code or any(t.search(code) for t in type_words)):
                hit("layer")
            if folder in ("Model", "Persistence", "Services", "Screens") and "SwiftUI" in imports:
                hit("layer")
            if folder == "Model" and "SwiftData" in imports:
                hit("layer")
    for what, why in ALLOWED:
        print("allowed: %s: %s" % (what, why))
    for line in silenced + found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
