import { authorized } from "./auth";
import { cleanup, type CleanupLevel } from "./cleanup";
import { transcribe } from "./router";

const VERSION = "0.1.0";
// shortcut: 25 MB matches the OpenAI transcription limit; the real Workers AI ceiling is unmeasured, chunk long audio if it turns out lower.
const MAX_AUDIO_BYTES = 25 * 1024 * 1024;

// `mixed` and `auto` both let Whisper detect the language.
const LANGUAGES: Record<string, string | undefined> = { en: "en", kn: "kn", mixed: undefined, auto: undefined };
const CLEANUP_LEVELS = ["full", "light", "off"];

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

async function dictate(request: Request, env: Env): Promise<Response> {
  const start = Date.now();
  const input = await readAudio(request, "audio");
  if (input instanceof Response) return input;

  const language = (input.form.get("language") as string | null) ?? "auto";
  if (!(language in LANGUAGES)) return error(400, "language must be en, kn, mixed or auto");
  const level = (input.form.get("cleanup") as string | null) ?? "full";
  if (!CLEANUP_LEVELS.includes(level)) return error(400, "cleanup must be full, light or off");

  const stt = await transcribe(env, input.audio, { language: LANGUAGES[language] });
  const sttDone = Date.now();
  const text = await cleanup(env, stt.text, level as CleanupLevel);
  const end = Date.now();

  const timings_ms = { stt: sttDone - start, cleanup: end - sttDone, total: end - start };
  // Timings and provider only: transcript text never goes to logs.
  console.log(JSON.stringify({ route: "/dictate", provider: stt.provider, language: stt.language, cleanup: level, bytes: input.audio.byteLength, timings_ms }));
  return Response.json({ raw: stt.text, text, language: stt.language, provider: stt.provider, timings_ms });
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
  async fetch(request, env): Promise<Response> {
    const { pathname } = new URL(request.url);
    if (pathname === "/health") return Response.json({ ok: true, version: VERSION });
    if (!authorized(request, env)) return error(401, "unauthorized");
    if (request.method !== "POST") return error(404, "not found");
    try {
      if (pathname === "/dictate") return await dictate(request, env);
      if (pathname === "/v1/audio/transcriptions") return await openaiTranscribe(request, env);
    } catch (err) {
      console.error(`${pathname} failed: ${err instanceof Error ? err.message : err}`);
      return error(502, "transcription failed");
    }
    return error(404, "not found");
  },
} satisfies ExportedHandler<Env>;
