// One-command gateway setup: `npm run setup` in worker/.
// Logs in to Cloudflare, creates the database, applies migrations, deploys, sets a token,
// and prints the address and token to paste into the apps. Safe to run again: done steps are skipped.
import { spawnSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import { copyFileSync, existsSync, readFileSync, writeFileSync } from "node:fs";

const CONFIG = "wrangler.jsonc";
const say = (text) => console.log(`\n» ${text}`);
// Windows starts npx through a shell; elsewhere it runs directly.
const shell = process.platform === "win32";

// Any failure ends with one plain line and where to get help, not a stack trace.
process.on("uncaughtException", (error) => {
  console.error(`\n✖ ${error.message}\nSee "Troubleshooting" in the README, or open an issue: https://github.com/varunlakshmaiah/maatu/issues`);
  process.exit(1);
});

const [major] = process.versions.node.split(".").map(Number);
if (major < 22) throw new Error(`Maatu needs Node.js 22 or later, and this is ${process.versions.node}. Install the LTS version from https://nodejs.org and run this again.`);

/** Runs wrangler. Output is shown live; `capture` also returns it, for reading ids and URLs. */
function wrangler(args, { capture = false, input } = {}) {
  const result = spawnSync("npx", ["wrangler", ...args], {
    encoding: "utf8",
    input,
    shell,
    stdio: [input === undefined ? "inherit" : "pipe", capture ? "pipe" : "inherit", "inherit"],
  });
  if (capture && result.stdout) process.stdout.write(result.stdout);
  if (result.status !== 0) throw new Error(`wrangler ${args[0]} ${args[1] ?? ""} failed`);
  return result.stdout ?? "";
}

say("Checking your Cloudflare login");
if (spawnSync("npx", ["wrangler", "whoami"], { encoding: "utf8", shell }).stdout?.includes("not authenticated")) wrangler(["login"]);

if (!existsSync(CONFIG)) {
  copyFileSync("wrangler.example.jsonc", CONFIG);
  say(`Created ${CONFIG} from the example`);
}

let config = readFileSync(CONFIG, "utf8");
if (config.includes("YOUR_D1_DATABASE_ID")) {
  say("Creating the database");
  const uuid = /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/;
  let id;
  try {
    id = wrangler(["d1", "create", "maatu"], { capture: true }).match(uuid)?.[0];
  } catch {
    // Already created by an earlier run: find it instead.
    const list = JSON.parse(wrangler(["d1", "list", "--json"], { capture: true }));
    id = list.find((db) => db.name === "maatu")?.uuid;
  }
  if (!id) throw new Error("Could not find the database id; create it with `npx wrangler d1 create maatu` and put the id in wrangler.jsonc");
  config = config.replace("YOUR_D1_DATABASE_ID", id);
  writeFileSync(CONFIG, config);
}

say("Applying database migrations");
wrangler(["d1", "migrations", "apply", "maatu", "--remote"]);

say("Deploying the gateway");
let deployed;
try {
  deployed = wrangler(["deploy"], { capture: true });
} catch {
  // A new Cloudflare account has no workers.dev address yet, and wrangler only offers to create one when it can ask.
  say("Deploying again in this window, so Cloudflare can ask for your workers.dev address. Answer yes, then pick any name.");
  wrangler(["deploy"]);
  deployed = wrangler(["deploy"], { capture: true });
}
const url = deployed.match(/https:\/\/[^\s]+\.workers\.dev/)?.[0];

let token = null;
const secrets = JSON.parse(wrangler(["secret", "list", "--format", "json"], { capture: true }) || "[]");
if (secrets.some((secret) => secret.name === "AUTH_TOKEN") && !process.argv.includes("--new-token")) {
  say("Keeping the token you already have (run with --new-token to replace it; keys saved from the apps must then be saved again)");
} else {
  say("Setting a new token. People you added need new tokens too: `scripts/maatu people token <id>` (their data is kept)");
  token = randomBytes(32).toString("hex");
  wrangler(["secret", "put", "AUTH_TOKEN"], { input: token });
}

if (url) {
  const health = await fetch(`${url}/health`).then((res) => res.ok, () => false);
  say(health ? "The gateway answers" : "The gateway did not answer yet; give it a minute");
}

console.log(`
Done. Paste these into the Mac app (first-run window or Settings › Gateway)
and the Android app (Settings › Gateway):

  Address  ${url ?? "(see the deploy output above)"}
  Token    ${token ?? "(unchanged)"}

Keep the token private: it is the only thing protecting your gateway.`);
