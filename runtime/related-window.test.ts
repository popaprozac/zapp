import { afterEach, expect, test } from "bun:test";
import { createRelatedWindow, RelatedWindowEvent, RelatedWindowInvalidatedError, WindowEvent } from "./window-api";
import { createRelatedWindowBinding } from "./related-window";
import { styleDOM } from "./related-window-dom.test";

const keys = [Symbol.for("zapp.bridge"), Symbol.for("zapp.windowId"), Symbol.for("zapp.bootstrapConfig"), "window"];
const original = keys.map(key => Object.getOwnPropertyDescriptor(globalThis, key));
afterEach(() => keys.forEach((key, i) => {
  if (original[i]) Object.defineProperty(globalThis, key, original[i]!);
  else Reflect.deleteProperty(globalThis, key);
}));

function fixture() {
  const dom = styleDOM();
  const calls: string[] = [], childPosts: any[] = [], disposed: Error[] = [];
  const listeners = new Map<string, (value: any) => void>();
  let created = () => {}, invalidated = (_reason: string) => {};
  let observing = false;
  const prepared = { windowId: "related-2", nativeId: 2, documentToken: "18446744073709551615", address: "zapp://app/.zapp/related.html?creation=18446744073709551615" };
  const childBridge = {
    post(message: string) { childPosts.push(JSON.parse(message)); },
    invoke: async (method: string) => { calls.push(`child:${method}`); return { commandId: "" }; },
    on(name: string, listener: (value: any) => void) { listeners.set(name, listener); return () => listeners.delete(name); },
    _dispose(error: Error) { disposed.push(error); listeners.clear(); },
  };
  const child: any = { closed: false, document: dom.document("zapp://app/.zapp/related.html"),
    [Symbol.for("zapp.bridge")]: childBridge, [Symbol.for("zapp.windowId")]: prepared.windowId };
  const owner: any = {
    invoke: async (method: string) => { calls.push(method); return method === "__window:prepare-related" ? prepared : null; },
    _observeRelatedDocument(id: string, token: string, notify: typeof invalidated, ready: typeof created) {
      expect([id, token]).toEqual([prepared.windowId, prepared.documentToken]);
      calls.push("observe"); observing = true; created = ready; invalidated = notify;
      return () => { calls.push("detach"); observing = false; };
    },
    post() { throw new Error("related controls used owner bridge"); },
  };
  const browser: any = { document: dom.document("zapp://app/index.html"), location: { href: "zapp://app/index.html" }, open(address: string) {
    expect(observing).toBe(true); expect(address).toBe(prepared.address);
    calls.push("open"); queueMicrotask(() => created()); return child;
  } };
  (globalThis as any).window = browser;
  (globalThis as any)[keys[0]!] = owner;
  (globalThis as any)[keys[1]!] = "owner";
  (globalThis as any)[keys[2]!] = { permissions: { platform: "macos", active: false, allow: [] } };
  return { owner, browser, child, childBridge, calls, childPosts, listeners, disposed, prepared, dom,
    ready: () => created(), invalidate: (reason = "Closed") => invalidated(reason), isObserving: () => observing };
}

test("public factory observes before open, publishes after activation, and uses the child's bridge", async () => {
  const f = fixture();
  const child = await createRelatedWindow({ title: "Inspector", width: 400 });
  expect(f.calls).toEqual(["__window:prepare-related", "observe", "open", "__window:publish-related"]);
  expect(child.document).toBe(f.child.document);
  expect(Object.getOwnPropertyDescriptor(child, "document")?.writable).toBe(false);
  child.setTitle("Child"); child.focus();
  expect(f.childPosts.map(value => value.m)).toEqual(["setTitle", "focus"]);
  let focused = 0;
  const subscription = child.subscribe(WindowEvent.FOCUS, () => focused++);
  f.listeners.get("window:focus")?.({ windowId: "owner" });
  f.listeners.get("window:focus")?.({ windowId: child.id });
  expect(focused).toBe(1); subscription.unsubscribe();
  await child.showContextMenu([], { x: 10, y: 10 });
  expect(f.calls.at(-1)).toBe("child:__zapp:menu:popup");
  let retired = 0;
  child.subscribe(RelatedWindowEvent.INVALIDATED, () => retired++);
  f.invalidate(); expect(retired).toBe(0);
  expect(() => child.focus()).toThrow(RelatedWindowInvalidatedError);
  expect(() => child.subscribe(WindowEvent.FOCUS, () => {})).toThrow(RelatedWindowInvalidatedError);
  await expect(child.showContextMenu([], { x: 1, y: 1 })).rejects.toBeInstanceOf(RelatedWindowInvalidatedError);
  await Promise.resolve(); expect(retired).toBe(1);
  child.subscribe(RelatedWindowEvent.INVALIDATED, () => retired++);
  await Promise.resolve(); expect(retired).toBe(2);
  expect(f.disposed).toHaveLength(1);
  expect(f.dom.observers()).toBe(0);
});

test("related file drops are explicit, validated, and received through the child's bridge", async () => {
  const f = fixture(), invoke = f.owner.invoke;
  let sent: any;
  f.owner.invoke = async (method: string, args: unknown) => {
    if (method === "__window:prepare-related") sent = args;
    return invoke(method);
  };
  await createRelatedWindow();
  expect(sent.fileDrop).toBe(false);
  f.invalidate();
  const child = await createRelatedWindow({ fileDrop: true });
  expect(sent.fileDrop).toBe(true);
  const received: unknown[] = [];
  const subscription = child.subscribe(WindowEvent.FILES_DROPPED, event => received.push(event));
  const payload = { windowId: child.id, paths: ["/selected/note.txt"], position: { x: 10, y: 20 } };
  f.listeners.get("window:files-dropped")?.({ ...payload, windowId: "owner" });
  f.listeners.get("window:files-dropped")?.(payload);
  expect(received).toEqual([payload]);
  subscription.unsubscribe();
  expect(f.listeners.has("window:files-dropped")).toBe(false);
  const before = f.calls.length;
  for (const fileDrop of [null, 1, "true", {}]) {
    await expect(createRelatedWindow({ fileDrop } as any)).rejects.toBeInstanceOf(TypeError);
  }
  expect(f.calls).toHaveLength(before);
  f.invalidate();
});

test("native rejection of related file-drop authority never opens a document", async () => {
  const f = fixture();
  f.owner.invoke = async () => { throw new Error("File drops are not allowed by this window family's native policy."); };
  await expect(createRelatedWindow({ fileDrop: true })).rejects.toThrow("native policy");
  expect(f.calls).not.toContain("open");
  expect(f.isObserving()).toBe(false);
});

test("blocked opening awaits rollback and detaches its observer before rejection", async () => {
  const f = fixture(); f.browser.open = () => null;
  let release!: () => void;
  const invoke = f.owner.invoke;
  f.owner.invoke = async (method: string) => {
    const value = await invoke(method);
    if (method === "__window:abort-related") await new Promise<void>(resolve => release = resolve);
    return value;
  };
  let settled = false;
  const pending = createRelatedWindow().catch(error => { settled = true; return error; });
  for (let i = 0; i < 8; i++) await Promise.resolve();
  expect(f.calls).toContain("__window:abort-related"); expect(settled).toBe(false); expect(f.isObserving()).toBe(false);
  release(); expect((await pending).code).toBe("WINDOW_ERROR");
});

test("related size limits and queries preserve the child document bridge and lifetime", async () => {
  const f = fixture(), invoke = f.owner.invoke;
  let sent: any;
  f.owner.invoke = async (method: string, args: unknown) => {
    if (method === "__window:prepare-related") sent = args;
    return invoke(method);
  };
  const handle = await createRelatedWindow({ minWidth: 200, maxHeight: 700 });
  expect(sent.minWidth).toBe(200); expect(sent.maxHeight).toBe(700);
  f.childBridge.invoke = async (method: string) => {
    f.calls.push(`child:${method}`);
    return { width: 400, height: 500 } as any;
  };
  await handle.setSize({ width: 400, height: 500 });
  expect(await handle.getSize()).toEqual({ width: 400, height: 500 });
  expect(f.calls.slice(-2)).toEqual(["child:__window:set-size", "child:__window:get-size"]);
  f.invalidate();
  await expect(handle.getSize()).rejects.toBeInstanceOf(RelatedWindowInvalidatedError);
  await expect(handle.setSize({ width: 400, height: 500 })).rejects.toBeInstanceOf(RelatedWindowInvalidatedError);
  const before = f.calls.length;
  await expect(createRelatedWindow({ minWidth: 900, maxWidth: 100 })).rejects.toBeInstanceOf(TypeError);
  expect(f.calls).toHaveLength(before);
});

test("related positioning stays bound to the child document and expires with it", async () => {
  const f = fixture();
  const handle = await createRelatedWindow();
  f.childBridge.invoke = async (method: string) => {
    f.calls.push(`child:${method}`);
    return { x: -80.5, y: 130.25 } as any;
  };
  await handle.setPosition({ x: -80.5, y: 130.25 });
  expect(await handle.getPosition()).toEqual({ x: -80.5, y: 130.25 });
  await handle.center();
  expect(f.calls.slice(-3)).toEqual(["child:__window:set-position", "child:__window:get-position", "child:__window:center"]);
  f.invalidate();
  await expect(handle.getPosition()).rejects.toBeInstanceOf(RelatedWindowInvalidatedError);
  await expect(handle.setPosition({ x: 0, y: 0 })).rejects.toBeInstanceOf(RelatedWindowInvalidatedError);
  await expect(handle.center()).rejects.toBeInstanceOf(RelatedWindowInvalidatedError);
});

test("related snapshots use the child's bridge and reject after document retirement", async () => {
  const f = fixture();
  const handle = await createRelatedWindow();
  f.childBridge.invoke = async (method: string) => {
    f.calls.push(`child:${method}`);
    return (method === "__window:get-display" ? null : { x: -80.5, y: 130.25, width: 440, height: 640 }) as any;
  };
  expect(await handle.getBounds()).toEqual({ x: -80.5, y: 130.25, width: 440, height: 640 });
  expect(await handle.getDisplay()).toBeNull();
  expect(f.calls.slice(-2)).toEqual(["child:__window:get-bounds", "child:__window:get-display"]);
  f.invalidate();
  const before = f.calls.length;
  await expect(handle.getBounds()).rejects.toBeInstanceOf(RelatedWindowInvalidatedError);
  await expect(handle.getDisplay()).rejects.toBeInstanceOf(RelatedWindowInvalidatedError);
  expect(f.calls).toHaveLength(before);
});

test("related window policies are checked and carried independently to native preparation", async () => {
  const f = fixture(), invoke = f.owner.invoke;
  let sent: any;
  f.owner.invoke = async (method: string, args: any) => {
    if (method === "__window:prepare-related") sent = args;
    return invoke(method);
  };
  await createRelatedWindow({ resizable: false, maximizable: true, fullscreenable: false });
  expect([sent.resizable, sent.maximizable, sent.fullscreenable]).toEqual([false, true, false]);
  const before = f.calls.length;
  for (const key of ["resizable", "maximizable", "fullscreenable"]) {
    await expect(createRelatedWindow({ [key]: "false" } as any)).rejects.toBeInstanceOf(TypeError);
    await expect(createRelatedWindow({ [key]: null } as any)).rejects.toBeInstanceOf(TypeError);
  }
  expect(f.calls.length).toBe(before);
});

test("related titlebar options are child-local, checked, and snapshotted before preparation", async () => {
  const f = fixture(), invoke = f.owner.invoke;
  const titleBar = { style: "hiddenInset" as const, titleVisible: false };
  let sent: any;
  f.owner.invoke = async (method: string, args: unknown) => {
    if (method === "__window:prepare-related") { sent = args; titleBar.titleVisible = true; }
    return invoke(method);
  };
  await createRelatedWindow({ titleBar });
  expect(sent.titleBar).toEqual({ style: "hiddenInset", titleVisible: false });
  f.invalidate();
  const before = f.calls.length;
  await expect(createRelatedWindow({ titleBar: { titleVisibile: false } as any })).rejects.toBeInstanceOf(TypeError);
  await expect(createRelatedWindow({ titleBar: { style: "frameless" } as any })).rejects.toBeInstanceOf(TypeError);
  expect(f.calls).toHaveLength(before);
});

test("retirement before or during publication never exposes a handle", async () => {
  for (const phase of ["open", "publish"] as const) {
    const f = fixture();
    if (phase === "open") f.browser.open = () => { f.invalidate(); f.ready(); return f.child; };
    else {
      const invoke = f.owner.invoke;
      f.owner.invoke = async (method: string) => { const value = await invoke(method); if (method === "__window:publish-related") f.invalidate(); return value; };
    }
    await expect(createRelatedWindow()).rejects.toBeInstanceOf(RelatedWindowInvalidatedError);
    expect(f.calls.at(-1)).toBe("__window:abort-related"); expect(f.isObserving()).toBe(false);
  }
});

test("malformed shell/bridge fails closed and rolls back", async () => {
  for (const failure of ["origin", "path", "bridge", "document"] as const) {
    const f = fixture();
    if (failure === "origin") f.prepared.address = "zapp://other/.zapp/related.html?creation=1";
    if (failure === "path") f.prepared.address = "zapp://app/entry.js";
    if (failure === "bridge") f.child[Symbol.for("zapp.bridge")] = f.owner;
    if (failure === "document") f.child.document.body = null;
    await expect(createRelatedWindow()).rejects.toMatchObject({ code: "WINDOW_ERROR" });
    expect(f.calls.at(-1)).toBe("__window:abort-related");
  }
});

test("unapproved options and invalid dimensions do not allocate native resources", async () => {
  for (const options of [{ url: "/other" }, { inject: ["base"] }, { stateKey: "notes.main" }, { width: 0 }, { width: 1.5 }, { height: Infinity }, { title: 2 },
    { styles: "inherit" }, { visible: 0 }, { theme: null }, { theme: { attributes: ["onclick"] } },
    { theme: { attributes: ["id"] } }, { theme: { classes: ["two tokens"] } }, { theme: { variables: ["color"] } }]) {
    const f = fixture(); await expect(createRelatedWindow(options as any)).rejects.toBeInstanceOf(TypeError);
    expect(f.calls).toHaveLength(0);
  }
});

test("styles and snapshotted theme precede publication; only native options cross the bridge", async () => {
  const f = fixture();
  const style = f.browser.document.createElement("style"); style.textContent = "main{color:red}";
  f.browser.document.head.append(style);
  f.browser.document.documentElement.setAttribute("data-theme", "dark");
  const theme = { attributes: ["data-theme"] };
  const invoke = f.owner.invoke;
  f.owner.invoke = async (method: string, options: any) => {
    if (method === "__window:prepare-related") {
      expect(options.visible).toBe(false); expect(options.styles).toBeUndefined(); expect(options.theme).toBeUndefined();
      theme.attributes[0] = "data-other";
    }
    if (method === "__window:publish-related") {
      expect(f.child.document.head.querySelectorAll("style")).toHaveLength(1);
      expect(f.child.document.documentElement.getAttribute("data-theme")).toBe("dark");
    }
    return invoke(method);
  };
  const child = await createRelatedWindow({ visible: false, theme });
  child.show(); expect(f.childPosts.at(-1).m).toBe("show");
  f.invalidate(); expect(f.dom.observers()).toBe(0);
  expect(f.child.document.head.children).toHaveLength(0);
});

test("independent styles do not attach an observer or require supported owner CSS", async () => {
  const f = fixture();
  const style = f.browser.document.createElement("style"); style.textContent = 'main{background:image("unsupported")}';
  f.browser.document.head.append(style);
  await createRelatedWindow({ styles: "independent" });
  expect(f.dom.observers()).toBe(0); f.invalidate();
});

test("independent styles can still select a live theme without copying sheets", async () => {
  const f = fixture();
  const style = f.browser.document.createElement("style"); style.textContent = 'main{background:image("unsupported")}';
  f.browser.document.head.append(style);
  f.browser.document.documentElement.setAttribute("data-theme", "dark");
  await createRelatedWindow({ styles: "independent", theme: { attributes: ["data-theme"] } });
  expect(f.child.document.head.querySelectorAll("style")).toHaveLength(0);
  expect(f.child.document.documentElement.getAttribute("data-theme")).toBe("dark");
  expect(f.dom.observers()).toBe(1);
  f.browser.document.documentElement.setAttribute("data-theme", "light"); f.dom.flush();
  expect(f.child.document.documentElement.getAttribute("data-theme")).toBe("light");
  f.invalidate(); expect(f.dom.observers()).toBe(0);
});

test("theme setup failure also releases already-attached shared styles", async () => {
  const f = fixture();
  const style = f.browser.document.createElement("style"); style.textContent = "main{color:red}";
  f.browser.document.head.append(style);
  f.browser.document.documentElement.style.setProperty("--art", 'image("unsupported")');
  await expect(createRelatedWindow({ theme: { variables: ["--art"] } })).rejects.toMatchObject({ code: "WINDOW_ERROR" });
  expect(f.calls).not.toContain("__window:publish-related");
  expect(f.calls.at(-1)).toBe("__window:abort-related");
  expect(f.child.document.head.children).toHaveLength(0); expect(f.dom.observers()).toBe(0);
});

test("styling setup failure rolls back without publication or observer retention", async () => {
  const f = fixture();
  const style = f.browser.document.createElement("style"); style.textContent = 'main{background:image("unsupported")}';
  f.browser.document.head.append(style);
  await expect(createRelatedWindow()).rejects.toMatchObject({ code: "WINDOW_ERROR" });
  expect(f.calls).not.toContain("__window:publish-related");
  expect(f.calls.at(-1)).toBe("__window:abort-related"); expect(f.dom.observers()).toBe(0);
});

test("missing activation is bounded and awaits native rollback", async () => {
  const f = fixture(); f.browser.open = () => f.child;
  await expect(createRelatedWindowBinding({}, 1)).rejects.toMatchObject({ code: "WINDOW_ERROR" });
  expect(f.calls.at(-1)).toBe("__window:abort-related"); expect(f.isObserving()).toBe(false);
});
