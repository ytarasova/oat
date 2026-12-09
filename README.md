# Oat

A nutrition tracker for iPhone that you talk to. Say or type "a bowl of oats
with milk", or take a photo, and it logs the meal.

Status: one static screen. Logging, voice, photos and Apple Health are not
built yet.

- What it is for: [intent](docs/superpowers/specs/2026-12-08-oat-intent.md)
- How it looks: [DESIGN.md](DESIGN.md)

## Run it

Needs Xcode with the iOS 26 SDK or later, and [mise](https://mise.jdx.dev) activated in your shell.

```sh
mise install      # xcodegen, at the version in mise.toml
xcodegen          # writes Oat.xcodeproj from project.yml
open Oat.xcodeproj
```

The checks CI runs, besides a gitleaks secret scan:

```sh
make design       # lint DESIGN.md
make build        # build for the simulator
make test         # unit tests, in a simulator
make shots        # build, launch in a simulator, save the first screen to shots/
```
