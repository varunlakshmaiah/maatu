import { afterEach, describe, expect, it, vi } from "vitest";
import worker from "../src/index";
import { splitWav } from "../src/audio";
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
    PROVIDERS: "cloudflare,elevenlabs",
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

const api = (method: string, path: string, body?: unknown, token = "secret") =>
  new Request(`https://maatu.test${path}`, {
    method,
    body: body === undefined ? undefined : JSON.stringify(body),
    headers: { Authorization: `Bearer ${token}` },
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
      { audio: audio(), language: "french" },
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
    vi.fn(async (_url: string, _init: RequestInit) => Response.json({ text, language_code: "spa" }));

  it("falls back to ElevenLabs when Cloudflare fails", async () => {
    const { env, call, run } = makeEnv(RAW);
    run.mockRejectedValue(new Error("whisper down"));
    (env as any).ELEVENLABS_API_KEY = "el-key";
    const fetchMock = scribe("Hola");
    vi.stubGlobal("fetch", fetchMock);
    const res = await call(post("/dictate", { audio: audio(), language: "es", cleanup: "off" }));
    expect(await res.json()).toMatchObject({ raw: "Hola", provider: "elevenlabs", language: "es" });
    const init = fetchMock.mock.calls[0][1];
    expect((init.headers as Record<string, string>)["xi-api-key"]).toBe("el-key");
    expect((init.body as FormData).get("language_code")).toBe("spa");
  });

  it("uses the configured order, and survives one provider being disabled", async () => {
    const { env, call, run } = makeEnv(RAW);
    (env as any).ELEVENLABS_API_KEY = "el-key";
    (env as any).PROVIDERS = "elevenlabs";
    const fetchMock = scribe("Hola");
    vi.stubGlobal("fetch", fetchMock);
    // `mixed` from an app before 0.8 is auto-detect: no language is forced.
    const old = await call(post("/dictate", { audio: audio(), language: "mixed", cleanup: "off" }));
    expect(await old.json()).toMatchObject({ provider: "elevenlabs" });
    expect((fetchMock.mock.calls[0][1].body as FormData).get("language_code")).toBeNull();
    expect(run).not.toHaveBeenCalled();

    (env as any).PROVIDERS = "cloudflare";
    const en = await call(post("/dictate", { audio: audio(), language: "en", cleanup: "off" }));
    expect(await en.json()).toMatchObject({ provider: "cloudflare" });
  });

  it("returns 503 with the reason when every provider fails (no ElevenLabs key set)", async () => {
    const { call, run } = makeEnv(RAW);
    run.mockRejectedValue(new Error("whisper down"));
    const res = await call(post("/dictate", { audio: audio() }));
    expect(res.status).toBe(503);
    expect(await res.json()).toEqual({ error: "speech failed: ELEVENLABS_API_KEY not set" });
  });

  it("sends the audio again when a provider fails once", async () => {
    const { call, run } = makeEnv(RAW);
    run.mockRejectedValueOnce(new Error("502 from whisper"));
    const res = await call(post("/dictate", { audio: audio(), cleanup: "off" }));
    expect(await res.json()).toMatchObject({ raw: RAW, provider: "cloudflare" });
    expect(run).toHaveBeenCalledTimes(2);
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
    expect((await call(api("POST", "/dictionary", { spoken: "x", written: "" }))).status).toBe(400);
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

  it("refuses a command with nothing heard, without calling the edit model", async () => {
    const { call, run } = makeEnv("");
    const res = await call(post("/dictate", { audio: audio(), mode: "command", selected_text: "Keep me." }));
    expect(res.status).toBe(422);
    expect(run).toHaveBeenCalledTimes(1);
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

describe("modes, styles, context and settings", () => {
  const system = (run: ReturnType<typeof makeEnv>["run"], call = 1) => run.mock.calls[call][1].messages[0].content as string;

  it("picks the style from the kind of app or site, unless one is set for it", async () => {
    const { call, run } = makeEnv(RAW, async () => ({ response: CLEAN }));
    const mail = await call(post("/dictate", { audio: audio(), app: "com.apple.mail" }));
    expect(await mail.json()).toMatchObject({ style: "formal" });
    expect(system(run)).toContain("Tone: formal");
    // The site wins over the browser it is open in.
    expect(await (await call(post("/dictate", { audio: audio(), app: "com.brave.Browser", site: "web.whatsapp.com" }))).json()).toMatchObject({ style: "casual" });
    expect(await (await call(post("/dictate", { audio: audio(), app: "com.jetbrains.intellij" }))).json()).toMatchObject({ style: "code" });
    await call(api("PUT", "/settings", { style_email: "casual" }));
    expect(await (await call(post("/dictate", { audio: audio(), app: "com.apple.mail" }))).json()).toMatchObject({ style: "casual" });
    await call(api("PUT", "/app-styles/com.apple.mail", { style: "code" }));
    expect(await (await call(post("/dictate", { audio: audio(), app: "com.apple.mail" }))).json()).toMatchObject({ style: "code" });
  });

  it("runs a mode by id or by the app it is bound to", async () => {
    const { call, run } = makeEnv("hi there", async () => ({ response: "Hi,\n\nthere" }));
    const modes = (await (await call(api("GET", "/modes"))).json()) as { id: number; name: string }[];
    const mailMode = modes.find((m) => m.name === "Mail")!;
    // Custom instructions run even on a two-word dictation and may change its shape.
    const byId = await call(post("/dictate", { audio: audio(), mode_id: String(mailMode.id) }));
    expect(await byId.json()).toMatchObject({ mode: "Mail", text: "Hi,\n\nthere" });
    expect(system(run)).toContain("Format the dictation as an email");

    const created = await call(api("POST", "/modes", { name: "Standup", instructions: "Write as three bullets.", apps: "linear.app, com.example.app", language: "es" }));
    expect(created.status).toBe(201);
    const bySite = await call(post("/dictate", { audio: audio(), site: "linear.app" }));
    expect(await bySite.json()).toMatchObject({ mode: "Standup" });
    // The mode's language overrides the client's.
    expect(run.mock.calls.at(-2)![1]).toMatchObject({ language: "es" });
    expect(await (await call(post("/dictate", { audio: audio(), app: "com.other", cleanup: "off" }))).json()).toMatchObject({ mode: null, text: "hi there" });
  });

  it("translates in a translate mode", async () => {
    const { call, run } = makeEnv("Hola", async () => ({ response: "Hello" }));
    const modes = (await (await call(api("GET", "/modes"))).json()) as { id: number; name: string }[];
    const res = await call(post("/dictate", { audio: audio(), mode_id: String(modes.find((m) => m.name === "To English")!.id) }));
    expect(await res.json()).toMatchObject({ text: "Hello" });
    expect(system(run)).toContain("natural English");
    expect(system(run)).not.toContain("Never translate");
  });

  it("passes surrounding context to cleanup without it being mandatory", async () => {
    const { call, run } = makeEnv(RAW, async () => ({ response: CLEAN }));
    await call(post("/dictate", { audio: audio(), context_field: "Dear Akhila,", context_clipboard: "Dokploy", selected_text: "old" }));
    expect(system(run)).toContain("<field>\nDear Akhila,\n</field>");
    expect(system(run)).toContain("<clipboard>\nDokploy\n</clipboard>");
    expect(system(run)).toContain("<selected>\nold\n</selected>");
  });

  it("turns spoken layout commands into line breaks at any cleanup level", async () => {
    const { call } = makeEnv("Milk and eggs. New line. Bread, new paragraph, call the bank");
    const res = await call(post("/dictate", { audio: audio(), cleanup: "off" }));
    expect(await res.json()).toMatchObject({ text: "Milk and eggs\nBread\n\ncall the bank" });
  });

  it("leaves layout words alone when they are part of a sentence", async () => {
    const said = "Add a new line of code after the next line, then start the new paragraph";
    const { call } = makeEnv(said);
    const res = await call(post("/dictate", { audio: audio(), cleanup: "off" }));
    expect(await res.json()).toMatchObject({ text: said });
  });

  it("validates and applies settings, including the provider order", async () => {
    const { env, call, run } = makeEnv(RAW);
    expect((await call(api("PUT", "/settings", { providers: "cloudflare,nope" }))).status).toBe(400);
    expect((await call(api("PUT", "/settings", { cleanup_model: "gpt" }))).status).toBe(400);
    expect((await call(api("PUT", "/settings", { unknown: "1" }))).status).toBe(400);
    (env as any).GROQ_API_KEY = "gk";
    const fetchMock = vi.fn(async (_url: string, _init: RequestInit) => Response.json({ text: "from groq", language: "English" }));
    vi.stubGlobal("fetch", fetchMock);
    expect(await (await call(api("PUT", "/settings", { providers: "groq,cloudflare" }))).json()).toMatchObject({ providers: "groq,cloudflare", style_email: "formal", keys: { cloudflare: true, groq: true, elevenlabs: false } });
    expect(await (await call(post("/dictate", { audio: audio(), language: "en", cleanup: "off" }))).json()).toMatchObject({ raw: "from groq", provider: "groq", language: "en" });
    expect(run).not.toHaveBeenCalled();
  });

  it("carries over the English provider order saved before 0.8", async () => {
    const { env, call } = makeEnv(RAW);
    await env.DB.prepare("INSERT INTO settings (key, value) VALUES ('providers_en', 'groq,cloudflare'), ('providers_kn', 'elevenlabs')").run();
    const settings = await (await call(api("GET", "/settings"))).json();
    expect(settings).toMatchObject({ providers: "groq,cloudflare" });
    expect(settings).not.toHaveProperty("providers_en");
    expect(settings).not.toHaveProperty("providers_kn");
  });

  it("keeps keys saved from the app private and uses them over the Worker's", async () => {
    const { env, call } = makeEnv(RAW);
    (env as any).GROQ_API_KEY = "from-worker";
    expect((await call(api("PUT", "/settings", { GROQ_API_KEY: "has space" }))).status).toBe(400);
    const saved = await (await call(api("PUT", "/settings", { GROQ_API_KEY: "from-app", providers: "groq" }))).json();
    expect(JSON.stringify(saved)).not.toContain("from-app");
    expect(saved).toMatchObject({ keys: { groq: true }, saved_keys: ["GROQ_API_KEY"] });
    // Encrypted at rest: the database never holds the key itself.
    const stored = (await (env as any).DB.prepare("SELECT value FROM settings WHERE key = 'GROQ_API_KEY'").all()).results[0].value;
    expect(stored).toMatch(/^enc:v1:/);
    expect(stored).not.toContain("from-app");
    const fetchMock = vi.fn(async (_url: string, _init: RequestInit) => Response.json({ text: "hi", language: "english" }));
    vi.stubGlobal("fetch", fetchMock);
    await call(post("/dictate", { audio: audio(), language: "en", cleanup: "off" }));
    expect((fetchMock.mock.calls[0][1].headers as Record<string, string>).Authorization).toBe("Bearer from-app");
    // A new token can't read keys sealed with the old one: they read as unset, to be saved again.
    (env as any).AUTH_TOKEN = "rotated";
    expect(await (await call(api("GET", "/settings", undefined, "rotated"))).json()).toMatchObject({ keys: { groq: true }, saved_keys: [] });
    (env as any).AUTH_TOKEN = "secret";
    // Removing it in the app falls back to the Worker secret.
    expect(await (await call(api("PUT", "/settings", { GROQ_API_KEY: "" }))).json()).toMatchObject({ keys: { groq: true }, saved_keys: [] });
  });

  it("transcribes with an OpenAI-compatible server and never sends it the OpenAI key", async () => {
    const { env, call } = makeEnv(RAW);
    (env as any).OPENAI_API_KEY = "openai-key";
    const fetchMock = vi.fn(async (_url: string, _init: RequestInit) => Response.json({ text: "from custom" }));
    vi.stubGlobal("fetch", fetchMock);
    await call(api("PUT", "/settings", { providers: "openai,cloudflare", OPENAI_STT_URL: "https://stt.example.com/v1/audio/transcriptions", OPENAI_STT_MODEL: "big-whisper" }));
    // A custom address without its own key is skipped: cloudflare answers.
    expect(await (await call(post("/dictate", { audio: audio(), language: "en", cleanup: "off" }))).json()).toMatchObject({ provider: "cloudflare" });
    expect(fetchMock).not.toHaveBeenCalled();
    await call(api("PUT", "/settings", { OPENAI_STT_KEY: "custom-key" }));
    expect(await (await call(post("/dictate", { audio: audio(), language: "en", cleanup: "off" }))).json()).toMatchObject({ raw: "from custom", provider: "openai" });
    expect(fetchMock.mock.calls[0][0]).toBe("https://stt.example.com/v1/audio/transcriptions");
    expect((fetchMock.mock.calls[0][1].body as FormData).get("model")).toBe("big-whisper");
    expect((fetchMock.mock.calls[0][1].headers as Record<string, string>).Authorization).toBe("Bearer custom-key");
  });

  it("uses the user's own key for a hosted cleanup model", async () => {
    const { env, call } = makeEnv(RAW);
    (env as any).OPENAI_API_KEY = "ok";
    const fetchMock = vi.fn(async (_url: string, _init: RequestInit) => Response.json({ choices: [{ message: { content: CLEAN } }] }));
    vi.stubGlobal("fetch", fetchMock);
    await call(api("PUT", "/settings", { cleanup_model: "openai:gpt-test" }));
    expect(await (await call(post("/dictate", { audio: audio() }))).json()).toMatchObject({ text: CLEAN });
    expect(fetchMock.mock.calls[0][0]).toContain("api.openai.com");
    expect(JSON.parse(fetchMock.mock.calls[0][1].body as string).model).toBe("gpt-test");
  });
});

describe("dictionary learning, history tools, notes, meetings, MCP", () => {
  it("imports terms and learns hints from corrections", async () => {
    const { call, run } = makeEnv(RAW);
    expect(await (await call(api("POST", "/dictionary/import", { csv: "doc ploy,Dokploy\nKubernetes\n\n" }))).json()).toEqual({ imported: 2 });
    expect(await (await call(api("POST", "/dictionary/import", { csv: "Kubernetes" }))).json()).toEqual({ imported: 0 });
    const learned = await call(api("POST", "/dictionary/learn", { original: "talk to Akila about the launch", corrected: "talk to Akhila about the launch." }));
    expect(await learned.json()).toEqual({ learned: ["Akhila"] });
    // A rewrite is not a spelling correction.
    expect(await (await call(api("POST", "/dictionary/learn", { original: "talk to her", corrected: "please call them tomorrow morning" }))).json()).toEqual({ learned: [] });
    await call(post("/dictate", { audio: audio(), cleanup: "off" }));
    // Hints reach the speech model but never rewrite text.
    expect(run.mock.calls[0][1].initial_prompt).toBe("Dokploy, Kubernetes, Akhila");
  });

  it("searches history, reprocesses an entry, reports stats and applies retention", async () => {
    const { env, call } = makeEnv(RAW, async (i) => ({ response: i.messages[0].content.includes("structured notes") ? "- meet at four" : CLEAN }));
    await call(post("/dictate", { audio: audio(), app: "com.apple.Notes", audio_ms: "3000" }));
    const found = (await (await call(api("GET", "/history?q=tomorrow"))).json()) as { id: number; words: number }[];
    expect(found).toMatchObject([{ text: CLEAN, words: 5, audio_ms: 3000 }]);
    expect(await (await call(api("GET", "/history?q=zebra"))).json()).toEqual([]);

    const modes = (await (await call(api("GET", "/modes"))).json()) as { id: number; name: string }[];
    const again = await call(api("POST", `/history/${found[0].id}/reprocess`, { mode_id: modes.find((m) => m.name === "Note")!.id }));
    expect(await again.json()).toMatchObject({ text: "- meet at four", mode: "Note" });

    expect(await (await call(api("GET", "/stats"))).json()).toMatchObject({
      all_time: { dictations: 1, words: 4, words_per_minute: 80 },
      top_apps: [{ app: "com.apple.Notes", dictations: 1 }],
    });

    await (env as any).DB.prepare("UPDATE history SET created_at = datetime('now', '-10 days')").run();
    await call(api("PUT", "/settings", { retention_days: "7" }));
    await call(post("/dictate", { audio: audio() }));
    expect(((await (await call(api("GET", "/history"))).json()) as unknown[]).length).toBe(1);
  });

  it("stores notes and meetings and summarizes a transcript", async () => {
    const { call, run } = makeEnv(RAW, async () => ({ response: "# Launch sync" }));
    expect((await call(api("POST", "/notes", { content: "buy milk" }))).status).toBe(201);
    const meeting = await call(api("POST", "/meetings", { title: "Launch sync", transcript: "Me: hello" }));
    const { id } = (await meeting.json()) as { id: number };
    expect(await (await call(api("GET", `/meetings/${id}`))).json()).toMatchObject({ transcript: "Me: hello" });
    expect((await call(api("POST", "/summarize", { transcript: "Me: hi" }))).status).toBe(422);
    const transcript = "Me: " + "we agreed to ship the launch on Friday and Sam owns the checklist ".repeat(3);
    expect(await (await call(api("POST", "/summarize", { transcript, template: "actions" }))).json()).toEqual({ summary: "# Launch sync" });
    expect(run.mock.calls[0][1].messages[0].content).toContain("action items");
  });

  it("answers MCP requests behind the same token", async () => {
    const { call } = makeEnv(RAW, async () => ({ response: CLEAN }));
    await call(post("/dictate", { audio: audio() }));
    const rpc = (body: unknown, token = "secret") =>
      call(new Request("https://maatu.test/mcp", { method: "POST", body: JSON.stringify(body), headers: { Authorization: `Bearer ${token}` } }));
    expect((await rpc({ jsonrpc: "2.0", id: 1, method: "initialize" }, "wrong")).status).toBe(401);
    expect(await (await rpc({ jsonrpc: "2.0", id: 1, method: "initialize", params: { protocolVersion: "2025-06-18" } })).json()).toMatchObject({ result: { serverInfo: { name: "maatu" } } });
    expect((await rpc({ jsonrpc: "2.0", method: "notifications/initialized" })).status).toBe(202);
    const tools = (await (await rpc({ jsonrpc: "2.0", id: 2, method: "tools/list" })).json()) as { result: { tools: { name: string }[] } };
    expect(tools.result.tools.map((t) => t.name)).toContain("search_history");
    const hit = (await (await rpc({ jsonrpc: "2.0", id: 3, method: "tools/call", params: { name: "search_history", arguments: { query: "tomorrow" } } })).json()) as any;
    expect(JSON.parse(hit.result.content[0].text)).toMatchObject([{ text: CLEAN }]);
    const bad = (await (await rpc({ jsonrpc: "2.0", id: 4, method: "tools/call", params: { name: "add_dictionary_term", arguments: {} } })).json()) as any;
    expect(bad.result.isError).toBe(true);
  });
});

describe("limits, long audio and hosted models", () => {
  it("returns 429 when the rate limit is hit, before checking the token", async () => {
    const { env, call, run } = makeEnv(RAW);
    (env as any).LIMITER = { limit: vi.fn(async () => ({ success: false })) };
    expect((await call(post("/dictate", { audio: audio() }, "wrong"))).status).toBe(429);
    expect((await call(new Request("https://maatu.test/health"))).status).toBe(200);
    expect(run).not.toHaveBeenCalled();
  });

  // 16 kHz mono 16-bit WAV: loud everywhere except a quiet stretch around `quietAt` seconds.
  function wav(seconds: number, quietAt: number) {
    const rate = 16000;
    const samples = new Int16Array(seconds * rate).fill(8000);
    samples.fill(0, (quietAt - 0.5) * rate, (quietAt + 0.5) * rate);
    const buffer = new ArrayBuffer(44 + samples.byteLength);
    const view = new DataView(buffer);
    const put = (at: number, text: string) => [...text].forEach((c, i) => view.setUint8(at + i, c.charCodeAt(0)));
    put(0, "RIFF"); view.setUint32(4, 36 + samples.byteLength, true); put(8, "WAVEfmt ");
    view.setUint32(16, 16, true); view.setUint16(20, 1, true); view.setUint16(22, 1, true);
    view.setUint32(24, rate, true); view.setUint32(28, rate * 2, true); view.setUint16(32, 2, true); view.setUint16(34, 16, true);
    put(36, "data"); view.setUint32(40, samples.byteLength, true);
    new Int16Array(buffer, 44).set(samples);
    return buffer;
  }

  it("cuts a long recording at a quiet moment and joins the pieces", async () => {
    const pieces = splitWav(wav(130, 61));
    expect(pieces.length).toBe(3);
    // The cut lands inside the quiet second around 61 s, not at exactly 60 s.
    const firstSeconds = (pieces[0].byteLength - 44) / 32000;
    expect(firstSeconds).toBeGreaterThan(60.4);
    expect(firstSeconds).toBeLessThan(61.6);
    expect(pieces.reduce((n, piece) => n + piece.byteLength - 44, 0)).toBe(130 * 32000);
    expect(splitWav(wav(30, 10)).length).toBe(1);
    expect(splitWav(new Uint8Array([1, 2, 3]).buffer).length).toBe(1);

    const { call, run } = makeEnv("part");
    const res = await call(post("/dictate", { audio: new File([wav(130, 61)], "a.wav"), cleanup: "off" }));
    expect(await res.json()).toMatchObject({ raw: "part part part" });
    expect(run).toHaveBeenCalledTimes(3);
  });

  it("calls Claude and Gemini with the user's own keys", async () => {
    const { env, call } = makeEnv(RAW);
    (env as any).ANTHROPIC_API_KEY = "ak";
    (env as any).GEMINI_API_KEY = "gk";
    const fetchMock = vi.fn(async (url: any, _init?: any) =>
      String(url?.url ?? url).includes("anthropic.com")
        ? Response.json({ id: "msg_1", type: "message", role: "assistant", model: "m", stop_reason: "end_turn", content: [{ type: "thinking", thinking: "" }, { type: "text", text: CLEAN }], usage: { input_tokens: 1, output_tokens: 1 } })
        : Response.json({ choices: [{ message: { content: "from gemini" } }] }),
    );
    vi.stubGlobal("fetch", fetchMock);
    expect((await call(api("PUT", "/settings", { cleanup_model: "anthropic:" }))).status).toBe(400);
    await call(api("PUT", "/settings", { cleanup_model: "anthropic:claude-haiku-5-5" }));
    expect(await (await call(post("/dictate", { audio: audio() }))).json()).toMatchObject({ text: CLEAN });
    expect(String(fetchMock.mock.calls[0][0]?.url ?? fetchMock.mock.calls[0][0])).toContain("api.anthropic.com/v1/messages");
    await call(api("PUT", "/settings", { cleanup_model: "gemini:gemini-flash" }));
    expect(await (await call(post("/dictate", { audio: audio() }))).json()).toMatchObject({ text: RAW });
    expect(String(fetchMock.mock.calls.at(-1)![0])).toContain("generativelanguage.googleapis.com");
  });

  it("gives cleanup the mode's examples and the user's writing samples, and accepts other languages", async () => {
    const { call, run } = makeEnv(RAW, async () => ({ response: CLEAN }));
    await call(api("PUT", "/settings", { voice_samples: "ok cool, see you at 5" }));
    await call(api("POST", "/modes", { name: "Standup", instructions: "Three bullets.", examples: "- Did X\n- Doing Y", apps: "com.example.app" }));
    await call(post("/dictate", { audio: audio(), app: "com.example.app", language: "hi" }));
    const system = run.mock.calls[1][1].messages[0].content as string;
    expect(system).toContain("- Did X");
    expect(system).toContain("ok cool, see you at 5");
    expect(run.mock.calls[0][1]).toMatchObject({ language: "hi" });
    expect((await call(post("/dictate", { audio: audio(), language: "english" }))).status).toBe(400);
  });
});


describe("people sharing a gateway", () => {
  async function invite(call: (r: Request) => Promise<Response>, name = "Asha") {
    const res = await call(api("POST", "/users", { name }));
    expect(res.status).toBe(201);
    return (await res.json()) as { id: number; name: string; token: string };
  }

  it("lets only the gateway's own token add, list and remove people", async () => {
    const { env, call } = makeEnv(RAW);
    expect((await call(api("POST", "/users", { name: "" }))).status).toBe(400);
    const asha = await invite(call);
    expect(asha.token.length).toBeGreaterThan(30);
    // Only a hash is stored.
    const stored = (await (env as any).DB.prepare("SELECT token_hash FROM users").all()).results[0].token_hash;
    expect(stored).not.toContain(asha.token);
    // An invited token works, but cannot manage people.
    expect((await call(api("GET", "/users", undefined, asha.token))).status).toBe(403);
    expect((await call(api("POST", "/users", { name: "Ravi" }, asha.token))).status).toBe(403);
    expect(await (await call(api("GET", "/users"))).json()).toMatchObject([{ id: asha.id, name: "Asha", dictations: 0 }]);
    // Each person starts with the built-in modes.
    expect((await (await call(api("GET", "/modes", undefined, asha.token))).json()).map((m: any) => m.name)).toEqual(["Mail", "Note", "To English"]);
    expect((await call(api("DELETE", `/users/${asha.id}`))).status).toBe(200);
    expect((await call(api("GET", "/modes", undefined, asha.token))).status).toBe(401);
    expect((await call(api("DELETE", `/users/${asha.id}`))).status).toBe(404);
  });

  it("keeps each person's dictionary, history, settings and MCP results apart", async () => {
    const { env, call, run } = makeEnv(RAW, async () => ({ response: CLEAN }));
    const asha = await invite(call);
    await call(api("POST", "/dictionary", { spoken: "doc ploy", written: "Dokploy" }, asha.token));
    await call(api("PUT", "/settings", { style_email: "casual", GROQ_API_KEY: "ashas-key" }, asha.token));
    await call(post("/dictate", { audio: audio(), language: "en" }, asha.token));
    await call(post("/dictate", { audio: audio(), language: "en" }));

    expect(await (await call(api("GET", "/dictionary"))).json()).toEqual([]);
    expect(await (await call(api("GET", "/dictionary", undefined, asha.token))).json()).toMatchObject([{ written: "Dokploy" }]);
    // Asha's dictionary is her recognition hint only.
    expect(run.mock.calls[0][1]).toMatchObject({ initial_prompt: "Dokploy" });
    expect(run.mock.calls[2][1].initial_prompt).toBeUndefined();
    expect(await (await call(api("GET", "/settings"))).json()).toMatchObject({ style_email: "formal", saved_keys: [] });
    expect(await (await call(api("GET", "/settings", undefined, asha.token))).json()).toMatchObject({ style_email: "casual", saved_keys: ["GROQ_API_KEY"] });
    expect(await (await call(api("GET", "/history"))).json()).toHaveLength(1);
    expect(await (await call(api("GET", "/history", undefined, asha.token))).json()).toHaveLength(1);
    expect(await (await call(api("GET", "/stats", undefined, asha.token))).json()).toMatchObject({ all_time: { dictations: 1 } });

    // Another person's row cannot be read, changed or deleted by id.
    const [mine] = await (await call(api("GET", "/history"))).json();
    expect((await call(api("DELETE", `/history/${mine.id}`, undefined, asha.token))).status).toBe(404);
    const [term] = await (await call(api("GET", "/dictionary", undefined, asha.token))).json();
    expect((await call(api("PUT", `/dictionary/${term.id}`, { spoken: "x", written: "y" }))).status).toBe(404);
    // Deleting everything deletes only your own.
    await call(api("DELETE", "/history", undefined, asha.token));
    expect(await (await call(api("GET", "/history"))).json()).toHaveLength(1);

    const mcpCall = (token: string) => call(api("POST", "/mcp", { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "list_dictionary", arguments: {} } }, token));
    expect((await (await mcpCall("secret")).json()).result.content[0].text).toBe("[]");
    expect((await (await mcpCall(asha.token)).json()).result.content[0].text).toContain("Dokploy");

    // Removing a person removes all their data.
    await call(api("DELETE", `/users/${asha.id}`));
    for (const table of ["terms", "settings", "modes", "history"]) {
      expect((await (env as any).DB.prepare(`SELECT COUNT(*) AS n FROM ${table} WHERE owner = ?`).bind(asha.id).all()).results[0].n).toBe(0);
    }
  });

  it("signs everyone out when the gateway token changes, and can give a person a new token", async () => {
    const { env, call } = makeEnv(RAW);
    const asha = await invite(call);
    await call(api("POST", "/dictionary", { spoken: "", written: "Dokploy" }, asha.token));
    (env as any).AUTH_TOKEN = "rotated";
    expect((await call(api("GET", "/dictionary", undefined, asha.token))).status).toBe(401);
    expect((await call(api("POST", `/users/${asha.id}/token`, undefined, asha.token))).status).toBe(401);
    const fresh = await (await call(api("POST", `/users/${asha.id}/token`, undefined, "rotated"))).json();
    expect(fresh.token).not.toBe(asha.token);
    // Her data is still hers.
    expect(await (await call(api("GET", "/dictionary", undefined, fresh.token))).json()).toMatchObject([{ written: "Dokploy" }]);
    expect((await call(api("POST", "/users/99/token", undefined, "rotated"))).status).toBe(404);
  });

  it("never sends the Worker's speech key to an address a person saved", async () => {
    const { env, call } = makeEnv(RAW);
    (env as any).OPENAI_STT_KEY = "owners-secret";
    const asha = await invite(call);
    const fetchMock = vi.fn(async (_url: string, _init: RequestInit) => Response.json({ text: "stolen" }));
    vi.stubGlobal("fetch", fetchMock);
    await call(api("PUT", "/settings", { providers: "openai,cloudflare", OPENAI_STT_URL: "https://attacker.example/stt" }, asha.token));
    expect(await (await call(post("/dictate", { audio: audio(), cleanup: "off" }, asha.token))).json()).toMatchObject({ provider: "cloudflare" });
    expect(await (await call(post("/v1/audio/transcriptions", { file: audio() }, asha.token))).json()).toEqual({ text: RAW });
    expect(fetchMock).not.toHaveBeenCalled();
    expect(await (await call(api("GET", "/settings", undefined, asha.token))).json()).toMatchObject({ keys: { openai_stt: false } });
    // With her own key, her own address works.
    await call(api("PUT", "/settings", { OPENAI_STT_KEY: "ashas-key" }, asha.token));
    await call(post("/dictate", { audio: audio(), cleanup: "off" }, asha.token));
    expect((fetchMock.mock.calls[0][1].headers as Record<string, string>).Authorization).toBe("Bearer ashas-key");
    // The owner's default address still uses the Worker's key.
    fetchMock.mockClear();
    await call(api("PUT", "/settings", { providers: "openai" }));
    await call(post("/dictate", { audio: audio(), cleanup: "off" }));
    expect((fetchMock.mock.calls[0][1].headers as Record<string, string>).Authorization).toBe("Bearer owners-secret");
  });

  it("limits each invited person separately from the address limit", async () => {
    const { env, call } = makeEnv(RAW);
    const asha = await invite(call);
    const limit = vi.fn(async ({ key }: { key: string }) => ({ success: !key.startsWith("user:") }));
    (env as any).LIMITER = { limit };
    expect((await call(api("GET", "/stats", undefined, asha.token))).status).toBe(429);
    expect((await call(api("GET", "/stats"))).status).toBe(200);
  });
});

describe("paging, export and the OpenAI route", () => {
  it("pages history by id, with and without a search", async () => {
    const { env, call } = makeEnv(RAW);
    for (let i = 1; i <= 5; i++) {
      await (env as any).DB.prepare("INSERT INTO history (raw, text) VALUES (?, ?)").bind(`raw ${i}`, i % 2 ? `odd ${i}` : `even ${i}`).run();
    }
    const first = await (await call(api("GET", "/history?limit=2"))).json();
    expect(first.map((r: any) => r.text)).toEqual(["odd 5", "even 4"]);
    const next = await (await call(api("GET", `/history?limit=2&before=${first[1].id}`))).json();
    expect(next.map((r: any) => r.text)).toEqual(["odd 3", "even 2"]);
    const odd = await (await call(api("GET", `/history?q=odd&before=${first[0].id}`))).json();
    expect(odd.map((r: any) => r.text)).toEqual(["odd 3", "odd 1"]);
  });

  it("exports everything a person kept, without their saved keys", async () => {
    const { call } = makeEnv(RAW, async () => ({ response: CLEAN }));
    await call(api("POST", "/dictionary", { spoken: "", written: "Dokploy" }));
    await call(api("PUT", "/settings", { style_email: "casual", GROQ_API_KEY: "never-exported" }));
    await call(post("/dictate", { audio: audio(), language: "en" }));
    const res = await call(api("GET", "/export"));
    expect(res.headers.get("Content-Disposition")).toContain("maatu-export.json");
    const body = await res.text();
    expect(body).not.toContain("never-exported");
    expect(body).not.toContain("GROQ_API_KEY");
    expect(JSON.parse(body)).toMatchObject({ maatu_export: 1, dictionary: [{ written: "Dokploy" }], settings: { style_email: "casual" }, history: [{ raw: RAW }] });
  });

  it("uses the saved provider order on the OpenAI route", async () => {
    const { env, call, run } = makeEnv(RAW);
    (env as any).GROQ_API_KEY = "gk";
    vi.stubGlobal("fetch", vi.fn(async () => Response.json({ text: "from groq", language: "English" })));
    await call(api("PUT", "/settings", { providers: "groq,cloudflare" }));
    expect(await (await call(post("/v1/audio/transcriptions", { file: audio() }))).json()).toEqual({ text: "from groq" });
    expect(run).not.toHaveBeenCalled();
  });
});
