import { afterEach, beforeEach, expect, test } from "bun:test";
import { database, DatabaseError } from "../src/database.ts";
import { BridgeError, disconnectForTesting } from "../src/index.ts";

const scope = globalThis as Record<string, unknown>;
type Call = { kind: string; name: string; id: number; step: string; live: number; sql: string[]; values: string[] };
let calls: Call[];

// A page whose bridge grants `commands`, and what it asks the app.
function page(...commands: string[]) {
  scope.__zapp = { bridge: { name: "app", signals: {}, commands, channels: {} }, b() {} };
  scope.webkit = {
    messageHandlers: {
      zapp: {
        postMessage: (text: string) =>
          text.split("\x1e").forEach((message) => {
            const [head, body] = message.split("\n") as [string, string?];
            const { step, id: live, statements = [] } = body ? JSON.parse(body).value : {};
            if (!head.includes("hello")) calls.push({ ...JSON.parse(head), step, live, sql: statements.map((one: { sql: string }) => one.sql), values: statements.map((one: { values: string }) => one.values) });
          }),
      },
    },
  };
}

const last = (step: string) => calls.findLast((call) => call.step === step)!;
const tick = () => new Promise((resolve) => setTimeout(resolve));
async function answer(call: Call, result: object) {
  (scope.__zapp as { b(batch: object): void }).b({ bytes: true, patches: [], results: [{ id: call.id, result }], messages: [], errors: [] });
  await tick();
}

beforeEach(() => {
  calls = [];
});

afterEach(() => {
  disconnectForTesting();
  delete scope.__zapp;
  delete scope.webkit;
});

test("a statement goes with its values, and bytes as bytes", async () => {
  page("zapp.database.query.notes");
  const db = database("notes");
  const found = db.query<{ id: number; data: Uint8Array }>("select * from notes where title = ? and data = ?", ["It's", new Uint8Array([1, 2]), null, true]);
  await tick();
  expect([last("query").name, last("query").sql, last("query").values]).toEqual(["zapp.database.query.notes", ["select * from notes where title = ? and data = ?"], ['["It\'s",{"zappBytes":"AQI="},null,true]']]);
  await answer(last("query"), { ok: { value: [{ id: 1, data: { zappBytes: "AQI=" } }] } });
  expect(await found).toEqual([{ id: 1, data: new Uint8Array([1, 2]) }]);
});

test("the grant to change rows does it all", async () => {
  page("zapp.database.query.notes", "zapp.database.run.notes");
  const done = database("notes").batch([{ sql: "delete from notes" }, { sql: "insert into notes values (?)", values: [1] }]);
  await tick();
  expect([last("batch").name, last("batch").sql, last("batch").values]).toEqual(["zapp.database.run.notes", ["delete from notes", "insert into notes values (?)"], ["[]", "[1]"]]);
  await answer(last("batch"), { ok: { value: [] } });
  expect(await done).toEqual([]);
});

test("an error says what and which", async () => {
  page("zapp.database.query.notes");
  const problem = database("notes").run("delete from notes").catch((error) => error);
  await tick();
  await answer(last("run"), { error: { value: { message: "only reading is allowed here", code: 0 } } });
  expect(await problem).toBeInstanceOf(DatabaseError);
  expect(await problem).toMatchObject({ message: "only reading is allowed here", code: 0 });
  const other = await database("other").query("select 1").catch((error) => error);
  expect(other).toBeInstanceOf(BridgeError);
  expect(other.code).toBe("absent");
});

test("a live query gives rows each time they change, until no one listens", async () => {
  page("zapp.database.query.notes");
  const notes = database("notes").live<{ id: number }>("select id from notes");
  await tick();
  const first = notes.get();
  const heard: unknown[] = [];
  const leave = notes.subscribe((rows) => void rows.then((value) => heard.push(value), (error) => heard.push(error.message)));
  await answer(last("live"), { ok: { value: [] } });
  expect(await first).toEqual([]);
  await answer(last("next"), { ok: { value: [{ id: 1 }] } });
  expect(heard).toEqual([[], [{ id: 1 }]]);
  expect(await notes.get()).toEqual([{ id: 1 }]);
  // The SQL's error isn't the end of it.
  await answer(last("next"), { error: { value: { message: "no such table: notes", code: 1 } } });
  await answer(last("next"), { ok: { value: [{ id: 2 }] } });
  expect(heard.slice(2)).toEqual(["no such table: notes", [{ id: 2 }]]);
  leave();
  leave();
  await tick();
  expect([last("stop").live, calls.at(-1)!.step]).toEqual([last("live").live, "stop"]);
  // And it runs again for the next one.
  const again = notes.subscribe(() => {});
  await tick();
  expect(calls.filter((call) => call.step === "live").length).toBe(2);
  expect(last("live").live).not.toBe(calls.find((call) => call.step === "live")!.live);
  again();
});

test("a live query the bridge doesn't grant says so once", async () => {
  page("zapp.clipboard.readText");
  const problem = await database("notes").live("select 1").get().catch((error) => error);
  expect(problem.message).toContain("doesn't grant");
  await tick();
  expect(calls).toEqual([]);
});
