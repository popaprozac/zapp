import { TaskControl, TaskScope } from "std/async";
import { expect } from "std/test";
import { thread } from "std/thread";
import { delay } from "std/time";
import { NotReady, Owner, Runtime, RuntimeOptions, Signal } from "signals";
import { Bridge, BridgeChannel, BridgeCommand, BridgeSession, BridgeSignal, Bytes, Caller, Channel, Nothing, PAGE_LOG, Reply, Subscription } from "../src/bridge.zs";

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

export struct Attachment {
  name: String;
  data: Bytes;
}

// Closures own their captures, so tests record through a shared class.
class Heard {
  lines: Array<String>;

  function add(inout this, line: String): void {
    this.lines.push(line);
  }
}

@thread(main)
function save(in note: Note): i32 throws SaveError {
  if (note.title == "") throw SaveError({ reason: "empty title" });
  return 7;
}

// Stands in for AppKit: callable only on the main thread.
@thread(main)
function mainOnly(): String {
  return "main";
}

@thread(main)
function stamp(in note: Note): String throws SaveError {
  return `${mainOnly()} ${note.title}`;
}

// Runs the session's effects under a root, as a window does.
@thread(main)
function windowOf(in caller: Caller, in input: Nothing): i32 throws Nothing {
  return i32(caller.window);
}

@thread(main)
function watch(rt: Runtime, session: BridgeSession): Owner {
  const effects = session.effects();
  return rt.root(move (): void => {
    let index: usize = 0;
    while (index < effects.length) {
      rt.effect(effects[index]);
      index = index + 1;
    }
  });
}

@thread(main)
function firstBytes(in file: Attachment): Bytes throws String {
  const data = file.data.toArray();
  let first = Array<u8>();
  for (const byte of data) {
    if (first.length < 2) first.push(byte);
  }
  return Bytes.from(in first);
}

test "bytes survive the trip to text and back" {
  let all = Array<u8>();
  let next: u32 = 0;
  while (next < 259) {   // every byte, and each length of the last group
    const text = Bytes.from(in all);
    const back = text.toArray();
    expect(back.length).toEqual(all.length);
    let at: usize = 0;
    while (at < all.length) {
      if (back[at] != all[at]) expect(`byte ${at} of ${all.length}`).toEqual("the same");
      at = at + 1;
    }
    all.push(u8(next * 7 & 255));
    next = next + 1;
  }
  const man = Array<u8>(77, 97, 110, 77);
  const made = Bytes.from(in man);
  expect(made.zappBytes).toEqual("TWFuTQ==");
  const broken = Bytes({ zappBytes: "TWE!TWE=" });
  const good = broken.toArray();
  expect(good.length).toEqual(2);   // what's before the !
}

@thread(main)
test "bytes cross in a field and as a whole value, and the batch says so" {
  const session = BridgeSession.create(Bridge({ commands: Array<BridgeCommand>(BridgeCommand.sync("first", firstBytes), BridgeCommand.sync("save", save)) }));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"first\",\"id\":1}\n{\"value\":{\"name\":\"a\",\"data\":{\"zappBytes\":\"TWFu\"}}}");
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"bytes":true,"patches":[],"results":[{"id":1,"result":{"ok":{"value":{"zappBytes":"TWE="}}}}],"messages":[],"errors":[]})`);
  session.receive("{\"kind\":\"call\",\"name\":\"save\",\"id\":2}\n{\"value\":{\"title\":\"b\"}}");
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[],"results":[{"id":2,"result":{"ok":{"value":7}}}],"messages":[],"errors":[]})`);
}

@thread(main)
test "a call or a set over the limit is answered, not left waiting" {
  const rt = new Runtime(RuntimeOptions());
  const title = rt.signal("a");
  const session = BridgeSession.create(Bridge({ signals: Array<BridgeSignal>(BridgeSignal.write("title", title)), commands: Array<BridgeCommand>(BridgeCommand.sync("save", save)) }));
  session.receive("{\"kind\":\"hello\"}");
  const first = session.batch();
  let big = "aaaaaaaa";
  while (big.byteLength <= 8388608) {
    big = `${big}${big}`;
  }
  session.receive(`{"kind":"call","name":"save","id":1}\n${big}`);
  session.receive(`{"kind":"set","name":"title","seq":3}\n${big}`);
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[{"name":"title","ack":3,"wire":{"value":"a"}}],"results":[{"id":1,"result":{"bridge":{"code":"too-large","message":"the input of save is 16777253 bytes, over the bridge's limit of 8388608"}}}],"messages":[],"errors":["a set of title was dropped: 16777254 bytes, over the bridge's limit of 8388608"]})`);
}

@thread(main)
test "the snapshot carries the shape and every value" {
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
  expect(script).toEqual(`if(self===top&&location.origin==="zapp://app"){globalThis.__zapp={bridge:{"name":"editor","signals":{"title":{"writable":true,"wire":{"value":"Draft"}},"count":{"writable":false,"wire":{"value":2}},"doubled":{"writable":false,"wire":{"value":4}}},"commands":["save"],"channels":{"presence":{"listen":true,"post":true}}},b(batch){},${PAGE_LOG}`);
}

@thread(main)
test "a set is acked with the flushed value, and other pages get the patch" {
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
  expect(startPreview).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[{"name":"note","wire":{"value":{"title":"a","pinned":false}}}],"results":[],"messages":[],"errors":[]})`);
  editor.receive("{\"kind\":\"set\",\"name\":\"note\",\"seq\":4}\n{\"value\":{\"title\":\"b\",\"pinned\":true}}");
  rt.flush();
  expect(editor.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[{"name":"note","ack":4,"wire":{"value":{"title":"b","pinned":true}}}],"results":[],"messages":[],"errors":[]})`);
  expect(preview.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[{"name":"note","wire":{"value":{"title":"b","pinned":true}}}],"results":[],"messages":[],"errors":[]})`);
  expect(editor.batch()).toEqual("");
}

@thread(main)
test "a rejected set is acked with the current value and an error" {
  const rt = new Runtime(RuntimeOptions());
  const count = rt.signal(2);
  const session = BridgeSession.create(Bridge({ signals: Array<BridgeSignal>(BridgeSignal.read("count", count), BridgeSignal.write("other", count)) }));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"set\",\"name\":\"count\",\"seq\":1}\n{\"value\":9}");
  session.receive("{\"kind\":\"set\",\"name\":\"other\",\"seq\":2}\n{\"value\":\"nope\"}");
  rt.flush();
  expect(count.get()).toEqual(2);
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[{"name":"count","ack":1,"wire":{"value":2}},{"name":"other","ack":2,"wire":{"value":2}}],"results":[],"messages":[],"errors":["signal count is read-only","signal other: expected signed JSON integer"]})`);
}

@thread(main)
test "a call answers ok, a typed error, bad input, or unknown" {
  const rt = new Runtime(RuntimeOptions());
  const session = BridgeSession.create(Bridge({ commands: Array<BridgeCommand>(BridgeCommand.sync("save", save)) }));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"save\",\"id\":1}\n{\"value\":{\"title\":\"t\"}}");
  session.receive("{\"kind\":\"call\",\"name\":\"save\",\"id\":2}\n{\"value\":{\"title\":\"\"}}");
  session.receive("{\"kind\":\"call\",\"name\":\"save\",\"id\":3}\n{\"value\":3}");
  session.receive("{\"kind\":\"call\",\"name\":\"load\",\"id\":4}\n{\"value\":null}");
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[],"results":[{"id":1,"result":{"ok":{"value":7}}},{"id":2,"result":{"error":{"value":{"reason":"empty title"}}}},{"id":3,"result":{"bridge":{"code":"bad-input","message":"expected JSON object"}}},{"id":4,"result":{"bridge":{"code":"unknown","message":"no command load"}}}],"messages":[],"errors":[]})`);
}

@thread(main)
test "a page's post reaches Z and other pages, not itself" {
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
  expect(preview.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[],"results":[],"messages":[{"name":"presence","message":{"line":3,"column":7}}],"errors":["no channel presence to post to"]})`);
  presence.post(Cursor({ line: 5, column: 0 }));
  expect(editor.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[],"results":[],"messages":[{"name":"presence","message":{"line":5,"column":0}}],"errors":[]})`);
  editor.dispose();
  presence.post(Cursor({ line: 6, column: 0 }));
  expect(editor.batch()).toEqual("");
  expect(heard.lines.length).toEqual(3);
}

@thread(main)
test "Z's post outside a page's message asks to settle after the current event" {
  const presence = new Channel<Cursor>();
  const replies = new Channel<Cursor>();
  const heard = new Heard({ lines: Array<String>() });
  let session = BridgeSession.create(Bridge({ channels: Array<BridgeChannel>(BridgeChannel.post("presence", presence), BridgeChannel.listen("replies", replies)) }));
  session.bind(Caller({ window: 1 }), move (): void => heard.add("settle"), move (): void => heard.add("soon"));
  const echo = presence.listen(move (in cursor: Cursor): void => replies.post(Cursor({ line: cursor.line + 1, column: 0 })));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"post\",\"name\":\"presence\"}\n{\"line\":1,\"column\":0}");
  expect(heard.lines.length).toEqual(0);        // its own message settles after
  replies.post(Cursor({ line: 9, column: 0 }));
  expect(heard.lines.length).toEqual(1);
  expect(heard.lines[0]).toEqual("soon");
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[],"results":[],"messages":[{"name":"replies","message":{"line":2,"column":0}},{"name":"replies","message":{"line":9,"column":0}}],"errors":[]})`);
}

@thread(main)
test "untyped signals hold JSON text and refuse anything else" {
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

@thread(main)
test "hello resends every value; junk and oversize messages are reported" {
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
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[{"name":"title","wire":{"value":"a"}},{"name":"title","wire":{"value":"a"}}],"results":[],"messages":[],"errors":["signal title is listed twice","bad message header: expected JSON object","a message was dropped: 16777216 bytes, over the bridge's limit of 8388608"]})`);
}

@thread(main)
test "command handlers and channel listeners may call main-thread code" {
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
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[],"results":[{"id":1,"result":{"ok":{"value":"main t"}}}],"messages":[],"errors":[]})`);
}

@thread(main)
test "a withCaller command gets the window its session is bound to" {
  let session = BridgeSession.create(Bridge({
    commands: Array<BridgeCommand>(BridgeCommand.withCaller("window", windowOf)),
  }));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"window\",\"id\":1}\n{\"value\":{}}");
  session.bind(Caller({ window: 42 }), move (): void => {}, move (): void => {});
  session.receive("{\"kind\":\"call\",\"name\":\"window\",\"id\":2}\n{\"value\":{}}");
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[],"results":[{"id":1,"result":{"ok":{"value":0}}},{"id":2,"result":{"ok":{"value":42}}}],"messages":[],"errors":[]})`);
}

@thread(main)
test "one post can carry several messages joined by 0x1E" {
  // The string below holds a raw 0x1E byte between the two calls; Z has no escape for it.
  const rt = new Runtime(RuntimeOptions());
  const session = BridgeSession.create(Bridge({ commands: Array<BridgeCommand>(BridgeCommand.sync("save", save)) }));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"save\",\"id\":1}\n{\"value\":{\"title\":\"t\"}}{\"kind\":\"call\",\"name\":\"save\",\"id\":2}\n{\"value\":{\"title\":\"\"}}");
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[],"results":[{"id":1,"result":{"ok":{"value":7}}},{"id":2,"result":{"error":{"value":{"reason":"empty title"}}}}],"messages":[],"errors":[]})`);
}

// Task commands: one that answers without waiting, and a reply sent later.
@thread(main)
async function measure(in note: Note): i32 throws SaveError {
  if (note.title == "") throw SaveError({ reason: "empty title" });
  return i32(note.title.byteLength);
}

@thread(main)
test "a task that doesn't wait answers in its call's batch" {
  let session = BridgeSession.create(Bridge({ commands: Array<BridgeCommand>(BridgeCommand.task("measure", measure)) }));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"measure\",\"id\":1}\n{\"value\":{\"title\":\"abc\"}}");
  session.receive("{\"kind\":\"call\",\"name\":\"measure\",\"id\":2}\n{\"value\":{\"title\":\"\"}}");
  session.receive("{\"kind\":\"call\",\"name\":\"measure\",\"id\":3}\n{\"value\":3}");
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[],"results":[{"id":1,"result":{"ok":{"value":3}}},{"id":2,"result":{"error":{"value":{"reason":"empty title"}}}},{"id":3,"result":{"bridge":{"code":"bad-input","message":"expected JSON object"}}}],"messages":[],"errors":[]})`);
}

// A caller task: answers with the calling page's window.
@thread(main)
async function callerWindow(in caller: Caller, in input: Nothing): i32 throws Nothing {
  return i32(caller.window);
}

@thread(main)
test "a caller task gets the calling page's window" {
  let session = BridgeSession.create(Bridge({ commands: Array<BridgeCommand>(BridgeCommand.taskWithCaller("where", callerWindow)) }));
  session.bind(Caller({ window: 7 }), (): void => {}, (): void => {});
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"where\",\"id\":1}\n{\"value\":{}}");
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[],"results":[{"id":1,"result":{"ok":{"value":7}}}],"messages":[],"errors":[]})`);
}

// Keeps each call's Reply so the test can answer it later, as a waiting task does.
@thread(main)
class Held {
  replies: Array<Reply>;

  function keep(inout this, reply: Reply): void {
    this.replies.push(reply);
  }
}

@thread(main)
test "a reply sent later settles to go out, and goes nowhere once the page closes" {
  let heard = new Heard({ lines: Array<String>() });
  let held = new Held({ replies: Array<Reply>() });
  let session = BridgeSession.create(Bridge({ commands: Array<BridgeCommand>(new BridgeCommand({
    name: "later",
    call: move (in caller: Caller, in input: String, tasks: TaskScope, reply: Reply): Option<TaskControl> => {
      held.keep(reply);
      return Option.none;
    },
  })) }));
  session.bind(Caller({ window: 1 }), move (): void => heard.add("settle"), (): void => {});
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"later\",\"id\":1}\n{\"value\":null}");
  expect(session.batch()).toEqual("");          // nothing until it replies
  const first = held.replies[0];
  first.send("{\"ok\":{\"value\":7}}");
  expect(heard.lines.length).toEqual(1);
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[],"results":[{"id":1,"result":{"ok":{"value":7}}}],"messages":[],"errors":[]})`);
  session.receive("{\"kind\":\"call\",\"name\":\"later\",\"id\":2}\n{\"value\":null}");
  session.dispose();
  const second = held.replies[1];
  second.send("{\"ok\":{\"value\":8}}");
  expect(heard.lines.length).toEqual(1);
  expect(session.batch()).toEqual("");
}

// The page counts its calls from one each time it loads.
@thread(main)
test "an answer to a page that loaded again doesn't go to the new one's call" {
  let held = new Held({ replies: Array<Reply>() });
  let session = BridgeSession.create(Bridge({ commands: Array<BridgeCommand>(new BridgeCommand({
    name: "later",
    call: move (in caller: Caller, in input: String, tasks: TaskScope, reply: Reply): Option<TaskControl> => {
      held.keep(reply);
      return Option.none;
    },
  })) }));
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"later\",\"id\":1}\n{\"value\":null}");
  session.receive("{\"kind\":\"hello\"}");
  session.receive("{\"kind\":\"call\",\"name\":\"later\",\"id\":1}\n{\"value\":null}");
  const first = held.replies[0];
  first.send("{\"ok\":{\"value\":7}}");
  expect(session.batch()).toEqual("");
  const second = held.replies[1];
  second.send("{\"ok\":{\"value\":8}}");
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[],"results":[{"id":1,"result":{"ok":{"value":8}}}],"messages":[],"errors":[]})`);
}

@thread(main)
async function waitLong(): void {
  await delay(60000);
}

// Keeps each task's control so the test can see whether the page cancelled it.
@thread(main)
class Controls {
  started: Array<TaskControl>;

  function keep(inout this, control: TaskControl): void {
    this.started.push(control);
  }
}

@thread(main)
test "cancelling a call cancels its task; an unknown call is ignored" {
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

// Subscribes to a channel from inside another listener, as a listener that
// opens a page on the same channel does.
@thread(main)
class Opener {
  channel: Channel<Cursor>;
  heard: Heard;
  opened: Array<Subscription>;

  function open(inout this): void {
    const heard = this.heard;
    this.opened.push(this.channel.listen(move (in cursor: Cursor): void => heard.add("new")));
  }
}

@thread(main)
test "a listener added during a post doesn't get it or make another listener miss it" {
  const presence = new Channel<Cursor>();
  const heard = new Heard({ lines: Array<String>() });
  const opener = new Opener({ channel: presence, heard: heard, opened: Array<Subscription>() });
  const closed = presence.listen(move (in cursor: Cursor): void => heard.add("closed"));
  const opening = presence.listen(move (in cursor: Cursor): void => {
    if (cursor.line == 1) opener.open();
  });
  const third = presence.listen(move (in cursor: Cursor): void => heard.add(`third ${cursor.line}`));
  closed.dispose();
  presence.post(Cursor({ line: 1, column: 0 }));
  presence.post(Cursor({ line: 2, column: 0 }));
  expect(heard.lines.length).toEqual(usize(3));
  expect(heard.lines[0]).toEqual("third 1");
  expect(heard.lines[1]).toEqual("third 2");
  expect(heard.lines[2]).toEqual("new");
}

@thread(main)
async function lookUp(who: String): Array<Note> throws NotReady {
  if (who == "nobody") throw NotReady.failed("no \"such\" person");
  return Array<Note>(Note({ title: who }));
}

@thread(main)
test "a value that loads reaches the page as loading, then ready or why it failed" {
  const rt = new Runtime(RuntimeOptions());
  const who = rt.signal("Ada");
  const notes = rt.memo(move () => who.get(), async move (name: String) => try await lookUp(name));
  const greeting = rt.asyncValue<String>();
  let session = BridgeSession.create(Bridge({
    name: "editor",
    signals: Array<BridgeSignal>(BridgeSignal.write("who", who), BridgeSignal.asyncMemo("notes", notes), BridgeSignal.asyncValue("greeting", greeting)),
  }));
  const owner = watch(rt, session);
  expect(session.snapshot()).toEqual(`if(self===top&&location.origin==="zapp://app"){globalThis.__zapp={bridge:{"name":"editor","signals":{"who":{"writable":true,"wire":{"value":"Ada"}},"notes":{"writable":false,"loads":true,"wire":{"loading":true}},"greeting":{"writable":false,"loads":true,"wire":{"loading":true}}},"commands":[],"channels":{}},b(batch){},${PAGE_LOG}`);
  session.receive("{\"kind\":\"hello\"}");
  const first = session.batch();
  greeting.resolve("Hi");
  rt.flush();
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[{"name":"who","wire":{"value":"Ada"}},{"name":"notes","wire":{"value":[{"title":"Ada","pinned":false}]}},{"name":"greeting","wire":{"value":"Hi"}}],"results":[],"messages":[],"errors":[]})`);
  // The write's ack and what became of the load it started come together.
  session.receive("{\"kind\":\"set\",\"name\":\"who\",\"seq\":1}\n{\"value\":\"nobody\"}");
  greeting.fail("offline");
  rt.flush();
  expect(session.batch()).toEqual(`location.origin==="zapp://app"&&__zapp.b({"patches":[{"name":"who","ack":1,"wire":{"value":"nobody"}},{"name":"notes","wire":{"failed":"no \\"such\\" person"}},{"name":"greeting","wire":{"failed":"offline"}}],"results":[],"messages":[],"errors":[]})`);
  owner.dispose();
}
