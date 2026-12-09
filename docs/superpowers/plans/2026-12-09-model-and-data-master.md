# A model that understands, a database that knows: master plan

Written 2026-12-09 21:50 UTC. Kit: 0.14.3. Ends at: pr. Spec: [2026-12-09-model-and-data-design.md](../specs/2026-12-09-model-and-data-design.md), approved by the owner 2026-12-09.
State lives in [2026-12-09-model-and-data-progress.md](2026-12-09-model-and-data-progress.md); the goal text is
[2026-12-09-model-and-data-goal.md](2026-12-09-model-and-data-goal.md). Baselines below were read at the time above. A fact not read from its
source is marked `(unconfirmed)`, and a step reads it before anything depends on it.

## Asks

Everything the owner asked for, in their words, numbered, each mapped to the use cases that prove it. An ask stated in chat goes
here the same turn. An ask is built and proven, or dropped by the owner by name and date; never parked.

| Ask | The owner's words | Proven by |
| --- | --- | --- |
| A1 | "I need a model to handle this, not code trying to parse through intent" | UC1, UC2, UC11 |
| A2 | "text + structured input/lookup -> model -> {structured output} -> summary / amounts / updates to 'memory' and trackers" | UC1, UC6 |
| A3 | "we can use openrouter models if needed, otherwise the experience will be terrible" | UC5, UC7, UC11 |
| A4 | "remove all measures, units, quantities, foods from code! it all belongs in app db!" | UC9, UC10 |
| A5 | "design a proper data model"; "the same goes towards trackers" | UC9 |
| A6 | "I want in chat approvals" | UC1, UC2 |
| A7 | "I want meals to be learned from the user"; "you can provide user preferences as well" | UC3, UC4, UC12 |
| A8 | "I want to have an overview page today -> week -> month -> year" | UC8 |
| A9 | "usual grams make no sense if those are ingridients / parts of a meal"; "make the model guess the amounts as well" | UC3, UC11 |
| A10 | "build a proper app persistence - model - ... all the standard layers" | UC10 |
| A11 | "Coke is not there?"; "No salt?"; "I said turkey sandwitch"; "raw turkey?"; "250g of milk! 50g of sugar!" | UC11 |
| A12 | "where is voice input?"; "there is still no 'mic' icon on the input box" | UC13 |

## Use cases

What a person or system can do when the goal is done, failure cases included. They are the spine of the evidence: every step
names the use cases it proves, and every changeset's evidence is told by them.

| UC | Who does what, and what they end up with | Surface (ui, service, cli) |
| --- | --- | --- |
| UC1 | A person types a meal and gets a reply in the chat with each food and its amount; they tap Log meal and the day's trackers hold it. Nothing is logged before the tap | ui |
| UC2 | A person with a meal waiting types a change ("no milk", "make it 300 g", "skim, not whole") and gets the whole meal back with that change and nothing else changed | ui |
| UC3 | A person says the words of a dish they approved before and gets that dish at once, amounts included, with no network call | ui |
| UC4 | A person who approved "milk" as skim says a new sentence with milk in it and is offered skim | cli |
| UC5 | A person with no key, a refused key or no connection is told which it is and what to do; what they typed stays in the field and nothing is logged | ui |
| UC6 | The model answers with a food id that is not in the table, or an amount no one could eat; the app says it could not read the meal and shows no invented food or number | cli |
| UC7 | A person pastes their OpenRouter key into settings once; it is kept in the Keychain, shown afterwards only as its last four characters, and can be removed | ui |
| UC8 | A person switches between Day, Week, Month and Year, sees each tracker as a daily average against its target over the days with meals, and taps a day in the strip to open it | ui |
| UC9 | A maintainer changes a default target, a name or a unit in the data folder, or adds a nutrient, runs the build, and the screen follows with no Swift changed, for every tracker the person has not set themselves | cli |
| UC10 | A maintainer runs one check and it fails on a food name, a unit, a gram figure or a nutrient written in Swift, and on a view that reaches a store or a service | cli |
| UC11 | A maintainer runs the match check: thirty sentences and ten changes go through the real model, and each comes back as the foods and gram ranges written beside it | cli |
| UC12 | A person taps "Forget what Oat learned" in settings; their dishes and food choices are gone, their logged meals are not | ui |
| UC13 | A person taps the microphone in the input bar, says a meal, sees their words appear in the field as they speak, and sends or edits them like typed text. Speech is turned to text on the phone; a person who refuses the microphone is told how to allow it and can still type | ui |
| UC14 | A person opens Trackers in settings, changes a daily target, hides a tracker, or puts one back to its default, and the day and overview follow | ui |

## Models

Orchestrator: Fable 5.2, because the design is open across modules (a data model and a layer split that every later plan builds on) and the run is several plans with rulings that build on each other. This is best handled by Fable 5.2. Each step below names its
subagent's model (haiku, sonnet or opus) and why; reviewers run on at least that model.

## Order

| # | Plan | Delivers | Deletes | Touches |
| --- | --- | --- | --- | --- |
| 1 | Database and layers | The reference database built from the data folder; the Model, Persistence, Services, Screen models and Views folders with the day screen moved onto them; trackers read from the database | The nutrient enum, the food word lists, the staples, usual servings and measure words in Swift | Oat, OatTests, tools, data, Makefile |
| 2 | Hosted reader | The meal reader on OpenRouter with find-foods as its lookup and a checked structured answer; the key in settings; the match check | The on-device reader and every rule after it | Oat, OatTests, tools, Makefile |
| 3 | Chat approval and learning | The reply in the chat, changes typed in the same field, dishes and food choices learned on approval and given to the model, forgetting them | The "Is this right?" sheet | Oat, OatTests, OatUITests |
| 4 | Overview | Day, Week, Month, Year on one screen; trackers the person can change | nothing | Oat, OatTests, OatUITests |
| 5 | Voice | A microphone in the input bar that turns speech to text on the phone | nothing | Oat, OatUITests, project.yml |

Each plan is one PR, stacked on the plan it needs. Plan 1 is cut from `meal/days` (PR #9), because PRs #6 to #9 are open and unmerged and hold the day screen this work changes. Each needs the one before, except plan 4, which needs only plan 1 and may run beside plans 2 and 3. Plan 5 needs plan 3. Every plan's PR carries its release notes and updates the "Use it" guide in `README.md` in the same change (§II.9); that is part of each plan's last step.

## Decisions, answered

An unanswered decision stops the run. An answer longer than a row is a decision doc, linked here.

| Decision | Answer the run uses |
| --- | --- |
| Where the OpenRouter key lives | Typed into Oat's settings, kept in the Keychain. The owner's, 2026-12-09. For the run's own checks it is read from a git-ignored `.env` at the repo root, as `OPENROUTER_API_KEY`; the run never creates, buys or prints a key |
| May meal text leave the phone | Yes: the sentence, the pending meal, and the person's dishes and food choices go to OpenRouter. No name, account or device id. The owner's, 2026-12-09: asked "Is that acceptable?", they answered "Yes, send meal text". This contradicts CONSTITUTION §IX.1 and §IX.2 as written; the directive holds for this run (§VIII.3), an edit to both clauses is proposed as its own PR off main, and each PR that sends text cites the break |
| No connection | A dish said before works from memory; anything new says it needs a connection. No on-device fallback. The owner's, 2026-12-09 |
| Which model | `anthropic/claude-haiku-5.5`, read from OpenRouter's public model list 2026-12-09 (tools and structured output supported). Kept as a setting with that default, in the data folder, not in Swift. Every request asks OpenRouter for providers that do not keep or train on the text. The run's recommendation, under Waiting on for the owner to change |
| Limits | The most one food can weigh, how many rows find-foods returns, how many dishes and choices go to the model, and the model's name are rows of `data/settings.tsv`, built into the database as a `setting` table. None is a number in Swift (§IV.6) |
| A tracker's target | The data folder's default until the person sets their own in settings; only what they set is stored. A default changed in data reaches every tracker they have not set |
| Amounts | The model judges each amount from the whole sentence and the food's portions. No table of usual servings. Amounts are learned per dish only. The owner's, 2026-12-09 |
| A change to a dish already learned | Approving the same words again replaces the dish. The newest approval wins |
| Removal of what was learned | One button in settings forgets every dish and food choice and leaves logged meals. Forgetting one dish is out of this goal |
| Sharing | Nothing is shared. Memory stays in the app's own store on the phone |
| A failed or malformed answer | Nothing is logged, the text stays in the field, and the message says to try again. Never a partial meal |
| Meals logged before this change | Kept. A logged food already holds its nutrients by the same keys the data folder uses, so the new store reads old meals; a test opens a store written by `meal/days` and reads its meals. Nothing is reset or deleted |
| Forgetting and text already sent | Forget clears the phone only, and the button's text says so. What was sent to the model before is not recalled. The run's, under Waiting on |
| Portions | From USDA's portion file, into `data/portions.tsv`. The USDA host did not resolve on 2026-12-09; if it still does not, the table ships empty, the model judges amounts unaided, and the gap is listed in the last message |
| General measures (a tablespoon is 15 ml) | No table: the hosted model knows them. The run's, in the spec |
| Where reference data is built | `make data` builds `Oat/oat.sqlite` from `data/`; the file is git-ignored and built before every build and test |
| Prompt text | The reader's instructions are a text file in the bundle, not a Swift string, so wording changes need no code |

## Plan 1: Database and layers

**Measured facts (each with its source and when it was read, from `date -u`)**

- `make test` on `meal/days` d97c5e4: 27 tests passed, 0 failed (2026-12-09 21:35 UTC, this Mac, simulator "Oat walk").
- `make shots` on d97c5e4: 1 walk passed, 50 s (2026-12-09 21:36 UTC).
- Swift holding domain data: `Oat/Nutrient.swift` 79 lines (21 nutrients with names, units and targets), `Oat/FoodData.swift` 145 lines (word lists and staples), read with `grep -c ""` 2026-12-09 21:50 UTC.
- The database builds from `data/` in under 2 s to 4.1 MB: 7793 foods, 21 nutrients (`tools/build_db.py`, 2026-12-09 21:49 UTC).
- Started, not building: branch `data/app-db` holds `data/`, `tools/build_db.py`, `Oat/Catalog.swift` and an in-chat reply view. Step 1 starts from it.
- Nothing is deployed; there is no rollback target.

**Steps**

1. Finish the reference database: `make data` runs `tools/build_db.py data Oat/oat.sqlite`; `make build`, `make test` and `make shots` depend on it; `tools/build_foods.py` reads its nutrient list from `data/nutrients.tsv` and also writes `data/portions.tsv`; `data/settings.tsv` (the limits and the model's name) becomes a `setting` table. Proves UC9. Model: sonnet, a specified script and Makefile change.
2. The layers, as one change because the new values take the names of the old ones and the app cannot build with both: the Model layer (plain values Food, Nutrient, Portion, Nutrition, Tracker, proposed and logged meals in `Oat/Model`, with tests of sums, "at least" and averages); the Persistence layer in `Oat/Persistence` (the food store over the database, and the meal, target and memory stores over the person's store, each one a test can replace; targets made from the nutrients' defaults on first launch); the day screen moved onto a screen model and the stores; the nutrient enum and every word list deleted, in their own commit. The on-device reader stays for this plan only, stripped of its rules. Proves UC9, UC10. Model: opus, a change across modules with a schema.
3. `make nodata`: a script that fails on domain data in `Oat/**/*.swift` (a quoted food name from the table, a unit, a nutrient key, a gram figure) and on a file under `Oat/Views` that imports the store or names a service. Wire it into `make test`. Proves UC10. Model: sonnet, a specified check.

**Gates**

- **G1 unit tests.** `make test` passes with 0 failures within the last code commit. Baseline: 27 passed, 0 failed, read 2026-12-09 21:35 UTC. Source: `make test`.
- **G2 no domain data in code.** `make nodata` prints 0 findings within the last code commit. Baseline: 2 files, 224 lines, read 2026-12-09 21:50 UTC. Source: `make nodata`.
- **G3 the walk.** `make shots` passes within the last code commit. Baseline: 1 passed, read 2026-12-09 21:36 UTC. Source: `make shots`.

**Failures.** A red G1 after the enum goes is a test still naming a nutrient case: rewrite it against the data. A red G2 names its file and line. A store that will not open on the simulator is an old schema: reset that simulator's app data, never the owner's simulator.

**Coverage.** New unit tests per layer; the walk for the day screen.

**Rollback.** Revert the PR.

**Human steps.** None expected.

## Plan 2: Hosted reader

**Measured facts (each with its source and when it was read, from `date -u`)**

- The on-device model with no rules, 12 sentences, 2026-12-09 21:20 UTC: "tea with milk" came back as milk only, 250 g; "ham and cheese sandwich" lost the ham; "a banana" matched a fruit salad. Source: the trial in the session, kept in the spec's Why.
- Match baseline on the thirty sentences and ten changes: 0 of 40 (unconfirmed); step 1 writes the list and reads it with the reader plan 1 leaves.
- `https://openrouter.ai/api/v1/models` answered 200 and listed `anthropic/claude-haiku-5.5` with tools and structured output, 2026-12-09 21:45 UTC.
- No `OPENROUTER_API_KEY` is set on this Mac (`printenv`, 2026-12-09 21:40 UTC).

**Steps**

1. Write `data/match.tsv`: thirty sentences and ten changes, the owner's failures first, each with the foods and gram ranges a person would accept; `make match` runs them and fails on any miss. Read the baseline. Proves UC11. Model: opus, the judgement of what is acceptable.
2. The reader service in `Oat/Services`: one request loop to OpenRouter with find-foods as a tool and a structured answer (food ids, grams, whether stated, the person's words, a one-line reply), given the sentence, the pending meal and what the person has taught Oat. Its transport is replaceable. Tests replay recorded answers. Proves UC1, UC4. Model: opus, an API contract.
3. Check every answer before it is shown: unknown id, implausible amount, empty meal, malformed JSON, HTTP 401, 402, 429 and no connection each have a test and a message. Proves UC5, UC6. Model: opus, input handling at a trust boundary.
4. Settings: paste the key, see its last four characters, remove it; kept in the Keychain. Add `make secrets`, the gitleaks scan CI already runs, and `.env` to `.gitignore`. Proves UC7. Model: sonnet, a specified screen.
5. Delete the on-device reader and its rules; run `make match` with the real model. Proves UC11. Model: sonnet, a deletion and a run.

**Gates**

- **G4 match.** `make match` prints 40 of 40 within the last code commit. Baseline: 0 of 40 (unconfirmed), read by step 1. Source: `make match`.
- **G5 no key in the repo.** The secret scan of the branch prints 0 leaks within the last code commit. Baseline: 0, read 2026-12-09 on `meal/days`. Source: `make secrets`.

**Failures.** A miss in G4 is first a prompt or lookup fault: change the instructions file or what find-foods returns, never add a rule in Swift. A sentence the model cannot get after three different fixes goes to the owner with its answers, and the rest ships. HTTP 402 means the key has no credit: a human step.

**Coverage.** Replay tests for the loop and every refusal; `make match` for the real model.

**Rollback.** Revert the PR.

**Human steps.** The owner puts an OpenRouter key in `.env` as `OPENROUTER_API_KEY`. It unblocks step 5 and G4, and the walks of plans 3 and 4. Steps 1 to 4 do not wait for it.

## Plan 3: Chat approval and learning

**Measured facts (each with its source and when it was read, from `date -u`)**

- The reply view exists on `data/app-db` and its walk failed at typing a change: "Neither element nor any descendant has keyboard focus", `OatUITests/DayFlowTests.swift:43`, 2026-12-09 21:10 UTC.
- Walk baseline: 1 passed on d97c5e4, read 2026-12-09 21:36 UTC.

**Steps**

1. The chat screen model: the sentences said, the pending meal, log, cancel, change. The reply view draws it; the field keeps focus after a send. Delete the sheet. Proves UC1, UC2. Model: opus, state across a screen.
2. Learning: on approval write the dish and each food choice; a dish said again is offered at once; both are given to the reader. Proves UC3, UC4. Model: sonnet, specified writes with tests.
3. "Forget what Oat learned" in settings. Proves UC12. Model: sonnet, a specified button.
4. The walk: type a meal, change it twice, approve, say it again, forget, with a screenshot per step; the UX review by a fresh context. Proves UC1, UC2, UC3, UC5, UC12. Model: opus, the UX review.

**Gates**

- **G6 the chat walk.** `make shots` passes with the steps of step 4 within the last code commit. Baseline: 1 passed without them, read 2026-12-09 21:36 UTC. Source: `make shots`.

**Failures.** A walk that fails for want of a key is the human step of plan 2, not a fault here. A change the model gets wrong is a `data/match.tsv` row and goes back to plan 2.

**Coverage.** Unit tests of the screen model with a replaced reader; the walk.

**Rollback.** Revert the PR.

**Human steps.** The key, as in plan 2.

## Plan 4: Overview

**Measured facts (each with its source and when it was read, from `date -u`)**

- The day screen moves by day with arrows and a calendar (PR #9, d97c5e4). No week, month or year view exists; 0 of 4 periods, read from `Oat/DayView.swift` 2026-12-09.
- The design canvas holds a trends concept: https://claude.ai/artifact/UiL2CLzSVfdr6jAaF9UUaR.

**Steps**

1. Sums over a period in `Oat/Services`: the daily average of each tracker over the days with meals, the count of those days, and per day how many targets were met. Proves UC8. Model: sonnet, specified arithmetic with tests.
2. The overview screen model and view: the Day, Week, Month, Year switch, the arrows and calendar moving by that period, the cards as averages, the strip of days. Built from the canvas with `frontend-design:frontend-design`. Proves UC8. Model: opus, a screen from an open design.
3. Trackers in settings: change a daily target, hide a tracker, put one back to its default; only what the person set is stored. Proves UC14. Model: sonnet, a specified screen.
4. The walk through all four periods with seeded meals and a changed target, and the UX review. Proves UC8, UC14. Model: opus, the UX review.

**Gates**

- **G7 periods.** The walk opens 4 of 4 periods and a day from the strip within the last code commit. Baseline: 0 of 4, read 2026-12-09. Source: `make shots`.

**Failures.** A period with no meals shows its empty state, not zeros. A walk that cannot seed meals without the model uses the store directly in the test's setup, never a hook in the app.

**Coverage.** Unit tests of the sums at period edges (a week across two months, a day with no meals); the walk.

**Rollback.** Revert the PR.

**Human steps.** None expected.

## Plan 5: Voice

**Measured facts (each with its source and when it was read, from `date -u`)**

- The input bar has a text field and a send button and no microphone; 0 speech code in `Oat/` (`grep -rn Speech Oat`, 0 lines, 2026-12-09 22:00 UTC).
- The design canvas holds a listening sheet with a live transcript: https://claude.ai/artifact/UiL2CLzSVfdr6jAaF9UUaR.

**Steps**

1. A speech service in `Oat/Services` over the system's on-device recognition: start, the words so far, stop, and each refusal (microphone, speech) as a message that says how to allow it. Audio is never stored or sent. The usage strings go in `project.yml`. Proves UC13. Model: opus, permissions and a live stream.
2. The microphone in the input bar and the listening state, from the canvas with `frontend-design:frontend-design`; the words land in the same field. Proves UC13. Model: sonnet, a screen from a design.
3. The walk on the simulator as far as it can go (the button, the refusal message, typing still works), the UX review, and what only a real phone can show listed for the owner. Proves UC13. Model: opus, the UX review.

**Gates**

- **G8 voice.** The walk shows the microphone, the listening state and the refusal message, 3 of 3, within the last code commit. Baseline: 0 of 3, read 2026-12-09. Source: `make shots`.

**Failures.** A simulator with no speech input shows the refusal path only; the spoken path is then a human step on a real phone, never faked.

**Coverage.** Unit tests of the service with a replaced recogniser; the walk.

**Rollback.** Revert the PR.

**Human steps.** Speaking a meal on a real phone, which the run cannot do. It holds nothing else.
