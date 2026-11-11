# Product

<!-- impeccable:product-schema 1 -->

Written 2026-11-12 without an interview: the user asked for the redesign to proceed with no questions. Every fact below comes from the repository (PROJECT_PLAN.md, NOTES.md, ROADMAP.md, the code) or the user's own words in that session; the ones marked *inferred* are the designer's reading and should be confirmed.

## Platform

adaptive

Two native clients with separate design languages: a macOS menu bar app (SwiftUI, built with the Swift command line tools, no Xcode project) and an Android app (Kotlin, Android Views, no Compose, minSdk 29). Both talk to one Cloudflare Worker gateway. iOS and Windows are planned, not built.

## Users

One person: the developer, who dictates in English, Kannada and a mix of both, on a MacBook and an Android phone (a Realme RMX3851). They write code, chat in messaging apps, email, and take notes. They previously used Wispr Flow and want Maatu to replace it and Superwhisper.

## Product Purpose

Hold a key or tap a bubble, speak, and cleaned-up text lands in whatever app has focus. Success is that dictation becomes faster than typing for anything longer than a few words, in every app, in either language, without thinking about the tool.

## Positioning

Private by construction and owned end to end: audio is never stored anywhere, the gateway is the user's own Cloudflare Worker, and every model, prompt and provider is a setting the user controls. Kannada and mixed Kannada–English speech are first-class, not an afterthought. The same endpoint serves the user's own agents.

## Operating Context

- Dictation happens inside other apps. Maatu's own windows are visited rarely: to fix a word in the dictionary, check history, change a setting, record a meeting.
- The moment that matters most is the few seconds between pressing the key and the text landing: the recording indicator and its states are the most-seen surface of the product (*inferred*).
- On the Mac the app lives in the menu bar; on Android it is a floating bubble over other apps plus a setup and settings screen.
- Used across the day, in daylight and at night; the system's light/dark setting decides appearance (*inferred*).

## Capabilities and Constraints

- Dictate (push-to-talk, double-tap hands-free, Esc cancel, retry, auto-send), Command Mode (speak an edit to selected text), modes with their own instructions, automatic tone by app, dictionary with learning, snippets, history with search and redo, stats, notes, meetings with summaries, file transcription, private on-device mode on the Mac.
- Languages: English, Kannada, mixed, auto-detect, and ten more codes.
- Audio is held in memory only. History is text only and optional. Transcript text never goes to logs.
- The Mac app must build with `swift build` alone: no Xcode, no asset catalogs, no SwiftUI macros that need Xcode's plugins (`@State` is replaced by observable objects for that reason).
- The Android app has no third-party dependencies, including no AndroidX or Material Components library; it uses the platform widgets and `Theme.DeviceDefault`.
- Latency is 1–3 s per dictation today; waiting is a real, frequent state.

## Brand Commitments

- Name: **Maatu**, from ಮಾತು, Kannada for speech. The Kannada script is part of the name's meaning.
- No logo, palette or typeface exists yet.

## Evidence on Hand

- No screenshots, testimonials, users or metrics beyond the developer's own use. Measured latencies are in NOTES.md.
- Nothing may claim speed, accuracy or user numbers the notes do not support.

## Product Principles

1. The tool disappears into the task: the best interaction is one the user does not look at.
2. Every state is legible at a glance: listening, working, done, failed, and why.
3. Privacy is visible, not promised: the interface says where audio goes and what is kept.
4. Two languages, one voice: Kannada and English are equal citizens in every label, sample and control.
5. Power without ceremony: advanced controls exist, but the first screen is the common path.

## Accessibility & Inclusion

- VoiceOver and TalkBack labels on every control, including the floating indicator and bubble (*inferred* requirement, already partly in the code).
- Honour Reduce Motion / Remove animations, Dynamic Type / font scale, and increased contrast (*inferred*).
