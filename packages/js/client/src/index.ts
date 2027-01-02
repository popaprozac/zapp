// Bridge client and the ZSignal contract. See docs/architecture.md#bridge.
//
// Native injects `globalThis.__zapp` at document start: the bridge's shape and
// every signal's value. `connect` reads it, takes over `__zapp.b` (one batch
// per native tick), and says hello, which makes native resend every value.

// subscribe calls the listener at once with the current value, then on each
// change: the Svelte store contract, so a ZSignal is also a Svelte store.
export interface ZSignal<T> {
  get(): T;
  subscribe(listener: (value: T) => void): () => void;
}

// Sets are optimistic: get() returns the new value at once, and native's
// value wins once it acknowledges the write.
export interface ZWritableSignal<T> extends ZSignal<T> {
  set(value: T): void;
}

// A value Z may still be loading: a promise that resolves once it's ready, or
// rejects with an Error whose message is Z's reason. Each load after that is
// a new promise, which subscribe's listeners get when it starts.
export type ZAsyncSignal<T> = ZSignal<Promise<T>>;

export interface ZListener<T> {
  listen(listener: (message: T) => void): () => void;
}

export interface ZPoster<T> {
  post(message: T): void;
}

export type ZChannel<T> = ZListener<T> & ZPoster<T>;

export interface CallOptions {
  signal?: AbortSignal;
}

export type ZCommand<I, O> = (input: I, options?: CallOptions) => Promise<O>;

export interface BridgeShape {
  signals: Record<string, ZSignal<unknown> & Partial<ZWritableSignal<unknown>>>;
  commands: Record<string, ZCommand<unknown, unknown>>;
  channels: Record<string, Partial<ZChannel<unknown>>>;
}

// zapp.gen.d.ts, which zapp dev and zapp build write, adds one entry per
// bridge name, so connect("editor") is typed.
export interface Bridges {}

// Any name until zapp.gen.d.ts lists the app's bridges; then only those.
type UnlistedName = [keyof Bridges] extends [never] ? string : never;

// A bridge before zapp.gen.d.ts says what it carries: anything goes, so a new
// app's page has no type errors until its first zapp dev checks it for real.
interface UnlistedBridge {
  signals: Record<string, ZWritableSignal<any>>;
  commands: Record<string, ZCommand<any, any>>;
  channels: Record<string, ZChannel<any>>;
}

export type BridgeErrorCode = "absent" | "bad-input" | "too-large" | "unknown" | "encode" | "cancelled";

// The bridge refused or could not carry a call.
export class BridgeError extends Error {
  readonly code: BridgeErrorCode;

  constructor(code: BridgeErrorCode, message: string) {
    super(message);
    this.name = "BridgeError";
    this.code = code;
  }
}

// The command ran and threw its typed error.
export class CommandError<E = unknown> extends Error {
  readonly command: string;
  readonly error: E;

  constructor(command: string, error: E) {
    super(`command ${command} failed`);
    this.name = "CommandError";
    this.command = command;
    this.error = error;
  }
}

// The last two only for a value that loads.
type Wire = { value: unknown } | { loading: true } | { failed: string };

interface Shape {
  name: string;
  signals: Record<string, { writable: boolean; loads?: true; wire: Wire | null }>;
  commands: string[];
  channels: Record<string, { listen: boolean; post: boolean }>;
}

interface Patch {
  name: string;
  ack?: number;
  wire?: Wire;
}

type Result = { ok: { value: unknown } } | { error: { value: unknown } } | { bridge: { code: BridgeErrorCode; message: string } };

interface Batch {
  bytes?: true; // it has some, as encode writes them
  patches: Patch[];
  results: { id: number; result: Result }[];
  messages: { name: string; message: unknown }[];
  errors: string[];
}

interface Injected {
  bridge: Shape;
  b(batch: Batch): void;
}

interface Pending {
  command: string;
  resolve(value: unknown): void;
  reject(error: Error): void;
}

const scope = globalThis as unknown as {
  __zapp?: Injected;
  webkit?: { messageHandlers: { zapp?: { postMessage(text: string): void } } };
};

// Bytes travel as base64 text: { zappBytes: "TWFu" }, as Z's Bytes does.
const prototype = Uint8Array.prototype as unknown as { toJSON?: unknown };

// JSON text, with each Uint8Array's bytes in it. Only while this runs does
// one have a toJSON: a replacer function would cost four times the whole.
// @internal: for the platform modules.
export function encode(value: unknown): string {
  const own = prototype.toJSON;
  prototype.toJSON = function (this: Uint8Array) {
    return { zappBytes: toBase64(this) };
  };
  try {
    return JSON.stringify(value);
  } finally {
    if (own) prototype.toJSON = own;
    else delete prototype.toJSON;
  }
}

// The same value, with a Uint8Array wherever one was.
function decode(value: any): any {
  if (typeof value !== "object" || value === null) return value;
  if (typeof value.zappBytes === "string") return fromBase64(value.zappBytes);
  for (const key in value) {
    if (typeof value[key] === "object") value[key] = decode(value[key]);
  }
  return value;
}

// An older WebKit, as macOS 14 came with, has no base64 of its own.
function toBase64(bytes: Uint8Array & { toBase64?(): string }): string {
  if (bytes.toBase64) return bytes.toBase64();
  let text = "";
  for (let at = 0; at < bytes.length; at += 32768) text += String.fromCharCode(...bytes.subarray(at, at + 32768));
  return btoa(text);
}

function fromBase64(text: string): Uint8Array {
  const own = Uint8Array as unknown as { fromBase64?(text: string): Uint8Array };
  return own.fromBase64 ? own.fromBase64(text) : Uint8Array.from(atob(text), (letter) => letter.charCodeAt(0));
}

let connection: { name: string; bridge: BridgeShape } | undefined;

export function connect<N extends keyof Bridges & string>(name: N): Bridges[N];
export function connect(name: UnlistedName): UnlistedBridge;
export function connect(name: string): BridgeShape {
  if (connection) {
    if (connection.name !== name) throw new BridgeError("absent", `this page's bridge is "${connection.name}", not "${name}"`);
    return connection.bridge;
  }
  const injected = scope.__zapp;
  const handler = scope.webkit?.messageHandlers.zapp;
  if (!injected || !handler) throw new BridgeError("absent", "this page has no bridge");
  if (injected.bridge.name !== name) {
    throw new BridgeError("absent", `this page's bridge is "${injected.bridge.name}", not "${name}"`);
  }
  // A task's first message goes at once; the ones after it in that task go
  // together at its microtask, joined by 0x1E, which JSON text never holds.
  // One post costs one trip to native, so a burst of calls costs one.
  let queued: string[] = [];
  let busy = false;
  const flush = () => {
    busy = false;
    if (queued.length === 0) return;
    const text = queued.join("\x1e");
    queued = [];
    handler.postMessage(text);
  };
  const send = (header: object, body?: unknown) => {
    const text = body === undefined ? JSON.stringify(header) : `${JSON.stringify(header)}\n${encode(body)}`;
    if (busy) {
      queued.push(text);
      return;
    }
    busy = true;
    queueMicrotask(flush);
    handler.postMessage(text);
  };
  const bridge = build(decode(injected.bridge), send);
  injected.b = bridge.apply;
  connection = { name, bridge: bridge.shape };
  send({ kind: "hello" });
  return bridge.shape;
}

function build(shape: Shape, send: (header: object, body?: unknown) => void) {
  const signals: Record<string, Mirror | AsyncMirror> = {};
  const exposed: BridgeShape = { signals: {}, commands: {}, channels: {} };
  let seq = 0;
  for (const [name, entry] of Object.entries(shape.signals)) {
    const mirror = entry.loads ? new AsyncMirror(entry.wire) : new Mirror(entry.wire && "value" in entry.wire ? entry.wire.value : undefined);
    signals[name] = mirror;
    const signal: ZSignal<unknown> & Partial<ZWritableSignal<unknown>> = {
      get: () => mirror.value,
      subscribe: (listener) => mirror.subscribe(listener),
    };
    if (entry.writable && mirror instanceof Mirror) {
      signal.set = (value) => {
        seq += 1;
        mirror.write(value, seq);
        send({ kind: "set", name, seq }, { value });
      };
    }
    exposed.signals[name] = signal;
  }

  const pending = new Map<number, Pending>();
  let nextId = 0;
  for (const command of shape.commands) {
    exposed.commands[command] = (input, options) =>
      new Promise((resolve, reject) => {
        const abort = options?.signal;
        if (abort?.aborted) return reject(new BridgeError("cancelled", `command ${command} was cancelled`));
        nextId += 1;
        const id = nextId;
        // Aborting stops waiting at once and asks native to cancel a task command.
        const cancel = () => {
          if (!pending.delete(id)) return;
          reject(new BridgeError("cancelled", `command ${command} was cancelled`));
          send({ kind: "cancel", id });
        };
        abort?.addEventListener("abort", cancel, { once: true });
        pending.set(id, {
          command,
          resolve: (value) => {
            abort?.removeEventListener("abort", cancel);
            resolve(value);
          },
          reject: (error) => {
            abort?.removeEventListener("abort", cancel);
            reject(error);
          },
        });
        send({ kind: "call", name: command, id }, { value: input });
      });
  }

  const listeners: Record<string, Set<(message: unknown) => void>> = {};
  for (const [name, access] of Object.entries(shape.channels)) {
    const channel: Partial<ZChannel<unknown>> = {};
    if (access.listen) {
      const set = (listeners[name] = new Set());
      channel.listen = (listener) => {
        set.add(listener);
        return () => set.delete(listener);
      };
    }
    // A post goes to native and other pages, not back to this one.
    if (access.post) channel.post = (message) => send({ kind: "post", name }, message);
    exposed.channels[name] = channel;
  }

  const apply = (batch: Batch) => {
    if (batch.bytes) decode(batch);
    for (const patch of batch.patches) signals[patch.name]?.patch(patch);
    for (const { id, result } of batch.results) {
      const waiting = pending.get(id);
      if (!waiting) continue;
      pending.delete(id);
      if ("ok" in result) waiting.resolve(result.ok.value);
      else if ("error" in result) waiting.reject(new CommandError(waiting.command, result.error.value));
      else waiting.reject(new BridgeError(result.bridge.code, result.bridge.message));
    }
    for (const { name, message } of batch.messages) {
      for (const listener of listeners[name] ?? []) listener(message);
    }
    for (const error of batch.errors) console.error(`zapp bridge: ${error}`);
  };

  return { shape: exposed, apply };
}

// A value and who hears it change.
class Source {
  value: unknown;
  private listeners = new Set<(value: unknown) => void>();

  constructor(value: unknown) {
    this.value = value;
  }

  subscribe(listener: (value: unknown) => void) {
    this.listeners.add(listener);
    listener(this.value);
    return () => {
      this.listeners.delete(listener);
    };
  }

  protected adopt(value: unknown) {
    this.value = value;
    for (const listener of [...this.listeners]) listener(value);
  }
}

// One signal's page copy. While the page has writes native hasn't acked, it
// keeps its own value; the patch acking the latest write brings native's.
class Mirror extends Source {
  private unacked = 0;

  write(value: unknown, seq: number) {
    this.unacked = seq;
    this.adopt(value);
  }

  patch(patch: Patch) {
    if (this.unacked > 0) {
      if (patch.ack === undefined || patch.ack < this.unacked) return;
      this.unacked = 0;
    }
    if (patch.wire && "value" in patch.wire) this.adopt(patch.wire.value);
  }
}

// One loading value's page copy: its value is a promise for the current load.
// @internal: for the platform modules.
export class AsyncMirror extends Source {
  private settle: ((load: Wire) => void) | undefined;   // while the promise is pending
  private snapshot: string | undefined;

  constructor(load: Wire | null) {
    super(undefined);
    this.start();
    if (load) this.apply(load);
    this.snapshot = encode(load);
  }

  patch(patch: Patch) {
    if (!patch.wire) return;
    // The hello's resend of what the page loaded with keeps its promise, so
    // the page doesn't draw it twice.
    const resent = this.snapshot !== undefined && this.snapshot === encode(patch.wire);
    this.snapshot = undefined;
    if (!resent) this.apply(patch.wire);
  }

  private apply(load: Wire) {
    const settled = !this.settle;
    if (settled) this.start();
    if (!("loading" in load)) {
      this.settle!(load);
      this.settle = undefined;
    }
    if (settled) this.adopt(this.value);
  }

  private start() {
    const promise = new Promise<unknown>((resolve, reject) => {
      this.settle = (load) => {
        // React's `use` reads these fields to draw a settled promise at once,
        // with no fallback first.
        if ("value" in load) {
          resolve(load.value);
          Object.assign(promise, { status: "fulfilled", value: load.value });
        } else if ("failed" in load) {
          const reason = new Error(load.failed);
          reject(reason);
          Object.assign(promise, { status: "rejected", reason });
        }
      };
    });
    promise.catch(() => {});   // a failure nobody awaits isn't an unhandled rejection
    this.value = promise;
  }
}

// For tests: forget the connection, as a new document would.
export function disconnectForTesting() {
  connection = undefined;
}
