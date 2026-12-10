# Oat

Read [CONSTITUTION.md](CONSTITUTION.md) first. It is how work is done here.

Wait for the owner before anything that cannot be taken back, and never touch unasked: the owner's Apple developer account, signing and App Store Connect, any paid service, a real phone, creating a GitHub repo, or another repo.

During a /goal run, state is the newest `docs/superpowers/plans/*-progress.md`; read it before acting.

loopkit 0.14.3 is vendored in `.claude/skills/` (adopt, intent, write-goal, analysis-synthesis, optimize); its settings are `.claude/loopkit.json`. The copy is verbatim from loopkit `ae592874`, less `test_goal_kit.py`, which only runs in the kit's own layout. Run its scripts with Python 3.10 or newer, not `/usr/bin/python3`.

Every gate command goes through `make` (`make design`, `make nodata`, `make secrets`, `make test`, `make shots`, and `make build`, `make foods` by hand); CI calls the same targets, except `make build`, `make foods` and `make match`, which it does not run (`make test` runs `make nodata`). `make shots` walks the app with the real on-device model on this Mac; CI has no model and sees only the empty day, so run it here before a UI change is called done. The required checks are in CONSTITUTION §VII.4.

The UX walk is `.claude/agents/walker.md`, on the `ios-simulator` server in `.mcp.json`. It needs Xcode, a booted simulator and Facebook IDB, and the app installed and launched for it.
