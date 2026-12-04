// Bridges: what a WebView's page may reach in native, and the session that
// carries one page's traffic. See docs/architecture.md. Nothing here touches
// WebKit; zapp.zs moves the text this file reads and writes.
//
// The wire is JSON text. A page message is a header line, then its body:
//   {"kind":"set","name":"title","seq":3}
//   {"value":"Draft"}
// Native answers once per tick with one batch script (BridgeSession.batch).

import json from "std/json";
import { thread } from "std/thread";
import { Memo, Signal } from "signals";

// Larger page messages are dropped; big data goes through commands that read
// files natively. At ~3.6 ns per byte, 8 MiB decodes in about 30 ms on main.
const INBOUND_LIMIT: usize = 8388608;

// Every signal value and command input or result travels in this envelope,
// because the derived codecs take only a struct at the top level.
export struct Wire<T> {
  value: T;
}

// A command input or result that carries nothing; on the wire, {}.
export struct Nothing {}

// A signal as the bridge sees it: no T in the type.
export class BridgeSignal {
  name: String;
  writable: boolean;
  encode: () => String throws json.JsonEncodeError;          // {"value":...}, untracked
  assign: (in text: String) => void throws json.JsonError;   // queues a set from {"value":...}
  track: () => void;                                         // subscribes the running effect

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
    const reader = memo;
    const tracker = memo;
    return new BridgeSignal({
      name: name,
      writable: false,
      encode: move (): String throws json.JsonEncodeError => {
        const wire = Wire<T>({ value: reader.peek() });
        return try json.encode(in wire);
      },
      assign: move (in text: String): void throws json.JsonError => {},  // read-only: never called
      track: move (): void => {
        const seen = tracker.get();
      },
    });
  }

  // Writable JSON text that pages own and share, with no Z struct for it. A
  // write must be JSON; the page sees `unknown`. Z reads the text.
  static function untyped(name: String, signal: Signal<String>): BridgeSignal {
    const reader = signal;
    const writer = signal;
    const tracker = signal;
    return new BridgeSignal({
      name: name,
      writable: true,
      encode: move (): String throws json.JsonEncodeError => {
        const text = reader.peek();
        return `{"value":${text}}`;
      },
      assign: move (in text: String): void throws json.JsonError => {
        const value = try unwrap(in text);
        writer.set(value);
      },
      track: move (): void => {
        const seen = tracker.get();
      },
    });
  }

  static function typed<T>(name: String, writable: boolean, signal: Signal<T>): BridgeSignal {
    const reader = signal;
    const writer = signal;
    const tracker = signal;
    return new BridgeSignal({
      name: name,
      writable: writable,
      encode: move (): String throws json.JsonEncodeError => {
        const wire = Wire<T>({ value: reader.peek() });
        return try json.encode(in wire);
      },
      assign: move (in text: String): void throws json.JsonError => {
        const wire = try json.decode<Wire<T>>(in text);
        writer.set(copy wire.value);
      },
      track: move (): void => {
        const seen = tracker.get();
      },
    });
  }
}

// The value text inside {"value":...}, checked to be JSON. The client sends
// JSON.stringify({ value }), which puts nothing else in the object.
function unwrap(in text: String): String throws json.JsonError {
  const prefix = `{"value":`;
  const size = text.byteLength;
  if (size <= prefix.byteLength || text.copyBytes(0, prefix.byteLength) != prefix || text.byteAt(size - 1) != 125) {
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

// A command as the bridge sees it: a page's {"value":input} to a result.
export class BridgeCommand on thread.main {
  name: String;
  call: (in caller: Caller, in input: String) => String on thread.main;   // {"ok":...}, {"error":...} or {"bridge":...}

  // Runs on main inside the message callback, so it may use AppKit and is for
  // short work. Until Z infers I, O and E from `handler`, name them:
  // BridgeCommand.sync<Note, i32, SaveError>("save", save).
  static function sync<I, O, E>(name: String, handler: (in input: I) => O throws E on thread.main): BridgeCommand {
    return new BridgeCommand({
      name: name,
      call: move (in caller: Caller, in text: String): String => {
        const decoded = attempt json.decode<Wire<I>>(in text);
        return match (decoded) {
          success(input) => respond<O, E>(attempt handler(in input.value));
          failure(error) => bridgeFailure("bad-input", copy error.message);
        };
      },
    });
  }

  // Like `sync`, for handlers that act on the calling page's window.
  static function withCaller<I, O, E>(name: String, handler: (in caller: Caller, in input: I) => O throws E on thread.main): BridgeCommand {
    return new BridgeCommand({
      name: name,
      call: move (in caller: Caller, in text: String): String => {
        const decoded = attempt json.decode<Wire<I>>(in text);
        return match (decoded) {
          success(input) => respond<O, E>(attempt handler(in caller, in input.value));
          failure(error) => bridgeFailure("bad-input", copy error.message);
        };
      },
    });
  }
}

function respond<O, E>(ran: Result<O, E>): String {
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
function bridgeFailure(code: String, message: String): String {
  return `{"bridge":{"code":"${code}","message":${quote(message)}}}`;
}

// `text` as a JSON string literal.
function quote(text: String): String {
  const wire = Wire<String>({ value: text });
  const encoded = attempt json.encode(in wire);
  return match (encoded) {
    success(object) => object.copyBytes(9, object.byteLength - 1);   // drop {"value": and }
    failure(error) => `"?"`;
  };
}

// Stops what `listen` started.
export class Subscription on thread.main {
  internal id: i32;
  private stop: () => void on thread.main;

  internal constructor(id: i32, stop: () => void on thread.main) {
    this.id = id;
    this.stop = stop;
  }

  function dispose(): void {
    const stop = this.stop;
    stop();
  }
}

class Listener<T> on thread.main {
  id: i32;
  active: boolean;
  handler: (in message: T) => void on thread.main;

  function stop(inout this): void {
    this.active = false;
  }
}

// Messages without state, between Z and pages. T is a struct: the derived
// codecs take only a struct at the top level. Listeners run on main and may
// use AppKit.
export class Channel<T> on thread.main {
  private listeners: Array<Listener<T>>;
  private nextId: i32;

  constructor() {
    this.listeners = Array<Listener<T>>();
    this.nextId = 1;
  }

  // Hears every post until the subscription is disposed.
  function listen(inout this, handler: (in message: T) => void on thread.main): Subscription {
    this.compact();
    const listener = new Listener<T>({ id: this.nextId, active: true, handler: handler });
    this.nextId = this.nextId + 1;
    this.listeners.push(listener);
    const stopping = listener;
    return new Subscription(listener.id, move (): void => stopping.stop());
  }

  // To every listener, Z's and pages', now.
  function post(in message: T): void {
    this.postSkipping(0, in message);
  }

  // A page's post: every listener but that page's own (`skip`).
  internal function postSkipping(skip: i32, in message: T): void {
    let index: usize = 0;
    while (index < this.listeners.length) {
      const listener = this.listeners[index];
      if (listener.active && listener.id != skip) {
        const handler = listener.handler;
        handler(in message);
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
export class BridgeChannel on thread.main {
  name: String;
  pageListens: boolean;
  pagePosts: boolean;
  accept: (skip: i32, in text: String) => void throws json.JsonError on thread.main;   // a page's post, JSON
  forward: (session: Weak<BridgeSession>) => Subscription on thread.main;               // each post, as JSON, to the page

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
    const poster = channel;
    const listener = channel;
    const label = copy name;
    return new BridgeChannel({
      name: name,
      pageListens: pageListens,
      pagePosts: pagePosts,
      accept: move (skip: i32, in text: String): void throws json.JsonError => {
        const message = try json.decode<T>(in text);
        poster.postSkipping(skip, in message);
      },
      forward: move (session: Weak<BridgeSession>): Subscription => {
        const link = session;
        const channel = copy label;
        return listener.listen(move (in message: T): void => {
          const encoded = attempt json.encode(in message);
          match (encoded) {
            success(text) => deliverTo(in link, in channel, in text);
            failure(error) => {
              const nothing = "";             // JSON text is never empty
              deliverTo(in link, in channel, in nothing);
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
  kind: String;                    // hello, set, call, post
  name: String = "";
  seq: i32 = 0;                    // set: the page's write number, acked in the patch
  id: i32 = 0;                     // call: echoed in the result
}

// Which signals need a patch. Not main-isolated: the signals runtime runs the
// effects that mark it.
class Dirty {
  flags: Array<boolean>;

  function mark(inout this, index: usize): void {
    this.flags[index] = true;
  }
}

// One page's end of a bridge: routes its messages and queues what goes back.
// A patch carries a signal's whole value (no keyed diffs yet).
export class BridgeSession on thread.main {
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

  private constructor(in bridge: Bridge) {
    this.dirty = new Dirty({ flags: Array<boolean>() });
    this.acks = Array<i32>();
    this.skips = Array<i32>();
    this.forwarding = Array<Subscription>();
    this.results = "";
    this.messages = "";
    this.connected = false;
    this.caller = Caller();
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
  function effects(): Array<() => void> {
    let items = Array<() => void>();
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
  function snapshot(): String {
    let signals = "";
    let index: usize = 0;
    while (index < this.signals.length) {
      const handle = this.signals[index];
      const encode = handle.encode;
      const encoded = attempt encode();
      const wire = match (encoded) {
        success(text) => text;
        failure(error) => "null";
      };
      signals = join(signals, `${quote(copy handle.name)}:{"writable":${handle.writable},"wire":${wire}}`);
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
    return `globalThis.__zapp={bridge:${shape},b(batch){}};`;
  }

  // A page message: a header line, then the body.
  function receive(inout this, in text: String): void {
    const size = text.byteLength;
    if (size > INBOUND_LIMIT) {
      this.report(`message of ${size} bytes dropped: the limit is ${INBOUND_LIMIT}`);
      return;
    }
    let split: usize = 0;
    while (split < size && text.byteAt(split) != 10) {
      split = split + 1;
    }
    const head = text.copyBytes(0, split);
    let body = "";
    if (split < size) body = text.copyBytes(split + 1, size);
    const decoded = attempt json.decode<Header>(in head);
    match (decoded) {
      success(header) => {
        this.route(in header, in body);
      }
      failure(error) => {
        this.report(`bad message header: ${error.message}`);
      }
    }
  }

  // The script delivering what was queued since the last batch, or "" when
  // nothing was or the page hasn't said hello. Call after the runtime flushes.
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
    const script = `__zapp.b({"patches":[${patches}],"results":[${this.results}],"messages":[${this.messages}],"errors":[${this.errors}]})`;
    this.results = "";
    this.messages = "";
    this.errors = "";
    return script;
  }

  // Stops forwarding channel posts to the page. The window is closing.
  // The page's window, once it has one; commands get it as their caller.
  function bind(inout this, caller: Caller): void {
    this.caller = caller;
  }

  function dispose(inout this): void {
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
  }

  private function listen(inout this): void {
    let index: usize = 0;
    while (index < this.channels.length) {
      const channel = this.channels[index];
      if (channel.pageListens) {
        const forward = channel.forward;
        const subscription = forward(weak this);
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
    if (header.kind == "post") {
      this.post(in header.name, in body);
      return;
    }
    this.report(`unknown message kind ${header.kind}`);
  }

  // The patch acks `seq` with the signal's value after the flush, changed or
  // not, so the page drops its optimistic value: native wins.
  private function set(inout this, in name: String, seq: i32, in body: String): void {
    let index: usize = 0;
    while (index < this.signals.length && this.signals[index].name != name) {
      index = index + 1;
    }
    if (index == this.signals.length) {
      this.report(`no signal ${name}`);
      return;
    }
    this.dirty.mark(index);
    this.acks[index] = seq;
    const handle = this.signals[index];
    if (!handle.writable) {
      this.report(`signal ${name} is read-only`);
      return;
    }
    const assign = handle.assign;
    const assigned = attempt assign(in body);
    match (assigned) {
      success => {}
      failure(error) => {
        this.report(`signal ${name}: ${error.message}`);
      }
    }
  }

  private function call(inout this, in name: String, id: i32, in body: String): void {
    let index: usize = 0;
    while (index < this.commands.length && this.commands[index].name != name) {
      index = index + 1;
    }
    let result = "";
    if (index == this.commands.length) {
      result = bridgeFailure("unknown", `no command ${name}`);
    } else {
      const call = this.commands[index].call;
      const caller = copy this.caller;
      result = call(in caller, in body);
    }
    const item = `{"id":${id},"result":${result}}`;
    this.results = this.results == "" ? item : `${this.results},${item}`;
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
    const encode = handle.encode;
    const encoded = attempt encode();
    return match (encoded) {
      success(text) => `{"name":${quote(copy handle.name)}${ack},"wire":${text}}`;
      failure(error) => {
        this.report(`signal ${handle.name} would not encode: ${error.message}`);
        select `{"name":${quote(copy handle.name)}${ack}}`;
      }
    };
  }
}

function deliverTo(in link: Weak<BridgeSession>, in name: String, in text: String): void on thread.main {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(session) => {
      session.heard(in name, in text);
    }
    failure(error) => {}
  }
}

// A repeated name hides the later entry from the page.
function duplicates(in bridge: Bridge, inout errors: Array<String>): void on thread.main {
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
