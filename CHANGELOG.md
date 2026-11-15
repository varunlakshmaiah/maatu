# Changelog

What changed in each release, newest first. Downloads are on the [releases page](https://github.com/varunlakshmaiah/maatu/releases).

## 0.8.1 (15 November 2026)

The first Android release signed with Maatu's own key. The gateway is unchanged: no need to redeploy it.

- Setup works on a brand-new Cloudflare account (it lets Cloudflare ask for your workers.dev address), runs on Windows, checks for Node.js 22, and ends with a plain message instead of a stack trace when something fails.
- A wrong token now says "The token does not match your gateway" in both apps, and both apps call it the gateway address throughout.
- README: a step-by-step quick start for people new to the terminal, current macOS steps for opening an app that is not notarised, Android install steps, and how to update.
- Android releases are signed with a fixed key from now on, so later updates install over this one. **Upgrading:** uninstall the old Maatu once before installing this one (earlier releases were signed with a different key). Your settings and history live on the gateway, so only the address and token need entering again.
- `android/release-key.sh` works on a Mac without Java installed (it uses Android Studio's).
- README: screenshots of Maatu in use (history in six languages, the dictation pill, the Android bubble over Messages), badges, and a social preview image.
- Docs: a public [roadmap](docs/roadmap.md); the original plan and build log moved to [docs/history](docs/history/). The contributing guide now states every privacy rule itself.

## 0.8.0 (14 November 2026)

**Maatu is now a multilingual product.**

- Auto-detect is the default language. One picker offers nineteen languages, each in its own name (English, Español, Français, Deutsch, 日本語, 中文 and more), on the Mac menu bar and Settings and on Android Home and Settings. Any other code your speech provider supports still works.
- Kannada, "Mixed" and the Mac's Shift-for-second-language key are removed. A saved "Mixed" becomes auto-detect.
- The gateway uses one speech-provider order for every language. An order you saved before carries over, and older apps that send "mixed" still work.
- Android offline speech uses your phone's own region for its language.
- The wordmark is "Maatu" in Latin letters.
- Android uses Material Components 1.14.

**Upgrading:** deploy the gateway before installing the new apps; they read the provider order in its new form. On Android, if the update will not install, uninstall the old Maatu first (releases are not yet signed with a fixed key).

## 0.7.3 (14 November 2026)

- Saying "add a new line of code" keeps the words; only "new line" on its own makes a line break.
- Mac: the postmark names the app the text actually landed in, even if you switched apps while it was being written.
- Android 13 and later: dictated text goes in at the cursor as a keyboard types it, leaving the rest of the field and its formatting alone.
- Android: the home screen no longer says that long-press switches language (it is push to talk).
- Mac self-test checks key handling; the Android emulator test runs on every pull request.

## 0.7.2 (14 November 2026)

- Gateway: a speech request that fails is sent once more before falling back to the next provider.
- Gateway: Command Mode with nothing heard leaves your selection untouched.
- Mac: pressing another key while the dictation key is held (Right Command + C) no longer starts a recording.
- Mac: History says why it cannot load instead of spinning.
- Android: a refused connection counts as offline, so offline speech takes over; long recordings get 90 seconds.

## 0.7.1 (13 November 2026)

- Android: hold the bubble to talk and release to send.

## 0.7.0 (12 November 2026)

First release.

- Mac menu bar app and Android bubble that dictate into any app, through a gateway you run on your own Cloudflare account.
- Command Mode: edit selected text by voice.
- Cleanup with automatic tone by app, modes with your own instructions, a dictionary that learns your spellings, snippets, history, stats and notes.
- Meetings and file transcription on the Mac.
- Choice of speech providers (Workers AI, Groq, ElevenLabs, any OpenAI-compatible server) and cleanup models (Workers AI, Claude, Gemini, OpenAI, Groq), with keys saved from the apps.
- Private mode that keeps speech on the device.
