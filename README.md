# Oat

A nutrition tracker for iPhone that you talk to. Say or type "a bowl of oats
with milk", or take a photo, and it logs the meal.

Status: you can type a meal, check what Oat read, log it, and see the day's
nutrition: macros, vitamins, minerals and the three things to stay under;
and the daily average of a week, a month or a year, with how many targets
each day met.
Voice, photos, suggestions and Apple Health are not built yet.

## Use it

1. Open Oat. The day starts empty.
2. Type what you ate in the bar at the bottom, plainly and food by food,
   for example "oats and milk", and send it. Matching is poor until the
   hosted reader lands: longer sentences such as "a bowl of oats with
   milk" can lose a food.
3. Oat shows what it read under "Is this right?". Tap a food to pick a
   different one (the one chosen has a tick), change the amount, or remove
   a food. Nothing is logged yet, and a cleared amount cannot be logged.
   For now Oat takes the first food the food table finds for each word it
   reads, so check each one.
4. Tap "Log meal". "Meal logged" shows above the bar, the meal appears
   under the nutrient cards, and every nutrient bar moves.
5. To take a meal back out, tap its bin. "Undo" stays for five seconds.
6. To see an earlier day, tap the arrow beside "Today". "Back to today"
   returns.
7. To see how a whole week, month or year went, tap Week, Month or Year
   under the title. The title says which one it is ("This week", "Last
   week", "1 to 7 June", "June", "2026"), and the arrows and the calendar
   move by that period. A line says which days the numbers are an average
   of ("Average of the 4 days you logged"): days with nothing logged are
   left out, and "so far" means the period is not over yet. The next line
   says how many targets the average day meets. The cards show the average
   day against each daily target.
8. Under the cards, a ring for each day (for a year, each week) fills as
   far as that day's share of targets met, with the count under it. A
   dashed ring means nothing was logged; a day not yet here has no ring.
   Tap a day to open it, or a week of the year to open that week. Tap Day
   to go back to a single day; it is the day you were looking at.
9. Typing a meal while a week, month or year is shown opens today, where
   Oat asks "Is this right?" as usual.

"At least" before an amount (the ⓘ on the card says the same) means one of the foods has no value for that
nutrient in the USDA data, so the true figure may be higher. Typing a meal
needs Apple Intelligence switched on; Oat says so when it is not.

- What it is for: [intent](docs/superpowers/specs/2026-12-08-oat-intent.md)
- How it looks: [DESIGN.md](DESIGN.md)

## Run it

Needs Xcode with the iOS 26 SDK or later, and [mise](https://mise.jdx.dev) activated in your shell.

```sh
mise install      # xcodegen, at the version in mise.toml
make data         # builds Oat/oat.sqlite, the food database the app bundles, from data/
xcodegen          # writes Oat.xcodeproj from project.yml
open Oat.xcodeproj
```

The checks CI runs, besides a gitleaks secret scan:

```sh
make design       # lint DESIGN.md
make build        # build for the simulator
make test         # unit tests, in a simulator
make shots        # walk the day screen in a simulator, save a screenshot per step to shots/
make match        # by hand, on a Mac with Apple Intelligence: what twenty meals are matched to
```

## How the code is laid out

Foods, nutrients, daily targets, units and limits are rows in `data/` (see
[data/README.md](data/README.md)), never Swift. Each folder of `Oat/` knows
only the ones above it in this list:

- `Model`: plain values (nutrients, trackers, foods, nutrition, proposed and logged meals).
- `Persistence`: the food store over `oat.sqlite`, and the meal store over the person's own store. Every daily
  target is the default in `data/nutrients.tsv` until a later version lets a person set their own.
- `Services`: the meal reader.
- `Screens`: one observable screen model per screen, holding its state and actions.
- `Views`: SwiftUI that draws a screen model. A view never fetches, saves or reads a meal.
