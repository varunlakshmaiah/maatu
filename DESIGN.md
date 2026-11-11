---
name: Maatu
description: Kannada and English dictation for Mac and Android, set as an India Post inland letter card.
colors:
  paper: "#DCE7F2"
  paper-dark: "#0F1A2B"
  sheet: "#EDF3F9"
  sheet-dark: "#18263D"
  sheet-low: "#E5EDF5"
  sheet-low-dark: "#132036"
  sheet-high: "#F4F8FB"
  sheet-high-dark: "#1E2E48"
  rail: "#CFDDEB"
  rail-dark: "#0B1422"
  rule: "#B4C6DA"
  rule-dark: "#2A3D5A"
  outline: "#7F93AF"
  outline-dark: "#5E7395"
  ink: "#14243D"
  ink-dark: "#E1EAF5"
  ink-secondary: "#45597A"
  ink-secondary-dark: "#9FB3CD"
  tint: "#1F4E9C"
  tint-dark: "#8EB4F2"
  on-tint: "#FFFFFF"
  on-tint-dark: "#0B2550"
  tint-container: "#C9DAF3"
  tint-container-dark: "#21406F"
  on-tint-container: "#0E2550"
  on-tint-container-dark: "#D6E3FA"
  stamp: "#24396E"
  stamp-dark: "#A9C2EC"
  live: "#C41E2E"
  live-dark: "#FF5A62"
  held: "#9A5512"
  held-dark: "#E7A55A"
  on-held: "#FFFFFF"
  on-held-dark: "#2A1600"
  pill: "#121F35"
  pill-text: "#E6EEF8"
  pill-secondary: "#A6B9D3"
  pill-live: "#F03E4A"
  pill-held: "#E7A55A"
  bubble-ink: "#1F4E9C"
  bubble-live: "#E0313E"
  bubble-held: "#C77A2E"
  bubble-paper: "#E6EEF8"
typography:
  wordmark:
    fontFamily: "SF Pro, Roboto, system Kannada face"
    fontSize: "17px"
    fontWeight: 600
  title:
    fontFamily: "SF Pro, Roboto"
    fontSize: "15px"
    fontWeight: 600
  headline:
    fontFamily: "SF Pro, Roboto"
    fontSize: "13px"
    fontWeight: 600
  body:
    fontFamily: "SF Pro, Roboto"
    fontSize: "13px"
    fontWeight: 400
  callout:
    fontFamily: "SF Pro, Roboto"
    fontSize: "12px"
    fontWeight: 400
  pill-title:
    fontFamily: "SF Pro"
    fontSize: "13px"
    fontWeight: 600
  pill-detail:
    fontFamily: "SF Pro"
    fontSize: "11.5px"
    fontWeight: 400
  postmark-time:
    fontFamily: "SF Pro Condensed, sans-serif-condensed"
    fontWeight: 700
    fontFeature: "tnum"
  postmark-arc:
    fontFamily: "SF Pro Condensed, sans-serif-condensed"
    fontWeight: 600
    letterSpacing: "0.12em"
rounded:
  key: "5px"
  field: "6px"
  row: "8px"
  drop: "10px"
  card: "16px"
  full: "9999px"
spacing:
  "6": "6px"
  "8": "8px"
  "12": "12px"
  "16": "16px"
  "20": "20px"
  "24": "24px"
  "28": "28px"
components:
  indicator-pill:
    backgroundColor: "{colors.pill}"
    textColor: "{colors.pill-text}"
    typography: "{typography.pill-title}"
    rounded: "{rounded.full}"
    padding: "8px 14px 8px 9px"
  indicator-seal-live:
    backgroundColor: "{colors.pill-live}"
    textColor: "#FFFFFF"
    rounded: "{rounded.full}"
    size: "26px"
  indicator-seal-held:
    backgroundColor: "{colors.pill-held}"
    textColor: "{colors.pill}"
    rounded: "{rounded.full}"
    size: "26px"
  bubble-ready:
    backgroundColor: "{colors.bubble-ink}"
    textColor: "#FFFFFF"
    rounded: "{rounded.full}"
    size: "44px"
  bubble-listening:
    backgroundColor: "{colors.bubble-live}"
    textColor: "#FFFFFF"
    rounded: "{rounded.full}"
    size: "44px"
  bubble-held:
    backgroundColor: "{colors.bubble-held}"
    textColor: "#FFFFFF"
    rounded: "{rounded.full}"
    size: "44px"
  held-row:
    textColor: "{colors.ink}"
    rounded: "{rounded.row}"
    padding: "10px"
  menu-row-hover:
    backgroundColor: "{colors.tint}"
    textColor: "#FFFFFF"
    rounded: "{rounded.key}"
    padding: "5px 10px"
  card-android:
    backgroundColor: "{colors.sheet}"
    textColor: "{colors.ink}"
    rounded: "{rounded.card}"
    padding: "12px 16px"
  text-field:
    backgroundColor: "{colors.paper}"
    textColor: "{colors.ink}"
    rounded: "{rounded.field}"
    padding: "6px"
  postmark:
    textColor: "{colors.stamp}"
    rounded: "{rounded.full}"
    size: "44px"
  postmark-full:
    textColor: "{colors.stamp}"
    rounded: "{rounded.full}"
    size: "58px"
---

# Design System: Maatu

## Overview

**Creative North Star: "The Inland Letter Card"**

A dictation is a letter that seals itself and is delivered to the app you were typing in. Both clients are printed stationery: pale letter-blue paper by day, postal-ink navy by night, navy ink for text, one printed blue for every control. The system refuses the category default of a dark glowing waveform orb and pastel glass. It is calm, dense and native, with exactly one live red.

The world works in operate mode. Native controls, navigation and type do the work (SwiftUI grouped forms, segmented pickers and menus on the Mac; Material Components 1.12 chips, cards, top app bar and bottom navigation on Android). The world contributes palette, type, density and one signature: the postmark, a tilted double ring that names where the words went and when.

The floating surfaces (the Mac indicator pill and the Android bubble) are the most-seen surfaces, hundreds of times a day, over any app. They keep one look in both appearances so their state reads in a glance.

**Key Characteristics:**
- Paper ground, navy ink, one printed-blue tint; light and dark resolve per appearance from paired values.
- Postage red only while the microphone is live; burnt amber only for a held (failed) delivery.
- System type throughout (SF, Roboto, the system Kannada face); condensed caps only on postmarks.
- The postmark is the single decorative device, and it carries data.
- Floating surfaces are appearance-independent.

## Colors

A cool, low-chroma blue-paper family with two reserved signal colours.

### Primary
- **Printed Blue** (tint / tint-dark): the tint of every control. Mac applies it through the `paper()` modifier on every window; Android maps it to `colorPrimary`. Also used for success text ("Connected", "Saved") and the menu-row hover fill.
- **Letter Blue Container** (tint-container): Android selected chips and secondary containers.

### Secondary
- **Postmark Ink** (stamp / stamp-dark): postmark rings and lettering, and the "other speaker" label in meeting transcripts. Android `colorTertiary`.

### Tertiary
- **Postage Red** (live / live-dark; pill-live, bubble-live on floaters): the live microphone.
- **Burnt Amber** (held / held-dark; pill-held, bubble-held on floaters): a delivery that failed and waits for retry or discard. Android maps `colorError` to it.

### Neutral
- **Letter Paper** (paper): window ground, toolbar and bottom navigation ground.
- **Sheet** (sheet, sheet-low, sheet-high): grouped sections, cards, note fields, the scrolled toolbar on Android. Android maps the surface-container ladder onto them.
- **Rail** (rail): sidebar and toolbar layer, one step darker than paper; Android `colorSurfaceContainerHighest`.
- **Printed Rule** (rule): separators, field borders, the blank postmark, the idle level bar.
- **Outline** (outline): Android `colorOutline`, step-number rings.
- **Navy Ink** (ink): primary text.
- **Secondary Ink** (ink-secondary): notes, captions, section titles, status dots for setup that is merely incomplete. 5:1 or better on paper and sheet in both appearances.
- **Pill Ink** (pill, pill-text, pill-secondary) and **Bubble Paper** (bubble-paper): the floating surfaces' fixed palette.

### Named Rules
**The One Live Red Rule.** Postage red is reserved for the live microphone: the Mac listening seal, the Android listening bubble, the Mac microphone-test level bar while it runs, and the meeting Record button and its status dot while recording. Nothing else uses it.

**The Held Amber Rule.** Burnt amber marks a failed delivery ("held") and stays lit until the user retries or discards. Setup that is merely incomplete uses secondary ink, never amber.

**The Same Over Anything Rule.** The indicator pill and the bubble keep one palette in light and dark, because they float over any app's content.

## Typography

**Display Font:** none. There is no display face.
**Body Font:** SF Pro on the Mac, Roboto on Android (system faces), with the system Kannada face for ಮಾತು and every Kannada label.
**Label/Mono Font:** the condensed system cut (SF condensed width, `sans-serif-condensed`), postmarks only.

**Character:** Native system type at native sizes; the only voice of its own is the franking-machine condensed caps inside the postmark.

### Hierarchy
- **Wordmark** (600, 17 pt; Kannada at 1.18x, baseline aligned): ಮಾತು Maatu, panel header and Android top app bar (TitleLarge).
- **Title** (600, title3 / M3 TitleMedium): empty-state titles, welcome lead.
- **Headline** (600, Mac headline / M3 TitleSmall): section and step titles.
- **Body** (400, Mac body 13 pt / M3 BodyLarge and BodyMedium): dictation text, rows.
- **Callout / Caption** (400, Mac callout 12 pt and caption / M3 BodySmall): notes, status lines, row metadata, always in secondary ink.
- **Pill title / detail** (600 13 pt / 400 11.5 pt): indicator only.
- **Postmark time** (700 condensed, tabular figures; 0.19 of the mark's size with arcs, 0.27 without).
- **Postmark arcs** (600 condensed caps, 0.11 to 0.12 of the mark's size; Android tracks 0.12 em).

### Named Rules
**The Franking Caps Rule.** Condensed caps appear only on postmarks. Everything else is system type in sentence case.

## Layout

Native layout per platform. Mac windows use grouped Forms on paper (`PaperForm`) and split views; the menu bar panel is a fixed 340 pt column of ruled sections padded 16 pt, with a 6 pt-padded footer menu. Settings is 580 x 560 pt with a segmented section Picker at the top (20 pt sides, 14 pt top), not a TabView. Welcome is 560 x 640 pt with 28 pt margins and a numbered step rail.

Android is a single column with 16 dp sides, a top app bar that turns from paper to sheet once scrolled, and bottom navigation (Home, History, Settings). Section titles take 24 dp above and 8 dp below.

Rhythm is 6 / 8 / 12 / 16 with 20 to 28 at window margins. History rows keep a fixed column rhythm: text and metadata on the left, a 58 pt/dp postmark on the right, divider between rows.

## Elevation & Depth

Flat by default. Depth comes from tonal layering (rail below paper below sheet) and printed rules, not shadows. The only shadows are on the floating surfaces, which must lift off arbitrary app content.

### Shadow Vocabulary
- **Indicator lift** (black at 28%, 14 pt blur, 6 pt down): the Mac pill. The NSPanel's own shadow is off.
- **Bubble lift** (black at 33%, 3 dp blur, 1.5 dp down): every Android bubble disc, so it separates from blue app backgrounds.

### Named Rules
**The Only Floaters Lift Rule.** Shadows belong to the indicator and the bubble. Window content stays flat on paper.

## Shapes

Rounded but small inside windows: 5 pt for key caps, hint chips and menu hover; 6 pt for text fields; 8 pt for the held row and note fields; 10 pt for the dashed file drop zone. Android cards use 16 dp with a 1 dp rule stroke. Every signal is a circle: the seal, the bubble, the status dot (7 pt), step markers, and the postmark. The pill is a capsule with an 8% white hairline.

## Components

### Postmark (signature)
A tilted (-7 degrees) double ring in stamp ink. Outer ring 3.2% of size (min 1.2), inner ring 1.4% (min 0.7).
- **Full form, 50 pt/dp and above:** both arcs, the destination app (upper, up to 16 caps) and the detected language or the date (lower), time in the centre. Used at 50 in the indicator, 58 on history rows, and inside the delivered bubble.
- **Small form, below 50:** rings and time only (44 pt in the panel's last-delivery row).
- **Blank:** rings only in rule colour, the empty slot before anything has been delivered.
- **Arrival:** in the indicator it lands with a short press (scale 1.3 to 1, 0.18 s ease-out); reduce-motion skips it.

### Indicator pill (Mac)
Pill-ink capsule, seal on the left (26 pt), title and detail, optional key hint in a 5 pt chip at 8% white. Seal states: live (pill-live, mic glyph, a ring that breathes with the input level), writing (turning white arc), held (pill-held with an exclamation mark), quiet note. Long details wrap at 300 pt.

### Bubble (Android)
44 dp disc. Ready: bubble-ink with a microphone and a bubble-paper language badge. Listening: bubble-live with a level ring and stop square. Writing: ink with a turning 270-degree arc. Delivered: bubble-paper with a full postmark. Held: bubble-held with a retry arrow.

### Buttons
Native only: SwiftUI bordered and borderless buttons tinted printed blue; Material 3 buttons from `colorPrimary`. The meeting Record button retints to live while recording.

### Chips
Android Material 3 Filter chips, single selection, for language and mode; selected uses tint-container.

### Cards / Containers
- **Corner Style:** 16 dp on Android, 8 pt for Mac rows.
- **Background:** sheet on paper.
- **Shadow Strategy:** none (see Elevation & Depth).
- **Border:** 1 rule stroke.
- **Internal Padding:** 12 x 16.

### Held row
Panel row on 10% amber with a 35% amber stroke and an amber exclamation symbol; title in ink, message in secondary ink, Retry and Discard beside it.

### Inputs / Fields
Paper or sheet fill, 6 pt radius, rule stroke. Focus is the system's.

### Navigation
Mac: Library sidebar on rail, panel footer rows that fill with printed blue on hover (white text). Android: bottom navigation on paper with the Material active indicator.

### Status line
A 7 pt dot plus callout text in secondary ink. Dot is tint when ready, secondary ink when setup is incomplete, live only while recording.

## Do's and Don'ts

### Do:
- **Do** take every colour from Ink (Mac) or `res/values` and `res/values-night` colors (Android); light and dark are paired.
- **Do** use native controls and navigation; tint them printed blue.
- **Do** switch the postmark to its small form below 50 pt/dp and use the blank form for an empty slot.
- **Do** set Kannada in the system Kannada face.
- **Do** use a segmented Picker for Mac settings sections.

### Don't:
- **Don't** use postage red for anything but the live microphone.
- **Don't** use amber for incomplete setup; use secondary ink.
- **Don't** give the indicator or bubble appearance-dependent colours.
- **Don't** set condensed caps, or any non-system face, outside postmarks.
- **Don't** add shadows to window content.
- **Don't** use TabView for Mac settings.
