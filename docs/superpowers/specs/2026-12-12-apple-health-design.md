# Spec: Save meals to Apple Health

From intent: the owner's words of 2026-12-11 and 2026-12-12, quoted below · Status: approved by the owner's answers, 2026-12-12

## Intent

The owner, from their phone: "also, I don't see the app syncing into the apple health", then "yes, apple health next", then "also, can you integrate with apple health".

Asked on 2026-12-12, the owner chose:

- What Oat does with weight and activity: "Write only for now". This slice writes nutrition and reads nothing.
- Where a person turns it on: "Ask at first meal", with a switch in Settings as well.
- One build to the owner's phone with HealthKit switched on in signing: "Yes, go ahead".

Riskiest assumption: a free Apple Personal Team can sign an app with the HealthKit capability. If it cannot, the feature is proven in the simulator only and the phone keeps the build without it; the build to the phone shows which.

## Requirements

1. With Health on, logging a meal writes that meal's nutrition to Apple Health, dated when the meal was eaten: one entry for each nutrient the meal has an amount of.
2. Deleting a meal in Oat removes its entries from Health. Undoing the delete writes them again. Undoing a meal just logged removes them.
3. Changing a logged meal replaces its entries in Health with the changed meal's.
4. Health is off until the person turns it on. After a meal is logged, while Health has never been offered, Oat offers it once, with a way to say yes and a way to say not now. Either answer ends the offer for good.
5. Settings has a switch for it at all times, with one line saying what it does.
6. Turning it on asks iOS for permission to write, then writes every meal already logged, so the person's history is in Health. Doing so twice leaves each meal in Health once.
7. Turning it off stops writing. What is already in Health stays, and the Settings line says so.
8. When Health cannot be written (the person refused in iOS, or the save failed), logging a meal still works; Settings says in plain words that the last save to Health failed and what to do, with a way to try again that writes everything again.
9. Where Health is not on the device, the switch and the offer are not shown.
10. Which nutrient is written as which Health type, and in which Health unit, is data in `data/nutrients.tsv`, not Swift. A nutrient with no Health type is not written.
11. Oat reads nothing from Health and asks for no read permission.
12. The walk (`make shots`) never opens the iOS permission sheet.

## Design

- **Data.** `data/nutrients.tsv` gains two columns: `health_type` (the HealthKit quantity type identifier, for example `HKQuantityTypeIdentifierDietaryProtein`) and `health_unit` (a HealthKit unit string: `g`, `mg`, `mcg`, `kcal`). Both empty means not written; one without the other stops `make data` and names the line. They reach the `nutrient` table and `Nutrient`. A unit test checks every bundled row's type exists in HealthKit and takes its unit, so a typo fails the build's tests, not the phone.
- **Boundary.** One small type in `Oat/Services`, the only file that imports HealthKit. Its interface is four closures, as `KeyStore` and `Listener` are, so tests replace them: is Health on this device; ask to write; write one meal; remove one meal by its id; write all (remove everything Oat wrote, then write the given meals). Writing a meal first removes that meal's entries, so every write is safe to repeat.
- **What is written.** Plain quantity samples, one per nutrient with an amount above zero, start and end at the meal's `eatenAt`, each carrying the meal's id (`HKMetadataKeyExternalUUID`) and nothing else: no title, no words of the meal, no food's name. Removal is `deleteObjects` by that id over every written type. Only the types the person allowed are written and removed; with none allowed, the save fails and Settings says so. No food correlation: nothing Oat or Health shows needs one.
- **State.** Two booleans in `UserDefaults`: Health on, and Health offered. Nothing else is kept; Health is not read back.
- **Screens.** `DayScreen` tells the boundary after each store change that succeeded (log, change, remove, both undos); a failure there is kept as the problem Settings shows and never stops the meal. The offer is state on `DayScreen`, shown in the conversation after a logged meal. `SettingsScreen` owns the switch, its line, the problem and "Try again".
- **Words.** The app names Apple Health, since the person must know where their data goes; it says nothing of how. Exact words are in `DESIGN.md`.
- **Project.** `project.yml` gains the HealthKit entitlement file and `NSHealthUpdateUsageDescription`. No team id is committed.
- **Walk.** Launch arguments set the two defaults (`-healthOffered YES -healthOn NO` on every existing launch, `-healthOffered NO` on the one test that walks the offer and answers "Not now"), through the arguments domain of `UserDefaults`, with no debug code in the app. The walk shows the offer, its going for good, and the Settings switch; it does not turn Health on.

## Policies applied

- CONSTITUTION §IV.3: no correlation, no read path, no per-meal sync state, no interface beyond the closures the screens call.
- CONSTITUTION §IV.6 and the owner's ruling that nutrients live in the database: the Health type and unit of each nutrient are rows, checked by `make nodata` like every other nutrient fact.
- Security, for the reviewer to check by hand: only nutrition amounts, a time and the meal's id go to Health, and no words of the meal; nothing from Health is read; no key, no network; the entitlement file holds only `com.apple.developer.healthkit`.
- The owner's words ruling: the app's words name Apple Health and no other service; this is raised to the owner in the PR.

## Concerns

1. Whether a free Personal Team signs HealthKit. Decided by the build to the phone; the owner said to go ahead.
2. The real permission sheet and the entries in the Health app are proven by hand in a simulator and on the owner's phone, not by the walk. The owner decides whether that is enough.
3. Turning Health off leaves what was written. The owner decides whether off should also remove it.

## Out of scope

Reading weight or activity; changing any target from Health data; a food correlation; removing Health data when the switch goes off; background sync.

## Proof

- Unit tests with the closures replaced: each of requirements 1 to 9 as what the boundary was asked to do and what the screens then say.
- A unit test over the bundled database for requirement 10, against HealthKit's own types and units.
- The walk for requirements 4, 5 and 12, with frames.
- By hand in a test simulator: turn it on, allow, log, change and delete a meal, with screenshots of the Health app's Nutrition data after each.
- On the owner's phone: the build signs and installs with HealthKit, or the refusal is quoted.

## Plan

1. `data/nutrients.tsv`, `tools/build_db.py`, `tools/test_build_db.py`, `OatTests/Fixtures/data/nutrients.tsv`, `data/README.md`: the two columns, validated.
2. `Oat/Model/Nutrient.swift`, `Oat/Persistence/FoodStore.swift`: carry them.
3. `Oat/Services/Health.swift`: the boundary, the only HealthKit import.
4. `Oat/Screens/DayScreen.swift`, `Oat/Screens/SettingsScreen.swift`, `Oat/OatApp.swift`: the calls, the offer, the switch.
5. `Oat/Views/DayView.swift` or `ConversationView.swift`, `Oat/Views/SettingsView.swift`: the offer and the switch.
6. `project.yml`, `Oat/Oat.entitlements`.
7. `OatTests`, `OatUITests`: tests and the walk's steps.
8. `DESIGN.md`, `README.md`: the words and the guide.

Gates: `TZ=UTC make test`, `make design`, `make shots`, `make secrets`.
