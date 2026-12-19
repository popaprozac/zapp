// App over a RecordingHost: windows opening and closing, and the menu bar,
// with no AppKit.
import { expect } from "std/test";
import { thread } from "std/thread";
import { delay } from "std/time";
import { Signal } from "signals";
import { View } from "../src/mount.zs";
import { Button, Text } from "../src/view.zs";
import { WindowState } from "../src/host.zs";
import { Toolbar, ToolbarButton, ToolbarItem, ToolbarSearch } from "../src/toolbar.zs";
import { App, NamedWindow, Window, effect, memo, memoWith, openWindow, signal, signalWith, spawn } from "../src/zapp.zs";
import { Log, RecordingHost } from "./recording.zs";

@thread(main)
test "a window shows once its title, props, and layout are set" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const content: View = Text({ value: () => "Hello" });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  expect(log.take()).toEqual("open 300x200\ntext 1 in 0\ntext 1 = Hello\ntitle Main\nframe 1 = 0,0 300x200\nshow");
}

@thread(main)
test "closing a window releases it; closing the last one stops the host" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const first: View = Text({ value: () => "One" });
  const second: View = Text({ value: () => "Two" });
  app.open(Window({ title: () => "First", content: first }));
  app.open(Window({ title: () => "Second", content: second }));
  log.clear();
  host.windows[0].close();
  expect(log.take()).toEqual("release");
  host.windows[1].close();
  expect(log.take()).toEqual("release\nstop");
}

@thread(main)
test "a named window opens another each time, a single one only once" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  app.windows(Array<NamedWindow>(
    NamedWindow({ name: "chat", window: () => Window({ title: () => "Chat", width: 200, height: 100, content: Text({ value: () => "Hi" }) }) }),
    NamedWindow({ name: "settings", window: () => Window({ title: () => "Settings", width: 300, height: 100, content: Text({ value: () => "On" }) }), single: true })
  ));
  app.openNamed("chat");
  app.openNamed("chat");
  app.openNamed("settings");
  app.openNamed("settings");   // already open: brought to the front instead
  app.openNamed("nothing");    // no such name: logs a line, opens nothing
  expect(log.takeStarting(Array<String>("open", "title"))).toEqual("open 200x100\ntitle Chat\nopen 200x100\ntitle Chat\nopen 300x100\ntitle Settings");
  host.windows[2].close();
  app.openNamed("settings");   // closed, so it opens again
  expect(log.takeStarting(Array<String>("open"))).toEqual("open 300x100");
}

@thread(main)
test "an app that sets no menu bar gets the default when it runs" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const code = app.run();
  expect(log.take()).toEqual("menu bar, 3 menus\nrun");
  expect(code).toEqual(0);
}

@thread(main)
test "fonts hands each file to the host, in order" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  app.fonts(Array<String>("fonts/Archivo-Regular.ttf", "fonts/Archivo-Bold.ttf"));
  expect(log.take()).toEqual("font fonts/Archivo-Regular.ttf\nfont fonts/Archivo-Bold.ttf");
}

@thread(main)
test "a write made outside Zapp's callbacks shows after the current event" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const greeting = rt.signal("loading");
  const content: View = Text({ value: move () => greeting.get() });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  log.clear();
  host.runLater();         // opening settled already: nothing is owed
  expect(log.take()).toEqual("");
  greeting.set("ready");   // as a task resolving on main would: no callback settles it
  expect(log.take()).toEqual("");
  host.runLater();
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 = ready");
}

@thread(main)
test "a callback's own settle leaves nothing for the late one" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const count = rt.signal(i32(0));
  const content: View = Button({ title: move () => `${count.get()}`, onPress: move (): void => count.set(count.get() + 1) });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  log.clear();
  host.windows[0].press(1);
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 = 1");
  host.runLater();
  expect(log.take()).toEqual("");
}

@thread(main)
test "a prop that reads an unready value waits, then keeps the last value it showed" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const greeting = rt.asyncValue<String>();
  const content: View = Text({ value: move () => try greeting.get() });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  expect(log.takeStarting(Array<String>("text 1 ="))).toEqual("");   // loading: nothing set
  greeting.resolve("ready");
  host.runLater();
  expect(log.takeStarting(Array<String>("text 1 ="))).toEqual("text 1 = ready");
  greeting.fail("offline");
  host.runLater();
  expect(log.takeStarting(Array<String>("text 1 ="))).toEqual("");   // still shows "ready"
}

// Spawned work in these tests: it logs, waits, and logs again.
@thread(main)
async function load(seen: Log): void {
  let lines = seen;
  lines.add("started");
  await delay(10);
  lines.add("loaded");
}

@thread(main)
test "spawned work runs until it waits; when the App goes, the rest doesn't run" {
  let seen = new Log({ lines: Array<String>() });
  {
    let log = new Log({ lines: Array<String>() });
    const host = new RecordingHost(log);
    let app = App.withHost(host);
    app.spawn(async move (): void => await load(seen));
    expect(seen.take()).toEqual("started");
  }
  expect(seen.take()).toEqual("");   // cancelled where it waited
}

// The one test that publishes: a process publishes once.
@thread(main)
test "signal, memo, effect, spawn, and openWindow use the app that published" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.publishing(host);
  const count = signal(i32(1));
  const doubled = memo(move (): i32 => count.get() * 2);
  const name = signalWith("a", (in previous: String, in next: String): boolean => previous == next);
  const shout = memoWith(move (): String => `${name.get()}!`, (in previous: String, in next: String): boolean => previous == next);
  let seen = new Log({ lines: Array<String>() });
  effect(move (): void => seen.add(`${doubled.get()} ${shout.get()}`));
  app.settle();     // the app's flush runs the effect, so they share a runtime
  count.set(2);
  app.settle();
  name.set("a");    // equal, so nothing runs
  app.settle();
  expect(seen.take()).toEqual("2 a!\n4 a!");
  const status = signal("idle");
  const content: View = Button({ title: move () => status.get(), onPress: move (): void => startRefresh(status) });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  log.clear();
  host.windows[0].press(1);
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 = loading");
  // A press opens a window, with no App in reach.
  const opener: View = Button({
    title: () => "Open",
    onPress: (): void => openWindow(Window({ title: () => "Later", width: 200, height: 100, content: Text({ value: () => "Opened" }) })),
  });
  app.open(Window({ title: () => "Launcher", width: 300, height: 200, content: opener }));
  log.clear();
  host.windows[1].press(1);
  expect(log.takeStarting(Array<String>("open", "title", "show"))).toEqual("open 200x100\ntitle Later\nshow");
  expect(host.windows.length).toEqual(usize(3));
}

// A handler's work: what it writes before it waits shows when the press settles.
@thread(main)
function startRefresh(status: Signal<String>): void {
  spawn(async move (): void => {
    status.set("loading");
    await delay(10);
    status.set("loaded");
  });
}

@thread(main)
test "a window's sidebar and inspector are panes of their own, each laid out at its size" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const sidebar: View = Text({ value: () => "Side" });
  const inspector: View = Text({ value: () => "Info" });
  const content: View = Text({ value: () => "Main" });
  app.open(Window({ title: () => "Main", width: 600, height: 400, sidebar: sidebar, inspector: inspector, content: content }));
  // Each root is laid out in turn; a pane's views wait for their own root.
  expect(log.take()).toEqual("open 600x400, sidebar, inspector\ntext 1 in 0\nsidebar pane 2\ntext 3 in 2\ninspector pane 4\ntext 5 in 4\ntext 1 = Main\ntext 3 = Side\ntext 5 = Info\ntitle Main\nframe 1 = 0,0 600x400\nframe 3 = 0,0 0x0\nframe 5 = 0,0 0x0\nframe 3 = 0,0 200x400\nframe 5 = 0,0 200x400\nshow");
}

@thread(main)
test "a pane's shown signal is two-way" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const shown = rt.signal(true);
  const sidebar: View = Text({ value: () => "Side" });
  const content: View = Text({ value: () => "Main" });
  app.open(Window({ title: () => "Main", sidebar: sidebar, sidebarShown: shown, content: content }));
  log.clear();
  shown.set(false);
  host.runLater();
  expect(log.takeStarting(Array<String>("sidebar"))).toEqual("sidebar shown false");
  // The user shows it again from the toolbar or the View menu.
  host.windows[0].change(WindowState({ fullscreen: false, minimized: false, zoomed: false, focused: false, sidebarShown: true }));
  expect(shown.get()).toEqual(true);
  host.runLater();
  expect(log.takeStarting(Array<String>("sidebar"))).toEqual("");
}

@thread(main)
test "a toolbar's buttons press and settle, follow enabled, and its search field is two-way" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const count = rt.signal(i32(0));
  const query = rt.signal("");
  const submits = rt.signal(i32(0));
  const content: View = Text({ value: move () => `${count.get()} ${query.get()}` });
  app.open(Window({
    title: () => "Main",
    toolbar: Toolbar({
      sidebar: Array<ToolbarItem>(ToolbarItem.toggleSidebar),
      content: Array<ToolbarItem>(
        ToolbarItem.button(ToolbarButton({ label: "Add", enabled: move () => count.get() < 2, onPress: move (): void => count.set(count.get() + 1) })),
        ToolbarItem.flexibleSpace,
        ToolbarItem.search(ToolbarSearch({ value: query, onSubmit: move (): void => submits.set(submits.get() + 1) }))
      ),
      inspector: Array<ToolbarItem>(ToolbarItem.toggleInspector),
    }),
    content: content,
  }));
  expect(log.takeStarting(Array<String>("toolbar"))).toEqual("toolbar sidebar toggleSidebar, content button Add, content flexibleSpace, content search Search, inspector toggleInspector\ntoolbar enabled 1 = true\ntoolbar text 3 = ");
  let window = host.windows[0];
  window.pressToolbar(1);
  window.pressToolbar(1);
  expect(log.takeStarting(Array<String>("toolbar", "text"))).toEqual("text 1 = 1 \ntoolbar enabled 1 = true\ntext 1 = 2 \ntoolbar enabled 1 = false");
  window.editToolbar(3, "cat");
  expect(query.get()).toEqual("cat");
  window.submitToolbar(3);
  expect(submits.get()).toEqual(1);
  log.clear();   // the edit's own echo, which the field skips as it shows already
  query.set("dog");
  host.runLater();
  expect(log.takeStarting(Array<String>("toolbar"))).toEqual("toolbar text 3 = dog");
}
