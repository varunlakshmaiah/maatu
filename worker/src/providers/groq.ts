import { type Provider } from "../router";
import { openaiStyle } from "./openai";

// Whisper large-v3-turbo on Groq: the fast option. Needs the GROQ_API_KEY secret.
export const groq: Provider = {
  name: "groq",
  async transcribe(env, audio, opts) {
    if (!env.GROQ_API_KEY) throw new Error("GROQ_API_KEY not set");
    return openaiStyle("groq", "https://api.groq.com/openai/v1/audio/transcriptions", env.GROQ_API_KEY, "whisper-large-v3-turbo", audio, opts, true);
  },
};
