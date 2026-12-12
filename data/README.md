# The data folder

Six tab-separated files with a header row, and `match.tsv` beside them. `make data` builds the six into `Oat/oat.sqlite`, the database the app bundles. Change a file, run `make data`, and the app follows with no code changed. A bad row stops the build and names the file and line.

## foods.tsv

One row per food. It comes from USDA FoodData Central, SR Legacy, through `make foods`; do not edit it by hand. USDA FoodData Central data is in the public domain (CC0 1.0). USDA's suggested citation: U.S. Department of Agriculture, Agricultural Research Service. FoodData Central. fdc.nal.usda.gov.

- `id`: USDA's food number.
- `name`: USDA's description, with the school-food-programme note USDA appends to some names removed.
- Every other column is a nutrient `key` from `nutrients.tsv`, in the same order: the amount in the weight the `grams_the_nutrient_values_are_for` setting names (100 g, as USDA gives them), in that nutrient's `unit`. An empty cell means USDA has no value, which is unknown, not zero.

## short_names.tsv

One row per food in `foods.tsv`: the name a person reads for it in the app ("Whole milk" for "Milk, whole, 3.25% milkfat, with added vitamin D"). The food table's own name stays what the model searches and is sent, since it tells one food from the next; the short name is only shown. The names were written once by a model from the table's names, with `tools/short_names.py`. That script is run by hand, never by `make` or CI: it needs an OpenRouter key and sends only the food table's names. When a food is added to `foods.tsv`, add its row here, by hand or by running the script again, which keeps the rows already written and asks only for the missing ones. A row may be edited by hand.
- `id`: the food's `id` in `foods.tsv`. Every food has exactly one row; a row for an id that is not a food stops the build, and so does a food with no row.
- `short_name`: one to 40 characters, and no other food's short name, compared without regard to case. An empty or longer one stops the build and names the line; one that two foods share stops it and names both lines. The 40 is held in two places, `tools/build_db.py`, which checks it, and `tools/short_names.py`, which holds the model to it: change both together.

## nutrients.tsv

One row per nutrient Oat can track. Written by hand. A group's nutrients are listed in the order on screen; the order of the groups is in `groups.tsv`. Add a row here and its column in `foods.tsv` to add a nutrient, with no code changed.

- `key`: the short name, the same as the column in `foods.tsv`.
- `usda_nutrient_id`: USDA's number for the nutrient, used by `make foods` to find its values.
- `name`: what the person reads.
- `unit`: `g`, `mg`, `µg` or `kcal`; foods, targets and totals are all in it.
- `group`: the heading it is listed under: the `name` of a row in `groups.tsv`. A name that is not there stops the build and names the line.
- `kind`: how the daily target works. The three kinds are behaviours written in code (what "reach", "limit" and "reference" do on screen), so a new nutrient needs no code but a new kind does.
  - `reach`: a daily amount to reach.
  - `limit`: a daily amount to stay under.
  - `reference`: shown against a daily value, with nothing to meet.
- `target`: the default daily amount, in `unit`, for every person who has not set their own. Above zero. The app calls it the default target. A person's own target, set in the app's settings, is kept on their phone apart from this and overrides it for them; this row stays the default, and a change to it reaches every person who has not set their own.
- `colour`: the name of a bar colour in `DESIGN.md` (`green`, `amber`, `blue`, `lilac`) for its bar. Empty, or a name that is not one of these, means the plain bar. A row may end before this cell.
- `health_type`: the Apple Health type a meal's amount of this nutrient is saved as, when the person has turned on saving meals to Health: a HealthKit quantity type identifier, written whole (`HKQuantityTypeIdentifierDietaryProtein`). Empty means the nutrient is not saved to Health. A row may end before this cell.
- `health_unit`: the unit Health is given that amount in, as HealthKit writes it: `g`, `mg`, `mcg` or `kcal`. It must be the same size as `unit`, since the amount is passed as it is: the same as `unit`, except `mcg` where `unit` is `µg`. Filled when `health_type` is and empty when it is empty; one without the other, any other unit, or one of another size than `unit` stops the build and names the line. A test (`OatTests/HealthTests.swift`) checks that Health has every type listed and that the type takes its unit.

No Health type or Health unit is written in Swift: `make nodata` fails on one, as it does on a nutrient's key, name or unit.

## groups.tsv

One row per group, which is one card on the day. Written by hand. The row order is the order of the cards on screen.

- `name`: the group's name, as `nutrients.tsv` gives it in `group`. Listed once.
- `per_row`: how many of the group's nutrients sit side by side on its card, `1` or `2`. One whole number of 1 or more, once for the group. At the largest text sizes the app shows one per row whatever this says.
- `in_ring`: `1` when the group's targets count toward a day's ring in the week, month and year, `0` when they are only shown on the group's card. Anything else stops the build and names the line.

## portions.tsv

One row per household measure of a food, such as "1 cup" or "1 slice". It comes from USDA's `food_portion.csv` through `make foods`; do not edit it by hand. USDA rows with no weight or no name are left out. The hosted reader's food lookup gives each food's portions to the model, so it can judge an amount.

- `food`: the `id` of the food in `foods.tsv`.
- `name`: the measure, as a person says it.
- `grams`: what that measure weighs.

## settings.tsv

Limits built into the app, the label for food amounts, and the name of the model that reads a meal. Written by hand. These are the app's own, not the person's settings. Every one below must have its row, and every number must be above zero, written in plain digits (a whole number where it counts something): the build stops on a missing or bad one.

- `most_grams_of_one_food_in_a_meal`: the largest amount Oat accepts for one food in one meal. It is an amount a person ate, not a portion size. 5000 g is far past what one person eats at a sitting. The five USDA portions of 5,000 g or more (a whole waxgourd and four whole turkeys) are USDA's own and are not something to eat at one sitting, so the limit does not need to allow them. An amount above the limit is refused: nothing is logged, and the person is asked to say the meal again.
- `foods_returned_per_search`: how many foods, each with its portions, one lookup of the hosted reader hands the model to choose from. Nothing shows a lookup to the person. 12 is a starting value that keeps what the model reads short; raise it if the model misses a food the database has, lower it if lookups cost too much to read. A lookup puts first the names holding every word (or, when none does, the most of them), then names that begin with the first word, then foods with more rows in `portions.tsv`, the data's own sign of a food in common use, so a one-word lookup gives the plain food first and 12 is enough.
- `food_amount_unit`: amounts of food are stored in grams; this is the label shown beside a food's amount, in Oat's reply in the chat and on a logged meal. It describes `foods.tsv` itself, the unit its amounts are in: changing it means changing that file too.
- `grams_the_nutrient_values_are_for`: the weight of food the values in `foods.tsv` are for, 100 as USDA gives them. The app divides by it to work out what an amount holds, and keeps it with each meal it logs. It describes `foods.tsv` itself, the weight its values are for: changing it means changing that file too.
- `grams_the_values_of_earlier_meals_are_for`: the weight of food the values are for in meals stored by an earlier version of the app, which kept no weight with them (100, the USDA weight the app used then). It describes meals already stored: never change it, and do not change it along with the setting above. Changing `grams_the_nutrient_values_are_for` leaves those meals' totals as they were.
- `most_words_in_one_search`: the most words one lookup reads; a word given twice is read once, and the words past this many are not read. Each word adds to the work of a lookup, and the model writes the words of its lookups, so this keeps one lookup small. 8 is far past the few words that name one food.
- `most_times_its_default_a_target_may_be`: the largest daily target a person may set in settings, as a multiple of the tracker's default target in `nutrients.tsv`. A larger one is refused in words beside the field and nothing is kept. 10 lets a person go far past any default (500 g of protein, 23,000 mg of sodium) and still catches a slip of the finger such as an extra zero or two.
- Nine rows are read by the hosted reader (`Oat/Services/HostedReader.swift`) and by `make match`; it is the reader the app reads every meal with: `reader_model`, `most_requests_to_the_model_for_one_meal`, `seconds_to_wait_for_the_model`, `seconds_to_wait_for_one_meal`, `most_tokens_the_model_may_answer_with`, `most_foods_in_one_answer`, `most_characters_in_one_meal`, `most_characters_in_one_reply` and `most_characters_in_one_title`. In `settings.tsv` the row `most_words_in_one_search`, which the food lookup reads, and `learned_items_sent_to_the_model`, which learning reads (`Oat/Services/Learning.swift`), sit among them. The build requires every one.
- `learned_items_sent_to_the_model`: how many of the things the person taught Oat by logging meals (their words for one food, or for a dish) are sent to the model with a meal, the most recently used first, so it can match what they usually mean. Learning reads no more than this many of each from the person's store for a sentence and hands the reader no more than this many in all; the reader sends what it is handed. `make match` sends each row's `taught` whole. 50 is a starting value that keeps what the model reads short; more costs the model more to read. A dish said again in its exact words needs no model and is not limited by it.
- `reader_model`: the OpenRouter name of the model that reads a meal into foods and amounts. The owner has not confirmed it yet.
- `most_requests_to_the_model_for_one_meal`: how many times Oat asks the model while reading one meal. Each time the model either looks foods up or answers; a model still looking foods up after this many is stopped, and the person is asked to name each food plainly. 8 leaves room for a meal of several foods looked up one by one.
- `most_requests_to_the_model_for_one_meal` also bounds the lookups the model may ask for in one answer: more than this many at once is stopped the same way.
- `seconds_to_wait_for_the_model`: the longest one request to the model may take, from sending it to the last of its answer, before Oat gives up and says it took too long. 30 is a starting value.
- `seconds_to_wait_for_one_meal`: the longest reading one whole meal may take, all its requests together, before Oat gives up with the same words and puts the person's words back in the field. No request starts after this long, and one still running at that moment is stopped there, however its answer is coming. Without it a reading could take the row above times the most requests, four minutes at these values, with the field held all that time. 45 is a starting value.
- `most_tokens_the_model_may_answer_with`: the most tokens one answer of the model may use. An answer cut off at this length is refused as a whole. 2000 is far past what a meal of ten foods needs.
- `most_foods_in_one_answer`: the most foods one answer may hold. An answer with more is refused as a whole, as one that does not fit. 40 is far past any meal one person eats; it stops a runaway answer, not a big meal.
- `most_characters_in_one_meal`: the most characters one typed meal may have, counted as the person sees them (an emoji is one). A longer one is not sent: the person is asked to shorten it or send it in parts, and the text stays in the field. A meal said in full, ten foods each with its amount, is under 400 characters; 2000 leaves room for the 40 foods `most_foods_in_one_answer` allows at fifty characters each. It stops a pasted page from being sent and paid for, not a long meal.
- `most_characters_in_one_reply`: the most characters the model's one line to the person may have, after its line breaks become spaces. A longer line is not shown at all, never cut mid-word; the meal under it is shown as usual. The line names what the model understood ("Oats with skim milk in place of the whole milk." is 47 characters; naming eight foods of a breakfast took 67). 160 is more than twice the longer of those: about four lines on an iPhone at the default text size, past which it is no longer one short line but a paragraph the person did not ask for.
- `most_characters_in_one_title`: the most characters the model's title for a meal may have, after its line breaks become spaces. The title heads a logged meal's card ("Oats with milk and a cola" is 25 characters). A longer one is not shown at all, never cut mid-word, and neither is one holding a digit; the meal is kept and its card is headed by the person's own words, as is a meal read with no title. 40 is about one line of the card on an iPhone at the default text size.

## match.tsv

The yardstick the meal reader is held to, not built into the app. One row per sentence: first what a person would type, then changes to a meal that is waiting. `make match` reads every row with the hosted reader (`tools/match-check`; it needs an OpenRouter key, as the top README says), judges each answer (`tools/match.py`), prints each row with `ok` or `miss` and the reason, then `N of M` for the M rows the file holds, and fails unless every row passes. Add a row for anything a person says that the list does not yet cover. Written by hand. A gram range is changed only with its reason, never to make a reader pass.

Two optional values, in `.env` or the environment, send `make match` somewhere other than OpenRouter with no code changed. A release build of the app has neither and always asks OpenRouter; a debug build reads `OAT_READER_URL` from its launch environment (the UI walk uses it, see the top README), never `OAT_READER_MODEL`.

- `OAT_READER_URL`: the full chat-completions address of another server, such as a model running on this Mac (`http://localhost:8080/v1/chat/completions`). Unset, it is OpenRouter's. The key is sent only to OpenRouter's own address over https, so another server is never sent it, and needs no key: with `OAT_READER_URL` set elsewhere, `OPENROUTER_API_KEY` may be left out.
- `OAT_READER_MODEL`: the model's name on that server. Unset, it is the `reader_model` row of `settings.tsv`.

A server that ignores the answer's shape the request asks for may put words or a code fence around the JSON. The reader does not search the text for JSON: such an answer is refused like any other that does not fit, and the row is a miss with the reason "Oat could not make sense of the answer it got".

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