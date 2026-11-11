import { cloudflare } from "./providers/cloudflare";

export interface Transcript {
  text: string;
  language: string;
}

// One job per adapter: audio in, { text, language } out.
export interface Provider {
  name: string;
  transcribe(
    env: Env,
    audio: ArrayBuffer,
    opts: { language?: string; prompt?: string },
  ): Promise<Transcript>;
}

const STT_TIMEOUT_MS = 20_000;

// Tried in order; the next one is the fallback. Phase 2 adds elevenlabs and per-language ordering.
const providers: Provider[] = [cloudflare];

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
  opts: { language?: string; prompt?: string },
): Promise<Transcript & { provider: string }> {
  let lastError: unknown;
  for (const provider of providers) {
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
