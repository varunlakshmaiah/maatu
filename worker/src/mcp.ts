import { insertHint, stats } from "./store";

// Minimal MCP server over HTTP (JSON-RPC, one message per POST, JSON replies). Same bearer token as the rest of the gateway.
// Read access to history, meetings and the dictionary, plus adding dictionary terms.

interface Tool {
  description: string;
  properties: Record<string, { type: string; description: string }>;
  required?: string[];
  run(env: Env, owner: number, args: Record<string, unknown>): Promise<unknown>;
}

const limitOf = (args: Record<string, unknown>) => Math.min(100, Math.max(1, Number(args.limit) || 20));
const HISTORY_COLUMNS = "id, created_at, text, language, app, device, mode";

const TOOLS: Record<string, Tool> = {
  search_history: {
    description: "Search past dictations by text.",
    properties: { query: { type: "string", description: "Text to look for" }, limit: { type: "number", description: "Max results (default 20)" } },
    required: ["query"],
    run: async (env, owner, args) => {
      const like = `%${String(args.query).replace(/[%_]/g, "")}%`;
      return (await env.DB.prepare(`SELECT ${HISTORY_COLUMNS} FROM history WHERE owner = ? AND (text LIKE ? OR raw LIKE ?) ORDER BY id DESC LIMIT ?`)
        .bind(owner, like, like, limitOf(args))
        .all()).results;
    },
  },
  recent_history: {
    description: "List the most recent dictations.",
    properties: { limit: { type: "number", description: "Max results (default 20)" } },
    run: async (env, owner, args) => (await env.DB.prepare(`SELECT ${HISTORY_COLUMNS} FROM history WHERE owner = ? ORDER BY id DESC LIMIT ?`).bind(owner, limitOf(args)).all()).results,
  },
  dictation_stats: {
    description: "Dictation totals, speaking speed and most used apps.",
    properties: {},
    run: (env, owner) => stats(env, owner),
  },
  list_dictionary: {
    description: "List the custom dictionary (heard-as and write-as pairs).",
    properties: {},
    run: async (env, owner) => (await env.DB.prepare("SELECT id, spoken, written FROM terms WHERE owner = ? ORDER BY id").bind(owner).all()).results,
  },
  add_dictionary_term: {
    description: "Add a word to the dictionary. Give `spoken` to also replace a misheard form.",
    properties: { written: { type: "string", description: "Correct spelling" }, spoken: { type: "string", description: "How it is misheard (optional)" } },
    required: ["written"],
    run: async (env, owner, args) => {
      const written = String(args.written ?? "").trim();
      if (!written || written.length > 200) throw new Error("written must be 1 to 200 characters");
      // Same duplicate check as the app's import and learning.
      const res = await insertHint(env, owner, String(args.spoken ?? "").trim().slice(0, 200), written).run();
      return res.meta.changes ? { id: res.meta.last_row_id, written } : { written, already_known: true };
    },
  },
  list_meetings: {
    description: "List recorded meetings with their summaries.",
    properties: { limit: { type: "number", description: "Max results (default 20)" } },
    run: async (env, owner, args) => (await env.DB.prepare("SELECT id, created_at, title, summary FROM meetings WHERE owner = ? ORDER BY id DESC LIMIT ?").bind(owner, limitOf(args)).all()).results,
  },
  read_meeting: {
    description: "Read one meeting: title, summary and full transcript.",
    properties: { id: { type: "number", description: "Meeting id" } },
    required: ["id"],
    run: async (env, owner, args) => (await env.DB.prepare("SELECT * FROM meetings WHERE id = ? AND owner = ?").bind(Number(args.id), owner).all()).results[0] ?? { error: "not found" },
  },
};

export async function mcp(request: Request, env: Env, owner: number, version: string): Promise<Response> {
  let message: { id?: unknown; method?: string; params?: Record<string, any> };
  try {
    message = await request.json();
  } catch {
    return Response.json({ jsonrpc: "2.0", id: null, error: { code: -32700, message: "parse error" } }, { status: 400 });
  }
  // Notifications carry no id and get no reply body.
  if (message.id === undefined) return new Response(null, { status: 202 });
  const reply = (result: unknown) => Response.json({ jsonrpc: "2.0", id: message.id, result });

  switch (message.method) {
    case "initialize":
      return reply({
        protocolVersion: message.params?.protocolVersion ?? "2025-06-18",
        capabilities: { tools: {} },
        serverInfo: { name: "maatu", version },
      });
    case "ping":
      return reply({});
    case "tools/list":
      return reply({
        tools: Object.entries(TOOLS).map(([name, tool]) => ({
          name,
          description: tool.description,
          inputSchema: { type: "object", properties: tool.properties, required: tool.required ?? [] },
        })),
      });
    case "tools/call": {
      const tool = TOOLS[message.params?.name];
      if (!tool) return Response.json({ jsonrpc: "2.0", id: message.id, error: { code: -32602, message: "unknown tool" } });
      try {
        const result = await tool.run(env, owner, message.params?.arguments ?? {});
        return reply({ content: [{ type: "text", text: JSON.stringify(result) }] });
      } catch (err) {
        return reply({ content: [{ type: "text", text: err instanceof Error ? err.message : "tool failed" }], isError: true });
      }
    }
    default:
      return Response.json({ jsonrpc: "2.0", id: message.id, error: { code: -32601, message: "method not found" } });
  }
}
