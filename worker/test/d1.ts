import { readdirSync, readFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";

// Just enough of the D1 API for the Worker, backed by real SQLite with the real migrations.
export function fakeD1() {
  const db = new DatabaseSync(":memory:");
  const dir = new URL("../migrations/", import.meta.url);
  for (const file of readdirSync(dir).sort()) db.exec(readFileSync(new URL(file, dir), "utf8"));

  const statement = (sql: string, args: unknown[] = []) => ({
    bind: (...bound: unknown[]) => statement(sql, bound),
    // D1 returns rows and write metadata from either call.
    all: async () => {
      if (/^\s*select/i.test(sql)) return { results: db.prepare(sql).all(...(args as never[])), meta: { changes: 0, last_row_id: 0 } };
      const res = db.prepare(sql).run(...(args as never[]));
      return { results: [], meta: { changes: Number(res.changes), last_row_id: Number(res.lastInsertRowid) } };
    },
    run() {
      return this.all();
    },
    async first() {
      return (await this.all()).results[0] ?? null;
    },
  });
  return {
    prepare: (sql: string) => statement(sql),
    batch: (statements: { all: () => Promise<unknown> }[]) => Promise.all(statements.map((s) => s.all())),
  };
}
