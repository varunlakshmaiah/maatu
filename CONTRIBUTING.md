# Contributing

Thank you for helping. Maatu is a spare-time project, so replies may be slow, but issues and pull requests are welcome.

## Getting started

1. Set up your own gateway with the README's quick start (`cd worker && npm install && npm run setup`).
2. Build the app you want to change:
   - Gateway: `cd worker && npm test && npm run typecheck`. `npm run dev` runs it locally; copy `.dev.vars.example` to `.dev.vars` first.
   - Mac: `mac/build.sh --run` (Swift command line tools, macOS 14+). `Maatu --self-test` runs the logic checks.
   - Android: open `android/` in Android Studio, or `./gradlew assembleDebug lintDebug` (Java 21; Android Studio's is at `/Applications/Android Studio.app/Contents/jbr/Contents/Home`).
3. Read `docs/plan.md` for the architecture, the API and the privacy rules, and `DESIGN.md` before changing how the apps look.

## Rules that do not bend

- **Audio is never stored**, and **transcript text never goes to logs**.
- **Never commit secrets, tokens or voice recordings.** `.env`, `worker/.dev.vars`, `worker/wrangler.jsonc` and `samples/` are git-ignored for that reason.
- **No new dependencies** without a good reason. The Android app depends only on Material Components; the Mac app only on WhisperKit.

## Making a change

- Keep changes small and in the style of the code around them.
- Gateway changes need a test in `worker/test/`.
- The Mac app must build with `mac/build.sh` (no Xcode project) and the Android app with `./gradlew assembleDebug lintDebug`. CI checks all three on every pull request.
- Good first issues are labelled `good first issue`.

## Releases

Push a tag such as `v0.7.0`. The release workflow builds the Mac app and the Android APK and attaches them to a GitHub release.
