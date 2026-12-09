// App over a RecordingHost: windows opening and closing, and the menu bar,
// with no AppKit.
import { expect } from "std/test";
import { thread } from "std/thread";
import { View } from "../src/mount.zs";
import { Text } from "../src/view.zs";
import { Provision, provided } from "signals";
import { App, Window, context, effect, memo, memoWith, signal, signalWith } from "../src/zapp.zs";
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

// The one test that publishes: a process publishes once.
test "signal, memo, effect, and context use the runtime the app published" on thread.main {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.publishing(host);
  const count = signal(i32(1));
  const counted = count;
  const doubled = memo(move (): i32 => counted.get() * 2);
  const name = signalWith("a", (in previous: String, in next: String): boolean => previous == next);
  const named = name;
  const shout = memoWith(move (): String => `${named.get()}!`, (in previous: String, in next: String): boolean => previous == next);
  let seen = new Log({ lines: Array<String>() });
  let record = seen;
  effect(move (): void => record.add(`${doubled.get()} ${shout.get()}`));
  app.settle();     // the app's flush runs the effect, so they share a runtime
  count.set(2);
  app.settle();
  name.set("a");    // equal, so nothing runs
  app.settle();
  expect(seen.take()).toEqual("2 a!\n4 a!");
  const rt = app.runtime();
  let heard = new Log({ lines: Array<String>() });
  let hears = heard;
  const outside = context(i32(7));
  rt.provide(Array<Provision>(provided(i32(9))), move (): void => hears.add(`${context(i32(7))}`));
  expect(outside).toEqual(7);
  expect(heard.take()).toEqual("9");
}
