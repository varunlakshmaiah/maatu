# Roadmap

Where Maatu stands and what comes next. Bug reports and pull requests are welcome for anything here; see [CONTRIBUTING.md](../CONTRIBUTING.md).

## Status (v0.9.0)

Maatu is young. It is built, released and used daily by its author, but has not yet been tried by many people.

**Tested on every pull request**
- Gateway: 47 tests covering dictation, provider fallback, cleanup, modes, dictionary, snippets, history and its paging, settings, saved keys, long audio, the rate limits, export, and people sharing one gateway without seeing each other's data.
- Mac app: builds with the Swift command line tools, and `Maatu --self-test` checks the audio encoding, correction learning and key handling.
- Android app: builds, passes lint, and an emulator test checks that the service starts and the bubble appears over a text field.

**Works, but needs reports from real use**
- Text insertion across apps and phones, especially on Android.
- The Android bubble after a reboot, before the app is opened.
- Meetings: recording both sides of a call and the summary.
- Auto-detect in languages other than English and Spanish.
- Private mode, on the Mac and on Android.

## Next

1. **Signed Android releases**, so an update installs over the previous version.
2. **Faster speech by default.** Measure Groq against Workers AI and make the faster one the default.
3. **Quick start on a fresh Cloudflare account**, tested from start to finish.
4. **Realtime transcription:** text appears while you speak.
5. **Speaker names in meetings**, beyond "Me" and "Them".
6. **Meeting detection** for call apps, with calendar reminders.

## Needs tools we do not have yet

- An iOS keyboard (needs Xcode and an Apple developer account).
- A Windows app.
- A notarised Mac build with automatic updates (needs an Apple Developer ID).

## Help wanted

- **Bug reports from real use**, especially Android phones and apps where text does not land.
- **Translations** of either app: see "Translating" in [CONTRIBUTING.md](../CONTRIBUTING.md).
- **Language reports:** if auto-detect or a provider gets your language wrong, open an issue with the language, the provider and an example.

## Decided against

- **Storing audio.** Audio is never kept, so history holds text only and cannot replay what you said.
