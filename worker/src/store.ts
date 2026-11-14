import { cleanup, MODEL_HOSTS, STYLES, summarize, type CleanupLevel } from "./cleanup";
import { PROVIDERS } from "./router";

export interface Term {
  spoken: string;
  written: string;
}
export interface Snippet {
  trigger: string;
  content: string;
}
export interface Mode {
  id: number;
  name: string;
  instructions: string;
  apps: string;
  language: string;
  model: string;
  translate: string;
  examples: string;
}
export type Settings = Record<string, string>;

const json = (body: unknown, status = 200) => Response.json(body, { status });
const fail = (status: number, message: string) => json({ error: message }, status);
const logError = (what: string) => (err: unknown) => console.error(`${what} failed: ${err instanceof Error ? err.message : err}`);

// ---- settings ----

const settingDefaults = (env: Env): Settings => ({
  providers: env.PROVIDERS,
  cleanup_model: "", // empty = the built-in default
  retention_days: "0", // 0 = keep history forever
  style_personal: "casual",
  style_work: "neutral",
  style_email: "formal",
  style_other: "neutral",
  voice_samples: "", // messages the user wrote, for tone
  client_prefs: "", // app-local preferences, synced between the user's devices
});

// Provider keys the app can save. Stored in the settings table, never sent back: GET /settings only says which are set.
// A key saved from the app wins over the same Worker secret, so changing it in the app always takes effect.
export const SECRET_NAMES = ["ELEVENLABS_API_KEY", "GROQ_API_KEY", "OPENAI_API_KEY", "GEMINI_API_KEY", "ANTHROPIC_API_KEY", "OPENAI_STT_KEY"] as const;
// Plain values that providers read from env, also settable from the app.
const ENV_SETTINGS = ["OPENAI_STT_URL", "OPENAI_STT_MODEL"] as const;

// Saved keys are sealed with AES-GCM under a key derived from AUTH_TOKEN, so a database export or the D1 console
// never shows them. A new token can't open keys sealed with the old one: they read as unset until saved again.
const SEALED = "enc:v1:";
const sealKey = async (env: Env) =>
  crypto.subtle.importKey("raw", await crypto.subtle.digest("SHA-256", new TextEncoder().encode(`maatu-keys:${env.AUTH_TOKEN}`)), "AES-GCM", false, ["encrypt", "decrypt"]);

async function seal(env: Env, value: string): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const data = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv }, await sealKey(env), new TextEncoder().encode(value)));
  return SEALED + btoa(String.fromCharCode(...iv, ...data));
}

/** The key, or "" when it was sealed under another token. Keys saved before sealing existed are read as they are. */
async function unseal(env: Env, stored: string): Promise<string> {
  if (!stored.startsWith(SEALED)) return stored;
  try {
    const bytes = Uint8Array.from(atob(stored.slice(SEALED.length)), (c) => c.charCodeAt(0));
    return new TextDecoder().decode(await crypto.subtle.decrypt({ name: "AES-GCM", iv: bytes.slice(0, 12) }, await sealKey(env), bytes.slice(12)));
  } catch {
    return "";
  }
}

/// The Worker's env with the keys and provider values saved from the app laid over it.
export function withKeys(env: Env, settings: Settings): Env {
  const saved = Object.fromEntries([...SECRET_NAMES, ...ENV_SETTINGS].filter((name) => settings[name]).map((name) => [name, settings[name]]));
  return { ...env, ...saved };
}

const isProviderList = (v: string) => v.split(",").every((name) => name.trim() in PROVIDERS);
const SETTING_RULES: Record<string, (value: string) => boolean> = {
  providers: isProviderList,
  cleanup_model: (v) => v === "" || v.startsWith("@cf/") || MODEL_HOSTS.some((host) => v.startsWith(`${host}:`) && v.length > host.length + 1),
  voice_samples: (v) => v.length <= 4000,
  client_prefs: (v) => v.length <= 8000,
  retention_days: (v) => /^\d{1,4}$/.test(v),
  ...Object.fromEntries(SECRET_NAMES.map((name) => [name, (v: string) => v.length <= 500 && !/\s/.test(v)])),
  OPENAI_STT_URL: (v) => v === "" || /^https:\/\/[^\s]+$/.test(v),
  OPENAI_STT_MODEL: (v) => v.length <= 100 && !/\s/.test(v),
  style_personal: (v) => STYLES.includes(v),
  style_work: (v) => STYLES.includes(v),
  style_email: (v) => STYLES.includes(v),
  style_other: (v) => STYLES.includes(v),
};

// ---- what /dictate needs ----

// Everything /dictate needs, in one D1 round trip. A D1 outage must not stop dictation.
export async function loadContext(env: Env, app: string | null, site: string | null) {
  const settings = settingDefaults(env);
  try {
    const [terms, snippets, style, modes, stored] = await env.DB.batch([
      env.DB.prepare("SELECT spoken, written FROM terms"),
      env.DB.prepare('SELECT "trigger", content FROM snippets'),
      // An explicit per-app or per-site style wins over the category default.
      env.DB.prepare("SELECT style FROM app_styles WHERE app IN (?, ?) ORDER BY app = ? DESC").bind(site ?? "", app ?? "", site ?? ""),
      env.DB.prepare("SELECT id, name, instructions, apps, language, model, translate, examples FROM modes ORDER BY id"),
      env.DB.prepare("SELECT key, value FROM settings"),
    ]);
    for (const row of stored.results as { key: string; value: string }[]) settings[row.key] = row.value;
    // Before 0.8 the order was saved per language; the English one becomes the order for every language.
    if (settings.providers_en && !(stored.results as { key: string }[]).some((row) => row.key === "providers")) settings.providers = settings.providers_en;
    delete settings.providers_en;
    delete settings.providers_kn;
    for (const name of SECRET_NAMES) if (settings[name]) settings[name] = await unseal(env, settings[name]);
    return {
      terms: terms.results as unknown as Term[],
      snippets: snippets.results as unknown as Snippet[],
      appStyle: (style.results[0] as { style?: string } | undefined)?.style,
      modes: modes.results as unknown as Mode[],
      settings,
    };
  } catch (err) {
    logError("loadContext")(err);
    return { terms: [], snippets: [], appStyle: undefined, modes: [], settings };
  }
}

// App ids (Mac bundle ids, Android packages) and site domains, by the kind of writing done there.
const CATEGORIES: Record<string, string[]> = {
  personal: [
    "net.whatsapp.WhatsApp", "com.whatsapp", "com.apple.MobileSMS", "ru.keepcoder.Telegram", "org.telegram.messenger",
    "com.google.android.apps.messaging", "org.thoughtcrime.securesms", "com.facebook.orca", "com.instagram.android",
    "web.whatsapp.com", "messages.google.com", "web.telegram.org", "instagram.com", "x.com", "twitter.com", "messenger.com",
  ],
  work: [
    "com.tinyspeck.slackmacgap", "com.Slack", "com.microsoft.teams2", "com.microsoft.teams", "com.hnc.Discord", "com.discord",
    "slack.com", "teams.microsoft.com", "discord.com", "linear.app", "notion.so", "github.com", "atlassian.net",
  ],
  email: [
    "com.apple.mail", "com.google.android.gm", "com.microsoft.Outlook", "com.microsoft.office.outlook", "com.superhuman.electron",
    "mail.google.com", "outlook.office.com", "outlook.live.com", "mail.proton.me",
  ],
  code: [
    "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable",
    "com.apple.dt.Xcode", "dev.zed.Zed", "com.mitchellh.ghostty", "com.jetbrains.", "com.termux",
  ],
};

// Exact id, a subdomain of a listed site, or a listed prefix ending in a dot ("com.jetbrains.").
const idMatches = (id: string, key: string) => {
  const [a, b] = [id.toLowerCase(), key.trim().toLowerCase()];
  return Boolean(b) && (a === b || a.endsWith(`.${b}`) || (b.endsWith(".") && a.startsWith(b)));
};
const anyMatch = (ids: (string | null)[], keys: string[]) => ids.some((id) => id && keys.some((key) => idMatches(id, key)));

export function categoryOf(app: string | null, site: string | null): string {
  // The site says more than the browser it is open in.
  for (const ids of [[site], [app]]) {
    const hit = Object.keys(CATEGORIES).find((category) => anyMatch(ids, CATEGORIES[category]));
    if (hit) return hit;
  }
  return "other";
}

export function resolveStyle(context: { appStyle?: string; settings: Settings }, app: string | null, site: string | null) {
  if (context.appStyle) return context.appStyle;
  const category = categoryOf(app, site);
  return category === "code" ? "code" : context.settings[`style_${category}`];
}

/** The mode asked for by id, else the first whose app/site list matches where the user is typing. */
export function pickMode(modes: Mode[], modeId: string | null, app: string | null, site: string | null): Mode | undefined {
  if (modeId) return modes.find((mode) => String(mode.id) === modeId);
  return modes.find((mode) => anyMatch([site, app], mode.apps.split(",")));
}

const WORD = "[\\p{L}\\p{M}\\p{N}]";
const escapeRegex = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

// "doc ploy" → "Dokploy": whole words only, any case, longest spoken form first.
// Terms without a spoken form are recognition hints only.
export function applyTerms(text: string, terms: Term[]): string {
  const replacements = terms.filter((term) => term.spoken.trim()).sort((a, b) => b.spoken.length - a.spoken.length);
  for (const term of replacements) {
    const spoken = escapeRegex(term.spoken.trim()).replace(/\s+/g, "\\s+");
    text = text.replace(new RegExp(`(?<!${WORD})${spoken}(?!${WORD})`, "giu"), () => term.written);
  }
  return text;
}

// Spoken layout commands work at every cleanup level, including off.
export function applyLayout(text: string): string {
  // "Add a new line of code" is a sentence, not a command: a determiner in front means the words are being talked about.
  const command = (words: string) => new RegExp(`[,.;]?\\s*(?<!\\b(?:a|an|the|this|that|each|every|another|one|per|same)\\s)\\b(?:${words})\\b[,.;]?\\s*`, "gi");
  return text
    .replace(command("start a new paragraph|new paragraph"), "\n\n")
    .replace(command("new line|next line|line break"), "\n")
    .trim();
}

const normalize = (s: string) =>
  s.toLowerCase().replace(/[^\p{L}\p{M}\p{N}\s]/gu, "").replace(/\s+/g, " ").trim();

// The whole dictation is the trigger phrase: insert the saved text as is, no cleanup.
export function findSnippet(raw: string, snippets: Snippet[]): Snippet | undefined {
  const said = normalize(raw);
  return said ? snippets.find((s) => normalize(s.trigger) === said) : undefined;
}

export const countWords = (text: string) => text.split(/\s+/).filter(Boolean).length;

export async function saveHistory(
  env: Env,
  row: { raw: string; text: string; language: string; provider: string; app: string | null; device: string | null; duration_ms: number; audio_ms: number | null; mode: string | null },
  retentionDays: number,
) {
  await env.DB.prepare(
    "INSERT INTO history (raw, text, language, provider, app, device, duration_ms, audio_ms, words, mode) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
  )
    .bind(row.raw, row.text, row.language, row.provider, row.app, row.device, row.duration_ms, row.audio_ms, countWords(row.text), row.mode)
    .run();
  if (retentionDays > 0) {
    await env.DB.prepare("DELETE FROM history WHERE created_at < datetime('now', ?)").bind(`-${retentionDays} days`).run();
  }
}

// ---- routes ----

interface Table {
  table: string;
  cols: string[];
  // Columns that may be empty or left out.
  optional: string[];
  max: number;
}
const TABLES: Record<string, Table> = {
  dictionary: { table: "terms", cols: ["spoken", "written"], optional: ["spoken"], max: 5000 },
  snippets: { table: "snippets", cols: ["trigger", "content"], optional: [], max: 5000 },
  modes: { table: "modes", cols: ["name", "instructions", "apps", "language", "model", "translate", "examples"], optional: ["instructions", "apps", "language", "model", "translate", "examples"], max: 5000 },
  notes: { table: "notes", cols: ["title", "content"], optional: ["title"], max: 200_000 },
  meetings: { table: "meetings", cols: ["title", "transcript", "summary"], optional: ["transcript", "summary"], max: 500_000 },
};

async function body(request: Request): Promise<Record<string, unknown> | null> {
  try {
    const parsed = await request.json();
    return parsed && typeof parsed === "object" ? (parsed as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

// GET /x, POST /x, PUT /x/:id, DELETE /x/:id
async function crud(request: Request, env: Env, resource: string, id?: string): Promise<Response> {
  const { table, cols, optional, max } = TABLES[resource];
  const quoted = cols.map((c) => `"${c}"`);
  const { method } = request;

  if (method === "GET") {
    if (id) {
      const row = await env.DB.prepare(`SELECT * FROM ${table} WHERE id = ?`).bind(id).all();
      return row.results[0] ? json(row.results[0]) : fail(404, "not found");
    }
    // List views skip the large text columns of meetings and notes.
    const listCols = resource === "meetings" ? '"title", "summary"' : quoted.join(", ");
    return json((await env.DB.prepare(`SELECT id, ${listCols}, created_at FROM ${table} ORDER BY id`).all()).results);
  }
  if (method === "DELETE" && id) {
    const res = await env.DB.prepare(`DELETE FROM ${table} WHERE id = ?`).bind(id).run();
    return res.meta.changes ? json({ ok: true }) : fail(404, "not found");
  }
  if ((method === "POST" && !id) || (method === "PUT" && id)) {
    const input = await body(request);
    const values: string[] = [];
    for (const col of cols) {
      const value = input?.[col] ?? (optional.includes(col) ? "" : undefined);
      if (typeof value !== "string" || value.length > max || (!optional.includes(col) && !value.trim())) {
        return fail(400, `"${col}" must be a ${optional.includes(col) ? "" : "non-empty "}string`);
      }
      values.push(value.trim());
    }
    const saved = Object.fromEntries(cols.map((c, i) => [c, values[i]]));
    if (method === "POST") {
      const res = await env.DB.prepare(`INSERT INTO ${table} (${quoted.join(", ")}) VALUES (${cols.map(() => "?").join(", ")})`)
        .bind(...values)
        .run();
      return json({ id: res.meta.last_row_id, ...saved }, 201);
    }
    const res = await env.DB.prepare(`UPDATE ${table} SET ${quoted.map((c) => `${c} = ?`).join(", ")} WHERE id = ?`)
      .bind(...values, id)
      .run();
    return res.meta.changes ? json({ id: Number(id), ...saved }) : fail(404, "not found");
  }
  return fail(405, "method not allowed");
}

const insertHint = (env: Env, spoken: string, written: string) =>
  env.DB.prepare("INSERT INTO terms (spoken, written) SELECT ?, ? WHERE NOT EXISTS (SELECT 1 FROM terms WHERE lower(written) = lower(?) AND lower(spoken) = lower(?))")
    .bind(spoken, written, written, spoken);

// POST /dictionary/import { items: [{ spoken?, written }] } or { csv: "spoken,written\nword" }
async function importTerms(request: Request, env: Env): Promise<Response> {
  const input = await body(request);
  let items: { spoken: string; written: string }[] = [];
  if (typeof input?.csv === "string") {
    items = input.csv.split(/\r?\n/).map((line) => {
      const [first, ...rest] = line.split(",");
      // One column is a word to recognize; two are "heard as, write as".
      return rest.length ? { spoken: first.trim(), written: rest.join(",").trim() } : { spoken: "", written: first.trim() };
    });
  } else if (Array.isArray(input?.items)) {
    items = input.items.map((item) => ({ spoken: String(item?.spoken ?? "").trim(), written: String(item?.written ?? "").trim() }));
  }
  items = items.filter((item) => item.written && item.written.length <= 200 && item.spoken.length <= 200);
  if (!items.length || items.length > 1000) return fail(400, "send 1 to 1000 items");
  const results = await env.DB.batch(items.map((item) => insertHint(env, item.spoken, item.written)));
  return json({ imported: results.reduce((n, r) => n + (r.meta?.changes ?? 0), 0) });
}

const bare = (word: string) => word.replace(/^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/gu, "");

// POST /dictionary/learn { original, corrected }: the user fixed a word after dictating.
// Learned words become recognition hints only, never replacements, so a wrong guess cannot rewrite later dictations.
async function learnTerms(request: Request, env: Env): Promise<Response> {
  const input = await body(request);
  if (typeof input?.original !== "string" || typeof input?.corrected !== "string") return fail(400, "original and corrected are required");
  const before = input.original.split(/\s+/).filter(Boolean).map(bare);
  const after = input.corrected.split(/\s+/).filter(Boolean).map(bare);
  // Only same-length edits with a few changed words look like spelling corrections rather than rewrites.
  if (!before.length || before.length !== after.length) return json({ learned: [] });
  const changed = after.filter((word, i) => word.toLowerCase() !== before[i].toLowerCase());
  const candidates = changed.filter((word) => word.length >= 3 && /^\p{L}[\p{L}\p{M}\p{N}'-]*$/u.test(word));
  if (!candidates.length || changed.length > 3) return json({ learned: [] });
  const results = await env.DB.batch(candidates.map((word) => insertHint(env, "", word)));
  return json({ learned: candidates.filter((_, i) => results[i].meta?.changes) });
}

// GET /app-styles, PUT /app-styles/:app { style }, DELETE /app-styles/:app
async function appStyles(request: Request, env: Env, app?: string): Promise<Response> {
  const { method } = request;
  if (method === "GET" && !app) {
    return json((await env.DB.prepare("SELECT app, style FROM app_styles ORDER BY app").all()).results);
  }
  if (method === "PUT" && app) {
    const style = (await body(request))?.style;
    if (typeof style !== "string" || !STYLES.includes(style)) return fail(400, `style must be one of ${STYLES.join(", ")}`);
    await env.DB.prepare("INSERT INTO app_styles (app, style) VALUES (?, ?) ON CONFLICT (app) DO UPDATE SET style = excluded.style")
      .bind(app, style)
      .run();
    return json({ app, style });
  }
  if (method === "DELETE" && app) {
    const res = await env.DB.prepare("DELETE FROM app_styles WHERE app = ?").bind(app).run();
    return res.meta.changes ? json({ ok: true }) : fail(404, "not found");
  }
  return fail(405, "method not allowed");
}

// GET /settings, PUT /settings { key: value, ... }
async function settingsRoute(request: Request, env: Env): Promise<Response> {
  if (request.method === "PUT") {
    const input = await body(request);
    const entries = Object.entries(input ?? {});
    if (!entries.length) return fail(400, "nothing to save");
    for (const [key, value] of entries) {
      if (!(key in SETTING_RULES) || typeof value !== "string" || !SETTING_RULES[key](value.trim())) return fail(400, `invalid value for "${key}"`);
    }
    // An empty value removes the setting, so a removed key falls back to the Worker secret, if any.
    const secret = (key: string) => (SECRET_NAMES as readonly string[]).includes(key);
    await env.DB.batch(await Promise.all(entries.map(async ([key, value]) => {
      const trimmed = (value as string).trim();
      return trimmed === ""
        ? env.DB.prepare("DELETE FROM settings WHERE key = ?").bind(key)
        : env.DB.prepare("INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT (key) DO UPDATE SET value = excluded.value").bind(key, secret(key) ? await seal(env, trimmed) : trimmed);
    })));
  } else if (request.method !== "GET") {
    return fail(405, "method not allowed");
  }
  const { settings } = await loadContext(env, null, null);
  const keyed = withKeys(env, settings);
  // Which providers have their key set, so clients can say what is usable. Never the keys themselves.
  const keys = {
    cloudflare: true, groq: !!keyed.GROQ_API_KEY, elevenlabs: !!keyed.ELEVENLABS_API_KEY, openai: !!keyed.OPENAI_API_KEY,
    gemini: !!keyed.GEMINI_API_KEY, anthropic: !!keyed.ANTHROPIC_API_KEY, openai_stt: !!(keyed.OPENAI_STT_KEY || (!keyed.OPENAI_STT_URL && keyed.OPENAI_API_KEY)),
  };
  // Which keys were saved from the app, so the app offers to remove only those.
  const saved_keys = SECRET_NAMES.filter((name) => settings[name]);
  for (const name of SECRET_NAMES) delete settings[name];
  return json({ ...settings, OPENAI_STT_URL: keyed.OPENAI_STT_URL ?? "", OPENAI_STT_MODEL: keyed.OPENAI_STT_MODEL ?? "", keys, saved_keys });
}

// GET /history?limit=N&q=text, DELETE /history/:id, DELETE /history (everything), POST /history/:id/reprocess { mode_id?, cleanup? }
async function history(request: Request, env: Env, id?: string, action?: string): Promise<Response> {
  const { method } = request;
  if (method === "GET" && !id) {
    const params = new URL(request.url).searchParams;
    const limit = Math.min(500, Math.max(1, Number(params.get("limit")) || 100));
    const like = `%${(params.get("q") ?? "").replace(/[%_]/g, "")}%`;
    return json((await env.DB.prepare("SELECT * FROM history WHERE text LIKE ? OR raw LIKE ? ORDER BY id DESC LIMIT ?").bind(like, like, limit).all()).results);
  }
  if (method === "POST" && id && action === "reprocess") {
    const row = (await env.DB.prepare("SELECT raw, app FROM history WHERE id = ?").bind(id).all()).results[0] as { raw: string; app: string | null } | undefined;
    if (!row) return fail(404, "not found");
    const input = await body(request);
    const context = await loadContext(env, row.app, null);
    const mode = pickMode(context.modes, input?.mode_id ? String(input.mode_id) : null, null, null);
    const level = (["full", "light", "off"].includes(String(input?.cleanup)) ? input!.cleanup : "full") as CleanupLevel;
    const text = applyTerms(
      await cleanup(withKeys(env, context.settings), row.raw, { level, style: resolveStyle(context, row.app, null), instructions: mode?.instructions, model: mode?.model || context.settings.cleanup_model, translate: mode?.translate === "1", examples: mode?.examples, voiceSamples: context.settings.voice_samples }),
      context.terms,
    );
    await env.DB.prepare("UPDATE history SET text = ?, words = ?, mode = ? WHERE id = ?").bind(text, countWords(text), mode?.name ?? null, id).run();
    return json({ id: Number(id), text, mode: mode?.name ?? null });
  }
  if (method === "DELETE" && !action) {
    const res = id
      ? await env.DB.prepare("DELETE FROM history WHERE id = ?").bind(id).run()
      : await env.DB.prepare("DELETE FROM history").run();
    return id && !res.meta.changes ? fail(404, "not found") : json({ ok: true });
  }
  return fail(405, "method not allowed");
}

// Typing speed the time-saved figure is measured against.
const TYPING_WPM = 40;

export async function stats(env: Env) {
  const totals = "COUNT(*) AS dictations, COALESCE(SUM(words), 0) AS words, COALESCE(SUM(CASE WHEN audio_ms > 0 THEN words END), 0) AS timed_words, COALESCE(SUM(audio_ms), 0) AS audio_ms FROM history";
  const [all, week, apps] = await env.DB.batch([
    env.DB.prepare(`SELECT ${totals}`),
    env.DB.prepare(`SELECT ${totals} WHERE created_at >= datetime('now', '-7 days')`),
    env.DB.prepare("SELECT app, COUNT(*) AS dictations FROM history WHERE app IS NOT NULL GROUP BY app ORDER BY dictations DESC LIMIT 5"),
  ]);
  const shape = (row: { dictations: number; words: number; timed_words: number; audio_ms: number }) => {
    const minutes = row.audio_ms / 60_000;
    return {
      dictations: row.dictations,
      words: row.words,
      words_per_minute: minutes > 0 ? Math.round(row.timed_words / minutes) : null,
      minutes_saved: minutes > 0 ? Math.max(0, Math.round(row.timed_words / TYPING_WPM - minutes)) : null,
    };
  };
  return { all_time: shape(all.results[0] as never), this_week: shape(week.results[0] as never), top_apps: apps.results };
}

// POST /summarize { transcript, notes?, template? }
async function summarizeRoute(request: Request, env: Env): Promise<Response> {
  const input = await body(request);
  if (request.method !== "POST" || typeof input?.transcript !== "string" || !input.transcript.trim()) return fail(400, "transcript is required");
  // Too little speech produces an invented summary.
  if (countWords(input.transcript) < 25 && !input.notes) return fail(422, "not enough was said to summarize");
  const { settings } = await loadContext(env, null, null);
  const summary = await summarize(withKeys(env, settings), input.transcript.slice(-400_000), String(input.notes ?? ""), String(input.template || "summary"), settings.cleanup_model);
  return json({ summary });
}

// Returns null when the path is not a data route.
export function dataRoute(request: Request, env: Env, resource: string, id?: string, action?: string): Promise<Response> | null {
  if (resource === "history") return history(request, env, id, action);
  if (action !== undefined) return null;
  if (resource === "dictionary" && request.method === "POST" && id === "import") return importTerms(request, env);
  if (resource === "dictionary" && request.method === "POST" && id === "learn") return learnTerms(request, env);
  if (resource in TABLES) return crud(request, env, resource, id);
  if (resource === "app-styles") return appStyles(request, env, id);
  if (id !== undefined) return null;
  if (resource === "settings") return settingsRoute(request, env);
  if (resource === "summarize") return summarizeRoute(request, env);
  if (resource === "stats") return request.method === "GET" ? stats(env).then((s) => json(s)) : null;
  return null;
}
