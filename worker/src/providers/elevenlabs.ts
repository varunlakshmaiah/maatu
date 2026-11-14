import { forcedLanguage, type Provider } from "../router";

const URL = "https://api.elevenlabs.io/v1/speech-to-text";
// Scribe documents ISO 639-3 codes; the gateway speaks 639-1.
const TO_SCRIBE: Record<string, string> = {
  en: "eng", es: "spa", fr: "fra", de: "deu", it: "ita", pt: "por", nl: "nld", pl: "pol", sv: "swe", tr: "tur",
  ru: "rus", uk: "ukr", ar: "ara", hi: "hin", id: "ind", vi: "vie", ja: "jpn", ko: "kor", zh: "zho",
};
const FROM_SCRIBE = Object.fromEntries(Object.entries(TO_SCRIBE).map(([short, long]) => [long, short]));

// Scribe rejects keyterms over 50 chars, over 5 words, or with these characters.
// Capped at 100: beyond that every request is billed as at least 20 seconds.
const keyterms = (terms: string[] = []) =>
  terms.filter((t) => t.length <= 50 && t.split(/\s+/).length <= 5 && !/[<>{}[\]\\]/.test(t)).slice(0, 100);

export const elevenlabs: Provider = {
  name: "elevenlabs",
  async transcribe(env, audio, opts) {
    if (!env.ELEVENLABS_API_KEY) throw new Error("ELEVENLABS_API_KEY not set");
    const form = new FormData();
    form.append("model_id", "scribe_v2");
    form.append("file", new Blob([audio]), "audio");
    form.append("tag_audio_events", "false");
    const language = forcedLanguage(opts.language);
    if (language) form.append("language_code", TO_SCRIBE[language] ?? language);
    for (const term of keyterms(opts.terms)) form.append("keyterms", term);

    const res = await fetch(URL, { method: "POST", headers: { "xi-api-key": env.ELEVENLABS_API_KEY }, body: form });
    if (!res.ok) throw new Error(`elevenlabs HTTP ${res.status}`);
    const out = (await res.json()) as { text: string; language_code?: string };
    const detected = out.language_code ?? language ?? "unknown";
    return { text: out.text.trim(), language: FROM_SCRIBE[detected] ?? detected };
  },
};
