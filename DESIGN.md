---
version: "alpha"
name: "Oat"
description: "Light, airy, frosted. A sky you log meals onto."
colors:
  primary: "#0F1B2D"
  on-primary: "#FFFFFF"
  surface: "#F4F8FC"
  on-surface: "#0F1B2D"
  on-surface-muted: "#4A5B70"
  sky-top: "#5E9BD6"
  sky-bottom: "#DCE9F5"
  carbs: "#F2B36B"
  fat: "#7DB6E8"
  protein: "#A8D672"
  fibre: "#C3A6E8"
  dark-surface: "#1A1E2B"
  dark-on-surface: "#FFFFFF"
  dark-on-surface-muted: "#B4BBC9"
  dark-primary: "#FFFFFF"
  dark-on-primary: "#0F1B2D"
  dark-sky-top: "#3B2F5C"
  dark-sky-bottom: "#0B0D14"
typography:
  display:
    fontFamily: "SF Pro"
    fontSize: 56px
    fontWeight: "300"
    lineHeight: 60px
    letterSpacing: -1px
  title:
    fontFamily: "SF Pro"
    fontSize: 22px
    fontWeight: "400"
    lineHeight: 28px
  body:
    fontFamily: "SF Pro"
    fontSize: 15px
    fontWeight: "400"
    lineHeight: 20px
  label:
    fontFamily: "SF Pro"
    fontSize: 12px
    fontWeight: "500"
    lineHeight: 16px
rounded:
  card: 24px
  control: 16px
  full: 9999px
spacing:
  unit: 8px
  screen-padding: 20px
  card-padding: 16px
  card-gap: 12px
components:
  screen:
    backgroundColor: "{colors.sky-bottom}"
    textColor: "{colors.on-surface}"
    padding: "{spacing.screen-padding}"
  screen-top:
    backgroundColor: "{colors.sky-top}"
  card:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    typography: "{typography.body}"
    rounded: "{rounded.card}"
    padding: "{spacing.card-padding}"
  card-caption:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface-muted}"
    typography: "{typography.label}"
  card-title:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    typography: "{typography.title}"
  big-number:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    typography: "{typography.display}"
  button-primary:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    typography: "{typography.body}"
    rounded: "{rounded.full}"
    height: 44px
  input-bar:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    typography: "{typography.body}"
    rounded: "{rounded.control}"
    height: 48px
  macro-bar-carbs:
    backgroundColor: "{colors.carbs}"
    height: 6px
  macro-bar-fat:
    backgroundColor: "{colors.fat}"
    height: 6px
  macro-bar-protein:
    backgroundColor: "{colors.protein}"
    height: 6px
  macro-bar-fibre:
    backgroundColor: "{colors.fibre}"
    height: 6px
  nutrient-bar:
    backgroundColor: "{colors.on-surface-muted}"
    height: 6px
  dark-nutrient-bar:
    backgroundColor: "{colors.dark-on-surface-muted}"
    height: 6px
  dark-screen:
    backgroundColor: "{colors.dark-sky-bottom}"
    textColor: "{colors.dark-on-surface}"
  dark-screen-top:
    backgroundColor: "{colors.dark-sky-top}"
  dark-card:
    backgroundColor: "{colors.dark-surface}"
    textColor: "{colors.dark-on-surface}"
    rounded: "{rounded.card}"
  dark-card-caption:
    backgroundColor: "{colors.dark-surface}"
    textColor: "{colors.dark-on-surface-muted}"
  dark-button-primary:
    backgroundColor: "{colors.dark-primary}"
    textColor: "{colors.dark-on-primary}"
    rounded: "{rounded.full}"
---

## Overview

Oat is a nutrition tracker you talk to. The screen is a soft sky: a vertical
gradient with frosted cards floating on it. It should feel light and airy,
with quiet small type. The day is about overall nutrition, so no single
number leads: calories are one row among the nutrients.

References, both supplied by the owner: the Hark screenshots (light: sky
blue, white frosted cards, pill navigation) and a dark aurora-glass nutrition
concept (dark: glowing gradient behind smoky glass cards).

This file is written for a native SwiftUI app. `px` values are points. The
tokens the app uses are mirrored by hand in `Oat/Theme.swift`; change both
together. This file describes the target; `README.md` says what is built.

## Colors

Light is the unprefixed set; `dark-*` is its counterpart. The app follows the
system setting.

- The screen background is a gradient from `sky-top` to `sky-bottom`.
- `surface` is the fallback colour of a card. In the app a card is system
  glass over the gradient, so it picks up the sky behind it.
- `primary` is ink: near-black in light, white in dark. It is used for the
  one filled button on a screen and for text.
- `carbs`, `fat`, `protein`, `fibre` are the only saturated colours. They
  mark macro bars and dots, never text or backgrounds of text.

## Typography

The system font, SF Pro, at light and regular weights. `title` heads a
screen, `body` names things, `label` carries amounts and captions. `display`
is kept for a later screen that has one number to show; the day view has
none. Use Dynamic Type styles in code so text scales with the user's
setting; the sizes here are the default-size values.

## Layout

An 8-point grid. One column of cards with `screen-padding` at the sides and
`card-gap` between them. The text and voice input bar is fixed at the bottom
of the day view, within thumb reach.

## Elevation & Depth

Depth comes from blur and translucency, not from shadows. Two levels only:
the sky, and glass cards on it. Controls inside a card are flat.

## Shapes

Cards use `rounded.card`. Inputs use `rounded.control`. Buttons, tabs and
chips are full pills.

## Motion & Micro-interaction

There is one transition, 350 ms ease-out: new entries and updated numbers
ease into place. Numbers count to their new value. Respect Reduce Motion.

## Voice & Content Strategy

Plain words, sentence case, no exclamation marks. Say "25 of 50 g", not
"50% of protein goal achieved". Never scold: over a limit is said in words
("2,500 mg, 200 over"), not shown in red. When a food has no value for a
nutrient, say "at least".

## Components

- **Card**: glass container for one idea: today's numbers, a meal, a
  suggestion.
- **Big number**: `display` numeral with a `label` unit beside it.
- **Day arrows**: two chevrons beside the title step a day back or forward;
  the forward one is faint on today. A past day has no input bar, only
  "Back to today".
- **Info button**: `info.circle` in a card's header opens a short popover.
  Explanations go there, never as a paragraph on the screen.
- **App icon**: a white bowl on the sky with three grains in the protein,
  carbs and fibre colours. `make icon` redraws it.
- **Day order**: the macros card, then the day's meals, then the limits,
  vitamins and minerals. A meal just logged must be in sight without
  scrolling.
- **Amount field**: digits on a faint tinted box, so they read as something
  to tap and change.
- **Macro bar**: 6-point pill in the macro's colour on a faint track, with
  eaten and reference in `label` beside the name.
- **Nutrient bar**: the same pill in muted ink, for calories, the limits,
  vitamins and minerals. Vitamins and minerals sit two to a row with the
  amount under the bar.
- **Bar track**: the bar's own colour at 18% opacity, full width.
- **Undo bar**: a glass capsule above the input bar, "Meal removed" and
  "Undo", gone after five seconds.
- **Message line**: one `label` line in ink above the input bar, for what
  Oat could not do. No icon, no colour.
- **Touch targets**: every button is at least 44 points in both directions,
  whatever the size of its icon.
- **Large text**: at accessibility sizes, vitamins and minerals go back to
  one per row and every amount sits under its bar.
- **Input bar**: text field with a send button, on a material strip so
  cards scrolling beneath do not show through. A microphone and a camera
  button join it later.
- **Primary button**: the single filled pill on a screen.

## Do's and Don'ts

- Do give every nutrient the same weight; none is the headline.
- Do let the sky show: prefer fewer cards over denser ones.
- Don't use flat white screens with dense rows and dividers.
- Don't add a saturated colour outside the four macro colours.
- Don't put text on a macro colour.
