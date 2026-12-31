import { splitWav } from "./audio";
import { authorize } from "./auth";
import { cleanup, edit, type CleanupLevel } from "./cleanup";
import { transcribe, type SttOptions } from "./router";
import { mcp } from "./mcp";
import { applyLayout, applyTerms, dataRoute, findSnippet, loadContext, pickMode, resolveStyle, saveHistory, withKeys } from "./store";

const VERSION = "0.9.0";
// shortcut: 25 MB matches the OpenAI transcription limit; the real Workers AI ceiling is unmeasured, chunk long audio if it turns out lower.
const MAX_AUDIO_BYTES = 25 * 1024 * 1024;
const MAX_SELECTED_CHARS = 20_000;

// A two- or three-letter language code, or auto. `mixed` is what apps before 0.8 sent for auto.
const isLanguage = (value: string) => /^([a-z]{2,3}|mixed|auto)$/.test(value);
// At most this many pieces of a long recording are transcribed at once.
const PARALLEL_PIECES = 4;
const CLEANUP_LEVELS = ["full", "light", "off"];
const MODES = ["dictate", "command"];

const error = (status: number, message: string) => Response.json({ error: message }, { status });

async function readAudio(request: Request, field: string): Promise<{ form: FormData; audio: ArrayBuffer } | Response> {
  let form: FormData;
  try {
    form = await request.formData();
  } catch {
    return error(400, "expected multipart form data");
  }
  const file = form.get(field);
  if (!file || typeof file === "string" || file.size === 0) return error(400, `missing "${field}" file`);
  if (file.size > MAX_AUDIO_BYTES) return error(413, "audio too large");
  return { form, audio: await file.arrayBuffer() };
}

// A long recording is transcribed in pieces, a few at a time, and joined.
async function transcribeAll(env: Env, audio: ArrayBuffer, opts: SttOptions, order: string) {
  const pieces = splitWav(audio);
  const parts: Awaited<ReturnType<typeof transcribe>>[] = [];
  for (let i = 0; i < pieces.length; i += PARALLEL_PIECES) {
    parts.push(...(await Promise.all(pieces.slice(i, i + PARALLEL_PIECES).map((piece) => transcribe(env, piece, opts, order)))));
  }
  return { ...parts[0], text: parts.map((part) => part.text).filter(Boolean).join(" ") };
}

// Provider errors name the provider and the HTTP status, never a key, so they are safe and useful to show.
const speechFailed = (err: unknown) => error(503, `speech failed: ${err instanceof Error ? err.message : err}`);

async function dictate(request: Request, env: Env, ctx: ExecutionContext, owner: number): Promise<Response> {
  const start = Date.now();
  const input = await readAudio(request, "audio");
  if (input instanceof Response) return input;
  const field = (name: string) => {
    const value = input.form.get(name);
    return typeof value === "string" && value ? value : null;
  };

  const requested = field("language") ?? "auto";
  if (!isLanguage(requested)) return error(400, "language must be a language code such as en or es, or auto");
  const level = field("cleanup") ?? "full";
  if (!CLEANUP_LEVELS.includes(level)) return error(400, "cleanup must be full, light or off");
  const action = field("mode") ?? "dictate";
  if (!MODES.includes(action)) return error(400, "mode must be dictate or command");
  const selected = field("selected_text");
  if (action === "command" && !selected) return error(400, "command mode needs selected_text");
  for (const name of ["selected_text", "context_field", "context_clipboard"]) {
    if ((field(name)?.length ?? 0) > MAX_SELECTED_CHARS) return error(413, `${name} too long`);
  }
  const app = field("app");
  const site = field("site");

  // D1 first: the dictionary is the speech model's recognition hint, and the mode can set the language.
  const context = await loadContext(env, owner, app, site);
  // Keys saved from the app, laid over the Worker's secrets.
  env = withKeys(env, context.settings);
  const mode = pickMode(context.modes, field("mode_id"), app, site);
  const language = mode && isLanguage(mode.language) ? mode.language : requested;
  const order = context.settings.providers;
  let stt: Awaited<ReturnType<typeof transcribeAll>>;
  try {
    stt = await transcribeAll(env, input.audio, { language, terms: context.terms.map((t) => t.written) }, order);
  } catch (err) {
    return speechFailed(err);
  }
  const raw = applyLayout(applyTerms(stt.text, context.terms));
  const sttDone = Date.now();

  const model = mode?.model || context.settings.cleanup_model;
  const style = resolveStyle(context, app, site);
  let text: string;
  const snippet = action === "dictate" ? findSnippet(raw, context.snippets) : undefined;
  // Silence in Command Mode: an empty instruction must never rewrite the user's selection.
  if (action === "command" && !raw) return error(422, "no instruction heard");
  if (action === "command") text = await edit(env, selected!, raw, model);
  else if (snippet) text = snippet.content;
  else {
    text = await cleanup(env, raw, {
      level: level as CleanupLevel,
      style,
      instructions: mode?.instructions,
      model,
      translate: mode?.translate === "1",
      examples: mode?.examples,
      voiceSamples: context.settings.voice_samples,
      context: { app: site ?? app, field: field("context_field"), clipboard: field("context_clipboard"), selected },
    });
    text = applyTerms(text, context.terms);
    // A trigger inside a longer sentence expands in place, after cleanup so the saved text is never rewritten.
    text = applyTerms(text, context.snippets.map((s) => ({ spoken: s.trigger, written: s.content })));
  }
  const end = Date.now();

  const timings_ms = { stt: sttDone - start, cleanup: end - sttDone, total: end - start };
  // Timings and provider only: transcript text never goes to logs.
  console.log(JSON.stringify({ route: "/dictate", mode: action, provider: stt.provider, language: stt.language, cleanup: level, bytes: input.audio.byteLength, timings_ms }));

  // Silence transcribes to nothing; there is nothing worth keeping.
  if (raw && field("history") !== "off") {
    const row = { raw, text, language: stt.language, provider: stt.provider, app: site ?? app, device: field("device"), duration_ms: timings_ms.total, audio_ms: Number(field("audio_ms")) || null, mode: mode?.name ?? null };
    ctx.waitUntil(saveHistory(env, owner, row, Number(context.settings.retention_days) || 0).catch((err) => console.error(`history failed: ${err instanceof Error ? err.message : err}`)));
  }
  return Response.json({ raw, text, language: stt.language, provider: stt.provider, mode: mode?.name ?? null, style: style ?? null, timings_ms });
}

// OpenAI-compatible: raw transcript only, for agents and third-party tools.
async function openaiTranscribe(request: Request, env: Env, owner: number): Promise<Response> {
  const input = await readAudio(request, "file");
  if (input instanceof Response) return input;
  const { settings } = await loadContext(env, owner, null, null);
  const field = (name: string) => (input.form.get(name) as string | null) || undefined;
  try {
    // The person's own provider order and keys, and long files cut into pieces, as in /dictate.
    const stt = await transcribeAll(withKeys(env, settings), input.audio, { language: field("language"), prompt: field("prompt") }, settings.providers);
    return Response.json({ text: stt.text });
  } catch (err) {
    return speechFailed(err);
  }
}

export default {
  async fetch(request, env, ctx): Promise<Response> {
    const { pathname } = new URL(request.url);
    if (pathname === "/health") return Response.json({ ok: true, version: VERSION });
    // Per-address limit, checked before the token so that guessing tokens is slow too.
    if (env.LIMITER) {
      const { success } = await env.LIMITER.limit({ key: request.headers.get("CF-Connecting-IP") ?? "unknown" });
      if (!success) return error(429, "too many requests, slow down");
    }
    const owner = await authorize(request, env);
    if (owner === null) return error(401, "unauthorized");
    // And per person, so one shared token used from many addresses cannot use up the gateway for everyone.
    if (env.LIMITER && owner !== 0) {
      const { success } = await env.LIMITER.limit({ key: `user:${owner}` });
      if (!success) return error(429, "too many requests, slow down");
    }
    try {
      if (request.method === "POST" && pathname === "/dictate") return await dictate(request, env, ctx, owner);
      if (request.method === "POST" && pathname === "/v1/audio/transcriptions") return await openaiTranscribe(request, env, owner);
      if (request.method === "POST" && pathname === "/mcp") return await mcp(request, env, owner, VERSION);
      const [, resource, id, action, extra] = pathname.split("/");
      const data = extra === undefined ? dataRoute(request, env, owner, resource, id && decodeURIComponent(id), action) : null;
      if (data) return await data;
    } catch (err) {
      console.error(`${pathname} failed: ${err instanceof Error ? err.message : err}`);
      return error(502, "request failed");
    }
    return error(404, "not found");
  },
} satisfies ExportedHandler<Env>;
