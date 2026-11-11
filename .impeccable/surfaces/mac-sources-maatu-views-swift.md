---
version: 1
slug: "mac-sources-maatu-views-swift"
primary_target: "mac/Sources/Maatu/Views.swift"
related_targets: ["mac/Sources/Maatu/Indicator.swift","mac/Sources/Maatu/MaatuApp.swift","android/app/src/main/java/app/maatu/MainActivity.kt","android/app/src/main/java/app/maatu/MaatuService.kt"]
---

# Maatu clients: Mac menu bar app and Android app

Scope: every screen of both native clients (Mac: recording indicator, menu bar panel, settings, library with history, modes, dictionary, snippets, app tone, notes, meetings, files, gateway, first-run setup; Android: floating bubble, home, history, settings). Mode: Operate. Platform: adaptive (macOS HIG for the Mac, Material 3 for Android).

Audience and job: one bilingual (Kannada and English) developer dictating into other apps all day. The windows are visited rarely; the indicator and bubble are seen hundreds of times a day. Success: a state is legible in a glance, setup is finished in one sitting, nothing in Maatu's own windows needs a manual.

Constraints: Mac builds with `swift build` only (no Xcode, no SwiftUI macros, no asset catalogs). Android may use Google's Material Components library; no other dependencies. Audio is never stored, so history shows text only.

Chosen direction: the India Post inland letter card. Unresolved: whether dynamic colour on Android should replace the brand scheme (decided no for now).

## Direction contract

THESIS: A dictation is a letter that seals itself and is delivered to the app you were typing in. The interface refuses the category default of a dark glowing waveform orb and pastel glass: it is printed stationery, calm, with one live red.

OWN-WORLD: Inland-letter blue paper ground (light) or postal-ink navy ground (dark), printed navy ink text, a printed-blue tint for every control, postage red used only while the microphone is live, burnt amber only for a failed delivery. Native system type (SF, Roboto) with tabular figures; condensed caps appear only inside postmarks. Kannada script set in the system Kannada face for ಮಾತು and every Kannada label.

STORY: The user learns once where to press, sees red while speaking, sees a postmark naming the app the text reached, and finds every past letter in history stamped with its time and destination. When a letter fails, the stamp stays amber until they retry or discard it.

FIRST VIEWPORT: Mac menu bar panel, 320 pt wide: wordmark ಮಾತು Maatu with a one-line status (Ready, hold Right Option), a retry row only when a delivery failed, language segmented control and mode menu, the last delivered dictation with its postmark and Copy / Paste raw, the private-mode switch, then a footer of Library, Meetings, Transcribe file, Settings, Quit. Android home: top app bar with the wordmark, a setup checklist only while incomplete, the language and mode chips, a try-it field, the last delivered dictation with its postmark; bottom navigation Home, History, Settings.

FORM: Inland letter card, candidate 4 of 7 on the grounded list; seed:7029795ae02e1067. Signature move: the postmark, a double ring with the destination app on its upper arc and the time at its centre, stamped on delivery in the indicator and bubble and printed on every history row. Raises: postage red is reserved for the live microphone and nothing else (from the orienteering map's course purple); history rows keep a fixed column rhythm and restyle state in place (from the split-flap board); a failed delivery stays lit until noticed (from the gate board).

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
