import { afterAll, afterEach, beforeAll, describe, expect, spyOn, test } from "bun:test";
import { GlobalRegistrator } from "@happy-dom/global-registrator";
import { createEffect, createRoot, flush, isPending } from "solid-js";
import { effectScope, watchSyncEffect, type Ref } from "vue";
import { BridgeError, CommandError, connect, disconnectForTesting, type ZAsyncSignal, type ZSignal, type ZWritableSignal } from "../src/index.ts";
import { useSignal as useReactSignal } from "../src/react.ts";
import type { Setter } from "../src/setter.ts";
import { useSignal as useSolidSignal } from "../src/solid.ts";
import { useAsync, useSignal } from "../src/vue.ts";

const scope = globalThis as Record<string, unknown>;

// What native injects at document start, and a message handler that records.
function page(shape: object) {
  const sent: string[] = [];
  scope.__zapp = { bridge: shape, b() {} };
  scope.webkit = { messageHandlers: { zapp: { postMessage: (text: string) => sent.push(...text.split("\x1e")) } } };
  return sent;
}

// Native's next tick.
function deliver(batch: object) {
  (scope.__zapp as { b(batch: object): void }).b({ patches: [], results: [], messages: [], errors: [], ...batch });
}

const editor = {
  name: "editor",
  signals: {
    title: { writable: true, wire: { value: "Draft" } },
    count: { writable: false, wire: { value: 2 } },
  },
  commands: ["save"],
  channels: { presence: { listen: true, post: true }, status: { listen: true, post: false } },
};

afterEach(() => {
  disconnectForTesting();
  delete scope.__zapp;
  delete scope.webkit;
});

describe("connect", () => {
  test("reads the snapshot synchronously and says hello", async () => {
    const sent = page(editor);
    const zapp = connect("editor");
    expect(zapp.signals.title.get()).toBe("Draft");
    expect(zapp.signals.count.get()).toBe(2);
    expect(zapp.signals.count.set).toBeUndefined();
    await Promise.resolve();   // later messages go at the microtask
    expect(sent).toEqual([`{"kind":"hello"}`]);
    expect(connect("editor")).toBe(zapp);
  });

  test("refuses a page without that bridge", () => {
    expect(() => connect("editor")).toThrow(BridgeError);
    page(editor);
    expect(() => connect("preview")).toThrow(`this page's bridge is "editor", not "preview"`);
  });
});

describe("bytes", () => {
  const photos = {
    name: "photos",
    signals: { cover: { writable: true, wire: { value: { name: "a", data: { zappBytes: "TWFu" } } } } },
    commands: ["thumbnail"],
    channels: {},
  };
  const man = new Uint8Array([77, 97, 110]);

  test("are a Uint8Array in a signal, a call and its answer", async () => {
    const sent = page(photos);
    const zapp = connect("photos");
    expect(zapp.signals.cover!.get()).toEqual({ name: "a", data: man });
    const asked = zapp.commands.thumbnail!({ size: null, pictures: [man] });
    await Promise.resolve();
    expect(sent[1]).toBe(`{"kind":"call","name":"thumbnail","id":1}\n{"value":{"size":null,"pictures":[{"zappBytes":"TWFu"}]}}`);
    deliver({ bytes: true, results: [{ id: 1, result: { ok: { value: { zappBytes: "TWE=" } } } }] });
    expect(await asked).toEqual(new Uint8Array([77, 97]));
  });

  test("leave Uint8Array as it was", () => {
    page(photos);
    connect("photos").signals.cover!.set!({ name: "b", data: man });
    expect("toJSON" in man).toBe(false);
    expect(JSON.stringify(man)).toBe(`{"0":77,"1":97,"2":110}`);
  });

  test("cross without the engine's own base64", async () => {
    const proto = Uint8Array.prototype as any;
    const own = Uint8Array as any;
    const kept = [Object.getOwnPropertyDescriptor(proto, "toBase64"), Object.getOwnPropertyDescriptor(own, "fromBase64")];
    delete proto.toBase64;
    delete own.fromBase64;
    try {
      const sent = page(photos);
      const zapp = connect("photos");
      const large = Uint8Array.from({ length: 70000 }, (_, index) => index * 7);
      zapp.commands.thumbnail!(large);
      await Promise.resolve();
      const text = JSON.parse(sent[1]!.split("\n")[1]!).value.zappBytes;
      expect(text).toBe(Buffer.from(large).toString("base64"));
      deliver({ bytes: true, patches: [{ name: "cover", wire: { value: { zappBytes: text } } }] });
      expect(zapp.signals.cover!.get()).toEqual(large);
    } finally {
      if (kept[0]) Object.defineProperty(proto, "toBase64", kept[0]);
      if (kept[1]) Object.defineProperty(own, "fromBase64", kept[1]);
    }
  });
});

describe("signals", () => {
  test("a set shows at once and native's value wins once acked", async () => {
    const sent = page(editor);
    const title = connect("editor").signals.title;
    const seen: unknown[] = [];
    title.subscribe((value) => seen.push(value));
    title.set!("Mine");
    expect(title.get()).toBe("Mine");
    await Promise.resolve();   // later messages go at the microtask
    expect(sent[1]).toBe(`{"kind":"set","name":"title","seq":1}\n{"value":"Mine"}`);
    // Another page's value, flushed before native saw this write: kept local.
    deliver({ patches: [{ name: "title", wire: { value: "Theirs" } }] });
    expect(title.get()).toBe("Mine");
    // The ack carries the value after the flush; native wins.
    deliver({ patches: [{ name: "title", ack: 1, wire: { value: "Final" } }] });
    expect(title.get()).toBe("Final");
    deliver({ patches: [{ name: "title", wire: { value: "Later" } }] });
    expect(seen).toEqual(["Draft", "Mine", "Final", "Later"]);
  });

  test("an ack for an older write keeps the newer local value", () => {
    page(editor);
    const title = connect("editor").signals.title;
    title.set!("a");
    title.set!("ab");
    deliver({ patches: [{ name: "title", ack: 1, wire: { value: "a" } }] });
    expect(title.get()).toBe("ab");
    deliver({ patches: [{ name: "title", ack: 2, wire: { value: "ab" } }] });
    expect(title.get()).toBe("ab");
  });

  test("subscribe calls at once with the current value; unsubscribe stops it", () => {
    page(editor);
    const count = connect("editor").signals.count;
    const seen: unknown[] = [];
    const stop = count.subscribe((value) => seen.push(value));
    deliver({ patches: [{ name: "count", wire: { value: 3 } }] });
    stop();
    deliver({ patches: [{ name: "count", wire: { value: 4 } }] });
    expect(seen).toEqual([2, 3]);
    expect(count.get()).toBe(4);
  });
});

// A bridge with one value Z may still be loading, in the state it starts in.
function loadingPage(wire: object) {
  page({ name: "editor", signals: { notes: { writable: false, loads: true, wire } }, commands: [], channels: {} });
  return connect("editor").signals.notes as ZAsyncSignal<string>;
}
const load = (wire: object) => deliver({ patches: [{ name: "notes", wire }] });
const tick = () => new Promise((resolve) => setTimeout(resolve, 0));

describe("a value Z may still be loading", () => {
  test("is a promise for each load, resolved or rejected with Z's reason", async () => {
    const notes = loadingPage({ loading: true });
    const seen: Promise<string>[] = [];
    notes.subscribe((promise) => seen.push(promise));
    const first = notes.get();
    load({ loading: true });   // the hello's resend, or a load that started over
    expect(notes.get()).toBe(first);
    load({ value: "A" });
    expect(await first).toBe("A");
    expect(notes.get()).toBe(first);
    load({ loading: true });
    const second = notes.get();
    expect(second).not.toBe(first);
    load({ failed: "offline" });
    const error = await second.catch((error) => error);
    expect(error).toBeInstanceOf(Error);
    expect(error.message).toBe("offline");
    load({ value: "B" });      // ready again with no loading in between
    expect(await notes.get()).toBe("B");
    expect(seen).toEqual([first, second, notes.get()]);
  });

  test("the hello's resend keeps the snapshot's promise; the same value later is a new load", async () => {
    const notes = loadingPage({ value: "A" });
    const first = notes.get();
    load({ value: "A" });
    expect(notes.get()).toBe(first);
    expect(await first).toBe("A");
    load({ value: "A" });
    expect(notes.get()).not.toBe(first);
  });

  test("a failure nobody awaits isn't an unhandled rejection", async () => {
    const unhandled: unknown[] = [];
    const listener = (reason: unknown) => unhandled.push(reason);
    process.on("unhandledRejection", listener);
    loadingPage({ failed: "offline" });
    await tick();
    process.off("unhandledRejection", listener);
    expect(unhandled).toEqual([]);
  });

  test("Vue's useAsync keeps the last value while it loads again, and ignores a load that was replaced", async () => {
    const notes = loadingPage({ loading: true });
    const vueScope = effectScope();
    const { data, error, loading } = vueScope.run(() => useAsync(notes))!;
    const shown = () => [data.value, error.value?.message, loading.value];
    expect(shown()).toEqual([undefined, undefined, true]);
    load({ value: "A" });
    await tick();
    expect(shown()).toEqual(["A", undefined, false]);
    load({ loading: true });
    expect(shown()).toEqual(["A", undefined, true]);
    load({ failed: "offline" });
    await tick();
    expect(shown()).toEqual(["A", "offline", false]);
    load({ value: "B" });
    load({ loading: true });   // before B's promise is heard
    await tick();
    expect(shown()).toEqual(["A", "offline", true]);
    load({ value: "C" });
    await tick();
    expect(shown()).toEqual(["C", undefined, false]);
    vueScope.stop();
    load({ value: "D" });
    await tick();
    expect(data.value).toBe("C");
  });

  test("a Solid accessor reads the value, pending while it loads again, and throws the failure", async () => {
    const notes = loadingPage({ loading: true });
    const { state, signal } = watched(notes);
    const seen: unknown[] = [];
    let pending: () => boolean = () => false;
    const dispose = createRoot((dispose) => {
      const [value] = useSolidSignal(signal as ZAsyncSignal<string>);
      pending = () => isPending(value);
      createEffect(value, {
        effect: (current) => void seen.push(current),
        error: (error) => void seen.push(`failed: ${(error as Error).message}`),
      });
      return dispose;
    });
    const settle = async () => {
      await tick();
      flush();
      await tick();
    };
    await settle();
    expect(seen).toEqual([]);
    load({ value: "A" });
    await settle();
    expect(seen).toEqual(["A"]);
    expect(pending()).toBe(false);
    load({ loading: true });
    await settle();
    expect(seen).toEqual(["A"]);
    expect(pending()).toBe(true);
    load({ failed: "offline" });
    await settle();
    expect(seen).toEqual(["A", "failed: offline"]);
    load({ value: "B" });
    await settle();
    expect(seen).toEqual(["A", "failed: offline", "B"]);
    dispose();
    expect(state.listening).toBe(0);
  });
});

describe("commands", () => {
  test("resolve with the result or reject with the typed or bridge error", async () => {
    const sent = page(editor);
    const save = connect("editor").commands.save;
    const ok = save({ title: "t" });
    const failed = save({ title: "" });
    const refused = save(3);
    await Promise.resolve();   // later messages go at the microtask
    expect(sent.slice(1)).toEqual([
      `{"kind":"call","name":"save","id":1}\n{"value":{"title":"t"}}`,
      `{"kind":"call","name":"save","id":2}\n{"value":{"title":""}}`,
      `{"kind":"call","name":"save","id":3}\n{"value":3}`,
    ]);
    deliver({
      results: [
        { id: 1, result: { ok: { value: 7 } } },
        { id: 2, result: { error: { value: { reason: "empty title" } } } },
        { id: 3, result: { bridge: { code: "bad-input", message: "expected JSON object" } } },
      ],
    });
    expect(await ok).toBe(7);
    const typed = (await failed.catch((error) => error)) as CommandError;
    expect(typed).toBeInstanceOf(CommandError);
    expect(typed.error).toEqual({ reason: "empty title" });
    const bridge = (await refused.catch((error) => error)) as BridgeError;
    expect(bridge).toBeInstanceOf(BridgeError);
    expect(bridge.code).toBe("bad-input");
  });

  test("a call too large for the bridge rejects, and says so", async () => {
    page(editor);
    const call = connect("editor").commands.save({ title: "long" });
    deliver({ results: [{ id: 1, result: { bridge: { code: "too-large", message: "the input of save is 9000000 bytes" } } }] });
    const error = (await call.catch((error) => error)) as BridgeError;
    expect(error).toBeInstanceOf(BridgeError);
    expect(error.code).toBe("too-large");
  });

  test("abort rejects at once, tells native to cancel, and ignores the late result", async () => {
    const sent = page(editor);
    const save = connect("editor").commands.save;
    const controller = new AbortController();
    const call = save({ title: "t" }, { signal: controller.signal });
    controller.abort();
    controller.abort();
    const error = (await call.catch((error) => error)) as BridgeError;
    expect(error.code).toBe("cancelled");
    await Promise.resolve();
    expect(sent.filter((text) => text.startsWith('{"kind":"cancel"'))).toEqual(['{"kind":"cancel","id":1}']);
    deliver({ results: [{ id: 1, result: { ok: { value: 7 } } }] });
  });
});

describe("channels", () => {
  test("listeners hear messages; posts go out bare; access follows the bridge", async () => {
    const sent = page(editor);
    const { presence, status } = connect("editor").channels;
    const heard: unknown[] = [];
    const stop = presence.listen!((message) => heard.push(message));
    deliver({ messages: [{ name: "presence", message: { line: 3, column: 7 } }] });
    stop();
    deliver({ messages: [{ name: "presence", message: { line: 4, column: 0 } }] });
    expect(heard).toEqual([{ line: 3, column: 7 }]);
    presence.post!({ line: 1, column: 1 });
    await Promise.resolve();   // later messages go at the microtask
    expect(sent[1]).toBe(`{"kind":"post","name":"presence"}\n{"line":1,"column":1}`);
    expect(status.post).toBeUndefined();
  });
});

test("native's errors go to the console", () => {
  page(editor);
  connect("editor");
  const logged = spyOn(console, "error").mockImplementation(() => {});
  deliver({ errors: ["signal count is read-only"] });
  expect(logged).toHaveBeenCalledWith("zapp bridge: signal count is read-only");
  logged.mockRestore();
});

test("a task's first message goes at once; the rest go as one post at its microtask", async () => {
  page(editor);
  const posts: string[] = [];
  scope.webkit = { messageHandlers: { zapp: { postMessage: (text: string) => posts.push(text) } } };
  const bridge = connect("editor");
  bridge.signals.title.set!("a");
  bridge.channels.presence.post!({ line: 1 });
  expect(posts).toEqual([`{"kind":"hello"}`]);
  await Promise.resolve();
  expect(posts).toEqual([
    `{"kind":"hello"}`,
    `{"kind":"set","name":"title","seq":1}\n{"value":"a"}\x1e{"kind":"post","name":"presence"}\n{"line":1}`,
  ]);
  bridge.signals.title.set!("b");   // a later task's first message goes at once again
  expect(posts[2]).toBe(`{"kind":"set","name":"title","seq":2}\n{"value":"b"}`);
});

test("a Vue ref follows its signal, sets a writable one, and stops listening with its scope", () => {
  page(editor);
  const { title, count } = connect("editor").signals;
  let listening = 0;
  const watched = {
    ...(title as ZWritableSignal<unknown>),
    subscribe(listener: (value: unknown) => void) {
      listening += 1;
      const stop = title.subscribe(listener);
      return () => {
        listening -= 1;
        stop();
      };
    },
  };
  const seen: unknown[] = [];
  const vueScope = effectScope();
  const ref = vueScope.run(() => {
    const ref = useSignal(watched);
    watchSyncEffect(() => seen.push(ref.value));
    return ref;
  })!;
  deliver({ patches: [{ name: "title", wire: { value: "Native" } }] });
  ref.value = "Page";
  expect(title.get()).toBe("Page");
  expect(seen).toEqual(["Draft", "Native", "Page"]);
  expect(listening).toBe(1);
  vueScope.stop();
  expect(listening).toBe(0);
  const readOnly = useSignal(count) as Ref<unknown>;
  expect(readOnly.value).toBe(2);
  expect(() => (readOnly.value = 5)).toThrow("this signal is read-only");
});

// The signal, counting its live subscriptions. subscribe stays one function,
// as React wants.
function watched(signal: ZSignal<unknown>) {
  const state = { listening: 0 };
  const subscribe = (listener: (value: unknown) => void) => {
    state.listening += 1;
    const stop = signal.subscribe(listener);
    return () => {
      state.listening -= 1;
      stop();
    };
  };
  return { state, signal: { ...(signal as ZWritableSignal<unknown>), subscribe } };
}

describe("React", () => {
  let react: typeof import("react");
  let dom: typeof import("react-dom/client");
  beforeAll(async () => {
    GlobalRegistrator.register();
    scope.IS_REACT_ACT_ENVIRONMENT = true;
    react = await import("react");
    dom = await import("react-dom/client");
  });
  afterAll(async () => {
    delete scope.IS_REACT_ACT_ENVIRONMENT;
    await GlobalRegistrator.unregister();
  });

  test("useSignal renders the value, sets a writable one, and stops listening on unmount", async () => {
    page(editor);
    const { title, count } = connect("editor").signals;
    const { state, signal } = watched(title);
    const shown: unknown[] = [];
    const setters = new Set<Setter<unknown>>();
    let setCount: Setter<unknown> = () => {};
    function Editor() {
      const [value, set] = useReactSignal(signal);
      const [total, setTotal] = useReactSignal(count) as unknown as [unknown, Setter<unknown>];
      shown.push([value, total]);
      setters.add(set);
      setCount = setTotal;
      return null;
    }
    const root = dom.createRoot(document.createElement("div"));
    await react.act(() => root.render(react.createElement(Editor)));
    expect(shown.at(-1)).toEqual(["Draft", 2]);
    await react.act(() => deliver({ patches: [{ name: "title", wire: { value: "Native" } }] }));
    expect(shown.at(-1)).toEqual(["Native", 2]);
    await react.act(() => [...setters][0]((current) => `${current}!`));
    expect(title.get()).toBe("Native!");
    expect(shown.at(-1)).toEqual(["Native!", 2]);
    expect(setters.size).toBe(1);
    expect(state.listening).toBe(1);
    expect(() => setCount(5)).toThrow("this signal is read-only");
    await react.act(() => root.unmount());
    expect(state.listening).toBe(0);
  });

  test("use reads a value Z loads: the fallback while it's pending, never for one that's ready", async () => {
    const { createElement, Suspense, use } = react;
    const show = async (wire: object) => {
      const notes = loadingPage(wire);
      const shown: string[] = [];
      const Fallback = () => (shown.push("loading"), "loading");
      const Notes = () => {
        const text = use(useReactSignal(notes)[0]);
        shown.push(text);
        return text;
      };
      const root = dom.createRoot(document.createElement("div"));
      await react.act(async () => root.render(createElement(Suspense, { fallback: createElement(Fallback) }, createElement(Notes))));
      return { root, shown };
    };
    const ready = await show({ value: "A" });
    expect(ready.shown).toEqual(["A"]);
    await react.act(async () => load({ value: "B" }));
    expect(ready.shown).not.toContain("loading");
    expect(ready.shown.at(-1)).toBe("B");
    await react.act(async () => ready.root.unmount());
    disconnectForTesting();
    const waiting = await show({ loading: true });
    expect(waiting.shown).toEqual(["loading"]);
    await react.act(async () => load({ value: "A" }));
    expect(waiting.shown.at(-1)).toBe("A");
    await react.act(async () => waiting.root.unmount());
  });
});

// Needs bun test --conditions=browser: Solid's server build runs no effects.
test("a Solid accessor follows its signal a tick later, sets a writable one, and stops listening with its owner", async () => {
  page(editor);
  const { title, count } = connect("editor").signals;
  const { state, signal } = watched(title);
  const seen: unknown[] = [];
  let setTitle: Setter<unknown> = () => {};
  let setCount: Setter<unknown> = () => {};
  const dispose = createRoot((dispose) => {
    const [value, set] = useSolidSignal(signal);
    setTitle = set;
    setCount = (useSolidSignal(count) as unknown as [unknown, Setter<unknown>])[1];
    createEffect(value, (current) => {
      seen.push(current);
    });
    return dispose;
  });
  flush();
  expect(seen).toEqual(["Draft"]);
  deliver({ patches: [{ name: "title", wire: { value: "Native" } }] });
  await tick();
  flush();
  expect(seen).toEqual(["Draft", "Native"]);
  setTitle((current) => `${current}!`);
  expect(title.get()).toBe("Native!");
  await tick();
  flush();
  expect(seen).toEqual(["Draft", "Native", "Native!"]);
  expect(state.listening).toBe(1);
  dispose();
  expect(state.listening).toBe(0);
  expect(() => setCount(5)).toThrow("this signal is read-only");
});
