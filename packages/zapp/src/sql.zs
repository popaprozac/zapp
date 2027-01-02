// One connection to an SQLite file: runs a statement and tells what it touched.
// database.zs has one on the main thread, and a background query one on its own.

import { Map } from "std/collections";
import json from "std/json";
import { TextBuffer } from "std/text";
import { base64, fromBase64 } from "./base64.zs";
import { quote } from "./bridge.zs";
import native from "./database.h";
import { sameName } from "./requests.zs";

// SQLite's own message, and its number for it: 2067 for a second value where
// only one may be, say (https://sqlite.org/rescode.html). 0 for Zapp's own.
export struct DatabaseError {
  message: String;
  code: i32 = 0;
}

// Who a statement is from, and so what it may do. Nobody attaches another file,
// whose changes no live query would hear of. A page reads, or reads and changes
// rows, and that's all: what it runs is checked by what it does, not how it's
// spelled.
internal enum Asker {
  app,
  reader,
  writer,
}

// How rows are written as JSON.
internal enum Rows {
  objects,   // [{"id":1,"title":"Milk"},...]
  first,     // the same, with one at most
  arrays,    // [[1,"Milk"],...]
  value,     // the first row's first column, null when there's none
}

// What a statement read and changed, by table, also when it failed.
internal struct Touched {
  reads: Array<String> = Array<String>();
  writes: Array<String> = Array<String>();
  changed: boolean = false;
}

internal struct Answer {
  rows: String;
  changes: i32;   // rows, not counting what triggers did
  id: i64;        // of the last one added, 0 when it added none
}

// SQLite's numbers.
const READ_ONLY: i32 = 1;
const READ_WRITE_CREATE: i32 = 6;
const ROW: i32 = 100;
const DONE: i32 = 101;
const INTEGER: i32 = 1;
const REAL: i32 = 2;
const BLOB: i32 = 4;
const NULL: i32 = 5;
const DELETES: i32 = 9;
const INSERTS: i32 = 18;
const PRAGMA: i32 = 19;
const READS: i32 = 20;
const SELECTS: i32 = 21;
const TRANSACTION: i32 = 22;
const UPDATES: i32 = 23;
const ATTACHES: i32 = 24;
const DETACHES: i32 = 25;
const CALLS: i32 = 31;
const SAVEPOINT: i32 = 32;
const RECURSES: i32 = 33;

// Where SQLite keeps the tables themselves. Changing them writes here.
internal const SCHEMA: String = "sqlite_master";

internal class Connection {
  private handle: native.sqlite3;

  private constructor(handle: native.sqlite3) {
    this.handle = handle;
  }

  static function open(in path: String, readOnly: boolean): Connection throws DatabaseError {
    if (!native.db_ready()) throw DatabaseError({ message: "this system has no SQLite" });
    let opened: native.sqlite3 | null;
    const code = native.db_open_v2(path, out opened, readOnly ? READ_ONLY : READ_WRITE_CREATE, null);
    if (opened == null) throw DatabaseError({ message: `${path} couldn't be opened`, code: code });
    const made = new Connection(move opened);
    if (code != 0) {
      const why = made.problem(code);
      throw DatabaseError({ message: `${path}: ${why.message}`, code: code });
    }
    const set = native.db_extended_result_codes(made.handle, 1);
    return made;
  }

  // One statement after another, without values or rows.
  function script(in sql: String): void throws DatabaseError {
    const code = native.db_exec(this.handle, sql, null, null, null);
    if (code != 0) throw this.problem(code);
  }

  // Runs one statement.
  function execute(in sql: String, in values: Array<json.JsonValue>, rows: Rows, asker: Asker, inout touched: Touched): Answer throws DatabaseError {
    const made = try this.compile(in sql, asker, inout touched);
    try this.bind(in made, in values);
    const before = native.db_total_changes(this.handle);
    const ran = attempt this.read(in made, rows, touched.writes.length == 0);
    // A failed one can have changed rows: `insert or fail` keeps those before.
    touched.changed = native.db_total_changes(this.handle) != before;
    match (move ran) {
      success(text) => {
        if (!touched.changed) return Answer({ rows: text, changes: 0, id: 0 });
        return Answer({ rows: text, changes: native.db_changes(this.handle), id: native.db_last_insert_rowid(this.handle) });
      }
      failure(problem) => throw problem;
    }
  }

  private function compile(in sql: String, asker: Asker, inout touched: Touched): native.sqlite3_stmt throws DatabaseError {
    let reads = Array<String>();
    let writes = Array<String>();
    let refusal = "";
    let made: native.sqlite3_stmt | null;
    let more: boolean;
    const code = native.db_compile(this.handle, sql, out made, out more, (action: i32, about: cstring): i32 => {
      const name = String.from(about);
      const why = refused(asker, action, in name);
      if (why != "") {
        if (refusal == "") refusal = why;
        return 1;
      }
      if (action == READS && !isIn(in name, in reads)) reads.push(copy name);
      if (isWrite(action) && !isIn(in name, in writes)) writes.push(copy name);
      return 0;
    });
    touched.reads = reads;
    touched.writes = writes;
    if (refusal != "") throw DatabaseError({ message: refusal });
    if (code != 0) throw this.problem(code);
    if (made == null) throw DatabaseError({ message: "there's no SQL in it" });
    if (more) throw DatabaseError({ message: "it's more than one statement: run them one at a time" });
    // VACUUM, which can write a file anywhere, doesn't say what it does.
    if (asker != Asker.app && touched.writes.length == 0 && native.db_stmt_readonly(in made) == 0) {
      throw DatabaseError({ message: NOT_A_ROW });
    }
    return move made;
  }

  private function read(in made: native.sqlite3_stmt, rows: Rows, stops: boolean): String throws DatabaseError {
    const count = native.db_column_count(in made);
    let heads = Array<String>();
    let booleans = Array<boolean>();
    let at: i32 = 0;
    while (at < count) {
      const name = native.db_column_name(in made, at);
      const between = at == 0 ? "" : ",";
      heads.push(rows == Rows.arrays || name == null ? copy between : `${between}${quote(String.from(name))}:`);
      // SQLite has no booleans: 0 and 1 are, in a column declared as one.
      const declared = native.db_column_decltype(in made, at);
      const type = declared == null ? "" : String.from(declared);
      booleans.push(sameName(in type, "boolean") || sameName(in type, "bool"));
      at = at + 1;
    }
    const opens = rows == Rows.arrays ? "[" : "{";
    const closes = rows == Rows.arrays ? "]" : "}";
    let text = TextBuffer();
    if (rows != Rows.value) text.append("[");
    let found: i32 = 0;
    let step = native.db_step(in made);
    while (step == ROW) {
      // What changes rows runs to its end, whatever is wanted of the answer.
      const wanted = found == 0 || rows == Rows.objects || rows == Rows.arrays;
      if (!wanted && stops) break;
      if (wanted && rows == Rows.value) {
        try this.write(in made, 0, booleans[0], inout text);
      } else if (wanted) {
        if (found > 0) text.append(",");
        text.append(opens);
        at = 0;
        while (at < count) {
          text.append(heads[usize(at)]);
          try this.write(in made, at, booleans[usize(at)], inout text);
          at = at + 1;
        }
        text.append(closes);
      }
      found = found + 1;
      step = native.db_step(in made);
    }
    if (step != DONE && step != ROW) throw this.problem(step);
    if (rows != Rows.value) text.append("]");
    else if (found == 0) text.append("null");
    return text.finish();
  }

  // One column of the current row.
  private function write(in made: native.sqlite3_stmt, at: i32, isBoolean: boolean, inout text: TextBuffer): void throws DatabaseError {
    const type = native.db_column_type(in made, at);
    if (type == NULL) {
      text.append("null");
    } else if (type == INTEGER) {
      const whole = native.db_column_int64(in made, at);
      if (isBoolean) text.append(whole != 0 ? "true" : "false");
      else text.append(`${whole}`);
    } else if (type == REAL) {
      const real = native.db_column_double(in made, at);
      // JSON has no infinity. This is one to a page, and an error to Z.
      if (real - real != 0) text.append(real > 0 ? "1e999" : "-1e999");
      else text.append(`${real}`);
    } else {
      const size = native.db_column_size(in made, at);
      let room = Array<u8>();
      room.appendRepeated(0, usize(size));
      native.db_column_copy(in made, at, inout room);
      if (type == BLOB) {
        text.append("{\"zappBytes\":\"");
        text.append(base64(in room));
        text.append("\"}");
        return;
      }
      match (attempt String.fromBytes(room)) {
        success(own) => text.append(quote(own));
        failure(_) => throw DatabaseError({ message: `column ${at + 1} has text that isn't UTF-8` });
      }
    }
  }

  // Fills the statement's places: each `?` in turn, or every `:name` from the
  // one value that's an object.
  private function bind(in made: native.sqlite3_stmt, in values: Array<json.JsonValue>): void throws DatabaseError {
    const places = native.db_bind_parameter_count(in made);
    if (values.length == 1) {
      match (in values[0]) {
        object(fields) => {
          if (!isBytes(in fields)) {
            let at: i32 = 1;
            while (at <= places) {
              const spelled = native.db_bind_parameter_name(in made, at);
              if (spelled == null) throw DatabaseError({ message: "a struct fills places with names, as :title, not ?" });
              const whole = String.from(spelled);
              match (fields.get(whole.copyBytes(1, whole.byteLength))) {
                some(value) => try this.put(in made, at, in value);
                none => throw DatabaseError({ message: `nothing is given for ${whole}` });
              }
              at = at + 1;
            }
            return;
          }
        }
        _ => {}
      }
    }
    if (values.length != usize(places)) throw DatabaseError({ message: `the SQL has ${places} places for values, and ${values.length} are given` });
    let at: i32 = 1;
    for (const value of values) {
      try this.put(in made, at, in value);
      at = at + 1;
    }
  }

  private function put(in made: native.sqlite3_stmt, at: i32, in value: json.JsonValue): void throws DatabaseError {
    let code: i32 = 0;
    match (value) {
      nullValue => code = native.db_bind_null(in made, at);
      boolean(yes) => code = native.db_bind_int64(in made, at, yes ? 1 : 0);
      string(text) => code = native.db_put_text(in made, at, text, i32(text.byteLength));
      number(given) => match (attempt given.toI64()) {
        success(whole) => code = native.db_bind_int64(in made, at, whole);
        failure(_) => match (attempt given.toF64()) {
          success(real) => code = native.db_bind_double(in made, at, real);
          failure(_) => throw DatabaseError({ message: `value ${at} is too large a number` });
        }
      }
      array(_) => throw DatabaseError({ message: NOT_A_VALUE });
      object(fields) => match (fields.get("zappBytes")) {
        some(held) => match (in held) {
          string(text) => {
            const bytes = fromBase64(in text);
            code = native.db_put_bytes(in made, at, bytes);
          }
          _ => throw DatabaseError({ message: NOT_A_VALUE });
        }
        none => throw DatabaseError({ message: NOT_A_VALUE });
      }
    }
    if (code != 0) throw this.problem(code);
  }

  private function problem(code: i32): DatabaseError {
    const said = native.db_errmsg(this.handle);
    return DatabaseError({ message: said == null ? "" : String.from(said), code: code });
  }
}

const NOT_A_VALUE: String = "a value is text, a number, a boolean, bytes or nothing";
const NOT_A_ROW: String = "a page may only read and change rows: the tables are made by the app's steps";

// Why `asker` may not do that, "" when it may.
function refused(asker: Asker, action: i32, in name: String): String {
  if (action == ATTACHES || action == DETACHES) return "another file can't be attached: open it as a database of its own";
  if (asker == Asker.app || action == READS || action == SELECTS || action == CALLS || action == RECURSES) return "";
  if (action == TRANSACTION || action == SAVEPOINT) return "a page can't begin or end a transaction, which the app's own changes would be in too: use batch";
  if (action == PRAGMA && tellsOfTables(in name)) return "";
  if (!isWrite(action) || name.startsWith("sqlite_")) return copy NOT_A_ROW;
  return asker == Asker.writer ? "" : "only reading is allowed here: a page changes rows with run or batch, and databaseRun in its bridge";
}

function isWrite(action: i32): boolean {
  return action == INSERTS || action == UPDATES || action == DELETES;
}

function tellsOfTables(in pragma: String): boolean {
  const all = Array<String>("table_list", "table_info", "table_xinfo", "index_list", "index_info", "index_xinfo", "foreign_key_list");
  return isIn(in pragma, in all);
}

// Whether an object is a Bytes, not a struct whose fields fill places.
function isBytes(in fields: Map<String, json.JsonValue>): boolean {
  return match (fields.get("zappBytes")) {
    some(_) => fields.length == 1;
    none => false;
  };
}

function isIn(in name: String, in list: Array<String>): boolean {
  for (const one of list) {
    if (one == name) return true;
  }
  return false;
}
