# A model that understands, a database that knows: progress

Where the run is. The master plan holds the facts, this file holds the state, and the goal text carries neither. Updated at
every state change, then committed and pushed.

**Now (2026-12-10 12:53 UTC):** plan 1: gates and whole-branch review; steps 4.1 and 2.1 in review rounds

Watched: 2026-12-10 13:53 UTC

Times in this file come from the clock, never typed: `python3 <write-goal>/scripts/progress.py model-and-data now "<text>"` rewrites
this line, `log "<text>"` adds a Log line, `approve "<their words>"` records the owner's words on the master plan when they give them (the run does not wait for them), and
`view` stamps the live view's update (when the repo has one), and `watch` stamps each watch pass.

## Waiting on Yana

Human steps hit and open questions, most blocking first. One line each: the step, and what it unblocks.

- An OpenRouter key in `.env` at the repo root, as `OPENROUTER_API_KEY`. It unblocks plan 2 step 5 and G4 (the real model has not read a single meal; the hosted reader is on main since PR #12 with that stated), and the real-model part of plan 3's walk (G6). Recommended: a key with a small credit limit, made for Oat alone.
- Chat approval, your call: with the keyboard up the reply shows the foods and amounts but not the meal's totals ("This meal alone" is one scroll down). A one-line total inside the reply needs a choice of which nutrients stand for a meal; not built. Holds nothing.
- PR #10 (https://github.com/ytarasova/oat/pull/10), the edit to CONSTITUTION §IX.1 and §IX.2 (meal text may leave the phone to be read) and the lessons file, is already on main: the run merged it on 2026-12-09 22:57 UTC under "PRs into main, as they pass", and this line wrongly went on saying it was yours to merge. The words of the two clauses are yours to rule on (§VIII.3): say so and they are changed or the commit (`d375334`) is reverted. Holds nothing.
- Which model reads the meals, and so which provider gets the text. The run uses `anthropic/claude-haiku-5.5` and asks OpenRouter for providers that do not keep or train on it. Say another and it is one row in `data/settings.tsv`. Holds nothing.
- Rulings about people's data for you to see (§VIII.4), each the option that changes least: approving the same words again replaces the learned dish; one button forgets everything learned, forgetting a single dish is not built; nothing is shared; Forget clears the phone only and says so. Holds nothing.
- The app icon: no image model is available to the run, so the ring drawn by code stays unless you supply an image. Holds nothing.

## In flight

Written before it starts, removed when it lands: each dispatched implementer and each step unsafe to run twice (a deploy, a
migration). One line each: what, branch, worktree, command, its model, and the time left ("40m").

- Plan 3 whole-branch review fixes (11 items: Forget stays on when the count fails, dead code from the sheet, two rules kept twice, a waiting meal scrolled into view, a word on Cancel): branch `chat/approval-s2`, worktree `/private/tmp/claude-501/s/498073474943/scratchpad/p3s2`, opus, 1h

## What is left

Every step still to come, in order, including the ones after the last task (reviews, lanes, PRs, the report). Each with the
time left, read again at every state change.

| Step | Waits on | Time left |
| --- | --- | --- |
| Plan 4: PR #13 is open at 290c5cc and passes check-pr; it lands when its CI checks pass | CI | 20m |
| Plan 2 step 5 and G4: the real model on every row of the match list (fifty today). Plan 2's PR #12 is merged | the key | 30m |
| Plan 3: its whole-branch review fixes (in flight), then its PR into main | nothing | 1h 30m |
| Plan 5: its whole-branch review and PR (steps 1 to 3 merged into `voice/input` at c720d4f) | plan 3's PR, which it stacks on | 1h |
| The whole: `evidence/goal.md`, release notes, the guide, the last message | every plan | 2h |

## Steps

A step is ticked only with its evidence file, `docs/superpowers/plans/2026-12-09-model-and-data-evidence/<plan>.<step>.md`, named on its line in
parentheses and passing `check-pr.py`: `- [x] Plan 1 step 1: what (docs/superpowers/plans/2026-12-09-model-and-data-evidence/1.1.md)`. Once every
box is ticked, `docs/superpowers/plans/2026-12-09-model-and-data-evidence/goal.md` gathers every use case's proof, carried forward where its code is unchanged and taken again where it changed, with the goal's release notes and user guide.

- [x] Baselines read (when: the Log)
- [x] Plan 1 step 1: the reference database and `make data` (docs/superpowers/plans/2026-12-09-model-and-data-evidence/1.1.md)
- [x] Plan 1 step 2: the layers (Model, Persistence, the day screen on a screen model); the enum and word lists deleted (docs/superpowers/plans/2026-12-09-model-and-data-evidence/1.2.md)
- [x] Plan 1 step 3: `make nodata` (docs/superpowers/plans/2026-12-09-model-and-data-evidence/1.3.md)
- [x] Plan 1 step 4: the whole-branch review's fixes (docs/superpowers/plans/2026-12-09-model-and-data-evidence/1.4.md)
- [x] Plan 1 step 5: whole-branch review and PR; #11 merged into main as 0f61aee (docs/superpowers/plans/2026-12-09-model-and-data-evidence/1.5.md)
- [x] Plan 2 step 1: `data/match.tsv` and `make match` (docs/superpowers/plans/2026-12-09-model-and-data-evidence/2.1.md)
- [x] Plan 2 step 2: the hosted reader service (docs/superpowers/plans/2026-12-09-model-and-data-evidence/2.2.md)
- [x] Plan 2 step 3: every answer checked before it is shown (docs/superpowers/plans/2026-12-09-model-and-data-evidence/2.3.md)
- [x] Plan 2 step 4: the key in settings, `make secrets` (docs/superpowers/plans/2026-12-09-model-and-data-evidence/2.4.md)
- [ ] Plan 2 step 5: the on-device reader deleted; `make match` with the real model
- [ ] Plan 2: whole-branch review and PR
- [x] Plan 3 step 1: the chat screen model and reply view; the sheet deleted (docs/superpowers/plans/2026-12-09-model-and-data-evidence/3.1.md)
- [x] Plan 3 step 2: learning dishes and food choices (docs/superpowers/plans/2026-12-09-model-and-data-evidence/3.2.md)
- [x] Plan 3 step 3: "Forget what Oat learned" (docs/superpowers/plans/2026-12-09-model-and-data-evidence/3.3.md)
- [x] Plan 3 step 4: the chat walk and its UX review (docs/superpowers/plans/2026-12-09-model-and-data-evidence/3.4.md)
- [ ] Plan 3: whole-branch review and PR
- [x] Plan 4 step 1: sums over a period (docs/superpowers/plans/2026-12-09-model-and-data-evidence/4.1.md)
- [x] Plan 4 step 2: the overview screen model and view (docs/superpowers/plans/2026-12-09-model-and-data-evidence/4.2.md)
- [x] Plan 4 step 3: trackers in settings (docs/superpowers/plans/2026-12-09-model-and-data-evidence/4.3.md)
- [x] Plan 4 step 4: the walk through four periods and its UX review (docs/superpowers/plans/2026-12-09-model-and-data-evidence/4.4.md)
- [ ] Plan 4: whole-branch review and PR
- [x] Plan 5 step 1: the speech service (docs/superpowers/plans/2026-12-09-model-and-data-evidence/5.1.md)
- [x] Plan 5 step 2: the microphone in the input bar (docs/superpowers/plans/2026-12-09-model-and-data-evidence/5.2.md)
- [x] Plan 5 step 3: the voice walk and its UX review (docs/superpowers/plans/2026-12-09-model-and-data-evidence/5.3.md)
- [ ] Plan 5: whole-branch review and PR
- [ ] G1 unit tests
- [ ] G2 no domain data in code
- [ ] G3 the walk
- [ ] G4 match
- [ ] G5 no key in the repo
- [ ] G6 the chat walk
- [ ] G7 periods
- [ ] G8 voice

## Owner corrections

Every correction Yana gives during the run, in their words, and the kit change that encodes it so it is never given
twice (constitution §VI.10): a commit or PR off main, never on a plan branch, shipped the turn it is given. One any repo
would hit reads "general: <commit or PR>", for a kit session to carry to loopkit.

| When | Their words | Kit change |
| --- | --- | --- |
| 2026-12-09 | "I need a model to handle this, not code trying to parse through intent!"; "what is this nonsense!!!" | lessons, "A model reads what a person meant": PR #10. general: PR #10 |
| 2026-12-09 | "remove all measures, units, quantities, foods from code! it all belongs in app db!"; "the same goes towards trackers"; "usual grams make no sense if those are ingridients / parts of a meal" | lessons, "Domain data lives in the data folder": PR #10 |
| 2026-12-09 | "design a proper data model"; "build a proper app persistence - model - ... all the standard layers" | lessons, "Design the data model and the layers before the code": PR #10. general: PR #10 |
| 2026-12-09 | "why I cant type past first character?" | lessons, "The owner's simulator is theirs": PR #10. general: PR #10 |
| 2026-12-09 | "[the squeezed calendar] !!!" | lessons, "Look at every screenshot before it is shown": PR #10. general: PR #10 |

## Rulings

- Ruling, from the owner's words on 2026-12-10 13:35 UTC, "why so long?" then "can you speed it up?", after being offered this cut: from here no owner-read rounds on evidence files, and a fresh code read only for changes that alter behaviour, once, with no second read of its fixes unless the first found a must-fix. Tests, the walk, the screenshot privacy read, check-pr and CI stay. Cost if wrong: an evidence file may carry a wording fault or a should-fix no fresh context saw; each PR body says which commits were not read. The lessons entry for the kit is owed in the wrap-up.

Decisions the run made alone: `Ruling: <what>; <why>; <cost if wrong>`.

- Ruling: plan 1's Model, Persistence and day-screen steps are one step (now step 2), and `make nodata` is step 3; the new values take the names of the old ones (Food, Nutrient, Nutrition), so the app builds with one set or the other and no step between them could run its tests; a larger diff for one review, on opus.
- Ruling: the plan branch `data/app-db` was put back to the last building Swift (92b0df0), keeping the data folder; the starting-material commit b81fcfc did not build and no step could show a test failing first on it; the catalog and the reply view are taken from b81fcfc by the steps that build them.
- Ruling: CONSTITUTION §IX.1 and §IX.2 still say meal text never goes to a cloud model. The owner chose otherwise on 2026-12-09 ("we can use openrouter models if needed"; "Yes, send meal text"), so the directive holds for this run (§VIII.3) and an edit to both clauses is proposed as its own PR off main; costs nothing if refused, the clauses stay and the PR closes.

## Log

Newest last, one line per state change, each with its UTC time.

- 2026-12-09 21:50 UTC: plan written; baselines on `meal/days` d97c5e4: 27 unit tests passed, the walk passed, 224 lines of domain data in two Swift files, 0 of 4 periods, match 0 of 40 (unconfirmed).
- 2026-12-09 21:55 UTC: plan branch data/app-db put back to building Swift (92b0df0, 27 tests pass); plan 1 steps 2 to 4 joined as one step by ruling; step 1 dispatched on sonnet
- 2026-12-09 21:57 UTC: owner's read of the plan, by a fresh opus context: 7 objects, 2 asks; all applied: voice added as plan 5 (A12, UC13, G8), trackers the person can change (UC14), no data reset, limits as data, release notes per PR, PR #10 opened off main with the lessons and the proposed constitution edit
- 2026-12-09 22:05 UTC: step 1.1 built (040bbb5: 13 Python and 27 Swift tests pass on rerun, 14449 USDA portions); review by a fresh sonnet context: no open finding; owner read by a fresh sonnet context: 5 objects (unclear data file columns and setting names, evidence wording), sent back to the implementer
- 2026-12-09 22:07 UTC: step 1.1 merged into data/app-db at 716a094 (final commit 4a1ed11: the two small objects of the owner's second read fixed after its line was written; reviewer no open finding at 21942b8; my rerun 13 Python and 27 Swift tests pass); step 1.2 dispatched on opus
- 2026-12-09 22:09 UTC: owner read of the step 1.2 brief, by a fresh sonnet context: 4 objects (never reset the store, two more layer greps, the unit label as a setting row, the fixture run pinned to Oat walk), 2 asks ruled by the run (make match stays; the memory store is built in plan 3); all sent to the implementer. PR #10 reviewed by a fresh sonnet context, no must-fix; its body passes check-pr locally
- 2026-12-09 22:29 UTC: watch, by a fresh sonnet context: step 1.2 on track at 6e7f4d5, ten commits, no object; evidence, the walk and the mutation run still to come
- 2026-12-09 22:36 UTC: step 1.2 built at 6e7f4d5 (my rerun: 15 Python, 30 Swift tests, the walk pass; screenshots read); correctness review by a fresh opus context: 2 must-fix (a meal logged after midnight vanishes; the build accepts settings the app crashes on) and notes; UX review by a fresh opus context: fails with 2 findings on the other-foods menu; all sent back to the implementer
- 2026-12-09 22:49 UTC: owner, in chat: "please merge without waiting", and asked which, chose "PRs into main, as they pass" (each open PR, #6 to #10 and each plan's PR, bottom up once its checks and reviews are green; steps inside a plan branch keep their reviews). #6 and #7 landed by squash with land-stack.py; main merged up into meal/day (95e2ca8, same files as before); fresh opus reviews of #8 and #9 dispatched
- 2026-12-09 22:54 UTC: step 1.2 round two built at d2407e2 (19 Python, 41 Swift tests by its report); second review by a fresh opus context: 6 must-fix (four of them defects carried from the older screens, found by fresh opus reviews of #8 and #9) and notes; sent back as round three. Ruling: the must-fix findings on #8 and #9 are fixed in plan 1's PR, which rebuilds both screens, and are named as accepted in #8 and #9; fixing them twice on code about to be replaced buys nothing; main holds four known defects between those merges and plan 1's. #8 and #9 runs on Oat walk: 23 and 27 tests pass, both walks pass, no leaks
- 2026-12-09 23:18 UTC: step 1.2 round three at 7b32fbd: my rerun 19 Python, 46 Swift tests, the walk, layer greps empty; both opus reviewers: no must-fix left; UX review by a fresh opus context: fails with 2 (the calendar sheet at the largest text, a heading over nothing after a removal); sent back as the last pass with the notes. Ruling: the target store and Target class leave step 1.2 and are built in plan 4 with the settings screen that calls them; nothing calls them now (constitution IV.5); costs one schema addition later, covered by the old-store test. #10 landed by squash; main merged up into meal/day (3e2f14d); #8 and #9 bodies real, check-pr ok, screenshots on the evidence branch fadbe11
- 2026-12-09 23:32 UTC: #8 landed by squash after a CI fix (the runner's model never answers; on CI the walk stops at the empty day); meal/days merged up, #9's checks running. Step 1.2 last pass at a9dc710 (20 Python, 49 Swift tests by its report): code review by a fresh opus context: 1 open finding (non-ASCII digits in build_db.py); owner read by a fresh sonnet context: 7 objects, 1 ask (the per-100-g divisor in Swift, views that compute, evidence overclaims, README sentence); sent back as a closing pass. Ruling: LoggedItem stays the stored shape of a meal's items and the amount stays named grams; changing the stored shape risks meals already logged; the label a person sees is data
- 2026-12-09 23:50 UTC: #9 landed by squash: main holds #6 to #10. Step 1.2 final at f833d75 (two last findings fixed by the orchestrator, each with a test; my rerun: 20 Python, 55 Swift tests, the walk with 15 screenshots, design 0 errors, layer greps empty); code review by a fresh opus context: no open finding; UX review by a fresh opus context: passes; owner read by a fresh sonnet context: no object; merged into data/app-db at 2afa6da; main merged up into data/app-db at 85f8a5f with the CI walk fix carried over; step 1.3 dispatched on sonnet
- 2026-12-09 23:53 UTC: plan branches overview/periods and reader/hosted cut from data/app-db 85f8a5f; steps 4.1 (sonnet) and 2.1 (opus) dispatched beside 1.3; owner read of the 1.3 and 4.1 briefs by a fresh sonnet context: 6 objects, 3 asks, all sent to the implementers (targets and measure words added to the data check; today counts in an average; a past day is judged by today's targets). Ruling: the period arithmetic lives in Oat/Model, not Oat/Services as the master plan said; it coordinates nothing; costs a move later if it grows a store read. Ruling: make nodata keeps three named exceptions (the field name grams, the on-device reader's prompt until plan 2 deletes it, the four bar colour names) and prints them every run; the owner did not grant them, so they are listed for the owner in the last message
- 2026-12-10 00:12 UTC: step 1.3 final at 656f7b3 (my rerun: 63 Python tests, make nodata 0 findings, 5 printed exceptions); review by a fresh sonnet context over three rounds: no open finding; owner read by a fresh sonnet context: no object; merged into data/app-db at 5910071. Plan 1's gates and a whole-branch review by a fresh opus context are running. Step 4.1 at a0e8448 (76 Swift tests, 14 of 14 mutants rerun): one-line checks with its reviewer and owner's reader. Step 2.1 at 7248a5f (baseline 5 of 40 on my rerun): review by a fresh opus context: 7 must-fix and 9 notes on the rows and the judge (a false pass on row 24, plain bread rejected, an empty cell passing); sent back
- 2026-12-10 00:16 UTC: plan 1 gates on 5910071: 63 Python and 55 Swift tests, the walk passed with 15 screenshots read and pushed to the evidence branch at 943bb25, make nodata 0 findings, design lint 0 errors, gitleaks no leaks. Whole-branch review by a fresh opus context: 13 open findings (2 must-fix: earlier meals would be rescaled if the per-100 g setting row changed; the PR must list what the spec puts here and later plans build); fixes dispatched as step 1.4 on data/app-db-s4, sonnet. Owner read of the briefs for steps 4.2 and 2.2 by a fresh sonnet context: 11 objects, 1 ask; all applied (year strip is weeks per the spec; the model's reply line may hold no digit; more failure messages; timeout and token cap as settings). Step 4.1 merged into overview/periods at 33a1f31 with data/app-db; step 4.2 dispatched, opus
- 2026-12-10 00:16 UTC: step 4.1 is merged and reviewed (evidence 4.1.md, check-pr ok) but its box stays open: its use case UC8 is a screen, proven only by step 4.2's screenshots and UX review, so the box is ticked with step 4.2's evidence
- 2026-12-10 00:22 UTC: step 1.4 at 3aa27b2 (my rerun: 73 Python, 58 Swift tests, make nodata 0 findings); re-review by the whole-branch opus reviewer: 1 open finding (three bad data rows still crash the build with no line); owner read of the branch by a fresh sonnet context: 9 objects, 1 ask. Rulings: a meal gets its own id and its foods keep the food id; groups get their own data file; the nutrient's target is named the default; screen wording leaves the Model; README names the settings that describe foods.tsv, the unread portions and the check's gaps; the stored key per100g stays and ProposalView stays until plan 3 deletes it. Sent back as a second batch. Step 2.1 at f2b1eea (my rerun: 49 Python tests, baseline 4 of 40); re-review by its opus reviewer: 5 open findings; owner read by a fresh sonnet context: 4 objects, 2 asks. Ruling: the match list may grow past forty and the gate is every row. Sent back
- 2026-12-10 00:38 UTC: step 1.4 final at abfaee6 (my rerun: 77 Python and 61 Swift tests, make nodata 0 findings, design lint 0 errors, gitleaks no leaks; the walk passed on the fourth try, alone on the simulator, fifteen screenshots read and pushed to the evidence branch at a0ad8e7); whole-branch review by the opus reviewer over four rounds: no open finding; owner read by a fresh sonnet context: no object; merged into data/app-db at 5cef04c; plan 1's pull request is open as #11 and check-pr passes on its body; CI running. Step 2.1 at 95b97ab (55 Python tests, baseline 6 of 50): its reviewer leaves 1 note on row 35, sent back; owner read at e41f134: no object
- 2026-12-10 00:43 UTC: PR #11 build check failed on CI: a NUL-byte test passed on Python 3.9 here and failed on CI's newer Python; fixed by me at 2d95524 (bad bytes checked before parsing; Python tests pass on 3.9 and 3.12; not read by a reviewer, said in the PR body); CI rerunning. Step 2.1 final at 9b9c3b3 (my rerun: 55 Python tests, baseline 6 of 50); review by its opus reviewer over five rounds: no open finding; owner read: no object at e41f134; merged into reader/hosted with plan 1's head at 01edc7e (one README conflict resolved by hand; app builds, Python tests pass, make match 6 of 50 after the merge). Ruling: the match list may grow and G4 is every row. Steps 2.2 and 2.3 dispatched together on reader/hosted-s2, opus
- 2026-12-10 00:54 UTC: PR #11 second CI failure (rollback did not undo a failed save on CI's simulator): fixed at f1fe5dd, each store change in a context of its own; reviewer read both CI fixes, 1 note on a comment, fixed at b65246d; CI running on b65246d. Step 4.2 at f2cc508: my rerun 63 Python and 89 Swift tests, lint 0 errors, twelve new screenshots read; code review 7 findings (1 must-fix: the walk fails on the first day of a week), UX review passes with 6 should-fix, owner read 5 objects; seventeen fixes sent back with a merge of plan 1's head
- 2026-12-10 01:03 UTC: PR #11 (plan 1) green on b65246d (build, design, secrets, check-pr) and landed into main as 0f61aee by land-stack, under the owner's words that pull requests merge as they pass; branch data/app-db deleted; its body kept as evidence 1.5.md
- 2026-12-10 01:22 UTC: steps 2.2 and 2.3 at e7d592a: my rerun 112 Python and 89 Swift tests; code review 6 findings (1 must-fix: the shared URL session follows redirects, so the key could leave OpenRouter's host), owner read 5 objects; ten fixes sent back. The owner said a local model may be used for testing: Qwen (unsloth/Qwen4-35B-A3B-MLX-4bit) served on 127.0.0.1:8089 from a scratchpad script outside the repo; make match now takes OAT_READER_URL and OAT_READER_MODEL; a 50-row run against it is going. It does not stand in for G4, which names the hosted model
- 2026-12-10 01:30 UTC: local model run of the match list through the hosted reader at e7d592a: 4 of 50 raw (the local server ignores the JSON schema, so answers came wrapped in prose and were refused, as designed); 21 of 50 through a scratchpad proxy that keeps only the JSON object (on-device baseline: 6 of 50). Real finding: the food lookup ranks 'Crackers, milk' before milk and returns nothing unless every word is in a name, so the model spends its turns; five fixes (11 to 15) sent to the implementer. Not G4
- 2026-12-10 01:58 UTC: steps 2.2 and 2.3 at afd7a34: fifteen fixes in (ten from review and owner read, five from the local run); redirect delegate returns nil, read by me. Local Qwen run of the match list on afd7a34: 34 of 50 (21 before the lookup and instruction fixes; on-device 6); remaining misses are mostly answers not in the schema, which the local server does not enforce. Not G4. Step 4.2 at 401a8dd: my rerun 77 Python and 102 Swift; code review 2 new findings, UX passes, owner read closed after my check of the code; four last fixes sent. Rechecks of 2.2/2.3 running
- 2026-12-10 02:08 UTC: steps 2.2 and 2.3 final at 1617bd9 (my rerun: 112 Python, 99 Swift); reviewer over three rounds: no open finding; owner read: 2 objects standing on purpose (hosted model not run, model name unconfirmed); check-pr ok on both; merged into reader/hosted at b917765 and ticked. Step 2.4 (key in settings, make secrets) dispatched, sonnet
- 2026-12-10 02:08 UTC: boxes 2.2 and 2.3 left unticked though merged with check-pr ok: they prove UC1 and UC5, which are ui use cases, and check-goal takes their proof only with the screen's screenshots and a UX review; those come with the app's switch to this reader and the chat walk (as with 4.1 and UC8)
- 2026-12-10 02:27 UTC: step 2.4 at c6a1f80: my rerun 112 Python and 116 Swift, make secrets no leaks, four screenshots read; code review 7 should-fix (password content type invites iCloud sync of the key; the walk's keychain-service switch read in every build; an entitlements file that may not be needed); UX review fails with 2 must-fix (no word on where a key comes from; remove confirmation with no way back); thirteen fixes sent back. Signing: the reviewer finds no account, team, certificate or profile touched
- 2026-12-10 03:03 UTC: step 2.4 final at e64bc6e, merged into reader/hosted at 2b8fe8f and ticked: my rerun 112 Python and 120 Swift, no leaks; reviewer over three rounds no open finding; UX review passes; owner read 6 points on the evidence wording, answered in the file; 14 screenshots read by me and pushed to the evidence branch at 5eb1626. The entitlements file is gone: ad hoc signing alone passes the Keychain tests
- 2026-12-10 03:04 UTC: step 2.5 dispatched (opus; grown past the plan's sonnet because the walk now needs recorded answers served to the app): delete the on-device reader, day screen on the hosted reader, a debug-only reader address so walks run without the key. Simulator runs now take a lock directory, after two walks broke each other
- 2026-12-10 03:11 UTC: Plan 4 steps 1 and 2 landed on overview/periods at ec054d2 (step head deb4119; main joined); reviews clean, 33 screenshots on the evidence branch at dbeb136
- 2026-12-10 03:13 UTC: Decision: plan 4 step 3 (trackers in settings) waits for plan 2 step 5 to land, then reader/hosted is merged into the overview branch once (a trial merge conflicts in OatApp, FoodStore and DayView; step 2.5 changes two of them again). Plan 4 is then stacked on plan 2. Plan 5 step 1 (speech service) dispatched meanwhile on voice/input-s1.
- 2026-12-10 03:41 UTC: Reviews in. Step 2.5 at 3783346: code no must-fix, security clean, UX passes, 12 should-fix sent back. Step 5.1 at 20cbb69: 2 must-fix (the audio tap and the permission handler would trap off the main thread; no test can run them), sent back with 8 more. My reruns matched both implementers (2.5: 112 Python, 119 Swift; 5.1: 77 Python, 70 Swift).
- 2026-12-10 04:27 UTC: Plan 5 step 1 (the speech service) is reviewed and merged into voice/input at 685e049: 76 Swift tests, 28 of 28 planted faults caught, no open review finding; evidence 5.1.md passes check-pr. Its box stays unticked until step 3's walk gives UC13 its screenshots and UX review, as check-goal requires. Plan 2 step 5 is in its third small fix round at 6fe8f61 (no must-fix; UX passes).
- 2026-12-10 04:50 UTC: Plan 2 step 5's code (the on-device reader deleted, the day screen on the hosted reader) is reviewed and merged into reader/hosted at 77b308f: 121 Swift and 112 Python tests, 10 of 10 planted faults caught, UX review passes, no open review finding. Its box stays unticked: the real model has not been run (the key). Steps 2.2 and 2.3 are ticked now that their use cases are proven on the screen. Plan 3 step 1 (chat approval) and plan 4 step 3 (trackers in settings, with reader/hosted merged in) are dispatched.
- 2026-12-10 04:55 UTC: Plan 2 whole-branch review at 77b308f, by a fresh Opus 5.5 context: no must-fix, 5 should-fix. The one that matters for privacy: the system adds a language header and a user-agent with the iOS version to each request, which the code never set and no test saw; the fix sets both to fixed values. The fixes are dispatched on reader/hosted-s6. The model's reply line is left to plan 3 step 1, which is the first to show it.
- 2026-12-10 05:41 UTC: Plan 2's whole-branch review fixes are reviewed and merged into reader/hosted at 2a6a3ac (evidence 2.6.md): 125 Swift and 112 Python tests, 5 of 5 planted faults caught, no open review finding. Requests now carry a fixed User-Agent and Accept-Language; what OpenRouter receives over https is not measured (never contacted). Correction to this file: PR #10 was merged by the run on 2026-12-09 22:57 UTC, not left for the owner as the Waiting line said; the line now says so.
- 2026-12-10 06:02 UTC: PR #12 (plan 2, reader/hosted into main) is open; check-pr, design and secrets pass, build fails on CI at the walk's no-key step (no message shown on the runner; passes on this Mac); a fresh opus context is finding the cause. Plan 3 step 1 (chat approval) built at 27b0371, 128 Swift and 112 Python on the run's own rerun; its reviews: code 1 must-fix (a hand edit during a read is overwritten) and 3 should-fix, UX fails with 1 must-fix (at the largest text the reply is hidden behind the keyboard), owner read 8 objects; one fix round sent.
- 2026-12-10 06:47 UTC: PR #12 (plan 2, the hosted reader) merged into main as 05eaea2 under the owner's 'PRs into main, as they pass': build, check-pr, design and secrets green on 41302e2; G5 holds (make secrets and CI's secrets job: no leaks). CI's first failure was a real fault, not the runner: the return key sent only when the text grew by exactly one character, so a fast last letter with return was swallowed; fixed in 3f68651 with a unit test first, reviewed, test cases added in 41302e2 (127 Swift, 112 Python). Not proven and said first in the PR: the real model has not read a meal (G4, the key).
- 2026-12-10 06:56 UTC: Plan 3 step 1 (chat approval) second round at bfcf901: 139 Swift and 112 Python on the run's own rerun; code re-review 0 must-fix, 1 should-fix; UX review passes with 2 should-fix (a wrongly dropped meal has no way back; a refused change scrolls the reply out of sight); owner read 4 objects. A last small round is sent.
- 2026-12-10 07:22 UTC: Plan 3 step 1 (approval in the chat, the sheet deleted) is reviewed and landed on chat/approval at 0a8eaf1: 142 Swift and 112 Python tests, 20 of 20 planted faults caught at dd605b4 plus the last fix seen red, UX review passes, 53 screenshots on the evidence branch at 9ffbec1; evidence 3.1.md passes check-pr. The real model is still not run. Next: plan 3 steps 2 and 3 (learning, forget) and plan 5 step 2 (microphone in the input bar).
- 2026-12-10 10:10 UTC: Plan 5 steps 1 to 3 (the speech service, the microphone in the input bar, the voice walk) are reviewed and merged into voice/input at c720d4f: 171 Swift tests, 112 Python, 23 of 23 planted faults caught, G8 3 of 3, no open must-fix; evidence 5.1.md, 5.2.md, 5.3.md. No word in any screenshot was spoken: the real recogniser has not run. Left for plan 5: its whole-branch review and PR, stacked on plan 3's.
- 2026-12-10 11:37 UTC: Plan 4 step 3 (trackers in settings) landed on overview/periods at b0ffcd5; 192 Swift and 112 Python tests pass, 21 of 21 mutants killed, 72 screenshots on the evidence branch at ef99258; reviews: 0 must-fix open
- 2026-12-10 11:39 UTC: Plan 4 step 4 done: the walk opens 4 of 4 periods and a day from the strip on b0ffcd5 (gate G7 holds); UX review passes with three should-fixes left open in 4.4.md
- 2026-12-10 11:52 UTC: Plan 3 steps 2 and 3 (learning from the person, Forget what Oat learned) landed on chat/approval at 510680f; 165 Swift and 112 Python tests pass on the run's own rerun, 33 of 33 mutant runs killed, 67 screenshots on the evidence branch at fdf3890; three code reads, 0 must-fix open. Plan 4 whole-branch review: 0 must-fix, 6 should-fix, in a fix round
- 2026-12-10 11:55 UTC: Plan 3 step 4 done: the chat walk passes on 510680f with every step of step 4 (gate G6 holds); UX review of 53 frames passes with five should-fixes carried to the plan's whole-branch fixes
- 2026-12-10 12:29 UTC: Plan 4: whole-branch review (0 must-fix, 6 should-fix, then 2) fixed at 290c5cc: 199 Swift and 112 Python tests on the run's own rerun; PR #13 (overview/periods into main) is open and passes check-pr; CI pending
- 2026-12-10 12:53 UTC: PR #13: check-pr, design and secrets pass on CI; build fails in the trackers walk on the runner (typing into Protein's target: 'Neither element nor any descendant has keyboard focus'); the implementer is finding the cause. Plan 3 whole-branch fixes at 807c4db: 166 Swift and 112 Python on the run's own rerun, 67 frames read; second read 0 must-fix, 4 should-fix, in a last round
