# Maatu — running record

## Current state
Phase: 0 (not started)
Last session: 2026-11-11 — project scaffolded, no application code yet.

## Decisions
- 2026-11-11: Plan agreed. Cloudflare Worker gateway, Whisper large-v3-turbo on Workers AI as default.
- 2026-11-11: ElevenLabs Scribe v2 for Kannada and mixed speech, only if Whisper fails the Phase 0 voice test.
- 2026-11-11: Manual language routing in clients to start. Provider fallback both ways.
- 2026-11-11: Clients are native: Swift menu bar app (Mac), Kotlin bubble + Accessibility Service (Android). iOS later.
- 2026-11-11: Project named Maatu.

## Phase 0 voice test results
English latency: —
Kannada quality: —
Mixed quality: —
Scribe needed: —

## Open questions
- Maximum audio size per Workers AI request (may need chunking for long dictations).

## Next step
Phase 0: build the gateway and run the voice test.
