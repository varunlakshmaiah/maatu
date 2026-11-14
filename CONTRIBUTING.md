# Contributing

Thank you for helping. Maatu is a spare-time project, so replies may be slow, but issues and pull requests are welcome.

## Getting started

1. Set up your own gateway with the README's quick start (`cd worker && npm install && npm run setup`).
2. Build the app you want to change:
   - Gateway: `cd worker && npm test && npm run typecheck`. `npm run dev` runs it locally; copy `.dev.vars.example` to `.dev.vars` first.
   - Mac: `mac/build.sh --run` (Swift command line tools, macOS 14+). `Maatu --self-test` runs the logic checks.
   - Android: open `android/` in Android Studio, or `./gradlew assembleDebug lintDebug` (Java 21; Android Studio's is at `/Applications/Android Studio.app/Contents/jbr/Contents/Home`).
3. Read the README's "How it works" for the architecture and `DESIGN.md` before changing how the apps look. The gateway's routes are in `worker/src/index.ts` and `worker/src/store.ts`, and its tests show each one in use. `docs/history/` explains why things are the way they are.

## Rules that do not bend

- **Audio is never stored**: it stays in memory on the device and in the Worker, never on disk, in D1 or in logs.
- **Transcript text never goes to logs.** Logs carry timings and provider names only.
- **History is text only, optional and deletable.** The token lives in the Keychain on the Mac and the Keystore on Android.
- **Never commit secrets, tokens or voice recordings.** `.env`, `worker/.dev.vars`, `worker/wrangler.jsonc` and `samples/` are git-ignored for that reason.
- **No new dependencies** without a good reason. The Android app depends only on Material Components; the Mac app only on WhisperKit.

## Making a change

- Keep changes small and in the style of the code around them.
- Gateway changes need a test in `worker/test/`.
- The Mac app must build with `mac/build.sh` (no Xcode project) and the Android app with `./gradlew assembleDebug lintDebug`. CI checks all three on every pull request.
- Good first issues are labelled `good first issue`.
- New text in the apps goes in resources, not code: `getString(R.string.…)` on Android, and a literal or `LocalizedStringKey` on the Mac (run `mac/strings.sh` to refresh the English list).

## Translating

- **Android:** copy `android/app/src/main/res/values/strings.xml` to `values-<language>/strings.xml` (for example `values-es`) and translate the text between the tags. Keep `%1$s` and `%1$d` placeholders. Android uses it when the phone's language matches.
- **Mac:** copy `mac/Localizations/en.lproj` to `<language>.lproj` (for example `es.lproj`) and translate the right-hand side of each line. Keep `%@` and `%lld`. `mac/build.sh` puts it in the app; macOS uses it when the Mac's language, or Maatu's own language in System Settings › General › Language & Region, matches.
- Leave product names (Maatu, Cloudflare, Groq, ElevenLabs) as they are.

## Releases

Push a tag such as `v0.7.0`. The release workflow builds the Mac app and the Android APK and attaches them to a GitHub release.

Android release builds are signed once `android/release-key.sh` has been run for the repository. It creates the key in `~/.maatu` and stores it as repository secrets. Until then, releases carry the debug build.
