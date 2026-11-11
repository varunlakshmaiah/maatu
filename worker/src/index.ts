import { authorized } from "./auth";
import { cleanup, edit, type CleanupLevel } from "./cleanup";
import { transcribe } from "./router";
import { applyTerms, dataRoute, findSnippet, loadContext, saveHistory } from "./store";

const VERSION = "0.4.0";
// shortcut: 25 MB matches the OpenAI transcription limit; the real Workers AI ceiling is unmeasured, chunk long audio if it turns out lower.
const MAX_AUDIO_BYTES = 25 * 1024 * 1024;
const MAX_SELECTED_CHARS = 20_000;

const LANGUAGES = ["en", "kn", "mixed", "auto"];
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

async function dictate(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
  const start = Date.now();
  const input = await readAudio(request, "audio");
  if (input instanceof Response) return input;
  const field = (name: string) => {
    const value = input.form.get(name);
    return typeof value === "string" && value ? value : null;
  };

  const language = field("language") ?? "auto";
  if (!LANGUAGES.includes(language)) return error(400, "language must be en, kn, mixed or auto");
  const level = field("cleanup") ?? "full";
  if (!CLEANUP_LEVELS.includes(level)) return error(400, "cleanup must be full, light or off");
  const mode = field("mode") ?? "dictate";
  if (!MODES.includes(mode)) return error(400, "mode must be dictate or command");
  const selected = field("selected_text");
  if (mode === "command" && !selected) return error(400, "command mode needs selected_text");
  if (selected && selected.length > MAX_SELECTED_CHARS) return error(413, "selected_text too long");
  const app = field("app");

  // D1 first: the dictionary is the speech model's recognition hint.
  const context = await loadContext(env, app);
  const stt = await transcribe(env, input.audio, { language, terms: context.terms.map((t) => t.written) });
  const raw = applyTerms(stt.text, context.terms);
  const sttDone = Date.now();

  let text: string;
  const snippet = mode === "dictate" ? findSnippet(raw, context.snippets) : undefined;
  if (mode === "command") text = await edit(env, selected!, raw);
  else if (snippet) text = snippet.content;
  else {
    text = applyTerms(await cleanup(env, raw, level as CleanupLevel, context.style), context.terms);
    // A trigger inside a longer sentence expands in place, after cleanup so the saved text is never rewritten.
    text = applyTerms(text, context.snippets.map((s) => ({ spoken: s.trigger, written: s.content })));
  }
  const end = Date.now();

  const timings_ms = { stt: sttDone - start, cleanup: end - sttDone, total: end - start };
  // Timings and provider only: transcript text never goes to logs.
  console.log(JSON.stringify({ route: "/dictate", mode, provider: stt.provider, language: stt.language, cleanup: level, bytes: input.audio.byteLength, timings_ms }));

  // Silence transcribes to nothing; there is nothing worth keeping.
  if (raw && field("history") !== "off") {
    const row = { raw, text, language: stt.language, provider: stt.provider, app, device: field("device"), duration_ms: timings_ms.total };
    ctx.waitUntil(saveHistory(env, row).catch((err) => console.error(`history failed: ${err instanceof Error ? err.message : err}`)));
  }
  return Response.json({ raw, text, language: stt.language, provider: stt.provider, timings_ms });
}

// OpenAI-compatible: raw transcript only, for agents and third-party tools.
async function openaiTranscribe(request: Request, env: Env): Promise<Response> {
  const input = await readAudio(request, "file");
  if (input instanceof Response) return input;
  const stt = await transcribe(env, input.audio, {
    language: (input.form.get("language") as string | null) || undefined,
    prompt: (input.form.get("prompt") as string | null) || undefined,
  });
  return Response.json({ text: stt.text });
}

export default {
  async fetch(request, env, ctx): Promise<Response> {
    const { pathname } = new URL(request.url);
    if (pathname === "/health") return Response.json({ ok: true, version: VERSION });
    if (!authorized(request, env)) return error(401, "unauthorized");
    try {
      if (request.method === "POST" && pathname === "/dictate") return await dictate(request, env, ctx);
      if (request.method === "POST" && pathname === "/v1/audio/transcriptions") return await openaiTranscribe(request, env);
      const [, resource, id, extra] = pathname.split("/");
      const data = extra === undefined ? dataRoute(request, env, resource, id && decodeURIComponent(id)) : null;
      if (data) return await data;
    } catch (err) {
      console.error(`${pathname} failed: ${err instanceof Error ? err.message : err}`);
      return error(502, "request failed");
    }
    return error(404, "not found");
  },
} satisfies ExportedHandler<Env>;
