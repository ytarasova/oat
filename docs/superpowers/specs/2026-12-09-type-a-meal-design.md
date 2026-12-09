# Spec: Type a meal, see the day's nutrition

From intent: `docs/superpowers/specs/2026-12-08-oat-intent.md` · Status: draft, 2026-12-09

The first working slice of Oat. A person types a meal, confirms what Oat
read, and sees the day's nutrition change. Voice, photo, suggestions, Apple
Health and the widget come later and reuse what this slice builds.

## Requirements

Each traces to the intent's asks (A1 to A12) or to the owner's answers of
2026-12-09.

1. Typing a meal in plain words and sending it shows a proposed entry: each
   food Oat read, its amount, and the meal's nutrition. (A2)
2. Nothing is logged until the person confirms the proposed entry. (A2,
   "which they can correct")
3. In the proposed entry the person can change a food's amount, and the
   nutrition shown recomputes at once. (A2)
4. When Oat is unsure which food was meant, the proposed entry offers a few
   foods to pick from for that item. When it is unsure of the amount, it
   asks one question about it. (owner: "offer a few options to pick from;
   and clarify")
5. When Oat finds no food at all in the text, it says so, logs nothing, and
   leaves the text in the field. (owner, same answer; least change for the
   person)
6. When the on-device model is not available (switched off, still
   downloading, unsupported phone), the input bar says why and what to do.
   The day view still opens and shows what was logged before. (A4, A9)
7. A confirmed meal appears in the day's list with its time, and the day's
   nutrition updates. (A1)
8. The day view leads with overall nutrition: for every tracked nutrient,
   how much was eaten today against its daily reference. Calories appear as
   one of those values, with no larger type or higher place than the rest.
   (A12)
9. The tracked nutrients are protein, carbohydrate, fat, fibre, a set of
   vitamins and minerals, and calories. The set and the daily reference are
   in Concerns. (A12)
10. Every nutrition number comes from the bundled food database. The model
    supplies only food names and amounts. (Constitution §IX.2)
11. Deleting a meal removes it at once and shows an undo for a few seconds.
    (owner, 2026-12-09)
12. Meals survive closing and reopening the app. (A1)
13. Everything works with no network, and nothing typed leaves the phone.
    (Constitution §IX.1)
14. The day view, the proposed entry and the input bar follow `DESIGN.md` in
    light and dark, scale with Dynamic Type, and each state (empty day,
    reading, unsure, nothing found, model unavailable) has a visible form.
    (A3, A10, Constitution §II.7)

## Design

### Boundaries

Three units, each with a small contract. The day screen talks to two of
them and never to the model or the database directly.

- **Meal reader.** In: the text a person typed. Out: a proposed meal, or
  "nothing found", or "model unavailable" with a reason. A proposed meal is
  a list of items; each item has a chosen food, an amount in grams, and,
  when Oat is unsure, a short list of other foods or one question about the
  amount. Behind it: the on-device model, which turns text into food phrases
  and amounts, and the food data unit, which turns each phrase into ranked
  foods. Voice and photo later produce the same proposed meal, so nothing
  downstream changes for them.
- **Food data.** In: a food phrase, or a food and grams. Out: ranked matching
  foods, or the nutrition of that amount. Behind it: the bundled database,
  read-only. This is the only place nutrition numbers come from.
- **Meal log.** In: a confirmed meal, a delete, an undo. Out: the meals of a
  day and the day's totals per nutrient. Behind it: storage on the phone.
  Apple Health writes later hang off this unit, since it is the one place a
  meal is added or removed.

### Decisions

- **Database: USDA FoodData Central, the Foundation Foods and SR Legacy
  sets.** Public domain, about 8,000 foods, and they carry vitamins and
  minerals, which the branded set mostly lacks. Shipped as one read-only
  SQLite file with a full-text index on food names, built by a script from
  the USDA download so the build is repeatable. Branded foods are out of
  this slice.
- **The model returns structure, not prose.** It fills a fixed shape: a list
  of food phrase, amount and unit. It is never asked for a number of
  calories or grams of protein (§IX.2). An amount such as "a bowl" becomes
  grams by the model's estimate, which is why the person can change it
  before confirming.
- **"Unsure" is decided by the food data, not the model.** A phrase whose
  best match is clearly ahead is chosen outright. A phrase with several
  close matches gets options. The margin is a named setting (§IV.6).
- **A logged meal stores its own nutrition.** The numbers are copied onto
  the meal when it is confirmed, so a later database update never changes
  what a past day shows.
- **Storage: SwiftData.** One user, one phone, no sync in scope.
- **Day totals are computed from the day's meals when the day is shown.**
  No stored running total to drift out of step.
- **The day view's lead is a nutrient overview, grouped: macros, vitamins,
  minerals.** Each nutrient is a bar of eaten against reference. This
  replaces the "calories left" card on the current screen, and `DESIGN.md`
  changes in the same commit as `Oat/Theme.swift` (§IX.3): the rule "a
  single large number on a card (calories left)" goes, and the macro bar
  component extends to vitamins and minerals without new saturated colours.
- **Undo holds the deleted meal in memory until the undo bar goes.** The
  bar's duration is a named setting.

### Tests

The repo has no test target; this slice adds one (§V). Food data and meal
log are tested directly against the real bundled database and a temporary
store. The model is not available on CI runners, so the meal reader's tests
feed it recorded model output and cover everything after the model; the
model step itself is proven on a device (see Proof).

## Policies applied

- Constitution §IX.1: no network call anywhere in the slice; requirement 13.
- Constitution §IX.2: shaped the model's output to names and amounts only;
  requirement 10. Its text says "calories and macros"; it should say
  "nutrition numbers" now that vitamins are in. Proposed edit, owner's call
  (§VIII.3).
- Constitution §IX.3: the `DESIGN.md` and `Theme.swift` change is one commit.
- Constitution §IV.1, deep modules: three units; the screen sees two
  contracts. Model and database stay behind the meal reader and food data.
- Constitution §IV.3: no protocol for the model "for testing"; tests feed
  recorded output to the code after the model step.
- Constitution §IV.6: match margin and undo duration are named settings.
- Constitution §II.7: every state has a visible form; requirement 14.
- Constitution §VIII.4: deletion, failure and kept data were the owner's
  answers of 2026-12-09, not chosen here.
- Security pass: input is free text from the person, passed to an on-device
  model and to a full-text query. A reviewer checks by hand that the query
  is parameterised, that the typed text is never logged, and that the app
  declares no network entitlement it does not need.
- `CLAUDE.md`: gates go through `make`; this slice adds `make test`.

## Concerns

1. **Which vitamins and minerals.** Owner. Recommended: the ones a US
   nutrition label can carry and the database has for most foods: vitamins
   A, C, D, E, K, B6, B12 and folate; calcium, iron, magnesium, potassium,
   zinc and sodium.
2. **What "covered" is measured against.** Owner. Recommended: the FDA Daily
   Values for adults as the default, since targets are set by hand in the
   intent and nobody will type fourteen of them. Editing references is a
   later slice.
3. **Sodium and similar are limits, not goals.** More is not better. Owner:
   show them the same way, or mark them as "stay under"? Recommended: mark
   them.
4. **Model in the simulator.** The on-device model runs in the simulator
   only if this Mac has Apple Intelligence switched on, and never on CI. If
   it is off, requirement 1 is proven on the owner's phone only. Claude
   checks at plan time.
5. **How good the match is.** "Oats with milk" must land on plain oats and
   plain milk, not on a branded cereal. Unknown until tried against the real
   database. Claude measures it on twenty common meals during the slice and
   reports the misses.
6. **"All newer models"** is still read as iOS 26 or later on iPhones that
   run Apple's on-device model. Owner, carried from the intent.
7. **The intent is still marked draft.** This spec was written on the
   owner's "go ahead". Owner marks both accepted, or sends them back.
8. Carried from the intent, not needed for this slice: a "delete everything"
   action; what is shown when Apple Health refuses; what Oat does with
   weight and activity; whether pushing to main holds for later work.

## Out of scope

Voice input, photo input, meal suggestions, the widget, notifications, Apple
Health reading or writing, editing a meal after it is logged, editing daily
references, branded and restaurant foods, barcode scanning, days other than
today, and any TestFlight or App Store step.

## Proof

| Item | Verification | Who |
| --- | --- | --- |
| Read a meal (1, 10) | Type "a bowl of oats with milk"; the proposed entry lists oats and milk with amounts and nutrition; screenshot | Claude in the simulator if concern 4 allows, else owner on their phone |
| Confirm and log (2, 7, 12) | Confirm; the meal is in the day's list; quit and reopen, still there; two screenshots | Claude, simulator |
| Change an amount (3) | Unit test: doubling grams doubles every nutrient | Claude, `make test` |
| Options and question (4) | Unit test on recorded model output with a close match and a vague amount; screenshot of the options | Claude |
| Nothing found (5) | Type "asdf"; message shown, text still in the field, list unchanged; screenshot | Claude, simulator |
| Model unavailable (6) | Screenshot of the input bar's message on a simulator without the model | Claude, simulator |
| Nutrition overview (8, 9) | After two meals the day view shows every tracked nutrient against its reference, calories no larger than the rest; screenshot light and dark | Claude; owner accepts the look |
| Numbers are the database's (10) | Unit test: a meal's nutrients equal the database rows times grams | Claude, `make test` |
| Delete and undo (11) | Unit test on the meal log; screenshot of the undo bar | Claude |
| Offline (13) | Read and log a meal in airplane mode | Owner, on their phone |
| Design rules (14) | `make design` clean; largest Dynamic Type screenshot not truncated | Claude |
| Match quality (concern 5) | Table of twenty common meals: what was typed, what was matched, right or wrong | Claude |
