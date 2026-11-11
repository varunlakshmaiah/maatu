import { forcedLanguage, type Provider } from "../router";

const URL = "https://api.groq.com/openai/v1/audio/transcriptions";

// Whisper large-v3-turbo on Groq: the fast option. Needs the GROQ_API_KEY secret.
export const groq: Provider = {
  name: "groq",
  async transcribe(env, audio, opts) {
    if (!env.GROQ_API_KEY) throw new Error("GROQ_API_KEY not set");
    const form = new FormData();
    form.append("model", "whisper-large-v3-turbo");
    form.append("file", new Blob([audio]), "audio.wav");
    form.append("response_format", "verbose_json");
    const language = forcedLanguage(opts.language);
    if (language) form.append("language", language);
    const prompt = opts.prompt ?? opts.terms?.join(", ").slice(0, 800);
    if (prompt) form.append("prompt", prompt);

    const res = await fetch(URL, { method: "POST", headers: { Authorization: `Bearer ${env.GROQ_API_KEY}` }, body: form });
    if (!res.ok) throw new Error(`groq HTTP ${res.status}`);
    const out = (await res.json()) as { text: string; language?: string };
    return { text: out.text.trim(), language: LANGUAGE_CODES[out.language?.toLowerCase() ?? ""] ?? language ?? out.language ?? "unknown" };
  },
};

// verbose_json reports the language by name.
const LANGUAGE_CODES: Record<string, string> = { english: "en", kannada: "kn" };
