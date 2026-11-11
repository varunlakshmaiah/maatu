import { forcedLanguage, type Provider } from "../router";

const MODEL = "@cf/openai/whisper-large-v3-turbo";

export const cloudflare: Provider = {
  name: "cloudflare",
  async transcribe(env, audio, opts) {
    const language = forcedLanguage(opts.language);
    // Whisper only reads the last ~224 tokens of the prompt, so cap the dictionary hint.
    const prompt = opts.prompt ?? opts.terms?.join(", ").slice(0, 800);
    const out = await env.AI.run(MODEL, {
      audio: Buffer.from(audio).toString("base64"),
      // Drops silence before decoding, which is where Whisper tends to hallucinate. Measured 2026-11-11: no slower than without it.
      vad_filter: true,
      ...(language && { language }),
      ...(prompt && { initial_prompt: prompt }),
    });
    return {
      text: out.text.trim(),
      language: out.transcription_info?.language ?? language ?? "unknown",
    };
  },
};
