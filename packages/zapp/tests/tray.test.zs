// App.tray, App.dock and App.globalShortcuts over a RecordingHost: what each
// click and press does, and the icons following their signals, with no AppKit.
import { expect } from "std/test";
import { thread } from "std/thread";
import { Signal } from "signals";
import { View } from "../src/mount.zs";
import { Column, Show, Text } from "../src/view.zs";
import { ImageSource } from "../src/host.zs";
import { Icon, Symbol } from "../src/icon.zs";
import { Key, Menu, MenuEntry, MenuItem, Shortcut } from "../src/menu.zs";
import { App, AppOptions, Dock, GlobalShortcut, GlobalShortcutError, Tray } from "../src/zapp.zs";
import { Window } from "../src/window.zs";
import { Log, RecordingHost } from "./recording.zs";

@thread(main)
function oneItem(): Menu {
  return Menu({ items: Array<MenuItem>(MenuItem.item(MenuEntry({ title: () => "Open", onSelect: () => {} }))) });
}

@thread(main)
test "a tray shows its icon, title and tooltip, and follows their signals" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host, AppOptions({ quitsWithLastWindow: false }));
  const rt = app.runtime();
  const unread = rt.signal(3);
  const on = rt.signal(true);
  const titled = unread;   // a move closure takes what it captures
  const seen = unread;
  app.tray(Tray({
    icon: move () => on.get() ? ImageSource.icon(Icon.bolt) : ImageSource.symbol(Symbol({ apple: "bolt.slash" })),
    title: move () => `${titled.get()}`,
    tooltip: () => "Kitchen Sink",
    visible: move () => seen.get() > 0,
  }));
  expect(log.take()).toEqual("tray added\ntray icon symbol bolt\ntray title \"3\"\ntray tooltip \"Kitchen Sink\"\ntray visible true");
  unread.set(0);
  on.set(false);
  host.runLater();   // a write outside a callback settles after the current event
  expect(log.take()).toEqual("tray title \"0\"\ntray visible false\ntray icon symbol bolt.slash");
}

@thread(main)
test "a tray with only a menu opens it on any click" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  app.tray(Tray({ icon: () => ImageSource.icon(Icon.bolt), menu: oneItem() }));
  expect(log.takeStarting(Array<String>("tray menu"))).toEqual("tray menu, 1 items, on any click");
  host.trays[0].click(false);
  host.trays[0].click(true);
  expect(log.takeStarting(Array<String>("tray menu"))).toEqual("tray menu opens\ntray menu opens");
}

@thread(main)
test "a click opens and closes a tray's panel, and a right-click opens its menu" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const shown = rt.signal(false);
  app.tray(Tray({
    icon: () => ImageSource.icon(Icon.bolt),
    menu: oneItem(),
    panel: () => Text({ value: () => "Hi" }),
    panelOpen: shown,
  }));
  expect(log.takeStarting(Array<String>("tray menu", "tray panel"))).toEqual("tray menu, 1 items, on request\ntray panel window");
  host.trays[0].click(false);
  expect(shown.peek()).toEqual(true);
  expect(log.takeStarting(Array<String>("popover", "text", "size"))).toEqual("popover 2 at 1 bottom\ntext 3 in 2\ntext 3 = Hi\nsize 2 = 100x20");
  host.trays[0].click(true);
  expect(log.takeStarting(Array<String>("tray menu", "close"))).toEqual("tray menu opens");
  host.trays[0].click(false);
  expect(shown.peek()).toEqual(false);
  expect(log.takeStarting(Array<String>("close"))).toEqual("close 2");
}

// As GTK does in the middle of hiding the panel's window. Laying the panel out
// there opened it again.
@thread(main)
test "what the desktop says while a tray's panel closes lays out once the panel is out" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const shown = rt.signal(false);
  const front = rt.signal(true);
  const beside = shown;   // a move closure takes what it captures
  const read = front;
  const content: View = Column({
    children: Array<View>(
      Show({ when: move () => beside.get(), child: (): View => Text({ value: () => "Open" }) }),
      Text({ value: move () => read.get() ? "In front" : "Behind" })
    ),
  });
  app.open(Window({ title: () => "Main", content: content }));
  app.tray(Tray({ icon: () => ImageSource.icon(Icon.bolt), panel: () => Text({ value: () => "Hi" }), panelOpen: shown }));
  host.trays[0].click(false);
  const deactivates = host;
  match (host.trays[0].window) {
    some(window) => {
      let panel = window;
      panel.onClosing(2, move (): void => {
        let desktop = deactivates;
        front.set(false);
        desktop.activate(false);
      });
      log.clear();
      panel.dismiss(2);
    }
    none => expect("no window").toEqual("the panel's");
  }
  expect(log.take()).toEqual("remove 3\nclose 2\nremove 2 3\ntext 2 = Behind\nframe 2 = 0,0 100x20");
}

@thread(main)
test "onClick runs on a tray click, and a right-click opens the menu" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const clicks = rt.signal(0);
  const content: View = Text({ value: move () => `${clicks.get()} clicks` });
  app.open(Window({ title: () => "Main", content: content }));
  app.tray(Tray({ icon: () => ImageSource.icon(Icon.bolt), menu: oneItem(), onClick: move () => clicks.set(clicks.get() + 1) }));
  log.clear();
  host.trays[0].click(false);
  expect(log.takeStarting(Array<String>("text", "tray"))).toEqual("text 1 = 1 clicks");
  host.trays[0].click(true);
  expect(log.takeStarting(Array<String>("text", "tray"))).toEqual("tray menu opens");
}

@thread(main)
test "a second tray takes the first one's place" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  app.tray(Tray({ icon: () => ImageSource.icon(Icon.bolt) }));
  log.clear();
  app.tray(Tray({ icon: () => ImageSource.icon(Icon.star) }));
  expect(log.take()).toEqual("tray removed\ntray added\ntray icon symbol star");
}

@thread(main)
test "the Dock's badge and icon follow their signals, the badge is set again after a show, and a new Dock clears an old badge" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const unread = rt.signal(2);
  const settingsOpen = rt.signal(false);
  const counted = unread;
  app.dock(Dock({
    shown: move () => settingsOpen.get(),
    badge: move () => counted.get() > 0 ? `${counted.get()}` : "",
    menu: oneItem(),
  }));
  expect(log.take()).toEqual("dock menu, 1 items\ndock shown false\ndock badge \"2\"\ndock item \"Open\"");
  // macOS clears the badge when the icon comes back: it's set again after.
  settingsOpen.set(true);
  host.runLater();
  expect(log.take()).toEqual("dock shown true\ndock badge \"2\"");
  unread.set(0);
  host.runLater();
  expect(log.take()).toEqual("dock shown true\ndock badge \"\"");
  app.dock(Dock({}));
  unread.set(5);
  host.runLater();
  expect(log.take()).toEqual("dock menu, none\ndock badge \"\"");
}

@thread(main)
test "the bar on the icon follows its signal a hundredth at a time, and goes with its Dock" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const done: Signal<Option<f64>> = rt.signal(Option<f64>.none);
  app.dock(Dock({ progress: move () => done.get() }));
  const shows = Array<String>("dock progress");
  expect(log.takeStarting(in shows)).toEqual("");
  const steps = Array<f64>(0, 0.25, 0.2501, 1.5, -3);
  for (const step of steps) {
    done.set(Option.some(step));
    host.runLater();
  }
  expect(log.takeStarting(in shows)).toEqual("dock progress 0\ndock progress 25\ndock progress 100\ndock progress 0");
  done.set(Option.none);
  host.runLater();
  expect(log.takeStarting(in shows)).toEqual("dock progress -1");
  done.set(Option.some(0.5));
  host.runLater();
  app.dock(Dock({}));
  done.set(Option.some(0.75));
  host.runLater();
  expect(log.takeStarting(in shows)).toEqual("dock progress 50\ndock progress -1");
}

@thread(main)
test "a Dock menu is read again when a signal its titles read changes, and not once another Dock replaced it" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const playing = rt.signal(false);
  const read = playing;
  app.dock(Dock({ menu: Menu({ items: Array<MenuItem>(MenuItem.item(MenuEntry({ title: move () => read.get() ? "Pause" : "Play", onSelect: () => {} }))) }) }));
  log.clear();
  playing.set(true);
  host.runLater();
  expect(log.take()).toEqual("dock item \"Pause\"");
  app.dock(Dock({}));
  log.clear();
  playing.set(false);
  host.runLater();
  expect(log.take()).toEqual("");
}

@thread(main)
function refusal(result: Result<void, GlobalShortcutError>): String {
  match (result) {
    success => return "registered";
    failure(error) => return copy error.message;
  }
}

@thread(main)
test "global shortcuts run and settle, the last call wins, and a key named twice throws naming it" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const pressed = rt.signal("none");
  const shown = pressed;
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: Text({ value: move () => shown.get() }) }));
  log.clear();
  const toJ = pressed;
  const toSpace = pressed;
  const first = attempt app.globalShortcuts(Array<GlobalShortcut>(
    GlobalShortcut({ shortcut: Shortcut({ key: Key.j, control: true, option: true }), title: "Jump to it", onPress: move () => toJ.set("J") }),
    GlobalShortcut({ shortcut: Shortcut({ key: Key.space, command: false, option: true }), onPress: move () => toSpace.set("Space") }),
  ));
  expect(refusal(first)).toEqual("registered");
  expect(log.take()).toEqual("global shortcuts [⌃⌥⌘ Key.j \"Jump to it\", ⌥ Key.space]");
  host.pressGlobal(1);
  expect(log.take()).toEqual("text 1 = Space");
  const toK = pressed;
  const again = pressed;
  const second = attempt app.globalShortcuts(Array<GlobalShortcut>(
    GlobalShortcut({ shortcut: Shortcut({ key: Key.k }), onPress: move () => toK.set("K") }),
    GlobalShortcut({ shortcut: Shortcut({ key: Key.k }), onPress: move () => again.set("K again") }),
  ));
  expect(refusal(second)).toEqual("The system refused the global shortcut ⌘ Key.k. This app already registered it, as when the array names it twice, another app has it on Windows, or a Linux desktop has no global shortcuts for this app. The rest work.");
  expect(log.take()).toEqual("global shortcuts [⌘ Key.k, ⌘ Key.k]");
  host.pressGlobal(0);
  expect(log.take()).toEqual("text 1 = K");
  host.pressGlobal(5);   // not one of them: nothing runs
  expect(log.take()).toEqual("");
}
