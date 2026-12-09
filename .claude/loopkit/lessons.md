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
