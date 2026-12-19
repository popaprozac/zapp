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

export type BridgeErrorCode = "absent" | "bad-input" | "unknown" | "encode" | "cancelled";

// The bridge refused or could not carry a call.
export class BridgeError extends Error {
  constructor(readonly code: BridgeErrorCode, message: string) {
    super(message);
    this.name = "BridgeError";
  }
}

// The command ran and threw its typed error.
export class CommandError<E = unknown> extends Error {
  constructor(readonly command: string, readonly error: E) {
    super(`command ${command} failed`);
    this.name = "CommandError";
  }
}

interface Shape {
  name: string;
  signals: Record<string, { writable: boolean; wire: { value: unknown } | null }>;
  commands: string[];
  channels: Record<string, { listen: boolean; post: boolean }>;
}

interface Patch {
  name: string;
  ack?: number;
  wire?: { value: unknown };
}

type Result = { ok: { value: unknown } } | { error: { value: unknown } } | { bridge: { code: BridgeErrorCode; message: string } };

interface Batch {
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

let connection: { name: string; bridge: BridgeShape } | undefined;

export function connect<N extends keyof Bridges & string>(name: N): Bridges[N];
export function connect(name: UnlistedName): BridgeShape;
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
    const text = body === undefined ? JSON.stringify(header) : `${JSON.stringify(header)}\n${JSON.stringify(body)}`;
    if (busy) {
      queued.push(text);
      return;
    }
    busy = true;
    queueMicrotask(flush);
    handler.postMessage(text);
  };
  const bridge = build(injected.bridge, send);
  injected.b = bridge.apply;
  connection = { name, bridge: bridge.shape };
  send({ kind: "hello" });
  return bridge.shape;
}

function build(shape: Shape, send: (header: object, body?: unknown) => void) {
  const signals: Record<string, Mirror> = {};
  const exposed: BridgeShape = { signals: {}, commands: {}, channels: {} };
  let seq = 0;
  for (const [name, entry] of Object.entries(shape.signals)) {
    const mirror = new Mirror(entry.wire?.value);
    signals[name] = mirror;
    const signal: ZSignal<unknown> & Partial<ZWritableSignal<unknown>> = {
      get: () => mirror.value,
      subscribe: (listener) => mirror.subscribe(listener),
    };
    if (entry.writable) {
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

// One signal's page copy. While the page has writes native hasn't acked, it
// keeps its own value; the patch acking the latest write brings native's.
class Mirror {
  private listeners = new Set<(value: unknown) => void>();
  private unacked = 0;

  constructor(public value: unknown) {}

  subscribe(listener: (value: unknown) => void) {
    this.listeners.add(listener);
    listener(this.value);
    return () => {
      this.listeners.delete(listener);
    };
  }

  write(value: unknown, seq: number) {
    this.unacked = seq;
    this.adopt(value);
  }

  patch(patch: Patch) {
    if (this.unacked > 0) {
      if (patch.ack === undefined || patch.ack < this.unacked) return;
      this.unacked = 0;
    }
    if (patch.wire) this.adopt(patch.wire.value);
  }

  private adopt(value: unknown) {
    this.value = value;
    for (const listener of [...this.listeners]) listener(value);
  }
}

// For tests: forget the connection, as a new document would.
export function disconnectForTesting() {
  connection = undefined;
}
