# Maatu

[![CI](https://github.com/varunlakshmaiah/maatu/actions/workflows/ci.yml/badge.svg)](https://github.com/varunlakshmaiah/maatu/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/varunlakshmaiah/maatu)](https://github.com/varunlakshmaiah/maatu/releases/latest)
[![License: MIT](https://img.shields.io/github/license/varunlakshmaiah/maatu)](LICENSE)
![macOS 14+ and Android 10+](https://img.shields.io/badge/platforms-macOS%2014%2B%20%C2%B7%20Android%2010%2B-1F4E9C)
[![Runs on Cloudflare Workers](https://img.shields.io/badge/runs%20on-Cloudflare%20Workers-F38020?logo=cloudflare&logoColor=white)](https://workers.cloudflare.com)
[![Downloads](https://img.shields.io/github/downloads/varunlakshmaiah/maatu/total)](https://github.com/varunlakshmaiah/maatu/releases)
[![Website](https://img.shields.io/badge/website-varunlakshmaiah.github.io%2Fmaatu-1F4E9C)](https://varunlakshmaiah.github.io/maatu/)
[![PRs welcome](https://img.shields.io/badge/PRs-welcome-brightgreen)](CONTRIBUTING.md)

**Voice dictation for Mac and Android that you host yourself.** Hold a key or tap a bubble, speak, and finished text lands in whatever app you are typing in, in your own language. A free, open-source alternative to Wispr Flow and Superwhisper.

*Maatu* (ಮಾತು) means "speech" in Kannada. Website: [varunlakshmaiah.github.io/maatu](https://varunlakshmaiah.github.io/maatu/)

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

About fifteen minutes. You need:

- A free [Cloudflare account](https://dash.cloudflare.com/sign-up). Confirm your email address before you start: Cloudflare will not deploy for an unconfirmed account.
- [Node.js](https://nodejs.org) 22 or later. The "LTS" installer is fine.
- A terminal: **Terminal** on the Mac (in Applications › Utilities), **PowerShell** on Windows.

**1. Set up your gateway.** Paste these lines into the terminal, one at a time:

```sh
git clone https://github.com/varunlakshmaiah/maatu.git
cd maatu/worker
npm install
npm run setup
```

No `git`? Download the ZIP from the green **Code** button above, unzip it, open a terminal in the unzipped folder, and run the last three lines (the folder is `maatu-main`, so start with `cd maatu-main/worker`).

What happens next:

- A browser window asks you to sign in to Cloudflare and allow access. Allow it, then come back to the terminal.
- On a new account, Cloudflare asks whether to register a **workers.dev** address. Answer yes and type any name you like.
- At the end, the terminal prints your gateway's **Address** and **Token**. Keep this window open: you paste both into the apps. Keep the token private; it is the key to your gateway.

**2. Install the Mac app** (macOS 14 or later):

1. Download `Maatu-…-mac.zip` from the [latest release](https://github.com/varunlakshmaiah/maatu/releases/latest), double-click it, and drag **Maatu** into Applications.
2. Open Maatu. macOS says it cannot check the app for malware, because Maatu is not yet notarised by Apple. Click **Done**, open **System Settings › Privacy & Security**, scroll down, click **Open Anyway** next to Maatu, and confirm.
3. In the window that opens, paste the address and token and click **Connect**. Click **Allow** for the microphone, then **Open Settings** and turn Maatu on under Accessibility.

**3. Install the Android app** (Android 10 or later):

1. On the phone, open the [latest release](https://github.com/varunlakshmaiah/maatu/releases/latest) and download the `.apk` file.
2. Open it. Allow your browser to install apps when Android asks. Maatu is not on the Play Store, so if Google Play Protect warns about an unknown app, choose to install anyway.
3. Open Maatu, go to **Settings**, enter the address and token, and tap **Save and connect**.
4. Follow the checklist on the **Home** tab. If Android says "Restricted setting" when you turn on Accessibility, open **Settings › Apps › Maatu**, tap **⋮ › Allow restricted settings**, and try again.

**4. Speak.** On the Mac, click into any text field, hold **Right Option**, talk, and let go. On Android, tap into a text field and tap the bubble that appears.

### Updating

Update the gateway first, then the apps. In the terminal:

```sh
cd maatu
git pull
cd worker
npm install
npm run setup
```

Setup keeps your token, settings and history. Then download the new apps from the [latest release](https://github.com/varunlakshmaiah/maatu/releases/latest) and install them over the old ones. The [changelog](CHANGELOG.md) says when an update needs anything more.

### Sharing your gateway

Family or a small team can use one gateway, each with their own private dictionary, history, modes and settings. From the `maatu` folder, with your gateway's address and token in a `.env` file (`MAATU_URL=…` and `MAATU_TOKEN=…`):

```sh
scripts/maatu people add "Asha"   # prints Asha's own token, shown once
scripts/maatu people              # who uses the gateway, and how much
scripts/maatu people token 2      # gives a person a new token; the old one stops working
scripts/maatu people rm 2         # removes a person and everything they kept
```

Each person pastes the gateway address and their own token into the apps. They share the gateway's speech and cleanup allowance, and each can still save their own provider keys. Everyone's data is kept apart from everyone else's, but you run the gateway, so you could read it: only invite people who trust you with that.

### Backing up

`scripts/maatu export` saves everything you have kept (dictionary, snippets, modes, settings, notes, meetings and history) to `maatu-export.json`. Saved provider keys are left out.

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

## FAQ

**Is there a free, open-source alternative to Wispr Flow or Superwhisper?** Yes: Maatu. It turns speech into finished text in any app on Mac and Android, like they do, but runs on your own free Cloudflare Worker with no account or subscription. It is MIT licensed.

**Can I self-host voice dictation?** Yes. `npm run setup` deploys the gateway to your own Cloudflare account. Your dictionary, modes and history live in your own D1 database.

**Does Maatu store my audio?** No. Audio is held in memory only. History is text only, optional and deletable, and transcript text never goes to logs.

**Does it work offline?** Private mode turns speech into text on the device: Whisper on the Mac, in any language it knows, and the phone's offline speech recognition on Android (English and Hindi).

**Which languages does it support?** Auto-detect by default, nineteen languages in the pickers, and any other code your speech provider supports.

**How much does it cost?** Cloudflare's free plan covers personal use, and Workers AI includes a free daily allowance. See [Costs](#costs).

**Can my family or team share one gateway?** Yes, each person with their own token and private data. See [Sharing your gateway](#sharing-your-gateway).

**Can my own tools and AI agents use it?** Yes. The gateway serves an OpenAI-compatible transcription route and an MCP endpoint.

## Troubleshooting

- **Mac keeps asking for Keychain or Accessibility after an update.** The release build is not notarised, so macOS treats each version as new. Allow it again. If you build from source, create a code-signing certificate named `Maatu Dev` once (Keychain Access › Certificate Assistant › Create a Certificate, type Code Signing) and the grants persist.
- **Android: "Restricted setting" when turning on Accessibility.** Open App info for Maatu › ⋮ › **Allow restricted settings**, then try again.
- **Setup stops with "register a workers.dev subdomain".** Run `npm run setup` again and answer yes when asked, or pick the address once at [dash.cloudflare.com](https://dash.cloudflare.com) › Workers & Pages.
- **Setup stops with an email or verification error.** Confirm your Cloudflare email address, then run `npm run setup` again. It picks up where it stopped.
- **Android: the bubble stops after a restart.** Open Maatu once so it can use the microphone in the background, and allow it to run in the background when asked.
- **"The token does not match your gateway".** Paste the token again, exactly as setup printed it. Lost it? Run `npm run setup -- --new-token` to make a new one, then paste it into both apps (API keys saved from the apps need saving again, and people you added need new tokens from `scripts/maatu people token <id>`).
- **Slow.** Add a Groq key and put Groq first in the speech list.

## Status

Young and lightly tested: the gateway has unit tests and CI builds both apps, but most features have been used by one person. See the [roadmap](docs/roadmap.md) for what is verified and what is next, and the [changelog](CHANGELOG.md) for what changed in each release. Bug reports are very welcome.

## Contributing and security

See [CONTRIBUTING.md](CONTRIBUTING.md). Report security problems privately: see [SECURITY.md](SECURITY.md).

## License

MIT. See [LICENSE](LICENSE).
