import { describe, expect, it, vi } from "vitest";
import worker from "../src/index";
import { withTimeout } from "../src/router";

const WHISPER = "@cf/openai/whisper-large-v3-turbo";

// Fake Workers AI binding: Whisper returns `raw`, the cleanup model runs `llm`.
function makeEnv(raw: string, llm: () => Promise<unknown>) {
  const run = vi.fn((model: string, _inputs: Record<string, unknown>) =>
    model === WHISPER ? Promise.resolve({ text: raw, transcription_info: { language: "en" } }) : llm(),
  );
  return { env: { AUTH_TOKEN: "secret", AI: { run } } as unknown as Env, run };
}

function post(path: string, fields: Record<string, string | Blob>, token: string | null = "secret") {
  const body = new FormData();
  for (const [key, value] of Object.entries(fields)) body.append(key, value);
  return new Request(`https://maatu.test${path}`, {
    method: "POST",
    body,
    headers: token ? { Authorization: `Bearer ${token}` } : {},
  });
}

const audio = () => new File([new Uint8Array([1, 2, 3])], "a.m4a");
const RAW = "um so lets meet tomorrow at uh four";
const CLEAN = "Let's meet tomorrow at four.";

describe("gateway", () => {
  it("serves /health without a token", async () => {
    const { env } = makeEnv(RAW, async () => ({}));
    const res = await worker.fetch(new Request("https://maatu.test/health"), env);
    expect(await res.json()).toMatchObject({ ok: true });
  });

  it("rejects missing and wrong tokens before touching the model", async () => {
    const { env, run } = makeEnv(RAW, async () => ({}));
    for (const token of [null, "wrong", ""]) {
      const res = await worker.fetch(post("/dictate", { audio: audio() }, token), env);
      expect(res.status).toBe(401);
    }
    expect(run).not.toHaveBeenCalled();
  });

  it("rejects every token when the secret is unset", async () => {
    const { env } = makeEnv(RAW, async () => ({}));
    (env as { AUTH_TOKEN?: string }).AUTH_TOKEN = undefined;
    const res = await worker.fetch(post("/dictate", { audio: audio() }, "undefined"), env);
    expect(res.status).toBe(401);
  });

  it("returns raw and cleaned text with provider and timings", async () => {
    const { env, run } = makeEnv(RAW, async () => ({ response: CLEAN }));
    const res = await worker.fetch(post("/dictate", { audio: audio(), language: "en" }), env);
    expect(res.status).toBe(200);
    expect(await res.json()).toMatchObject({
      raw: RAW,
      text: CLEAN,
      language: "en",
      provider: "cloudflare",
      timings_ms: { stt: expect.any(Number), cleanup: expect.any(Number), total: expect.any(Number) },
    });
    expect(run.mock.calls[0][1]).toMatchObject({ audio: "AQID", language: "en" });
  });

  it("falls back to raw text when cleanup fails or answers instead of rewriting", async () => {
    const failures = [
      async () => { throw new Error("model down"); },
      async () => ({ response: "Sure! Here is a long answer to your question. ".repeat(5) }),
      async () => ({ response: "" }),
    ];
    for (const llm of failures) {
      const { env } = makeEnv(RAW, llm);
      const res = await worker.fetch(post("/dictate", { audio: audio() }), env);
      expect(await res.json()).toMatchObject({ raw: RAW, text: RAW });
    }
  });

  it("skips the cleanup model when cleanup=off", async () => {
    const { env, run } = makeEnv(RAW, async () => ({ response: CLEAN }));
    const res = await worker.fetch(post("/dictate", { audio: audio(), cleanup: "off" }), env);
    expect(await res.json()).toMatchObject({ text: RAW });
    expect(run).toHaveBeenCalledTimes(1);
  });

  it("validates input", async () => {
    const { env } = makeEnv(RAW, async () => ({}));
    expect((await worker.fetch(post("/dictate", { language: "en" }), env)).status).toBe(400);
    expect((await worker.fetch(post("/dictate", { audio: audio(), language: "fr" }), env)).status).toBe(400);
    expect((await worker.fetch(post("/dictate", { audio: audio(), cleanup: "max" }), env)).status).toBe(400);
  });

  it("returns 502 when transcription fails", async () => {
    const { env, run } = makeEnv(RAW, async () => ({}));
    run.mockRejectedValue(new Error("whisper down"));
    expect((await worker.fetch(post("/dictate", { audio: audio() }), env)).status).toBe(502);
  });

  it("serves the OpenAI-compatible route with raw text only", async () => {
    const { env, run } = makeEnv(RAW, async () => ({ response: CLEAN }));
    const res = await worker.fetch(post("/v1/audio/transcriptions", { file: audio(), prompt: "Dokploy" }), env);
    expect(await res.json()).toEqual({ text: RAW });
    expect(run).toHaveBeenCalledTimes(1);
    expect(run.mock.calls[0][1]).toMatchObject({ initial_prompt: "Dokploy" });
  });

  it("times out slow calls", async () => {
    await expect(withTimeout(new Promise(() => {}), 10)).rejects.toThrow("timed out");
  });
});
