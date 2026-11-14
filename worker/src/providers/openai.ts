import { forcedLanguage, type Provider, type SttOptions } from "../router";

export const OPENAI_STT_URL = "https://api.openai.com/v1/audio/transcriptions";

// One OpenAI-style /audio/transcriptions call: Groq, OpenAI and any server that copies the API.
export async function openaiStyle(name: string, url: string, key: string, model: string, audio: ArrayBuffer, opts: SttOptions, verbose: boolean) {
  const form = new FormData();
  form.append("model", model);
  form.append("file", new Blob([audio]), "audio.wav");
  // verbose_json reports the language, but not every server or model supports it.
  form.append("response_format", verbose ? "verbose_json" : "json");
  const language = forcedLanguage(opts.language);
  if (language) form.append("language", language);
  const prompt = opts.prompt ?? opts.terms?.join(", ").slice(0, 800);
  if (prompt) form.append("prompt", prompt);

  const res = await fetch(url, { method: "POST", headers: { Authorization: `Bearer ${key}` }, body: form });
  if (!res.ok) throw new Error(`${name} HTTP ${res.status}`);
  const out = (await res.json()) as { text: string; language?: string };
  return { text: out.text.trim(), language: LANGUAGE_CODES[out.language?.toLowerCase() ?? ""] ?? language ?? out.language ?? "unknown" };
}

// verbose_json reports the language by name.
const LANGUAGE_CODES: Record<string, string> = {
  english: "en", spanish: "es", french: "fr", german: "de", italian: "it", portuguese: "pt", dutch: "nl", polish: "pl",
  swedish: "sv", turkish: "tr", russian: "ru", ukrainian: "uk", arabic: "ar", hindi: "hi", indonesian: "id",
  vietnamese: "vi", japanese: "ja", korean: "ko", chinese: "zh",
};

// Any OpenAI-compatible speech endpoint: OpenAI itself by default, or the address in OPENAI_STT_URL.
export const openai: Provider = {
  name: "openai",
  async transcribe(env, audio, opts) {
    const url = env.OPENAI_STT_URL || OPENAI_STT_URL;
    // The general OpenAI key is only ever sent to OpenAI, never to a custom address.
    const key = env.OPENAI_STT_KEY || (url === OPENAI_STT_URL ? env.OPENAI_API_KEY : undefined);
    if (!key) throw new Error("OPENAI_STT_KEY not set");
    return openaiStyle("openai", url, key, env.OPENAI_STT_MODEL || "whisper-1", audio, opts, false);
  },
};
