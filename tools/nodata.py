"""Fail when domain data or a layer break is written in Swift. Usage: nodata.py [repo root]

Foods, nutrients, trackers, units and limits belong in data/ and the database built from it, not in Oat/*.swift.
This reads the names at run time from data/*.tsv and scans every Swift file under Oat/ (the top-level files too)
line by line. It does not parse Swift: a small scanner splits each line into code (comments cut, string contents
blanked, code inside \\( ) of a string kept as code), the string literals (a line of a triple-quoted block is one
literal), and the trailing // comment. Block comments (/* */) are skipped across lines.

Data rules, each finding is printed as `path:line: rule: text`:
  name    a nutrient key as a word in code or a literal; a key or a name as a word inside a literal
  unit    a literal that equals a unit from nutrients.tsv or food_amount_unit; the word "grams" in code or a literal
  group   a literal that equals a group name
  colour  a literal that equals a colour name from nutrients.tsv
  measure a literal that equals a measure word (ignoring case): the first word after the leading quantity of a name
          in portions.tsv, kept when it starts MEASURE_USES or more names ("1 cup", "2 tbsp", "1 slice")
  food    a literal that equals a food name or its first comma-separated part, ignoring case, after leading list
          marks ("- ", "* ", "1. ") and trailing "," ";" "." ":" are cut. The only fuzziness: a trailing "s" more or
          less ("Banana" for "Bananas"). Each line of a triple-quoted block is read the same way.
  number  a number in code (2000, 2_000, 2.3e3) that equals a numeric value of settings.tsv or a default target in
          nutrients.tsv

How a limit is told from a layout number: a number that equals one of those values is a finding, unless the line is
in Oat/Theme.swift, or it sits in the arguments of `.frame(...)` or `.padding(...)` or after `spacing:`. Other numbers
on the same line still count. Any other true false positive (a rule on a line that is not data) is silenced only by a
trailing `// nodata: <reason>` comment on that line; every such line is printed on an `allowed:` line each run.

What the rules cannot see: a food or measure word inside a longer sentence ("add some oats"), because they compare a
whole literal (or one whole line of a block); a name built from parts at run time; a bare measure size such as
`let cup = 240.0` (no rule knows measure sizes); a measure word that is not in the data; layout arguments that
continue on the next line.

Layer rules (the Views know no store, service or database; the other layers know no SwiftUI):
  layer   Oat/Views imports SwiftData or SQLite3, uses @Query, ModelContext, modelContext, ModelContainer, or names a
          type declared in Oat/Persistence or Oat/Services; Oat/Persistence, Oat/Services and Oat/Screens import
          SwiftUI or UIKit; Oat/Model imports anything but Foundation.

Exceptions: the entries of EXCEPTIONS. The rules ask `excused`, the printer prints the same table, so they cannot
drift. Theme.swift is excused only for the bar colour names and for layout numbers; every other rule applies to it.
"""
import collections
import os
import re
import sys

MEASURE_USES = 100  # a word is a measure when it starts this many portion names in portions.tsv
MARKER = re.compile(r"^//\s*nodata:\s*(\S.*)$")
READER = "Oat/Services/MealReader.swift"
THEME = "Oat/Theme.swift"
# name -> (what, why, the one file it covers, or None for every file)
EXCEPTIONS = {
    "grams-name": ("the field and parameter name `grams`",
                   "the stored meal shape and the model name the amount in grams; the label a person sees is the food_amount_unit row",
                   None),
    "reader-prompt": ("the prompt text in " + READER,
                      "it tells the on-device model to answer in grams; that reader is deleted in the next plan and this goes with it",
                      READER),
    "bar-colours": ("the bar colour names in " + THEME,
                    "design tokens from DESIGN.md; which tracker has which colour is data",
                    THEME),
}
DECLARATION = re.compile(r"^(?:@\w+\s+)*(?:(?:final|public|private|internal|fileprivate)\s+)*(?:struct|class|enum|actor|protocol)\s+(\w+)")
IMPORT = re.compile(r"\bimport\s+(?:(?:typealias|struct|class|enum|protocol|let|var|func)\s+)?(\w+)")
NUMBER = re.compile(r"(?<![\w.])\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d+)?(?![\w.])")
LAYOUT_CALL = re.compile(r"\.(?:frame|padding)\s*\(")
LIST_MARK = re.compile(r"^(?:\d+[.)]|[-*•+])\s+")


def excused(key, rel):
    path = EXCEPTIONS[key][2]
    return path is None or path == rel


def table(path):
    with open(path, encoding="utf-8") as f:
        lines = [l.rstrip("\n").split("\t") for l in f if l.strip()]
    return [dict(zip(lines[0], row)) for row in lines[1:]]


def word(text, flags=0):
    return re.compile(r"(?<![\w])" + re.escape(text) + r"(?![\w])", flags)


def read_string(raw, i, closing):
    """Read from i to the closing quote. Return (text, code inside \\( ), next index, closed)."""
    text, inner = "", ""
    while i < len(raw):
        if raw.startswith(closing, i):
            return text, inner, i + len(closing), True
        if raw.startswith("\\(", i):
            depth, j = 1, i + 2
            while j < len(raw) and depth:
                depth += (raw[j] == "(") - (raw[j] == ")")
                j += 1
            inner += " " + raw[i + 2:j - 1] + " "
            i = j
        elif raw[i] == "\\":
            text, i = text + raw[i:i + 2], i + 2
        else:
            text, i = text + raw[i], i + 1
    return text, inner, i, False


def inner_code(inner, literals):
    """Scan code from inside \\( ) as code: its own strings join the literals. Return its code."""
    if not inner:
        return ""
    _, _, code, inner_literals, _ = next(scan([inner]))
    literals.extend(inner_literals)
    return code


def scan(lines):
    """Yield (number, raw line, code, literals, trailing comment)."""
    in_comment = in_triple = False
    for n, raw in enumerate(lines, 1):
        code, literals, comment, i = [], [], "", 0
        while i < len(raw):
            if in_comment:
                j = raw.find("*/", i)
                if j < 0:
                    break
                in_comment, i = False, j + 2
            elif in_triple:
                text, inner, i, closed = read_string(raw, i, '"""')
                literals.append(text)
                code.append(inner_code(inner, literals))
                in_triple = not closed
            elif raw.startswith("/*", i):
                in_comment, i = True, i + 2
            elif raw.startswith("//", i):
                comment = raw[i:]
                break
            elif raw.startswith('"""', i):
                in_triple, i = True, i + 3
            elif raw[i] == '"':
                text, inner, i, _ = read_string(raw, i + 1, '"')
                literals.append(text)
                code.append('""' + inner_code(inner, literals))
            else:
                code.append(raw[i])
                i += 1
        yield n, raw, "".join(code), literals, comment


def without_layout(code):
    """Cut the arguments of .frame(...) and .padding(...) and the value after spacing: out of a line of code."""
    while True:
        m = LAYOUT_CALL.search(code)
        if not m:
            break
        depth, j = 1, m.end()
        while j < len(code) and depth:
            depth += (code[j] == "(") - (code[j] == ")")
            j += 1
        code = code[:m.start()] + code[j:]
    return re.sub(r"spacing:\s*[^,)]*", "", code)


def tidy(text):
    """A literal as the food rule reads it: lower case, list mark and trailing punctuation cut."""
    return LIST_MARK.sub("", text.strip().lower()).rstrip(" ,;.:")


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
    names = [word(r["name"], re.I) for r in nutrients]
    units = {r["unit"] for r in nutrients} | {settings["food_amount_unit"]}
    groups = {r["group"].lower() for r in nutrients}
    colours = {r["colour"].lower() for r in nutrients if r["colour"]}
    food_names = set()
    for r in foods:
        food_names |= {tidy(r["name"]), tidy(r["name"].split(",")[0])}
    food_names.discard("")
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

    files = {rel: read_lines(full) for rel, full in swift_files(root)}
    layer_types = set()
    for rel, lines in files.items():
        if rel.startswith(("Oat/Persistence/", "Oat/Services/")):
            layer_types |= {m.group(1) for m in (DECLARATION.match(l) for l in lines) if m}
    view_words = [word(t) for t in sorted(layer_types) + ["ModelContext", "modelContext", "ModelContainer"]]

    found, silenced = [], []
    for rel, lines in files.items():
        folder = rel.split("/")[1] if rel.count("/") > 1 else ""
        for n, raw, code, literals, comment in scan(lines):
            marked = MARKER.match(comment)
            if marked:
                silenced.append("allowed: %s:%d: %s" % (rel, n, marked.group(1).strip()))
                continue

            def hit(rule):
                found.append("%s:%d: %s: %s" % (rel, n, rule, raw.strip()))

            text = [s.strip() for s in literals]
            if any(k.search(code) for k in keys) or any(k.search(s) for k in keys + names for s in literals):
                hit("name")
            if any(s in units for s in text) \
                    or (not excused("grams-name", rel) and grams.search(code)) \
                    or (not excused("reader-prompt", rel) and any(grams.search(s) for s in literals)):
                hit("unit")
            if any(s.lower() in groups for s in text):
                hit("group")
            if not excused("bar-colours", rel) and any(s.lower() in colours for s in text):
                hit("colour")
            if any(s.lower() in measures for s in text):
                hit("measure")
            for s in map(tidy, literals):
                if s and ({s, s + "s", s[:-1] if s.endswith("s") else s} & food_names):
                    hit("food")
                    break
            if rel != THEME and any(float(m.replace("_", "")) in limits for m in NUMBER.findall(without_layout(code))):
                hit("number")
            imports = IMPORT.findall(code)
            if folder == "Views" and (set(imports) & {"SwiftData", "SQLite3"} or "@Query" in code
                                      or any(t.search(code) for t in view_words)):
                hit("layer")
            if folder in ("Persistence", "Services", "Screens") and set(imports) & {"SwiftUI", "UIKit"}:
                hit("layer")
            if folder == "Model" and set(imports) - {"Foundation"}:
                hit("layer")
    for what, why, _ in EXCEPTIONS.values():
        print("allowed: %s: %s" % (what, why))
    for line in silenced + found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
