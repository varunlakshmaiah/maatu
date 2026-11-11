# Contributing

Maatu is a personal project built for one user, shared in case it is useful to others. Issues and pull requests are welcome; replies may be slow.

- Read `PROJECT_PLAN.md` first. It sets the scope, the non-goals and the privacy rules (audio is never stored, transcript text never goes to logs).
- Keep changes small and in the style of the code around them.
- Worker changes need a test: `cd worker && npm test && npm run typecheck`.
- The Mac app must keep building with `mac/build.sh` and the Android app with `./gradlew assembleDebug lintDebug`.
- Never commit secrets, tokens or voice recordings. `.env`, `worker/.dev.vars` and `samples/` are git-ignored for that reason.
