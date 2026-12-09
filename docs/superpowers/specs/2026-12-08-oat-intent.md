# Intent: Oat, a nutrition tracker you talk to

Author: ytarasova (owner) with Claude. Status: draft, 2026-12-08.
Ticket: none yet.

## Problem

The owner wants an iPhone nutrition tracker where logging a meal is as short
as saying or typing it: "a bowl of oats with milk". The evidence is the
owner's request in the intake conversation of 2026-12-08; no measurement of
how existing trackers fall short was given (see Open questions).

## Proposed outcome

On an iPhone, a person can:

- Type or say a meal in plain words and get an entry with calories, protein,
  carbohydrate, fat and fibre, which they can correct.
- Take or pick a photo of a meal and get the same kind of entry, which they
  can correct.
- Set daily targets for calories and protein by hand and see progress
  against them.
- Open the app around a usual meal time and see a one-tap suggestion of what
  they probably ate, learned from their own history. The same suggestion
  appears in a widget. Notifications are off unless the person turns them on.
- Find their logged nutrition in Apple Health.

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

## Out of scope and assumptions

Out of scope for version 1, by the owner's answer ("no, that was just an
inspiration"): streak counter, nutrition score, "calories to burn", macro
presets.

Out of scope for version 1, by recommendations the owner accepted ("the rest
is okay"): accounts, a backend, a paywall, micronutrients, a weight-loss
planner, and sending photos or text to a cloud model.

Assumptions the owner accepted the same way: the app is personal first;
each entry carries calories, protein, carbohydrate, fat and fibre; targets
are set by hand; suggestions show in the app and a widget, with notifications
off by default.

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
- Found at intake: this Mac has Command Line Tools only, no Xcode, so
  nothing can be built or run until Xcode is installed. The owner agreed to
  install it.

## People and their data

The data is one person's meals: what they typed, said or photographed, the
entries made from it, and their targets.

- Sharing: none. It stays on the phone (owner, by accepted recommendation).
  Logged nutrition is written to Apple Health (A8), where the person controls
  which other apps read it.
- Change: the person can correct any entry.
- Removal and failure were not walked at intake; see Open questions.

## Grants

- A public GitHub repo, commits and open PRs for the bootstrap: "create a
  repo in github and ship it - public is okay" (2026-12-08).
- CI: "create a ci/cd" (2026-12-08).

Not granted: merging, anything in the owner's Apple developer account, and
any later run opening PRs without being asked.

## Proof

| Item | Verification | Who |
| --- | --- | --- |
| Text entry | Typing "a bowl of oats with milk" yields an entry with all five numbers; screenshot kept | Claude, in the simulator |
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

- Removal: when a person deletes an entry in Oat, is it also deleted from
  Apple Health? Is there a "delete everything" action? Owner.
- Failure: when the app cannot read a meal (speech not understood, photo not
  recognised, Health write refused), what does the person see, and is their
  input kept? Owner.
- Are the voice recording and the photo kept after the entry is made, or
  discarded? Owner.
- "All newer models" is read as iOS 26 or later on iPhones that run Apple's
  on-device model. Not confirmed. Owner.
- What may a run do without asking: open PRs, merge them? Owner.

- What does "sync with Apple Health" cover beyond writing logged nutrition:
  should the app also read from Health, and what? Owner.
- Which on-device route gives usable photo recognition on current iOS? To be
  checked against Apple's current documentation once Xcode is installed.
  Claude.
- What do today's trackers get wrong for the owner? It would sharpen the
  Problem section. Owner.
- Is "Oat" free on the App Store? Matters only if the app is published.
  Claude, at that point.
