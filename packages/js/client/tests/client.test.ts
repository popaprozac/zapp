import { afterEach, describe, expect, spyOn, test } from "bun:test";
import { effectScope, watchSyncEffect, type Ref } from "vue";
import { BridgeError, CommandError, connect, disconnectForTesting, type ZWritableSignal } from "../src/index.ts";
import { useSignal } from "../src/vue.ts";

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
