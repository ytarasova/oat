# Spec: a model that understands, a database that knows

From intent: the owner's rulings of 2026-12-09, quoted under Requirements · Status: approved 2026-12-09 by the owner ("approved")

## Why

The first slice let Apple's on-device model read a meal and patched its mistakes with rules and word lists in
Swift. Tried on 2026-12-09, both halves fail:

- The on-device model alone reads "tea with milk" as 250 g of milk and no tea, drops the ham from "ham and
  cheese sandwich", and with examples in its instructions answers "coke" with bread, tea and milk.
- The rules that covered for it (everyday foods, usual servings, a sandwich splitter, change parsing) are code
  guessing at what a person meant. Each new meal needed a new rule.

## Requirements

1. A model does all the understanding: which foods a meal holds, how much of each, and what a typed change
   means. No Swift code reads intent. ("I need a model to handle this, not code trying to parse through intent.")
2. The model answers in a fixed structure, and the app checks that structure before showing it.
   ("text + structured input/lookup -> model -> {structured output} -> summary / amounts / updates to memory and
   trackers.")
3. The model may be a hosted one reached through OpenRouter. ("We can use openrouter models if needed, otherwise
   the experience will be terrible.")
4. No food, unit, measure, quantity or serving size is written in Swift. All of it is rows in the app's
   database. ("Remove all measures, units, quantities, foods from code. It all belongs in app db.")
5. Trackers are rows too: which nutrients are tracked, their units, groups, order and daily targets.
   ("The same goes towards trackers.")
6. The person approves a meal in the chat: Oat replies with what it understood, and the person logs it, changes
   it by typing or speaking, or cancels. Nothing is logged before approval. ("I want in chat approvals.")
7. Oat learns from the person: what they approve and correct changes what the same words mean next time.
   ("I want meals to be learned from the user.")
8. An overview shows a day, a week, a month or a year. ("An overview page today -> week -> month -> year.")
9. Every nutrition number still comes from the food table, never from the model.

## Design

### The flow

```
what the person says
  + what the model asks the database for   (foods with their portions, the person's learned words)
        |
      model
        |
  structured answer: foods by id, grams, whether each amount was stated, a one-line reply
        |
  app checks it -> reply in the chat -> person approves or changes -> meal, memory and trackers updated
```

The model gets two lookups it can call, and nothing else:

- find foods: a few words in, up to eight rows out, each with its id, name and portions in grams.
- recall: the person's dishes and food choices that match the text.

It returns food ids, not names. The app refuses an id that is not in the table and an amount outside a plausible
serving, so a wrong answer shows as "I could not read that", never as invented nutrition. A change ("no milk",
"make it 300 g", "skim, not whole") is the same call with the pending meal in the conversation; the model
returns the whole meal again.

### The data

Reference data, shipped with the app and loaded into the database on first launch and on each data update:

| Table | Holds | From |
| --- | --- | --- |
| Food | id, name, group, source (USDA or the person) | USDA SR Legacy |
| Nutrient | key, name, unit, group, order | the list Oat tracks |
| FoodNutrient | food, nutrient, amount per 100 g; no row means unknown | USDA |
| Portion | food, name ("1 slice", "1 cup", "1 large"), grams | USDA portion file |

The person's own data:

| Table | Holds |
| --- | --- |
| Target | nutrient, kind (reach, stay under, for reference), daily amount, shown or hidden, order |
| Meal | when eaten, the words said |
| MealItem | meal, food, grams, and a copy of the food's name and nutrients as they were that day |
| Dish | the person's words for a whole meal or dish, times approved, last used |
| DishItem | dish, food, grams |
| FoodChoice | the person's word for one food, the food they mean by it, times confirmed, last used |

Decisions:

- No table of general measures ("a tablespoon is 15 ml"): the hosted model knows them, and the Portion rows
  give it each food's own. Nothing about measures is in code either.
- The model also gets the person's dishes and food choices with the sentence, as input, not as a lookup.

- Targets start from one seed file (the US and Canada daily values the first slice used) and are then the
  person's to change. A tracker is a Nutrient with a shown Target; adding one is a row, not a release.
- A MealItem keeps a copy of its numbers so a data update never rewrites a past day. This is the first
  slice's rule, kept.
- An amount belongs to a food inside a dish, never to a food alone: milk is 30 g in tea and 250 g in a glass.
  So Oat learns amounts per Dish ("tea with milk" is 240 g of tea and 30 g of milk) and learns only the choice
  of food per word ("milk" is skim). No table holds a usual serving of a bare food; for a dish not seen before,
  the model judges each amount from the whole sentence and the food's Portion rows.
- Both are written when a meal is approved. A correction counts for more than an untouched guess.
- A Dish said again is offered at once, without a model call. A Dish can also be part of a larger sentence
  ("my usual sandwich and a coke"): recall returns it to the model as one of its lookups.
- The seed files are data files in the repo, built by the same script that builds the food table. The Swift
  enum of nutrients, the staples list, the usual servings, the measure words and the unusual-form words go.
- Finding foods stays in the app: it is retrieval, not understanding. It loses its hand-kept word lists; the
  model picks among the rows it gets back.

### The layers

The owner's ruling: "build a proper app: persistence, model, all the standard layers." Each layer knows only
the ones under it.

| Layer | Holds | Knows nothing of |
| --- | --- | --- |
| Model | plain values: Food, Nutrient, Portion, Nutrition, Tracker, a proposed meal, a logged meal, a dish | the database, the network, the screen |
| Persistence | the reference database (SQLite, read-only) and the person's store, each behind a small store type: foods, meals, targets, memory | the network, the screen |
| Services | the meal reader (the hosted model and its lookups), learning from an approved meal, sums over a period, the key in the Keychain | the screen |
| Screen models | one observable object per screen: day, chat, overview, settings. It holds the screen's state and its actions | SwiftUI views |
| Views | SwiftUI that draws a screen model and sends it actions | the stores and the services |

A view never fetches, saves or calls the model. A test builds any layer with the one below it replaced.

### The overview

One screen, a switch of Day, Week, Month, Year, and the arrows and calendar already on the day screen moving
by that period. Day is today's screen as it is. The longer periods show the same tracker cards as a daily
average against the target, over the days that have meals, and say how many days those are. Under the cards, a
strip of the period's days (weeks for a year) coloured by how many targets were met; tapping one opens it.

## Policies applied

- CONSTITUTION III, causes not symptoms: the cause is the weak reader, so the reader changes and the rules that
  covered for it are deleted, not extended.
- CONSTITUTION II, done means the real flow works: the proof below runs real sentences through the real model.
- CONSTITUTION IX and CLAUDE.md: a paid service and its key are the owner's. No key is created, bought or
  committed by an agent.
- Security, to check by hand: the key never enters the repo, a log, a screenshot or a test fixture; model output
  is treated as untrusted input (ids and amounts checked, text shown as text); meal text is the only personal
  data sent, with no name, account or device id.

## Concerns

Settled by the owner on 2026-12-09:

1. The key is typed into Oat's settings once and kept in the Keychain. A server that holds the key is needed
   before anyone else uses the app; that is a later slice.
2. Meal text may leave the phone. Speech to text stays on the phone.
3. With no connection, a dish said before still works from memory; anything new says it needs a connection.
   The on-device model is not kept as a fallback.

Still open, each needs the owner:

4. Which model. Recommended: a small fast Claude model through OpenRouter; the exact name is checked when it is
   wired up.
5. The existing work. PRs #6 to #9 hold the food table, the day screen, days and the icon; they stay. The
   reader in PR #7 and the uncommitted rules on `meal/days` are replaced by this.

## Out of scope

Voice input, photos, suggested meals by time of day, sharing, an account, a server.

## Proof

- A fixed list of thirty sentences, the owner's failures first ("tea with milk", "turkey sandwich", "coke", "a
  can of coke", "turkey"), run through the real model by `make match`; each has the foods and gram ranges a
  person would accept written beside it, and the run fails on any miss.
- The same for ten changes ("no milk", "skim milk", "and a banana", "60 grams of oats").
- `grep` finds no food name, unit name or gram figure in `Oat/*.swift`.
- The walk (`make shots`) types a meal, changes it in the chat, approves it, says the same words again and gets
  it back, then opens Week, Month and Year.
- A tracker's target changed in the database changes the card without a build.
