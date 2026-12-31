# Security

## Reporting a problem

Report security problems privately through GitHub: **Security › Report a vulnerability** on this repository. Please do not open a public issue. You will get a reply as soon as the maintainer can; this is a spare-time project.

## How Maatu is built to be safe

- **One gateway per person.** Each user deploys their own Cloudflare Worker. There is no shared server, no account system and no telemetry.
- **Tokens.** Every request needs a token. The gateway's own token (`AUTH_TOKEN`) is compared in constant time and has full access, including adding and removing people. Each person added with `scripts/maatu people add` gets their own token; the gateway stores only a hash of it keyed by the gateway token, and shows the token once. Changing the gateway token (`npm run setup -- --new-token`) therefore signs every person out too, including any token someone added with a leaked one; give people new tokens with `scripts/maatu people token <id>`. Requests are rate-limited per address before any token is checked, and per person after. Keep every token private.
- **People sharing a gateway** see only their own dictionary, history, modes, settings, notes and meetings, and their saved provider keys are theirs alone. Their data is private from each other, **not from whoever runs the gateway**: that person controls the Cloudflare account and its database. Only join a gateway run by someone you trust with what you dictate.
- **Audio is never stored.** Recordings live in memory on the device and in the Worker for the length of one request. History, if turned on, is text only, in your own D1 database, and can be set to delete itself.
- **Transcripts never go to logs.** Logs carry timings and provider names only.
- **Where speech goes.** By default to Workers AI in your own Cloudflare account. If you add keys for Groq, ElevenLabs, OpenAI or another provider, audio or text goes to that provider under its own terms. Private mode keeps speech on the Mac or phone.
- **On the devices.** The Mac keeps the token in the Keychain; Android encrypts it with a key in the Android Keystore. Password fields are never read for context.

## Known limits

- **Provider keys saved from the apps** are encrypted (AES-GCM) in your gateway's D1 database with a key derived from your gateway token, so a database export or the D1 console doesn't show them, and the API never returns them. Someone who controls your Cloudflare account can still deploy code that reads them. Changing the token makes saved keys unreadable, so you have to save them again. Keys set with `npx wrangler secret put` are encrypted by Cloudflare and can't be read back.
- The Mac app on GitHub Releases is not notarised, and Android builds may be debug-signed until a release key is set up.
