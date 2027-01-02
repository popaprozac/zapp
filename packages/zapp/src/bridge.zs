// Bridges: what a WebView's page may reach in native, and the session that
// carries one page's traffic. See docs/architecture.md. Nothing here touches
// WebKit; zapp.zs moves the text this file reads and writes.
//
// The wire is JSON text. A page message is a header line, then its body:
//   {"kind":"set","name":"title","seq":3}
//   {"value":"Draft"}
// Native answers once per tick with one batch script (BridgeSession.batch).

import { TaskControl, TaskScope } from "std/async";
import json from "std/json";
import { thread } from "std/thread";
import { AsyncMemo, AsyncValue, Memo, NotReady, Signal } from "signals";
import { base64, fromBase64 } from "./base64.zs";
import console from "./console.zs";
import { appOrigin } from "./navigation.zs";
import { answered, began, handled } from "./trace.zs";

// Larger page messages are refused; big data goes through onRequest, or
// commands that read files natively. At ~3.6 ns per byte, 8 MiB decodes in
// about 30 ms on main.
const INBOUND_LIMIT: usize = 8388608;

// The rest of the document-start script (see snapshot): what a page's console
// module calls, and what it doesn't catch itself. A rejection knows its place
// only from its stack, which each engine writes its own way.
internal const PAGE_LOG: String = "log(level,text){webkit.messageHandlers.zapp.postMessage(JSON.stringify({kind:\"log\",name:level})+\"\\n\"+JSON.stringify({value:text}))}};addEventListener(\"error\",e=>__zapp.log(\"uncaught\",(e.error?String(e.error):e.message)+(e.filename?\" (\"+e.filename+\":\"+e.lineno+\":\"+e.colno+\")\":\"\")));addEventListener(\"unhandledrejection\",e=>{const at=/[^\\s(@]+:\\d+:\\d+/.exec(e.reason?.stack);__zapp.log(\"uncaught\",String(e.reason)+(at?\" (\"+at[0]+\")\":\"\"))})}";

// Every signal value and command input or result travels in this envelope,
// because the derived codecs take only a struct at the top level.
export struct Wire<T> {
  value: T;
}

// A command input or result that carries nothing; on the wire, {}.
export struct Nothing {}

// Bytes for a bridge, as a file's or a picture's: a Uint8Array on the page.
// They go anywhere a value does: a command's input or result, a signal, a
// channel's message, or a field of one. About 6 MB fits in a page's message.
// JSON has no bytes, so they travel as base64 text, which the page's client
// knows by the field's name.
export struct Bytes {
  zappBytes: String = "";

  static function from(in data: Array<u8>): Bytes {
    return Bytes({ zappBytes: base64(in data) });
  }

  function toArray(): Array<u8> {
    return fromBase64(in this.zappBytes);
  }
}

// How a value with Bytes in it shows in JSON. In a text it would be escaped.
const BYTES_KEY: String = "\"zappBytes\":";

// A signal as the bridge sees it: no T in the type.
@thread(main)
export class BridgeSignal {
  name: String;
  writable: boolean;
  loads: boolean;                                                          // the page gets a promise of the value
  encode: @thread(main) () => String throws json.JsonEncodeError;          // {"value":...} or a load's state, untracked
  assign: @thread(main) (in text: String) => void throws json.JsonError;   // queues a set from {"value":...}
  track: @thread(main) () => void;                                         // subscribes the running effect

  // The page may get and subscribe.
  static function read<T>(name: String, signal: Signal<T>): BridgeSignal {
    return BridgeSignal.typed(name, false, signal);
  }

  // The page may get, subscribe, and set.
  static function write<T>(name: String, signal: Signal<T>): BridgeSignal {
    return BridgeSignal.typed(name, true, signal);
  }

  // The page may get and subscribe.
  static function memo<T>(name: String, memo: Memo<T>): BridgeSignal {
    return new BridgeSignal({
      name: name,
      writable: false,
      loads: false,
      encode: move (): String throws json.JsonEncodeError => {
        const wire = Wire<T>({ value: memo.peek() });
        return try json.encode(in wire);
      },
      assign: move (in text: String): void throws json.JsonError => {},  // read-only: never called
      track: move (): void => {
        const seen = memo.get();
      },
    });
  }

  // The page may get and subscribe to a promise of the value: a new one each
  // time it loads again. Not overloads of memo: `zapp types` tells what a page
  // gets by these names.
  static function asyncMemo<T>(name: String, memo: AsyncMemo<T>): BridgeSignal {
    return BridgeSignal.loading<T>(name, move (): T throws NotReady => try memo.peek(), move (): void => {
      const seen = attempt memo.get();
    });
  }

  static function asyncValue<T>(name: String, value: AsyncValue<T>): BridgeSignal {
    return BridgeSignal.loading<T>(name, move (): T throws NotReady => try value.peek(), move (): void => {
      const seen = attempt value.get();
    });
  }

  private static function loading<T>(name: String, peek: @thread(main) () => T throws NotReady, track: @thread(main) () => void): BridgeSignal {
    return new BridgeSignal({
      name: name,
      writable: false,
      loads: true,
      encode: move (): String throws json.JsonEncodeError => try loadState<T>(peek),
      assign: move (in text: String): void throws json.JsonError => {},  // read-only: never called
      track: track,
    });
  }

  // Writable JSON text that pages own and share, with no Z struct for it. A
  // write must be JSON; the page sees `unknown`. Z reads the text.
  static function untyped(name: String, signal: Signal<String>): BridgeSignal {
    return new BridgeSignal({
      name: name,
      writable: true,
      loads: false,
      encode: move (): String throws json.JsonEncodeError => {
        const text = signal.peek();
        return `{"value":${text}}`;
      },
      assign: move (in text: String): void throws json.JsonError => {
        const value = try unwrap(in text);
        signal.set(value);
      },
      track: move (): void => {
        const seen = signal.get();
      },
    });
  }

  static function typed<T>(name: String, writable: boolean, signal: Signal<T>): BridgeSignal {
    return new BridgeSignal({
      name: name,
      writable: writable,
      loads: false,
      encode: move (): String throws json.JsonEncodeError => {
        const wire = Wire<T>({ value: signal.peek() });
        return try json.encode(in wire);
      },
      assign: move (in text: String): void throws json.JsonError => {
        const wire = try json.decode<Wire<T>>(in text);
        signal.set(copy wire.value);
      },
      track: move (): void => {
        const seen = signal.get();
      },
    });
  }
}

// {"value":...} once ready, else {"loading":true} or {"failed":"why"}.
@thread(main)
function loadState<T>(peek: @thread(main) () => T throws NotReady): String throws json.JsonEncodeError {
  const found = attempt peek();
  match (found) {
    success(value) => {
      const wire = Wire<T>({ value: value });
      return try json.encode(in wire);
    }
    failure(reason) => match (reason) {
      loading => return `{"loading":true}`;
      failed(text) => return `{"failed":${quote(text)}}`;
    }
  }
}

// The value text inside {"value":...}, checked to be JSON. The client sends
// JSON.stringify({ value }), which puts nothing else in the object.
function unwrap(in text: String): String throws json.JsonError {
  const prefix = `{"value":`;
  const size = text.byteLength;
  if (size <= prefix.byteLength || !text.startsWith(prefix) || !text.endsWith("}")) {
    throw json.JsonError({ message: "expected {\"value\":...}", offset: 0, line: 1, column: 1 });
  }
  const value = text.copyBytes(prefix.byteLength, size - 1);
  const parsed = try json.parse(in value);
  return value;
}

// Where a command call came from. `window` is the platform's number for the
// page's window (NSWindow.windowNumber), 0 when the session isn't in one.
export struct Caller {
  window: isize = 0;
}

// A command as the bridge sees it: a page's {"value":input} to a result,
// sent through `reply` now or, from a task in `tasks`, later. A task returns
// its control so the page can cancel it.
@thread(main)
export class BridgeCommand {
  name: String;
  call: @thread(main) (in caller: Caller, in input: String, tasks: TaskScope, reply: Reply) => Option<TaskControl>;

  // Runs on main inside the message callback, so it may use AppKit and is for
  // short work.
  static function sync<I, O, E>(name: String, handler: @thread(main) (in input: I) => O throws E): BridgeCommand {
    return new BridgeCommand({
      name: name,
      call: move (in caller: Caller, in text: String, tasks: TaskScope, reply: Reply): Option<TaskControl> => {
        const decoded = attempt json.decode<Wire<I>>(in text);
        const result = match (decoded) {
          success(input) => respond<O, E>(attempt handler(in input.value));
          failure(error) => bridgeFailure("bad-input", copy error.message);
        };
        reply.send(result);
        return Option.none;
      },
    });
  }

  // Like `sync`, for handlers that act on the calling page's window.
  static function withCaller<I, O, E>(name: String, handler: @thread(main) (in caller: Caller, in input: I) => O throws E): BridgeCommand {
    return new BridgeCommand({
      name: name,
      call: move (in caller: Caller, in text: String, tasks: TaskScope, reply: Reply): Option<TaskControl> => {
        const decoded = attempt json.decode<Wire<I>>(in text);
        const result = match (decoded) {
          success(input) => respond<O, E>(attempt handler(in caller, in input.value));
          failure(error) => bridgeFailure("bad-input", copy error.message);
        };
        reply.send(result);
        return Option.none;
      },
    });
  }

  // Runs as a task on main: other events run while it waits, and the page's
  // promise settles when it returns. For file, network, and other slow work.
  // Aborting the call on the page, or closing the page, cancels it where it
  // waits; its result then goes nowhere.
  static function task<I, O, E>(name: String, handler: @thread(main) async (in input: I) => O throws E): BridgeCommand {
    return scheduled<I, O, E>(name, async move (in caller: Caller, in input: I): O throws E => try await handler(in input));
  }

  // Like `task`, for handlers that act on the calling page's window.
  static function taskWithCaller<I, O, E>(name: String, handler: @thread(main) async (in caller: Caller, in input: I) => O throws E): BridgeCommand {
    return scheduled<I, O, E>(name, handler);
  }
}

// A task command whose calls run `run`.
@thread(main)
function scheduled<I, O, E>(name: String, run: @thread(main) async (in caller: Caller, in input: I) => O throws E): BridgeCommand {
  return new BridgeCommand({
    name: name,
    call: move (in caller: Caller, in text: String, tasks: TaskScope, reply: Reply): Option<TaskControl> => {
      const job = new TaskCall<I, O, E>({ run: run, caller: copy caller, body: copy text, reply: reply });
      return Option.some(tasks.schedule(thread.main, async move (): void => await answerLater<I, O, E>(job)));
    },
  });
}

// One call of a task command: the handler, the calling page, its
// {"value":input}, and where the result goes.
@thread(main)
class TaskCall<I, O, E> {
  run: @thread(main) async (in caller: Caller, in input: I) => O throws E;
  caller: Caller;
  body: String;
  reply: Reply;
}

// Decodes the input, awaits the handler, and replies.
@thread(main)
async function answerLater<I, O, E>(job: TaskCall<I, O, E>): void {
  const body = copy job.body;
  const decoded = attempt json.decode<Wire<I>>(in body);
  match (decoded) {
    success(input) => {
      const run = job.run;
      const caller = copy job.caller;
      const ran = attempt await run(in caller, in input.value);
      job.reply.send(respond<O, E>(ran));
    }
    failure(error) => job.reply.send(bridgeFailure("bad-input", copy error.message));
  }
}

// Where one call's result goes: its page's session, while it's open.
@thread(main)
export class Reply {
  private session: Weak<BridgeSession>;
  private id: i32;
  private from: PageDocument;
  private name: String;            // the command's, and when the page called it
  private since: i64;

  internal constructor(session: Weak<BridgeSession>, id: i32, from: PageDocument, in name: String) {
    this.session = session;
    this.id = id;
    this.from = from;
    this.name = copy name;
    this.since = began();
  }

  // The one that made the call.
  internal function document(): PageDocument {
    return this.from;
  }

  // {"ok":...}, {"error":...} or {"bridge":...}
  function send(result: String): void {
    const upgraded = attempt this.session.upgrade();
    match (upgraded) {
      success(session) => {
        let live = session;
        const name = copy this.name;
        live.answer(this.id, this.from, in result, in name, this.since);
      }
      failure(error) => {}
    }
  }
}

// What a page's window shows until the page closes, loads again or goes to
// another.
@thread(main)
internal class PageDocument {
  private gone: Array<@thread(main) () => void>;

  constructor() {
    this.gone = Array<@thread(main) () => void>();
  }

  // For what it has open beyond one call.
  function whenGone(inout this, run: @thread(main) () => void): void {
    this.gone.push(run);
  }

  function leave(inout this): void {
    const all = copy this.gone;
    this.gone = Array<@thread(main) () => void>();
    for (const run of all) { run(); }
  }
}

// A task command's call that hasn't answered, so the page can cancel it.
@thread(main)
class Running {
  id: i32;
  control: TaskControl;
}

internal function respond<O, E>(ran: Result<O, E>): String {
  return match (ran) {
    success(output) => {
      const wire = Wire<O>({ value: output });
      select fragment("ok", attempt json.encode(in wire));
    }
    failure(error) => {
      const wire = Wire<E>({ value: error });
      select fragment("error", attempt json.encode(in wire));
    }
  };
}

function fragment(key: String, encoded: Result<String, json.JsonEncodeError>): String {
  return match (encoded) {
    success(text) => `{"${key}":${text}}`;
    failure(error) => bridgeFailure("encode", `${error.path}: ${error.message}`);
  };
}

// The page rejects the call with a BridgeError carrying this code.
internal function bridgeFailure(code: String, message: String): String {
  return `{"bridge":{"code":"${code}","message":${quote(message)}}}`;
}

// `text` as a JSON string literal.
internal function quote(text: String): String {
  const wire = Wire<String>({ value: text });
  const encoded = attempt json.encode(in wire);
  return match (encoded) {
    success(object) => object.copyBytes(9, object.byteLength - 1);   // drop {"value": and }
    failure(error) => `"?"`;
  };
}

// Stops what `listen` started.
@thread(main)
export class Subscription {
  internal id: i32;
  private stop: @thread(main) () => void;

  internal constructor(id: i32, stop: @thread(main) () => void) {
    this.id = id;
    this.stop = stop;
  }

  function dispose(): void {
    this.stop();
  }
}

@thread(main)
class Listener<T> {
  id: i32;
  active: boolean;
  handler: @thread(main) (in message: T) => void;

  function stop(inout this): void {
    this.active = false;
  }
}

// Messages without state, between Z and pages. T is a struct: the derived
// codecs take only a struct at the top level. Listeners run on main and may
// use AppKit.
@thread(main)
export class Channel<T> {
  private listeners: Array<Listener<T>>;
  private nextId: i32;

  constructor() {
    this.listeners = Array<Listener<T>>();
    this.nextId = 1;
  }

  // Hears every post until the subscription is disposed.
  function listen(inout this, handler: @thread(main) (in message: T) => void): Subscription {
    this.compact();
    const listener = new Listener<T>({ id: this.nextId, active: true, handler: handler });
    this.nextId = this.nextId + 1;
    this.listeners.push(listener);
    return new Subscription(listener.id, move (): void => listener.stop());
  }

  // To every listener, Z's and pages', now.
  function post(in message: T): void {
    this.postSkipping(0, in message);
  }

  // A page's post: every listener but that page's own (`skip`). It goes to
  // the listeners there were when it was posted. A handler may add one (by
  // opening a page on this channel), and listen() compacts the list, so the
  // loop runs over a copy: nobody is skipped, and the new one doesn't get it.
  internal function postSkipping(skip: i32, in message: T): void {
    const listeners = copy this.listeners;
    let index: usize = 0;
    while (index < listeners.length) {
      const listener = listeners[index];
      if (listener.active && listener.id != skip) {
        listener.handler(in message);
      }
      index = index + 1;
    }
  }

  private function compact(inout this): void {
    let kept = Array<Listener<T>>();
    let index: usize = 0;
    while (index < this.listeners.length) {
      const listener = this.listeners[index];
      if (listener.active) kept.push(listener);
      index = index + 1;
    }
    this.listeners = kept;
  }
}

// A channel as the bridge sees it.
@thread(main)
export class BridgeChannel {
  name: String;
  pageListens: boolean;
  pagePosts: boolean;
  accept: @thread(main) (skip: i32, in text: String) => void throws json.JsonError;   // a page's post, JSON
  forward: @thread(main) (session: Weak<BridgeSession>) => Subscription;               // each post, as JSON, to the page

  // The page receives posts.
  static function listen<T>(name: String, channel: Channel<T>): BridgeChannel {
    return BridgeChannel.typed(name, true, false, channel);
  }

  // The page posts.
  static function post<T>(name: String, channel: Channel<T>): BridgeChannel {
    return BridgeChannel.typed(name, false, true, channel);
  }

  static function both<T>(name: String, channel: Channel<T>): BridgeChannel {
    return BridgeChannel.typed(name, true, true, channel);
  }

  static function typed<T>(name: String, pageListens: boolean, pagePosts: boolean, channel: Channel<T>): BridgeChannel {
    const label = copy name;
    return new BridgeChannel({
      name: name,
      pageListens: pageListens,
      pagePosts: pagePosts,
      accept: move (skip: i32, in text: String): void throws json.JsonError => {
        const message = try json.decode<T>(in text);
        channel.postSkipping(skip, in message);
      },
      forward: move (session: Weak<BridgeSession>): Subscription => {
        const link = session;
        const named = copy label;
        return channel.listen(move (in message: T): void => {
          const encoded = attempt json.encode(in message);
          match (encoded) {
            success(text) => deliverTo(in link, in named, in text);
            failure(error) => {
              const nothing = "";             // JSON text is never empty
              deliverTo(in link, in named, in nothing);
            }
          }
        });
      },
    });
  }
}

// What one WebView's page may reach in native. An empty bridge installs
// nothing in the page.
export struct Bridge {
  name: String = "";               // the page connects by this name; types are keyed by it
  signals: Array<BridgeSignal> = Array<BridgeSignal>();
  commands: Array<BridgeCommand> = Array<BridgeCommand>();
  channels: Array<BridgeChannel> = Array<BridgeChannel>();
}

export function isEmpty(in bridge: Bridge): boolean {
  return bridge.signals.length == 0 && bridge.commands.length == 0 && bridge.channels.length == 0;
}

struct Header {
  kind: String;                    // hello, set, call, cancel, post, log
  name: String = "";               // log: the level
  seq: i32 = 0;                    // set: the page's write number, acked in the patch
  id: i32 = 0;                     // call: echoed in the result; cancel: the call
}

// Which signals need a patch. Not main-isolated: the signals runtime runs the
// effects that mark it.
@thread(main)
class Dirty {
  flags: Array<boolean>;

  function mark(inout this, index: usize): void {
    this.flags[index] = true;
  }
}

// One page's end of a bridge: routes its messages and queues what goes back.
// A patch carries a signal's whole value (no keyed diffs yet).
@thread(main)
export class BridgeSession {
  private name: String;
  private signals: Array<BridgeSignal>;
  private commands: Array<BridgeCommand>;
  private channels: Array<BridgeChannel>;
  private dirty: Dirty;                   // per signal: send a patch
  private acks: Array<i32>;               // per signal: the page's latest set, 0 for none
  private skips: Array<i32>;              // per channel: the page's own listener, 0 for none
  private forwarding: Array<Subscription>;
  private results: String;                // joined batch fragments
  private messages: String;
  private errors: String;                 // joined JSON strings; the page logs them
  private connected: boolean;             // the page said hello; until then nothing is sent
  private caller: Caller;
  private tasks: TaskScope;               // task commands; dropping it cancels them
  private receiving: boolean;             // in receive(): its caller settles after
  private settle: Option<@thread(main) () => void>;   // sends a task's late result
  private soon: Option<@thread(main) () => void>;     // asks to settle after the current event, for Z's posts
  private closed: boolean;                // disposed: late results go nowhere
  private running: Array<Running>;        // task calls not yet answered
  private calling: i32;                   // the call being started; 0 between calls
  private answeredAtOnce: boolean;        // that call answered before it returned
  private home: String;                   // the origin of the page it's for, "" for none
  private document: PageDocument;

  private constructor(in bridge: Bridge) {
    this.dirty = new Dirty({ flags: Array<boolean>() });
    this.acks = Array<i32>();
    this.skips = Array<i32>();
    this.forwarding = Array<Subscription>();
    this.results = "";
    this.messages = "";
    this.connected = false;
    this.caller = Caller();
    this.tasks = new TaskScope();
    this.receiving = false;
    this.settle = Option.none;
    this.soon = Option.none;
    this.closed = false;
    this.running = Array<Running>();
    this.calling = 0;
    this.answeredAtOnce = false;
    this.home = copy appOrigin;
    this.document = new PageDocument();
    let problems = Array<String>();
    duplicates(in bridge, inout problems);
    this.errors = joinAll(in problems);
    let index: usize = 0;
    while (index < bridge.signals.length) {
      this.dirty.flags.push(false);
      this.acks.push(0);
      index = index + 1;
    }
    index = 0;
    while (index < bridge.channels.length) {
      this.skips.push(0);
      index = index + 1;
    }
    this.name = copy bridge.name;
    this.signals = Array<BridgeSignal>();
    this.commands = Array<BridgeCommand>();
    this.channels = Array<BridgeChannel>();
    index = 0;
    while (index < bridge.signals.length) {
      const handle = bridge.signals[index];
      this.signals.push(handle);
      index = index + 1;
    }
    index = 0;
    while (index < bridge.commands.length) {
      const command = bridge.commands[index];
      this.commands.push(command);
      index = index + 1;
    }
    index = 0;
    while (index < bridge.channels.length) {
      const channel = bridge.channels[index];
      this.channels.push(channel);
      index = index + 1;
    }
  }

  static function create(in bridge: Bridge): BridgeSession {
    let session = new BridgeSession(in bridge);
    session.listen();
    return session;
  }

  // Effects for the window's owner: each marks its signal for a patch when
  // the signal changes, so every page holding it gets the new value.
  function effects(): Array<@thread(main) () => void> {
    let items = Array<@thread(main) () => void>();
    let index: usize = 0;
    while (index < this.signals.length) {
      const handle = this.signals[index];
      const track = handle.track;
      const dirty = this.dirty;
      const at = index;
      items.push(move (): void => {
        track();
        dirty.mark(at);
      });
      index = index + 1;
    }
    return items;
  }

  // The document-start script: the bridge's shape and every signal's value,
  // so the page reads them synchronously at load. The client replaces `b`;
  // until then batches are dropped, and its hello asks for every value again.
  // Only the page it's for gets it: WebView2 runs it in every frame, and the
  // page can go to another site. An error the page doesn't catch goes to the
  // app's log from here, so one before the page's first script does too.
  function snapshot(): String {
    let signals = "";
    let index: usize = 0;
    while (index < this.signals.length) {
      const handle = this.signals[index];
      const encoded = attempt handle.encode();
      const wire = match (encoded) {
        success(text) => text;
        failure(error) => "null";
      };
      const loads = handle.loads ? `,"loads":true` : "";
      signals = join(signals, `${quote(copy handle.name)}:{"writable":${handle.writable}${loads},"wire":${wire}}`);
      index = index + 1;
    }
    let commands = "";
    index = 0;
    while (index < this.commands.length) {
      commands = join(commands, quote(copy this.commands[index].name));
      index = index + 1;
    }
    let channels = "";
    index = 0;
    while (index < this.channels.length) {
      const channel = this.channels[index];
      channels = join(channels, `${quote(copy channel.name)}:{"listen":${channel.pageListens},"post":${channel.pagePosts}}`);
      index = index + 1;
    }
    const shape = `{"name":${quote(copy this.name)},"signals":{${signals}},"commands":[${commands}],"channels":{${channels}}}`;
    return `if(self===top&&location.origin===${quote(copy this.home)}){globalThis.__zapp={bridge:${shape},b(batch){},${PAGE_LOG}`;
  }

  // A page message: a header line, then the body.
  // One post from the page: messages joined by 0x1E (the client bundles a
  // task's later messages), each `header\nbody`.
  function receive(inout this, in text: String): void {
    const size = text.byteLength;
    let start: usize = 0;
    let index: usize = 0;
    while (index <= size) {
      if (index == size || text.byteAt(index) == 30) {
        const part = text.copyBytes(start, index);
        this.receiveOne(in part);
        start = index + 1;
      }
      index = index + 1;
    }
  }

  private function receiveOne(inout this, in text: String): void {
    const size = text.byteLength;
    let split: usize = 0;
    while (split < size && text.byteAt(split) != 10) {
      split = split + 1;
    }
    const head = text.copyBytes(0, split);
    if (size > INBOUND_LIMIT) {
      this.refuse(in head, size);
      return;
    }
    let body = "";
    if (split < size) body = text.copyBytes(split + 1, size);
    const decoded = attempt json.decode<Header>(in head);
    match (decoded) {
      success(header) => {
        this.receiving = true;
        this.route(in header, in body);
        this.receiving = false;
      }
      failure(error) => {
        this.report(`bad message header: ${error.message}`);
      }
    }
  }

  // A message too large to read. The page waits for a call's answer, and keeps
  // its own value of a signal until its set is acked, so both are told.
  private function refuse(inout this, in head: String, size: usize): void {
    const reason = `${size} bytes, over the bridge's limit of ${INBOUND_LIMIT}`;
    const decoded = attempt json.decode<Header>(in head);
    match (decoded) {
      success(header) => {
        if (header.kind == "call") {
          const reply = new Reply(weak this, header.id, this.document, in header.name);
          this.receiving = true;
          reply.send(bridgeFailure("too-large", `the input of ${header.name} is ${reason}`));
          this.receiving = false;
          return;
        }
        if (header.kind == "set") this.acknowledge(in header.name, header.seq);
        this.report(`a ${header.kind} of ${header.name} was dropped: ${reason}`);
      }
      failure(error) => this.report(`a message was dropped: ${reason}`);
    }
  }

  // The script delivering what was queued since the last batch, or "" when
  // nothing was or the page hasn't said hello. Call after the runtime flushes.
  // Another site the page went to doesn't get it.
  function batch(inout this): String {
    if (!this.connected) return "";
    let patches = "";
    let index: usize = 0;
    while (index < this.dirty.flags.length) {
      if (this.dirty.flags[index]) {
        patches = join(patches, this.patch(index));
        this.dirty.flags[index] = false;
        this.acks[index] = 0;
      }
      index = index + 1;
    }
    if (patches == "" && this.results == "" && this.messages == "" && this.errors == "") return "";
    const bytes = patches.contains(BYTES_KEY) || this.results.contains(BYTES_KEY) || this.messages.contains(BYTES_KEY) ? `"bytes":true,` : "";
    const script = `location.origin===${quote(copy this.home)}&&__zapp.b({${bytes}"patches":[${patches}],"results":[${this.results}],"messages":[${this.messages}],"errors":[${this.errors}]})`;
    this.results = "";
    this.messages = "";
    this.errors = "";
    return script;
  }

  // The page is a web site's, at `origin`. "" for one that may have no bridge.
  function follow(inout this, in origin: String): void {
    this.home = copy origin;
    this.document.leave();
  }

  // Whether a message from a page at `origin` counts.
  function trusts(in origin: String): boolean {
    return this.home != "" && origin == this.home;
  }

  // The page's window, once it has one; commands get it as their caller.
  // `settle` sends what a task command answers after the page's message, and
  // `soon` asks to settle after the current event, for what Z posts outside
  // the page's messages, as a write does.
  function bind(inout this, caller: Caller, settle: @thread(main) () => void, soon: @thread(main) () => void): void {
    this.caller = caller;
    this.settle = Option.some(settle);
    this.soon = Option.some(soon);
  }

  // The page is closing: stops forwarding channel posts and cancels task commands.
  function dispose(inout this): void {
    this.closed = true;
    this.document.leave();
    this.tasks = new TaskScope();   // dropping the old one on main cancels its tasks
    this.running = Array<Running>();
    let index: usize = 0;
    while (index < this.forwarding.length) {
      this.forwarding[index].dispose();
      index = index + 1;
    }
    this.forwarding = Array<Subscription>();
  }

  private function report(inout this, message: String): void {
    const item = quote(message);
    this.errors = this.errors == "" ? item : `${this.errors},${item}`;
  }

  // A page that hasn't said hello misses messages, like a late BroadcastChannel.
  internal function heard(inout this, in name: String, in text: String): void {
    if (!this.connected) return;
    if (text == "") {
      this.report(`a message on channel ${name} would not encode`);
      return;
    }
    const item = `{"name":${quote(copy name)},"message":${text}}`;
    this.messages = this.messages == "" ? item : `${this.messages},${item}`;
    if (this.receiving) return;   // the page's message settles after
    match (this.soon) {
      some(ask) => ask();
      none => {}
    }
  }

  private function listen(inout this): void {
    let index: usize = 0;
    while (index < this.channels.length) {
      const channel = this.channels[index];
      if (channel.pageListens) {
        const subscription = channel.forward(weak this);
        this.skips[index] = subscription.id;
        this.forwarding.push(subscription);
      }
      index = index + 1;
    }
  }

  private function route(inout this, in header: Header, in body: String): void {
    if (header.kind == "hello") {
      // A new document: send every value, since the page may have missed patches.
      this.connected = true;
      this.document.leave();
      this.document = new PageDocument();
      this.running = Array<Running>();   // the last one's, which go on unheard
      this.results = "";
      let index: usize = 0;
      while (index < this.dirty.flags.length) {
        this.dirty.mark(index);
        index = index + 1;
      }
      return;
    }
    if (header.kind == "set") {
      this.set(in header.name, header.seq, in body);
      return;
    }
    if (header.kind == "call") {
      this.call(in header.name, header.id, in body);
      return;
    }
    if (header.kind == "cancel") {
      this.cancel(header.id);
      return;
    }
    if (header.kind == "post") {
      this.post(in header.name, in body);
      return;
    }
    if (header.kind == "log") {
      this.print(in header.name, in body);
      return;
    }
    this.report(`unknown message kind ${header.kind}`);
  }

  // A line for the app's log, and for an uncaught error which page it's from.
  private function print(in level: String, in body: String): void {
    const decoded = attempt json.decode<Wire<String>>(in body);
    const text = match (decoded) {
      success(wire) => copy wire.value;
      failure(problem) => `a page's line that couldn't be read: ${problem.message}`;
    };
    if (level == "uncaught") {
      console.error(`Uncaught in the page ${quote(copy this.name)}: ${text}`);
    } else if (level == "error") {
      console.error(text);
    } else if (level == "warn") {
      console.warn(text);
    } else {
      console.log(text);
    }
  }

  // The patch acks `seq` with the signal's value after the flush, changed or
  // not, so the page drops its optimistic value: native wins.
  private function set(inout this, in name: String, seq: i32, in body: String): void {
    const index = this.acknowledge(in name, seq);
    if (index == this.signals.length) {
      this.report(`no signal ${name}`);
      return;
    }
    const handle = this.signals[index];
    if (!handle.writable) {
      this.report(`signal ${name} is read-only`);
      return;
    }
    const assigned = attempt handle.assign(in body);
    match (assigned) {
      success => {}
      failure(error) => {
        this.report(`signal ${name}: ${error.message}`);
      }
    }
  }

  // Acks the page's set with the next batch. The signal's index, or how many
  // there are for none with that name.
  private function acknowledge(inout this, in name: String, seq: i32): usize {
    let index: usize = 0;
    while (index < this.signals.length && this.signals[index].name != name) {
      index = index + 1;
    }
    if (index < this.signals.length) {
      this.dirty.mark(index);
      this.acks[index] = seq;
    }
    return index;
  }

  private function call(inout this, in name: String, id: i32, in body: String): void {
    let index: usize = 0;
    while (index < this.commands.length && this.commands[index].name != name) {
      index = index + 1;
    }
    const reply = new Reply(weak this, id, this.document, in name);
    if (index == this.commands.length) {
      reply.send(bridgeFailure("unknown", `no command ${name}`));
    } else {
      const call = this.commands[index].call;
      const caller = copy this.caller;
      this.calling = id;
      this.answeredAtOnce = false;
      const from = began();
      const started = call(in caller, in body, this.tasks, reply);
      handled(in name, from);
      this.calling = 0;
      match (started) {
        some(control) => {
          if (!this.answeredAtOnce) this.running.push(new Running({ id: id, control: control }));
        }
        none => {}
      }
    }
  }

  // The page gave up on a call: cancel its task where it waits.
  private function cancel(inout this, id: i32): void {
    let index: usize = 0;
    while (index < this.running.length) {
      const entry = this.running[index];
      if (entry.id == id) {
        const requested = entry.control.requestCancel();
      }
      index = index + 1;
    }
    this.forget(id);
  }

  private function forget(inout this, id: i32): void {
    let kept = Array<Running>();
    let index: usize = 0;
    while (index < this.running.length) {
      const entry = this.running[index];
      if (entry.id != id) kept.push(entry);
      index = index + 1;
    }
    this.running = kept;
  }

  // A call's result, now or from a task; a late one settles to be sent.
  // One for a document that's gone has no one to hear it: the next one numbers
  // its calls from 1 too.
  internal function answer(inout this, id: i32, document: PageDocument, in result: String, in name: String, since: i64): void {
    if (this.closed || document != this.document) return;
    if (id == this.calling) {
      this.answeredAtOnce = true;
    } else {
      this.forget(id);
      answered(in name, since);
    }
    const item = `{"id":${id},"result":${result}}`;
    this.results = this.results == "" ? item : `${this.results},${item}`;
    if (this.receiving) return;
    match (this.settle) {
      some(settle) => settle();
      none => {}
    }
  }

  private function post(inout this, in name: String, in body: String): void {
    let index: usize = 0;
    while (index < this.channels.length && this.channels[index].name != name) {
      index = index + 1;
    }
    if (index == this.channels.length || !this.channels[index].pagePosts) {
      this.report(`no channel ${name} to post to`);
      return;
    }
    const accept = this.channels[index].accept;
    const accepted = attempt accept(this.skips[index], in body);
    match (accepted) {
      success => {}
      failure(error) => {
        this.report(`channel ${name}: ${error.message}`);
      }
    }
  }

  private function patch(inout this, index: usize): String {
    const handle = this.signals[index];
    let ack = "";
    if (this.acks[index] > 0) ack = `,"ack":${this.acks[index]}`;
    const encoded = attempt handle.encode();
    return match (encoded) {
      success(text) => `{"name":${quote(copy handle.name)}${ack},"wire":${text}}`;
      failure(error) => {
        this.report(`signal ${handle.name} would not encode: ${error.message}`);
        select `{"name":${quote(copy handle.name)}${ack}}`;
      }
    };
  }
}

@thread(main)
function deliverTo(in link: Weak<BridgeSession>, in name: String, in text: String): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(session) => {
      session.heard(in name, in text);
    }
    failure(error) => {}
  }
}

// A repeated name hides the later entry from the page.
@thread(main)
function duplicates(in bridge: Bridge, inout errors: Array<String>): void {
  let index: usize = 0;
  while (index < bridge.signals.length) {
    let other: usize = 0;
    while (other < index) {
      if (bridge.signals[other].name == bridge.signals[index].name) errors.push(quote(`signal ${bridge.signals[index].name} is listed twice`));
      other = other + 1;
    }
    index = index + 1;
  }
  index = 0;
  while (index < bridge.commands.length) {
    let other: usize = 0;
    while (other < index) {
      if (bridge.commands[other].name == bridge.commands[index].name) errors.push(quote(`command ${bridge.commands[index].name} is listed twice`));
      other = other + 1;
    }
    index = index + 1;
  }
  index = 0;
  while (index < bridge.channels.length) {
    let other: usize = 0;
    while (other < index) {
      if (bridge.channels[other].name == bridge.channels[index].name) errors.push(quote(`channel ${bridge.channels[index].name} is listed twice`));
      other = other + 1;
    }
    index = index + 1;
  }
}

function join(list: String, item: String): String {
  if (list == "") return item;
  return `${list},${item}`;
}

function joinAll(in items: Array<String>): String {
  let list = "";
  let index: usize = 0;
  while (index < items.length) {
    list = join(list, copy items[index]);
    index = index + 1;
  }
  return list;
}
