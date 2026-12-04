// The menu bar: a `Menu` value, set with app.menu(...). Items are written
// inline like views; shortcuts are typed. See docs/architecture.md.

import objc from "std/objc";
import { TextBuffer } from "std/text";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";

export struct Menu {
  items: Array<MenuItem> = Array<MenuItem>();   // submenus; on macOS the first is the app menu
}

// One type for every entry, so a submenu's items fit in one Array.
export enum MenuItem {
  item MenuEntry,
  submenu Submenu,
  separator,
  role MenuRole,
}

export struct MenuEntry {
  // shortcut: read once when the menu is set; read when the menu opens once
  // Z lets Zapp answer AppKit's item validation.
  title: () => String;
  shortcut?: Shortcut;
  onSelect: () => void on thread.main;   // then Zapp settles, like Button.onPress
}

export struct Submenu {
  title: String;
  items: Array<MenuItem> = Array<MenuItem>();
}

// Standard items. The rest (About, Hide, Edit, Window, Close) wait on Z: they
// are AppKit actions sent down the responder chain, which Z can't name yet.
export enum MenuRole {
  quit,       // "Quit <app>", Cmd-Q, through app.quit(0) so run() returns
}

// A key and its modifiers. command means the platform's primary modifier.
export struct Shortcut {
  key: Key;
  command: boolean = true;
  shift: boolean = false;
  option: boolean = false;
  control: boolean = false;
}

export enum Key {
  a, b, c, d, e, f, g, h, i, j, k, l, m,
  n, o, p, q, r, s, t, u, v, w, x, y, z,
  digit0, digit1, digit2, digit3, digit4, digit5, digit6, digit7, digit8, digit9,
  minus, equal, bracketLeft, bracketRight, backslash, semicolon, quote,
  comma, period, slash, backquote,
  enter,            // Return
  tab, space, escape,
  delete,           // Delete (backspace)
  forwardDelete,
  up, down, left, right,
  home, end, pageUp, pageDown,
  f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12,
}

// What the bar's items call back into, shared by every item's closure.
internal class MenuHooks on thread.main {
  settle: () => void on thread.main;
  quit: () => void on thread.main;

  function selected(): void {
    const settle = this.settle;
    settle();
  }

  function quitting(): void {
    const quit = this.quit;
    quit();
  }
}

// A built menu (the bar or a context menu) and the connections that keep its
// items working.
internal class NativeMenu on thread.main {
  native: WebKit.NSMenu;
  connections: Array<objc.Connection>;
  hooks: MenuHooks;

  function add(inout this, in items: Array<MenuItem>, menu: WebKit.NSMenu): void {
    let index: usize = 0;
    while (index < items.length) {
      this.addItem(in items[index], menu);
      index = index + 1;
    }
  }

  function addItem(inout this, in item: MenuItem, menu: WebKit.NSMenu): void {
    match (in item) {
      item(entry) => {
        const native = WebKit.NSMenuItem.alloc().init();
        const title = entry.title;
        native.title = title();
        match (in entry.shortcut) {
          some(shortcut) => {
            applyShortcut(in shortcut, native);
          }
          none => {}
        }
        const run = entry.onSelect;
        const hooks = this.hooks;
        this.connections.push(objc.connect(native, move (): void => {
          run();
          hooks.selected();
        }));
        menu.addItem(native);
      }
      submenu(submenu) => {
        const name: WebKit.NSString = copy submenu.title;
        const child = WebKit.NSMenu.alloc().initWithTitle(name);
        this.add(in submenu.items, child);
        const holder = WebKit.NSMenuItem.alloc().init();
        holder.title = name;
        holder.submenu = child;
        menu.addItem(holder);
      }
      separator => {
        menu.addItem(WebKit.NSMenuItem.separatorItem());
      }
      role(role) => {
        this.addRole(role, menu);
      }
    }
  }

  function addRole(inout this, role: MenuRole, menu: WebKit.NSMenu): void {
    match (role) {
      quit => {
        const native = WebKit.NSMenuItem.alloc().init();
        native.title = `Quit ${appName()}`;
        const shortcut = Shortcut({ key: Key.q });
        applyShortcut(in shortcut, native);
        const hooks = this.hooks;
        this.connections.push(objc.connect(native, move (): void => hooks.quitting()));
        menu.addItem(native);
      }
    }
  }
}

// The native menu bar for `menu`, not yet installed.
internal function buildMenu(
  in menu: Menu,
  settle: () => void on thread.main,
  quit: () => void on thread.main
): NativeMenu on thread.main {
  let bar = new NativeMenu({
    native: WebKit.NSMenu.alloc().initWithTitle(""),
    connections: Array<objc.Connection>(),
    hooks: new MenuHooks({ settle: settle, quit: quit }),
  });
  const native = bar.native;
  bar.add(in menu.items, native);
  return bar;
}

// A view's context menu. AppKit asks for its items each time it opens, so
// they follow whatever state the closure reads: a signal or a plain field.
internal class ContextMenu on thread.main implements WebKit.NSMenuDelegate {
  items: () => Array<MenuItem> on thread.main;
  built: NativeMenu;

  function needsUpdate(in menu: WebKit.NSMenu): void as "menuNeedsUpdate:" {
    menu.removeAllItems();
    let built = this.built;
    built.connections = Array<objc.Connection>();
    const build = this.items;
    const items = build();
    built.add(in items, menu);
  }
}

// Gives `view` a context menu built from `items` each time it opens. The
// menu holds its delegate weakly: keep the returned adapter.
internal function attachContextMenu(
  view: WebKit.NSView,
  items: () => Array<MenuItem> on thread.main,
  settle: () => void on thread.main,
  quit: () => void on thread.main
): objc.Adapter<WebKit.NSMenuDelegate> on thread.main {
  const menu = WebKit.NSMenu.alloc().initWithTitle("");
  const built = new NativeMenu({
    native: menu,
    connections: Array<objc.Connection>(),
    hooks: new MenuHooks({ settle: settle, quit: quit }),
  });
  const source = new ContextMenu({ items: items, built: built });
  const delegate = objc.adapt<WebKit.NSMenuDelegate>(source);
  menu.delegate = delegate;
  view.menu = menu;
  return delegate;
}

// What an app gets when it sets no menu. shortcut: only Quit for now; the
// standard app, Edit, and Window menus come when Z can name AppKit actions.
internal function defaultMenu(): Menu on thread.main {
  return Menu({ items: Array<MenuItem>(
    MenuItem.submenu({ title: appName(), items: Array<MenuItem>(MenuItem.role(MenuRole.quit)) })
  )});
}

function appName(): String on thread.main {
  const name: String = WebKit.NSProcessInfo.processInfo.processName;
  return name;
}

function applyShortcut(in shortcut: Shortcut, item: WebKit.NSMenuItem): void on thread.main {
  let text = TextBuffer();
  text.appendCodePoint(keyPoint(shortcut.key));
  item.keyEquivalent = text.finish();
  let mask = WebKit.NSEventModifierFlagCommand ^ WebKit.NSEventModifierFlagCommand;
  if (shortcut.command) mask = mask | WebKit.NSEventModifierFlagCommand;
  if (shortcut.shift) mask = mask | WebKit.NSEventModifierFlagShift;
  if (shortcut.option) mask = mask | WebKit.NSEventModifierFlagOption;
  if (shortcut.control) mask = mask | WebKit.NSEventModifierFlagControl;
  item.keyEquivalentModifierMask = mask;
}

// The character AppKit matches for each key: ASCII, or AppKit's function-key
// range (NSUpArrowFunctionKey = 0xF700 and on).
function keyPoint(key: Key): u32 {
  return match (key) {
    a => 97; b => 98; c => 99; d => 100; e => 101; f => 102; g => 103;
    h => 104; i => 105; j => 106; k => 107; l => 108; m => 109;
    n => 110; o => 111; p => 112; q => 113; r => 114; s => 115; t => 116;
    u => 117; v => 118; w => 119; x => 120; y => 121; z => 122;
    digit0 => 48; digit1 => 49; digit2 => 50; digit3 => 51; digit4 => 52;
    digit5 => 53; digit6 => 54; digit7 => 55; digit8 => 56; digit9 => 57;
    minus => 45; equal => 61; bracketLeft => 91; bracketRight => 93;
    backslash => 92; semicolon => 59; quote => 39;
    comma => 44; period => 46; slash => 47; backquote => 96;
    enter => 13; tab => 9; space => 32; escape => 27;
    delete => 8; forwardDelete => 0xF728;
    up => 0xF700; down => 0xF701; left => 0xF702; right => 0xF703;
    home => 0xF729; end => 0xF72B; pageUp => 0xF72C; pageDown => 0xF72D;
    f1 => 0xF704; f2 => 0xF705; f3 => 0xF706; f4 => 0xF707;
    f5 => 0xF708; f6 => 0xF709; f7 => 0xF70A; f8 => 0xF70B;
    f9 => 0xF70C; f10 => 0xF70D; f11 => 0xF70E; f12 => 0xF70F;
  };
}
