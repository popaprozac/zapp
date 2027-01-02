// Menus are built but never installed, so nothing shows on screen. Items run
// through NSApplication, so each test makes sure it exists.
import { expect } from "std/test";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import objc from "std/objc";
import { ContextMenu, MenuBar, MenuHooks, NativeMenu, attachContextMenu, buildMenu, buildPageMenu } from "../src/macos/menu.zs";
import { dropPageNavigation } from "../src/macos/page.zs";
import { makeToolbar } from "../src/macos/toolbar.zs";
import { Runtime, RuntimeOptions } from "signals";
import { ToolbarGroup, ToolbarKind, ToolbarSlot } from "../src/host.zs";
import { Icon, ImageSource } from "../src/icon.zs";
import { Key, Menu, MenuItem, MenuRole, Shortcut, defaultMenu } from "../src/menu.zs";
import { PageMenuItem } from "../src/platform.zs";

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

@thread(main)
function submenu(in bar: WebKit.NSMenu, index: isize): WebKit.NSMenu {
  const holder = bar.itemAtIndex(index);
  if (holder != null) {
    const menu = holder.submenu;
    if (menu != null) return menu;
  }
  return WebKit.NSMenu.alloc().initWithTitle("missing");
}

@thread(main)
function item(in menu: WebKit.NSMenu, index: isize): WebKit.NSMenuItem {
  const found = menu.itemAtIndex(index);
  if (found != null) return found;
  return WebKit.NSMenuItem.alloc().init();
}

@thread(main)
function keyOf(in item: WebKit.NSMenuItem): u16 {
  const key = item.keyEquivalent;
  return key.characterAtIndex(0);
}

function command(): WebKit.NSEventModifierFlags {
  return WebKit.NSEventModifierFlagCommand;
}

@thread(main)
function keyEvent(characters: String, flags: WebKit.NSEventModifierFlags): WebKit.NSEvent | null {
  return WebKit.NSEvent.keyEventWithType(
    WebKit.NSEventTypeKeyDown,
    location: WebKit.NSMakePoint(0, 0), modifierFlags: flags,
    timestamp: 0, windowNumber: 0, context: null,
    characters: characters, charactersIgnoringModifiers: characters,
    isARepeat: false, keyCode: 0
  );
}

@thread(main)
function pressKey(in menu: WebKit.NSMenu, characters: String, flags: WebKit.NSEventModifierFlags): boolean {
  const event = keyEvent(characters, flags);
  if (event == null) return false;
  return menu.performKeyEquivalent(event);
}

@thread(main)
function notes(calls: Calls): Menu {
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

@thread(main)
test "a menu bar holds its submenus and items in order" {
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

@thread(main)
test "a shortcut sets the item's key and modifiers" {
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

@thread(main)
test "choosing an item runs onSelect, then settles" {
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

@thread(main)
test "an item's shortcut runs it" {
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

@thread(main)
test "quit is titled for the app, takes Cmd-Q, and quits through the app" {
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

@thread(main)
function keyText(item: WebKit.NSMenuItem): String {
  const key: String = item.keyEquivalent;
  return key;
}

@thread(main)
function titleOf(item: WebKit.NSMenuItem): String {
  const title: String = item.title;
  return title;
}

@thread(main)
test "the default bar is the app, Edit, and Window menus with AppKit's shortcuts" {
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
  expect(window.numberOfItems).toEqual(5);
  expect(titleOf(item(in window, 0))).toEqual("Close");
  expect(keyText(item(in window, 0))).toEqual("w");
  expect(keyText(item(in window, 1))).toEqual("m");
  expect(titleOf(item(in window, 2))).toEqual("Zoom");
  expect(titleOf(item(in window, 4))).toEqual("Bring All to Front");
}

@thread(main)
test "standard items have no target and send AppKit's actions" {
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
  // About is Zapp's, as the panel also shows what zapp.json says of the app.
  expect(item(in app, 0).target == null).toEqual(false);
  expect(item(in app, 4).action == objc.action("hide:")).toEqual(true);
  expect(item(in app, 5).action == objc.action("hideOtherApplications:")).toEqual(true);
  expect(item(in app, 6).action == objc.action("unhideAllApplications:")).toEqual(true);
  expect(item(in edit, 0).action == objc.action("undo:")).toEqual(true);
  expect(item(in edit, 1).action == objc.action("redo:")).toEqual(true);
  expect(item(in edit, 3).action == objc.action("cut:")).toEqual(true);
  expect(copy.action == objc.action("copy:")).toEqual(true);
  expect(item(in edit, 5).action == objc.action("paste:")).toEqual(true);
  expect(item(in edit, 6).action == objc.action("selectAll:")).toEqual(true);
  expect(close.action == objc.action("performClose:")).toEqual(true);
  expect(item(in window, 0).action == objc.action("performClose:")).toEqual(true);
  expect(item(in window, 1).action == objc.action("performMiniaturize:")).toEqual(true);
  expect(item(in window, 2).action == objc.action("performZoom:")).toEqual(true);
  expect(item(in window, 4).action == objc.action("arrangeInFront:")).toEqual(true);
  expect(copy.action == objc.action("paste:")).toEqual(false);
}

@thread(main)
test "the bar keeps its Services and Window menus for AppKit to fill" {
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

@thread(main)
test "AppKit enables a standard item only when something handles its action" {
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
@thread(main)
class Session {
  signedIn: boolean;

  function signIn(inout this): void {
    this.signedIn = true;
  }
}

@thread(main)
function rowItems(session: Session, calls: Calls): Array<MenuItem> {
  let items = Array<MenuItem>(MenuItem.item({ title: () => "Rename", onSelect: move () => calls.chose() }));
  if (session.signedIn) items.push(MenuItem.item({ title: () => "Share", onSelect: () => {} }));
  return items;
}

@thread(main)
function menuOf(in view: WebKit.NSView): WebKit.NSMenu {
  const menu = view.menu;
  if (menu != null) return menu;
  return WebKit.NSMenu.alloc().initWithTitle("missing");
}

@thread(main)
test "a view gets a context menu that AppKit asks to build" {
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const session = new Session({ signedIn: false });
  const view = WebKit.NSView.alloc().initWithFrame(WebKit.NSMakeRect(0, 0, 10, 10));
  const delegate = attachContextMenu(view, move () => rowItems(session, calls), move () => calls.settle(), move () => calls.quit());
  expect(view.menu != null).toEqual(true);
  const menu = menuOf(in view);
  expect(menu.delegate != null).toEqual(true);
  expect(menu.numberOfItems).toEqual(0);
}

@thread(main)
test "a context menu is built from its closure each time it opens" {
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
  session.signIn();
  source.needsUpdate(in menu);
  expect(menu.numberOfItems).toEqual(2);
  const shared: String = item(in menu, 1).title;
  expect(shared).toEqual("Share");
  menu.performActionForItemAtIndex(0);
  expect(calls.selected).toEqual(1);
  expect(calls.settled).toEqual(1);
}

// Plain app state, no signals: AppKit asks the closures each time.
@thread(main)
class Doc {
  name: String;
  dirty: boolean;
  pinned: boolean;
  advanced: boolean;

  function edit(inout this, name: String): void {
    this.name = name;
    this.dirty = true;
    this.pinned = true;
  }

  function showAdvanced(inout this, shown: boolean): void {
    this.advanced = shown;
  }
}

@thread(main)
function docMenu(doc: Doc, calls: Calls): Menu {
  return Menu({ items: Array<MenuItem>(
    MenuItem.submenu({ title: "File", items: Array<MenuItem>(
      MenuItem.item({ title: move () => `Save ${doc.name}`, enabled: move () => doc.dirty, shortcut: Shortcut({ key: Key.s }), onSelect: move () => calls.chose() }),
      MenuItem.item({ title: () => "Pinned", checked: move () => doc.pinned, onSelect: () => {} }),
      MenuItem.item({ title: () => "Debug", visible: move () => doc.advanced, shortcut: Shortcut({ key: Key.d }), onSelect: move () => calls.chose() })
    )})
  )});
}

@thread(main)
test "an item's title, checkmark, and enabled state follow its closures each time the menu opens" {
  const application = WebKit.NSApplication.sharedApplication;
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const doc = new Doc({ name: "Notes", dirty: false, pinned: false, advanced: false });
  const menu = docMenu(doc, calls);
  const bar = buildMenu(in menu, move () => calls.settle(), move () => calls.quit());
  const native = bar.native;
  const file = submenu(in native, 0);
  file.update();
  const save = item(in file, 0);
  const pinned = item(in file, 1);
  expect(titleOf(save)).toEqual("Save Notes");
  expect(save.enabled).toEqual(false);
  expect(pinned.state == WebKit.NSControlStateValueOff).toEqual(true);
  doc.edit("Todo");
  file.update();
  expect(titleOf(save)).toEqual("Save Todo");
  expect(save.enabled).toEqual(true);
  expect(pinned.state == WebKit.NSControlStateValueOn).toEqual(true);
}

@thread(main)
function checked(item: WebKit.NSMenuItem): boolean {
  return item.state == WebKit.NSControlStateValueOn;
}

@thread(main)
test "a picker shows its options with a checkmark at the chosen one, and choosing another sets the signal" {
  const application = WebKit.NSApplication.sharedApplication;
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const rt = new Runtime(RuntimeOptions());
  const sort = rt.signal(usize(1));
  const names = rt.signal(usize(3));
  const menu = Menu({ items: Array<MenuItem>(
    MenuItem.item({ title: () => "New", onSelect: () => {} }),
    MenuItem.picker({ selection: sort, options: move () => names.get() == 3 ? Array<String>("Name", "Date", "Size") : Array<String>("Title") })
  )});
  const bar = buildMenu(in menu, move () => calls.settle(), move () => calls.quit());
  const native = bar.native;
  native.update();
  expect(native.numberOfItems).toEqual(4);
  expect(titleOf(item(in native, 2))).toEqual("Date");
  expect(checked(item(in native, 1))).toEqual(false);
  expect(checked(item(in native, 2))).toEqual(true);
  native.performActionForItemAtIndex(3);
  rt.flush();
  expect(sort.get()).toEqual(2);
  expect(calls.settled).toEqual(1);
  native.update();
  expect(checked(item(in native, 2))).toEqual(false);
  expect(checked(item(in native, 3))).toEqual(true);
  names.set(1);
  rt.flush();
  native.update();
  expect(titleOf(item(in native, 1))).toEqual("Title");
  expect(item(in native, 1).hidden).toEqual(false);
  expect(item(in native, 3).hidden).toEqual(true);
}

@thread(main)
test "an item shows its icon and its tooltip, which follow their closures, and a submenu shows its icon" {
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const session = new Session({ signedIn: false });
  const menu = Menu({ items: Array<MenuItem>(
    MenuItem.item({
      title: () => "Door",
      icon: move () => ImageSource.icon(session.signedIn ? Icon.unlock : Icon.lock),
      tooltip: move () => session.signedIn ? "Open" : "Shut",
      onSelect: () => {},
    }),
    MenuItem.submenu({ title: "More", icon: () => ImageSource.icon(Icon.more), items: Array<MenuItem>(MenuItem.separator) }),
    MenuItem.item({ title: () => "Plain", onSelect: () => {} })
  )});
  const bar = buildMenu(in menu, move () => calls.settle(), move () => calls.quit());
  const native = bar.native;
  const door = item(in native, 0);
  const shut: String = door.toolTip ?? "none";
  expect(shut).toEqual("Shut");
  const before = door.image;
  expect(before != null).toEqual(true);
  session.signIn();
  native.update();
  const open: String = door.toolTip ?? "none";
  expect(open).toEqual("Open");
  const after = door.image;
  if (before != null && after != null) expect(before.isEqual(after)).toEqual(false);
  expect(item(in native, 1).image != null).toEqual(true);
  expect(item(in native, 2).image == null).toEqual(true);
  expect(item(in native, 2).toolTip == null).toEqual(true);
}

@thread(main)
function front(): String {
  const bar = WebKit.NSApplication.sharedApplication.mainMenu;
  if (bar == null) return "none";
  return titleOf(item(in bar, 0));
}

@thread(main)
function named(title: String, calls: Calls): NativeMenu {
  const menu = Menu({ items: Array<MenuItem>(MenuItem.submenu({ title: copy title, items: Array<MenuItem>() })) });
  return buildMenu(in menu, move () => calls.settle(), move () => calls.quit());
}

@thread(main)
test "the bar is the front window's own, or the app's" {
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  let bar = new MenuBar();
  bar.setApp(named("App", calls));
  expect(front()).toEqual("App");
  bar.setFront(Option.some(named("Editor", calls)));
  expect(front()).toEqual("Editor");
  bar.setApp(named("New", calls));   // app.menu() while that window is in front
  expect(front()).toEqual("Editor");
  bar.setFront(Option.none);
  expect(front()).toEqual("New");
}

@thread(main)
test "a key pressed after a toolbar button's menu closed neither presses the button nor chooses an item" {
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const slots = Array<ToolbarSlot>(ToolbarSlot({ group: ToolbarGroup.content, kind: ToolbarKind.button, menu: true }));
  let toolbar = makeToolbar(in slots, "menus", false, false, null, move (_): void => calls.chose(), (_, in _text) => {}, (_) => {});
  let window = WebKit.NSWindow.alloc().initWithContentRect(WebKit.NSMakeRect(0, 0, 300, 200), styleMask: WebKit.NSWindowStyleMaskTitled, backing: WebKit.NSBackingStoreBuffered, defer: true);
  window.releasedWhenClosed = false;
  window.toolbar = toolbar.toolbar;
  window.layoutIfNeeded();
  const button = toolbar.buttons[0];
  expect(button instanceof WebKit.NSMenuToolbarItem).toEqual(true);
  if (button instanceof WebKit.NSMenuToolbarItem) {
    const menu = button.menu;
    const items = Array<MenuItem>(MenuItem.item({ title: () => "Jump", shortcut: Shortcut({ key: Key.j }), onSelect: move () => calls.quit() }));
    toolbar.fillMenu(0, in items, (): void => {}, (): void => {});
    expect(menu.numberOfItems).toEqual(1);
    const event = keyEvent("j", command());
    if (event != null) {
      // AppKit asks a menu for its items again once for each event the app takes.
      const application = WebKit.NSApplication.sharedApplication;
      application.postEvent(event, atStart: true);
      const taken = application.nextEventMatchingMask(WebKit.NSEventMaskAny, untilDate: WebKit.NSDate.dateWithTimeIntervalSinceNow(1), inMode: WebKit.NSDefaultRunLoopMode, dequeue: true);
      expect(taken != null).toEqual(true);
      expect(window.performKeyEquivalent(event)).toEqual(false);
    }
    expect(calls.selected).toEqual(0);
    expect(calls.quits).toEqual(0);
  }
}

@thread(main)
test "a hidden item comes back when its visible closure turns true" {
  const application = WebKit.NSApplication.sharedApplication;
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const doc = new Doc({ name: "Notes", dirty: false, pinned: false, advanced: false });
  const menu = docMenu(doc, calls);
  const bar = buildMenu(in menu, move () => calls.settle(), move () => calls.quit());
  const native = bar.native;
  const file = submenu(in native, 0);
  const debug = item(in file, 2);
  expect(debug.hidden).toEqual(true);
  doc.showAdvanced(true);
  file.update();
  expect(debug.hidden).toEqual(false);
  doc.showAdvanced(false);
  file.update();
  expect(debug.hidden).toEqual(true);
}

@thread(main)
test "a disabled or hidden item's shortcut does nothing" {
  const application = WebKit.NSApplication.sharedApplication;
  const calls = new Calls({ selected: 0, settled: 0, quits: 0 });
  const doc = new Doc({ name: "Notes", dirty: false, pinned: false, advanced: false });
  const menu = docMenu(doc, calls);
  const bar = buildMenu(in menu, move () => calls.settle(), move () => calls.quit());
  const native = bar.native;
  const file = submenu(in native, 0);
  const saveDisabled = pressKey(in file, "s", command());
  const debugHidden = pressKey(in file, "d", command());
  expect(calls.selected).toEqual(0);
  doc.edit("Todo");
  doc.showAdvanced(true);
  expect(pressKey(in file, "s", command())).toEqual(true);
  expect(calls.selected).toEqual(1);
  expect(pressKey(in file, "d", command())).toEqual(true);
  expect(calls.selected).toEqual(2);
}

@thread(main)
test "a page's menu has its titles, separators, submenus, checkmarks, and disabled items, and records the choice" {
  const items = Array<PageMenuItem>(
    PageMenuItem({ id: 1, title: "Rename" }),
    PageMenuItem({ separator: true }),
    PageMenuItem({ title: "Sort", items: Array<PageMenuItem>(PageMenuItem({ id: 2, title: "By Name", checked: true })) }),
    PageMenuItem({ id: 3, title: "Delete", enabled: false })
  );
  const page = buildPageMenu(in items);
  const menu = page.native;
  expect(menu.numberOfItems).toEqual(4);
  expect(titleOf(item(in menu, 0))).toEqual("Rename");
  expect(item(in menu, 1).separatorItem).toEqual(true);
  const sort = submenu(in menu, 2);
  expect(titleOf(item(in sort, 0))).toEqual("By Name");
  expect(item(in sort, 0).state == WebKit.NSControlStateValueOn).toEqual(true);
  expect(item(in menu, 0).state == WebKit.NSControlStateValueOn).toEqual(false);
  expect(item(in menu, 3).enabled).toEqual(false);
  expect(page.choice.id).toEqual(0);
  sort.performActionForItemAtIndex(0);
  expect(page.choice.id).toEqual(2);
  menu.performActionForItemAtIndex(0);
  expect(page.choice.id).toEqual(1);
}

@thread(main)
function identified(in menu: WebKit.NSMenu, title: String, identifier: String): void {
  const added = WebKit.NSMenuItem.alloc().init();
  added.title = title;
  added.identifier = identifier;
  menu.addItem(added);
}

@thread(main)
test "a page's menu shows the icons and tooltips it names, and no icon for a name Zapp doesn't have" {
  const items = Array<PageMenuItem>(
    PageMenuItem({ id: 1, title: "Delete", icon: "trash", tooltip: "For good" }),
    PageMenuItem({ id: 2, title: "Other", icon: "nothing" })
  );
  const menu = buildPageMenu(in items);
  const native = menu.native;
  expect(item(in native, 0).image != null).toEqual(true);
  const tip: String = item(in native, 0).toolTip ?? "none";
  expect(tip).toEqual("For good");
  expect(item(in native, 1).image == null).toEqual(true);
}

@thread(main)
test "WebKit's page menu loses Reload, Back, and Forward, and the separators left around them" {
  const menu = WebKit.NSMenu.alloc().initWithTitle("");
  identified(in menu, "Back", "WKMenuItemIdentifierGoBack");
  identified(in menu, "Forward", "WKMenuItemIdentifierGoForward");
  identified(in menu, "Reload", "WKMenuItemIdentifierReload");
  menu.addItem(WebKit.NSMenuItem.separatorItem());
  identified(in menu, "Copy", "WKMenuItemIdentifierCopy");
  menu.addItem(WebKit.NSMenuItem.separatorItem());
  menu.addItem(WebKit.NSMenuItem.separatorItem());
  identified(in menu, "Inspect Element", "WKMenuItemIdentifierInspectElement");
  menu.addItem(WebKit.NSMenuItem.separatorItem());
  dropPageNavigation(in menu, false);
  expect(menu.numberOfItems).toEqual(3);
  expect(titleOf(item(in menu, 0))).toEqual("Copy");
  expect(item(in menu, 1).separatorItem).toEqual(true);
  expect(titleOf(item(in menu, 2))).toEqual("Inspect Element");
}

@thread(main)
test "dev mode keeps Reload in WebKit's page menu, without Back and Forward" {
  const menu = WebKit.NSMenu.alloc().initWithTitle("");
  identified(in menu, "Back", "WKMenuItemIdentifierGoBack");
  identified(in menu, "Forward", "WKMenuItemIdentifierGoForward");
  identified(in menu, "Reload", "WKMenuItemIdentifierReload");
  menu.addItem(WebKit.NSMenuItem.separatorItem());
  identified(in menu, "Copy", "WKMenuItemIdentifierCopy");
  dropPageNavigation(in menu, true);
  expect(menu.numberOfItems).toEqual(3);
  expect(titleOf(item(in menu, 0))).toEqual("Reload");
  expect(item(in menu, 1).separatorItem).toEqual(true);
  expect(titleOf(item(in menu, 2))).toEqual("Copy");
}
