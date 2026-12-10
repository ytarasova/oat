# Oat

A nutrition tracker for iPhone that you talk to. Say or type "a bowl of oats
with milk", or take a photo, and it logs the meal.

Status: you can type or say a meal, check what Oat read, log it, and see the
day's nutrition: macros, vitamins, minerals and the three things to stay
under. Photos, suggestions and Apple Health are not built yet.

## Use it

1. Open Oat. The day starts empty. Add your OpenRouter key once in
   Settings first (below): Oat cannot read a meal without it.
2. Type what you ate in the bar at the bottom the way you would say it,
   for example "a bowl of oats with milk", and send it with the arrow or
   the return key. While Oat reads it, "Reading your meal…" shows above
   the bar and a spinner stands where the send button was; a reading can
   take a few seconds. The bar grows to show a long meal whole.
   To say it instead, tap the microphone beside the field. The first time,
   the phone asks to allow the microphone and speech recognition. While Oat
   listens, "Listening. Your words appear in the field." shows above the
   bar, the field has an outline, and your words appear in it as you speak,
   after anything you had typed. Send is off while Oat listens, and the
   return key does nothing then (nor does pasting text with a line break). Tap the
   stop button (where the microphone was) when you are done: "Getting your
   last words…" shows for a moment and send stays off until they are in.
   Then the words are ordinary text: fix a misheard word, send it, or clear
   it. Nothing is sent by itself. Typing, moving to another day, opening
   Settings or leaving the app ends listening and keeps the words heard.
   Your speech is turned into words on the phone; only the words are sent,
   as typed ones are. If the microphone or speech recognition is not
   allowed, a message says where to allow it, with an "Open Settings"
   button under it that opens Oat's page in the Settings app; you can
   still type. Some phones cannot turn speech into words on the phone for
   their language; Oat then says so and does not listen, and you type the
   meal. The microphone works the same while a meal waits: what you say is
   sent as a change.
3. Your words show at the foot of the day, and Oat's reply under them: a
   line saying what it understood, each food by its name in the food table
   with an amount, and what this meal alone adds to the trackers. "This is
   a guess" under an amount means you did not say how much. "Not logged
   yet." over the buttons says nothing is in your day until you log it.
   Scroll down for what this meal alone adds to the trackers.
4. To change the meal, type the change in the same bar ("Change it, or add
   a food"), as you would say it ("no milk", "make it 300 g", "skim, not
   whole"), and send it; the keyboard stays up for it (at the largest text
   sizes it goes so the reply has room: tap the bar to bring it back). Oat
   replies with the whole meal again with that change; the earlier reply
   stays above, faded. If what you type is a different meal rather than a
   change, Oat says so, drops the one before without logging it, and starts
   again from your new words; if you meant an addition, tap "Bring it back"
   beside that note for the meal before, as you left it, until you send
   again, log or cancel. You can also type a new amount in the newest
   reply, which then counts as said, not a guess, or remove a food with its
   cross; a cleared amount cannot be logged. While a change is being read
   the amounts cannot be edited. If a change cannot be read, the message
   says why, your change stays in the bar and the meal waits as it was.
5. Tap "Log meal" above the bar. The chat goes, "Meal logged" shows above
   the bar, the meal appears under the nutrient cards, named by the words
   you began it with, and every nutrient bar moves. "Cancel" drops the
   meal and the chat and logs nothing. The chat is not saved: closing Oat
   drops a meal waiting, unlogged. A meal waiting stays with today: an
   earlier day shows none of it and its button says "Back to today, a meal
   is waiting".
6. To take a meal back out, tap its bin. "Undo" stays for five seconds.
7. To see an earlier day, tap the arrow beside "Today". "Back to today"
   returns.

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
with a change also the meal waiting for it (each food, its amount and your
words for it), and OpenRouter passes them to a model from a provider that keeps none of
it and trains on none of it. Nothing else of yours goes: no name, account or
device id, no logged meal, no photo, no sound: a meal you say is turned into
words on the phone, and only those words go, once you send them. The foods and every number you see come
from the food table on the phone, never from the model. The one line above
the foods in Oat's reply is the model's own words: it is told to name what it
understood and never to give an amount, a figure or a word on health, and Oat
hides a line that holds a digit or runs long, but nothing in Oat can catch a
number written out in words there.

What goes, over https to `openrouter.ai`, in one request and one more each
time the model looks a food up:

- The words you typed, and with a change the meal waiting for your approval:
  each food's id, name, amount, whether you said the amount, and your words
  for it. What you taught Oat is sent too once Oat keeps it; today it goes
  empty.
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
make shots        # walk the day screen and settings in a simulator, save a screenshot per step to shots/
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
- `Persistence`: the food store over `oat.sqlite`, and the meal store over the person's own store, and the key store, which keeps the OpenRouter key in the Keychain. Every daily
  target is the default in `data/nutrients.tsv` until a later version lets a person set their own.
- `Services`: the meal reader, and the listener that turns speech into words on the phone only, behind the day's
  microphone. A debug build stands a scripted listener in for it when `OAT_SPEECH` is set (the walk does), since a
  simulator cannot hear and the walk never records the Mac's microphone.
  The hosted reader asks a model through OpenRouter, with the food store as the lookup it may call, and checks every answer before anything
  is shown; its instructions to the model and the fixed parts of its request are the files
  `reader-instructions.txt` and `reader-request.json` beside it, not Swift.
- `Screens`: one observable screen model per screen, holding its state and actions.
- `Views`: SwiftUI that draws a screen model. A view never fetches, saves or reads a meal, and holds no rule: the chat, its waiting meal and every action on them (send, log, cancel, set an amount, remove a food) are the day screen model's.
