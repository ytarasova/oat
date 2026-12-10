# Oat

Read [CONSTITUTION.md](CONSTITUTION.md) first. It is how work is done here.

Wait for the owner before anything that cannot be taken back, and never touch unasked: the owner's Apple developer account, signing and App Store Connect, any paid service, a real phone, creating a GitHub repo, or another repo.

During a /goal run, state is the newest `docs/superpowers/plans/*-progress.md`; read it before acting.

loopkit 0.14.3 is vendored in `.claude/skills/` (adopt, intent, write-goal, analysis-synthesis, optimize); its settings are `.claude/loopkit.json`. The copy is verbatim from loopkit `ae592874`, less `test_goal_kit.py`, which only runs in the kit's own layout. Run its scripts with Python 3.10 or newer, not `/usr/bin/python3`.

Every gate command goes through `make` (`make design`, `make nodata`, `make secrets`, `make test`, `make shots`, and `make build`, `make foods` by hand); CI calls the same targets, except `make build`, `make foods` and `make match`, which it does not run (`make test` runs `make nodata`). The app reads every meal with the hosted reader (`Oat/Services/HostedReader.swift`): the typed meal goes to OpenRouter with the person's key, so reading needs a connection. `make shots` walks the app here and on CI with no key and no network: the test runner serves recorded answers on 127.0.0.1 (`OatUITests/RecordedReader.swift`) and points the app at them with `OAT_READER_URL`, which only a debug build reads. Run it before a UI change is called done. The required checks are in CONSTITUTION §VII.4.

The UX walk is `.claude/agents/walker.md`, on the `ios-simulator` server in `.mcp.json`. It needs Xcode, a booted simulator and Facebook IDB, and the app installed and launched for it.
