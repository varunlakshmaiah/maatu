# Testing each part

A walk through every part of Maatu, in the order it was built.

**0. Gateway.** Record two voice memos into `samples/`, one in English and one in another language you speak, then:
`scripts/voice-test.sh samples/english.m4a en` and `scripts/voice-test.sh samples/other.m4a auto`.

**1. Mac app.** Create a code-signing certificate named `Maatu Dev` (Keychain Access › Certificate Assistant › Create a Certificate, type Code Signing), then `mac/build.sh --run`. Allow Microphone and Accessibility. Paste the gateway address and token from setup into the first-run window. Hold Right Option, speak, release.

**2. Dictionary and history.** Menu bar › Dictionary, Snippets, History. Add a term, dictate it. To enable ElevenLabs: paste its key under Settings › Gateway › API keys, then switch it on and move it up in the speech providers list on the same page.

**3. Android.** Install `android/app/build/outputs/apk/debug/app-debug.apk` (`adb install`), open Maatu, save the endpoint and token, allow the four permissions, then focus a text field in any app and tap the bubble.

**4. Power features.** App tone: add a bundle ID and style under App tone. Snippets: add a trigger and text, then say only the trigger. Command Mode: select text, hold Right Command, say the edit.

**5. Private mode.** Settings › Download on-device model, turn on Private mode, switch Wi-Fi off, dictate.
