// App over a RecordingHost: windows opening and closing, and the menu bar,
// with no AppKit.
import fs from "std/fs";
import { expect } from "std/test";
import { thread } from "std/thread";
import { delay } from "std/time";
import { Align, Insets, Length, Style } from "layout";
import { NotReady, Signal } from "signals";
import { View } from "../src/mount.zs";
import { Button, Column, Each, Loading, Overlay, Popover, PressState, Pressable, Row, Show, Spacer, Text, TextField, WebView } from "../src/view.zs";
import { Inspector, Sidebar } from "../src/panes.zs";
import { Animation, Appearance, Box, Color, Curve, Edge, Enter, ImageSource, Locale, Screen, WindowBackground, WindowState } from "../src/host.zs";
import { Icon } from "../src/icon.zs";
import { Toolbar, ToolbarButton, ToolbarItem, ToolbarSearch } from "../src/toolbar.zs";
import { App, AppOptions, Position, Size, animate, appActive, appearance, effect, languages, memo, region, schedule, setting, signal, watch } from "../src/zapp.zs";
import { NamedWindow, OpenWindow, TitleBar, Window, WindowRef, WindowShortcut, allWindows, focusedWindow, openWindow } from "../src/window.zs";
import { Key, Menu, MenuItem, Shortcut } from "../src/menu.zs";
import { allScreens, primaryScreen } from "../src/screen.zs";
import { NotificationClick } from "../src/notification.zs";
import { Covered } from "../src/titlebar.zs";
import { checkForUpdate, downloadUpdate, installUpdate, updateProgress, updateReady } from "../src/updates.zs";
import { Log, RecordingHost, testScreen } from "./recording.zs";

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
test "with quitsWithLastWindow false, closing the last window leaves the app running" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host, AppOptions({ quitsWithLastWindow: false }));
  const content: View = Text({ value: () => "One" });
  app.open(Window({ title: () => "Only", content: content }));
  log.clear();
  host.windows[0].close();
  expect(log.take()).toEqual("release");
}

@thread(main)
test "each URL the app is asked to open goes to onOpenURL, and ones that come first wait for it" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const links = rt.signal("");
  const content: View = Text({ value: move () => links.get() });
  app.open(Window({ title: () => "Main", content: content }));
  // As a link that launches the app: it comes before the handler.
  host.openURL("notes://open/1");
  host.openURL("notes://open/2");
  log.clear();
  app.onOpenURL(move (url: String): void => links.set(`${links.get()} ${url}`));
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 =  notes://open/1\ntext 1 =  notes://open/1 notes://open/2");
  host.openURL("notes://open/3");   // while it runs; settled at once
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 =  notes://open/1 notes://open/2 notes://open/3");
}

@thread(main)
test "each file the user opens with the app goes to onOpenFile alone, and ones that come first wait for it" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const files = rt.signal("");
  const links = rt.signal("");
  const content: View = Text({ value: move () => `${files.get()}${links.get()}` });
  app.open(Window({ title: () => "Main", content: content }));
  app.onOpenURL(move (url: String): void => links.set(url));
  host.openFile("/a b.note");   // it launches the app
  host.openFile("/c.note");
  log.clear();
  app.onOpenFile(move (path: String): void => files.set(`${files.get()} ${path}`));
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 =  /a b.note\ntext 1 =  /a b.note /c.note");
  host.openFile("/d.note");   // while it runs; settled at once
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 =  /a b.note /c.note /d.note");
}

@thread(main)
test "what the app is started with goes to onArguments, and waits for it" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const said = rt.signal("");
  const content: View = Text({ value: move () => said.get() });
  app.open(Window({ title: () => "Main", content: content }));
  const first = Array<String>("--new", "Shopping list");
  const again = Array<String>("--new", "");
  const folder = "/home/me";
  expect(host.start(in first, in folder)).toEqual(false);   // no handler, so the system's part opens the files among them
  log.clear();
  app.onArguments(move (arguments: Array<String>, folder: String): void => said.set(`${said.peek()}${folder} ${arguments.length} ${arguments[0]} "${arguments[1]}";`));
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 = /home/me 2 --new \"Shopping list\";");
  expect(host.start(in again, in folder)).toEqual(true);   // while it runs; settled at once
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 = /home/me 2 --new \"Shopping list\";/home/me 2 --new \"\";");
}

@thread(main)
test "a notification click, its button and typed text go to onNotificationClick, and one that started the app waits for it" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const clicks = rt.signal("");
  const content: View = Text({ value: move () => clicks.get() });
  app.open(Window({ title: () => "Main", content: content }));
  // As a click on a notification while the app wasn't running: macOS starts
  // the app and hands the click over before the app's code sets a handler.
  host.clickNotification(NotificationClick({ id: "build-41" }));
  host.clickNotification(NotificationClick({ id: "build-42", action: "rerun" }));
  log.clear();
  app.onNotificationClick(move (click: NotificationClick): void => clicks.set(`${clicks.get()} ${click.id}/${click.action}/${click.text}`));
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 =  build-41//\ntext 1 =  build-41// build-42/rerun/");
  // while it runs; settled at once
  host.clickNotification(NotificationClick({ id: "build-43", action: "reply", text: "on it" }));
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 =  build-41// build-42/rerun/ build-43/reply/on it");
}

@thread(main)
test "onReopen hears whether any window shows, and settles after" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host, AppOptions({ quitsWithLastWindow: false }));
  const rt = app.runtime();
  const heard = rt.signal("");
  const content: View = Text({ value: move () => heard.get() });
  app.open(Window({ title: () => "Main", content: content }));
  host.reopen(true);   // no handler yet: nothing happens
  app.onReopen(move (visibleWindows: boolean): void => heard.set(`visible ${visibleWindows}`));
  log.clear();
  host.reopen(false);
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 = visible false");
}

@thread(main)
test "a named window opens another each time, a keyed one once per key, a single one only once" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  app.windows(Array<NamedWindow>(
    NamedWindow({ name: "chat", window: (key: String) => Window({ title: move () => `Chat ${key}`, width: 200, height: 100, content: Text({ value: () => "Hi" }) }) }),
    NamedWindow({ name: "settings", window: (key: String) => Window({ title: () => "Settings", width: 300, height: 100, content: Text({ value: () => "On" }) }), single: true })
  ));
  app.openName("chat", "");
  app.openName("chat", "");
  app.openName("chat", "team");
  app.openName("chat", "team");      // open with that key: brought to the front instead
  app.openName("settings", "");
  app.openName("settings", "other"); // single: brought to the front whatever the key
  expect(app.openName("nothing", "")).toEqual(false);
  expect(log.takeStarting(Array<String>("open", "title"))).toEqual("open 200x100\ntitle Chat \nopen 200x100\ntitle Chat \nopen 200x100\ntitle Chat team\nopen 300x100\ntitle Settings");
  host.windows[3].close();
  app.openName("settings", "");      // closed, so it opens again
  expect(log.takeStarting(Array<String>("open"))).toEqual("open 300x100");
}

@thread(main)
test "openWindows lists the open windows and updates as they open, close and take focus" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  app.windows(Array<NamedWindow>(
    NamedWindow({ name: "doc", window: (key: String) => Window({ title: move () => copy key, content: Text({ value: () => "Doc" }) }) })
  ));
  let seen = new Log({ lines: Array<String>() });
  const lists = app;
  const rt = app.runtime();
  rt.effect(move (): void => seen.add(listed(lists.openWindows())));
  app.settle();
  app.open(Window({ title: () => "Main", content: Text({ value: () => "Main" }) }));
  app.openName("doc", "a.txt");
  app.openName("doc", "b.txt");
  host.windows[1].change(WindowState({ fullscreen: false, minimized: false, zoomed: false, focused: true }));
  app.settle();
  host.windows[1].change(WindowState({ fullscreen: false, minimized: false, zoomed: false, focused: false }));
  host.windows[2].change(WindowState({ fullscreen: false, minimized: false, zoomed: false, focused: true }));
  app.settle();
  host.windows[0].close();
  app.settle();
  expect(seen.take()).toEqual("none\n:\n: doc:a.txt\n: doc:a.txt doc:b.txt\n: doc:a.txt* doc:b.txt\n: doc:a.txt doc:b.txt*\ndoc:a.txt doc:b.txt*");
}

// Each window as name:key, the focused one starred.
@thread(main)
function listed(windows: Array<OpenWindow>): String {
  if (windows.length == 0) return "none";
  let line = "";
  for (const open of windows) {
    if (line != "") line = `${line} `;
    line = `${line}${open.name}:${open.key}${open.focused ? "*" : ""}`;
  }
  return line;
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
test "under animate, views move a step each tick, Show's view grows in and shrinks out, and opacity fades as its box turns" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const open = rt.signal(false);
  const faded = rt.signal(false);
  const content: View = Column({
    box: move (): Box => Box({ opacity: faded.get() ? 0.5 : 1, rotate: faded.get() ? 90 : 0 }),
    children: Array<View>(
      Show({ when: move () => open.get(), child: (): View => Column({ box: () => Box({ radius: 4 }), children: Array<View>(Text({ value: () => "Details" })) }) }),
      Text({ value: () => "Below" })
    ),
  });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  log.clear();
  app.animate((): void => {
    open.set(true);
    faded.set(true);
  }, Animation({ duration: 0.4, curve: Curve.linear }));
  host.runLater();
  // The new box starts closed where it goes, cut to its bounds; its text is in place inside it.
  expect(log.takeStarting(Array<String>("box", "frame", "clip", "ticks"))).toEqual("box 1 = clear, border 0 separator, radius 0, shadow none, opacity 50%, animated 400ms linear\nbox 3 = clear, border 0 separator, radius 4, shadow none\nframe 3 = 0,0 100x0\nclip 3 on\nframe 4 = 0,0 100x20\nticks");
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.2);
  window.tick(10.4);
  // It grows open while the text below it moves down and the box turns, a step each tick.
  expect(log.takeStarting(Array<String>("frame", "clip", "turn", "ticks"))).toEqual("frame 2 = 0,0 100x20\nframe 3 = 0,0 100x0\nframe 2 = 0,10 100x20\nframe 3 = 0,0 100x10\nturn 1 = 100%, 45\nframe 2 = 0,20 100x20\nframe 3 = 0,0 100x20\nclip 3 off\nturn 1 = 100%, 90\nticks end");
  app.animate((): void => open.set(false), Animation({ duration: 0.4, curve: Curve.linear }));
  host.runLater();
  window.tick(20);
  window.tick(20.2);
  window.tick(20.4);
  // It shrinks out while the text below moves up into its place, then goes.
  expect(log.takeStarting(Array<String>("frame", "clip", "ticks", "remove"))).toEqual("clip 3 on\nticks\nframe 3 = 0,0 100x20\nframe 2 = 0,20 100x20\nframe 3 = 0,0 100x10\nframe 2 = 0,10 100x20\nframe 3 = 0,0 100x0\nframe 2 = 0,0 100x20\nremove 3 4\nticks end");
  // Writes that change nothing leave nothing to animate later.
  app.animate((): void => {}, Animation());
  faded.set(false);
  host.runLater();
  expect(log.takeStarting(Array<String>("box"))).toEqual("box 1 = clear, border 0 separator, radius 0, shadow none");
}

@thread(main)
test "under animate, a style that changes moves its view a step each tick" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const wide = rt.signal(false);
  const content: View = Column({
    children: Array<View>(Row({ style: move () => Style({ width: wide.get() ? Length.fixed(200) : Length.fixed(100), height: Length.fixed(20) }) })),
  });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  log.clear();
  app.animate((): void => wide.set(true), Animation({ duration: 0.4, curve: Curve.linear }));
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.2);
  window.tick(10.4);
  expect(log.takeStarting(Array<String>("frame", "ticks"))).toEqual("ticks\nframe 2 = 0,0 100x20\nframe 2 = 0,0 150x20\nframe 2 = 0,0 200x20\nticks end");
}

@thread(main)
test "an animation's curve is CoreAnimation's: ease-in is under a third of the way at half time" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const open = rt.signal(false);
  const content: View = Column({
    children: Array<View>(
      Show({ when: move () => open.get(), child: (): View => Column({ children: Array<View>(Text({ value: () => "1" }), Text({ value: () => "2" }), Text({ value: () => "3" }), Text({ value: () => "4" }), Text({ value: () => "5" })) }) }),
      Text({ value: () => "Below" })
    ),
  });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  log.clear();
  app.animate((): void => open.set(true), Animation({ duration: 0.4, curve: Curve.easeIn }));
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.2);
  window.tick(10.4);
  // 31.5% of 100 at half time, as CoreAnimation's ease-in: 0.42,0 1,1.
  expect(log.takeStarting(Array<String>("frame 2 ", "frame 3 "))).toEqual("frame 3 = 0,0 100x0\nframe 2 = 0,0 100x20\nframe 3 = 0,0 100x0\nframe 2 = 0,32 100x20\nframe 3 = 0,0 100x32\nframe 2 = 0,100 100x20\nframe 3 = 0,0 100x100");
}

@thread(main)
test "under animate, a Show that flips mid-way turns back from where its view shows" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const open = rt.signal(false);
  const content: View = Column({
    children: Array<View>(
      Show({ when: move () => open.get(), child: (): View => Text({ value: () => "Details" }) }),
      Text({ value: () => "Below" })
    ),
  });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  log.clear();
  const linear = Animation({ duration: 0.4, curve: Curve.linear });
  app.animate((): void => open.set(true), linear);
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.2);
  app.animate((): void => open.set(false), linear);
  host.runLater();
  window.tick(10.2);
  window.tick(10.4);
  // Half open, it turns back from there: it shrinks from 10 while the text below follows it up.
  expect(log.takeStarting(Array<String>("frame", "clip", "ticks", "remove"))).toEqual("frame 3 = 0,0 100x0\nclip 3 on\nticks\nframe 2 = 0,0 100x20\nframe 3 = 0,0 100x0\nframe 2 = 0,10 100x20\nframe 3 = 0,0 100x10\nclip 3 on\nframe 3 = 0,0 100x10\nframe 2 = 0,10 100x20\nframe 3 = 0,0 100x5\nframe 2 = 0,5 100x20");
  app.animate((): void => open.set(true), linear);
  host.runLater();
  window.tick(10.4);
  window.tick(10.6);
  window.tick(10.8);
  // Shown again while it shrinks, a new one takes its place at its height and grows from there.
  expect(log.takeStarting(Array<String>("frame", "clip", "ticks", "remove"))).toEqual("remove 3\nframe 4 = 0,0 100x5\nclip 4 on\nframe 2 = 0,5 100x20\nframe 4 = 0,0 100x5\nframe 2 = 0,13 100x20\nframe 4 = 0,0 100x13\nframe 2 = 0,20 100x20\nframe 4 = 0,0 100x20\nclip 4 off\nticks end");
}

@thread(main)
test "under animate, an Each's gone item shrinks out and a new one grows in, the others moving" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const items = rt.signal(Array<i32>(1, 2));
  const content: View = Column({
    children: Array<View>(
      Each<i32>({ items: move () => items.get(), key: (in item) => `${item}`, view: (item) => Text({ value: move () => `Item ${item()}` }) })
    ),
  });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  log.clear();
  const linear = Animation({ duration: 0.4, curve: Curve.linear });
  app.animate((): void => items.set(Array<i32>(2)), linear);
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.2);
  window.tick(10.4);
  // Item 1 shrinks out while item 2 moves up into its place, then goes.
  expect(log.takeStarting(Array<String>("frame", "clip", "ticks", "remove"))).toEqual("clip 2 on\nticks\nframe 2 = 0,0 100x20\nframe 3 = 0,20 100x20\nframe 2 = 0,0 100x10\nframe 3 = 0,10 100x20\nframe 2 = 0,0 100x0\nframe 3 = 0,0 100x20\nremove 2\nticks end");
  app.animate((): void => items.set(Array<i32>(5, 2)), linear);
  host.runLater();
  window.tick(20);
  window.tick(20.2);
  window.tick(20.4);
  // Item 5 grows in above item 2, which moves down as it does.
  expect(log.takeStarting(Array<String>("frame", "clip", "ticks", "remove"))).toEqual("frame 4 = 0,0 100x0\nclip 4 on\nticks\nframe 3 = 0,0 100x20\nframe 4 = 0,0 100x0\nframe 3 = 0,10 100x20\nframe 4 = 0,0 100x10\nframe 3 = 0,20 100x20\nframe 4 = 0,0 100x20\nclip 4 off\nticks end");
}

@thread(main)
test "under animate, what a view holds leaves with it, but a popover in it closes at once" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const open = rt.signal(true);
  const inner = rt.signal(true);
  const pops = rt.signal(true);
  const content: View = Column({ children: Array<View>(Show({
    when: move () => open.get(),
    child: move (): View => Column({ children: Array<View>(
      Show({ when: move () => inner.get(), child: (): View => Text({ value: () => "Inner" }) }),
      Popover({ anchor: Text({ value: () => "Anchor" }), content: (): View => Text({ value: () => "Hint" }), open: pops })
    ) }),
  })) });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  log.clear();
  app.animate((): void => open.set(false), Animation({ duration: 0.4, curve: Curve.linear }));
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  // The popover (5) is a window of its own; the inner Show's text (3) stays.
  expect(log.take()).toEqual("close 5\nremove 5 6\nclip 2 on\nticks\nframe 2 = 0,0 100x40");
  window.tick(10.4);
  expect(log.takeStarting(Array<String>("remove"))).toEqual("remove 2 3 4");
}

// Toasts: a stack as wide as its widest, on the window's bottom edge. Each is
// 100 by 20, in a window of 300 by 200, so one alone rests at 100,180.
@thread(main)
function toasts(items: Signal<Array<String>>, shows: f32): View {
  return Overlay({
    style: () => Style({ width: Length.grow(1), height: Length.grow(1), alignX: Align.center, alignY: Align.end }),
    children: Array<View>(Column({
      children: Array<View>(Each<String>({
        items: move () => items.get(),
        key: (in one: String) => copy one,
        enter: Enter({ opacity: 0, edge: Edge.bottom }),
        view: move (one) => Column({ box: move () => Box({ opacity: shows }), children: Array<View>(Text({ value: move () => one() })) }),
      })),
    })),
  });
}

@thread(main)
test "under animate, what Each adds comes in from its edge, fading, and leaves that way" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const items = rt.signal(Array<String>());
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: toasts(items, 0.5) }));
  host.runLater();
  log.clear();
  const linear = Animation({ duration: 0.4, curve: Curve.linear });
  app.animate((): void => items.set(Array<String>("Deleted")), linear);
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.2);
  window.tick(10.4);
  // The empty stack (2) moves from 150,200 to 100,180 as it fits the toast (3), which starts 20 below its place and
  // 50 across, so in the window it only ever goes up: 100,200, then 100,190, then 100,180.
  expect(log.takeStarting(Array<String>("frame", "clip", "opacity", "ticks", "remove"))).toEqual("opacity 3 = 0%\nframe 4 = 0,0 100x20\nframe 3 = -50,0 100x20\nticks\nframe 2 = 150,200 0x0\nopacity 3 = 100%, animated 400ms linear\nframe 3 = -50,0 100x20\nframe 2 = 125,190 50x10\nframe 3 = -25,0 100x20\nframe 2 = 100,180 100x20\nframe 3 = 0,0 100x20\nticks end");
  app.animate((): void => items.set(Array<String>()), linear);
  host.runLater();
  window.tick(20);
  window.tick(20.2);
  window.tick(20.4);
  // Down again: 100,180, then 100,190, then 100,200, while the stack closes around it.
  expect(log.takeStarting(Array<String>("frame", "clip", "opacity", "ticks", "remove"))).toEqual("ticks\nopacity 3 = 0%, animated 400ms linear\nframe 2 = 100,180 100x20\nframe 3 = 0,0 100x20\nframe 2 = 125,190 50x10\nframe 3 = -25,0 100x20\nframe 2 = 150,200 0x0\nframe 3 = -50,0 100x20\nremove 3 4\nticks end");
}

@thread(main)
test "under animate, what comes in or goes keeps to its own way when more changes on it" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const items = rt.signal(Array<String>());
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: toasts(items, 1) }));
  host.runLater();
  log.clear();
  const linear = Animation({ duration: 0.4, curve: Curve.linear });
  app.animate((): void => items.set(Array<String>("Deleted")), linear);
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.2);
  log.clear();
  app.animate((): void => items.set(Array<String>()), linear);
  host.runLater();
  window.tick(10.2);
  window.tick(10.4);
  // Halfway in, at 100,190, it leaves for 100,200, not 20 further down.
  expect(log.takeStarting(Array<String>("frame", "remove"))).toEqual("frame 2 = 125,190 50x10\nframe 3 = -25,0 100x20\nframe 2 = 138,195 25x5\nframe 3 = -38,0 100x20");
  app.animate((): void => items.set(Array<String>("Restored")), linear);
  host.runLater();
  window.tick(10.5);
  // The next one opens the stack again (now at 138,195), and the old one still goes down: 100,198.
  expect(log.takeStarting(Array<String>("frame 2", "frame 3", "remove"))).toEqual("frame 2 = 129,191 44x9\nframe 3 = -29,7 100x20");
  window.tick(10.7);
  expect(log.takeStarting(Array<String>("frame 2", "frame 3", "remove"))).toEqual("frame 2 = 110,184 81x16\nframe 3 = -10,16 100x20\nremove 3 4");
}

@thread(main)
test "in a covered window, what comes in or goes is there or gone at once" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const items = rt.signal(Array<String>());
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: toasts(items, 1) }));
  host.runLater();
  host.windows[0].cover();
  log.clear();
  app.animate((): void => items.set(Array<String>("Deleted")), Animation());
  host.runLater();
  // It starts out of sight, as always, but both end in place.
  expect(log.takeStarting(Array<String>("frame", "opacity", "remove"))).toEqual("opacity 3 = 0%\nframe 4 = 0,0 100x20\nframe 3 = -50,0 100x20\nopacity 3 = 100%\nframe 2 = 100,180 100x20\nframe 3 = 0,0 100x20");
  app.animate((): void => items.set(Array<String>()), Animation());
  host.runLater();
  expect(log.takeStarting(Array<String>("frame 2", "remove"))).toEqual("frame 2 = 150,200 0x0\nremove 3 4");
}

@thread(main)
test "a view that comes in shows even when it's moved at once before it began" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const open = rt.signal(false);
  const edge = rt.signal(f32(0));
  const content: View = Column({
    style: move () => Style({ padding: Insets.all(edge.get()) }),
    children: Array<View>(Show({ when: move () => open.get(), enter: Enter({ opacity: 0, y: 8 }), child: (): View => Text({ value: () => "Details" }) })),
  });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  log.clear();
  app.animate((): void => open.set(true), Animation({ duration: 0.4, curve: Curve.linear }));
  host.runLater();
  expect(log.takeStarting(Array<String>("frame", "opacity"))).toEqual("opacity 2 = 0%\nframe 2 = 0,8 100x20");
  edge.set(10);
  host.runLater();
  expect(log.takeStarting(Array<String>("frame", "opacity"))).toEqual("opacity 2 = 100%\nframe 2 = 10,10 100x20");
}

@thread(main)
test "a view's opacity is there at first, fades under animate, and is what a view that comes and goes fades to" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const faint = rt.signal(f32(0.5));
  const open = rt.signal(false);
  const content: View = Column({
    children: Array<View>(
      Text({ value: () => "Draft", opacity: move () => faint.get() }),
      Show({ when: move () => open.get(), enter: Enter({ opacity: 0 }), child: (): View => Text({ value: () => "Details", opacity: () => 0.5 }) })
    ),
  });
  const looks = Array<String>("opacity");
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  expect(log.takeStarting(in looks)).toEqual("opacity 2 = 50%");
  const how = Animation({ duration: 0.4, curve: Curve.linear });
  app.animate((): void => {
    faint.set(1);
    open.set(true);
  }, how);
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.4);
  expect(log.takeStarting(in looks)).toEqual("opacity 2 = 100%, animated 400ms linear\nopacity 3 = 50%\nopacity 3 = 0%\nopacity 3 = 50%, animated 400ms linear");
  app.animate((): void => open.set(false), how);
  host.runLater();
  window.tick(11);
  window.tick(11.4);
  expect(log.takeStarting(in looks)).toEqual("opacity 3 = 0%, animated 400ms linear");
}

// A page that shows once `drawn`, over a fallback of its size.
@thread(main)
function waiting(drawn: Signal<boolean>): View {
  return Loading({
    until: move () => drawn.get(),
    enter: Enter({ opacity: 0 }),
    child: (): View => WebView({ entry: "web/index.html" }),
    fallback: (): View => Text({ value: () => "loading" }),
  });
}

@thread(main)
test "under animate, what a Loading held fades in as its fallback fades out, and is unseen before its layer shows" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const drawn = rt.signal(false);
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: waiting(drawn) }));
  host.runLater();
  const looks = Array<String>("opacity", "layer", "remove", "ticks");
  expect(log.takeStarting(in looks)).toEqual("layer 1 in 0\nlayer 1 hidden = true");
  app.animate((): void => drawn.set(true), Animation({ duration: 0.4, curve: Curve.linear }));
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.4);
  expect(log.takeStarting(in looks)).toEqual("opacity 2 = 0%\nlayer 1 hidden = false\nopacity 2 = 0%\nticks\nopacity 3 = 0%, animated 400ms linear\nopacity 2 = 100%, animated 400ms linear\nremove 3\nticks end");
}

@thread(main)
test "without animate, or with nothing to wait for, a Loading's child shows at once" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const drawn = rt.signal(false);
  const open = rt.signal(false);
  const ready = rt.signal(true);
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: Column({ children: Array<View>(waiting(drawn), Show({ when: move () => open.get(), child: move (): View => waiting(ready) })) }) }));
  host.runLater();
  log.clear();
  const looks = Array<String>("opacity", "layer");
  drawn.set(true);
  host.runLater();
  expect(log.takeStarting(in looks)).toEqual("layer 2 hidden = false");
  app.animate((): void => open.set(true), Animation({ duration: 0.4, curve: Curve.linear }));
  host.runLater();
  expect(log.takeStarting(in looks)).toEqual("layer 5 in 1\nlayer 5 hidden = true\nlayer 5 hidden = false");
}

@thread(main)
test "under animate, an Each key that comes back while it shrinks out takes its old child's place" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const items = rt.signal(Array<i32>(1, 2));
  const content: View = Column({
    children: Array<View>(
      Each<i32>({ items: move () => items.get(), key: (in item) => `${item}`, view: (item) => Text({ value: move () => `Item ${item()}` }) })
    ),
  });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  log.clear();
  const linear = Animation({ duration: 0.4, curve: Curve.linear });
  app.animate((): void => items.set(Array<i32>(2)), linear);
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.2);
  log.clear();
  app.animate((): void => items.set(Array<i32>(1, 2)), linear);
  host.runLater();
  window.tick(10.2);
  window.tick(10.4);
  window.tick(10.6);
  // Half gone, item 1 comes back: its old child goes at once and a new one grows from its height, with no second child beside it.
  expect(log.takeStarting(Array<String>("frame", "clip", "ticks", "remove"))).toEqual("remove 2\nframe 4 = 0,0 100x10\nclip 4 on\nframe 3 = 0,10 100x20\nframe 4 = 0,0 100x10\nframe 3 = 0,15 100x20\nframe 4 = 0,0 100x15\nframe 3 = 0,20 100x20\nframe 4 = 0,0 100x20\nclip 4 off\nticks end");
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

// Scheduled work in these tests: it logs, waits, and logs again.
@thread(main)
async function load(seen: Log): void {
  let lines = seen;
  lines.add("started");
  await delay(10);
  lines.add("loaded");
}

@thread(main)
test "scheduled work runs until it waits; when the App goes, the rest doesn't run" {
  let seen = new Log({ lines: Array<String>() });
  {
    let log = new Log({ lines: Array<String>() });
    const host = new RecordingHost(log);
    let app = App.withHost(host);
    app.schedule(async move (): void => await load(seen));
    expect(seen.take()).toEqual("started");
  }
  expect(seen.take()).toEqual("");   // cancelled where it waited
}

// The one test that publishes: a process publishes once.
@thread(main)
test "signal, memo, effect, schedule, and zapp/window's, zapp/screen's and the app's state calls use the app that published" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  const folder = "/tmp/zapp-app-test";
  let place = host.system;
  place.folder = copy folder;
  if (fs.exists(folder)) try fs.deleteTree(folder);
  let app = App.publishing(host);
  const count = signal(i32(1));
  const doubled = memo(move (): i32 => count.get() * 2);
  const name = signal("a", (in previous: String, in next: String): boolean => previous == next);
  const shout = memo(move (): String => `${name.get()}!`, (in previous: String, in next: String): boolean => previous == next);
  let seen = new Log({ lines: Array<String>() });
  effect(move (): void => seen.add(`${doubled.get()} ${shout.get()}`));
  app.settle();     // the app's flush runs the effect, so they share a runtime
  count.set(2);
  app.settle();
  name.set("a");    // equal, so nothing runs
  app.settle();
  animate((): void => count.set(3));
  app.settle();
  expect(seen.take()).toEqual("2 a!\n4 a!\n6 a!");
  const tripled = memo(move () => count.get(), async move (n: i32): String throws NotReady => {
    if (n > 100) throw NotReady.failed("too big");
    return `tripled ${n * 3}`;
  });
  effect(move (): void => seen.add(try tripled.get()));
  app.settle();
  count.set(4);
  app.settle();
  expect(seen.take()).toEqual("tripled 9\n8 a!\ntripled 12");
  const resets = signal(move (): i32 => count.get() * 10);
  const keeps = signal(move (in previous: Option<i32>): i32 => {
    count.get();
    return previous ?? 5;
  });
  resets.set(1);
  keeps.set(1);
  app.settle();
  count.set(5);
  app.settle();
  expect(resets.get()).toEqual(50);
  expect(keeps.get()).toEqual(1);
  const status = signal("idle");
  const content: View = Button({ title: move () => status.get(), onPress: move (): void => startRefresh(status) });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  log.clear();
  host.windows[0].press(1);
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 = loading");
  // A press opens a named window, with no App in reach, and the window calls
  // see it.
  app.windows(Array<NamedWindow>(
    NamedWindow({ name: "later", window: (key: String) => Window({ title: move () => `Later ${key}`, width: 200, height: 100, content: Text({ value: () => "Opened" }) }) })
  ));
  const opener: View = Button({ title: () => "Open", onPress: (): void => openWindow("later", "1") });
  app.open(Window({ title: () => "Launcher", width: 300, height: 200, content: opener }));
  log.clear();
  host.windows[1].press(1);
  expect(log.takeStarting(Array<String>("open", "title", "show"))).toEqual("open 200x100\ntitle Later 1\nshow");
  expect(host.windows.length).toEqual(usize(3));
  host.windows[2].change(WindowState({ fullscreen: false, minimized: false, zoomed: false, focused: true }));
  expect(listed(allWindows())).toEqual(": : later:1*");
  match (focusedWindow()) {
    some(open) => expect(open.key).toEqual("1");
    none => expect("no focused window").toEqual("later");
  }
  // The app's state and the displays are tracked: a view reading them
  // updates as the system changes.
  const system: View = Text({ value: () => `${appActive()} ${appearance() == Appearance.dark ? "dark" : "light"} ${allScreens().length}` });
  app.open(Window({ title: () => "System", width: 300, height: 200, content: system }));
  expect(log.takeStarting(Array<String>("text 1 ="))).toEqual("text 1 = true light 1");
  host.activate(false);
  expect(log.takeStarting(Array<String>("text 1 ="))).toEqual("text 1 = false light 1");
  host.changeAppearance(Appearance.dark);
  expect(log.takeStarting(Array<String>("text 1 ="))).toEqual("text 1 = false dark 1");
  host.changeScreens(Array<Screen>(testScreen(1, "Built-in", 0, 0, 1440, 900, true), testScreen(2, "Studio Display", 1440, -300, 2560, 1440, false)));
  expect(log.takeStarting(Array<String>("text 1 ="))).toEqual("text 1 = false dark 2");
  host.activate(false);   // no change: nothing redraws
  expect(log.takeStarting(Array<String>("text 1 ="))).toEqual("");
  // So are the user's languages and region.
  const spoken: View = Text({ value: () => {
    const all = languages();
    return `${all[0]} of ${all.length} in ${region()}`;
  } });
  app.open(Window({ title: () => "Languages", width: 300, height: 200, content: spoken }));
  expect(log.takeStarting(Array<String>("text 1 ="))).toEqual("text 1 = en-US of 1 in US");
  const moves = signal("");
  const rt = app.runtime();
  const listens = rt.root(move (): void => watch(() => region(), move (previous, next) => moves.set(`${moves.peek()}${previous} to ${next};`)));
  host.changeLocale(Locale({ languages: Array<String>("fr-CA", "en-US"), region: "US" }));
  expect(moves.peek()).toEqual("");   // the region is the same
  expect(log.takeStarting(Array<String>("text 1 ="))).toEqual("text 1 = fr-CA of 2 in US");
  host.changeLocale(Locale({ languages: Array<String>(), region: "CA" }));
  expect(log.takeStarting(Array<String>("text 1 ="))).toEqual("text 1 = en of 1 in CA");
  expect(moves.peek()).toEqual("US to CA;");
  host.changeLocale(Locale({ languages: Array<String>(), region: "CA" }));
  expect(log.takeStarting(Array<String>("text 1 ="))).toEqual("");
  match (primaryScreen()) {
    some(screen) => expect(screen.name).toEqual("Built-in");
    none => expect("no primary screen").toEqual("Built-in");
  }
  const before = seen.take();
  // A process no signed `zapp package` made finds no update, and has none to install.
  schedule(async move (): void => {
    const found = attempt await checkForUpdate();
    match (found) {
      success(update) => match (update) {
        some(newer) => seen.add(copy newer.version);
        none => seen.add("no update");
      }
      failure(error) => seen.add(copy error.message);
    }
    const downloaded = attempt await downloadUpdate();
    match (downloaded) {
      success => seen.add("downloaded");
      failure(error) => seen.add(copy error.message);
    }
    const installed = attempt await installUpdate();
    match (installed) {
      success => seen.add("installed");
      failure(error) => seen.add(copy error.message);
    }
  });
  expect(seen.take()).toEqual("no update\nno update to download: checkForUpdate() looks for one\nno update is ready: downloadUpdate() gets one");
  expect(updateReady() ?? "none").toEqual("none");
  expect(updateProgress() ?? -1).toEqual(f64(-1));
  // A window moved to another display shows it in allWindows().
  host.windows[3].moveToScreen(2);
  const windows = allWindows();
  expect(windows[3].screen).toEqual(u32(2));
  // Quitting saves what a setting was set to just before.
  const volume = setting("volume", i32(5));
  volume.set(7);
  expect(fs.exists(folder)).toEqual(false);
  app.quit(0);
  const saved = try fs.readText(`${folder}/settings.json`);
  expect(saved).toEqual("{\n  \"volume\": 7\n}\n");
  try fs.deleteTree(folder);
}

// A handler's work: what it writes before it waits shows when the press settles.
@thread(main)
function startRefresh(status: Signal<String>): void {
  schedule(async move (): void => {
    status.set("loading");
    await delay(10);
    status.set("loaded");
  });
}

@thread(main)
test "a pane's divider highlight follows its signal, and a pane without one asks for none" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const warns = rt.signal(false);
  const sidebar = Sidebar({ dividerHighlight: move () => warns.get() ? Color.danger : Color.accent });
  const content: View = Text({ value: () => "Main" });
  app.open(Window({ title: () => "Main", sidebar: sidebar, inspector: Inspector(), content: content }));
  const opened = log.take();
  expect(opened.contains("sidebar highlight accent")).toEqual(true);
  expect(opened.contains("inspector highlight")).toEqual(false);
  warns.set(true);
  rt.flush();
  expect(log.take()).toEqual("sidebar highlight danger");
}

@thread(main)
test "a window's sidebar and inspector are panes of their own, each laid out at its size" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const sidebar = Sidebar({ children: Array<View>(Text({ value: () => "Side" })) });
  const inspector = Inspector({ width: 300, padding: () => Insets.all(16), children: Array<View>(Text({ value: () => "Info" })) });
  const content: View = Text({ value: () => "Main" });
  app.open(Window({ title: () => "Main", width: 600, height: 400, sidebar: sidebar, inspector: inspector, content: content }));
  // Each root is laid out in turn; a pane's views wait for their own root.
  // Each pane's children stack in a column that fills it.
  expect(log.take()).toEqual("open 600x400, sidebar 220, inspector 300\ntext 1 in 0\nsidebar pane 2\ncontainer 3 in 2\ntext 4 in 3\ninspector pane 5\ncontainer 6 in 5\ntext 7 in 6\ntext 1 = Main\ntext 4 = Side\nsidebar limits 0 to 0\ntext 7 = Info\ninspector limits 0 to 0\ntitle Main\nframe 1 = 0,0 600x400\nframe 3 = 0,0 200x400\nframe 4 = 0,0 100x20\nframe 6 = 0,0 200x400\nframe 7 = 16,16 100x20\nshow");
}

@thread(main)
test "a pane's header is a row over its children, as high as the strip the window's buttons are in and clear of them" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const header: View = Row({ children: Array<View>(Text({ value: () => "Files" })) });
  const sidebar = Sidebar({ header: header, style: () => Style({ padding: Insets.all(10) }), children: Array<View>(Text({ value: () => "Side" })) });
  const content: View = Text({ value: () => "Main" });
  app.open(Window({ title: () => "Main", width: 600, height: 400, titleBar: TitleBar.hidden, sidebar: sidebar, content: content }));
  // View 3 is the header's row, with the app's own row in it, and 6 the column
  // of the children, which the pane's style is for.
  expect(log.takeStarting(Array<String>("open", "frame"))).toEqual("open 600x400, sidebar 220, sidebar header\nframe 1 = 0,0 600x400\nframe 3 = 0,0 200x32\nframe 4 = 0,6 200x20\nframe 5 = 0,0 100x20\nframe 6 = 0,32 200x368\nframe 7 = 10,10 100x20");
  let window = host.windows[0];
  window.floatButtons(Covered({ left: 78, height: 40 }));
  window.resize(600, 400);
  expect(log.takeStarting(Array<String>("frame"))).toEqual("frame 3 = 0,0 200x40\nframe 4 = 78,10 122x20\nframe 6 = 0,40 200x360");
  // Full screen takes the buttons with no resize after it. The row stays.
  window.floatButtons(Covered());
  window.change(WindowState({ fullscreen: true, minimized: false, zoomed: false, focused: false }));
  expect(log.takeStarting(Array<String>("frame"))).toEqual("frame 4 = 0,10 200x20");
}

@thread(main)
test "a pane's open signal is two-way" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const shown = rt.signal(true);
  const sidebar = Sidebar({ open: shown, children: Array<View>(Text({ value: () => "Side" })) });
  const content: View = Text({ value: () => "Main" });
  app.open(Window({ title: () => "Main", sidebar: sidebar, content: content }));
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

// A window that gets another size reports its state at once, as on Windows.
@thread(main)
test "what the window reports while effects run doesn't undo what the app set" {
  const log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const size = rt.signal(Size({ width: 400, height: 300 }));
  const side = rt.signal(true);
  const info = rt.signal(true);
  const content: View = Text({ value: () => "hi" });
  app.open(Window({ title: () => "Main", size: size, sidebar: Sidebar({ open: side }), inspector: Inspector({ open: info }), content: content }));
  host.runLater();
  const watched = Array<String>("window size", "sidebar shown", "inspector shown");
  let all = log;
  expect(all.takeStarting(in watched)).toEqual("");
  size.set(Size({ width: 500, height: 300 }));
  side.set(false);
  info.set(false);
  host.runLater();
  expect(all.takeStarting(in watched)).toEqual("window size 500x300\nsidebar shown false\ninspector shown false");
  expect(side.get() || info.get()).toEqual(false);
}

@thread(main)
test "a window's size is two-way: it opens there, the user's resize writes it, and a set resizes within its limits" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const size = rt.signal(Size({ width: 500, height: 400 }));
  const content: View = Text({ value: () => "Main" });
  app.open(Window({ title: () => "Main", size: size, minWidth: 300, minHeight: 200, maxWidth: 900, content: content }));
  expect(log.takeStarting(Array<String>("open", "window size"))).toEqual("open 500x400");
  // The user drags its edge.
  host.windows[0].resize(640, 480);
  expect(sized(size.get())).toEqual("640x480");
  host.runLater();
  expect(log.takeStarting(Array<String>("window size"))).toEqual("");
  size.set(Size({ width: 800, height: 600 }));
  host.runLater();
  expect(log.takeStarting(Array<String>("window size"))).toEqual("window size 800x600");
  // Past its limits, it takes the nearest size it can be.
  size.set(Size({ width: 2000, height: 100 }));
  host.runLater();
  expect(log.takeStarting(Array<String>("window size"))).toEqual("window size 900x200");
  expect(sized(size.get())).toEqual("900x200");
  // Full screen keeps its size.
  host.windows[0].change(WindowState({ fullscreen: true, minimized: false, zoomed: false, focused: false }));
  size.set(Size({ width: 400, height: 300 }));
  host.runLater();
  expect(log.takeStarting(Array<String>("window size"))).toEqual("");
  expect(sized(size.get())).toEqual("900x200");
}

@thread(main)
test "under animate, a window steps to its new size each tick, turning back from where it shows" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const size = rt.signal(Size({ width: 400, height: 300 }));
  const content: View = Text({ value: () => "Main" });
  app.open(Window({ title: () => "Main", size: size, content: content }));
  host.runLater();
  log.clear();
  app.animate((): void => size.set(Size({ width: 600, height: 500 })), Animation({ duration: 0.4, curve: Curve.linear }));
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.2);
  // The signal holds where it's going, not each step.
  expect(sized(size.get())).toEqual("600x500");
  expect(log.takeStarting(Array<String>("ticks", "window size"))).toEqual("ticks\nwindow size 400x300\nwindow size 500x400");
  // Sent back half way, it turns from there.
  app.animate((): void => size.set(Size({ width: 400, height: 300 })), Animation({ duration: 0.4, curve: Curve.linear }));
  host.runLater();
  window.tick(10.2);
  window.tick(10.4);
  window.tick(10.6);
  expect(log.takeStarting(Array<String>("ticks", "window size"))).toEqual("window size 500x400\nwindow size 450x350\nwindow size 400x300\nticks end");
  expect(sized(size.get())).toEqual("400x300");
}

function sized(size: Size): String {
  return `${i32(size.width)}x${i32(size.height)}`;
}

@thread(main)
test "a window's position is two-way: it opens there, the user's drag writes it, and a set moves it" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const position = rt.signal(Position({ x: 100, y: 80 }));
  const content: View = Text({ value: () => "Main" });
  app.open(Window({ title: () => "Main", position: position, content: content }));
  expect(log.takeStarting(Array<String>("at", "window position"))).toEqual("at 100,80");
  // The user drags it.
  host.windows[0].drag(300, 200);
  expect(placed(position.get())).toEqual("300,200");
  host.runLater();
  expect(log.takeStarting(Array<String>("window position"))).toEqual("");
  position.set(Position({ x: 50, y: 40 }));
  host.runLater();
  expect(log.takeStarting(Array<String>("window position"))).toEqual("window position 50,40");
  // Full screen keeps its place.
  host.windows[0].change(WindowState({ fullscreen: true, minimized: false, zoomed: false, focused: false }));
  position.set(Position({ x: 0, y: 0 }));
  host.runLater();
  expect(log.takeStarting(Array<String>("window position"))).toEqual("");
  expect(placed(position.get())).toEqual("50,40");
}

@thread(main)
function placing(host: RecordingHost): App {
  let app = App.withHost(host);
  app.windows(Array<NamedWindow>(
    NamedWindow({ name: "main", single: true, savePlacement: true, window: (key: String): Window => Window({ title: () => "Main", width: 500, height: 400, minWidth: 300, content: Text({ value: () => "Main" }) }) }),
    NamedWindow({ name: "other", window: (key: String): Window => Window({ title: () => "Other", width: 200, height: 100, content: Text({ value: () => "Other" }) }) })
  ));
  return app;
}

@thread(main)
test "a window with savePlacement opens where the user left it, also when the app runs again" {
  const folder = "/tmp/zapp-placement-test";
  if (fs.exists(folder)) try fs.deleteTree(folder);
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let system = host.system;
  system.folder = copy folder;
  const opens = Array<String>("open", "at", "zoomed");
  let app = placing(host);
  app.openName("main", "");
  app.openName("other", "");
  expect(log.takeStarting(in opens)).toEqual("open 500x400\nopen 200x100");
  // Only the user's changes are saved, and only for a window that asks.
  host.windows[1].drag(10, 60);
  app.settle();
  app.save();
  expect(fs.exists(folder)).toEqual(false);
  host.windows[0].drag(300, 200);
  host.windows[0].resize(640, 480);
  app.settle();
  host.windows[0].close();
  app.openName("main", "");
  expect(log.takeStarting(in opens)).toEqual("open 640x480\nat 300,200");
  // Zoomed, it's saved with the size and place it goes back to.
  host.windows[2].change(WindowState({ fullscreen: false, minimized: false, zoomed: true, focused: true }));
  host.windows[2].resize(1440, 843);
  app.settle();
  app.save();
  const saved = try fs.readText(`${folder}/windows.json`);
  expect(saved).toEqual("{\n  \"windows\": [{\"name\":\"main\",\"x\":300,\"y\":200,\"width\":640,\"height\":480,\"zoomed\":true}]\n}\n");
  const later = new RecordingHost(log);
  let again = later.system;
  again.folder = copy folder;
  let next = placing(later);
  next.openName("main", "");
  expect(log.takeStarting(in opens)).toEqual("open 640x480\nat 300,200\nzoomed true");
  try fs.deleteTree(folder);
}

@thread(main)
test "windows with a key take only the saved size, which the app's own size signal gets, and a smaller display limits it" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  const opens = Array<String>("open", "at");
  let app = App.withHost(host);
  const rt = app.runtime();
  const size = rt.signal(Size({ width: 200, height: 100 }));
  const shown = size;
  app.windows(Array<NamedWindow>(
    NamedWindow({ name: "note", savePlacement: true, window: move (key: String): Window => Window({ title: () => "Note", size: shown, content: Text({ value: () => "Note" }) }) })
  ));
  app.openName("note", "a");
  host.windows[0].drag(300, 200);
  host.windows[0].resize(640, 480);
  app.settle();
  app.openName("note", "b");
  expect(log.takeStarting(in opens)).toEqual("open 200x100\nopen 640x480");
  host.changeScreens(Array<Screen>(testScreen(1, "Small", 0, 0, 400, 300, true)));
  app.openName("note", "c");
  expect(log.takeStarting(in opens)).toEqual("open 400x243");
  expect(sized(size.get())).toEqual("400x243");
}

@thread(main)
test "under animate, a window steps to its new position each tick" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const position = rt.signal(Position({ x: 0, y: 0 }));
  const content: View = Text({ value: () => "Main" });
  app.open(Window({ title: () => "Main", position: position, content: content }));
  host.runLater();
  log.clear();
  app.animate((): void => position.set(Position({ x: 200, y: 100 })), Animation({ duration: 0.4, curve: Curve.linear }));
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.2);
  window.tick(10.4);
  // The signal holds where it's going, not each step.
  expect(placed(position.get())).toEqual("200,100");
  expect(log.takeStarting(Array<String>("ticks", "window position"))).toEqual("ticks\nwindow position 0,0\nwindow position 100,50\nwindow position 200,100\nticks end");
}

@thread(main)
test "a window slides to the middle, and its position says so once it's there" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const position = rt.signal(Position({ x: 0, y: 0 }));
  const main = new WindowRef();
  const content: View = Text({ value: () => "Main" });
  app.open(Window({ title: () => "Main", position: position, ref: main, content: content }));
  host.runLater();
  log.clear();
  main.slideTo(Position({ x: 200, y: 100 }));
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.1);
  host.runLater();
  expect(placed(position.get())).toEqual("0,0");
  main.slideTo(Position({ x: 200, y: 100 }));   // asked again on its way, it goes on
  window.tick(10.2);
  host.runLater();
  expect(placed(position.get())).toEqual("200,100");
  expect(log.takeStarting(Array<String>("ticks", "window position"))).toEqual("ticks\nwindow position 0,0\nwindow position 100,50\nwindow position 200,100\nticks end");
  window.cover();   // where nothing can step, it jumps
  main.slideTo(Position({ x: 0, y: 0 }));
  expect(log.takeStarting(Array<String>("ticks", "window position"))).toEqual("window position 0,0");
}

function placed(point: Position): String {
  return `${i32(point.x)},${i32(point.y)}`;
}

@thread(main)
test "onSleep and onWake run as the computer sleeps and wakes, and settle after" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const heard = rt.signal("");
  const content: View = Text({ value: move () => heard.get() });
  app.open(Window({ title: () => "Main", content: content }));
  expect(log.takeStarting(Array<String>("listen sleep"))).toEqual("");   // no handler yet: not asked for
  app.onSleep(move (): void => heard.set("sleeping"));
  app.onWake(move (): void => heard.set("awake"));
  expect(log.takeStarting(Array<String>("listen sleep"))).toEqual("listen sleep");   // once
  host.sleep();
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 = sleeping");
  host.wake();
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 = awake");
}

@thread(main)
test "a pane's limits follow the signals they read" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const widest = rt.signal(f32(320));
  const locked = rt.signal(false);
  const editing = rt.signal(false);
  const inspector = Inspector({
    minWidth: () => 240,
    maxWidth: move () => widest.get(),
    resizable: move () => !locked.get(),
    collapsible: move () => !editing.get(),
  });
  app.open(Window({ title: () => "Main", inspector: inspector, content: Spacer() }));
  expect(log.takeStarting(Array<String>("inspector limits"))).toEqual("inspector limits 240 to 320");
  widest.set(400);
  host.runLater();
  expect(log.takeStarting(Array<String>("inspector limits"))).toEqual("inspector limits 240 to 400");
  locked.set(true);
  editing.set(true);
  host.runLater();
  expect(log.takeStarting(Array<String>("inspector limits"))).toEqual("inspector limits fixed, can't hide");
}

@thread(main)
test "a window's buttons and always-on-top follow their closures, and no title bar reaches the platform" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const busy = rt.signal(true);
  const pinned = rt.signal(false);
  const content: View = Text({ value: () => "" });
  app.open(Window({
    title: () => "Timer",
    titleBar: TitleBar.none,
    closable: move () => !busy.get(),
    minimizable: () => false,
    zoomable: () => false,
    alwaysOnTop: move () => pinned.get(),
    content: content,
  }));
  expect(log.takeStarting(Array<String>("open", "button", "alwaysOnTop"))).toEqual("open 800x600, no title bar\nbutton close false\nbutton minimize false\nbutton zoom false\nalwaysOnTop false");
  busy.set(false);
  pinned.set(true);
  host.runLater();
  expect(log.takeStarting(Array<String>("button", "alwaysOnTop"))).toEqual("button close true\nalwaysOnTop true");
}

@thread(main)
test "what's behind a window and whether the mouse goes through it follow their closures, and only where given" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const clear = rt.signal(true);
  const locked = rt.signal(false);
  app.open(Window({
    title: () => "Timer",
    background: move () => clear.get() ? WindowBackground.clear : WindowBackground.blurred,
    clickThrough: move () => locked.get(),
    content: Spacer(),
  }));
  expect(log.takeStarting(Array<String>("open", "background", "clickThrough"))).toEqual("open 800x600, own background\nbackground clear\nclickThrough false");
  clear.set(false);
  locked.set(true);
  host.runLater();
  expect(log.takeStarting(Array<String>("background", "clickThrough"))).toEqual("background blurred\nclickThrough true");
  app.open(Window({ title: () => "Main", content: Spacer() }));
  expect(log.takeStarting(Array<String>("open", "background", "clickThrough"))).toEqual("open 800x600");
}

@thread(main)
test "a window's shortcuts run and settle while enabled; a disabled one says it didn't run" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const count = rt.signal(i32(0));
  const unlocked = rt.signal(false);
  const content: View = Text({ value: move () => `${count.get()}` });
  app.open(Window({
    title: () => "Main",
    shortcuts: Array<WindowShortcut>(
      WindowShortcut({ shortcut: Shortcut({ key: Key.k }), onPress: move (): void => count.set(count.get() + 1) }),
      WindowShortcut({
        shortcut: Shortcut({ key: Key.k, shift: true }),
        enabled: move () => unlocked.get(),
        onPress: move (): void => count.set(count.get() + 10),
      })
    ),
    content: content,
  }));
  expect(log.takeStarting(Array<String>("shortcuts"))).toEqual("shortcuts 2");
  let window = host.windows[0];
  expect(window.pressShortcut(0)).toEqual(true);
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 = 1");
  expect(window.pressShortcut(1)).toEqual(false);
  expect(count.get()).toEqual(1);
  unlocked.set(true);
  host.runLater();
  expect(window.pressShortcut(1)).toEqual(true);
  expect(log.takeStarting(Array<String>("text"))).toEqual("text 1 = 11");
}

@thread(main)
test "a toolbar's buttons press and settle, follow their label, icon and enabled, and its search field is two-way" {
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
        ToolbarItem.button(ToolbarButton({
          label: move () => count.get() < 2 ? "Add" : "Full",
          icon: move () => ImageSource.icon(count.get() < 2 ? Icon.add : Icon.check),
          enabled: move () => count.get() < 2,
          onPress: move (): void => count.set(count.get() + 1),
        })),
        ToolbarItem.flexibleSpace,
        ToolbarItem.search(ToolbarSearch({ value: query, onSubmit: move (): void => submits.set(submits.get() + 1) }))
      ),
      inspector: Array<ToolbarItem>(ToolbarItem.toggleInspector),
    }),
    content: content,
  }));
  expect(log.takeStarting(Array<String>("toolbar"))).toEqual("toolbar sidebar toggleSidebar, content button, content flexibleSpace, content search, inspector toggleInspector\ntoolbar label 1 = Add\ntoolbar icon 1 = symbol plus\ntoolbar enabled 1 = true\ntoolbar label 3 = Search\ntoolbar text 3 = ");
  let window = host.windows[0];
  window.pressToolbar(1);
  window.pressToolbar(1);
  expect(log.takeStarting(Array<String>("toolbar", "text"))).toEqual("text 1 = 1 \ntoolbar label 1 = Add\ntoolbar icon 1 = symbol plus\ntoolbar enabled 1 = true\ntext 1 = 2 \ntoolbar label 1 = Full\ntoolbar icon 1 = symbol checkmark\ntoolbar enabled 1 = false");
  window.editToolbar(3, "cat");
  expect(query.get()).toEqual("cat");
  window.submitToolbar(3);
  expect(submits.get()).toEqual(1);
  log.clear();   // the edit's own echo, which the field skips as it shows already
  query.set("dog");
  host.runLater();
  expect(log.takeStarting(Array<String>("toolbar"))).toEqual("toolbar text 3 = dog");
}

@thread(main)
test "a press opens the button's menu after onPress, and what's chosen there settles" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const count = rt.signal(i32(0));
  const items: @thread(main) () => Array<MenuItem> = move (): Array<MenuItem> => count.get() > 5
    ? Array<MenuItem>()
    : Array<MenuItem>(
      MenuItem.item({ title: () => "Add two", onSelect: move () => count.set(count.get() + 2) }),
      MenuItem.separator
    );
  const bar = items;
  const main = new WindowRef();
  main.showContextMenu(items());   // before it opens: nothing
  app.open(Window({
    title: () => "Main",
    ref: main,
    menu: Menu({ items: Array<MenuItem>(MenuItem.edit) }),
    toolbar: Toolbar({ content: Array<ToolbarItem>(
      ToolbarItem.flexibleSpace,
      ToolbarItem.button(ToolbarButton({ label: () => "More", menu: bar }))
    ) }),
    content: Column({ children: Array<View>(
      Text({ value: move () => `${count.get()}` }),
      Button({ title: () => "Sort", menu: items, onPress: move () => count.set(count.get() + 1) }),
      Pressable({ menu: items, content: (state: PressState): View => Text({ value: () => "Row" }) }),
      Button({ title: () => "Plain", onPress: () => {} })
    ) }),
  }));
  expect(log.takeStarting(Array<String>("menu", "button", "pressable"))).toEqual("button 3 in 1\npressable 4 in 1\nbutton 7 in 1\nmenu bar, 1 menus");
  let window = host.windows[0];
  window.press(3);
  expect(log.takeStarting(Array<String>("menu", "text"))).toEqual("text 2 = 1\nmenu under 3, 2 items");
  window.chooseItem(0);
  expect(log.takeStarting(Array<String>("menu", "text"))).toEqual("text 2 = 3");
  window.press(4);
  window.press(7);
  window.pressToolbar(1);
  main.showContextMenu(items());
  main.showContextMenu(items(), Position({ x: 40, y: 60 }));
  expect(log.takeStarting(Array<String>("menu"))).toEqual("menu under 4, 2 items\nmenu under tool 1, 2 items\nmenu at the pointer, 2 items\nmenu at 40,60, 2 items");
}

@thread(main)
test "a toolbar's search field takes the keyboard while its focused signal is true, and the user's moves set it" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const searching = rt.signal(true);
  const writing = rt.signal(false);
  const content: View = TextField({ value: rt.signal(""), focused: writing });
  app.open(Window({
    title: () => "Main",
    toolbar: Toolbar({ content: Array<ToolbarItem>(ToolbarItem.flexibleSpace, ToolbarItem.search(ToolbarSearch({ value: rt.signal(""), focused: searching }))) }),
    content: content,
  }));
  expect(log.takeStarting(Array<String>("toolbar focus"))).toEqual("toolbar focus 1 true");
  let window = host.windows[0];
  window.moveFocus(Option.some(1));   // the user clicks the field
  expect(searching.get()).toEqual(false);
  expect(writing.get()).toEqual(true);
  searching.set(true);                // Find, in the menu
  host.runLater();
  expect(log.takeStarting(Array<String>("toolbar focus", "focus"))).toEqual("toolbar focus 1 true");
  window.moveToSearch(1);
  expect(writing.get()).toEqual(false);
  expect(searching.get()).toEqual(true);
  searching.set(false);
  host.runLater();
  expect(log.takeStarting(Array<String>("toolbar focus", "focus"))).toEqual("toolbar focus 1 false");
}
