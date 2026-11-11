import type { Provider } from "../router";

const MODEL = "@cf/openai/whisper-large-v3-turbo";

export const cloudflare: Provider = {
  name: "cloudflare",
  async transcribe(env, audio, { language, prompt }) {
    const out = await env.AI.run(MODEL, {
      audio: Buffer.from(audio).toString("base64"),
      // Drops silence before decoding, which is where Whisper tends to hallucinate. Measured 2026-11-11: no slower than without it.
      vad_filter: true,
      // Omitted language means Whisper auto-detects.
      ...(language && { language }),
      ...(prompt && { initial_prompt: prompt }),
    });
    return {
      text: out.text.trim(),
      language: out.transcription_info?.language ?? language ?? "unknown",
    };
  },
};
