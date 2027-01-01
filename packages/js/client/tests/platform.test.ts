import { afterEach, expect, test } from "bun:test";
import { BridgeError, CommandError, disconnectForTesting } from "../src/index.ts";
import { readText, writeText } from "../src/clipboard.ts";
import { message, openFile } from "../src/dialog.ts";
import { showContextMenu } from "../src/menu.ts";
import { notify, removeNotification } from "../src/notification.ts";
import { openURL } from "../src/shell.ts";
import { currentWindow, inDragRegion, openWindow } from "../src/window.ts";

const scope = globalThis as Record<string, unknown>;

// A page whose bridge grants `commands`; returns what the page sent.
function page(commands: string[]) {
  const sent: string[] = [];
  scope.__zapp = { bridge: { name: "app", signals: {}, commands, channels: {} }, b() {} };
  scope.webkit = { messageHandlers: { zapp: { postMessage: (text: string) => sent.push(...text.split("\x1e")) } } };
  return sent;
}

function deliver(id: number, result: object) {
  (scope.__zapp as { b(batch: object): void }).b({ patches: [], results: [{ id, result }], messages: [], errors: [] });
}

afterEach(() => {
  disconnectForTesting();
  delete scope.__zapp;
  delete scope.webkit;
});

test("clipboard calls go out as granted commands", async () => {
  const sent = page(["zapp.clipboard.readText", "zapp.clipboard.writeText"]);
  const read = readText();
  const wrote = writeText("hi");
  await Promise.resolve();   // later messages go at the microtask
  expect(sent.slice(1)).toEqual([
    `{"kind":"call","name":"zapp.clipboard.readText","id":1}\n{"value":{}}`,
    `{"kind":"call","name":"zapp.clipboard.writeText","id":2}\n{"value":"hi"}`,
  ]);
  deliver(1, { ok: { value: null } });
  deliver(2, { ok: { value: {} } });
  expect(await read).toBeNull();
  expect(await wrote).toBeUndefined();
});

test("a call the bridge doesn't grant rejects without sending", async () => {
  const sent = page(["zapp.clipboard.readText"]);
  const error = (await writeText("hi").catch((error) => error)) as BridgeError;
  expect(error).toBeInstanceOf(BridgeError);
  expect(error.code).toBe("absent");
  expect(error.message).toBe("this page's bridge doesn't grant zapp.clipboard.writeText");
  await Promise.resolve();   // later messages go at the microtask
  expect(sent.slice(1)).toEqual([]);
});

test("a refused link rejects with the shell's error", async () => {
  page(["zapp.shell.openURL"]);
  const opened = openURL("file:///etc/hosts");
  deliver(1, { error: { value: { message: "pages may open only http, https, and mailto links, not file:///etc/hosts" } } });
  const error = (await opened.catch((error) => error)) as CommandError<{ message: string }>;
  expect(error).toBeInstanceOf(CommandError);
  expect(error.error.message).toContain("only http, https, and mailto");
});

test("openWindow sends the name and key, and an unknown name rejects with the grant's error", async () => {
  const sent = page(["zapp.window.open"]);
  const opened = openWindow("chat", "team");
  const refused = openWindow("nothing");
  await Promise.resolve();   // later messages go at the microtask
  expect(sent.slice(1)).toEqual([
    `{"kind":"call","name":"zapp.window.open","id":1}\n{"value":{"name":"chat","key":"team"}}`,
    `{"kind":"call","name":"zapp.window.open","id":2}\n{"value":{"name":"nothing","key":""}}`,
  ]);
  deliver(1, { ok: { value: {} } });
  deliver(2, { error: { value: { message: "no window named nothing" } } });
  expect(await opened).toBeUndefined();
  const error = (await refused.catch((error) => error)) as CommandError<{ message: string }>;
  expect(error).toBeInstanceOf(CommandError);
  expect(error.error.message).toBe("no window named nothing");
});

test("dialogs send their options and resolve to the answer", async () => {
  const sent = page(["zapp.dialog.openFile", "zapp.dialog.message"]);
  const chosen = openFile({ title: "Open", filters: [{ extensions: ["md"] }] });
  const pressed = message({ message: "Delete?", buttons: ["Delete", "Cancel"] });
  await Promise.resolve();   // later messages go at the microtask
  expect(sent.slice(1)).toEqual([
    `{"kind":"call","name":"zapp.dialog.openFile","id":1}\n{"value":{"title":"Open","filters":[{"extensions":["md"]}]}}`,
    `{"kind":"call","name":"zapp.dialog.message","id":2}\n{"value":{"message":"Delete?","buttons":["Delete","Cancel"]}}`,
  ]);
  deliver(1, { ok: { value: "/notes/a.md" } });
  deliver(2, { ok: { value: 1 } });
  expect(await chosen).toBe("/notes/a.md");
  expect(await pressed).toBe(1);
});

test("notify sends the notification, and one the system won't show rejects with its error", async () => {
  const sent = page(["zapp.notification.notify"]);
  const shown = notify({ id: "build-42", title: "Build done", body: "3 warnings" });
  const refused = notify({ id: "build-43", title: "Build failed" });
  await Promise.resolve();   // later messages go at the microtask
  expect(sent.slice(1)).toEqual([
    `{"kind":"call","name":"zapp.notification.notify","id":1}\n{"value":{"id":"build-42","title":"Build done","body":"3 warnings"}}`,
    `{"kind":"call","name":"zapp.notification.notify","id":2}\n{"value":{"id":"build-43","title":"Build failed"}}`,
  ]);
  deliver(1, { ok: { value: {} } });
  deliver(2, { error: { value: { message: "Notifications are not allowed for this application" } } });
  expect(await shown).toBeUndefined();
  const error = (await refused.catch((error) => error)) as CommandError<{ message: string }>;
  expect(error).toBeInstanceOf(CommandError);
  expect(error.error.message).toBe("Notifications are not allowed for this application");
});

test("notify sends a notification's buttons, and removeNotification its id", async () => {
  const sent = page(["zapp.notification.notify", "zapp.notification.remove"]);
  const shown = notify({ id: "chat-7", title: "Ana", actions: [{ id: "reply", title: "Reply", textField: true }] });
  const removed = removeNotification("chat-7");
  await Promise.resolve();   // later messages go at the microtask
  expect(sent.slice(1)).toEqual([
    `{"kind":"call","name":"zapp.notification.notify","id":1}\n{"value":{"id":"chat-7","title":"Ana","actions":[{"id":"reply","title":"Reply","textField":true}]}}`,
    `{"kind":"call","name":"zapp.notification.remove","id":2}\n{"value":"chat-7"}`,
  ]);
  deliver(1, { ok: { value: {} } });
  deliver(2, { ok: { value: {} } });
  expect(await shown).toBeUndefined();
  expect(await removed).toBeUndefined();
});

test("a context menu sends its items with ids and runs the chosen one's onSelect", async () => {
  const sent = page(["zapp.menu.popup"]);
  const ran: string[] = [];
  const shown = showContextMenu([
    { title: "Rename", onSelect: () => ran.push("rename") },
    { separator: true },
    { title: "Sort", items: [{ title: "By Name", checked: true, onSelect: () => ran.push("name") }] },
    { title: "Delete", enabled: false, onSelect: () => ran.push("delete") },
  ]);
  await Promise.resolve();   // later messages go at the microtask
  expect(sent.slice(1)).toEqual([
    `{"kind":"call","name":"zapp.menu.popup","id":1}\n{"value":{"items":[` +
      `{"id":1,"title":"Rename"},{"separator":true},` +
      `{"title":"Sort","items":[{"id":2,"title":"By Name","checked":true}]},` +
      `{"id":3,"title":"Delete","enabled":false}]}}`,
  ]);
  deliver(1, { ok: { value: 2 } });
  await shown;
  expect(ran).toEqual(["name"]);
});

test("a menu's icons and hints go along, and a choice is an item for each option", async () => {
  const sent = page(["zapp.menu.popup"]);
  let size = 1;
  const shown = showContextMenu([
    { title: "Delete", icon: "trash", tooltip: "Moves it to the trash" },
    { options: ["Small", "Large"], selection: size, onSelect: (index) => (size = index) },
  ]);
  await Promise.resolve();   // later messages go at the microtask
  expect(sent.slice(1)).toEqual([
    `{"kind":"call","name":"zapp.menu.popup","id":1}\n{"value":{"items":[` +
      `{"title":"Delete","icon":"trash","tooltip":"Moves it to the trash"},` +
      `{"id":1,"title":"Small","radio":true,"checked":false},{"id":2,"title":"Large","radio":true,"checked":true}]}}`,
  ]);
  deliver(1, { ok: { value: 1 } });
  await shown;
  expect(size).toBe(0);
});

test("a page can name each of Zapp's icons", async () => {
  const names = (text: string, start: string, end: string, name: RegExp) => {
    const from = text.indexOf(start) + start.length;
    return [...text.slice(from, text.indexOf(end, from)).matchAll(name)].map((found) => found[1]);
  };
  const src = `${import.meta.dir}/../../..`;
  const own = names(await Bun.file(`${src}/zapp/src/icon.zs`).text(), "enum Icon {", "}", /(\w+),/g);
  const pages = names(await Bun.file(`${src}/js/client/src/menu.ts`).text(), "type IconName =", ";", /"(\w+)"/g);
  expect(own.length).toBeGreaterThan(0);
  expect(pages).toEqual(own);
});

test("a context menu at a point sends it; closing with no choice runs nothing", async () => {
  const sent = page(["zapp.menu.popup"]);
  let ran = false;
  const shown = showContextMenu([{ title: "Copy", onSelect: () => (ran = true) }], { x: 12, y: 40 });
  await Promise.resolve();   // later messages go at the microtask
  expect(sent.slice(1)).toEqual([
    `{"kind":"call","name":"zapp.menu.popup","id":1}\n{"value":{"items":[{"id":1,"title":"Copy"}],"positioned":true,"x":12,"y":40}}`,
  ]);
  deliver(1, { ok: { value: null } });
  await shown;
  expect(ran).toBe(false);
});

test("without a bridge, platform calls reject as absent", async () => {
  const error = (await openFile().catch((error) => error)) as BridgeError;
  expect(error.code).toBe("absent");
});

test("the current window's calls go out as granted commands with no input", async () => {
  const sent = page(["zapp.window.minimize", "zapp.window.zoom", "zapp.window.close"]);
  const window = currentWindow();
  const calls = [window.minimize(), window.zoom(), window.close()];
  await Promise.resolve();   // later messages go at the microtask
  expect(sent.slice(1)).toEqual([
    `{"kind":"call","name":"zapp.window.minimize","id":1}\n{"value":{}}`,
    `{"kind":"call","name":"zapp.window.zoom","id":2}\n{"value":{}}`,
    `{"kind":"call","name":"zapp.window.close","id":3}\n{"value":{}}`,
  ]);
  for (const id of [1, 2, 3]) deliver(id, { ok: { value: {} } });
  expect(await Promise.all(calls)).toEqual([undefined, undefined, undefined]);
});

test("a window call the bridge doesn't grant rejects as absent", async () => {
  page(["zapp.window.minimize"]);
  const error = (await currentWindow().close().catch((error) => error)) as BridgeError;
  expect(error.code).toBe("absent");
});

test("startDragging and doubleClickTitleBar go out as granted commands", async () => {
  const sent = page(["zapp.window.startDragging", "zapp.window.doubleClickTitleBar"]);
  void currentWindow().startDragging();
  void currentWindow().doubleClickTitleBar();
  await Promise.resolve();   // later messages go at the microtask
  expect(sent.slice(1)).toEqual([
    `{"kind":"call","name":"zapp.window.startDragging","id":1}\n{"value":{}}`,
    `{"kind":"call","name":"zapp.window.doubleClickTitleBar","id":2}\n{"value":{}}`,
  ]);
});

// A stand-in element: `closest` finds the first selector part this chain has.
function element(...chain: string[]) {
  return {
    closest: (selectors: string) =>
      selectors.split(",").map((part) => part.trim()).some((part) => chain.includes(part)) ? {} : null,
  };
}

test("a primary press inside data-zapp-drag is in the drag region, except on controls", () => {
  const press = (target: object, button = 0) => inDragRegion({ target: target as Element, button });
  expect(press(element("[data-zapp-drag]"))).toBe(true);
  expect(press(element("[data-zapp-drag]", "button"))).toBe(false);
  expect(press(element("[data-zapp-drag]", "input"))).toBe(false);
  expect(press(element("[data-zapp-drag]"), 2)).toBe(false);
  expect(press(element("div"))).toBe(false);
});
