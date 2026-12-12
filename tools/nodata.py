"""Fail when domain data or a layer break is written in Swift. Usage: nodata.py [repo root]

Foods, nutrients, trackers, units and limits belong in data/ and the database built from it, not in Oat/*.swift.
This reads the names at run time from data/*.tsv and scans every Swift file under Oat/ (the top-level files too)
line by line. It does not parse Swift: a small scanner splits each line into code (comments cut, string contents
blanked, code inside \\( ) of a string kept as code), the string literals (a line of a triple-quoted block is one
literal), and the trailing // comment. Block comments (/* */) are skipped across lines.

Each finding is printed as `path:line: <what is wrong, the word or number matched, and the data file it belongs in>`
with the source line indented beneath. A failing run ends with the number of findings and a pointer to data/README.md.

Data rules:
  name    a nutrient key as a word in code or a literal; a key or a name as a word inside a literal; a literal that
          equals a nutrient's Apple Health type
  unit    a literal that equals a unit or an Apple Health unit from nutrients.tsv or food_amount_unit; a unit of two or more characters
          ("mg", "kcal") as a bare Swift identifier; the word "grams" in code or a literal
  group   a literal that equals a group name
  colour  a literal that equals a colour name from nutrients.tsv
  measure a literal that equals a measure word (ignoring case): the first word after the leading quantity of a name
          in portions.tsv, kept when it starts MEASURE_USES or more names ("1 cup", "2 tbsp", "1 slice")
  food    a literal that equals a food name or its first comma-separated part, ignoring case, after leading list
          marks ("- ", "* ", "1. ") and trailing "," ";" "." ":" are cut. The only fuzziness: a trailing "s" more or
          less ("Banana" for "Bananas"). Each line of a triple-quoted block is read the same way. A food's one-word
          name or first part ("oats", "banana") as a bare Swift identifier, ignoring case, is a finding too.
  number  a number in code (2000, 2_000, 2.3e3) that equals a numeric value of settings.tsv or a default target in
          nutrients.tsv

How a limit is told from a layout number: a number that equals one of those values is a finding, unless the line is
in Oat/Theme.swift, or it sits in the arguments of `.frame(...)` or `.padding(...)` or after `spacing:`. Other numbers
on the same line still count. Any other true false positive (a data rule on a line that is not data, such as Swift's
`Date` that matches the food Dates) is silenced only by a trailing `// nodata: <reason>` comment on that line. The
marker silences every data finding on its line, so each marked line is printed on an `allowed:` line each run with its
reason and the words or numbers it silences ("silences: ..."); a second thing slipped onto a marked line shows there.
The marker never silences a layer rule: a marked line is still checked for layer breaks.

What the rules cannot see: a food or measure word inside a longer sentence ("add some oats"), because they compare a
whole literal (or one whole line of a block); a name built from parts at run time; a bare measure size such as
`let cup = 240.0` (no rule knows measure sizes); a measure word that is not in the data; a measure word as an
identifier (`case cup`), because the data's measure words include everyday words ("small", "large", "can") that code
uses rightly; the one-letter unit `g` as an identifier, which cannot be told from a variable name; layout arguments
that continue on the next line.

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
THEME = "Oat/Theme.swift"
API_NAMES = ["Date", "date", "popover"]  # exactly these words, written as identifiers
# name -> (what, why, the one file it covers, or None for every file)
EXCEPTIONS = {
    "grams-name": ("the field and parameter name `grams`",
                   "the stored meal shape and the model name the amount in grams, and renaming it would change the stored shape of meals already logged; the label a person sees is the food_amount_unit row",
                   None),
    "api-names": ("Swift and SwiftUI names that equal a food's name, as identifiers only (%s)" % ", ".join("`%s`" % w for w in API_NAMES),
                  "Swift's Date type, the date of Calendar.date and DatePicker, and SwiftUI's popover are not foods; a string literal with one of these words is still checked",
                  None),
    "bar-colours": ("the bar colour names in " + THEME,
                    "design tokens from DESIGN.md; which tracker has which colour is data",
                    THEME),
}
DECLARATION = re.compile(r"^(?:@\w+\s+)*(?:(?:final|public|private|internal|fileprivate)\s+)*(?:struct|class|enum|actor|protocol)\s+(\w+)")
IMPORT = re.compile(r"\bimport\s+(?:(?:typealias|struct|class|enum|protocol|let|var|func)\s+)?(\w+)")
NUMBER = re.compile(r"(?<![\w.])\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d+)?(?![\w.])")
LAYOUT_CALL = re.compile(r"\.(?:frame|padding)\s*\(")
LIST_MARK = re.compile(r"^(?:\d+[.)]|[-*•+])\s+")


MESSAGES = {
    "name": "{m} is a nutrient's {kind}. Keys and names come from data/nutrients.tsv; read it from the tracker instead of writing it here.",
    "unit": "{m} is a unit. Units come from the unit column of data/nutrients.tsv and the food_amount_unit row of data/settings.tsv; read it from the tracker or the setting instead of writing it here.",
    "group": "{m} is a nutrient group. Groups come from the group column of data/nutrients.tsv; read it from the tracker instead of writing it here.",
    "colour": "{m} is a bar colour name. Colours come from the colour column of data/nutrients.tsv; read it from the tracker instead of writing it here.",
    "measure": "{m} is a household measure. Measures come from the portion names in data/portions.tsv; read them from the food's portions instead of writing one here.",
    "food": "{m} is a food's name. Foods come from data/foods.tsv; read the name from the food store instead of writing it here.",
    "number": "{m} equals {owners}. Limits and targets live in data/settings.tsv and data/nutrients.tsv; read the number from there instead of writing it here.",
    "layer-views": "Oat/Views may not import or name {m}. Database and store code belongs in Oat/Persistence and Oat/Services; Oat/Screens hands the view what it shows.",
    "layer-ui": "Oat/{folder} may not import {m}. Drawing code belongs in Oat/Views and Oat/Theme.swift; keep this folder free of UI.",
    "layer-model": "Oat/Model may not import {m}; it imports only Foundation. Code that needs {m} belongs in Oat/Persistence, Oat/Services, Oat/Screens or Oat/Views.",
}


def variants(s):
    """The word, with a trailing s added or cut: the only fuzziness of the food rule."""
    return {s, s + "s", s[:-1] if s.endswith("s") else s}


def excused(key, rel):
    path = EXCEPTIONS[key][2]
    return path is None or path == rel


def table(path):
    with open(path, encoding="utf-8") as f:
        lines = [l.rstrip("\n").split("\t") for l in f if l.strip()]
    # A row that stops early (an empty last cell with no tab after it) has empty cells, as build_db.py reads it.
    return [dict(zip(lines[0], row + [""] * (len(lines[0]) - len(row)))) for row in lines[1:]]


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
    key_patterns = [(word(r["key"]), "key") for r in nutrients]
    name_patterns = [(word(r["name"], re.I), "name") for r in nutrients]
    units = {r["unit"] for r in nutrients} | {settings["food_amount_unit"]} | {r["health_unit"] for r in nutrients if r.get("health_unit")}
    health_types = {r["health_type"] for r in nutrients if r.get("health_type")}
    groups = {r["group"].lower() for r in nutrients}
    colours = {r["colour"].lower() for r in nutrients if r["colour"]}
    food_names = set()
    for r in foods:
        food_names |= {tidy(r["name"]), tidy(r["name"].split(",")[0])}
    food_names.discard("")
    food_words = {f for f in food_names if f.isalpha()}  # one-word names and first parts, the ones an identifier can be
    # The names a person reads are food names too, as text; they are everyday words, so not as identifiers.
    short_names = os.path.join(root, "data", "short_names.tsv")
    food_names |= {tidy(r["short_name"]) for r in (table(short_names) if os.path.exists(short_names) else [])} - {""}
    measures = collections.Counter()
    portions = os.path.join(root, "data", "portions.tsv")
    for r in table(portions) if os.path.exists(portions) else []:
        m = re.match(r"[\d./ ]+\s*([a-zA-Z]+)", r["name"])
        if m:
            measures[m.group(1).lower()] += 1
    measures = {w for w, uses in measures.items() if uses >= MEASURE_USES}
    owners = collections.defaultdict(list)  # number -> what in the data it equals
    for key, value in settings.items():
        try:
            owners[float(value)].append("the setting `%s` in data/settings.tsv" % key)
        except ValueError:
            pass
    for r in nutrients:  # make data has already checked every target is a number
        owners[float(r["target"])].append("the default target of %s in data/nutrients.tsv" % r["name"])
    grams = word("grams")

    files = {rel: read_lines(full) for rel, full in swift_files(root)}
    layer_types = set()
    for rel, lines in files.items():
        if rel.startswith(("Oat/Persistence/", "Oat/Services/")):
            layer_types |= {m.group(1) for m in (DECLARATION.match(l) for l in lines) if m}
    view_words = [(t, word(t)) for t in sorted(layer_types) + ["ModelContext", "modelContext", "ModelContainer"]]

    found, silenced = [], []
    for rel, lines in files.items():
        folder = rel.split("/")[1] if rel.count("/") > 1 else ""
        for n, raw, code, literals, comment in scan(lines):
            data_hits, layer_hits = [], []  # (shown word or number, message)

            def hit(rule, shown, **more):
                data_hits.append((shown, MESSAGES[rule].format(m=shown, **more)))

            text = [s.strip() for s in literals]
            idents = re.findall(r"\b[^\W\d]\w*", code)
            for k, kind in key_patterns + name_patterns:
                m = (k.search(code) if kind == "key" else None) or next((x for x in map(k.search, literals) if x), None)
                if m:
                    hit("name", '"%s"' % m.group(0), kind=kind)
                    break
            shown = next((s for s in text if s in health_types), None)
            if shown:
                hit("name", '"%s"' % shown, kind="Apple Health type")
            shown = next((s for s in text if s in units), None) or next((i for i in idents if i in units and len(i) > 1), None)
            if not shown and not excused("grams-name", rel) and grams.search(code):
                shown = "grams"
            if not shown and any(grams.search(s) for s in literals):
                shown = "grams"
            if shown:
                hit("unit", '"%s"' % shown)
            shown = next((s for s in text if s.lower() in groups), None)
            if shown:
                hit("group", '"%s"' % shown)
            shown = next((s for s in text if s.lower() in colours), None)
            if shown and not excused("bar-colours", rel):
                hit("colour", '"%s"' % shown)
            shown = next((s for s in text if s.lower() in measures), None)
            if shown:
                hit("measure", '"%s"' % shown)
            shown = next((s for s in literals if tidy(s) and variants(tidy(s)) & food_names), None) \
                or next((i for i in idents if variants(i.lower()) & food_words
                         and not (i in API_NAMES and excused("api-names", rel))), None)
            if shown:
                hit("food", '"%s"' % shown.strip())
            if rel != THEME:
                for m in NUMBER.findall(without_layout(code)):
                    if float(m.replace("_", "")) in owners:
                        hit("number", m, owners="; ".join(owners[float(m.replace("_", ""))][:3]))
                        break
            imports = IMPORT.findall(code)
            if folder == "Views":
                bad = (set(imports) & {"SwiftData", "SQLite3"}) | ({"@Query"} if "@Query" in code else set()) \
                    | {name for name, w in view_words if w.search(code)}
                for name in sorted(bad)[:1]:
                    layer_hits.append(MESSAGES["layer-views"].format(m='"%s"' % name))
            if folder in ("Persistence", "Services", "Screens"):
                for name in sorted(set(imports) & {"SwiftUI", "UIKit"})[:1]:
                    layer_hits.append(MESSAGES["layer-ui"].format(m='"%s"' % name, folder=folder))
            if folder == "Model":
                for name in sorted(set(imports) - {"Foundation"})[:1]:
                    layer_hits.append(MESSAGES["layer-model"].format(m='"%s"' % name))
            marked = MARKER.match(comment)
            if marked:
                shown = ", ".join(dict.fromkeys(s for s, _ in data_hits)) or "nothing"
                silenced.append("allowed: %s:%d: %s (silences: %s)" % (rel, n, marked.group(1).strip(), shown))
                data_hits = []
            for _, message in data_hits:
                found.append("%s:%d: %s\n    %s" % (rel, n, message, raw.strip()))
            for message in layer_hits:
                found.append("%s:%d: %s\n    %s" % (rel, n, message, raw.strip()))
    for what, why, _ in EXCEPTIONS.values():
        print("allowed: %s: %s" % (what, why))
    for line in silenced + found:
        print(line)
    if found:
        print("%d finding%s. data/README.md explains where each kind of data lives." % (len(found), "" if len(found) == 1 else "s"))
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
