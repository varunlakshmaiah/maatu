# Maatu — private voice dictation (project plan)

Name: **Maatu** (ಮಾತು, Kannada for speech). A private dictation system: each person runs their own gateway.
Hold a key or tap a bubble, speak, and cleaned-up text lands in whatever app has focus.

Plan written 2026-11-11. No code exists yet.

---

## 1. How this plan was used

The project was built with Claude Code one phase at a time, using the steps below. They are kept as a record.


1. Create an empty git repo and put this file in the root as `docs/plan.md`.
2. Start each session with:
   > Read docs/plan.md and docs/notes.md. Do Phase N only. Stop at the phase gate and tell me how to test it.
3. Claude updates `docs/notes.md` at the end of every session (decisions made, current state, what is next).
4. Do not start a phase until the previous phase's gate has passed and been tagged in git.

`docs/notes.md` is the running record. This file is the plan; change it only when a decision changes.

---

## 2. Working rules for Claude

- Act as a senior full-stack engineer for a solo developer. Use judgment; do not wait for detailed specs.
- Be concise. Lead with the result. Ask at most one clarifying question, and only when a wrong guess is expensive.
- Give complete, runnable code with file paths. No fragments or placeholders.
- Prefer simple, readable solutions. Add a dependency only when it clearly earns its place.
- Handle errors at real boundaries: mic input, network, provider APIs, text insertion.
- Comment the why, not the what.
- Secrets live in environment variables or Worker secrets. Never in code or commits.
- Never run destructive commands (delete, force push, drop, overwrite) without explicit confirmation.
- **Verify current versions and APIs before using them.** Section 10 lists what was checked and when; treat it as a starting point, not as truth.
- Find root causes when debugging. State what was verified versus assumed.
- Finish each session with: what was done, how to run or test it, and the one next step.

---

## 3. Goals, in priority order

1. **Fast**: text appears about one second after releasing the key for a short dictation.
2. **Reliable**: no server of the user's to keep alive; automatic fallback between providers.
3. **Flexible**: models, prompts and providers are settings; agents can use the same endpoint.
4. **Private**: no audio stored anywhere; no third party trains on it; on-device mode later.
5. **Cheap**: near zero monthly cost for one person.

Non-goals: teams, admin, compliance, Windows, a public release, a wake word, live streaming text.

---

## 4. Decisions already made

| Topic | Decision |
|---|---|
| Backend | One Cloudflare Worker acting as a private gateway |
| Default speech model | Whisper large-v3-turbo on Workers AI |
| Second speech model | ElevenLabs Scribe v2 for Kannada and mixed Kannada-English, only if Whisper fails the Phase 0 voice test |
| Cleanup | Small LLM on Workers AI (start with the fast 8B Llama; move up only if quality is poor) |
| Routing | Manual language choice in the client to start; automatic detection can come later |
| Storage | Cloudflare D1 for dictionary and optional text history. Audio is never stored |
| Mac client | Native Swift menu bar app |
| Android client | Native Kotlin app: floating bubble plus Accessibility Service (not a keyboard) |
| iOS client | Later, as a custom keyboard |
| Languages | English, Kannada, and mixed speech |
| Agent integration | Later, through the same endpoint (OpenAI-compatible route, then an MCP tool) |

---

## 5. Architecture

```
Mac app ─────┐
Android app ─┼──HTTPS + bearer token──▶ Cloudflare Worker (gateway)
Agents ──────┘                            ├─ auth
                                          ├─ router (picks provider by language)
                                          ├─ providers/
                                          │    ├─ cloudflare  (Workers AI binding)
                                          │    └─ elevenlabs  (HTTPS, key in secrets)
                                          ├─ cleanup (LLM, per-language rules)
                                          └─ D1 (dictionary, history)
```

Rules that keep this flexible:

- Each provider is an adapter with one job: audio in, `{ text, language }` out.
- Transcription and cleanup are separate steps. Every response returns both raw and cleaned text.
- Clients never know which provider ran, except through a `provider` field in the response.
- If a provider errors or times out, the Worker falls back to the other one.
- If cleanup errors or times out, the Worker returns the raw text rather than failing.

---

## 6. API contract

All routes except `/health` require `Authorization: Bearer <token>`.

### `GET /health`
Returns `{ ok: true, version }`.

### `POST /dictate`
Multipart form.

| Field | Required | Notes |
|---|---|---|
| `audio` | yes | Recorded audio file |
| `language` | no | `en`, `kn`, `mixed`, or `auto` (default `auto`) |
| `mode` | no | `dictate` (default) or `command` (Phase 4) |
| `app` | no | Bundle ID or package name of the focused app (used in Phase 4) |
| `selected_text` | no | Only for `command` mode |
| `cleanup` | no | `full` (default), `light`, or `off` |

Response:

```json
{
  "raw": "um so lets meet tomorrow at uh four",
  "text": "Let's meet tomorrow at four.",
  "language": "en",
  "provider": "cloudflare",
  "timings_ms": { "stt": 0, "cleanup": 0, "total": 0 }
}
```

### `POST /v1/audio/transcriptions`
Matches the OpenAI transcription API shape (multipart `file`, optional `language`, `prompt`) and returns `{ "text": "..." }`. Raw transcript only, no cleanup. This is what agents and third-party tools use.

### Dictionary routes (Phase 2)
`GET /dictionary`, `PUT /dictionary/:id`, `POST /dictionary`, `DELETE /dictionary/:id`.

---

## 7. Data model (D1, added in Phase 2)

```
terms      id, spoken, written, created_at
           -- "doc ploy" → "Dokploy"; `written` values also feed the speech model as context

history    id, created_at, raw, text, language, provider, app, device, duration_ms
           -- text only, optional, can be switched off per client

snippets   id, trigger, content, created_at          (Phase 4)
app_styles app, style                                 (Phase 4; style = casual | neutral | formal | code)
```

Client settings stay on each device: hotkey, default language, cleanup level, history on or off, endpoint URL, token.

---

## 8. Repository layout

```
maatu/
├── docs/plan.md
├── docs/notes.md                  # running record, updated every session
├── worker/
│   ├── wrangler.jsonc
│   ├── package.json
│   ├── src/
│   │   ├── index.ts          # routes
│   │   ├── auth.ts
│   │   ├── router.ts         # picks provider, handles fallback
│   │   ├── cleanup.ts        # prompts and LLM call
│   │   └── providers/
│   │       ├── cloudflare.ts
│   │       └── elevenlabs.ts
│   ├── migrations/           # D1 schema (Phase 2)
│   └── test/
├── mac/                      # Xcode project (Phase 1)
├── android/                  # Gradle project (Phase 3)
├── scripts/
│   └── voice-test.sh         # sends a recording, prints text and timings
└── samples/                  # test recordings, git-ignored
```

---

## 9. Phases

Every phase ends with a **working copy**: something the user can use for real that day. Tag the repo at each gate (`phase-0`, `phase-1`, ...).

### Phase 0 — Gateway and voice test
**Goal:** prove speed and language quality before building any app.

- Worker with `/health`, `/dictate`, `/v1/audio/transcriptions`.
- Bearer token auth. Cloudflare provider only. Cleanup with timeout and raw-text fallback.
- Provider adapter interface in place, so ElevenLabs is one more file later.
- `scripts/voice-test.sh` that posts a recording and prints raw text, cleaned text and timings.

**Working copy:** the user records a voice memo on Mac or phone, runs the script, and gets cleaned text back.

**Gate:**
- Short English dictation returns in about one second end to end.
- The user tests their own voice in English, Kannada and mixed speech.
- Decision recorded in `docs/notes.md`: is Whisper good enough for Kannada, or does Scribe move forward into Phase 1?
- Requests without the token are rejected.

### Phase 1 — Mac app (daily driver)
**Goal:** replace typing on the Mac.

- Menu bar app. Hold a modifier key to record, release to send.
- Small on-screen indicator while recording and while waiting.
- Insert text by clipboard paste, then restore the previous clipboard.
- Settings: hotkey, endpoint URL, token (stored in Keychain), default language, cleanup level.
- Clear errors for: no mic permission, no Accessibility permission, offline, gateway error.

**Working copy:** dictation works in any Mac app.

**Gate:**
- Works in a browser, a chat app, a code editor and a terminal.
- Clipboard contents are restored after each dictation.
- Permissions survive a rebuild (stable signing identity).
- The user uses it for a full day without falling back to typing for long messages.

### Phase 2 — Dictionary, history, second provider
**Goal:** accuracy on the user's own words, and Kannada that works.

- D1 with `terms` and `history`. Dictionary editor in the Mac app.
- Dictionary passed to the speech model as context and applied as replacements after.
- ElevenLabs Scribe v2 adapter. Manual language switch in the Mac app (setting plus a second hotkey).
- Provider fallback both ways. `provider` shown in history.
- History window, with a setting to turn history off.

**Working copy:** Mac dictation that knows the user's vocabulary and handles Kannada and mixed speech.

**Gate:**
- Ten of the user's own names and technical terms transcribe correctly after being added.
- Kannada and mixed test phrases pass the user's own judgment.
- Disabling one provider in config still returns text through the other.

### Phase 3 — Android app
**Goal:** the same dictation on the phone.

- Floating bubble that appears when a text field is focused. Tap to start, tap to stop.
- Accessibility Service for detecting text fields and inserting text; clipboard fallback when insertion fails.
- Language switch on the bubble. Same endpoint, token and dictionary as the Mac.
- Setup screen that walks through: microphone, display over other apps, accessibility, battery exemption.

**Working copy:** dictation works in Android messaging, notes and browser apps.

**Gate:**
- Works in WhatsApp, a browser text field and a notes app.
- The bubble survives the screen turning off and the app being backgrounded.
- A dictionary term added on the Mac works on the phone.

### Phase 4 — Power features
**Goal:** close the gap with Wispr Flow where it is cheap to do so.

- Per-app tone: clients send the focused app; the Worker picks a style from `app_styles`.
- Command Mode: select text, hold a second hotkey, speak an edit ("make this shorter").
- Snippets: say a trigger phrase, insert saved text.
- Better handling of spoken self-corrections in the cleanup prompt.

**Working copy:** both apps, with tone, commands and snippets.

**Gate:** each feature demonstrated on the Mac; tone and snippets also on Android.

### Phase 5 — Private mode on the Mac
**Goal:** dictation with no audio leaving the machine.

- On-device speech model in the Mac app, chosen with a switch.
- Optional local cleanup through Ollama (already installed on the user's Mac).
- Automatic use of on-device mode when offline.

**Working copy:** the Mac app works with Wi-Fi off.

**Gate:** dictation succeeds offline; a network monitor shows no audio traffic in private mode.

### Phase 6 — Agent hooks
**Goal:** make the gateway the ears of the user's agents.

- An MCP `transcribe` tool wrapping the gateway, to sit behind the user's MCP hub.
- A voice command channel: a third mode in the clients that sends the transcript to an agent instead of pasting it.

**Working copy:** an agent transcribes audio through the gateway; a spoken command reaches an agent.

**Gate:** one real task completed by voice end to end (for example, adding a task).

### Phase 7 — iOS (future)
Custom keyboard that hands recording off to the main app, since keyboard extensions are restricted. Scope it properly when the time comes.

---

## 10. What was verified on 2026-11-11 (re-check before use)

| Item | Finding |
|---|---|
| Workers AI Whisper model ID | `@cf/openai/whisper-large-v3-turbo` |
| Whisper input | Base64 audio; optional `language` (auto-detects if omitted), `initial_prompt`, `vad_filter` |
| Whisper price | $0.0005 per audio minute (46.63 neurons) |
| Workers AI free allocation | 10,000 neurons per day |
| Workers AI text models | `@cf/meta/llama-3.3-70b-instruct-fp8-fast` and a fast 8B Llama are listed as production models |
| Workers AI data use | Cloudflare states it does not train on customer content or store it unless a storage service is used |
| ElevenLabs Scribe v2 | Handles Indic-English mixing, keyterm prompting up to 1,000 terms, a "No Verbatim" clean mode |
| Scribe price | Roughly $0.22 to $0.40 per hour depending on source and options |
| Mac on-device option (Phase 5) | WhisperKit now ships from `argmaxinc/argmax-oss-swift` 1.0.0; needs macOS 14+ |
| Android insertion | No standard API for inserting text into other apps; Accessibility Service plus overlay is the approach Wispr Flow uses |

Not yet verified, check in the relevant phase:

- Real latency of Whisper plus cleanup from the user's location (Phase 0).
- Kannada and mixed-speech quality on Workers AI Whisper (Phase 0).
- Maximum audio size per Workers AI request; long dictations may need chunking (Phase 0).
- Exact ElevenLabs API parameters and current pricing (Phase 2).
- Current Android restrictions on Accessibility Services for sideloaded apps, and minimum SDK choice (Phase 3).

---

## 11. Risks

| Risk | Mitigation |
|---|---|
| Gateway too slow to feel instant | Measured in Phase 0 before any app work; faster model or skipping cleanup for short phrases |
| Kannada quality poor on Whisper | Scribe v2 adapter, pulled forward from Phase 2 if needed |
| Android text insertion unreliable | Clipboard fallback; test on the user's actual phone early in Phase 3 |
| Mac loses Accessibility permission on rebuild | Stable signing identity from the first build |
| Android kills the background service | Battery exemption step in setup |
| Token leaks | Single secret, easy to rotate; rate limit on the Worker |
| Cleanup model changes the meaning or answers the dictated text | Strict prompt: rewrite only, never answer, never translate; raw text always returned alongside |
| Provider outage | Two providers with fallback; on-device mode after Phase 5 |

---

## 12. Privacy rules

- Audio is held in memory only, on device and in the Worker. Never written to disk, D1 or logs.
- Worker logs contain timings and provider names, never transcript text.
- History is text only, optional, and deletable.
- The token is stored in the system keychain or keystore on each device.

---

## 13. docs/notes.md template

```
# Maatu — running record

## Current state
Phase: 0 (not started)
Last session: —

## Decisions
- 2026-11-11: Plan agreed. Cloudflare Worker gateway, Whisper default, Scribe v2 for Kannada if needed.

## Phase 0 voice test results
English latency: —
Kannada quality: —
Mixed quality: —
Scribe needed: —

## Open questions
-

## Next step
Phase 0: build the gateway and run the voice test.
```
