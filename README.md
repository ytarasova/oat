# Oat

A nutrition tracker for iPhone that you talk to. Say or type "a bowl of oats
with milk", or take a photo, and it logs the meal.

- What it is for: [intent](docs/superpowers/specs/2026-12-08-oat-intent.md)
- How it looks: [DESIGN.md](DESIGN.md)

## Run it

Needs Xcode with the iOS 26 SDK or later.

```sh
brew install xcodegen
xcodegen          # writes Oat.xcodeproj from project.yml
open Oat.xcodeproj
```

Check the design file:

```sh
npx @google/design.md@0.4.0 lint DESIGN.md
```
