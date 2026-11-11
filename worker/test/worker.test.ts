import { afterEach, describe, expect, it, vi } from "vitest";
import worker from "../src/index";
import { withTimeout } from "../src/router";
import { fakeD1 } from "./d1";

const WHISPER = "@cf/openai/whisper-large-v3-turbo";

// Fake Workers AI binding: Whisper returns `raw`, the text models run `llm`.
function makeEnv(raw: string, llm: (inputs: any) => Promise<unknown> = async () => ({})) {
  const run = vi.fn((model: string, inputs: any) =>
    model === WHISPER ? Promise.resolve({ text: raw, transcription_info: { language: "en" } }) : llm(inputs),
  );
  const env = {
    AUTH_TOKEN: "secret",
    AI: { run },
    DB: fakeD1(),
    PROVIDERS_EN: "cloudflare,elevenlabs",
    PROVIDERS_KN: "cloudflare,elevenlabs",
  } as unknown as Env;
  const pending: Promise<unknown>[] = [];
  const ctx = { waitUntil: (p: Promise<unknown>) => pending.push(p) } as unknown as ExecutionContext;
  const call = async (request: Request) => {
    const res = await worker.fetch(request as never, env, ctx);
    await Promise.all(pending);
    return res;
  };
  return { env, run, call };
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

const api = (method: string, path: string, body?: unknown) =>
  new Request(`https://maatu.test${path}`, {
    method,
    body: body === undefined ? undefined : JSON.stringify(body),
    headers: { Authorization: "Bearer secret" },
  });

const audio = () => new File([new Uint8Array([1, 2, 3])], "a.wav");
const RAW = "um so lets meet tomorrow at uh four";
const CLEAN = "Let's meet tomorrow at four.";

afterEach(() => vi.unstubAllGlobals());

describe("gateway", () => {
  it("serves /health without a token", async () => {
    const { call } = makeEnv(RAW);
    expect(await (await call(new Request("https://maatu.test/health"))).json()).toMatchObject({ ok: true });
  });

  it("rejects missing and wrong tokens before touching the model or the data", async () => {
    const { call, run } = makeEnv(RAW);
    for (const token of [null, "wrong", ""]) {
      expect((await call(post("/dictate", { audio: audio() }, token))).status).toBe(401);
    }
    expect((await call(new Request("https://maatu.test/dictionary"))).status).toBe(401);
    expect((await call(new Request("https://maatu.test/history"))).status).toBe(401);
    expect(run).not.toHaveBeenCalled();
  });

  it("rejects every token when the secret is unset", async () => {
    const { env, call } = makeEnv(RAW);
    (env as { AUTH_TOKEN?: string }).AUTH_TOKEN = undefined;
    expect((await call(post("/dictate", { audio: audio() }, "undefined"))).status).toBe(401);
  });

  it("returns raw and cleaned text with provider and timings", async () => {
    const { call, run } = makeEnv(RAW, async () => ({ response: CLEAN }));
    const res = await call(post("/dictate", { audio: audio(), language: "en" }));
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
      const { call } = makeEnv(RAW, llm);
      expect(await (await call(post("/dictate", { audio: audio() }))).json()).toMatchObject({ raw: RAW, text: RAW });
    }
  });

  it("skips the cleanup model for cleanup=off and for short phrases", async () => {
    for (const [raw, fields] of [[RAW, { cleanup: "off" }], ["Sounds good, thanks.", {}]] as const) {
      const { call, run } = makeEnv(raw, async () => ({ response: "changed" }));
      expect(await (await call(post("/dictate", { audio: audio(), ...fields }))).json()).toMatchObject({ text: raw });
      expect(run).toHaveBeenCalledTimes(1);
    }
  });

  it("validates input", async () => {
    const { call } = makeEnv(RAW);
    const bad: Record<string, string | Blob>[] = [
      { language: "en" },
      { audio: audio(), language: "fr" },
      { audio: audio(), cleanup: "max" },
      { audio: audio(), mode: "sing" },
      { audio: audio(), mode: "command" },
    ];
    for (const fields of bad) expect((await call(post("/dictate", fields))).status).toBe(400);
  });

  it("serves the OpenAI-compatible route with raw text only", async () => {
    const { call, run } = makeEnv(RAW, async () => ({ response: CLEAN }));
    const res = await call(post("/v1/audio/transcriptions", { file: audio(), prompt: "Dokploy" }));
    expect(await res.json()).toEqual({ text: RAW });
    expect(run).toHaveBeenCalledTimes(1);
    expect(run.mock.calls[0][1]).toMatchObject({ initial_prompt: "Dokploy" });
  });

  it("times out slow calls", async () => {
    await expect(withTimeout(new Promise(() => {}), 10)).rejects.toThrow("timed out");
  });
});

describe("providers", () => {
  const scribe = (text: string) =>
    vi.fn(async (_url: string, _init: RequestInit) => Response.json({ text, language_code: "kan" }));

  it("falls back to ElevenLabs when Cloudflare fails", async () => {
    const { env, call, run } = makeEnv(RAW);
    run.mockRejectedValue(new Error("whisper down"));
    (env as any).ELEVENLABS_API_KEY = "el-key";
    const fetchMock = scribe("ನಮಸ್ಕಾರ");
    vi.stubGlobal("fetch", fetchMock);
    const res = await call(post("/dictate", { audio: audio(), language: "kn", cleanup: "off" }));
    expect(await res.json()).toMatchObject({ raw: "ನಮಸ್ಕಾರ", provider: "elevenlabs", language: "kn" });
    const init = fetchMock.mock.calls[0][1];
    expect((init.headers as Record<string, string>)["xi-api-key"]).toBe("el-key");
    expect((init.body as FormData).get("language_code")).toBe("kan");
  });

  it("uses the configured order, and survives one provider being disabled", async () => {
    const { env, call, run } = makeEnv(RAW);
    (env as any).ELEVENLABS_API_KEY = "el-key";
    (env as any).PROVIDERS_KN = "elevenlabs";
    vi.stubGlobal("fetch", scribe("ನಮಸ್ಕಾರ"));
    const kn = await call(post("/dictate", { audio: audio(), language: "mixed", cleanup: "off" }));
    expect(await kn.json()).toMatchObject({ provider: "elevenlabs" });
    expect(run).not.toHaveBeenCalled();

    (env as any).PROVIDERS_EN = "cloudflare";
    const en = await call(post("/dictate", { audio: audio(), language: "en", cleanup: "off" }));
    expect(await en.json()).toMatchObject({ provider: "cloudflare" });
  });

  it("returns 502 when every provider fails (no ElevenLabs key set)", async () => {
    const { call, run } = makeEnv(RAW);
    run.mockRejectedValue(new Error("whisper down"));
    expect((await call(post("/dictate", { audio: audio() }))).status).toBe(502);
  });
});

describe("dictionary, snippets, styles, history", () => {
  it("does dictionary CRUD and rejects bad input", async () => {
    const { call } = makeEnv(RAW);
    const created = await call(api("POST", "/dictionary", { spoken: "doc ploy", written: "Dokploy" }));
    expect(created.status).toBe(201);
    const { id } = (await created.json()) as { id: number };
    expect((await call(api("PUT", `/dictionary/${id}`, { spoken: "dock ploy", written: "Dokploy" }))).status).toBe(200);
    expect(await (await call(api("GET", "/dictionary"))).json()).toMatchObject([{ id, spoken: "dock ploy", written: "Dokploy" }]);
    expect((await call(api("POST", "/dictionary", { spoken: "", written: "x" }))).status).toBe(400);
    expect((await call(api("POST", "/dictionary", "nope"))).status).toBe(400);
    expect((await call(api("PUT", "/dictionary/999", { spoken: "a", written: "b" }))).status).toBe(404);
    expect((await call(api("DELETE", `/dictionary/${id}`))).status).toBe(200);
    expect((await call(api("DELETE", `/dictionary/${id}`))).status).toBe(404);
    expect(await (await call(api("GET", "/dictionary"))).json()).toEqual([]);
  });

  it("feeds the dictionary to the speech model and applies replacements", async () => {
    const { call, run } = makeEnv("deploy it on Doc Ploy and tell docploys team", async (i) => ({
      response: i.messages[1].content.replace(/<\/?transcript>/g, "").trim() + ".",
    }));
    await call(api("POST", "/dictionary", { spoken: "doc ploy", written: "Dokploy" }));
    const res = await call(post("/dictate", { audio: audio() }));
    expect(await res.json()).toMatchObject({
      raw: "deploy it on Dokploy and tell docploys team",
      text: "deploy it on Dokploy and tell docploys team.",
    });
    expect(run.mock.calls[0][1]).toMatchObject({ initial_prompt: "Dokploy" });
  });

  it("inserts a snippet when the whole dictation is its trigger", async () => {
    const { call, run } = makeEnv("My address.", async () => ({ response: "changed" }));
    await call(api("POST", "/snippets", { trigger: "my address", content: "1 Example Street\nSpringfield" }));
    expect(await (await call(post("/dictate", { audio: audio() }))).json()).toMatchObject({ text: "1 Example Street\nSpringfield" });
    expect(run).toHaveBeenCalledTimes(1);
  });

  it("expands a snippet trigger inside a longer sentence", async () => {
    const { call } = makeEnv("send it to my address please", async () => ({ response: "Send it to my address, please." }));
    await call(api("POST", "/snippets", { trigger: "My address", content: "Springfield" }));
    expect(await (await call(post("/dictate", { audio: audio() }))).json()).toMatchObject({
      raw: "send it to my address please",
      text: "Send it to Springfield, please.",
    });
  });

  it("applies the per-app style to the cleanup prompt", async () => {
    const { call, run } = makeEnv(RAW, async () => ({ response: CLEAN }));
    expect((await call(api("PUT", "/app-styles/com.tinyspeck.slackmacgap", { style: "loud" }))).status).toBe(400);
    expect((await call(api("PUT", "/app-styles/com.tinyspeck.slackmacgap", { style: "casual" }))).status).toBe(200);
    await call(post("/dictate", { audio: audio(), app: "com.tinyspeck.slackmacgap" }));
    expect(run.mock.calls[1][1].messages[0].content).toContain("casual chat");
    await call(post("/dictate", { audio: audio(), app: "com.other" }));
    expect(run.mock.calls[3][1].messages[0].content).not.toContain("Tone:");
    expect(await (await call(api("GET", "/app-styles"))).json()).toEqual([{ app: "com.tinyspeck.slackmacgap", style: "casual" }]);
  });

  it("edits the selection in command mode, and fails rather than paste a bad edit", async () => {
    const { call, run } = makeEnv("make this shorter", async (i) => ({ response: i.messages[1].content.includes("a long sentence") ? "Short." : "" }));
    const ok = await call(post("/dictate", { audio: audio(), mode: "command", selected_text: "This is a long sentence." }));
    expect(await ok.json()).toMatchObject({ raw: "make this shorter", text: "Short." });
    expect(run.mock.calls[1][0]).toContain("llama-3.3-70b");
    const bad = await call(post("/dictate", { audio: audio(), mode: "command", selected_text: "other" }));
    expect(bad.status).toBe(502);
  });

  it("records text history unless the client turns it off, and deletes it", async () => {
    const { call } = makeEnv(RAW, async () => ({ response: CLEAN }));
    await call(post("/dictate", { audio: audio(), app: "com.apple.Notes", device: "mac" }));
    await call(post("/dictate", { audio: audio(), history: "off" }));
    const rows = (await (await call(api("GET", "/history"))).json()) as { id: number }[];
    expect(rows).toMatchObject([{ raw: RAW, text: CLEAN, provider: "cloudflare", app: "com.apple.Notes", device: "mac" }]);
    expect((await call(api("DELETE", `/history/${rows[0].id}`))).status).toBe(200);
    await call(post("/dictate", { audio: audio() }));
    expect((await call(api("DELETE", "/history"))).status).toBe(200);
    expect(await (await call(api("GET", "/history"))).json()).toEqual([]);
  });

  it("still dictates when D1 is down", async () => {
    const { env, call } = makeEnv(RAW, async () => ({ response: CLEAN }));
    (env as any).DB = { prepare: () => ({ bind: () => ({}) }), batch: async () => { throw new Error("d1 down"); } };
    expect(await (await call(post("/dictate", { audio: audio(), history: "off" }))).json()).toMatchObject({ text: CLEAN });
  });
});
