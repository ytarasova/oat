# Oat

A nutrition tracker for iPhone that you talk to. Say or type "a bowl of oats
with milk", or take a photo, and it logs the meal.

Status: you can type a meal, check what Oat read, log it, and see the day's
nutrition: macros, vitamins, minerals and the three things to stay under;
and the daily average of a week, a month or a year, with how many targets
each day met. In Settings you can change each tracker's daily target, hide
a tracker, or put its target back to the default.
Voice, photos, suggestions and Apple Health are not built yet.

## Use it

1. Open Oat. The day starts empty. Add your OpenRouter key once in
   Settings first (below): Oat cannot read a meal without it.
2. Type what you ate in the bar at the bottom the way you would say it,
   for example "a bowl of oats with milk", and send it with the arrow or
   the return key. While Oat reads it, "Reading your meal…" shows above
   the bar and a spinner stands where the send button was; a reading can
   take a few seconds. The bar grows to show a long meal whole.
3. Oat shows what it read under "Is this right?": each food by its name in
   the food table, with an amount. "This is a guess" under an amount means
   you did not say how much. Change an amount or remove a food. Nothing is
   logged yet, and a cleared amount cannot be logged.
4. Tap "Log meal". "Meal logged" shows above the bar, the meal appears
   under the nutrient cards, and every nutrient bar moves.
5. To take a meal back out, tap its bin. "Undo" stays for five seconds.
6. To see an earlier day, tap the arrow beside "Today". "Back to today"
   returns.
7. To see how a whole week, month or year went, tap Week, Month or Year
   under the title. It is the same screen, not a new page. The title says
   which one it is ("This week", "Last week", "November 22 – 28" written
   the way your phone writes dates, "This month", "June 2025", "This
   year"), and the arrows and the calendar move
   by that period. The first line says how many of its days you logged
   ("3 of 7 days logged"; "so far" while the period is not over). The next
   line says how many targets the average day meets. The cards, under
   "Daily average of those 3 days", show that average day against each
   daily target: days with nothing logged are left out.
8. Under the cards, a ring for each day (for a year, each week, named by
   its first day) fills as far as that day's share of targets met, with
   the count under it; today's says "so far". A dashed ring means nothing
   was logged; a day still to come has no ring. The ⓘ on the card says the
   same. Tap a day to open it, or a week of the year to open that week.
   Tap Day to go back to a single day; it is the day you were looking at.
   "Back to today" always opens today.
9. Typing a meal while a week, month or year is shown opens today, where
   Oat asks "Is this right?" as usual.

### Your trackers

Every tracker starts at the daily target the food table gives it. To make
one yours, open Settings (the gear) and scroll to "Trackers", under the key
card. The trackers are in the same groups and order as on the day.

- To change a daily target, tap its number, type the new one (with a comma
  or a point, as your phone writes decimals), and tap "Done" above the
  keyboard or another field. The row then says "Yours" and what the default
  is. A target is kept as the cards write it: a whole number from ten up,
  one decimal below.
- A target that is empty, zero or less, not a number, or many times the
  default is refused in words under the row, and the old target stays. The
  refusal says the largest target that row takes.
- To put a target back, tap "Use default". When a later version changes a
  default, every tracker you have not changed follows it.
- To hide a tracker, tap "Hide": it leaves the day and the overview, and the
  counts of targets met no longer include it. "Show" brings it back, with
  its target. Trackers shown for reference, such as calories, have no target
  to change but can be hidden; the row says the daily amount they are
  measured against.
- The info button beside "Trackers" says this in one line.

When you close Settings, the day and the week, month or year follow at once.
Your targets are kept on this phone, beside your meals.

### The OpenRouter key

Oat reads every meal you type by asking a model through OpenRouter, so it
needs an OpenRouter key of your own and a connection. Get one at
[openrouter.ai](https://openrouter.ai): make an account, add credit, and
create a key. The credit and the key are yours; Oat has none.

- To add it, tap the gear ("Settings") at the right of the title row, paste
  the key under "Meal reading" and tap "Save". The field is emptied. The
  card links to openrouter.ai/keys, and its ⓘ says what the key costs.
- To see it, open Settings: it says "Key ending in" and the key's last four
  characters, never more. A key shorter than eight characters shows none.
- To remove it, open Settings, tap "Remove key", then "Remove key" again to
  confirm ("Keep key" goes back).

The key is kept in the iPhone's Keychain, available after the first unlock,
on that phone only: it is not synced to your other devices, and a backup
restores it only to this same phone. It leaves the phone only to OpenRouter,
with each meal you type. Oat does not write it to a file or a log. The key
outlives deleting the app, as Keychain items do, so remove it in Settings
first if you want it gone.

### What leaves the phone

When you send a meal, the words you typed go to OpenRouter with your key,
and OpenRouter passes them to a model from a provider that keeps none of
it and trains on none of it. Nothing else of yours goes: no name, account or
device id, no logged meal, no photo. The foods and every number you see come
from the food table on the phone, never from the model.

What goes, over https to `openrouter.ai`, in one request and one more each
time the model looks a food up:

- The words you typed. A meal waiting for your approval and what you taught
  Oat are sent too once Oat keeps them; today both go empty.
- Oat's own fixed parts: its instructions to the model, the model's name, the
  food lookup the model may call, the shape the answer must take, and the
  request to use only providers that keep nothing. After a lookup, the foods
  it found in the food table and the model's own earlier answer in that
  reading.
- The headers Oat sets: `Authorization` (the word `Bearer` and your key),
  `Content-Type: application/json`, and a fixed `User-Agent: Oat` and
  `Accept-Language: en`, the same on every phone: iOS would otherwise send the
  app's build, the iOS version and your languages.
- The headers iOS adds itself, which carry only how the request travels. Over
  plain HTTP to a test server on a Mac (127.0.0.1) they were `Host`,
  `Content-Length`, `Accept: */*`, `Accept-Encoding: gzip, deflate` and
  `Connection: keep-alive`. That was measured on the Mac, not against
  OpenRouter: over https the connection may carry the address and these
  differently, but none of them names you or your phone.

Like any connection, the request also shows OpenRouter the internet address
your phone is connecting from.

When Oat cannot read a meal it says why under the bar and keeps what you
typed: a text far longer than any meal, which is not sent (shorten it or send
it in parts), no key ("Add it in Settings"), a key the iPhone's Keychain would not
give back ("Paste it again in Settings"), a key OpenRouter refused, no credit
left, too many requests just now, no connection, an answer that came too
slowly or broken, or an answer Oat's checks refused, such as a food that is
not in its food table. Send again when the cause is fixed. Nothing is
logged.

"At least" before an amount (the ⓘ on the card says the same) means one of the foods has no value for that
nutrient in the USDA data, so the true figure may be higher.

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

The checks CI runs:

```sh
make secrets      # the gitleaks secret scan over the history, and a check that .env is git-ignored; needs mise
make design       # lint DESIGN.md
make test         # runs make nodata, then the Python and Swift unit tests, in a simulator
make shots        # walk the day screen, the overview, settings and the trackers in a simulator, save a screenshot per step to shots/
```

The walks need no key and reach no network. The day walk's test runner serves recorded OpenRouter answers on
127.0.0.1 (`OatUITests/RecordedReader.swift`, the answers in `OatUITests/Answers/`, foods by their database ids)
and launches the app with `OAT_READER_URL` pointing at it, along with the failures: 401, 402, 429, a closed
connection and an unknown food id. Only a debug build reads `OAT_READER_URL`, and one with no scheme or no host
(`localhost:8080/...`) stops the app at launch with "OAT_READER_URL is not an address"; a release build always asks
OpenRouter, and the key goes only to an address beginning `https://openrouter.ai/`. To try a model served on this
Mac by hand, run the app from Xcode with `OAT_READER_URL` set in the scheme's environment to its chat-completions
address.

By hand:

```sh
make nodata       # fail when a food, nutrient, unit or limit is written in Swift (make test runs it too)
make build        # build for the simulator; CI does not run it
make foods        # rebuild data/foods.tsv and data/portions.tsv from the USDA download
make match        # every sentence in data/match.tsv through the hosted reader, against what a person accepts
```

`make match` asks the real model through OpenRouter, so it needs a key and spends its credit. Put the key in a
file named `.env` at the repo root, which git ignores, as one line: `OPENROUTER_API_KEY=` and the key. Without
one, and with no `OAT_READER_URL`, it stops at once, exit 1, and says "no key: set OPENROUTER_API_KEY in .env, or
OAT_READER_URL to another server's chat-completions address".

What `make nodata` catches: a food, nutrient key or name, unit, group, bar colour or household measure written as a Swift string (a number only that equals a limit or default target in `data/`), and a layer that imports what it should not. It reads the names from `data/` each run. A `// nodata: <reason>` comment on a line silences the data finding there and is printed on every run.

What it cannot see: a food or measure word inside a longer sentence, a name built from parts at run time, a bare measure size such as `let cup = 240.0`, a measure word that is not in the data or is used as an identifier (`case cup`), the one-letter unit `g` as an identifier, and layout arguments that continue on the next line.

Its named exceptions, each printed by the check: the field name `grams` (the stored meal shape), Swift and SwiftUI names that equal a food (`Date`, `date`, `popover`) as identifiers only, and the bar colour names in `Oat/Theme.swift`.

## How the code is laid out

Foods, nutrients, daily targets, units and limits are rows in `data/` (see
[data/README.md](data/README.md)), never Swift. Each folder of `Oat/` knows
only the ones above it in this list:

- `Model`: plain values (nutrients, trackers, foods, nutrition, proposed and logged meals).
- `Persistence`: the food store over `oat.sqlite`; the meal store and the target store over the person's own store
  (only what the person set for a tracker is kept there; `Tracker.shown` in `Model` lays it over the defaults in
  `data/nutrients.tsv`); and the key store, which keeps the OpenRouter key in the Keychain.
- `Services`: the meal reader. The hosted reader asks a model through OpenRouter, with the food store as the lookup it may call, and checks every answer before anything
  is shown; its instructions to the model and the fixed parts of its request are the files
  `reader-instructions.txt` and `reader-request.json` beside it, not Swift.
- `Screens`: one observable screen model per screen, holding its state and actions.
- `Views`: SwiftUI that draws a screen model. A view never fetches, saves or reads a meal; that holds for every view except the "Is this right?" sheet, which still edits and checks the waiting meal until the chat approval change replaces it.
