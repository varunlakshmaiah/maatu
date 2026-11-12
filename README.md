# Maatu

Private voice dictation: hold a key or tap a bubble, speak, and cleaned-up text lands in the focused app.

- `PROJECT_PLAN.md`: the plan, architecture, API contract and phases.
- `NOTES.md`: running record of decisions, what is verified, and what is not.
- `worker/`: Cloudflare Worker gateway. `npm test`, `npm run dev`, `npm run deploy`.
- `mac/`: menu bar app. `mac/build.sh --run`.
- `android/`: bubble app. Open in Android Studio, or `./gradlew assembleDebug`.
- `scripts/voice-test.sh`: send a recording, print text and timings.
- `scripts/maatu`: command-line access to history, dictionary, snippets, modes, meetings and file transcription.

## What it does

- **Dictation anywhere** on Mac (hold a key, or double-tap for hands-free) and Android (floating bubble), with filler removal, self-correction, spoken "new line" and "new paragraph", and numbered lists.
- **Modes**: your own cleanup instructions, optionally tied to apps and sites, with a language and model each. Mail, Note and To English are included.
- **Automatic tone** by the kind of app: casual for messaging, formal for mail, code style for editors and terminals.
- **Command Mode**: select text and speak an edit.
- **Dictionary, snippets, history, stats and notes**, shared across devices through the gateway. The dictionary can learn spellings from corrections you type.
- **Meetings** on Mac: records you and the call, transcribes as it goes, writes a summary. Only text is kept.
- **Private mode** on Mac: on-device speech, optional Ollama cleanup, automatic when offline.
- **Your models**: Workers AI by default; Groq or ElevenLabs for speech and Groq or OpenAI for cleanup with your own keys.
- **For agents**: an OpenAI-compatible transcription route and an MCP endpoint at `/mcp`.

Provider keys (ElevenLabs, Groq, OpenAI, Gemini, Claude, and any OpenAI-compatible speech server) can be pasted in the Mac app under Settings › Gateway › API keys; they are saved on your gateway and never shown again. They can also be Worker secrets (`npx wrangler secret put GROQ_API_KEY`); a key saved from the app wins. Then choose providers and the model on the same page.

## Status

Early and lightly tested. The gateway is covered by unit tests; the Mac and Android apps have only been checked by hand. See `NOTES.md` for what is verified.

## Run your own

You need a Cloudflare account (the free plan is enough to start), Node 22+, and for the apps a Mac with the Swift command line tools and Android Studio.

```
cd worker
npm install
cp wrangler.example.jsonc wrangler.jsonc   # your local config, git-ignored
npx wrangler d1 create maatu          # put the printed database_id into wrangler.jsonc
npx wrangler d1 migrations apply maatu --remote
openssl rand -hex 32                   # your token
npx wrangler secret put AUTH_TOKEN     # paste the token
npx wrangler deploy
```

Then create `.env` in the repo root with `MAATU_URL=<your workers.dev URL>` and `MAATU_TOKEN=<your token>`, and use the same two values in the Mac and Android apps. The gateway has no rate limit yet: the token is its only protection, so keep it private.

## Testing each phase

**0. Gateway.** Record three voice memos (English, Kannada, mixed) into `samples/`, then:
`scripts/voice-test.sh samples/english.m4a en`, `... kannada.m4a kn`, `... mixed.m4a mixed`.

**1. Mac app.** Create a code-signing certificate named `Maatu Dev` (Keychain Access › Certificate Assistant › Create a Certificate, type Code Signing), then `mac/build.sh --run`. Allow Microphone and Accessibility. Open Settings from the menu bar icon and paste the endpoint URL and token from `.env`. Hold Right Option, speak, release.

**2. Dictionary and history.** Menu bar › Dictionary, Snippets, History. Add a term, dictate it. To enable ElevenLabs: paste its key under Settings › Gateway › API keys, then switch it on and move it up in the Kannada list on the same page.

**3. Android.** Install `android/app/build/outputs/apk/debug/app-debug.apk` (`adb install`), open Maatu, save the endpoint and token, allow the four permissions, then focus a text field in any app and tap the bubble.

**4. Power features.** App tone: add a bundle ID and style under App tone. Snippets: add a trigger and text, then say only the trigger. Command Mode: select text, hold Right Command, say the edit.

**5. Private mode.** Settings › Download on-device model, turn on Private mode, switch Wi-Fi off, dictate.

## License

MIT. See `LICENSE`.
