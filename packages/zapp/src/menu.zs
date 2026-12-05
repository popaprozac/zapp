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
  app,      // the app menu: About, Services, Hide, Hide Others, Show All, Quit
  edit,     // Edit: Undo, Redo, Cut, Copy, Paste, Select All
  window,   // Window: Close, Minimize, Zoom, Bring All to Front, and the window list
}

export struct MenuEntry {
  // title, enabled, checked, and visible are read each time the menu opens
  // and before the shortcut runs, so they follow any state: a signal or a
  // plain field. The shortcut is set once, when the menu is built.
  title: () => String on thread.main;
  enabled?: () => boolean on thread.main;   // default true
  checked?: () => boolean on thread.main;   // a checkmark; default false
  visible?: () => boolean on thread.main;   // default true; a hidden item's shortcut does nothing
  shortcut?: Shortcut;
  onSelect: () => void on thread.main;   // then Zapp settles, like Button.onPress
}

export struct Submenu {
  title: String;
  items: Array<MenuItem> = Array<MenuItem>();
}

// Standard items. Each but quit sends AppKit's action down the responder
// chain, so it acts on whatever has focus (a page or a text field) and AppKit
// disables it when nothing there handles it.
export enum MenuRole {
  about,            // "About <app>"
  services,         // the Services submenu
  hide,             // "Hide <app>", Cmd-H
  hideOthers,       // Option-Cmd-H
  showAll,
  quit,             // "Quit <app>", Cmd-Q, through app.quit(0) so run() returns
  undo,             // Cmd-Z
  redo,             // Shift-Cmd-Z
  cut,              // Cmd-X
  copy,             // Cmd-C
  paste,            // Cmd-V
  selectAll,        // Cmd-A
  close,            // Cmd-W, the key window
  minimize,         // Cmd-M
  zoom,
  bringAllToFront,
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

// A custom item's closures. AppKit asks before showing the menu and before
// matching the item's shortcut; the answer is whether the item may run.
internal class ItemState on thread.main {
  title: () => String on thread.main;
  enabled: Option<() => boolean on thread.main>;
  checked: Option<() => boolean on thread.main>;
  visible: Option<() => boolean on thread.main>;

  function apply(in item: WebKit.NSMenuItem): boolean {
    const title = this.title;
    item.title = title();
    let shown = true;
    match (this.visible) {
      some(read) => shown = read();
      none => {}
    }
    item.hidden = !shown;
    match (this.checked) {
      some(read) => item.state = read() ? WebKit.NSControlStateValueOn : WebKit.NSControlStateValueOff;
      none => {}
    }
    let enabled = true;
    match (this.enabled) {
      some(read) => enabled = read();
      none => {}
    }
    return enabled && shown;
  }
}

// A built menu (the bar or a context menu) and the connections that keep its
// items working. services and windows are the submenus AppKit fills in once
// the bar is installed.
internal class NativeMenu on thread.main {
  native: WebKit.NSMenu;
  connections: Array<objc.Connection>;
  hooks: MenuHooks;
  services: WebKit.NSMenu | null;
  windows: WebKit.NSMenu | null;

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
        match (in entry.shortcut) {
          some(shortcut) => {
            applyShortcut(in shortcut, native);
          }
          none => {}
        }
        const run = entry.onSelect;
        const hooks = this.hooks;
        const state = new ItemState({ title: entry.title, enabled: entry.enabled, checked: entry.checked, visible: entry.visible });
        const ready = state.apply(in native);   // title and state before the first validation
        this.connections.push(objc.connect(native, move (): void => {
          run();
          hooks.selected();
        }, validate: move (in asked) => state.apply(in asked)));
        menu.addItem(native);
      }
      submenu(submenu) => {
        const added = this.addSubmenu(in submenu, menu);
      }
      separator => {
        menu.addItem(WebKit.NSMenuItem.separatorItem());
      }
      role(role) => {
        this.addRole(role, menu);
      }
      app => {
        const section = Submenu({ title: appName(), items: Array<MenuItem>(
          MenuItem.role(MenuRole.about),
          MenuItem.separator,
          MenuItem.role(MenuRole.services),
          MenuItem.separator,
          MenuItem.role(MenuRole.hide),
          MenuItem.role(MenuRole.hideOthers),
          MenuItem.role(MenuRole.showAll),
          MenuItem.separator,
          MenuItem.role(MenuRole.quit)
        )});
        const added = this.addSubmenu(in section, menu);
      }
      edit => {
        const section = Submenu({ title: "Edit", items: Array<MenuItem>(
          MenuItem.role(MenuRole.undo),
          MenuItem.role(MenuRole.redo),
          MenuItem.separator,
          MenuItem.role(MenuRole.cut),
          MenuItem.role(MenuRole.copy),
          MenuItem.role(MenuRole.paste),
          MenuItem.role(MenuRole.selectAll)
        )});
        const added = this.addSubmenu(in section, menu);
      }
      window => {
        const section = Submenu({ title: "Window", items: Array<MenuItem>(
          MenuItem.role(MenuRole.close),   // the traffic lights' order: close, minimize, zoom
          MenuItem.role(MenuRole.minimize),
          MenuItem.role(MenuRole.zoom),
          MenuItem.separator,
          MenuItem.role(MenuRole.bringAllToFront)
        )});
        this.windows = this.addSubmenu(in section, menu);
      }
    }
  }

  function addSubmenu(inout this, in submenu: Submenu, menu: WebKit.NSMenu): WebKit.NSMenu {
    const name: WebKit.NSString = copy submenu.title;
    const child = WebKit.NSMenu.alloc().initWithTitle(name);
    this.add(in submenu.items, child);
    const holder = WebKit.NSMenuItem.alloc().init();
    holder.title = name;
    holder.submenu = child;
    menu.addItem(holder);
    return child;
  }

  function addRole(inout this, role: MenuRole, menu: WebKit.NSMenu): void {
    match (role) {
      about => {
        const item = addTitled(menu, `About ${appName()}`);
        item.action = objc.action("orderFrontStandardAboutPanel:");
      }
      services => {
        const services = WebKit.NSMenu.alloc().initWithTitle("Services");
        const holder = addTitled(menu, "Services");
        holder.submenu = services;
        this.services = services;
      }
      hide => {
        const item = addKeyed(menu, `Hide ${appName()}`, Shortcut({ key: Key.h }));
        item.action = objc.action("hide:");
      }
      hideOthers => {
        const item = addKeyed(menu, "Hide Others", Shortcut({ key: Key.h, option: true }));
        item.action = objc.action("hideOtherApplications:");
      }
      showAll => {
        const item = addTitled(menu, "Show All");
        item.action = objc.action("unhideAllApplications:");
      }
      quit => {
        const item = addKeyed(menu, `Quit ${appName()}`, Shortcut({ key: Key.q }));
        const hooks = this.hooks;
        this.connections.push(objc.connect(item, move (): void => hooks.quitting()));
      }
      undo => {
        const item = addKeyed(menu, "Undo", Shortcut({ key: Key.z }));
        item.action = objc.action("undo:");
      }
      redo => {
        const item = addKeyed(menu, "Redo", Shortcut({ key: Key.z, shift: true }));
        item.action = objc.action("redo:");
      }
      cut => {
        const item = addKeyed(menu, "Cut", Shortcut({ key: Key.x }));
        item.action = objc.action("cut:");
      }
      copy => {
        const item = addKeyed(menu, "Copy", Shortcut({ key: Key.c }));
        item.action = objc.action("copy:");
      }
      paste => {
        const item = addKeyed(menu, "Paste", Shortcut({ key: Key.v }));
        item.action = objc.action("paste:");
      }
      selectAll => {
        const item = addKeyed(menu, "Select All", Shortcut({ key: Key.a }));
        item.action = objc.action("selectAll:");
      }
      close => {
        const item = addKeyed(menu, "Close", Shortcut({ key: Key.w }));
        item.action = objc.action("performClose:");
      }
      minimize => {
        const item = addKeyed(menu, "Minimize", Shortcut({ key: Key.m }));
        item.action = objc.action("performMiniaturize:");
      }
      zoom => {
        const item = addTitled(menu, "Zoom");
        item.action = objc.action("performZoom:");
      }
      bringAllToFront => {
        const item = addTitled(menu, "Bring All to Front");
        item.action = objc.action("arrangeInFront:");
      }
    }
  }
}

// An item with no target: AppKit sends its action to whatever responds.
function addTitled(menu: WebKit.NSMenu, title: String): WebKit.NSMenuItem on thread.main {
  const item = WebKit.NSMenuItem.alloc().init();
  item.title = title;
  menu.addItem(item);
  return item;
}

function addKeyed(menu: WebKit.NSMenu, title: String, shortcut: Shortcut): WebKit.NSMenuItem on thread.main {
  const item = addTitled(menu, title);
  applyShortcut(in shortcut, item);
  return item;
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
    services: null,
    windows: null,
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
    services: null,
    windows: null,
  });
  const source = new ContextMenu({ items: items, built: built });
  const delegate = objc.adapt<WebKit.NSMenuDelegate>(source);
  menu.delegate = delegate;
  view.menu = menu;
  return delegate;
}

// What an app gets when it sets no menu.
internal function defaultMenu(): Menu on thread.main {
  return Menu({ items: Array<MenuItem>(MenuItem.app, MenuItem.edit, MenuItem.window) });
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

// What a page sends to show a native menu (@zapp/client/menu). Items nest for
// submenus; `id` is the page's own, sent back when the item is chosen (0 for
// none). enabled and checked are the page's values when it asks.
internal struct PageMenuItem {
  id: i32 = 0;
  title: String = "";
  separator: boolean = false;
  enabled: boolean = true;
  checked: boolean = false;
  items: Array<PageMenuItem> = Array<PageMenuItem>();
}

internal struct PagePopup {
  items: Array<PageMenuItem> = Array<PageMenuItem>();
  positioned: boolean = false;   // else at the mouse
  x: f64 = 0;                    // in the page's viewport, CSS pixels
  y: f64 = 0;
}

// Which item of a page's menu was chosen; 0 for none.
internal class PageChoice on thread.main {
  id: i32;
}

// A page's menu, built natively. The items' closures hold only the choice,
// so the menu and its connections free together.
internal class PageMenu on thread.main {
  native: WebKit.NSMenu;
  connections: Array<objc.Connection>;
  choice: PageChoice;

  function add(inout this, in items: Array<PageMenuItem>, menu: WebKit.NSMenu): void {
    menu.autoenablesItems = false;   // the page already said what's enabled
    let index: usize = 0;
    while (index < items.length) {
      this.addItem(in items[index], menu);
      index = index + 1;
    }
  }

  function addItem(inout this, in item: PageMenuItem, menu: WebKit.NSMenu): void {
    if (item.separator) {
      menu.addItem(WebKit.NSMenuItem.separatorItem());
      return;
    }
    const native = addTitled(menu, copy item.title);
    native.enabled = item.enabled;
    if (item.checked) native.state = WebKit.NSControlStateValueOn;
    if (item.items.length > 0) {
      const title: WebKit.NSString = copy item.title;
      const child = WebKit.NSMenu.alloc().initWithTitle(title);
      this.add(in item.items, child);
      native.submenu = child;
      return;
    }
    const id = item.id;
    const choice = this.choice;
    this.connections.push(objc.connect(native, move (): void => {
      let chosen = choice;
      chosen.id = id;
    }));
  }
}

internal function buildPageMenu(in items: Array<PageMenuItem>): PageMenu on thread.main {
  let menu = new PageMenu({ native: WebKit.NSMenu.alloc().initWithTitle(""), connections: Array<objc.Connection>(), choice: new PageChoice({ id: 0 }) });
  const native = menu.native;
  menu.add(in items, native);
  return menu;
}

// Shows a page's menu in window `window` until it closes; the chosen item's
// id, if any. At the mouse, or at (x, y) in the page under the mouse: AppKit
// picks a context menu's view the same way.
// shortcut: x/y follow WebView.zoom but not a pinch's magnification and
// scroll; handle those if a pinch-zoomed page needs placed menus.
internal function popUpPageMenu(window: isize, in popup: PagePopup): Option<i32> on thread.main {
  const found = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window);
  if (found == null) return Option<i32>.none;
  const content = found.contentView;
  if (content == null) return Option<i32>.none;
  const mouse = found.mouseLocationOutsideOfEventStream;
  let view: WebKit.NSView = content;
  let point = content.convertPoint(mouse, fromView: null);
  if (popup.positioned) {
    const page = pageAt(content, mouse);
    if (page != null) {
      view = page;
      const zoom = page.pageZoom;   // CSS pixels to points
      const height = page.bounds.size.height;
      point = WebKit.NSMakePoint(popup.x * zoom, page.flipped ? popup.y * zoom : height - popup.y * zoom);
    }
  }
  const menu = buildPageMenu(in popup.items);
  const native = menu.native;
  const picked = native.popUpMenuPositioningItem(null, atLocation: point, inView: view);
  const chosen = menu.choice.id;
  if (!picked || chosen == 0) return Option<i32>.none;
  return Option.some(chosen);
}

// The WebView under `location` (window coordinates), if any.
function pageAt(content: WebKit.NSView, location: WebKit.NSPoint): WebKit.WKWebView | null on thread.main {
  const frame = content.superview;
  if (frame == null) return null;
  let view = frame.hitTest(location);
  while (true) {
    const current = view;
    if (current == null) return null;
    if (current instanceof WebKit.WKWebView) return current;
    view = current.superview;
  }
}

// WebKit's own page menu keeps copy, paste, spelling, and link items; Reload
// and Back/Forward would reload or navigate the app's page away. Matched by
// WebKit's item identifiers, never by translated titles.
internal function dropPageNavigation(in menu: WebKit.NSMenu): void on thread.main {
  let index = menu.numberOfItems;
  while (index > 0) {
    index = index - 1;
    const item = menu.itemAtIndex(index);
    if (item != null) {
      const identifier = item.identifier;
      if (identifier != null) {
        const name: String = identifier;
        if (name == "WKMenuItemIdentifierReload" || name == "WKMenuItemIdentifierGoBack" || name == "WKMenuItemIdentifierGoForward") {
          menu.removeItemAtIndex(index);
        }
      }
    }
  }
  tidySeparators(in menu);
}

// No separator first, last, or next to another.
function tidySeparators(in menu: WebKit.NSMenu): void on thread.main {
  let index = menu.numberOfItems;
  let afterSeparator = true;   // walking back from the end
  while (index > 0) {
    index = index - 1;
    const item = menu.itemAtIndex(index);
    if (item != null) {
      if (item.separatorItem) {
        if (afterSeparator) menu.removeItemAtIndex(index);
        afterSeparator = true;
      } else {
        afterSeparator = false;
      }
    }
  }
  if (menu.numberOfItems > 0) {
    const first = menu.itemAtIndex(0);
    if (first != null && first.separatorItem) menu.removeItemAtIndex(0);
  }
}
