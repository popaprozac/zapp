import fs from "std/fs";
import json from "std/json";
import { expect } from "std/test";
import { NotReady, Runtime, RuntimeOptions } from "signals";
import { Bridge, BridgeCommand, BridgeSession, Bytes } from "../src/bridge.zs";
import { Database, DatabaseError } from "../src/database.zs";
import { databaseQuery, databaseRun } from "../src/grants.zs";
import { Asker, Rows } from "../src/sql.zs";
import { Log } from "./recording.zs";

struct Note {
  id: i64;
  title: String;
  done: boolean;
  size: Option<f64>;
}

struct NewNote {
  title: String;
  done: boolean;
}

struct Title {
  title: String;
}

struct Picture {
  data: Bytes;
}

function notes(): Array<String> {
  return Array<String>(
    "create table notes (id integer primary key, title text not null unique, done boolean not null default false, size real)",
    "create table tags (note integer not null references notes (id) on delete cascade, name text not null)"
  );
}

@thread(main)
function opened(): Database throws DatabaseError {
  const steps = notes();
  return try Database.open(new Runtime(RuntimeOptions()), ":memory:", in steps);
}

function why(in problem: DatabaseError): String {
  return problem.code == 0 ? copy problem.message : `${problem.code} ${problem.message}`;
}

// What a test's body gives, or why it failed.
@thread(main)
function told(body: @thread(main) () => String throws DatabaseError): String {
  return match (attempt body()) {
    success(text) => text;
    failure(problem) => why(in problem);
  };
}

@thread(main)
function ran(db: Database, sql: String): String {
  return match (attempt db.run(sql)) {
    success(ran) => `${ran.changes} ${ran.id}`;
    failure(problem) => why(in problem);
  };
}

@thread(main)
test "rows come back as they went in" {
  const text = told((): String throws DatabaseError => {
    const db = try opened();
    const ran = try db.run("insert into notes (title, done, size) values (?, ?, ?)", "It's \"new\"\\\n🚀", true, 2.5);
    try db.run("insert into notes (id, title) values (?, ?)", i64(9007199254740993), "");
    const all = try db.query("select * from notes order by id").all<Note>();
    const same = all[0].title == "It's \"new\"\\\n🚀";
    const size = all[0].size ?? 0;
    const none = match (all[1].size) { some(_) => false; none => true; };
    return `${ran.changes} ${ran.id} | ${all.length} ${same} ${all[0].done} ${size} | ${all[1].id} ${all[1].title == ""} ${all[1].done} ${none}`;
  });
  expect(text).toEqual("1 1 | 2 true true 2.5 | 9007199254740993 true false true");
}

@thread(main)
test "the first row, one value, and none" {
  const text = told((): String throws DatabaseError => {
    const db = try opened();
    const empty = match (try db.query("select * from notes").first<Note>()) { some(_) => "some"; none => "none"; };
    const missing = match (try db.query("select title from notes").value<Option<String>>()) { some(_) => "some"; none => "none"; };
    try db.run("insert into notes (title, done) values (:title, :done)", NewNote({ title: "Milk", done: true }));
    try db.run("insert into notes (title, done) values (:title, :done)", NewNote({ title: "Eggs", done: false }));
    const first = match (try db.query("select title from notes order by id").first<Title>()) { some(found) => copy found.title; none => "none"; };
    const count = try db.query("select count(*) from notes where title <> ?", "Eggs").value<i32>();
    return `${empty} ${missing} ${first} ${count}`;
  });
  expect(text).toEqual("none none Milk 1");
}

@thread(main)
test "bytes, and a text with a zero in it" {
  const text = told((): String throws DatabaseError => {
    const db = try opened();
    const zero = Array<u8>(97, 0, 98);
    const odd = match (attempt String.fromBytes(zero)) { success(text) => text; failure(_) => ""; };
    try db.run("create table pictures (data blob not null)");
    const bytes = Array<u8>(0, 255, 7, 0);
    const none = Array<u8>();
    try db.run("insert into pictures values (?)", Bytes.from(in bytes));
    try db.run("insert into pictures values (?)", Bytes.from(in none));
    const all = try db.query("select data from pictures order by rowid").all<Picture>();
    const back = all[0].data.toArray();
    const kinds = try db.query("select group_concat(typeof(data) || length(data)) from pictures").value<String>();
    try db.run("insert into notes (title) values (?)", copy odd);
    const title = try db.query("select title from notes").value<String>();
    return `${back.length} ${back[1]} ${back[2]} ${kinds} ${title.byteLength} ${title == odd}`;
  });
  expect(text).toEqual("4 255 7 blob4,blob0 3 true");
}

@thread(main)
test "what can't be run says why" {
  const db = match (attempt opened()) { success(made) => made; failure(_) => { expect("it opens").toEqual(""); return; } };
  const given = told(move (): String throws DatabaseError => { try db.run("insert into notes (title) values (?)", "a", "b"); return ""; });
  expect(given).toEqual("the SQL has 1 places for values, and 2 are given");
  const named = told(move (): String throws DatabaseError => { try db.run("insert into notes (title, size) values (:title, :size)", Title({ title: "a" })); return ""; });
  expect(named).toEqual("nothing is given for :size");
  const plain = told(move (): String throws DatabaseError => { try db.run("insert into notes (title) values (?)", Title({ title: "a" })); return ""; });
  expect(plain).toEqual("a struct fills places with names, as :title, not ?");
  const zero: f64 = 0;
  const number = told(move (): String throws DatabaseError => { try db.run("insert into notes (title, size) values ('a', ?)", 1 / zero); return ""; });
  expect(number).toEqual("JSON cannot encode a non-finite f64");
  const fit = told(move (): String throws DatabaseError => { const all = try db.query("select 1 as title").all<Title>(); return ""; });
  expect(fit).toEqual("the rows don't fit: expected JSON string");
  expect(ran(db, "")).toEqual("there's no SQL in it");
  expect(ran(db, "delete from notes; drop table tags")).toEqual("it's more than one statement: run them one at a time");
  expect(ran(db, "delete from notes; -- all of them")).toEqual("0 0");
  expect(ran(db, "delete from note")).toEqual("1 no such table: note");
  expect(ran(db, "attach 'other.db' as other")).toEqual("another file can't be attached: open it as a database of its own");
  expect(ran(db, "insert into notes (title) values ('a')")).toEqual("1 1");
  expect(ran(db, "insert into notes (title) values ('a')")).toEqual("2067 UNIQUE constraint failed: notes.title");
}

// A live query that counts how often it runs.
@thread(main)
function lives(rt: Runtime, db: Database, log: Log, name: String, sql: String): void {
  const query = db.live(move (): i32 throws DatabaseError => {
    log.add(copy name);
    return try db.query(copy sql).value<i32>();
  });
  rt.effect(move (): void throws NotReady => {
    const count = try query.get();
  });
}

@thread(main)
function heard(rt: Runtime, log: Log): String {
  rt.flush();
  let own = log;
  let text = "";
  for (const line of own.lines) { text = `${text}${line} `; }
  own.lines = Array<String>();
  return text;
}

@thread(main)
test "a live query runs again when a table it read changes" {
  const db = match (attempt opened()) { success(made) => made; failure(_) => { expect("it opens").toEqual(""); return; } };
  const rt = db.rt;
  const log = new Log({ lines: Array<String>() });
  lives(rt, db, log, "notes", "select count(*) from notes");
  lives(rt, db, log, "tags", "select count(*) from tags");
  lives(rt, db, log, "later", "select count(*) from later");
  expect(heard(rt, log)).toEqual("notes tags later ");
  expect(ran(db, "insert into notes (title) values ('a')")).toEqual("1 1");
  expect(heard(rt, log)).toEqual("notes ");
  expect(ran(db, "insert into tags values (1, 'x')")).toEqual("1 1");
  expect(heard(rt, log)).toEqual("tags ");
  // Nothing changed, so nothing runs.
  expect(ran(db, "update notes set done = true where id = 9")).toEqual("0 0");
  expect(heard(rt, log)).toEqual("");
  // What a foreign key deletes with it counts.
  expect(ran(db, "delete from notes")).toEqual("1 1");
  expect(heard(rt, log)).toEqual("notes tags ");
  // A table that wasn't there when it ran.
  expect(ran(db, "create table later (x)")).toEqual("0 0");
  expect(heard(rt, log)).toEqual("later notes tags ");
  // Rows a failed statement kept.
  expect(ran(db, "insert or fail into notes (title) values ('b'), ('b')")).toEqual("2067 UNIQUE constraint failed: notes.title");
  expect(heard(rt, log)).toEqual("notes ");
}

@thread(main)
test "a transaction is heard once, and one that fails not at all" {
  const db = match (attempt opened()) { success(made) => made; failure(_) => { expect("it opens").toEqual(""); return; } };
  const rt = db.rt;
  const log = new Log({ lines: Array<String>() });
  lives(rt, db, log, "notes", "select count(*) from notes");
  expect(heard(rt, log)).toEqual("notes ");
  const kept = told(move (): String throws DatabaseError => {
    let last: i64 = 0;
    try db.transaction(() => {
      try db.run("insert into notes (title) values (?)", "a");
      const { id } = try db.run("insert into notes (title) values (?)", "b");
      last = id;
    });
    return `kept ${last}`;
  });
  expect(kept).toEqual("kept 2");
  expect(heard(rt, log)).toEqual("notes ");
  const undone = told(move (): String throws DatabaseError => {
    try db.transaction(move () => {
      try db.run("delete from notes");
      try db.run("insert into notes (title) values (?)", Option<String>.none);
    });
    return "kept";
  });
  expect(undone).toEqual("1299 NOT NULL constraint failed: notes.title");
  expect(heard(rt, log)).toEqual("");
  const count = told(move (): String throws DatabaseError => `${try db.query("select count(*) from notes").value<i32>()}`);
  expect(count).toEqual("2");
  const inner = told(move (): String throws DatabaseError => {
    try db.transaction(move () => { try db.transaction(move () => {}); });
    return "kept";
  });
  expect(inner).toEqual("1 cannot start a transaction within a transaction");
  expect(ran(db, "insert into notes (title) values ('c')")).toEqual("1 3");
  expect(heard(rt, log)).toEqual("notes ");
}

@thread(main)
function titles(in path: String, in steps: Array<String>): String {
  const rt = new Runtime(RuntimeOptions());
  const at = copy path;
  const all = copy steps;
  return told(move (): String throws DatabaseError => {
    const db = try Database.open(rt, copy at, in all);
    return try db.query("select (select group_concat(title) from notes) || ' ' || (select count(*) from sqlite_master)").value<String>();
  });
}

@thread(main)
test "steps run once each, all of one or none" {
  const folder = "/tmp/zapp-database-test";
  if (fs.exists(folder)) try fs.deleteTree(folder);
  try fs.createDirectories(folder);
  const path = `${folder}/notes.db`;
  let steps = Array<String>("create table notes (title text); insert into notes values ('one')");
  expect(titles(in path, in steps)).toEqual("one 1");
  expect(titles(in path, in steps)).toEqual("one 1");
  steps.push("insert into notes values ('two')");
  expect(titles(in path, in steps)).toEqual("one,two 1");
  steps.push("create table half (x); insert into missing values (1)");
  expect(titles(in path, in steps)).toEqual("1 step 3 of notes.db: no such table: missing");
  const fewer = Array<String>("create table notes (title text); insert into notes values ('one')");
  expect(titles(in path, in fewer)).toEqual("notes.db is from a newer version of the app: it has had 2 steps, and this one knows 1");
  const two = Array<String>(copy steps[0], copy steps[1]);
  expect(titles(in path, in two)).toEqual("one,two 1");
  expect(titles("/tmp/zapp-database-test/no/where.db", in two)).toEqual("14 /tmp/zapp-database-test/no/where.db: unable to open database file");
}

@thread(main)
function asked(db: Database, asker: Asker, sql: String): String {
  const none = Array<json.JsonValue>();
  return match (attempt db.execute(in sql, in none, Rows.arrays, asker)) {
    success(answer) => copy answer.rows;
    failure(problem) => why(in problem);
  };
}

@thread(main)
test "what a page may run goes by what it does" {
  const db = match (attempt opened()) { success(made) => made; failure(_) => { expect("it opens").toEqual(""); return; } };
  const rows = "a page may only read and change rows: the tables are made by the app's steps";
  const reads = "only reading is allowed here: a page changes rows with run or batch, and databaseRun in its bridge";
  const begins = "a page can't begin or end a transaction, which the app's own changes would be in too: use batch";
  expect(asked(db, Asker.writer, "insert into notes (title) values ('a') returning id, title, done, size")).toEqual("[[1,\"a\",false,null]]");
  expect(asked(db, Asker.reader, "with all_of as (select * from notes) select count(*), max(title) from all_of")).toEqual("[[1,\"a\"]]");
  expect(asked(db, Asker.reader, "select name from pragma_table_info('tags')")).toEqual("[[\"note\"],[\"name\"]]");
  expect(asked(db, Asker.reader, "with x as (select 1) insert into notes (title) select * from x")).toEqual(reads);
  expect(asked(db, Asker.reader, "delete from notes")).toEqual(reads);
  const both = Array<Asker>(Asker.reader, Asker.writer);
  for (const asker of both) {
    expect(asked(db, asker, "create table more (x)")).toEqual(rows);
    expect(asked(db, asker, "create temp table more (x)")).toEqual(rows);
    expect(asked(db, asker, "drop table tags")).toEqual(rows);
    expect(asked(db, asker, "pragma foreign_keys = off")).toEqual(rows);
    expect(asked(db, asker, "pragma writable_schema = on")).toEqual(rows);
    // SQLite sets this one as it compiles it, also where it's the second statement.
    expect(asked(db, asker, "select 1; pragma foreign_keys = off")).toEqual("it's more than one statement: run them one at a time");
    expect(asked(db, Asker.app, "pragma foreign_keys")).toEqual("[[1]]");
    expect(asked(db, asker, "vacuum into '/tmp/zapp-database-test.db'")).toEqual(rows);
    expect(asked(db, asker, "vacuum")).toEqual(rows);
    expect(asked(db, asker, "begin")).toEqual(begins);
    expect(asked(db, asker, "savepoint a")).toEqual(begins);
    expect(asked(db, asker, "attach '/tmp/zapp-database-test.db' as more")).toEqual("another file can't be attached: open it as a database of its own");
  }
  expect(fs.exists("/tmp/zapp-database-test.db")).toEqual(false);
  expect(asked(db, Asker.reader, "select (select count(*) from notes), (select count(*) from tags)")).toEqual("[[1,0]]");
}

// A page's end: says `body` as its call `id`, and answers what comes back.
@thread(main)
function says(session: BridgeSession, kind: String, id: i32, step: String): String {
  let own = session;
  own.receive(`{"kind":"call","name":"zapp.database.${kind}.:memory:","id":${id}}\n{"value":${step}}`);
  return hears(own);
}

@thread(main)
function hears(session: BridgeSession): String {
  let own = session;
  const script = own.batch();
  if (script == "") return "";
  const parts = script.split("\"results\":[");
  const rest = copy parts[1];
  const ends = rest.split("],\"messages\"");
  return copy ends[0];
}

function one(step: String, sql: String, values: String): String {
  return `{"step":"${step}","id":7,"statements":[{"sql":"${sql}","values":"${values}"}]}`;
}

@thread(main)
test "a page reads and changes rows" {
  const db = match (attempt opened()) { success(made) => made; failure(_) => { expect("it opens").toEqual(""); return; } };
  let page = BridgeSession.create(Bridge({ name: "app", commands: Array<BridgeCommand>(databaseRun(db)) }));
  page.receive("{\"kind\":\"hello\"}");
  expect(says(page, "run", 1, one("run", "insert into notes (title) values (?), (?)", "[\\\"a\\\",\\\"b\\\"]"))).toEqual("{\"id\":1,\"result\":{\"ok\":{\"value\":{\"changes\":2,\"id\":2}}}}");
  expect(says(page, "run", 2, one("query", "select id, done from notes where title = ?", "[\\\"b\\\"]"))).toEqual("{\"id\":2,\"result\":{\"ok\":{\"value\":[{\"id\":2,\"done\":false}]}}}");
  expect(says(page, "run", 3, one("rows", "select id, title from notes", "[]"))).toEqual("{\"id\":3,\"result\":{\"ok\":{\"value\":[[1,\"a\"],[2,\"b\"]]}}}");
  // All of a batch or none.
  const batch = "{\"step\":\"batch\",\"statements\":[{\"sql\":\"delete from notes\",\"values\":\"[]\"},{\"sql\":\"select count(*) from notes\",\"values\":\"[]\"}";
  expect(says(page, "run", 4, `${batch},{"sql":"drop table notes","values":"[]"}]}`)).toEqual("{\"id\":4,\"result\":{\"error\":{\"value\":{\"message\":\"a page may only read and change rows: the tables are made by the app's steps\",\"code\":0}}}}");
  expect(ran(db, "update notes set done = true")).toEqual("2 2");
  expect(says(page, "run", 5, `${batch}]}`)).toEqual("{\"id\":5,\"result\":{\"ok\":{\"value\":[{\"rows\":[],\"changes\":2,\"id\":2},{\"rows\":[[0]],\"changes\":0,\"id\":0}]}}}");
}

@thread(main)
test "a page's live query answers when its rows are others" {
  const db = match (attempt opened()) { success(made) => made; failure(_) => { expect("it opens").toEqual(""); return; } };
  const rt = db.rt;
  let page = BridgeSession.create(Bridge({ name: "app", commands: Array<BridgeCommand>(databaseQuery(db)) }));
  page.receive("{\"kind\":\"hello\"}");
  rt.flush();
  expect(says(page, "query", 1, one("live", "select title from notes", "[]"))).toEqual("");
  rt.flush();
  expect(hears(page)).toEqual("{\"id\":1,\"result\":{\"ok\":{\"value\":[]}}}");
  expect(says(page, "query", 2, one("next", "", "[]"))).toEqual("");
  expect(ran(db, "insert into notes (title) values ('a')")).toEqual("1 1");
  rt.flush();
  expect(hears(page)).toEqual("{\"id\":2,\"result\":{\"ok\":{\"value\":[{\"title\":\"a\"}]}}}");
  // What changes while the page isn't waiting is there when it asks.
  expect(ran(db, "insert into notes (title) values ('b')")).toEqual("1 2");
  rt.flush();
  expect(hears(page)).toEqual("");
  expect(says(page, "query", 3, one("next", "", "[]"))).toEqual("{\"id\":3,\"result\":{\"ok\":{\"value\":[{\"title\":\"a\"},{\"title\":\"b\"}]}}}");
  // The same rows again aren't news.
  expect(says(page, "query", 4, one("next", "", "[]"))).toEqual("");
  expect(ran(db, "update notes set done = true")).toEqual("2 2");
  rt.flush();
  expect(hears(page)).toEqual("");
  expect(says(page, "query", 5, one("run", "delete from notes", "[]"))).toEqual("{\"id\":5,\"result\":{\"error\":{\"value\":{\"message\":\"only reading is allowed here: a page changes rows with run or batch, and databaseRun in its bridge\",\"code\":0}}}}");
  expect(says(page, "query", 6, one("stop", "", "[]"))).toEqual("{\"id\":6,\"result\":{\"ok\":{\"value\":{}}}}");
  expect(says(page, "query", 7, one("next", "", "[]"))).toEqual("{\"id\":7,\"result\":{\"bridge\":{\"code\":\"unknown\",\"message\":\"that query has stopped\"}}}");
  // And a page that loads again has none of the last one's.
  expect(says(page, "query", 8, one("live", "select title from notes", "[]"))).toEqual("");
  page.receive("{\"kind\":\"hello\"}");
  rt.flush();
  expect(hears(page)).toEqual("");
  expect(says(page, "query", 1, one("next", "", "[]"))).toEqual("{\"id\":1,\"result\":{\"bridge\":{\"code\":\"unknown\",\"message\":\"that query has stopped\"}}}");
}
