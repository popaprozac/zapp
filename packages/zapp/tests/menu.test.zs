// Menus are built but never installed, so nothing shows on screen. Items run
// through NSApplication, so each test makes sure it exists.
import { expect } from "std/test";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import objc from "std/objc";
import { ContextMenu, Key, Menu, MenuHooks, MenuItem, MenuRole, NativeMenu, Shortcut, attachContextMenu, buildMenu, defaultMenu } from "../src/menu.zs";

class Calls {
  selected: i32;
  settled: i32;
  quits: i32;

  function chose(inout this): void {
    this.selected = this.selected + 1;
  }

  function settle(inout this): void {
    this.settled = this.settled + 1;
  }

  function quit(inout this): void {
    this.quits = this.quits + 1;
  }
}

function submenu(in bar: WebKit.NSMenu, index: isize): WebKit.NSMenu on thread.main {
  const holder = bar.itemAtIndex(index);
  if (holder != null) {
    const menu = holder.submenu;
    if (menu != null) return menu;
  }
  return WebKit.NSMenu.alloc().initWithTitle("missing");
}

function item(in menu: WebKit.NSMenu, index: isize): WebKit.NSMenuItem on thread.main {
  const found = menu.itemAtIndex(index);
  if (found != null) return found;
  return WebKit.NSMenuItem.alloc().init();
}

function keyOf(in item: WebKit.NSMenuItem): u16 on thread.main {
  const key = item.keyEquivalent;
  return key.characterAtIndex(0);
}

function command(): WebKit.NSEventModifierFlags {
  return WebKit.NSEventModifierFlagCommand;
}

function pressKey(in menu: WebKit.NSMenu, characters: String, flags: WebKit.NSEventModifierFlags): boolean on thread.main {
  const event = WebKit.NSEvent.keyEventWithType(
    WebKit.NSEventTypeKeyDown,
    location: WebKit.NSMakePoint(0, 0), modifierFlags: flags,
    timestamp: 0, windowNumber: 0, context: null,
    characters: characters, charactersIgnoringModifiers: characters,
    isARepeat: false, keyCode: 0
  );
  if (event == null) return false;
  return menu.performKeyEquivalent(event);
}

function notes(calls: Calls): Menu on thread.main {
  return Menu({ items: Array<MenuItem>(
    MenuItem.submenu({ title: "Notes", items: Array<MenuItem>(MenuItem.role(MenuRole.quit)) }),
    MenuItem.submenu({ title: "File", items: Array<MenuItem>(
      MenuItem.item({ title: () => "New Note", shortcut: Shortcut({ key: Key.n }), onSelect: move () => calls.chose() }),
      MenuItem.item({ title: () => "Delete Note", shortcut: Shortcut({ key: Key.d, shift: true }), onSelect: () => {} }),
      MenuItem.separator,
      MenuItem.submenu({ title: "Export", items: Array<MenuItem>(
        MenuItem.item({ title: () => "As Text", onSelect: () => {} })
      )})
    )}),
    MenuItem.submenu({ title: "View", items: Array<MenuItem>(
      MenuItem.item({ title: () => "Show Sidebar", shortcut: Shortcut({ key: Key.s, control: true }), onSelect: () => {} }),
      MenuItem.item({ title: () => "Back", shortcut: Shortcut({ key: Key.left, option: true }), onSelect: () => {} }),
      MenuItem.item({ title: () => "Refresh", shortcut: Shortcut({ key: Key.f5, command: false }), onSelect: () => {} })
    )})
  )});
}

test "a menu bar holds its submenus and items in order" on thread.main {
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const menu = notes(calls);
  const bar = buildMenu(in menu, move () => calls.settle(), move () => calls.quit());
  const native = bar.native;
  expect(native.numberOfItems).toEqual(3);
  const file = submenu(in native, 1);
  const fileTitle: String = file.title;
  expect(fileTitle).toEqual("File");
  expect(file.numberOfItems).toEqual(4);
  const first: String = item(in file, 0).title;
  expect(first).toEqual("New Note");
  expect(item(in file, 2).separatorItem).toEqual(true);
  const exports = submenu(in file, 3);
  const exported: String = item(in exports, 0).title;
  expect(exported).toEqual("As Text");
}

test "a shortcut sets the item's key and modifiers" on thread.main {
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const menu = notes(calls);
  const bar = buildMenu(in menu, move () => calls.settle(), move () => calls.quit());
  const native = bar.native;
  const file = submenu(in native, 1);
  const view = submenu(in native, 2);
  const newNote = item(in file, 0);
  const newKey: String = newNote.keyEquivalent;
  expect(newKey).toEqual("n");
  expect(newNote.keyEquivalentModifierMask == command()).toEqual(true);
  const deleteNote = item(in file, 1);
  expect(deleteNote.keyEquivalentModifierMask == (command() | WebKit.NSEventModifierFlagShift)).toEqual(true);
  const sidebar = item(in view, 0);
  expect(sidebar.keyEquivalentModifierMask == (command() | WebKit.NSEventModifierFlagControl)).toEqual(true);
  const back = item(in view, 1);
  expect(keyOf(in back)).toEqual(0xF702);
  expect(back.keyEquivalentModifierMask == (command() | WebKit.NSEventModifierFlagOption)).toEqual(true);
  const refresh = item(in view, 2);
  expect(keyOf(in refresh)).toEqual(0xF708);
  expect(refresh.keyEquivalentModifierMask == (command() ^ command())).toEqual(true);
  const exports = submenu(in file, 3);
  const exportItem = item(in exports, 0);
  const noKey: String = exportItem.keyEquivalent;
  expect(noKey).toEqual("");
}

test "choosing an item runs onSelect, then settles" on thread.main {
  const application = WebKit.NSApplication.sharedApplication;
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const menu = notes(calls);
  const bar = buildMenu(in menu, move () => calls.settle(), move () => calls.quit());
  const native = bar.native;
  const file = submenu(in native, 1);
  file.performActionForItemAtIndex(0);
  expect(calls.selected).toEqual(1);
  expect(calls.settled).toEqual(1);
}

test "an item's shortcut runs it" on thread.main {
  const application = WebKit.NSApplication.sharedApplication;
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const menu = notes(calls);
  const bar = buildMenu(in menu, move () => calls.settle(), move () => calls.quit());
  const native = bar.native;
  const file = submenu(in native, 1);
  expect(pressKey(in file, "n", command())).toEqual(true);
  expect(calls.selected).toEqual(1);
  expect(pressKey(in file, "x", command())).toEqual(false);
  expect(calls.selected).toEqual(1);
}

test "quit is titled for the app, takes Cmd-Q, and quits through the app" on thread.main {
  const application = WebKit.NSApplication.sharedApplication;
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const menu = notes(calls);
  const bar = buildMenu(in menu, move () => calls.settle(), move () => calls.quit());
  const native = bar.native;
  const app = submenu(in native, 0);
  const quit = item(in app, 0);
  const name: String = WebKit.NSProcessInfo.processInfo.processName;
  const title: String = quit.title;
  expect(title).toEqual(`Quit ${name}`);
  const key: String = quit.keyEquivalent;
  expect(key).toEqual("q");
  expect(pressKey(in app, "q", command())).toEqual(true);
  expect(calls.quits).toEqual(1);
  expect(calls.settled).toEqual(0);
}

function keyText(item: WebKit.NSMenuItem): String on thread.main {
  const key: String = item.keyEquivalent;
  return key;
}

function titleOf(item: WebKit.NSMenuItem): String on thread.main {
  const title: String = item.title;
  return title;
}

test "the default bar is the app, Edit, and Window menus with AppKit's shortcuts" on thread.main {
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const menu = defaultMenu();
  const bar = buildMenu(in menu, move () => calls.settle(), move () => calls.quit());
  const native = bar.native;
  expect(native.numberOfItems).toEqual(3);
  const name: String = WebKit.NSProcessInfo.processInfo.processName;

  const app = submenu(in native, 0);
  expect(app.numberOfItems).toEqual(9);
  expect(titleOf(item(in app, 0))).toEqual(`About ${name}`);
  expect(titleOf(item(in app, 2))).toEqual("Services");
  const hide = item(in app, 4);
  expect(titleOf(hide)).toEqual(`Hide ${name}`);
  expect(keyText(hide)).toEqual("h");
  const others = item(in app, 5);
  expect(keyText(others)).toEqual("h");
  expect(others.keyEquivalentModifierMask == (command() | WebKit.NSEventModifierFlagOption)).toEqual(true);
  expect(titleOf(item(in app, 6))).toEqual("Show All");
  expect(keyText(item(in app, 8))).toEqual("q");

  const edit = submenu(in native, 1);
  const editTitle: String = edit.title;
  expect(editTitle).toEqual("Edit");
  expect(edit.numberOfItems).toEqual(7);
  const undo = item(in edit, 0);
  expect(keyText(undo)).toEqual("z");
  expect(undo.keyEquivalentModifierMask == command()).toEqual(true);
  const redo = item(in edit, 1);
  expect(keyText(redo)).toEqual("z");
  expect(redo.keyEquivalentModifierMask == (command() | WebKit.NSEventModifierFlagShift)).toEqual(true);
  expect(item(in edit, 2).separatorItem).toEqual(true);
  expect(keyText(item(in edit, 3))).toEqual("x");
  expect(keyText(item(in edit, 4))).toEqual("c");
  expect(keyText(item(in edit, 5))).toEqual("v");
  expect(keyText(item(in edit, 6))).toEqual("a");

  const window = submenu(in native, 2);
  const windowTitle: String = window.title;
  expect(windowTitle).toEqual("Window");
  expect(window.numberOfItems).toEqual(4);
  expect(keyText(item(in window, 0))).toEqual("m");
  expect(titleOf(item(in window, 1))).toEqual("Zoom");
  expect(titleOf(item(in window, 3))).toEqual("Bring All to Front");
}

// Selectors are compared into a boolean first: inside expect(...) the
// comparison doesn't compile yet.
test "standard items have no target and send AppKit's actions" on thread.main {
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const menu = Menu({ items: Array<MenuItem>(
    MenuItem.app,
    MenuItem.edit,
    MenuItem.submenu({ title: "File", items: Array<MenuItem>(MenuItem.role(MenuRole.close)) }),
    MenuItem.window
  )});
  const bar = buildMenu(in menu, move () => calls.settle(), move () => calls.quit());
  const native = bar.native;
  const app = submenu(in native, 0);
  const edit = submenu(in native, 1);
  const file = submenu(in native, 2);
  const window = submenu(in native, 3);
  const copy = item(in edit, 4);
  expect(copy.target == null).toEqual(true);
  const close = item(in file, 0);
  expect(keyText(close)).toEqual("w");
  const sends: Array<boolean> = Array<boolean>(
    item(in app, 0).action == objc.action("orderFrontStandardAboutPanel:"),
    item(in app, 4).action == objc.action("hide:"),
    item(in app, 5).action == objc.action("hideOtherApplications:"),
    item(in app, 6).action == objc.action("unhideAllApplications:"),
    item(in edit, 0).action == objc.action("undo:"),
    item(in edit, 1).action == objc.action("redo:"),
    item(in edit, 3).action == objc.action("cut:"),
    copy.action == objc.action("copy:"),
    item(in edit, 5).action == objc.action("paste:"),
    item(in edit, 6).action == objc.action("selectAll:"),
    close.action == objc.action("performClose:"),
    item(in window, 0).action == objc.action("performMiniaturize:"),
    item(in window, 1).action == objc.action("performZoom:"),
    item(in window, 3).action == objc.action("arrangeInFront:")
  );
  let index: usize = 0;
  while (index < sends.length) {
    expect(sends[index]).toEqual(true);
    index = index + 1;
  }
  const wrong: boolean = copy.action == objc.action("paste:");
  expect(wrong).toEqual(false);
}

test "the bar keeps its Services and Window menus for AppKit to fill" on thread.main {
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const plain = notes(calls);
  const without = buildMenu(in plain, move () => calls.settle(), move () => calls.quit());
  expect(without.services == null).toEqual(true);
  expect(without.windows == null).toEqual(true);
  const menu = defaultMenu();
  const bar = buildMenu(in menu, move () => calls.settle(), move () => calls.quit());
  const services = bar.services;
  const windows = bar.windows;
  expect(services != null).toEqual(true);
  expect(windows != null).toEqual(true);
  if (services != null) {
    const title: String = services.title;
    expect(title).toEqual("Services");
  }
  if (windows != null) {
    const title: String = windows.title;
    expect(title).toEqual("Window");
  }
}

test "AppKit enables a standard item only when something handles its action" on thread.main {
  const application = WebKit.NSApplication.sharedApplication;
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const menu = defaultMenu();
  const bar = buildMenu(in menu, move () => calls.settle(), move () => calls.quit());
  const native = bar.native;
  const app = submenu(in native, 0);
  const edit = submenu(in native, 1);
  app.update();
  edit.update();
  expect(item(in app, 0).enabled).toEqual(true);    // NSApplication answers About
  expect(item(in edit, 4).enabled).toEqual(false);  // nothing to copy from
}

// Plain app state, no signals.
class Session on thread.main {
  signedIn: boolean;

  function signIn(inout this): void {
    this.signedIn = true;
  }
}

function rowItems(session: Session, calls: Calls): Array<MenuItem> on thread.main {
  let items = Array<MenuItem>(MenuItem.item({ title: () => "Rename", onSelect: move () => calls.chose() }));
  if (session.signedIn) items.push(MenuItem.item({ title: () => "Share", onSelect: () => {} }));
  return items;
}

function menuOf(in view: WebKit.NSView): WebKit.NSMenu on thread.main {
  const menu = view.menu;
  if (menu != null) return menu;
  return WebKit.NSMenu.alloc().initWithTitle("missing");
}

test "a view gets a context menu that AppKit asks to build" on thread.main {
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const session = new Session({ signedIn: false });
  const view = WebKit.NSView.alloc().initWithFrame(WebKit.NSMakeRect(0, 0, 10, 10));
  const delegate = attachContextMenu(view, move () => rowItems(session, calls), move () => calls.settle(), move () => calls.quit());
  expect(view.menu != null).toEqual(true);
  const menu = menuOf(in view);
  expect(menu.delegate != null).toEqual(true);
  expect(menu.numberOfItems).toEqual(0);
}

test "a context menu is built from its closure each time it opens" on thread.main {
  const application = WebKit.NSApplication.sharedApplication;
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const session = new Session({ signedIn: false });
  const menu = WebKit.NSMenu.alloc().initWithTitle("");
  const source = new ContextMenu({
    items: move () => rowItems(session, calls),
    built: new NativeMenu({
      native: menu,
      connections: Array<objc.Connection>(),
      hooks: new MenuHooks({ settle: move () => calls.settle(), quit: move () => calls.quit() }),
      services: null,
      windows: null,
    }),
  });
  source.needsUpdate(in menu);
  expect(menu.numberOfItems).toEqual(1);
  let live = session;
  live.signIn();
  source.needsUpdate(in menu);
  expect(menu.numberOfItems).toEqual(2);
  const shared: String = item(in menu, 1).title;
  expect(shared).toEqual("Share");
  menu.performActionForItemAtIndex(0);
  expect(calls.selected).toEqual(1);
  expect(calls.settled).toEqual(1);
}
