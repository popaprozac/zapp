// SQL in a database the app opened (see zapp/database). The page's bridge must
// grant it: databaseQuery(db) from zapp/grants to read, or databaseRun(db) to
// read and change rows.
import { AsyncMirror, BridgeError, CommandError, encode, type ZAsyncSignal } from "./index.ts";
import { granted } from "./granted.ts";

// What a column holds, and what fills a place in the SQL. A blob is bytes, and
// a column declared boolean holds true or false. A whole number past 2^53 loses
// its last digits, as any does in JavaScript.
export type Value = string | number | boolean | null | Uint8Array;

export interface Statement {
  sql: string;
  values?: readonly Value[];
}

export interface RunResult {
  changes: number; // how many rows it added, changed or deleted
  id: number;      // of the last row added
}

// The SQL couldn't run. `code` is SQLite's number for why, as 2067 for a second
// value where only one may be (https://sqlite.org/rescode.html), or 0 when it's
// Zapp that refused it.
export class DatabaseError extends Error {
  readonly code: number;

  constructor(message: string, code: number) {
    super(message);
    this.name = "DatabaseError";
    this.code = code;
  }
}

// In each, a `?` takes the next of `values`. Put every value there, and never
// into the text with ${}: that's how someone's title becomes SQL.
export interface Database {
  // Each row as an object, by the columns' names.
  query<T = Record<string, Value>>(sql: string, values?: readonly Value[]): Promise<T[]>;
  // Each row as an array, in the columns' order.
  rows(sql: string, values?: readonly Value[]): Promise<Value[][]>;
  // For SQL that changes rows.
  run(sql: string, values?: readonly Value[]): Promise<RunResult>;
  // Runs them in order, all or none: an error in one undoes those before it.
  batch(statements: readonly Statement[]): Promise<(RunResult & { rows: Value[][] })[]>;
  // The rows, and again whenever they change, whoever changed them: another
  // page, or the app. It runs until its last subscriber stops, and again for
  // the next one. Make it once, outside what a framework draws again.
  live<T = Record<string, Value>>(sql: string, values?: readonly Value[]): ZAsyncSignal<T[]>;
}

type Ask = (step: string, statements: readonly Statement[], id?: number, signal?: AbortSignal) => Promise<any>;

let lives = 0;

// `name` is the file's, without .db: "notes" for openDatabase("notes", ...).
export function database(name: string): Database {
  const ask: Ask = async (step, statements, id = 0, signal) => {
    const input = { step, id, statements: statements.map(({ sql, values }) => ({ sql, values: encode(values ?? []) })) };
    try {
      return await command(name)(input, { signal });
    } catch (problem) {
      if (!(problem instanceof CommandError)) throw problem;
      const { message, code } = problem.error as DatabaseError;
      throw new DatabaseError(message, code);
    }
  };
  return {
    query: (sql, values) => ask("query", [{ sql, values }]),
    rows: (sql, values) => ask("rows", [{ sql, values }]),
    run: (sql, values) => ask("run", [{ sql, values }]),
    batch: (statements) => ask("batch", statements),
    live: (sql, values) => live(ask, { sql, values }),
  };
}

// What the bridge grants: databaseRun does all that databaseQuery does.
function command(name: string) {
  try {
    return granted(`zapp.database.run.${name}`);
  } catch {
    return granted(`zapp.database.query.${name}`);
  }
}

function live<T>(ask: Ask, statement: Statement): ZAsyncSignal<T[]> {
  const rows = new AsyncMirror(null);
  let listeners = 0;
  let stop: (() => void) | undefined;
  const start = async () => {
    const id = ++lives;
    const going = new AbortController();
    stop = () => {
      stop = undefined;
      going.abort();
      ask("stop", [], id).catch(() => {});
    };
    // Each answer comes when the rows are others than the last one's.
    for (let step = "live"; ; step = "next") {
      const load = await ask(step, step === "live" ? [statement] : [], id, going.signal).catch((problem: Error) => problem);
      if (going.signal.aborted) return;
      rows.patch({ name: "", wire: load instanceof Error ? { failed: load.message } : { value: load } });
      // The SQL's own error can pass, as when the table comes. The bridge's doesn't.
      if (load instanceof Error && !(load instanceof DatabaseError)) {
        stop = undefined;
        return;
      }
    }
  };
  start();
  return {
    get: () => rows.value as Promise<T[]>,
    subscribe(listener) {
      listeners += 1;
      if (!stop) start();
      const leave = rows.subscribe(listener as (value: unknown) => void);
      let left = false;
      return () => {
        if (left) return;
        left = true;
        leave();
        listeners -= 1;
        if (listeners === 0) stop?.();
      };
    },
  };
}
