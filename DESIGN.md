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
  amber: "#F2B36B"
  blue: "#7DB6E8"
  green: "#A8D672"
  lilac: "#C3A6E8"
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
  bar-amber:
    backgroundColor: "{colors.amber}"
    height: 6px
  bar-blue:
    backgroundColor: "{colors.blue}"
    height: 6px
  bar-green:
    backgroundColor: "{colors.green}"
    height: 6px
  bar-lilac:
    backgroundColor: "{colors.lilac}"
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
  page-dot:
    backgroundColor: "{colors.on-surface}"
    rounded: "{rounded.full}"
    size: 6px
  day-mark:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    typography: "{typography.label}"
    rounded: "{rounded.full}"
    size: 36px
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
- `amber`, `blue`, `green`, `lilac` are the bar colours and the only
  saturated ones. A nutrient's row in `data/nutrients.tsv` names the one its
  bar uses (today carbs, fat, protein and fibre). They mark bars and dots,
  never text or backgrounds of text.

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
nutrient, say "at least"; the card's info button says why, naming no data
source: ""At least" means one of these foods has no value for that
nutrient, so the true amount may be higher."

## Components

- **Card**: glass container for one idea: today's numbers, a meal, a
  suggestion.
- **Big number**: `display` numeral with a `label` unit beside it.
- **Day arrows**: two chevrons beside the title step back or forward by the
  day, week, month or year shown; the forward one is faint on the one that
  holds today. A past day or period has no input bar, only "Back to today";
  so has a week, month or year holding today while a meal waits ("Back to
  today, a meal is waiting"), since the chat shows on today's Day only.
- **Calendar**: the system calendar for picking a day, tinted `primary` so
  its arrows and chosen day are ink, never system blue. A popover at the
  default text sizes; at accessibility sizes a sheet on the sky, the
  calendar in a card, a "Done" button of at least 44 points, and no taller
  than the calendar.
- **Info button**: `info.circle` in a card's header opens a short popover.
  Explanations go there, never as a paragraph on the screen.
- **App icon**: the letter O as a ring of four arcs in the bar colours,
  deepened, on a white disc on the sky. `make icon` redraws it.
- **Day order**: the title row, the nutrition card, then the day's meals.
  The card is as tall as its tallest page, so the meals start under that.
  "Meal logged" above the input bar says a meal went in while the
  meals are out of sight.
- **Nutrition card**: one glass card with a page per tracker group, in the
  order of `data/groups.tsv` (today Main, Limits, Vitamins, Minerals),
  swiped sideways and snapping to a page. The page's group name is the
  card's `label` heading, with the info button at its right where the page
  has one. The next page's edge shows at the right (the one before at the
  left on the last page); the card is a `card-padding` narrower than the
  column so the edge shows. Under the rows, a `page-dot` per page in ink,
  the one shown full, the rest at the bar track's opacity. Every page is
  as tall as the tallest one, at every text size, so the card keeps its
  size and nothing under it moves when the page turns; a shorter page has
  its rows at the top and its dots at the foot, where every page has them.
  A hidden tracker drops from its page; a group with no tracker shown is
  no page, and the card is then as tall as the tallest page left. Nothing inside the card
  scrolls up and down: at the largest text a page taller than the screen
  scrolls with the screen. VoiceOver reads each page's name as a heading
  with "Page 2 of 4"; swiping up or down on the name turns the page.
  Main comes first only because it is first in the data: every page has
  the same weight. The same card shows the day, the daily average of a
  week, month or year, and "This meal alone" under a waiting meal and under
  an open logged meal.
- **Amount field**: digits on a faint tinted box, so they read as something
  to tap and change. A tap selects the whole number, so the first key typed
  replaces it; a tap with nothing typed leaves the amount as it was.
- **Coloured bar**: 6-point pill in a bar colour on a faint track, with
  eaten and target in `label` beside the name.
- **Nutrient bar**: the same pill in muted ink, for a nutrient with no bar
  colour. A page whose rows say two per row (today Vitamins and Minerals)
  sits two to a row with the amount under the bar.
- **Bar track**: the bar's own colour at 18% opacity, full width.
- **Undo bar**: a glass capsule above the input bar, "Meal removed" and
  "Undo", gone after five seconds. Cancel on a waiting meal shows the same
  capsule saying "Not logged." with no button, for the same five seconds,
  so the meal does not vanish without a word.
- **Message line**: a `label` line in ink above the input bar, for what
  Oat could not do, wrapping to as many lines as it needs. No icon, no
  colour.
- **Reading line**: on send the words leave the field at once and show as
  the person's turn, drawn as Said is. Under them, where Oat's reply will
  come, a glass card holds one line in `body` ink: the system's small
  spinner, then what is happening, in fixed words of Oat's own,
  never the model's: "Reading your meal…", then "Working out amounts…"
  once the foods are found. Under Reduce Motion the
  spinner goes and the words say it alone. The turn and the line come into
  sight above the bar at once, with no animated scroll; VoiceOver hears
  "Reading your meal" once. The line stays above the bar whenever the room
  above the bar changes while the meal is read: the keyboard coming up or
  going, or the bar growing. While a
  meal is read the field is empty and faded and takes no change, the
  keyboard stays up, and send and the microphone are faded and off; the
  field's prompt is the same line ("Reading your meal…"), so the bar
  itself says why it takes no typing wherever the day is scrolled, and its
  VoiceOver hint says so too. There is no spinner. The bar is held only
  while the read runs and its turn is in sight: Done on the meal a change
  was sent to, or a move to another day or view, gives the read up and
  frees the bar at once (a new meal's words go back to the field; a
  change's words go with its meal). One whole read is bounded by the
  setting `seconds_to_wait_for_one_meal`. A refusal takes the
  turn and the line away, puts the words back in the field, and VoiceOver
  hears the message. A meal that comes
  from what Oat learned is not read, so it shows none of this.
- **Touch targets**: every button is at least 44 points in both directions,
  whatever the size of its icon.
- **Large text**: at accessibility sizes, every page goes back to one per
  row and every amount sits under its bar.
- **Input bar**: text field with a send button, on a material strip so
  cards scrolling beneath do not show through; with the keyboard up the
  strip reaches under it, so nothing shows in its round top corners. Its `height` is the height
  at one line: the field grows to four lines (`Theme.inputBarLines`) so a
  long meal, and the text kept after a refusal, is read whole, and its
  placeholder wraps like typed text. The microphone sits between the field
  and the send button. A camera button joins it later.
- **Microphone**: `mic.circle` in ink, an outline symbol, never a filled
  pill (the screen's one filled pill stays send, or Log meal while a meal
  waits). It and send (`arrow.up.circle.fill`) read as one pair: two
  circles of the same size and weight, `unit` apart; each keeps a touch
  target of at least 44 points, the microphone's reaching left of its glyph
  and send's right of its own, so neither covers the other. It is there
  wherever the field is (today's Day, and a week, month or
  year holding today while no meal waits), with or without text, faded and
  off while a meal is read. Where the bar says "Back to today" there is no
  microphone either. VoiceOver
  calls it "Start listening". It and the send button grow with the text up
  to the first accessibility size and no further, so at the largest sizes
  the field keeps the room for its text. Send, when it cannot be used, is
  faded like every other control that is off.
- **Listening**: said in words and shape, never by colour or motion alone,
  and with no red: while Oat listens the microphone becomes `stop.circle`
  ("Stop listening"), the field gets a one-point ink outline, and a `label`
  line in ink where the message line goes says "Listening. Your words
  appear in the field." The words heard appear in the field as they come,
  after the text already in it and one space. Send, and the return key, are
  off while Oat listens: the person stops first. After stop, while the last
  words are awaited, the line says "Getting your last words…" in muted ink
  and send stays off. Nothing moves, so Reduce Motion changes nothing.
  VoiceOver hears "Listening" once at the start and "Stopped listening"
  once at the end, never the words as they arrive. A refusal (microphone or
  speech recognition not allowed, not on this phone) is the message line;
  when the person can allow it in Settings, an "Open Settings" text button
  in ink, at least 44 points tall, sits under it and opens Oat's page in
  the Settings app.
- **Strip edge**: the material strip behind the day's bottom controls
  (the reply buttons, the messages, the input bar) fades in over a band above
  it, twice `card-gap` tall at the default text size and scaled with the text, so
  a row half under it fades out instead of being cut. The band is part of
  the strip's height, so the end of the day rests above it, never in it.
  The day has the same strip at the top, under the status bar, its band
  fading downward, so nothing readable sits under the clock; that band is
  twice `card-gap` at every text size, not scaled, so at the largest sizes
  the room goes to the field and its message. The settings sheet has the same
  top strip, so a line scrolled to its top edge fades instead of being cut.
- **Chat**: a meal typed is approved in a chat at the foot of the day, just
  above the input bar, never in a sheet. It belongs to today's input bar: a
  past day shows none of it. Sending moves the chat into view, the words
  sent as its newest turn with the reading line under them, and keeps the
  keyboard up, so a change can be typed at once; at accessibility sizes the
  keyboard goes when the reply comes, so Oat's line and a food have room, and
  a tap in the field brings it back. While a meal waits the empty field is
  one line (two at accessibility sizes, so "Change it, or add a food" is
  whole) and invites a change. Back on today with a meal waiting, the
  waiting reply comes into view, as after sending. Two kinds of turn, both
  glass on the sky, no tails, no avatars, no colour:
  - **Said**: the person's words, `body` ink, right-aligned in a glass box
    with `rounded.control` corners, two `screen-padding`s in from the left.
  - **Reply**: a glass card: Oat's one line in `body` ink, then each food:
    the person's words in `label` muted, the food's short name, its amount field
    and unit, and a hint under a guessed or missing amount ("How much was
    it? This is a guess."). Under the card, "This meal alone" and a
    nutrition card for the meal, with its own pages. Only the newest reply
    has fields and its remove controls; an earlier one is the same card in
    muted ink, each food as one line, "a guess" in words.
- **Dropped note**: when the model takes the words for a new meal, the one
  waiting is dropped and a glass box with `rounded.control` corners over the
  new reply says so in `label` ink, with "Bring it back" beside it (under it
  at accessibility sizes), at least 44 points tall, until the next send,
  Log meal or Cancel, as the undo bar offers Undo.
- **Reply from memory**: a first sentence in the same words as a meal logged
  before comes back at once as the same reply card, its line Oat's own in
  plain words ("From what Oat learned.") where the model's line goes, short
  so the first food's amount stays in sight at the largest text, and its
  amounts as approved, so with no guess hint. No badge, no icon, no colour:
  the line says it. When a food of that meal is no longer in the food table,
  a note in `label` ink after the foods says "A food you logged before is no
  longer in Oat.", so it is never left out silently; after the foods, not in
  the line, so the first amount keeps its place.
- **Learned card**: in settings, under "What Oat learned" in `title3`, a
  glass card: one `body` line (SwiftUI's `.subheadline`, 15 points at the
  default size, as for every `body` text in the app), "Oat remembers the
  meals you log.", a medium line with how many dishes and food
  choices it holds, and a full-width glass pill "Forget what Oat learned".
  With nothing learned the pill reads "Nothing learned yet" and is off, at
  the faded opacity. Forgetting asks first in the card, as "Remove key"
  does: the question says what goes and what stays, then "Keep" and
  "Forget" side by side (stacked, each the full width, at accessibility
  sizes), both glass pills, so "Save" stays the screen's one filled pill.
- **Reply buttons**: "Cancel" and "Log meal", in the strip above the field
  while a meal waits, under a `label` line "Not logged yet.", so the keyboard
  never covers them; side by side, and
  at accessibility sizes stacked, each the full width, so neither label
  wraps. "Log meal" is the screen's one filled pill. While it cannot be used
  (an amount missing) it is a faint tinted pill, `on-surface-muted` at the bar
  track's opacity, with `on-surface-muted` text: a faded ink fill read grey on
  grey.
- **Meal card**: a logged meal, one glass card: its time in `label` muted
  with a `chevron.down` after it, the meal's title in `body`, each food
  and its grams on a line in `label` muted, and the bin at the top right.
  The title is a few words naming the meal ("Oats with milk"), written
  when the meal is read and again when a change to it is saved; a meal
  read with no title that can be shown is headed by the person's own
  words. In the chat the person's turn is always their own words.
  A food is named by its short name ("Whole milk", never the food
  table's "Milk, whole, 3.25% milkfat, with added vitamin D"), here, in
  the reply and in a changed meal's earlier versions; a meal logged
  before short names shows them too.
  The whole card but the bin is one button, at least 44 points tall, that
  opens and closes it; VoiceOver reads the time, the title and the foods,
  then "expanded" or "collapsed". One meal is open at a time.
- **Open meal**: the card's one chevron turns to point up (one glyph
  turned, never two crossfading into an X), and the other meals fade to
  the faded opacity. The card gets no outline: the thread inside it says
  it is open. Opening brings its header to the top of what shows
  (animated, not under Reduce Motion), so its details are seen without
  scrolling; closing moves nothing. The details hang under the header as a
  thread, inside the meal's own card: indented by `card-gap`, with one
  line in muted ink, 2 points wide (`Theme.threadLine`), down their leading
  edge to the last of them, as replies hang under a message. Nothing in
  the thread is a card of its own: no glass in glass. In order: "This meal
  alone" in `label` muted and that meal against the daily targets in small
  rows, two abreast (one at accessibility sizes): the name in `label` ink,
  the bar, the amount under it in muted ink, hidden trackers left out. The
  first group's rows show; "All nutrients" in `label` muted with a
  chevron, at least 44 points tall, shows every group's rows with the
  group's name over each, and then reads "Fewer nutrients". No pages and
  no dots in the thread; a change being read or waiting to be saved (see
  Change bar); then, once it has changed, "Changed 1
  time" ("Changed 2 times") in `label` muted with a chevron, at least 44
  points tall (its target and "All nutrients"'s meet and never overlap),
  which opens the earlier versions under it: a line each, the
  date and time in `label` ink, then in muted ink the foods and grams that
  version held, joined by "; ", or in quotes the words that changed it,
  oldest first. Open on any day; any move (another day, a week, month or
  year, Settings, the calendar), Done or a second tap closes it, and the bar
  goes back to "What did you eat?"; closing it, however it closes, ends
  listening and drops the words typed or heard for a change and not sent. At
  the largest text the open card is as tall as it needs and the day scrolls.
  When the keyboard comes up, the open card's header scrolls to the top of
  what shows, so the meal "Change this meal" is about stays in sight; with a
  change waiting, "Save change" is kept in sight instead.
- **Change bar**: while a meal is open the field's prompt is "Change this
  meal", with the microphone as always, and a "Done" glass pill at least 44
  points tall above the field at the right; VoiceOver calls it "Done changing
  this meal". The day's end rests above the strip, Done included, so the last
  history line is never under the strip's fade. What is sent changes that meal
  only. A logged meal's amounts are the person's: they go to the model as
  said, and a change shows the guess hint only under a food the model says it
  added, or gave a new amount, without one being said. While it is read, the
  words sent show in the thread in quotes, in `body` ink, with the
  reading line under them, flat, where the change will show, and no meal
  opens or closes by its header. The answer waits in
  the thread, under the meal's numbers: Oat's line, each food as the reply shows it with
  its amount field and remove control, "Not saved yet." in `label` ink, and
  "Cancel" and "Save change" as the reply buttons are drawn ("Save change"
  is the screen's one filled pill then). The numbers in the thread are the
  change's while it waits. Save change replaces the meal's foods in place
  and the day's numbers follow; it takes the capsule, as Cancel does, so an
  earlier "Meal logged" and its Undo go. Saving teaches Oat the changed meal
  for the words that meal began with, whichever day it is on: the last meal
  logged or changed with those words wins. A meal logged before Oat kept the
  person's words for each food teaches only the dish, with no words for its
  foods and no food choice, and its foods go to the model with no words.
  Cancel or Done leaves the meal as it was; Done drops a change not saved
  and the words not sent with it. A
  refusal is the message line, the words go back in the field, the meal as
  it was; a refusal that comes after the meal closed or the day moved is not
  shown. One meaning for the bar: no meal opens while a meal waits in the
  chat, nor on today while the field holds words or Oat listens for a new
  meal (its chevron is faded and the header does nothing): those words stay
  a new meal's until they are sent or cleared. A past day's meals still
  open: the new meal's words wait, out of sight, in today's bar. While a
  meal is open, a send changes it, so no meal waits in the chat.
- **Primary button**: the single filled pill on a screen.
- **Title menu**: the title is the way to the other views. It reads
  "Today", the day's name, "This week" and so on, in `title` ink, with a
  `chevron.down` after it, and is at least 44 points tall. A tap opens the
  system menu: Day, Week, Month, Year, the one shown ticked, a divider,
  then Settings. There is no row of view buttons and no gear: Settings opens
  only from this menu, and opening it ends listening. VoiceOver calls it by
  the title and what it does ("Today, change the view"). The back arrow,
  the calendar and the forward arrow sit at the right of the same row; when
  the title and they do not fit across at large text, the title keeps its
  row and they move to the row under it, at the right.
- **Overview order**: for a week, month or year, under the title row, a
  `label` caption like the cards' own ("Daily average of those 3 days", or
  "The one day you logged"), never a second title; then the nutrition card
  at the daily average; then the strip under it. The arrows move by the period shown. The title of the period that
  holds today is "This week", "This month", "This year"; another week is
  the range of its dates as the phone writes one. Every date is written in
  the phone's own order and language. A year's first week, which starts in
  the year before, keeps its day in its ring and names its month in the
  caption under it ("Dec"). "Back to today" opens
  today's Day.
- **Strip**: a glass card under the nutrition card, headed by what its marks count,
  with an info button that explains the rings. A week or a month is its
  days under the weekday initials, in weeks of seven; a year is its weeks,
  named by their first day, a row for each month under the month's short
  name. At accessibility sizes, one mark to a row with its sentence beside
  it, and only the days that have come.
- **Day mark**: a `day-mark` ring of ink around the date, 36 points
  across (`Theme.markSize`) and drawn 3 points thick (`Theme.markLine`), filled clockwise from the top
  (`Theme.markStart`) as far as the share of targets met, with "4 of 5" in
  `label` under it, so it reads without colour; today's (this week's, in a
  year) says "2 of 5 so far". A ring counts only the groups whose row in
  `data/groups.tsv` has `in_ring` 1 (Main and Limits), so a day can fill
  it (owner, 2026-12-12: with every vitamin and mineral counted a full
  ring was "nearly impossible"); the info button names those groups.
  Nothing logged: a dashed ring, 2 points on
  and 3 off (`Theme.markDash`), in muted ink at half strength
  (`Theme.emptyMarkOpacity`), lighter than a logged ring, and no count. A
  year's row of weeks has 36 points for its month's short name
  (`Theme.markRowLabel`), more at larger text sizes. Still to
  come: no ring, the date faint, and it cannot be tapped. Today: a filled
  ink disc inside the ring. VoiceOver reads each as a sentence ("Monday 7
  December, 4 of 5 targets met", "nothing logged", "still to come"). No
  colour but ink.
- **Words**: the app says only what a person does, never how Oat reads a
  meal, which service or model reads it, who pays, where the key is kept
  or what is sent where (owner, 2026-12-10). A refusal is what to do, in
  the fewest words ("Add your key in Settings.", "Try again in a
  minute."). The one service the app names is Apple Health ("Apple
  Health", then "Health"), since a person must know where their meals go;
  it says nothing of how they get there.
- **Health offer**: after a meal is logged, until the person answers it
  once: a glass card at the foot of today's Day, over
  the chat, that asks "Save your meals to Apple Health?" in `body` ink,
  with two glass pills of at least 44 points under it, "Not now" and
  "Save to Health", side by side, one under the other at accessibility
  sizes. Either answer takes the card away for good; "Save to Health"
  also turns the switch in Settings on. Not shown on a past day, a week,
  month or year, or where the device has no Health.
- **Health card**: under "Apple Health" in `title3`, last in Settings,
  only where the device has Health: the switch "Save meals to Health",
  `sky-top` when on, never the system's green and never ink (ink is white
  in the dark, where the switch's white knob vanished on it; owner,
  2026-12-12), and under it, on or off, the
  line "Oat writes the nutrition of each meal you log to Health, and
  removes it there when you delete the meal. Turning this off leaves what
  is already in Health." When a save to Health failed, a `label` line in
  ink, "The last save to Health did not go through. Check that Oat is
  allowed to write nutrition to Health, then try again.", and a glass
  pill "Try again" of at least 44 points; both go once a try works, and
  while the switch is off. The line names no place in the Health app. Only
  amounts, the time eaten and an id go to Health: no word of a meal.
- **Key card**: under "Key" in `title3`: the link "Get a key", the paste
  field, "Save", and once a key is kept, which key and "Remove key". No
  explaining line and no info button.
- **Settings order**: the key card first, so it is on the first screen;
  then "Trackers", a `title3` heading like "Key"; only this heading has an
  info button ("Daily targets. Hide a tracker to take it off the day and the
  overview."), and one glass card per group, named and ordered as the
  pages of the day's nutrition card; then "What Oat learned" and its card;
  then, where the device has Health, "Apple Health" and its card, last.
- **Tracker row**: the name in `body` and under it a `label` note in muted
  ink: "Default", "Yours. Default 50 g", "For reference: 275 g a day. Not
  a target." (the amount the day measures it against, from the data), or
  "Hidden from the day and the overview". Whose target it is is said in
  words, never by colour. Beside the name, the target as an amount field
  (a tinted box at least 44 points tall that grows to show the whole
  number typed, the unit after it) and "Hide" or "Show" in
  ink, at least 44 points. A hidden tracker's name is muted ink and it has
  no field; a reference has no field. "Use default", a glass pill at least
  44 points tall, shows under a changed row. A refusal is a `label` line in
  ink under the row, no colour. At accessibility sizes the name, the field
  and the button sit one under the other. VoiceOver reads the name and note
  as one sentence ("Protein, target 60 g a day, yours; default 50").
- **Keyboard Done**: a number pad has no return key, so "Done" sits above
  the keyboard while a target is being typed, and at no other time; leaving
  a field also keeps what was typed. A tap on an amount field selects the
  whole number, so typing replaces it.
- **Empty period**: a glass card in place of the nutrition card that says
  nothing is logged and what to do, and no strip. Never rows of zeros.

## Do's and Don'ts

- Do give every nutrient the same weight; none is the headline. The same
  goes for the nutrition card's pages: the first is first only because the
  data lists it first.
- Do let the sky show: prefer fewer cards over denser ones.
- Don't use flat white screens with dense rows and dividers.
- Don't add a saturated colour outside the four bar colours.
- Don't put text on a bar colour.
