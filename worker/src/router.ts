import { cloudflare } from "./providers/cloudflare";
import { elevenlabs } from "./providers/elevenlabs";
import { groq } from "./providers/groq";
import { openai } from "./providers/openai";

export interface Transcript {
  text: string;
  language: string;
}

export interface SttOptions {
  // Gateway value (en, kn, mixed, auto) or an ISO code from the OpenAI route.
  language?: string;
  prompt?: string;
  // Dictionary `written` values, as recognition hints.
  terms?: string[];
}

// One job per adapter: audio in, { text, language } out.
export interface Provider {
  name: string;
  transcribe(env: Env, audio: ArrayBuffer, opts: SttOptions): Promise<Transcript>;
}

// A 60-second piece of a long recording took about 20 s when measured (2026-11-11).
const STT_TIMEOUT_MS = 60_000;
export const PROVIDERS: Record<string, Provider> = { cloudflare, elevenlabs, groq, openai };

// `mixed` and `auto` mean "let the model detect"; anything else is forced.
export const forcedLanguage = (language?: string) =>
  language && language !== "mixed" && language !== "auto" ? language : undefined;

export function withTimeout<T>(promise: Promise<T>, ms: number): Promise<T> {
  let timer: ReturnType<typeof setTimeout>;
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new Error(`timed out after ${ms}ms`)), ms);
  });
  return Promise.race([promise, timeout]).finally(() => clearTimeout(timer));
}

export async function transcribe(
  env: Env,
  audio: ArrayBuffer,
  opts: SttOptions,
  // Comma-separated provider names, tried in order. Defaults to the deployed config.
  order: string = opts.language === "kn" || opts.language === "mixed" ? env.PROVIDERS_KN : env.PROVIDERS_EN,
): Promise<Transcript & { provider: string }> {
  let lastError: unknown = new Error("no speech provider configured");
  for (const name of order.split(",")) {
    const provider = PROVIDERS[name.trim()];
    if (!provider) continue;
    try {
      const result = await withTimeout(provider.transcribe(env, audio, opts), STT_TIMEOUT_MS);
      return { ...result, provider: provider.name };
    } catch (err) {
      lastError = err;
      console.error(`provider ${provider.name} failed: ${err instanceof Error ? err.message : err}`);
    }
  }
  throw lastError;
}
