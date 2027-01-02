// A database of the app's own in a file: SQL, through the SQLite that comes with
// the system. Main thread only.
//
//   const db = try openDatabase("notes", Array<String>(
//     "create table notes (id integer primary key, title text not null, done boolean not null default false)"
//   ));
//   try db.run("insert into notes (title) values (?)", title);
//   const open = try db.query("select id, title from notes where done = ?", false).all<Note>();

import { Map } from "std/collections";
import json from "std/json";
import { thread } from "std/thread";
import { AsyncMemo, NotReady, Runtime, Signal } from "signals";
import { Wire } from "./bridge.zs";
import { dataFolder, fileIn } from "./files.zs";
import { Answer, Asker, Connection, DatabaseError, Rows, SCHEMA, Touched } from "./sql.zs";
import { published } from "./zapp.zs";

export { DatabaseError } from "./sql.zs";

// Opens `name`.db in the app's own folder (dataFolder in "zapp/files"), and
// makes it when it isn't there. `steps` make its tables: each is SQL that runs
// once in the life of a file, in order, all of it or none of it. Add to the end
// for the next version of the app, and never change one that has shipped. A
// file that has had more steps than there are is from a newer version, and
// isn't opened.
//
// Open each once, and hand it to what needs it: a live query hears only of
// changes made through the same Database.
@thread(main)
export function openDatabase(name: String, steps: Array<String>): Database throws DatabaseError {
  return try Database.open(published.get(), fileIn(dataFolder(), `${name}.db`), in steps);
}

// The same for a file anywhere, or ":memory:" for one that's gone with it, as
// for a test.
@thread(main)
export function openDatabaseAt(path: String, steps: Array<String>): Database throws DatabaseError {
  return try Database.open(published.get(), path, in steps);
}

// What run() did.
export struct RunResult {
  changes: i32;   // how many rows it added, changed or deleted
  id: i64;        // of the last row added
}

// A value for a statement as JSON, or why it can't be one.
struct Given {
  json: String;
  problem: String;
}

// SQL with its values. all, first and value run it, and T is made from the
// columns: a struct by their names, where an Option takes a null. Columns it
// has no field for are left out. A boolean is only for a column declared as
// one, and Bytes (from "zapp") for a blob.
@thread(main)
export struct Query {
  internal on: Database;
  internal sql: String;
  internal given: Array<Given>;

  // Every row.
  function all<T>(move this): Array<T> throws DatabaseError {
    const text = try this.on.read(in this.sql, in this.given, Rows.objects);
    return try made<Array<T>>(in text);
  }

  // The first one, if there is one.
  function first<T>(move this): Option<T> throws DatabaseError {
    const text = try this.on.read(in this.sql, in this.given, Rows.first);
    return try firstOf<T>(in text);
  }

  // The first row's first column, as for a count: value<i64>(). When there may
  // be no row, or a null in it, T is an Option.
  function value<T>(move this): T throws DatabaseError {
    const text = try this.on.read(in this.sql, in this.given, Rows.value);
    return try made<T>(in text);
  }
}

// A query that runs on a thread of its own, for one that would hold up the
// app's windows: all, first and value as Query has them, each to be awaited.
@thread(main)
export struct BackgroundQuery {
  internal path: String;
  internal sql: String;
  internal given: Array<Given>;

  async function all<T>(move this): Array<T> throws DatabaseError {
    const text = try await elsewhere(copy this.path, copy this.sql, copy this.given, Rows.objects);
    return try made<Array<T>>(in text);
  }

  async function first<T>(move this): Option<T> throws DatabaseError {
    const text = try await elsewhere(copy this.path, copy this.sql, copy this.given, Rows.first);
    return try firstOf<T>(in text);
  }

  async function value<T>(move this): T throws DatabaseError {
    const text = try await elsewhere(copy this.path, copy this.sql, copy this.given, Rows.value);
    return try made<T>(in text);
  }
}

@thread(main)
export class Database {
  internal name: String;   // a page's for it: the file's, without .db
  internal rt: Runtime;
  private path: String;
  private connection: Connection;
  private tables: Tables;

  private constructor(path: String, rt: Runtime, connection: Connection) {
    this.name = nameOf(in path);
    this.path = path;
    this.rt = rt;
    this.connection = connection;
    this.tables = new Tables({ rt: rt, marks: Map<String, Signal<i32>>(), held: Array<String>(), holds: false });
  }

  internal static function open(rt: Runtime, path: String, in steps: Array<String>): Database throws DatabaseError {
    const connection = try Connection.open(in path, false);
    // Readers don't wait for a writer, and what's committed outlasts a crash of
    // the app; a power cut can lose the last of it, but never mixes it up.
    try connection.script("pragma busy_timeout = 5000; pragma journal_mode = wal; pragma synchronous = normal; pragma foreign_keys = on");
    const db = new Database(path, rt, connection);
    try db.bringUp(in steps);
    return db;
  }

  // Runs the steps this file hasn't had.
  private function bringUp(in steps: Array<String>): void throws DatabaseError {
    const had = try this.query("pragma user_version").value<i32>();
    if (usize(had) > steps.length) {
      throw DatabaseError({ message: `${this.name}.db is from a newer version of the app: it has had ${had} steps, and this one knows ${steps.length}` });
    }
    const connection = this.connection;
    let at = usize(had);
    while (at < steps.length) {
      const step = copy steps[at];
      at = at + 1;
      const number = at;
      const ran = attempt this.transaction(move () => {
        try connection.script(in step);
        try connection.script(`pragma user_version = ${number}`);
      });
      match (ran) {
        success => {}
        failure(problem) => throw DatabaseError({ message: `step ${number} of ${this.name}.db: ${problem.message}`, code: problem.code });
      }
    }
  }

  // SQL that gives rows, and a value for each `?` in it, or one struct whose
  // fields fill the `:name`s. Put every value there, and never into the text
  // with ${}: that's how someone's title becomes SQL. Nothing runs until all,
  // first or value is called.
  overload function query(sql: String): Query {
    return Query({ on: this, sql: sql, given: Array<Given>() });
  }

  overload function query<A>(sql: String, a: A): Query {
    return Query({ on: this, sql: sql, given: Array<Given>(given(a)) });
  }

  overload function query<A, B>(sql: String, a: A, b: B): Query {
    return Query({ on: this, sql: sql, given: Array<Given>(given(a), given(b)) });
  }

  overload function query<A, B, C>(sql: String, a: A, b: B, c: C): Query {
    return Query({ on: this, sql: sql, given: Array<Given>(given(a), given(b), given(c)) });
  }

  overload function query<A, B, C, D>(sql: String, a: A, b: B, c: C, d: D): Query {
    return Query({ on: this, sql: sql, given: Array<Given>(given(a), given(b), given(c), given(d)) });
  }

  // The same, run on a thread of its own, which sees what's committed:
  //
  //   const found = try await db.queryInBackground("select * from notes where body like ?", words).all<Note>();
  overload function queryInBackground(sql: String): BackgroundQuery {
    return BackgroundQuery({ path: copy this.path, sql: sql, given: Array<Given>() });
  }

  overload function queryInBackground<A>(sql: String, a: A): BackgroundQuery {
    return BackgroundQuery({ path: copy this.path, sql: sql, given: Array<Given>(given(a)) });
  }

  overload function queryInBackground<A, B>(sql: String, a: A, b: B): BackgroundQuery {
    return BackgroundQuery({ path: copy this.path, sql: sql, given: Array<Given>(given(a), given(b)) });
  }

  overload function queryInBackground<A, B, C>(sql: String, a: A, b: B, c: C): BackgroundQuery {
    return BackgroundQuery({ path: copy this.path, sql: sql, given: Array<Given>(given(a), given(b), given(c)) });
  }

  overload function queryInBackground<A, B, C, D>(sql: String, a: A, b: B, c: C, d: D): BackgroundQuery {
    return BackgroundQuery({ path: copy this.path, sql: sql, given: Array<Given>(given(a), given(b), given(c), given(d)) });
  }

  // SQL that changes something, with values as query() takes them.
  overload function run(sql: String): RunResult throws DatabaseError {
    return try this.change(in sql, Array<Given>());
  }

  overload function run<A>(sql: String, a: A): RunResult throws DatabaseError {
    return try this.change(in sql, Array<Given>(given(a)));
  }

  overload function run<A, B>(sql: String, a: A, b: B): RunResult throws DatabaseError {
    return try this.change(in sql, Array<Given>(given(a), given(b)));
  }

  overload function run<A, B, C>(sql: String, a: A, b: B, c: C): RunResult throws DatabaseError {
    return try this.change(in sql, Array<Given>(given(a), given(b), given(c)));
  }

  overload function run<A, B, C, D>(sql: String, a: A, b: B, c: C, d: D): RunResult throws DatabaseError {
    return try this.change(in sql, Array<Given>(given(a), given(b), given(c), given(d)));
  }

  // All of what `body` does here, or none of it: an error thrown in it undoes
  // the rest, and is thrown on. Live queries hear of it once, at the end. Many
  // changes are also far faster in one. One can't be in another.
  function transaction(in body: @thread(main) () => void throws DatabaseError): void throws DatabaseError {
    try this.connection.script("begin immediate");
    let tables = this.tables;
    tables.hold();
    match (attempt body()) {
      success => {}
      failure(problem) => {
        this.undo();
        throw problem;
      }
    }
    match (attempt this.connection.script("commit")) {
      success => tables.release(true);
      failure(problem) => {   // a foreign key that's checked at the end, or a full disk
        this.undo();
        throw problem;
      }
    }
  }

  private function undo(): void {
    const undone = attempt this.connection.script("rollback");   // some failures have done it already
    let tables = this.tables;
    tables.release(false);
  }

  // What `read` gives, read again when a table that it queried changes, or a
  // signal it read does. It's used as an asyncMemo is: in a view's text or a
  // List's items as it is, with <Errored> for a failure. Only changes made
  // through this Database count, not another program's.
  //
  //   const open = db.live(move () => try db.query("select * from notes where done = ?", false).all<Note>());
  function live<T>(read: @thread(main) () => T throws DatabaseError): AsyncMemo<T> {
    return this.rt.asyncMemo<T>(move (): T throws NotReady => {
      match (attempt read()) {
        success(value) => return value;
        failure(problem) => throw NotReady.failed(copy problem.message);
      }
    });
  }

  internal function read(in sql: String, in given: Array<Given>, rows: Rows): String throws DatabaseError {
    const values = try parsed(in given);
    const { rows: text } = try this.execute(in sql, in values, rows, Asker.app);
    return text;
  }

  private function change(in sql: String, in given: Array<Given>): RunResult throws DatabaseError {
    const values = try parsed(in given);
    const { changes, id } = try this.execute(in sql, in values, Rows.arrays, Asker.app);
    return RunResult({ changes: changes, id: id });
  }

  // Runs one statement, and tells the live queries.
  internal function execute(in sql: String, in values: Array<json.JsonValue>, rows: Rows, asker: Asker): Answer throws DatabaseError {
    let touched = Touched();
    const ran = attempt this.connection.execute(in sql, in values, rows, asker, inout touched);
    let tables = this.tables;
    tables.heard(in touched);
    match (move ran) {
      success(answer) => return answer;
      failure(problem) => throw problem;
    }
  }
}

// Which tables live queries read: a signal for each, set when it changes.
@thread(main)
class Tables {
  rt: Runtime;
  marks: Map<String, Signal<i32>>;
  holds: boolean;          // in a transaction
  held: Array<String>;     // those it has changed so far

  function heard(inout this, in touched: Touched): void {
    const schema = copy SCHEMA;
    for (const name of touched.reads) { this.reads(in name); }
    this.reads(in schema);   // and one that failed, as for a table that's yet to come
    for (const name of touched.writes) {
      if (touched.changed || name == schema) this.wrote(in name);
    }
  }

  // Tracked, by a live query that's running.
  private function reads(inout this, in name: String): void {
    match (this.marks.get(name)) {
      some(mark) => {
        const seen = mark.get();
      }
      none => {
        const mark = this.rt.signal<i32>(0);
        const seen = mark.get();
        this.marks.set(copy name, mark);
      }
    }
  }

  private function wrote(inout this, in name: String): void {
    if (!this.holds) {
      this.changed(in name);
      return;
    }
    for (const one of this.held) {
      if (one == name) return;
    }
    this.held.push(copy name);
  }

  private function changed(in name: String): void {
    match (this.marks.get(name)) {
      some(mark) => mark.update((in count: i32): i32 => count == 2147483647 ? 0 : count + 1);
      none => {}
    }
  }

  function hold(inout this): void {
    this.holds = true;
  }

  function release(inout this, kept: boolean): void {
    const names = copy this.held;
    this.held = Array<String>();
    this.holds = false;
    if (!kept) return;
    for (const name of names) { this.changed(in name); }
  }
}

// "notes" for /some/where/notes.db.
function nameOf(in path: String): String {
  let start: usize = 0;
  match (path.lastByteIndexOf("/")) { some(at) => start = at + 1; none => {} }
  match (path.lastByteIndexOf("\\")) { some(at) => if (at >= start) start = at + 1; none => {} }
  const end = path.endsWith(".db") ? path.byteLength - 3 : path.byteLength;
  return path.copyBytes(start, end);
}

function given<A>(value: A): Given {
  const held = Wire<A>({ value: value });
  match (attempt json.encode(in held)) {
    success(text) => return Given({ json: text.copyBytes(9, text.byteLength - 1), problem: "" });   // without {"value": and }
    failure(why) => return Given({ json: "", problem: copy why.message });
  }
}

function parsed(in given: Array<Given>): Array<json.JsonValue> throws DatabaseError {
  let values = Array<json.JsonValue>();
  for (const one of given) {
    if (one.problem != "") throw DatabaseError({ message: copy one.problem });
    match (attempt json.parse(in one.json)) {
      success(value) => values.push(value);
      failure(why) => throw DatabaseError({ message: copy why.message });
    }
  }
  return values;
}

// Runs a query on another thread, with a connection of its own that can only read.
async function elsewhere(path: String, sql: String, given: Array<Given>, rows: Rows): String throws DatabaseError {
  const work = thread.spawn(move (): String throws DatabaseError => {
    if (path == ":memory:") throw DatabaseError({ message: "a database in memory has no second connection: use query" });
    const connection = try Connection.open(in path, true);
    try connection.script("pragma busy_timeout = 5000");
    const values = try parsed(in given);
    let touched = Touched();
    const answer = try connection.execute(in sql, in values, rows, Asker.app, inout touched);
    return copy answer.rows;
  });
  return try await work;
}

function firstOf<T>(in text: String): Option<T> throws DatabaseError {
  let rows = try made<Array<T>>(in text);
  return rows.pop();
}

// T from the JSON text of it.
function made<T>(in text: String): T throws DatabaseError {
  match (attempt json.decode<Wire<T>>(`{"value":${text}}`)) {
    success(wire) => {
      const { value } = move wire;
      return value;
    }
    failure(why) => throw DatabaseError({ message: `the rows don't fit: ${why.message}` });
  }
}
