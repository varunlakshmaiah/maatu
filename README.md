# Maatu

Private voice dictation: hold a key or tap a bubble, speak, and cleaned-up text lands in the focused app.

- `PROJECT_PLAN.md`: the plan, architecture, API contract and phases.
- `NOTES.md`: running record of decisions, what is verified, and what is not.
- `worker/`: Cloudflare Worker gateway. `npm test`, `npm run dev`, `npm run deploy`.
- `mac/`: menu bar app. `mac/build.sh --run`.
- `android/`: bubble app. Open in Android Studio, or `./gradlew assembleDebug`.
- `scripts/voice-test.sh`: send a recording, print text and timings.

## Testing each phase

**0. Gateway.** Record three voice memos (English, Kannada, mixed) into `samples/`, then:
`scripts/voice-test.sh samples/english.m4a en`, `... kannada.m4a kn`, `... mixed.m4a mixed`.

**1. Mac app.** Create a code-signing certificate named `Maatu Dev` (Keychain Access › Certificate Assistant › Create a Certificate, type Code Signing), then `mac/build.sh --run`. Allow Microphone and Accessibility. Open Settings from the menu bar icon and paste the endpoint URL and token from `.env`. Hold Right Option, speak, release.

**2. Dictionary and history.** Menu bar › Dictionary, Snippets, History. Add a term, dictate it. To enable ElevenLabs: `cd worker && npx wrangler secret put ELEVENLABS_API_KEY`. To send Kannada to it first, set `PROVIDERS_KN` to `elevenlabs,cloudflare` in `worker/wrangler.jsonc` and deploy.

**3. Android.** Install `android/app/build/outputs/apk/debug/app-debug.apk` (`adb install`), open Maatu, save the endpoint and token, allow the four permissions, then focus a text field in any app and tap the bubble.

**4. Power features.** App tone: add a bundle ID and style under App tone. Snippets: add a trigger and text, then say only the trigger. Command Mode: select text, hold Right Command, say the edit.

**5. Private mode.** Settings › Download on-device model, turn on Private mode, switch Wi-Fi off, dictate.
