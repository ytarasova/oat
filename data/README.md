# The data folder

Four tab-separated files with a header row, and `match.tsv` beside them. `make data` builds the four into `Oat/oat.sqlite`, the database the app bundles. Change a file, run `make data`, and the app follows with no code changed. A bad row stops the build and names the file and line.

## foods.tsv

One row per food. It comes from USDA FoodData Central, SR Legacy, through `make foods`; do not edit it by hand.

- `id`: USDA's food number.
- `name`: USDA's description, with the school-food-programme note USDA appends to some names removed.
- Every other column is a nutrient `key` from `nutrients.tsv`, in the same order: the amount in the weight the `grams_the_nutrient_values_are_for` setting names (100 g, as USDA gives them), in that nutrient's `unit`. An empty cell means USDA has no value, which is unknown, not zero.

## nutrients.tsv

One row per nutrient Oat can track. Written by hand. The row order is the order on screen. Add a row here and its column in `foods.tsv` to add a nutrient.

- `key`: the short name, the same as the column in `foods.tsv`.
- `usda_nutrient_id`: USDA's number for the nutrient, used by `make foods` to find its values.
- `name`: what the person reads.
- `unit`: `g`, `mg`, `µg` or `kcal`; foods, targets and totals are all in it.
- `group`: the heading it is listed under.
- `kind`: how the daily target works.
  - `reach`: a daily amount to reach.
  - `limit`: a daily amount to stay under.
  - `reference`: shown against a daily value, with nothing to meet.
- `target`: the default daily amount, in `unit`, for every person who has not set their own. Above zero.
- `colour`: the name of a bar colour in `DESIGN.md` (`green`, `amber`, `blue`, `lilac`) for its bar. Empty, or a name that is not one of these, means the plain bar.
- `per_row`: how many of the group's nutrients sit side by side on its card, `1` or `2`. Every row of a group gives the same number. At the largest text sizes the app shows one per row whatever this says.

## portions.tsv

One row per household measure of a food, such as "1 cup" or "1 slice". It comes from USDA's `food_portion.csv` through `make foods`; do not edit it by hand. USDA rows with no weight or no name are left out.

- `food`: the `id` of the food in `foods.tsv`.
- `name`: the measure, as a person says it.
- `grams`: what that measure weighs.

## settings.tsv

Limits built into the app, the label for food amounts, and the name of the model that reads a meal. Written by hand. These are the app's own, not the person's settings. Every one below must have its row, and every number must be above zero, written in plain digits (a whole number where it counts something): the build stops on a missing or bad one.

- `most_grams_of_one_food_in_a_meal`: the largest amount Oat accepts for one food in one meal. It is an amount a person ate, not a portion size. 5000 g is far past what one person eats at a sitting. The five USDA portions of 5,000 g or more (a whole waxgourd and four whole turkeys) are USDA's own and are not something to eat at one sitting, so the limit does not need to allow them. An amount above the limit is refused: nothing is logged, and the person is asked to say the meal again.
- `foods_returned_per_search`: how many foods one search shows. 12 is a starting value, short enough to read at a glance; change it if search feels thin or long.
- `food_amount_unit`: amounts of food are stored in grams; this is the label shown beside a food's amount, in the "Is this right?" sheet and on a logged meal.
- `grams_the_nutrient_values_are_for`: the weight of food the values in `foods.tsv` are for, 100 as USDA gives them. The app divides by it to work out what an amount holds, and keeps it with each meal it logs.
- `learned_items_sent_to_the_model` and `reader_model` are not read by the app yet: the hosted reader that comes in the next plan reads them. The build still requires both.
- `learned_items_sent_to_the_model`: how many of the foods the person has logged before are sent to the model with a meal, so it can match what they usually mean. 50 is a starting value that keeps what the model reads short; more costs the model more to read.
- `reader_model`: the name of the model that reads a meal into foods and amounts.

## match.tsv

The yardstick the meal reader is held to, not built into the app. One row per sentence: first what a person would type, then changes to a meal that is waiting. `make match` reads every row with the app's reader (`tools/match-check`), judges each answer (`tools/match.py`), prints each row with `ok` or `miss` and the reason, then `N of M` for the M rows the file holds, and fails unless every row passes. Add a row for anything a person says that the list does not yet cover. Written by hand. A gram range is changed only with its reason, never to make a reader pass.

- `sentence`: what the person says.
- `taught`: what the person taught Oat before, or empty. Entries are separated by `;`. A food choice is their words, `=`, and a food id with its name (`milk = 171269 [Milk, nonfat, ...]`: by "milk" they mean that skim milk). A dish is their words, `=`, and its foods as `id [name] grams` joined by `+` (`my usual porridge = 169705 [Oats] 50 + ...`).
- `waiting`: for a change, the meal waiting before it, as `id [name] grams` separated by `;`; empty for a new sentence.
- `expect`: every food the answer must hold, separated by `;`, or `nothing` when the answer must hold no food. An empty cell stops the check, so a mistyped row never passes a reader that returns nothing. A food that has two fair readings is written as two specs joined by `|` (a bread or its toasted twin), and the answer may match either. When the whole row has two fair readings whose foods differ together (porridge cooked in water with a splash of milk, or dry oats with more milk), the readings are separated by `||`, and the answer passes if it fits any one of them. Each spec is words, then grams:
  - a word: the food's database name must hold it as a whole word, ignoring case, with no stemming and no synonyms. `milk` does not take "Buttermilk" or "Milkshake", and `banana` does not take "Bananas": write the word as the database spells it.
  - `-word`: the name must not hold it. These lists were chosen by reading every name the words take in today's database, so they hold only foods a person would accept.
  - `#id`: exactly that food. A change keeps every food it does not touch as `#id` with its waiting grams.
  - `-#id`: never that food, for the rare name whose words cannot tell it apart (a turkey skin whose name holds "meat").
  - `[name]`: every id, in `expect`, `waiting` and `taught`, is followed by the food's database name in brackets, so a person can read the row (`#173227 [Beverages, tea, black, brewed, prepared with tap water] 250`). The name is only for reading; `--foods` fails if it is missing or is not the database's name, so it cannot drift.
  - grams: `low-high`, or one number for an exact weight (a stated weight such as "200 g", "half of that", a taught dish). Both ends pass within 0.01 g, so a reader's 124.999 is still 125.
  - `?`: the food is optional. Any food in the answer that no expected food takes is a miss.
- `why`: why the row expects what it does, and why a range is wider than three times its low end.

Every row has as many cells as the header (empty ones included), or the check stops and names the line. The check also stops when the reader gives a different number of answer lines than there are rows.

The reader is the one function `read` in `tools/match-check/main.swift`: the sentence, the waiting meal or none, and what was taught, giving foods and grams or the reason for none. Another reader goes there and nothing else changes. To see, for each spec a row expects, how many database foods it takes, and that every id in `expect`, `waiting` and `taught` exists: `python3 tools/match.py data/match.tsv Oat/oat.sqlite --foods`. It fails when a spec takes no database food, since that row would ask for the impossible.
