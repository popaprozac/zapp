// The macOS menus: the menu bar, views' context menus, and pages' pop-up
// menus, built from zapp/menu's values with AppKit.

import objc from "std/objc";
import { Once, OnceLifetime, OnceState } from "std/sync";
import { TextBuffer } from "std/text";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { ImageSource, iconNamed } from "../icon.zs";
import { Key, Menu, MenuEntry, MenuItem, MenuRole, Shortcut, Submenu, optionsOf } from "../menu.zs";
import { recentMenu } from "../recent.zs";
import { PageMenuItem, PagePopup } from "../platform.zs";
import { showAbout } from "./about.zs";
import { menuImage } from "./image.zs";
import { began, handled } from "../trace.zs";

// What the bar's items call back into, shared by every item's closure.
@thread(main)
internal class MenuHooks {
  settle: @thread(main) () => void;
  quit: @thread(main) () => void;

  function selected(): void {
    this.settle();
  }

  function quitting(): void {
    this.quit();
  }
}

// A custom item's closures. AppKit asks before showing the menu and before
// matching the item's shortcut; the answer is whether the item may run.
@thread(main)
internal class ItemState {
  title: @thread(main) () => String;
  enabled: Option<@thread(main) () => boolean>;
  checked: Option<@thread(main) () => boolean>;
  visible: Option<@thread(main) () => boolean>;
  icon: Option<@thread(main) () => ImageSource>;
  tooltip: Option<@thread(main) () => String>;
  file: String;   // the image file the icon shows, so one isn't read again for each key

  function apply(in item: WebKit.NSMenuItem): boolean {
    item.title = this.title();
    match (this.icon) {
      some(read) => {
        const source = read();
        const file = fileOf(in source);
        if (file == "" || file != this.file) showIcon(item, in source);
        let state = this;
        state.file = file;
      }
      none => {}
    }
    match (this.tooltip) {
      some(read) => item.toolTip = read();
      none => {}
    }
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
@thread(main)
internal class NativeMenu {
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
        this.addEntry(in entry, menu);
      }
      picker(picker) => {
        const entries = optionsOf(in picker);
        for (const entry of entries) {
          this.addEntry(in entry, menu);
        }
      }
      submenu(submenu) => {
        const added = this.addSubmenu(in submenu, menu);
      }
      recentFiles => {
        const recent = recentMenu();
        const added = this.addSubmenu(in recent, menu);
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

  function addEntry(inout this, in entry: MenuEntry, menu: WebKit.NSMenu): void {
    const native = WebKit.NSMenuItem.alloc().init();
    match (in entry.shortcut) {
      some(shortcut) => {
        applyShortcut(in shortcut, native);
      }
      none => {}
    }
    const run = entry.onSelect;
    const hooks = this.hooks;
    const state = new ItemState({ title: entry.title, enabled: entry.enabled, checked: entry.checked, visible: entry.visible, icon: entry.icon, tooltip: entry.tooltip, file: "" });
    const ready = state.apply(in native);   // title and state before the first validation
    this.connections.push(objc.connect(native, move (): void => {
      const from = began();
      run();
      handled("onSelect", from);
      hooks.selected();
    }, validate: move (in asked) => state.apply(in asked)));
    menu.addItem(native);
  }

  function addSubmenu(inout this, in submenu: Submenu, menu: WebKit.NSMenu): WebKit.NSMenu {
    const name: WebKit.NSString = copy submenu.title;
    const child = WebKit.NSMenu.alloc().initWithTitle(name);
    this.add(in submenu.items, child);
    const holder = WebKit.NSMenuItem.alloc().init();
    holder.title = name;
    holder.submenu = child;
    match (submenu.icon) {
      some(read) => {
        const source = read();
        showIcon(holder, in source);
      }
      none => {}
    }
    menu.addItem(holder);
    return child;
  }

  function addRole(inout this, role: MenuRole, menu: WebKit.NSMenu): void {
    match (role) {
      about => {
        const item = addTitled(menu, `About ${appName()}`);
        this.connections.push(objc.connect(item, (): void => showAbout()));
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

// An image file's path, or "" for one of the system's icons.
function fileOf(in source: ImageSource): String {
  match (in source) {
    file(path) => return copy path;
    _ => return "";
  }
}

@thread(main)
function showIcon(item: WebKit.NSMenuItem, in source: ImageSource): void {
  item.image = menuImage(in source);
  // macOS 27 hides menus' icons unless they ask not to be.
  if available (WebKit.NSMenuItem.preferredImageVisibility) item.preferredImageVisibility = WebKit.NSMenuItemImageVisibilityVisible;
}

// An item with no target: AppKit sends its action to whatever responds.
@thread(main)
function addTitled(menu: WebKit.NSMenu, title: String): WebKit.NSMenuItem {
  const item = WebKit.NSMenuItem.alloc().init();
  item.title = title;
  menu.addItem(item);
  return item;
}

@thread(main)
function addKeyed(menu: WebKit.NSMenu, title: String, shortcut: Shortcut): WebKit.NSMenuItem {
  const item = addTitled(menu, title);
  applyShortcut(in shortcut, item);
  return item;
}

// The native menu bar for `menu`, not yet installed.
@thread(main)
internal function buildMenu(
  in menu: Menu,
  settle: @thread(main) () => void,
  quit: @thread(main) () => void
): NativeMenu {
  let bar = emptyMenu(settle, quit);
  const native = bar.native;
  bar.add(in menu.items, native);
  return bar;
}

@thread(main)
internal function emptyMenu(settle: @thread(main) () => void, quit: @thread(main) () => void): NativeMenu {
  return new NativeMenu({
    native: WebKit.NSMenu.alloc().initWithTitle(""),
    connections: Array<objc.Connection>(),
    hooks: new MenuHooks({ settle: settle, quit: quit }),
    services: null,
    windows: null,
  });
}

// Opens `menu` with its corner at `point` of `view`, once the current event is
// over. It runs the main thread's events until it closes: in a run loop's
// block, not one of the main queue's, which would hold up the rest of them.
@thread(main)
internal function popUp(menu: NativeMenu, view: WebKit.NSView, point: WebKit.NSPoint): void {
  WebKit.NSRunLoop.mainRunLoop.performBlock(move (): void => {
    if (view.window == null) return;
    if (view instanceof WebKit.NSButton) view.highlight(true);
    const native = menu.native;
    const chosen = native.popUpMenuPositioningItem(null, atLocation: point, inView: view);
    if (view instanceof WebKit.NSButton) view.highlight(false);
  });
}

// The bar at the top of the screen: the app's, or the front window's own.
@thread(main)
internal class MenuBar {
  life: Option<OnceLifetime<MenuBar>>;   // its own: it stays for as long as the app runs
  private app: Option<NativeMenu>;
  private front: Option<NativeMenu>;

  constructor() {
    this.life = Option.none;
    this.app = Option.none;
    this.front = Option.none;
  }

  function setApp(inout this, menu: NativeMenu): void {
    this.app = Option.some(menu);
    this.show();
  }

  // Another window is in front, with a bar of its own or none.
  function setFront(inout this, menu: Option<NativeMenu>): void {
    const before = copy this.front;
    if (!holds(in menu) && !holds(in before)) return;
    this.front = menu;
    this.show();
  }

  private function show(): void {
    match (this.front) {
      some(own) => install(own);
      none => match (this.app) {
        some(shared) => install(shared);
        none => {}
      }
    }
  }
}

function holds(in menu: Option<NativeMenu>): boolean {
  return match (in menu) {
    some(own) => true;
    none => false;
  };
}

const bars = Once<MenuBar>();

@thread(main)
internal function menuBar(): MenuBar {
  if (bars.state() != OnceState.initialized) {
    const made = new MenuBar();
    let kept = made;
    kept.life = Option.some(bars.initialize(move made));
  }
  return bars.get();
}

@thread(main)
function install(bar: NativeMenu): void {
  const application = WebKit.NSApplication.sharedApplication;
  application.mainMenu = bar.native;
  application.servicesMenu = bar.services;   // AppKit fills these in
  application.windowsMenu = bar.windows;
}

// A view's context menu. AppKit asks for its items each time it opens, so
// they follow whatever state the closure reads: a signal or a plain field.
@thread(main)
internal class ContextMenu implements WebKit.NSMenuDelegate {
  items: @thread(main) () => Array<MenuItem>;
  built: NativeMenu;

  function needsUpdate(in menu: WebKit.NSMenu): void as "menuNeedsUpdate:" {
    menu.removeAllItems();
    let built = this.built;
    built.connections = Array<objc.Connection>();
    const items = this.items();
    built.add(in items, menu);
  }
}

// Gives `view` a context menu built from `items` each time it opens. The
// menu holds its delegate weakly: keep the returned adapter.
@thread(main)
internal function attachContextMenu(
  view: WebKit.NSView,
  items: @thread(main) () => Array<MenuItem>,
  settle: @thread(main) () => void,
  quit: @thread(main) () => void
): objc.Adapter<WebKit.NSMenuDelegate> {
  const built = emptyMenu(settle, quit);
  const menu = built.native;
  const source = new ContextMenu({ items: items, built: built });
  const delegate = objc.adapt<WebKit.NSMenuDelegate>(source);
  menu.delegate = delegate;
  view.menu = menu;
  return delegate;
}

// The bundle's name when the app runs from a .app, as the menu bar shows it;
// else the process name.
@thread(main)
internal function appName(): String {
  const key: WebKit.NSString = "CFBundleName";
  const bundled = WebKit.NSBundle.mainBundle.objectForInfoDictionaryKey(key);
  if (bundled instanceof WebKit.NSString) {
    const name: String = bundled;
    return name;
  }
  const name: String = WebKit.NSProcessInfo.processInfo.processName;
  return name;
}

// A window's shortcuts as a menu that's never shown, so AppKit matches keys
// against them as it does against the menu bar. Each item asks `pressed`
// and records in `press` whether its shortcut ran: AppKit counts a matched
// item as handled even when it does nothing. What it runs waits for the current
// event to end, as WindowRef's close() does: the window is answering AppKit about
// the key until then, and changing it, as an animation or zoom() does, would trap.
@thread(main)
internal class ShortcutPress {
  ran: boolean;
}

@thread(main)
internal class ShortcutMenu {
  native: WebKit.NSMenu;
  connections: Array<objc.Connection>;
  press: ShortcutPress;
}

@thread(main)
internal function shortcutMenu(in shortcuts: Array<Shortcut>, pressed: @thread(main) (index: usize) => Option<@thread(main) () => void>): ShortcutMenu {
  const menu = WebKit.NSMenu.alloc().initWithTitle("");
  menu.autoenablesItems = false;
  const press = new ShortcutPress({ ran: false });
  let connections = Array<objc.Connection>();
  let index: usize = 0;
  while (index < shortcuts.length) {
    const item = WebKit.NSMenuItem.alloc().init();
    applyShortcut(in shortcuts[index], item);
    const at = index;
    const asks = pressed;
    const records = press;
    connections.push(objc.connect(item, move (): void => {
      match (asks(at)) {
        some(run) => {
          records.ran = true;
          WebKit.NSOperationQueue.mainQueue.addOperationWithBlock(move (): void => run());
        }
        none => records.ran = false;
      }
    }));
    menu.addItem(item);
    index = index + 1;
  }
  return new ShortcutMenu({ native: menu, connections: connections, press: press });
}

// Whether `event` ran one of the window's shortcuts.
@thread(main)
internal function shortcutRan(link: Option<Weak<ShortcutMenu>>, event: WebKit.NSEvent): boolean {
  match (in link) {
    some(weakMenu) => {
      const upgraded = attempt weakMenu.upgrade();
      match (upgraded) {
        success(menu) => {
          const press = menu.press;
          press.ran = false;
          return menu.native.performKeyEquivalent(event) && press.ran;
        }
        failure(error) => return false;
      }
    }
    none => return false;
  }
}

@thread(main)
function applyShortcut(in shortcut: Shortcut, item: WebKit.NSMenuItem): void {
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
internal function keyPoint(key: Key): u32 {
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
    other => 0;
  };
}

// Which item of a page's menu was chosen; 0 for none.
@thread(main)
internal class PageChoice {
  id: i32;
}

// A page's menu, built natively. The items' closures hold only the choice,
// so the menu and its connections free together.
@thread(main)
internal class PageMenu {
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
    if (item.tooltip != "") native.toolTip = copy item.tooltip;
    match (iconNamed(in item.icon)) {
      some(icon) => {
        const source = ImageSource.icon(icon);
        showIcon(native, in source);
      }
      none => {}
    }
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

@thread(main)
internal function buildPageMenu(in items: Array<PageMenuItem>): PageMenu {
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
@thread(main)
internal function popUpPageMenu(window: isize, in popup: PagePopup): Option<i32> {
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
@thread(main)
function pageAt(content: WebKit.NSView, location: WebKit.NSPoint): WebKit.WKWebView | null {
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
