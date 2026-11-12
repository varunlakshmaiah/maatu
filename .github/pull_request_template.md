## What and why

## How it was checked
- [ ] `cd worker && npm test && npm run typecheck` (gateway changes)
- [ ] `mac/build.sh` and `Maatu --self-test` (Mac changes)
- [ ] `./gradlew assembleDebug lintDebug` (Android changes)
- [ ] Tried it by hand: which app, which language

No secrets, tokens or voice recordings in the change. Audio is never stored and transcript text never goes to logs.
