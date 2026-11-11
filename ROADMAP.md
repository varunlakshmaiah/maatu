# Maatu roadmap to 100%

Written 2026-11-11. Baseline: 84 of 140 on the side-by-side scoring against Wispr Flow (97) and Superwhisper (120).
The score assumes the built features work; most have only been compiled. `NOTES.md` records what is verified.

Complexity: **S** a sitting, **M** a focused session, **L** several sessions, **XL** a project of its own.
Priority: **P0** blocks everything after it, **P1** closes the gap to the commercial apps, **P2** large features, **P3** blocked on tools or hardware.
Owner: **User** needs the user's voice, hands, phone, accounts or a decision. **Claude** can be built and checked in a coding session.

## Status after the build pass of 2026-11-12

Built by Claude in one pass. "Built" means written, compiled and covered by what the Verified column says; nothing here has been used by the user yet.

| ID | Status | Verified |
|---|---|---|
| B1 Rate limit | Built, deployed | Unit test; binding live |
| B2 Long audio | Built, deployed: WAV over 90 s is cut at quiet moments into 60 s pieces | Unit test; a 163 s file transcribed live in 3 pieces (about 20 s) |
| B3 Mac logic tests | Built: `Maatu --self-test` | 8 checks pass |
| B4 Android smoke test | Built: `scripts/android-smoke.sh` | 5 checks pass on the Android 17 emulator; record, stop and drag did not crash |
| B5 CI | Built: `.github/workflows/ci.yml` | Not run: needs a push |
| B7 Diagnostics | Built on Mac (menu › Copy Diagnostics) | Compiles |
| C1 Mode switching key | Built as one "tap to switch mode" key | Compiles. Separate shortcuts per mode: not built |
| C2 Mode examples | Built, deployed | Unit test |
| C3 Mouse button | Built | Compiles |
| C4 Typing instead of paste | Built | Compiles |
| C5 Claude and Gemini models | Built, deployed (`anthropic:`, `gemini:`) | Against mocks only; need keys |
| C6 Cleanup undo | Built: menu › Replace Last Dictation with Raw Text | Compiles |
| C7 Meeting templates and export | Built: "My template" and Export… | Compiles |
| C9 Level meter | Built: live bars in the recording pill | Compiles. A separate waveform window: not built |
| C10 Preference sync | Built: Library › Gateway › Save to / Load from gateway | Compiles |
| C11 IDE handling | Built as prompt rules for file names and @file in code apps | Not tested on real speech |
| C12 Tone from samples | Built: paste your own messages under Library › Gateway | Unit test |
| C13 Android mode picker and stats | Built | Compiles; app runs on the emulator |
| C15 More languages | Built: any language code; ten added to the pickers | Unit test |

Not built in this pass:

| ID | Why |
|---|---|
| B6 Android microphone after reboot | Needs a real phone to observe; the emulator has no microphone |
| B8 Second provider live | Needs a key from the user |
| C8 Meeting detection and calendar reminders | Left out: needs calendar permission and call-app detection that cannot be checked without real calls |
| C14 MCP with a real client, agent plugin | The MCP endpoint answers JSON-RPC in tests and over curl; no client was connected. No plugin |
| D1 Realtime transcription | Large; needs a streaming provider and key |
| D2 Speaker identification | Large; needs a provider that separates speakers |
| D3 On-device speech on Android | Large |
| D4 Interface design pass | Large; needs the user's taste |
| D5, D6 Audio replay | Waiting on the user's decision about storing audio |
| E1–E4 | Blocked on Xcode, a Windows machine, and Apple accounts |

## Milestone A — Prove what exists (84 → about 104)

Nothing here is new code unless a test fails. Every failure found becomes a fix before moving on.

| ID | Item | Complexity | Priority | Owner | Depends on |
|---|---|---|---|---|---|
| A1 | Voice test in English, Kannada and mixed; decide the speech provider | S | P0 | User | — |
| A2 | Create the `Maatu Dev` signing certificate | S | P0 | User | — |
| A3 | Set a Groq key; verify the Groq adapter on real calls; measure latency | S | P0 | User, then Claude | — |
| A4 | Resolve the Command Mode report on Mac (which key, what the pill shows) | S | P0 | Both | A2 |
| A5 | Walk the Mac checklist: four app types, clipboard restore, hands-free, Esc, retry, modes, tone, context, learning | M | P0 | User, Claude fixes | A2 |
| A6 | Use the Android app for a day: insertion in WhatsApp, browser, notes; Command Mode; retry; after reboot | M | P0 | User, Claude fixes | — |
| A7 | Private mode: download the model, dictate with Wi-Fi off, watch a network monitor | S | P0 | User | A2 |
| A8 | Meetings: one real call; confirm both sides are captured and the summary is sound | S | P0 | User, Claude fixes | A2 |
| A9 | Tag `phase-0` to `phase-5` as each original gate passes | S | P0 | User | A1–A8 |

## Milestone B — Harden (about 104 → 110)

| ID | Item | Complexity | Priority | Owner | Depends on |
|---|---|---|---|---|---|
| B1 | Rate limit on the gateway | S | P0 | Claude | — |
| B2 | Measure the real audio size limit; split long dictations instead of rejecting them | M | P1 | Claude | A1 |
| B3 | Tests for Mac logic: key state machine, correction learning, audio encoding | M | P1 | Claude | — |
| B4 | Tests for Android logic, and a scripted emulator smoke test | M | P1 | Claude | — |
| B5 | CI on GitHub: Worker tests, Mac build, Android build and lint | S | P1 | Claude | B3, B4 |
| B6 | Android microphone after reboot without opening the app | M | P1 | Claude, User tests | A6 |
| B7 | Diagnostics: an error log in each app and a "copy report" button | S | P1 | Claude | — |
| B8 | Second speech provider live (ElevenLabs or Groq) so fallback is real | S | P1 | User key, Claude | A3 |

## Milestone C — Close the feature gap (about 110 → 124)

| ID | Item | Complexity | Priority | Owner | Depends on |
|---|---|---|---|---|---|
| C1 | Per-mode keyboard shortcuts and a cycle-modes key | S | P1 | Claude | A5 |
| C2 | Example pairs (spoken → written) in modes | S | P1 | Claude | — |
| C3 | Mouse-button shortcut | S | P1 | Claude | — |
| C4 | Simulated keypresses for fields that block paste | S | P1 | Claude | — |
| C5 | Claude and Gemini as cleanup models with own keys | M | P1 | Claude, User keys | — |
| C6 | Cleanup level per mode, and one-key undo of the last cleanup | S | P1 | Claude | — |
| C7 | Meeting templates the user writes; export a summary as a Markdown file | S | P1 | Claude | A8 |
| C8 | Meeting detection for call apps, and calendar reminders | M | P1 | Claude | A8 |
| C9 | Recording window with a live waveform; status colours in the menu bar | M | P1 | Claude | — |
| C10 | Sync app-local settings (keys, language, cleanup) through the gateway | S | P1 | Claude | — |
| C11 | IDE handling: file tagging and code-aware formatting in editors | M | P1 | Claude | — |
| C12 | Guided tone setup that learns from sample messages | M | P1 | Claude | — |
| C13 | Android: mode picker on the bubble, stats, notes | M | P1 | Claude | A6 |
| C14 | MCP verified with a real client; a Claude Code plugin for voice answers | M | P1 | Claude | — |
| C15 | Language picker beyond English and Kannada | S | P1 | Claude | — |

## Milestone D — Large features (about 124 → 134)

| ID | Item | Complexity | Priority | Owner | Depends on |
|---|---|---|---|---|---|
| D1 | Realtime transcription: streaming provider and a streaming route on the gateway | L | P2 | Claude, User key | B8 |
| D2 | Speaker identification in meetings | L | P2 | Claude | A8, B8 |
| D3 | On-device speech on Android | L | P2 | Claude, User tests | A6 |
| D4 | Interface design pass for the Mac and Android apps | L | P2 | Claude, User taste | A5, A6 |
| D5 | Decide on optional audio retention for history replay | S | P2 | User | — |
| D6 | Audio replay in history, if D5 says yes | M | P2 | Claude | D5 |

## Milestone E — Platforms and distribution (about 134 → 140)

| ID | Item | Complexity | Priority | Owner | Depends on |
|---|---|---|---|---|---|
| E1 | iOS keyboard | XL | P3 | Claude, User | Xcode installed; Apple developer account |
| E2 | Windows app | XL | P3 | Claude, User | A Windows machine or VM |
| E3 | Notarised Mac build with auto-update | M | P3 | Claude, User | Apple Developer ID |
| E4 | Android release build and update path | S | P3 | Claude | A6 |

## Order of work

1. **A1–A3 first.** They are cheap and they decide the speech provider, which D1 and D2 build on.
2. **B1 alongside A.** The gateway is public and has no rate limit.
3. **A4–A9**, fixing as failures appear. Do not start C before the Mac and Android checklists pass: C adds to code that has not been proven.
4. **B, then C** in ID order. C items are independent of each other and can be done in any order the user prefers.
5. **D** one item at a time; each is big enough to need its own short plan.
6. **E** whenever the tools exist. E1 and E2 do not depend on C or D.

## What cannot be reached by building

- The last point for history needs audio retention, which conflicts with the rule that audio is never stored (D5).
- Reliability is earned by weeks of daily use, not by a feature.
