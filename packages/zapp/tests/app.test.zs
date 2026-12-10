// App over a RecordingHost: windows opening and closing, and the menu bar,
// with no AppKit.
import { expect } from "std/test";
import { thread } from "std/thread";
import { delay } from "std/time";
import { Signal } from "signals";
import { View } from "../src/mount.zs";
import { Button, Text } from "../src/view.zs";
import { App, Window, effect, memo, memoWith, signal, signalWith, spawn } from "../src/zapp.zs";
import { Log, RecordingHost } from "./recording.zs";

test "a window shows once its title, props, and layout are set" on thread.main {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const content: View = Text({ value: () => "Hello" });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  expect(log.take()).toEqual("open 300x200\ntext 1 in 0\ntext 1 = Hello\ntitle Main\nframe 1 = 0,0 300x200\nshow");
}

test "closing a window releases it; closing the last one stops the host" on thread.main {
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

test "an app that sets no menu bar gets the default when it runs" on thread.main {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const code = app.run();
  expect(log.take()).toEqual("menu bar, 3 menus\nrun");
  expect(code).toEqual(0);
}

test "fonts hands each file to the host, in order" on thread.main {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  app.fonts(Array<String>("fonts/Archivo-Regular.ttf", "fonts/Archivo-Bold.ttf"));
  expect(log.take()).toEqual("font fonts/Archivo-Regular.ttf\nfont fonts/Archivo-Bold.ttf");
}

test "a write made outside Zapp's callbacks shows after the current event" on thread.main {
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

test "a callback's own settle leaves nothing for the late one" on thread.main {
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

test "a prop that reads an unready value waits, then keeps the last value it showed" on thread.main {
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
async function load(seen: Log): void on thread.main {
  let lines = seen;
  lines.add("started");
  await delay(10);
  lines.add("loaded");
}

test "spawned work runs until it waits; when the App goes, the rest doesn't run" on thread.main {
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
test "signal, memo, effect, and spawn use the app that published" on thread.main {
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
}

// A handler's work: what it writes before it waits shows when the press settles.
function startRefresh(status: Signal<String>): void on thread.main {
  spawn(async move (): void => {
    status.set("loading");
    await delay(10);
    status.set("loaded");
  });
}
