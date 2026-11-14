# Maatu — running record

## Current state
Phases 0–5 plus a second round of features (2026-11-11) are built. **No gate has been passed**: every gate needs the user's own voice, hands or phone. All work is on `main` locally; the scrubbed history still has to be force-pushed by the user.

Second round, built in one session after comparing Wispr Flow and Superwhisper:

| Area | Built | Verified |
|---|---|---|
| Gateway | Modes (own instructions, language, model, apps/sites), automatic tone by app category, context fields, spoken "new line"/"new paragraph", numbered lists and spoken punctuation in the prompt, settings route, dictionary hints/import/learning, history search/reprocess/retention, stats, notes, meetings + summaries, MCP endpoint, Groq speech provider, own-key cleanup models (groq:, openai:) | 31 unit tests; live: modes, tone, layout commands, stats, MCP tool list. Groq and own-key models against mocks only |
| Mac | Double-tap hands-free, Esc cancel, retry, paste raw, auto-send, microphone picker, sounds, lower volume, launch at login, context and site detection, learning from corrections, mode picker, library (history, modes, dictionary, snippets, app tone, notes, gateway settings), meetings, file transcription, deep links | Compiles; launches; deep link sets a mode through the live gateway. Nothing else exercised |
| Android | Command Mode on selected text, retry after failure, long-press cancel, draggable bubble, bubble size, hidden apps, snooze, context, cleanup and history settings, history screen, test field | Compiles, lint clean. Not run |
| CLI | `scripts/maatu` | history, dict and modes commands run live |

Not built: iOS keyboard (no Xcode on this Mac), Windows app (no Windows machine), on-device speech on Android, realtime transcription, a waveform recording window, per-mode shortcuts, mode example pairs, speaker identification beyond Me/Them, meeting detection and calendar reminders, share links, IDE file tagging, coding-agent plugins, Anthropic and Gemini as cleanup hosts, mouse-button shortcut, simulated keypresses, sync of app-local settings.

First round (phases 0–5):

| Phase | Built | Verified by Claude | Still needs the user |
|---|---|---|---|
| 0 Gateway | Worker live at https://maatu.example.workers.dev | 19 unit tests; live calls with synthetic `say` clips | Own voice in English, Kannada, mixed; Scribe decision |
| 1 Mac app | `mac/`, built with `mac/build.sh` | Compiles; launches; WAV encoder output transcribes through the gateway | Hotkey, paste, clipboard restore, permissions, a day of use; signing identity |
| 2 Dictionary, history, Scribe | D1 tables and routes, ElevenLabs adapter, editors in the Mac app | Live: dictionary replacement, history write/read/delete. ElevenLabs against mocks only | ElevenLabs key; ten own terms; Kannada judgment |
| 3 Android | `android/`, debug APK builds | Android 17 emulator: bubble appears on a focused field in Messages, records, uploads, gateway logs `device=android` | Real phone; text insertion (emulator has no mic, so nothing was ever inserted); WhatsApp, browser, notes; screen-off survival |
| 4 Power features | App tone, Command Mode, snippets, self-correction prompt | Worker tests; live Command Mode call; live self-correction ("Tuesday, no wait, Wednesday" → "Wednesday") | Demonstrate on Mac and Android |
| 5 Private mode | WhisperKit + optional Ollama in the Mac app, automatic when offline | Compiles only | Download the model, test with Wi-Fi off, network monitor |
| 6 Agent hooks | Skipped (the user, 2026-11-11). `/v1/audio/transcriptions` exists from Phase 0 | — | — |

## Decisions
- 2026-11-11: Plan agreed. Cloudflare Worker gateway, Whisper large-v3-turbo on Workers AI as default.
- 2026-11-11: ElevenLabs Scribe v2 for Kannada and mixed speech, only if Whisper fails the Phase 0 voice test.
- 2026-11-11: Manual language routing in clients to start. Provider fallback both ways.
- 2026-11-11: Clients are native: Swift menu bar app (Mac), Kotlin bubble + Accessibility Service (Android). iOS later.
- 2026-11-11: Project named Maatu.
- 2026-11-11: The user: stay on Cloudflare for speech despite 1–3 s latency; ElevenLabs can become the default later. Build all phases in one go, skip MCP.
- 2026-11-11: **Cleanup model is `@cf/meta/llama-3.3-70b-instruct-fp8-fast`**, not an 8B model. No "fast" 8B exists in the catalog, and the 8B fp8 model was slower (1.1–1.9 s vs 0.5–1.1 s per sentence, 7 s vs 1.3 s for a paragraph). Command Mode uses the same model.
- 2026-11-11: No worked example in the cleanup prompt. One was tried and the 8B model copied its content into a real transcript (changed "Tuesday" to "Wednesday").
- 2026-11-11: Cleanup is skipped under 5 words. Its timeout is 2 s + 20 ms per character, capped at 20 s.
- 2026-11-11: Cleanup output is discarded for the raw text when it is empty, under 40% or over 150% (+20 chars) of the raw length.
- 2026-11-11: `mixed` and `auto` send no language to the speech model. `en` and `kn` are forced.
- 2026-11-11: Whisper runs with `vad_filter: true`. Turning it off was measured: no gain on short clips, slower on a 20 s clip.
- 2026-11-11: Provider order is config: `PROVIDERS_EN` and `PROVIDERS_KN` (kn and mixed) in `worker/wrangler.jsonc`. ElevenLabs is skipped while `ELEVENLABS_API_KEY` is unset.
- 2026-11-11: Extra `/dictate` fields beyond the plan's contract: `device`, `history` (`off` to skip). Extra routes: `/snippets`, `/app-styles`, `/history`.
- 2026-11-11: Snippets: a dictation that is only the trigger inserts the saved text uncleaned; a trigger inside a longer sentence is expanded in place after cleanup (the user asked for this).
- 2026-11-11: Command Mode returns an error instead of text when the edit fails, so nothing wrong is pasted over the selection.
- 2026-11-11: Mac app is a Swift package, not an Xcode project (no Xcode on this Mac). `@State` is avoided because its macro plugin ships only with Xcode.
- 2026-11-11: Mac keys: hold Right Option to dictate, add Shift for the second language, hold Right Command for Command Mode. Choices are limited to keys a MacBook keyboard has (Right Option, Right Command, Right Shift, Fn); Right Control removed at the user's request.
- 2026-11-11: Mac audio is 16 kHz mono WAV built in memory.
- 2026-11-11: Android bubble is an accessibility overlay; a microphone foreground service holds background mic access. minSdk 29. No third-party dependencies.
- 2026-11-11: Android token is AES-GCM encrypted with an Android Keystore key.
- 2026-11-11: Audio over 25 MB is rejected with 413 (placeholder limit).
- 2026-11-11: Worker tests run in plain vitest with a fake AI binding and a `node:sqlite` stand-in for D1 that runs the real migrations.
- 2026-11-11: Repository scrubbed for open-sourcing: names, location, the live gateway URL and the D1 database id are replaced with placeholders in every commit. The real Worker config is `worker/wrangler.jsonc` (git-ignored, copied from `wrangler.example.jsonc`). Mac bundle id is now `app.maatu`.
- 2026-11-11: Second round decisions. Modes replace nothing: with no mode the standard cleanup runs. A mode with instructions or translate skips the length guard and the short-phrase skip.
- 2026-11-11: Tone is automatic by category (personal casual, work neutral, email formal, code for editors and terminals), overridable per app or site, and the defaults are gateway settings.
- 2026-11-11: Words learned from corrections are stored as recognition hints only, never as replacements, so a wrong guess cannot rewrite later dictations.
- 2026-11-11: Reprocess works on the stored raw text, because audio is never kept.
- 2026-11-11: Meetings keep text only. Speakers are "Me" (microphone) and "Them" (system audio); audio is transcribed in 20 s pieces, so a word can be cut at a boundary.
- 2026-11-11: Context (text before the cursor, selection, recent clipboard, site) is on by default on the Mac and can be turned off. Password fields are never read.
- 2026-11-11: Provider order and cleanup model moved from deploy config to gateway settings; the deploy config values are the defaults.
- 2026-11-11: Hands-free on the Mac is a double tap of the dictate key; a single quick tap is discarded after half a second.
- 2026-11-12: Third pass (see roadmap.md "Status"). Gateway rate limit is 120 requests a minute per address, checked before the token.
- 2026-11-12: WAV recordings over 90 s are cut into 60 s pieces at the quietest moment near each cut and transcribed four at a time. The speech timeout is now 60 s because a 60 s piece took about 20 s.
- 2026-11-12: Claude cleanup models go through the official Anthropic SDK (`anthropic:<model>`); Gemini, OpenAI and Groq use their OpenAI-style endpoints. All keys are Worker secrets.
- 2026-11-12: `language` accepts any two- or three-letter code, plus mixed and auto.
- 2026-11-12: Mac checks that need no Xcode live in `Maatu --self-test`.
- 2026-11-12: Redesign of both apps, made without questions at the user's request. Direction: the India Post inland letter card. Letter-blue paper, printed navy ink, one printed blue for controls, postage red only while the microphone is live, burnt amber for a failed delivery. Signature: a postmark naming the app the text reached. Contract in .impeccable/surfaces/; product facts in PRODUCT.md.
- 2026-11-12: Mac: menu bar panel replaces the menu; one Library window with a sidebar holds history, notes, meetings, files, modes, dictionary, snippets, app tone and gateway; settings in tabs; a first-run setup window opens when something is missing. A failed dictation stays held (menu bar icon and panel) until retried or discarded.
- 2026-11-12: Mac `--snapshot <dir>` renders every screen in light and dark to PNG; use MAATU_TOKEN in the environment to avoid Keychain prompts. The Keychain token is now read once per launch.
- 2026-11-12: Android now depends on Material Components 1.12 (and with it AndroidX). Bottom navigation Home, History, Settings; the bubble is drawn (BubbleView) instead of a text label.
- 2026-11-14: Reliability pass. The gateway sends audio to a speech provider twice before moving on (not after a missing key or a timeout). Command Mode with nothing heard answers 422 instead of editing the selection. On the Mac, pressing any other key while the dictate key is held cancels the recording silently, so Right Command + C stays a shortcut; a locked hands-free recording is not affected. Android treats a refused connection as offline and waits 90 s for long recordings. None of the Mac and Android changes has been tried with real keys or a real phone.
- 2026-11-14: Quality pass. "New line" and "new paragraph" after a/an/the/this/that and similar words are left as words ("add a new line of code"). The Mac postmark names the app in front when the text lands. Android 13 and later insert through the field's input connection, as a keyboard does, so the rest of the field and its formatting are untouched; older versions still rewrite the field. The Mac self-test checks key handling (16 checks). CI runs scripts/android-smoke.sh on an API 34 emulator. The Mac library screens and the Android providers screen and view builders are in files of their own; no behaviour changed (Mac renders identical, Android providers screen opened on the emulator).
- 2026-11-11: Local secrets: `worker/.dev.vars` and `.env`, both git-ignored.

## Phase 0 voice test results
Synthetic `say` voice, deployed Worker, after the cleanup model change:
5 s English clip: 1.3–2.2 s end to end in the last runs (STT 0.8–1.3 s, cleanup 0.5–0.8 s); earlier the same day STT alone ran 1–4 s.
STT time does not depend on audio length (1.7 s, 5.5 s and 20 s clips all cost 1–3 s). One 502 from Whisper in about 30 calls.

The user's own voice, 2026-11-14, deployed Worker v0.7.3, Cloudflare Whisper:
English latency (the user's voice): 2.1 s at the gateway for a 5 s clip (STT 1.6 s, cleanup 0.5 s). Correct; cleanup fixed one mishearing ("dock" → "dog").
Kannada quality: fails. Forced `kn`, Whisper hears the words but writes them in Latin letters ("Ivatto Shaniwara, Nala Banuwara" for ಇವತ್ತು ಶನಿವಾರ, ನಾಳೆ ಭಾನುವಾರ), 3.9–6.0 s for an 8 s clip. With `auto` or `mixed` it detects Hindi and writes Devanagari.
Mixed quality: fails. English words are right, Kannada words come out as garbled Latin ("Jamsavardhi"); detected as `en`. 5.4 s for a 9 s clip.
Scribe needed: yes, for Kannada and mixed (see Decisions, 2026-11-11). Needs an ElevenLabs key.

- 2026-11-14: Maatu is a multilingual product, not a Kannada one (the user's decision, after Whisper failed the Kannada voice test). Auto-detect is the default and the pickers list nineteen languages in their own names; Kannada, "mixed" and the Shift second-language key are gone. One speech-provider order serves every language (`PROVIDERS` in the Worker config, `providers` in settings); a saved `providers_en` carries over, and `mixed` from older apps is treated as auto. The ಮಾತು wordmark is gone; the name Maatu and the inland-letter design stay.

## Open questions
- Workers AI Whisper does not reliably reach one second from the test location. Options: accept, or make a faster provider the default.
- ElevenLabs keeps audio by default; zero retention is enterprise only. That conflicts with the privacy goal if Scribe becomes a default. Keyterms add a 20% surcharge. The `keyterms` wire format (repeated form fields) is a guess from the docs.
- Maximum audio size per Workers AI request. Not measured.
- Private mode does not apply the dictionary, snippets or app tone (they live on the gateway).
- Android: microphone service may not restart by itself after a reboot until the app is opened. Sideloaded apps may need "Allow restricted settings" before Accessibility can be enabled. Neither verified on a real phone.

## Next step
The user runs the Phase 0 voice test with their own recordings, then walks the gates in order (see README "Testing each phase"), tagging `phase-N` as each passes.
- 2026-11-12: Mac: the separate Settings window is gone. One Maatu window holds everything; its sidebar ends with a Settings group (General, Dictation, Language, Sound, Privacy, On this Mac, Gateway). Each control lives in one place: gateway address and token on Gateway, history on/off and retention on Privacy.
- 2026-11-12: Provider keys can be saved from the Mac app (Settings › Gateway › API keys). They live in the D1 settings table under their env names, are laid over the Worker env per request (`withKeys`), win over wrangler secrets, and are never returned: GET /settings reports only `keys` (set or not) and `saved_keys`. New speech provider `openai`: any OpenAI-style /audio/transcriptions server (OPENAI_STT_URL, OPENAI_STT_MODEL, OPENAI_STT_KEY); the general OpenAI key is only sent to OpenAI itself. Keys are sealed with AES-GCM under SHA-256("maatu-keys:" + AUTH_TOKEN), prefixed `enc:v1:`; older plain values are still read. A token change makes them read as unset.
- 2026-11-12: Android private mode and offline fallback use Android's on-device SpeechRecognizer (API 33+), fed the recorded PCM through EXTRA_AUDIO_SOURCE in one segmented session; needs a <queries> entry for RecognitionService. Measured on the API 37 emulator: 4 s of English in about 2.2 s, punctuated. Google's offline list has en-IN and hi-IN but no Kannada, Tamil, Telugu, Malayalam, Marathi or Bengali, so offline Kannada is not possible this way. Android Settings › Providers and API keys mirrors the Mac Gateway page.
- 2026-11-12: Both apps are translatable. Android text is in res/values/strings.xml; the offline fallback checks for `OfflineException` rather than a message prefix, so translated messages keep it working. On the Mac, label views take `LocalizedStringKey`, `mac/strings.sh` extracts every key with the compiler's `-emit-localized-strings` into Localizations/en.lproj, and build.sh copies every .lproj into the app. Runtime text (gateway errors, status lines) stays `String` and is not translated. No translations exist yet.
- 2026-11-12: Release versions come from the tag: `MAATU_VERSION` for mac/build.sh, `-PmaatuVersion` for Gradle, with Android versionCode = major·10000 + minor·100 + patch. The release signing key is made by android/release-key.sh, which keeps it in ~/.maatu and stores it as repo secrets.
