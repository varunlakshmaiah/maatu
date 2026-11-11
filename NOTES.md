# Maatu — running record

## Current state
Phases 0–5 are built in one session (2026-11-11) on branch `build-all`. **No gate has been passed**: every gate needs the user's own voice, hands or phone. Phase 6 skipped by decision, Phase 7 is future.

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
- 2026-11-11: Local secrets: `worker/.dev.vars` and `.env`, both git-ignored.

## Phase 0 voice test results
Synthetic `say` voice, deployed Worker, after the cleanup model change:
5 s English clip: 1.3–2.2 s end to end in the last runs (STT 0.8–1.3 s, cleanup 0.5–0.8 s); earlier the same day STT alone ran 1–4 s.
STT time does not depend on audio length (1.7 s, 5.5 s and 20 s clips all cost 1–3 s). One 502 from Whisper in about 30 calls.

English latency (the user's voice): —
Kannada quality: —
Mixed quality: —
Scribe needed: —

## Open questions
- Workers AI Whisper does not reliably reach one second from the test location. Options: accept, or make a faster provider the default.
- ElevenLabs keeps audio by default; zero retention is enterprise only. That conflicts with the privacy goal if Scribe becomes a default. Keyterms add a 20% surcharge. The `keyterms` wire format (repeated form fields) is a guess from the docs.
- Maximum audio size per Workers AI request. Not measured.
- No rate limit on the Worker (plan §11 lists one).
- Private mode does not apply the dictionary, snippets or app tone (they live on the gateway).
- Android: microphone service may not restart by itself after a reboot until the app is opened. Sideloaded apps may need "Allow restricted settings" before Accessibility can be enabled. Neither verified on a real phone.
- Android has no Command Mode and no history switch.

## Next step
The user runs the Phase 0 voice test with their own recordings, then walks the gates in order (see README "Testing each phase"), tagging `phase-N` as each passes.
