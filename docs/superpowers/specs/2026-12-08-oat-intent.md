# Intent: Oat, a nutrition tracker you talk to

Author: ytarasova (owner) with Claude. Status: draft, 2026-12-08; owner's answers of 2026-12-09 added.
Ticket: none yet.

## Problem

The owner wants an iPhone nutrition tracker where logging a meal is as short
as saying or typing it: "a bowl of oats with milk". The evidence is the
owner's request in the intake conversation of 2026-12-08; no measurement of
how existing trackers fall short was given (see Open questions).

## Proposed outcome

On an iPhone, a person can:

- Type or say a meal in plain words and get an entry with its nutrition:
  protein, carbohydrate, fat, fibre, vitamins and minerals, and calories,
  which they can correct.
- See the day as overall nutrition, how well each nutrient is covered.
  Calories are one number among them, not the headline.
- Take or pick a photo of a meal and get the same kind of entry, which they
  can correct.
- Set daily targets for calories and protein by hand and see progress
  against them.
- Open the app around a usual meal time and see a one-tap suggestion of what
  they probably ate, learned from their own history. The same suggestion
  appears in a widget. Notifications are off unless the person turns them on.
- Find their logged nutrition in Apple Health. Oat also reads weight and
  activity from Apple Health.
- When Oat is unsure what a meal was, pick from a few options it offers, or
  answer a clarifying question.
- Delete a meal and have it gone at once, from Oat and from Apple Health,
  with a short chance to undo.

The app looks light and airy in the manner of the two references the owner
supplied: the Hark screenshots (soft sky gradient, white frosted cards, small
quiet type, pill navigation) and the dark aurora-glass nutrition concept. It
follows the system light or dark setting. The visual rules live in
`DESIGN.md` at the repo root, in the google-labs-code/design.md format.

## Affected users and systems

- One user at first: the owner. The build must not block a later App Store
  release.
- Apple frameworks on the phone: the on-device language model, speech
  recognition, image analysis, HealthKit, widgets.
- A food database bundled in the app (USDA FoodData Central) for the numbers.
- No server, no third-party service.

## Asks

In the owner's words, 2026-12-08.

- A1: "it will be a nutrition tracker", an "iphone app".
- A2: "voice or text input"; "a person will be typing or saying 'a bowl of
  oats with milk', etc."
- A3: "beatuful ui/ux"; "maybe something light and airy".
- A4: "leverage on device apple ai if possible".
- A5: "take inspiration from other apps". Liked: "I like hark". The owner
  also named apps whose look to avoid; they are kept out of this file.
- A6: "learn cadence / suggest what user might have eaten around standard
  times".
- A7: "have an ability to derive from a photo".
- A8: "I do want our app to sync with apple health".
- A9: "it should work on all newer models".
- A10: a `DESIGN.md` at the repo root in Google's format ("12 - yes"), glass
  and translucent ("13 - yes"), light and dark ("15 - both").
- A11: the name: "I like oat".
- A12 (2026-12-09): "calories tracking is not the most important part - it
  is overall nutrition: proteins, vitamins, carbs, etc".

## Out of scope and assumptions

Out of scope for version 1, by the owner's answer ("no, that was just an
inspiration"): streak counter, nutrition score, "calories to burn", macro
presets.

Out of scope for version 1, by recommendations the owner accepted ("the rest
is okay"): accounts, a backend, a paywall, a weight-loss planner, and
sending photos or text to a cloud model. Micronutrients were on this list
until A12 put vitamins and minerals in scope.

Assumptions the owner accepted the same way: the app is personal first;
targets are set by hand; suggestions show in the app and a widget, with
notifications off by default.

Assumptions nobody confirmed are under Open questions.

## Constraints

- Meal text, voice and photos stay on the phone. Set by the owner accepting
  the recommendation; revisit only if photo accuracy disappoints.
- The on-device model reads the meal description into foods and amounts; the
  nutrition numbers come from the bundled database, not from the model's
  memory. Set by the owner accepting the recommendation.
- "It should work on all newer models" (owner). Read as: iOS 26 or later on
  iPhones that run Apple's on-device model. Older phones are out of scope.
- Not flat, white, dense and utilitarian in look. This is Claude's reading
  of the apps the owner named to avoid.
- The voice recording and the photo are discarded once the entry is made;
  only the text and the numbers are kept (owner, 2026-12-09).
- Xcode 27.2 is on the owner's Mac since 2026-12-09; CI builds on Xcode
  26.6. Both must keep building the app.

## People and their data

The data is one person's meals: what they typed, said or photographed, the
entries made from it, and their targets.

- Sharing: none. It stays on the phone (owner, by accepted recommendation).
  Logged nutrition is written to Apple Health (A8), where the person controls
  which other apps read it.
- Reading: Oat reads weight and activity from Apple Health (owner,
  2026-12-09). What it does with them is an open question.
- Change: the person can correct any entry.
- Removal: a deleted meal is gone at once from Oat and from Apple Health,
  with a short undo (owner, 2026-12-09).
- Failure: when Oat is unsure, it offers a few options to pick from and asks
  a clarifying question (owner: "offer a few options to pick from; and
  clarify", 2026-12-09).
- Kept media: none. Recording and photo are discarded after reading.

## Grants

- A public GitHub repo, commits and open PRs for the bootstrap: "create a
  repo in github and ship it - public is okay" (2026-12-08).
- CI: "create a ci/cd" (2026-12-08).

- Pushing to main: "you can push straight to main" (2026-12-09). Used to
  land the bootstrap stack and this file's update.

Not granted: anything in the owner's Apple developer account.

## Proof

| Item | Verification | Who |
| --- | --- | --- |
| Text entry | Typing "a bowl of oats with milk" yields an entry with macros, vitamins, minerals and calories; screenshot kept | Claude, in the simulator |
| Voice entry | Saying the same sentence yields the same entry; screen recording kept | Owner, on their phone |
| Photo entry | A photo of a plated meal yields an editable entry; screenshot kept | Owner, on their phone |
| Correction | Changing an amount recomputes the numbers; unit test | Claude |
| Targets | Day view shows eaten against target; screenshot kept | Claude, in the simulator |
| Suggestion | After a week of seeded breakfasts, opening the app at breakfast time offers that breakfast in one tap; unit test on the timing logic plus screenshot | Claude |
| Apple Health | A logged meal appears in the Health app; screenshot kept | Owner, on their phone |
| Offline | All of the above pass in airplane mode | Owner, on their phone |
| Look | Owner compares the day view with the two references in light and dark and accepts it; `DESIGN.md` passes its linter | Owner; Claude |

Riskiest assumption: on-device recognition is accurate enough that
correcting its result is quicker than entering the meal by hand. It is
weakest for photos of mixed plates. It is false if, over the owner's first
twenty real meals, more than about half need the foods themselves fixed and
not just the amounts.

## How it should run

Not decided at intake. `write-goal` picks the orchestrator and the model per
step from its `models.md` when the first goal is written.

## Open questions

- Answered 2026-12-09: the tracked vitamins and minerals and their daily
  references follow US and Canadian government guidance, with no editing for
  now. The table is in `2026-12-09-type-a-meal-design.md`.
- Is there a "delete everything" action? Owner.
- What does the person see when Apple Health refuses a write or a read?
  Owner.
- What does Oat do with the weight and activity it reads: show them, or
  adjust the calorie target? Targets are set by hand so far. Owner.
- "All newer models" is read as iOS 26 or later on iPhones that run Apple's
  on-device model. Not confirmed. Owner.
- Does "push straight to main" hold for later work, or only for the
  bootstrap? Owner.
- Which on-device route gives usable photo recognition on current iOS? To be
  checked against Apple's current documentation. Claude.
- What do today's trackers get wrong for the owner? It would sharpen the
  Problem section. Owner.
- Is "Oat" free on the App Store? Matters only if the app is published.
  Claude, at that point.
