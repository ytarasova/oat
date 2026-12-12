# Lessons for Oat

Corrections only this repo needs. Each run's retro adds to it; `write-goal` reads it.

## A model reads what a person meant; code never does

Given 2026-12-09: "I need a model to handle this, not code trying to parse through intent!" and, of a
sandwich-splitting rule in Swift, "what is this nonsense!!!"

- No Swift decides which foods a sentence holds, how much of each, or what a typed change means. When the model
  reads badly, change the model, its instructions or what it is given, and show the match check that proves it.
- A rule added after the model to cover one reported meal is a symptom patch (§III.1).

## Domain data lives in the data folder and the app's database, never in Swift

Given 2026-12-09: "remove all measures, units, quantities, foods from code! it all belongs in app db!" and "the
same goes towards trackers".

- A food name, a unit, a measure, a serving size, a nutrient, a daily target or a limit in a `.swift` file is a
  defect. `make nodata` fails on one.
- An amount belongs to a food inside a dish, never to a bare food: "usual grams make no sense if those are
  ingredients / parts of a meal".

## Design the data model and the layers before the code

Given 2026-12-09: "design a proper data model" and "build a proper app: persistence, model, all the standard
layers".

- A change that adds a kind of data starts from its table in the spec, approved, not from a type in a view.
- A view draws a screen model. It does not fetch, save or call a service.

## The owner's simulator is theirs

Given 2026-12-09: "why I cant type past first character?" The cause was test runs driving the app in the
simulator the owner was using.

- Tests and walks run on the simulator named "Oat walk", never on another. The Makefile picks it.

## Look at every screenshot before it is shown

Given 2026-12-09, of a calendar squeezed to a sliver in a screenshot that had been attached unread: "!!!"

- Every screenshot taken as evidence is opened and read before its step is called done.

## One code read per behaviour change

Given 2026-12-10, after steps had gone through four and five rounds of review, fix and re-review, each with a
full test and walk run on one simulator: "why so long?" and "can you speed it up?"

- A change that alters behaviour gets one code read by a fresh context and one fix round. Its fixes are read
  again only when the first read found a must-fix. This caps repeat rounds; the two stages constitution §VI.3
  asks of a risky path, correctness then quality, stay.
- No read rounds by a fresh context on the evidence files, the per-step write-ups of what ran and what the
  screenshots show. The PR lists by hash the commits no fresh context read.
- Tests, the walk, the reading of every screenshot, check-pr and CI stay.
- Plans that change the same screens are built one after the other, not side by side: the merge and its reruns
  cost more than building in parallel saves.

## A screen says what a person must do, not how the app works

Given 2026-12-10, of settings and refusal messages that named the model service and explained where a key is
kept and what is sent where: "please remove all the stupid wording around openrouter, etc." and "nobody needs
to know the implementation details there."

- Words a person reads in the app name no service, model or provider, and explain no storage or data flow.
- A refusal says what to do next in one short sentence.
- What leaves the phone is the owner's decision, recorded in the constitution and the PR, not explained on a
  screen unless the owner asks for it there.
