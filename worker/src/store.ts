import { STYLES } from "./cleanup";

export interface Term {
  spoken: string;
  written: string;
}
export interface Snippet {
  trigger: string;
  content: string;
}

const json = (body: unknown, status = 200) => Response.json(body, { status });
const fail = (status: number, message: string) => json({ error: message }, status);
const MAX_FIELD = 5000;

// Everything /dictate needs, in one D1 round trip. A D1 outage must not stop dictation.
export async function loadContext(env: Env, app: string | null) {
  try {
    const [terms, snippets, style] = await env.DB.batch([
      env.DB.prepare("SELECT spoken, written FROM terms"),
      env.DB.prepare('SELECT "trigger", content FROM snippets'),
      env.DB.prepare("SELECT style FROM app_styles WHERE app = ?").bind(app ?? ""),
    ]);
    return {
      terms: terms.results as unknown as Term[],
      snippets: snippets.results as unknown as Snippet[],
      style: (style.results[0] as { style?: string } | undefined)?.style,
    };
  } catch (err) {
    console.error(`loadContext failed: ${err instanceof Error ? err.message : err}`);
    return { terms: [], snippets: [], style: undefined };
  }
}

const WORD = "[\\p{L}\\p{M}\\p{N}]";
const escapeRegex = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

// "doc ploy" → "Dokploy": whole words only, any case, longest spoken form first.
export function applyTerms(text: string, terms: Term[]): string {
  for (const term of [...terms].sort((a, b) => b.spoken.length - a.spoken.length)) {
    const spoken = escapeRegex(term.spoken.trim()).replace(/\s+/g, "\\s+");
    text = text.replace(new RegExp(`(?<!${WORD})${spoken}(?!${WORD})`, "giu"), () => term.written);
  }
  return text;
}

const normalize = (s: string) =>
  s.toLowerCase().replace(/[^\p{L}\p{M}\p{N}\s]/gu, "").replace(/\s+/g, " ").trim();

// The whole dictation is the trigger phrase: insert the saved text as is, no cleanup.
export function findSnippet(raw: string, snippets: Snippet[]): Snippet | undefined {
  const said = normalize(raw);
  return said ? snippets.find((s) => normalize(s.trigger) === said) : undefined;
}

export function saveHistory(
  env: Env,
  row: { raw: string; text: string; language: string; provider: string; app: string | null; device: string | null; duration_ms: number },
) {
  return env.DB.prepare(
    "INSERT INTO history (raw, text, language, provider, app, device, duration_ms) VALUES (?, ?, ?, ?, ?, ?, ?)",
  )
    .bind(row.raw, row.text, row.language, row.provider, row.app, row.device, row.duration_ms)
    .run();
}

const TABLES: Record<string, { table: string; cols: [string, string] }> = {
  dictionary: { table: "terms", cols: ["spoken", "written"] },
  snippets: { table: "snippets", cols: ["trigger", "content"] },
};

async function body(request: Request): Promise<Record<string, unknown> | null> {
  try {
    const parsed = await request.json();
    return parsed && typeof parsed === "object" ? (parsed as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

const validText = (value: unknown): value is string =>
  typeof value === "string" && value.trim().length > 0 && value.length <= MAX_FIELD;

// GET /x, POST /x, PUT /x/:id, DELETE /x/:id for the two-column tables.
async function crud(request: Request, env: Env, resource: string, id?: string): Promise<Response> {
  const { table, cols } = TABLES[resource];
  const [a, b] = cols.map((c) => `"${c}"`);
  const { method } = request;

  if (method === "GET" && !id) {
    const rows = await env.DB.prepare(`SELECT id, ${a}, ${b}, created_at FROM ${table} ORDER BY id`).all();
    return json(rows.results);
  }
  if (method === "DELETE" && id) {
    const res = await env.DB.prepare(`DELETE FROM ${table} WHERE id = ?`).bind(id).run();
    return res.meta.changes ? json({ ok: true }) : fail(404, "not found");
  }
  if ((method === "POST" && !id) || (method === "PUT" && id)) {
    const input = await body(request);
    const values = cols.map((c) => input?.[c]);
    if (!values.every(validText)) return fail(400, `"${cols[0]}" and "${cols[1]}" must be non-empty strings`);
    const [first, second] = values.map((v) => v.trim());
    if (method === "POST") {
      const res = await env.DB.prepare(`INSERT INTO ${table} (${a}, ${b}) VALUES (?, ?)`).bind(first, second).run();
      return json({ id: res.meta.last_row_id, [cols[0]]: first, [cols[1]]: second }, 201);
    }
    const res = await env.DB.prepare(`UPDATE ${table} SET ${a} = ?, ${b} = ? WHERE id = ?`).bind(first, second, id).run();
    return res.meta.changes ? json({ id: Number(id), [cols[0]]: first, [cols[1]]: second }) : fail(404, "not found");
  }
  return fail(405, "method not allowed");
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

// GET /history?limit=N, DELETE /history/:id, DELETE /history (everything)
async function history(request: Request, env: Env, id?: string): Promise<Response> {
  const { method } = request;
  if (method === "GET" && !id) {
    const limit = Math.min(500, Math.max(1, Number(new URL(request.url).searchParams.get("limit")) || 100));
    return json((await env.DB.prepare("SELECT * FROM history ORDER BY id DESC LIMIT ?").bind(limit).all()).results);
  }
  if (method === "DELETE") {
    const res = id
      ? await env.DB.prepare("DELETE FROM history WHERE id = ?").bind(id).run()
      : await env.DB.prepare("DELETE FROM history").run();
    return id && !res.meta.changes ? fail(404, "not found") : json({ ok: true });
  }
  return fail(405, "method not allowed");
}

// Returns null when the path is not a data route.
export function dataRoute(request: Request, env: Env, resource: string, id?: string): Promise<Response> | null {
  if (resource in TABLES) return crud(request, env, resource, id);
  if (resource === "app-styles") return appStyles(request, env, id);
  if (resource === "history") return history(request, env, id);
  return null;
}
