# Maatu

[![CI](https://github.com/varunlakshmaiah/maatu/actions/workflows/ci.yml/badge.svg)](https://github.com/varunlakshmaiah/maatu/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/varunlakshmaiah/maatu)](https://github.com/varunlakshmaiah/maatu/releases/latest)
[![License: MIT](https://img.shields.io/github/license/varunlakshmaiah/maatu)](LICENSE)
![macOS 14+ and Android 10+](https://img.shields.io/badge/platforms-macOS%2014%2B%20%C2%B7%20Android%2010%2B-1F4E9C)

**Voice dictation for Mac and Android that you host yourself.** Hold a key or tap a bubble, speak, and finished text lands in whatever app you are typing in, in your own language. An open-source alternative to Wispr Flow and Superwhisper.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/mac-history-dark.png">
    <img src="docs/images/mac-history-light.png" alt="Maatu's history on the Mac: dictations in English, Spanish, French and more, each stamped with the app it went to, and words-per-minute stats" width="820">
  </picture>
</p>
<p align="center">
  <img src="docs/images/mac-pill-states.png" alt="Dictating on the Mac: the pill shows Listening, then Writing, then Sent to Slack with a postmark" width="400">
  &nbsp;&nbsp;
  <img src="docs/images/android-bubble.png" alt="On Android, the Maatu bubble floats above a message being written in Google Messages" width="225">
</p>

- **Yours end to end.** It runs on your own free Cloudflare Worker. No accounts, no subscription, no telemetry. Audio is never stored anywhere.
- **Many languages.** Auto-detect by default, or pick from English, Spanish, French, German, Portuguese, Hindi, Japanese, Chinese and a dozen more. Any language code your speech provider supports works.
- **Finished text, not a transcript.** Filler words go, your corrections are kept ("at five, no, six" becomes "at six"), punctuation and lists are added, and the tone fits the app: casual in chat, formal in mail, exact in code.
- **Choose your models.** Free Workers AI by default. Add a key to use Groq, ElevenLabs, OpenAI or any OpenAI-compatible speech server, and Claude, Gemini, OpenAI or Groq for cleanup. Each one falls back to the next.
- **Private mode.** Speech is turned into text on the Mac or phone itself, with nothing sent anywhere.

## What it does

| | Mac | Android |
|---|---|---|
| Dictate into any app | Hold Right Option, or double-tap for hands-free | Tap the floating bubble |
| Edit selected text by voice ("make this shorter") | Hold Right Command | Select text, then tap the bubble |
| Modes: your own instructions, per app or site | ✓ | ✓ |
| Dictionary that learns your spellings, and snippets | ✓ | ✓ (shared) |
| History, search, stats | ✓ | ✓ |
| Meetings: records both sides of a call, writes a summary | ✓ | |
| Transcribe audio and video files | ✓ | |
| Private mode, on device | Whisper, any language it knows | English and Hindi (Android's offline speech) |

Everything you teach Maatu (dictionary, snippets, modes, history) lives on your gateway and is shared between your devices.

<p align="center">
  <img src="docs/images/mac-panel.png" alt="The Mac menu bar panel: language, mode, last dictation and private mode" width="300">
  &nbsp;
  <img src="docs/images/android-providers.png" alt="Android: speech providers in the order they are tried, each with a switch" width="250">
</p>

## Quick start

You need a free [Cloudflare account](https://dash.cloudflare.com/sign-up) and [Node.js](https://nodejs.org) 22 or later.

**1. Set up your gateway** (about five minutes):

```sh
git clone https://github.com/varunlakshmaiah/maatu.git
cd maatu/worker
npm install
npm run setup
```

The script signs you in to Cloudflare, creates the database, deploys the gateway and prints its **address** and **token**. Keep the token private.

**2. Install the apps** from the [latest release](https://github.com/varunlakshmaiah/maatu/releases/latest):

- **Mac** (macOS 14+): unzip, move `Maatu.app` to Applications, right-click it › **Open** the first time. Paste the address and token in the window that opens, and allow Microphone and Accessibility.
- **Android** (Android 10+): open the APK on the phone. In Maatu, paste the address and token under Settings, then follow the checklist on the home screen.

**3. Speak.** On the Mac, click into any text field, hold Right Option, talk, let go. On Android, tap into a text field and tap the bubble that appears.

### Adding providers

Open **Settings › Gateway** on the Mac, or **Settings › Providers and API keys** on Android. Paste a key, switch the provider on, and move it up the list with the arrows. Groq answers fastest; ElevenLabs is a second model to fall back on.

## Costs

The gateway runs on Cloudflare's free plan, which covers personal use. Workers AI includes a free daily allowance; beyond it Cloudflare bills per use. Groq, ElevenLabs, OpenAI, Claude and Gemini bill you directly for what you use with your own key.

## How it works

```
 Mac app / Android app ── audio ──▶  your Cloudflare Worker  ──▶ speech provider (Workers AI, Groq, ElevenLabs, …)
        ▲                               │      ▲                         │
        └──────── finished text ────────┘      └── cleanup model ◀── text┘
                                     D1: dictionary, snippets, modes, history (text only)
```

- `worker/`: the gateway (TypeScript, Cloudflare Workers, D1). Also serves an OpenAI-compatible transcription route and an MCP endpoint, so your own tools and agents can use it.
- `mac/`: the menu bar app (SwiftUI, built with the Swift command line tools).
- `android/`: the bubble app (Kotlin, Material Components).
- `scripts/maatu`: command line access to history, dictionary, snippets, modes, meetings and file transcription.
- `docs/`: the [roadmap](docs/roadmap.md), a [testing guide](docs/testing.md), and the [build history](docs/history/): the original plan and the decision log, kept as written.

## Troubleshooting

- **Mac keeps asking for Keychain or Accessibility after an update.** The release build is not notarised, so macOS treats each version as new. Allow it again. If you build from source, create a code-signing certificate named `Maatu Dev` once (Keychain Access › Certificate Assistant › Create a Certificate, type Code Signing) and the grants persist.
- **Android: "Restricted setting" when turning on Accessibility.** Open App info for Maatu › ⋮ › **Allow restricted settings**, then try again.
- **Android: the bubble stops after a restart.** Open Maatu once so it can use the microphone in the background, and allow it to run in the background when asked.
- **"Unauthorized".** The token in the app does not match the gateway. Run `npm run setup -- --new-token` and paste the new one into both apps.
- **Slow.** Add a Groq key and put Groq first in the speech list.

## Status

Young and lightly tested: the gateway has unit tests and CI builds both apps, but most features have been used by one person. See the [roadmap](docs/roadmap.md) for what is verified and what is next, and the [changelog](CHANGELOG.md) for what changed in each release. Bug reports are very welcome.

## Contributing and security

See [CONTRIBUTING.md](CONTRIBUTING.md). Report security problems privately: see [SECURITY.md](SECURITY.md).

## License

MIT. See [LICENSE](LICENSE).
