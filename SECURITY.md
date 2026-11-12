# Security

## Reporting a problem

Report security problems privately through GitHub: **Security › Report a vulnerability** on this repository. Please do not open a public issue. You will get a reply as soon as the maintainer can; this is a spare-time project.

## How Maatu is built to be safe

- **One gateway per person.** Each user deploys their own Cloudflare Worker. There is no shared server, no account system and no telemetry.
- **One token.** Every request needs the gateway's token (`AUTH_TOKEN`), compared in constant time. Requests are rate-limited per address before the token is checked. Anyone with the token has full access to that gateway, so keep it private.
- **Audio is never stored.** Recordings live in memory on the device and in the Worker for the length of one request. History, if turned on, is text only, in your own D1 database, and can be set to delete itself.
- **Transcripts never go to logs.** Logs carry timings and provider names only.
- **Where speech goes.** By default to Workers AI in your own Cloudflare account. If you add keys for Groq, ElevenLabs, OpenAI or another provider, audio or text goes to that provider under its own terms. Private mode keeps speech on the Mac or phone.
- **On the devices.** The Mac keeps the token in the Keychain; Android encrypts it with a key in the Android Keystore. Password fields are never read for context.

## Known limits

- **Provider keys saved from the apps** are encrypted (AES-GCM) in your gateway's D1 database with a key derived from your gateway token, so a database export or the D1 console doesn't show them, and the API never returns them. Someone who controls your Cloudflare account can still deploy code that reads them. Changing the token makes saved keys unreadable, so you have to save them again. Keys set with `npx wrangler secret put` are encrypted by Cloudflare and can't be read back.
- The Mac app on GitHub Releases is not notarised, and Android builds may be debug-signed until a release key is set up.
