// The SQL a page runs in a database of the app's: the Z half of
// @zapp/client/database. What a page may run is checked in sql.zs, by what the
// statement does.

import { TaskScope } from "std/async";
import json from "std/json";
import { thread } from "std/thread";
import { NotReady, Owner } from "signals";
import { BridgeCommand, Caller, Nothing, PageDocument, Reply, Wire, bridgeFailure, respond } from "./bridge.zs";
import { Database } from "./database.zs";
import { Answer, Asker, DatabaseError, Rows } from "./sql.zs";

struct PageStatement {
  sql: String;
  values: String;   // JSON, as [1,"Milk"]
}

// What a page asks: "query" gives objects, "rows" arrays, and "run" what it
// changed. "batch" runs them all or none. "live" gives rows and keeps its `id`:
// "next" waits for the rows to be others, and "stop" ends it.
struct PageStep {
  step: String;
  id: i32 = 0;
  statements: Array<PageStatement> = Array<PageStatement>();
}

// A query whose rows a page has, and gets again when they change.
@thread(main)
class PageLive {
  document: PageDocument;
  id: i32;
  owner: Option<Owner>;      // of the effect that runs it
  told: String;              // the answer the page has
  next: String;              // one it hasn't, "" for none
  waiting: Option<Reply>;    // the page waits for that

  function found(inout this, answer: String): void {
    this.next = answer == this.told ? "" : answer;
    this.give();
  }

  function wait(inout this, reply: Reply): void {
    this.waiting = Option.some(reply);
    this.give();
  }

  private function give(inout this): void {
    if (this.next == "") return;
    const waiting = copy this.waiting;
    match (waiting) {
      some(reply) => {
        this.waiting = Option.none;
        this.told = copy this.next;
        this.next = "";
        reply.send(copy this.told);
      }
      none => {}
    }
  }

  function stop(): void {
    const owner = copy this.owner;
    match (owner) {
      some(held) => held.dispose();
      none => {}
    }
  }
}

// What the pages with one grant run.
@thread(main)
class PageStatements {
  db: Database;
  asker: Asker;
  lives: Array<PageLive>;

  function take(inout this, in step: PageStep, reply: Reply): void {
    if (step.step == "live") this.live(in step, reply);
    else if (step.step == "next") this.next(step.id, reply);
    else if (step.step == "stop") {
      this.stop(reply.document(), Option.some(step.id));
      reply.send(respond<Nothing, Nothing>(Result.success(Nothing({}))));
    } else reply.send(answered(attempt this.runs(in step)));
  }

  private function runs(in step: PageStep): String throws DatabaseError {
    if (step.step == "batch") {
      let text = "";
      try this.db.transaction(() => {
        for (const statement of step.statements) {
          const { rows, changes, id } = try this.execute(in statement, Rows.arrays);
          const one = `{"rows":${rows},"changes":${changes},"id":${id}}`;
          text = text == "" ? one : `${text},${one}`;
        }
      });
      return `[${text}]`;
    }
    if (step.statements.length != 1) throw DatabaseError({ message: `${step.step} takes one statement` });
    const answer = try this.execute(in step.statements[0], step.step == "query" ? Rows.objects : Rows.arrays);
    if (step.step == "run") return `{"changes":${answer.changes},"id":${answer.id}}`;
    return copy answer.rows;
  }

  internal function execute(in statement: PageStatement, rows: Rows): Answer throws DatabaseError {
    return try execute(this.db, in statement, rows, this.asker);
  }

  private function live(inout this, in step: PageStep, reply: Reply): void {
    if (step.statements.length != 1) {
      reply.send(bridgeFailure("bad-input", "live takes one statement"));
      return;
    }
    const document = reply.document();
    if (!this.has(document)) this.follow(document);
    const live = new PageLive({
      document: document,
      id: step.id,
      owner: Option.none,
      told: "",
      next: "",
      waiting: Option.some(reply),
    });
    this.lives.push(live);
    const statement = copy step.statements[0];
    const db = this.db;
    const rt = db.rt;
    const run: @thread(main) () => void throws NotReady = move (): void throws NotReady => {
      let shown = live;
      // Only ever reading: one that changed what it reads would never end.
      const ran = attempt execute(db, in statement, Rows.objects, Asker.reader);
      shown.found(match (ran) {
        success(answer) => `{"ok":{"value":${answer.rows}}}`;
        failure(problem) => respond<Nothing, DatabaseError>(Result.failure(copy problem));
      });
    };
    let own = live;
    own.owner = Option.some(rt.root(move (): void => rt.effect(run)));
  }

  private function next(id: i32, reply: Reply): void {
    for (const live of this.lives) {
      if (live.id == id && live.document == reply.document()) {
        let own = live;
        own.wait(reply);
        return;
      }
    }
    reply.send(bridgeFailure("unknown", "that query has stopped"));
  }

  private function has(document: PageDocument): boolean {
    for (const live of this.lives) {
      if (live.document == document) return true;
    }
    return false;
  }

  // Ends a page's live queries with it.
  private function follow(document: PageDocument): void {
    const own = weak this;
    const leave: @thread(main) () => void = move (): void => {
      match (attempt own.upgrade()) {
        success(statements) => {
          let live = statements;
          live.stop(document, Option.none);
        }
        failure(_) => {}
      }
    };
    let page = document;
    page.whenGone(leave);
  }

  // The one with `id`, or all of a page's.
  internal function stop(inout this, document: PageDocument, id: Option<i32>): void {
    let left = Array<PageLive>();
    for (const live of this.lives) {
      const isIt = match (id) { some(one) => live.id == one; none => true; };
      if (live.document == document && isIt) live.stop();
      else left.push(live);
    }
    this.lives = left;
  }
}

@thread(main)
function execute(db: Database, in statement: PageStatement, rows: Rows, asker: Asker): Answer throws DatabaseError {
  match (attempt json.parse(in statement.values)) {
    success(values) => match (in values) {
      array(all) => return try db.execute(in statement.sql, in all, rows, asker);
      _ => throw DatabaseError({ message: "values is an array" });
    }
    failure(problem) => throw DatabaseError({ message: copy problem.message });
  }
}

function answered(ran: Result<String, DatabaseError>): String {
  return match (ran) {
    success(text) => `{"ok":{"value":${text}}}`;
    failure(problem) => respond<Nothing, DatabaseError>(Result.failure(problem));
  };
}

// The grants: "query" reads, and "run" reads and changes rows.
@thread(main)
internal function databaseCommand(kind: String, db: Database, asker: Asker): BridgeCommand {
  const statements = new PageStatements({ db: db, asker: asker, lives: Array<PageLive>() });
  return new BridgeCommand({
    name: `zapp.database.${kind}.${db.name}`,
    call: move (in caller: Caller, in text: String, tasks: TaskScope, reply: Reply) => {
      match (attempt json.decode<Wire<PageStep>>(in text)) {
        success(input) => {
          let live = statements;
          live.take(in input.value, reply);
        }
        failure(problem) => reply.send(bridgeFailure("bad-input", copy problem.message));
      }
      return Option.none;
    },
  });
}
