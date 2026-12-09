# A model that understands, a database that knows: progress

Where the run is. The master plan holds the facts, this file holds the state, and the goal text carries neither. Updated at
every state change, then committed and pushed.

**Now (2026-12-09 21:50 UTC):** the master plan, this file and the goal are written; no step has started.

Times in this file come from the clock, never typed: `python3 <write-goal>/scripts/progress.py model-and-data now "<text>"` rewrites
this line, `log "<text>"` adds a Log line, `approve "<their words>"` records the owner's words on the master plan when they give them (the run does not wait for them), and
`view` stamps the live view's update (when the repo has one), and `watch` stamps each watch pass.

## Waiting on Yana

Human steps hit and open questions, most blocking first. One line each: the step, and what it unblocks.

- An OpenRouter key in `.env` at the repo root, as `OPENROUTER_API_KEY`. It unblocks plan 2 step 5 and G4, and the walks of plans 3 and 4 (G6). Plan 1, plan 2 steps 1 to 4 and plan 4 do not wait for it. Recommended: a key with a small credit limit, made for Oat alone.

## In flight

Written before it starts, removed when it lands: each dispatched implementer and each step unsafe to run twice (a deploy, a
migration). One line each: what, branch, worktree, command, its model, and the time left ("40m").

- Nothing.

## What is left

Every step still to come, in order, including the ones after the last task (reviews, lanes, PRs, the report). Each with the
time left, read again at every state change.

| Step | Waits on | Time left |
| --- | --- | --- |
| Plan 1: database and layers, 5 steps, its review and PR | nothing | 5h |
| Plan 4: overview, 3 steps, its review and PR | plan 1 | 4h |
| Plan 2 steps 1 to 4: hosted reader, built against replayed answers | plan 1 | 5h |
| Plan 2 step 5 and G4: the real model on forty rows | the key | 1h |
| Plan 3: chat approval and learning, 4 steps, its review and PR | plan 2 | 5h |
| The whole: `evidence/goal.md`, release notes, the guide, the last message | every plan | 2h |

## Steps

A step is ticked only with its evidence file, `docs/superpowers/plans/2026-12-09-model-and-data-evidence/<plan>.<step>.md`, named on its line in
parentheses and passing `check-pr.py`: `- [x] Plan 1 step 1: what (docs/superpowers/plans/2026-12-09-model-and-data-evidence/1.1.md)`. Once every
box is ticked, `docs/superpowers/plans/2026-12-09-model-and-data-evidence/goal.md` gathers every use case's proof, carried forward where its code is unchanged and taken again where it changed, with the goal's release notes and user guide.

- [x] Baselines read (when: the Log)
- [ ] Plan 1 step 1: the reference database and `make data`
- [ ] Plan 1 step 2: the Model layer
- [ ] Plan 1 step 3: the Persistence layer
- [ ] Plan 1 step 4: the day screen on a screen model; the enum and word lists deleted
- [ ] Plan 1 step 5: `make nodata`
- [ ] G1 unit tests
- [ ] G2 no domain data in code
- [ ] G3 the walk
- [ ] G4 match
- [ ] G5 no key in the repo
- [ ] G6 the chat walk
- [ ] G7 periods

## Owner corrections

Every correction Yana gives during the run, in their words, and the kit change that encodes it so it is never given
twice (constitution §VI.10): a commit or PR off main, never on a plan branch, shipped the turn it is given. One any repo
would hit reads "general: <commit or PR>", for a kit session to carry to loopkit.

| When | Their words | Kit change |
| --- | --- | --- |

## Rulings

Decisions the run made alone: `Ruling: <what>; <why>; <cost if wrong>`.

- None yet.

## Log

Newest last, one line per state change, each with its UTC time.

- 2026-12-09 21:50 UTC: plan written; baselines on `meal/days` d97c5e4: 27 unit tests passed, the walk passed, 224 lines of domain data in two Swift files, 0 of 4 periods, match 0 of 40 (unconfirmed).
