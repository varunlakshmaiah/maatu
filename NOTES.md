# Maatu — running record

## Current state
Phase: 0 (gateway built and smoke-tested locally; gate not yet passed)
Last session: 2026-11-11 — Worker written (`/health`, `/dictate`, `/v1/audio/transcriptions`), bearer auth,
Cloudflare provider behind the adapter interface, cleanup with 3 s timeout and raw-text fallback,
`scripts/voice-test.sh`. 10 unit tests pass. Deployed to https://maatu.example.workers.dev with AUTH_TOKEN set. Not committed, not tagged.

## Decisions
- 2026-11-11: Plan agreed. Cloudflare Worker gateway, Whisper large-v3-turbo on Workers AI as default.
- 2026-11-11: ElevenLabs Scribe v2 for Kannada and mixed speech, only if Whisper fails the Phase 0 voice test.
- 2026-11-11: Manual language routing in clients to start. Provider fallback both ways.
- 2026-11-11: Clients are native: Swift menu bar app (Mac), Kotlin bubble + Accessibility Service (Android). iOS later.
- 2026-11-11: Project named Maatu.
- 2026-11-11: Cleanup model is `@cf/meta/llama-3.1-8b-instruct-fp8`. The "-fast" 8B variant is not in the catalog (checked with `wrangler ai models list`).
- 2026-11-11: `mixed` and `auto` both send no language to Whisper (auto-detect). `en` and `kn` are forced.
- 2026-11-11: Whisper runs with `vad_filter: true`.
- 2026-11-11: Cleanup output is discarded for the raw text when it is empty, under 40% or over 150% (+20 chars) of the raw length. Crude guard against the model answering or truncating.
- 2026-11-11: Audio over 25 MB is rejected with 413 (placeholder limit, see open questions).
- 2026-11-11: Tests run in plain vitest with a fake AI binding, no Workers test pool.
- 2026-11-11: Local secrets: `worker/.dev.vars` (AUTH_TOKEN) and `.env` (MAATU_URL, MAATU_TOKEN), both git-ignored.

## Phase 0 voice test results
Local `wrangler dev` only, synthetic `say` voice, 5 s English clip, 8 runs:
STT 1.6–5.5 s, cleanup 1.1–3.0 s (one hit the 3 s timeout), total 3.4–7.3 s. One STT-only call took 0.9 s.
This misses the one-second goal. Local dev proxies both model calls from the laptop, so it is not the real number.

English latency (deployed, synthetic 5 s clip, 9 runs): with cleanup 2.3–4.3 s end to end (STT 1.1–2.7 s, cleanup 1.1–1.9 s); cleanup off 0.9–3.9 s. Misses the 1 s goal; the user's own voice still to test.
Kannada quality: —
Mixed quality: —
Scribe needed: —

## Open questions
- Latency: `vad_filter` off tested 2026-11-11 (6 runs x 3 clips each way): no gain on 1.7 s and 5.5 s clips, 20 s clip got slower (2.8–6.2 s vs 1.4–3.5 s). Kept on. Whisper call is ~1–3 s regardless of audio length; cleanup scales with text and times out at 3 s on ~20 s dictations. Remaining options: faster STT provider, skip cleanup on short phrases, longer cleanup timeout for long ones.
- Maximum audio size per Workers AI request (may need chunking for long dictations). Not measured.
- Whether `mixed` should force `kn` instead of auto-detect. Decide from the voice test.

## Next step
Run the voice test with the user's own English, Kannada and mixed recordings, record the results above, then commit and tag `phase-0`.
