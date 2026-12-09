# Plan: Type a meal, see the day's nutrition

From spec: `docs/superpowers/specs/2026-12-09-type-a-meal-design.md`.

Three stacked PRs. Each ends with `make design`, `make build`, `make test`
green, a secret scan, and its evidence in the PR body.

## Measured before planning (2026-12-09)

- The on-device model is available on the owner's Mac. Given "a bowl of oats
  with milk" it returned oats 100 g and milk 200 g; given "asdf" it returned
  no items. Amounts are rough: "two eggs" came back as 150 g.
- USDA SR Legacy downloads from
  `https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_csv_2018-04.zip`
  (6 MB). 7,793 foods. Foods with a value, worst first: vitamin K 5,054,
  vitamin D 5,185, vitamin E 5,580, sugars 6,007, folate 6,482; every other
  tracked nutrient is above 6,900.
- Matching by words alone is not good enough: "milk" ranks dried buttermilk
  first, "apple" ranks apple juice first. So the food data returns a
  shortlist and the model picks from it.

## Changes to the spec these findings force

- SR Legacy only. Foundation Foods adds a few hundred foods in a different
  shape and is left for later.
- The data ships as a tab-separated file read into memory, not SQLite. 7,793
  rows need no index, and a text file diffs in review.
- The model does not pick the food. Tried on twenty meals, its pick from a
  list was worse than ranking the USDA names by rule, and twice as slow. The
  model names the food; the food data ranks and takes the first; the next
  three are always offered.

## PR 1: food data and nutrition

- `tools/build_foods.py`: USDA CSV folder in, `Oat/foods.tsv` out. One row
  per food: id, name, 21 values per 100 g, empty when unknown.
- `Makefile`: `foods` (download, build the file), `test`.
- `Oat/Nutrient.swift`: the 21 nutrients with unit, daily reference, kind
  (get enough, reference, stay under) and group.
- `Oat/FoodData.swift`: loads the file; nutrition of a food at an amount; a
  sum that remembers which nutrients had a missing value.
- `OatTests/`: the file's columns match the nutrient list; doubling grams
  doubles every nutrient; a missing value makes the sum "at least".
- `project.yml`: test target. `.github/workflows/ci.yml`: `make test`.

## PR 2: meal reader

- `Oat/FoodData.swift`: `search`, a shortlist for a food phrase.
- `Oat/MealReader.swift`: text to proposed meal. The model reads food
  phrases and grams; `search` finds each food. Results: a proposed meal,
  nothing found, or model unavailable with the reason.
- Tests on everything after the model, fed recorded model output.
- `tools/match-check` and `make match`: the twenty-meal table for the PR
  body, run on the owner's Mac.

## PR 3: meal log and the day screen

- `Oat/MealLog.swift`: SwiftData model, today's meals, totals, delete, undo.
- `Oat/DayView.swift`, `Oat/ProposalView.swift`, `Oat/Theme.swift`,
  `DESIGN.md`: nutrient overview, proposed entry, input bar states, undo
  bar. The "calories left" card goes.
- `OatUITests/`: types a meal, confirms, deletes, undoes, and saves a
  screenshot per step. With no model (CI) it checks the unavailable message
  and skips the rest.
- `Makefile`: `shots` runs the UI test in place of the two fixed
  screenshots.

## Verify at the end

The spec's Proof table, row by row, in the last PR's body. Rows that need a
phone (offline) are the owner's.
