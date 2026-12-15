import { TaskControl, TaskScope } from "std/async";
import { expect } from "std/test";
import { thread } from "std/thread";
import { delay } from "std/time";
import { Owner, Runtime, RuntimeOptions, Signal } from "signals";
import { Bridge, BridgeChannel, BridgeCommand, BridgeSession, BridgeSignal, Caller, Channel, Nothing, Reply } from "../src/bridge.zs";

export struct Note {
  title: String;
  pinned: boolean = false;
}

export struct SaveError {
  reason: String;
}

export struct Cursor {
  line: i32;
  column: i32;
}

// Closures own their captures, so tests record through a shared class.
class Heard {
  lines: Array<String>;

  function add(inout this, line: String): void {
    this.lines.push(line);
  }
}

function save(in note: Note): i32 throws SaveError on thread.main {
  if (note.title == "") throw SaveError({ reason: "empty title" });
  return 7;
}

// Stands in for AppKit: callable only on the main thread.
function mainOnly(): String on thread.main {
  return "main";
}

function stamp(in note: Note): String throws SaveError on thread.main {
  return `${mainOnly()} ${note.title}`;
}

// Runs the session's effects under a root, as a window does.
function windowOf(in caller: Caller, in input: Nothing): i32 throws Nothing on thread.main {
  return i32(caller.window);
}

function watch(rt: Runtime, session: BridgeSession): Owner on thread.main {
  const effects = session.effects();
  return rt.root(move (): void => {
    let index: usize = 0;
    while (index < effects.length) {
      rt.effect(effects[index]);
      index = index + 1;
    }
  });
}

test "the snapshot carries the shape and every value" on thread.main {
  const rt = new Runtime(RuntimeOptions());
  const title = rt.signal("Draft");
  const count = rt.signal(2);
  const doubled = rt.memo(move (): i32 => count.get() * 2);
  const presence = new Channel<Cursor>();
  const session = BridgeSession.create(Bridge({
    name: "editor",
    signals: Array<BridgeSignal>(BridgeSignal.write("title", title), BridgeSignal.read("count", count), BridgeSignal.memo("doubled", doubled)),
    commands: Array<BridgeCommand>(BridgeCommand.sync("save", save)),
    channels: Array<BridgeChannel>(BridgeChannel.both("presence", presence)),
  }));
  const script = session.snapshot();
  expect(script).toEqual(`globalThis.__zapp={bridge:{"name":"editor","signals":{"title":{"writable":true,"wire":{"value":"Draft"}},"count":{"writable":false,"wire":{"value":2}},"doubled":{"writable":false,"wire":{"value":4}}},"commands":["save"],"channels":{"presence":{"listen":true,"post":true}}},b(batch){}};`);
}

test "a set is acked with the flushed value, and other pages get the patch" on thread.main {
  const rt = new Runtime(RuntimeOptions());
  const note = rt.signal(Note({ title: "a" }));
  const editor = BridgeSession.create(Bridge({ signals: Array<BridgeSignal>(BridgeSignal.write("note", note)) }));
  const preview = BridgeSession.create(Bridge({ signals: Array<BridgeSignal>(BridgeSignal.read("note", note)) }));
  const first = watch(rt, editor);
  const second = watch(rt, preview);
  expect(editor.batch()).toEqual("");          // nothing before hello
  editor.receive("{\"kind\":\"hello\"}");
  preview.receive("{\"kind\":\"hello\"}");
  rt.flush();
  const startEditor = editor.batch();
  const startPreview = preview.batch();
  expect(startPreview).toEqual(`__zapp.b({"patches":[{"name":"note","wire":{"value":{"title":"a","pinned":false}}}],"results":[],"messages":[],"errors":[]})`);
  editor.receive("{\"kind\":\"set\",\"name\":\"note\",\"seq\":4}\n{\"value\":{\"title\":\"b\",\"pinned\":true}}");
  rt.flush();
  expect(editor.batch()).toEqual(`__zapp.b({"patches":[{"name":"note","ack":4,"wire":{"value":{"title":"b","pinned":true}}}],"results":[],"messages":[],"errors":[]})`);
  expect(preview.batch()).toEqual(`__zapp.b({"patches":[{"name":"note","wire":{"value":{"title":"b","pinned":true}}}],"results":[],"messages":[],"errors":[]})`);
  expect(editor.batch()).toEqual("");
}

test "a rejected set is acked with the current value and an error" on thread.main {
  const rt = new Runtime(RuntimeOptions());
  const count = rt.signal(2);
  const session = BridgeSession.create(Bridge({ signals: Array<BridgeSignal>(BridgeSignal.read("count", count), BridgeSignal.write("other", count)) }));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"set\",\"name\":\"count\",\"seq\":1}\n{\"value\":9}");
  session.receive("{\"kind\":\"set\",\"name\":\"other\",\"seq\":2}\n{\"value\":\"nope\"}");
  rt.flush();
  expect(count.get()).toEqual(2);
  expect(session.batch()).toEqual(`__zapp.b({"patches":[{"name":"count","ack":1,"wire":{"value":2}},{"name":"other","ack":2,"wire":{"value":2}}],"results":[],"messages":[],"errors":["signal count is read-only","signal other: expected signed JSON integer"]})`);
}

test "a call answers ok, a typed error, bad input, or unknown" on thread.main {
  const rt = new Runtime(RuntimeOptions());
  const session = BridgeSession.create(Bridge({ commands: Array<BridgeCommand>(BridgeCommand.sync("save", save)) }));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"save\",\"id\":1}\n{\"value\":{\"title\":\"t\"}}");
  session.receive("{\"kind\":\"call\",\"name\":\"save\",\"id\":2}\n{\"value\":{\"title\":\"\"}}");
  session.receive("{\"kind\":\"call\",\"name\":\"save\",\"id\":3}\n{\"value\":3}");
  session.receive("{\"kind\":\"call\",\"name\":\"load\",\"id\":4}\n{\"value\":null}");
  expect(session.batch()).toEqual(`__zapp.b({"patches":[],"results":[{"id":1,"result":{"ok":{"value":7}}},{"id":2,"result":{"error":{"value":{"reason":"empty title"}}}},{"id":3,"result":{"bridge":{"code":"bad-input","message":"expected JSON object"}}},{"id":4,"result":{"bridge":{"code":"unknown","message":"no command load"}}}],"messages":[],"errors":[]})`);
}

test "a page's post reaches Z and other pages, not itself" on thread.main {
  const rt = new Runtime(RuntimeOptions());
  const presence = new Channel<Cursor>();
  const heard = new Heard({ lines: Array<String>() });
  const listening = presence.listen(move (in cursor: Cursor): void => heard.add(`z ${cursor.line}:${cursor.column}`));
  const editor = BridgeSession.create(Bridge({ channels: Array<BridgeChannel>(BridgeChannel.both("presence", presence)) }));
  const preview = BridgeSession.create(Bridge({ channels: Array<BridgeChannel>(BridgeChannel.listen("presence", presence)) }));
  editor.receive("{\"kind\":\"hello\"}");
  preview.receive("{\"kind\":\"hello\"}");
  editor.receive("{\"kind\":\"post\",\"name\":\"presence\"}\n{\"line\":3,\"column\":7}");
  preview.receive("{\"kind\":\"post\",\"name\":\"presence\"}\n{\"line\":1,\"column\":1}");
  expect(heard.lines.length).toEqual(1);
  expect(heard.lines[0]).toEqual("z 3:7");
  expect(editor.batch()).toEqual("");
  expect(preview.batch()).toEqual(`__zapp.b({"patches":[],"results":[],"messages":[{"name":"presence","message":{"line":3,"column":7}}],"errors":["no channel presence to post to"]})`);
  presence.post(Cursor({ line: 5, column: 0 }));
  expect(editor.batch()).toEqual(`__zapp.b({"patches":[],"results":[],"messages":[{"name":"presence","message":{"line":5,"column":0}}],"errors":[]})`);
  editor.dispose();
  presence.post(Cursor({ line: 6, column: 0 }));
  expect(editor.batch()).toEqual("");
  expect(heard.lines.length).toEqual(3);
}

test "untyped signals hold JSON text and refuse anything else" on thread.main {
  const rt = new Runtime(RuntimeOptions());
  const layout = rt.signal("null");
  const session = BridgeSession.create(Bridge({ signals: Array<BridgeSignal>(BridgeSignal.untyped("layout", layout)) }));
  session.receive("{\"kind\":\"set\",\"name\":\"layout\",\"seq\":1}\n{\"value\":{\"panes\":[0.3,0.7]}}");
  rt.flush();
  expect(layout.get()).toEqual("{\"panes\":[0.3,0.7]}");
  session.receive("{\"kind\":\"set\",\"name\":\"layout\",\"seq\":2}\n{\"value\":{\"panes\":[0.3,}");
  rt.flush();
  expect(layout.get()).toEqual("{\"panes\":[0.3,0.7]}");
}

test "hello resends every value; junk and oversize messages are reported" on thread.main {
  const rt = new Runtime(RuntimeOptions());
  const title = rt.signal("a");
  const session = BridgeSession.create(Bridge({ signals: Array<BridgeSignal>(BridgeSignal.read("title", title), BridgeSignal.read("title", title)) }));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("not json");
  let big = "x";
  while (big.byteLength <= 8388608) {
    big = `${big}${big}`;
  }
  session.receive(big);
  expect(session.batch()).toEqual(`__zapp.b({"patches":[{"name":"title","wire":{"value":"a"}},{"name":"title","wire":{"value":"a"}}],"results":[],"messages":[],"errors":["signal title is listed twice","bad message header: expected JSON object","message of 16777216 bytes dropped: the limit is 8388608"]})`);
}

test "command handlers and channel listeners may call main-thread code" on thread.main {
  const presence = new Channel<Cursor>();
  const heard = new Heard({ lines: Array<String>() });
  const listening = presence.listen(move (in cursor: Cursor): void => heard.add(`${mainOnly()} ${cursor.line}`));
  const session = BridgeSession.create(Bridge({
    commands: Array<BridgeCommand>(BridgeCommand.sync("stamp", stamp)),
    channels: Array<BridgeChannel>(BridgeChannel.post("presence", presence)),
  }));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"stamp\",\"id\":1}\n{\"value\":{\"title\":\"t\"}}");
  session.receive("{\"kind\":\"post\",\"name\":\"presence\"}\n{\"line\":2,\"column\":0}");
  expect(heard.lines[0]).toEqual("main 2");
  expect(session.batch()).toEqual(`__zapp.b({"patches":[],"results":[{"id":1,"result":{"ok":{"value":"main t"}}}],"messages":[],"errors":[]})`);
}

test "a withCaller command gets the window its session is bound to" on thread.main {
  let session = BridgeSession.create(Bridge({
    commands: Array<BridgeCommand>(BridgeCommand.withCaller("window", windowOf)),
  }));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"window\",\"id\":1}\n{\"value\":{}}");
  session.bind(Caller({ window: 42 }), move (): void => {});
  session.receive("{\"kind\":\"call\",\"name\":\"window\",\"id\":2}\n{\"value\":{}}");
  expect(session.batch()).toEqual(`__zapp.b({"patches":[],"results":[{"id":1,"result":{"ok":{"value":0}}},{"id":2,"result":{"ok":{"value":42}}}],"messages":[],"errors":[]})`);
}

test "one post can carry several messages joined by 0x1E" on thread.main {
  // The string below holds a raw 0x1E byte between the two calls; Z has no escape for it.
  const rt = new Runtime(RuntimeOptions());
  const session = BridgeSession.create(Bridge({ commands: Array<BridgeCommand>(BridgeCommand.sync("save", save)) }));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"save\",\"id\":1}\n{\"value\":{\"title\":\"t\"}}{\"kind\":\"call\",\"name\":\"save\",\"id\":2}\n{\"value\":{\"title\":\"\"}}");
  expect(session.batch()).toEqual(`__zapp.b({"patches":[],"results":[{"id":1,"result":{"ok":{"value":7}}},{"id":2,"result":{"error":{"value":{"reason":"empty title"}}}}],"messages":[],"errors":[]})`);
}

// Task commands: one that answers without waiting, and a reply sent later.
async function measure(in note: Note): i32 throws SaveError on thread.main {
  if (note.title == "") throw SaveError({ reason: "empty title" });
  return i32(note.title.byteLength);
}

test "a task that doesn't wait answers in its call's batch" on thread.main {
  let session = BridgeSession.create(Bridge({ commands: Array<BridgeCommand>(BridgeCommand.task("measure", measure)) }));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"measure\",\"id\":1}\n{\"value\":{\"title\":\"abc\"}}");
  session.receive("{\"kind\":\"call\",\"name\":\"measure\",\"id\":2}\n{\"value\":{\"title\":\"\"}}");
  session.receive("{\"kind\":\"call\",\"name\":\"measure\",\"id\":3}\n{\"value\":3}");
  expect(session.batch()).toEqual(`__zapp.b({"patches":[],"results":[{"id":1,"result":{"ok":{"value":3}}},{"id":2,"result":{"error":{"value":{"reason":"empty title"}}}},{"id":3,"result":{"bridge":{"code":"bad-input","message":"expected JSON object"}}}],"messages":[],"errors":[]})`);
}

// Keeps each call's Reply so the test can answer it later, as a waiting task does.
class Held on thread.main {
  replies: Array<Reply>;

  function keep(inout this, reply: Reply): void {
    this.replies.push(reply);
  }
}

test "a reply sent later settles to go out, and goes nowhere once the page closes" on thread.main {
  let heard = new Heard({ lines: Array<String>() });
  let held = new Held({ replies: Array<Reply>() });
  let session = BridgeSession.create(Bridge({ commands: Array<BridgeCommand>(new BridgeCommand({
    name: "later",
    call: move (in caller: Caller, in input: String, tasks: TaskScope, reply: Reply): Option<TaskControl> => {
      held.keep(reply);
      return Option.none;
    },
  })) }));
  session.bind(Caller({ window: 1 }), move (): void => heard.add("settle"));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"later\",\"id\":1}\n{\"value\":null}");
  expect(session.batch()).toEqual("");          // nothing until it replies
  const first = held.replies[0];
  first.send("{\"ok\":{\"value\":7}}");
  expect(heard.lines.length).toEqual(1);
  expect(session.batch()).toEqual(`__zapp.b({"patches":[],"results":[{"id":1,"result":{"ok":{"value":7}}}],"messages":[],"errors":[]})`);
  session.receive("{\"kind\":\"call\",\"name\":\"later\",\"id\":2}\n{\"value\":null}");
  session.dispose();
  const second = held.replies[1];
  second.send("{\"ok\":{\"value\":8}}");
  expect(heard.lines.length).toEqual(1);
  expect(session.batch()).toEqual("");
}

async function waitLong(): void on thread.main {
  await delay(60000);
}

// Keeps each task's control so the test can see whether the page cancelled it.
class Controls on thread.main {
  started: Array<TaskControl>;

  function keep(inout this, control: TaskControl): void {
    this.started.push(control);
  }
}

test "cancelling a call cancels its task; an unknown call is ignored" on thread.main {
  let controls = new Controls({ started: Array<TaskControl>() });
  let session = BridgeSession.create(Bridge({ commands: Array<BridgeCommand>(new BridgeCommand({
    name: "wait",
    call: move (in caller: Caller, in input: String, tasks: TaskScope, reply: Reply): Option<TaskControl> => {
      const control = tasks.schedule(thread.main, async move (): void => await waitLong());
      controls.keep(control);
      return Option.some(control);
    },
  })) }));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"wait\",\"id\":1}\n{\"value\":null}");
  session.receive("{\"kind\":\"call\",\"name\":\"wait\",\"id\":2}\n{\"value\":null}");
  session.receive("{\"kind\":\"cancel\",\"id\":2}");
  session.receive("{\"kind\":\"cancel\",\"id\":9}");
  const first = controls.started[0];
  const second = controls.started[1];
  expect(first.isCancellationRequested).toEqual(false);
  expect(second.isCancellationRequested).toEqual(true);
  expect(session.batch()).toEqual("");          // no results, no errors
}
