// Zapp: native host, view DSL, and webview bridge. See docs/architecture.md.
//
// An app describes each window's views once as a `View` value. Zapp mounts it
// into retained AppKit views, one layout node per view, and binds reactive
// props with effects. After every callback Zapp dispatches (an action, an
// edit, a resize), it flushes the runtime and lays out what changed.

import objc from "std/objc";
import { thread } from "std/thread";
import { Frame, Length, Measure, Node, Proposal, Size, Stack as Direction, Style, layout } from "layout";
import { Owner, Runtime, RuntimeOptions, Signal } from "signals";
import { Bridge, BridgeSession, Caller, isEmpty } from "./bridge.zs";
import { Downloads, downloadsFolder } from "./downloads.zs";
import { Menu, MenuItem, NativeMenu, attachContextMenu, buildMenu, defaultMenu, dropPageNavigation } from "./menu.zs";
import { PageUI, openOutside } from "./pageui.zs";
import { WindowEvents } from "./windowstate.zs";
// WebKit.h includes AppKit. One import, because a C struct reached through
// two imports (AppKit.NSRect, WebKit.NSRect) is two different Z types.
import WebKit from "WebKit/WebKit.h";

// One type for every view, so children of mixed kinds fit in one Array. Each
// payload is built from a bare object literal: View.text({ value: () => "Hi" }).
export enum View {
  row Stack,          // children left to right
  column Stack,       // children top to bottom
  overlay Stack,      // children on top of one another
  spacer,             // grows along its parent's stack; no native view
  text Text,
  button Button,
  textField TextField,
  webView WebView,
  split Split,        // side-by-side panes with draggable dividers
  sidebar Stack,      // a split's first pane: a column with sidebar material
}

export struct Stack {
  style: Style = Style();          // Zapp sets style.stack from the variant
  children: Array<View> = Array<View>();
  contextMenu?: () => Array<MenuItem> on thread.main;   // built each time it opens
}

export struct Text {
  value: () => String;             // read in an effect; wraps to its width
  style: Style = Style();
  contextMenu?: () => Array<MenuItem> on thread.main;
}

export struct Button {
  title: () => String;
  onPress: () => void on thread.main;   // AppKit calls handlers on main
  enabled: () => boolean = () => true;
  style: Style = Style();
  contextMenu?: () => Array<MenuItem> on thread.main;
}

export struct TextField {
  value: Signal<String>;           // two-way: edits set it, sets show up
  placeholder: String = "";
  onSubmit?: () => void on thread.main;   // Return in the field
  style: Style = Style({ width: Length.grow(1) });
}

export struct WebView {
  entry: String;                   // "web/index.html", never a URL
  bridge: Bridge = Bridge();       // what the page may reach in native; empty installs nothing
  style: Style = Style({ width: Length.grow(1), height: Length.grow(1) });
  inspectable: boolean = false;    // Safari's Web Inspector may attach (Develop menu); macOS 13.3+
  zoom: f64 = 1;                   // page zoom, like View > Zoom In in Safari
  pinchToZoom: boolean = false;    // a trackpad pinch magnifies the page
  underPageColor?: Color;          // past the page's edges when it scrolls beyond them; else the page's background
  userAgent?: String;              // replaces WebKit's user agent
  userAgentSuffix?: String;        // added to the end of WebKit's: "MyApp/1.0"
}

// An sRGB color, each part from 0 to 1.
export struct Color {
  red: f64;
  green: f64;
  blue: f64;
  alpha: f64 = 1;
}

export struct Split {
  panes: Array<View> = Array<View>();   // a sidebar, if any, comes first
}

export struct Window {
  title: () => String;
  width: f32 = 800;                // initial content size in points
  height: f32 = 600;
  minWidth: f32 = 0;               // smallest content size the user can drag to
  minHeight: f32 = 0;
  resizable: boolean = true;
  titleBar: TitleBar = TitleBar.standard;
  // Two-way: the user's changes set them, and setting them moves the window.
  fullscreen?: Signal<boolean>;
  minimized?: Signal<boolean>;
  zoomed?: Signal<boolean>;
  focused?: Signal<boolean>;       // the window is key; set by the window only
  ref?: WindowRef;                 // for actions on this window, from any callback
  content: View;
}

export struct CenterOptions {
  animate: boolean = false;   // slide there, like Window > Center
}

// A handle for acting on a window: make one, pass it as Window.ref, and call
// it from callbacks, including the window's own views. Before its window
// opens and after it closes, its calls do nothing.
export class WindowRef on thread.main {
  private host: Option<Weak<WindowHost>>;

  constructor() {
    this.host = Option.none;
  }

  internal function bind(inout this, host: WindowHost): void {
    this.host = Option.some(weak host);
  }

  // Like the close button, after the current event: closing tears down the
  // views whose callback may be calling this.
  function close(): void {
    const window = this.native();
    if (window != null) {
      WebKit.NSOperationQueue.mainQueue.addOperationWithBlock(move () => window.performClose(null));
    }
  }

  function minimize(): void {
    const window = this.native();
    if (window != null) window.miniaturize(null);
  }

  function zoom(): void {
    const window = this.native();
    if (window != null) window.zoom(null);
  }

  // Like Window > Center: the middle of the screen's area outside the menu
  // bar and Dock. (A new window opens where NSWindow.center puts it, a little
  // above the middle, as Mac windows do.) The system's Center has no public
  // API; this copies it.
  function center(options: CenterOptions = CenterOptions()): void {
    const window = this.native();
    if (window != null) {
      let screen = window.screen;
      if (screen == null) screen = WebKit.NSScreen.mainScreen;
      if (screen != null) {
        const target = centeredFrame(window.frame, screen.visibleFrame);
        if (options.animate) {
          slide(window, target);
        } else {
          window.setFrame(target, display: true);
        }
      }
    }
  }

  // Brings the window to the front of the app's windows. Doesn't bring the
  // app in front of other apps.
  function focus(): void {
    const window = this.native();
    if (window != null) window.makeKeyAndOrderFront(null);
  }

  private function native(): WebKit.NSWindow | null {
    match (in this.host) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(host) => {
            const native: WebKit.NSWindow = host.window;
            return native;
          }
          failure(error) => {}
        }
      }
      none => {}
    }
    return null;
  }
}

export enum TitleBar {
  standard,
  hidden,          // no title text; the content runs under the traffic lights
}

export class App on thread.main {
  private rt: Runtime;
  private windows: Array<WindowHost>;
  private code: i32;
  private bar: Option<NativeMenu>;

  private constructor(rt: Runtime) {
    this.rt = rt;
    this.windows = Array<WindowHost>();
    this.code = 0;
    this.bar = Option.none;
  }

  // The AppKit application and a runtime. Zapp flushes it after each callback
  // it dispatches, then lays out the windows.
  static function create(): App {
    const application = WebKit.NSApplication.sharedApplication;
    application.setActivationPolicy(WebKit.NSApplicationActivationPolicyRegular);
    return new App(new Runtime(RuntimeOptions()));
  }

  function runtime(): Runtime {
    return this.rt;
  }

  function open(inout this, window: Window): void {
    const host = openWindow(this, this.rt, window);
    this.windows.push(host);
    this.settle();
  }

  // Sets the menu bar; the last call wins. An app that sets none gets the
  // default when it runs.
  function menu(inout this, menu: Menu): void {
    this.bar = Option.some(installMenu(this, in menu));
  }

  // Runs until the last window closes or quit(); returns the quit code.
  function run(inout this): i32 {
    const unset = match (in this.bar) {
      some(bar) => false;
      none => true;
    };
    if (unset) this.menu(defaultMenu());
    this.settle();
    const application = WebKit.NSApplication.sharedApplication;
    application.activate();
    application.run();
    return this.code;
  }

  function quit(inout this, code: i32): void {
    this.code = code;
    stopRunLoop();
  }

  // Applies queued signal writes, runs effects, and lays out every window.
  internal function settle(): void {
    this.rt.flush();
    let index: usize = 0;
    while (index < this.windows.length) {
      const host = this.windows[index];
      host.arrange();
      host.send();
      index = index + 1;
    }
  }

  internal function closed(inout this, closing: WindowHost): void {
    let kept = Array<WindowHost>();
    let index: usize = 0;
    while (index < this.windows.length) {
      const host = this.windows[index];
      if (host == closing) {
        host.dispose();
      } else {
        kept.push(host);
      }
      index = index + 1;
    }
    this.windows = kept;
    if (this.windows.length == 0) this.quit(0);
  }
}

// app.stop takes effect after the current event, so post one to end the loop.
function stopRunLoop(): void on thread.main {
  const application = WebKit.NSApplication.sharedApplication;
  application.stop(null);
  const noModifiers = WebKit.NSEventModifierFlagCapsLock ^ WebKit.NSEventModifierFlagCapsLock;
  const wake = WebKit.NSEvent.otherEventWithType(
    WebKit.NSEventTypeApplicationDefined,
    location: WebKit.NSMakePoint(0, 0), modifierFlags: noModifiers,
    timestamp: 0, windowNumber: 0, context: null, subtype: 0, data1: 0, data2: 0
  );
  if (wake != null) application.postEvent(wake, atStart: true);
}

// Items settle the app after they run; Quit quits it, so run() returns.
// `frame` moved to the middle of `area`. A window taller than the area keeps
// its top edge at the area's top, so its title bar stays reachable.
internal function centeredFrame(frame: WebKit.NSRect, area: WebKit.NSRect): WebKit.NSRect {
  const width = frame.size.width;
  const height = frame.size.height;
  const x = area.origin.x + (area.size.width - width) / 2;
  let y = area.origin.y + (area.size.height - height) / 2;
  if (height > area.size.height) y = area.origin.y + area.size.height - height;
  return WebKit.NSMakeRect(x, y, width, height);
}

// Moves a window to `frame` in a fixed time, by eye against Window > Center;
// AppKit's default grows with the distance moved.
function slide(window: WebKit.NSWindow, frame: WebKit.NSRect): void on thread.main {
  WebKit.NSAnimationContext.runAnimationGroup(move (context: WebKit.NSAnimationContext): void => {
    context.duration = 0.2;
    window.animator().setFrame(frame, display: true);
  });
}

// What double-clicking a title bar does, as set in System Settings > Desktop
// & Dock.
internal enum TitleBarAction {
  zoom,
  fill,
  minimize,
  nothing,
}

// The action for an AppleActionOnDoubleClick value. Any other value zooms,
// as in Chromium and Zed.
internal function titleBarAction(setting: String): TitleBarAction {
  if (setting == "Fill") return TitleBarAction.fill;
  if (setting == "Minimize") return TitleBarAction.minimize;
  if (setting == "None") return TitleBarAction.nothing;
  return TitleBarAction.zoom;
}

// Does what double-clicking window number `window`'s title bar does. Fill
// has no public API, so this copies Window > Fill as center copies Center.
internal function doubleClickTitleBar(window: isize): void on thread.main {
  const found = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window);
  if (found == null) return;
  let setting: String = "";   // unset zooms
  const stored = WebKit.NSUserDefaults.standardUserDefaults.stringForKey("AppleActionOnDoubleClick");
  if (stored != null) setting = stored;
  match (titleBarAction(setting)) {
    zoom => found.zoom(null);
    minimize => found.miniaturize(null);
    nothing => {}
    fill => {
      let screen = found.screen;
      if (screen == null) screen = WebKit.NSScreen.mainScreen;
      // shortcut: ignores "Tiled windows have margins"; inset by the margin
      // if Fill looks off next to the system's.
      if (screen != null) slide(found, screen.visibleFrame);
    }
  }
}

function installMenu(app: App, in menu: Menu): NativeMenu on thread.main {
  const settles = weak app;
  const quits = weak app;
  const bar = buildMenu(in menu, move (): void => settleApp(in settles), move (): void => quitApp(in quits));
  const application = WebKit.NSApplication.sharedApplication;
  application.mainMenu = bar.native;
  application.servicesMenu = bar.services;   // AppKit fills these in
  application.windowsMenu = bar.windows;
  return bar;
}

function quitApp(in link: Weak<App>): void on thread.main {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      live.quit(0);
    }
    failure(error) => {}
  }
}

function settleApp(in link: Weak<App>): void on thread.main {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      app.settle();
    }
    failure(error) => {}
  }
}

// The effects a mount collects, created under the window's root owner once
// the tree is built. A plain class, so the root's closure may hold it.
class Effects {
  items: Array<() => void>;
}

// A mounted view: its layout node, its native view, and the frame last set on
// it, so a pass sets only frames that changed.
struct Placed {
  node: Node;
  view: WebKit.NSView;
  applied: Frame;
}

// A tree laid out at its view's full size: the window's content, or a split
// pane, whose size AppKit sets.
struct LayoutRoot {
  node: Node;
  view: HostView;
}

// Everything Z owns for one window. Native views hold it only weakly.
class WindowHost on thread.main {
  window: AppWindow;
  roots: Array<LayoutRoot>;        // the content first, then panes, outer first
  placed: Array<Placed>;
  effects: Effects;
  connections: Array<objc.Connection>;
  registrations: Array<objc.Registration>;
  delegates: Array<objc.Adapter<WebKit.WKNavigationDelegate>>;   // WebKit holds delegates weakly
  interfaces: Array<objc.Adapter<WebKit.WKUIDelegate>>;
  events: Option<objc.Adapter<WebKit.NSWindowDelegate>>;   // the window holds it weakly
  menus: Array<objc.Adapter<WebKit.NSMenuDelegate>>;       // context menus hold theirs weakly
  fields: Array<FieldEdits>;
  pages: Array<Page>;
  owner: Option<Owner>;
  app: Weak<App>;
  arranging: boolean;

  // Lays out each root at its view's size and the backing scale, then sets
  // the frames that changed. Setting a split's frame makes AppKit size its
  // panes, so a pane is laid out after the root holding its split.
  function arrange(inout this): void {
    if (this.arranging) return;    // a pane resized by the frames this pass sets
    this.arranging = true;
    const scale = f32(this.window.backingScaleFactor);
    let index: usize = 0;
    while (index < this.roots.length) {
      const size = this.roots[index].view.bounds.size;
      layout(this.roots[index].node, Proposal({ width: f32(size.width), height: f32(size.height) }), scale);
      this.apply();
      index = index + 1;
    }
    this.arranging = false;
  }

  // Frames are relative to the parent node, and every node with children has
  // a native view, so they apply directly.
  function apply(inout this): void {
    let index: usize = 0;
    while (index < this.placed.length) {
      const frame = this.placed[index].node.frame();
      if (!sameFrame(frame, this.placed[index].applied)) {
        this.placed[index].view.frame = WebKit.NSMakeRect(f64(frame.x), f64(frame.y), f64(frame.width), f64(frame.height));
        this.placed[index].applied = frame;
      }
      index = index + 1;
    }
  }

  function dispose(inout this): void {
    match (this.owner) {
      some(owner) => {
        owner.dispose();
      }
      none => {}
    }
    this.owner = Option.none;
    let index: usize = 0;
    while (index < this.pages.length) {
      this.pages[index].dispose();
      index = index + 1;
    }
    this.pages = Array<Page>();
    this.connections = Array<objc.Connection>();
    this.registrations = Array<objc.Registration>();
    this.delegates = Array<objc.Adapter<WebKit.WKNavigationDelegate>>();
    this.interfaces = Array<objc.Adapter<WebKit.WKUIDelegate>>();
    this.events = Option.none;
    this.menus = Array<objc.Adapter<WebKit.NSMenuDelegate>>();
    this.fields = Array<FieldEdits>();
  }

  // Sends each bridged page what its session queued. After a flush.
  function send(): void {
    let index: usize = 0;
    while (index < this.pages.length) {
      this.pages[index].send();
      index = index + 1;
    }
  }

  // From AppWindow.close: the window is going away.
  function closed(): void {
    const upgraded = attempt this.app.upgrade();
    match (upgraded) {
      success(app) => {
        app.closed(this);
      }
      failure(error) => {}
    }
  }

  function mount(inout this, in view: View, parent: WebKit.NSView): Node {
    match (in view) {
      row(stack) => {
        return this.mountStack(in stack, Direction.row, parent);
      }
      column(stack) => {
        return this.mountStack(in stack, Direction.column, parent);
      }
      overlay(stack) => {
        return this.mountStack(in stack, Direction.overlay, parent);
      }
      spacer => {
        return Node.leaf(Style({ width: Length.grow(1), height: Length.grow(1) }), measureNothing());
      }
      text(text) => {
        return this.mountText(in text, parent);
      }
      button(button) => {
        return this.mountButton(in button, parent);
      }
      textField(field) => {
        return this.mountTextField(in field, parent);
      }
      webView(web) => {
        return this.mountWebView(in web, parent);
      }
      split(split) => {
        return this.mountSplit(in split, parent);
      }
      sidebar(stack) => {
        const material = new SidebarView(WebKit.NSMakeRect(0, 0, 0, 0));
        return this.mountContainer(in stack, Direction.column, material, parent);
      }
    }
  }

  function mountStack(inout this, in stack: Stack, direction: Direction, parent: WebKit.NSView): Node {
    const container = new FlippedView(WebKit.NSMakeRect(0, 0, 0, 0));
    return this.mountContainer(in stack, direction, container, parent);
  }

  // container is flipped and leaves its subviews where layout puts them.
  function mountContainer(inout this, in stack: Stack, direction: Direction, container: WebKit.NSView, parent: WebKit.NSView): Node {
    parent.addSubview(container);
    match (stack.contextMenu) {
      some(items) => this.attachMenu(container, items);
      none => {}
    }
    const style = stack.style;
    let node = Node.container(Style({ ...style, stack: direction }));
    this.place(node, container);
    let index: usize = 0;
    while (index < stack.children.length) {
      const child = this.mount(in stack.children[index], container);
      node.append(child);
      index = index + 1;
    }
    return node;
  }

  function mountText(inout this, in text: Text, parent: WebKit.NSView): Node {
    const label = WebKit.NSTextField.wrappingLabelWithString("");
    parent.addSubview(label);
    match (text.contextMenu) {
      some(items) => this.attachMenu(label, items);
      none => {}
    }
    const node = Node.leaf(text.style, measureText(label));
    this.place(node, label);
    const value = text.value;
    this.effects.items.push(move (): void => {
      const next = value();
      const shown: String = label.stringValue;
      if (shown != next) {
        label.stringValue = next;
        node.invalidate();
      }
    });
    return node;
  }

  function mountButton(inout this, in button: Button, parent: WebKit.NSView): Node {
    const control = WebKit.NSButton.alloc().init();
    control.bezelStyle = WebKit.NSBezelStylePush;
    parent.addSubview(control);
    match (button.contextMenu) {
      some(items) => this.attachMenu(control, items);
      none => {}
    }
    const node = Node.leaf(button.style, measureFitting(control));
    this.place(node, control);
    const title = button.title;
    this.effects.items.push(move (): void => {
      const next = title();
      const shown: String = control.title;
      if (shown != next) {
        control.title = next;
        node.invalidate();
      }
    });
    const enabled = button.enabled;
    this.effects.items.push(move (): void => {
      control.enabled = enabled();
    });
    const press = button.onPress;
    const link = this.app;
    this.connections.push(objc.connect(control, move (): void => {
      press();
      settleApp(in link);
    }));
    return node;
  }

  function mountTextField(inout this, in field: TextField, parent: WebKit.NSView): Node {
    let control = new EditableField(WebKit.NSMakeRect(0, 0, 0, 0));
    control.placeholderString = field.placeholder;
    parent.addSubview(control);
    const node = Node.leaf(field.style, measureFitting(control));
    this.place(node, control);
    const value = field.value;
    const shownField: WebKit.NSTextField = control;
    this.effects.items.push(move (): void => {
      const next = value.get();
      const shown: String = shownField.stringValue;
      if (shown != next) shownField.stringValue = next;
    });
    const edits = new FieldEdits({ control: control, value: value, app: this.app });
    control.attach(edits);
    this.fields.push(edits);
    match (field.onSubmit) {
      some(submit) => {
        const link = this.app;
        this.connections.push(objc.connect(control, move (): void => {
          submit();
          settleApp(in link);
        }));
      }
      none => {}
    }
    return node;
  }

  // The page loads from zapp://app/, served from the entry's folder. Every
  // WebView shares the default persistent data store, so pages share storage.
  function mountWebView(inout this, in web: WebView, parent: WebKit.NSView): Node {
    const entry: WebKit.NSString = copy web.entry;
    let root: String = entry.stringByDeletingLastPathComponent;
    if (root == "") root = ".";
    const configuration = WebKit.WKWebViewConfiguration.new();
    configuration.preferences.javaScriptCanOpenWindowsAutomatically = false;   // macOS defaults it on
    const server = new Files({ root: root });
    const files = objc.adapt<WebKit.WKURLSchemeHandler>(server);
    configuration.setURLSchemeHandler(files, forURLScheme: "zapp");
    const controller = configuration.userContentController;
    const webview = makeWebView(in web, configuration);
    let page = new Page({ view: webview, controller: controller, files: files, session: Option.none });
    if (!isEmpty(in web.bridge)) this.connect(page, BridgeSession.create(in web.bridge));
    page.refresh();
    const saver = new Downloads({ folder: downloadsFolder() });
    const navigation = new Navigation({ page: weak page, downloads: objc.adapt<WebKit.WKDownloadDelegate>(saver) });
    const delegate = objc.adapt<WebKit.WKNavigationDelegate>(navigation);
    webview.navigationDelegate = delegate;
    this.delegates.push(delegate);
    const ui = new PageUI({});
    const asked = objc.adapt<WebKit.WKUIDelegate>(ui);
    webview.UIDelegate = asked;
    this.interfaces.push(asked);
    this.pages.push(page);
    const name: String = entry.lastPathComponent;
    const address: WebKit.NSString = `zapp://app/${name}`;
    const url = WebKit.NSURL.URLWithString(address);
    if (url != null) webview.loadRequest(WebKit.NSURLRequest.requestWithURL(url));
    parent.addSubview(webview);
    const node = Node.leaf(web.style, measureNothing());
    this.place(node, webview);
    return node;
  }

  // Gives a page its bridge session: the effects that queue its patches, and
  // the message handler.
  function connect(inout this, page: Page, session: BridgeSession): void {
    let bound = session;
    bound.bind(Caller({ window: this.window.windowNumber }));   // a page stays in the window it mounted in
    const effects = session.effects();
    let index: usize = 0;
    while (index < effects.length) {
      this.effects.items.push(effects[index]);
      index = index + 1;
    }
    page.attach(session);
    const messages = new Messages({ page: weak page, app: this.app });
    const controller = page.controller;
    this.registrations.push(objc.register({
      add: controller.addScriptMessageHandler(messages, "zapp"),
      remove: controller.removeScriptMessageHandlerForName("zapp"),
    }));
  }

  // The split fills its parent; SplitView sizes the panes, AppKit drags the dividers.
  function mountSplit(inout this, in split: Split, parent: WebKit.NSView): Node {
    const holdsFirst = split.panes.length > 0 && isSidebar(in split.panes[0]);
    const splitView = new SplitView(holdsFirst);
    parent.addSubview(splitView);
    const node = Node.leaf(Style({ width: Length.grow(1), height: Length.grow(1) }), measureNothing());
    this.place(node, splitView);
    let index: usize = 0;
    while (index < split.panes.length) {
      this.mountPane(in split.panes[index], splitView, index == 0 && holdsFirst);
      index = index + 1;
    }
    return node;
  }

  // A pane is its own layout root, and its view fills it. A leading sidebar
  // starts at its fixed width, else 200; other panes start at 0 and share
  // what's left.
  function mountPane(inout this, in view: View, splitView: WebKit.NSSplitView, held: boolean): void {
    let pane = new HostView(WebKit.NSMakeRect(0, 0, 0, 0));
    pane.attach(this);
    let top = this.mount(in view, pane);
    const style = top.style();
    let width: f32 = 0;
    if (held) {
      width = fixedPoints(style.width);
      if (width == 0) width = 200;
    }
    const filled = filling(style);
    top.setStyle(Style({ ...filled, width: Length.grow(1) }));
    let root = Node.container(Style({ stack: Direction.overlay, width: Length.grow(1), height: Length.grow(1) }));
    root.append(top);
    this.roots.push(LayoutRoot({ node: root, view: pane }));
    pane.frame = WebKit.NSMakeRect(0, 0, f64(width), 0);
    splitView.addSubview(pane);
  }

  // A view without a menu passes the right-click to its parent, so a
  // container's menu covers its children.
  function attachMenu(inout this, view: WebKit.NSView, items: () => Array<MenuItem> on thread.main): void {
    const settles = this.app;
    const quits = this.app;
    this.menus.push(attachContextMenu(view, items, move (): void => settleApp(in settles), move (): void => quitApp(in quits)));
  }

  function place(inout this, node: Node, view: WebKit.NSView): void {
    this.placed.push(Placed({ node: node, view: view, applied: Frame({ x: -1, y: -1, width: -1, height: -1 }) }));
  }
}

function openWindow(app: App, rt: Runtime, window: Window): WindowHost on thread.main {
  let native = makeWindow(in window);
  const content = new HostView(WebKit.NSMakeRect(0, 0, f64(window.width), f64(window.height)));   // AppKit resizes it to the content area
  native.contentView = content;
  // The window's content fills it: its fit axes grow.
  const root = Node.container(Style({ stack: Direction.overlay, width: Length.grow(1), height: Length.grow(1) }));
  let host = new WindowHost({
    window: native,
    roots: Array<LayoutRoot>(),
    placed: Array<Placed>(),
    effects: new Effects({ items: Array<() => void>() }),
    connections: Array<objc.Connection>(),
    registrations: Array<objc.Registration>(),
    delegates: Array<objc.Adapter<WebKit.WKNavigationDelegate>>(),
    interfaces: Array<objc.Adapter<WebKit.WKUIDelegate>>(),
    events: Option.none,
    menus: Array<objc.Adapter<WebKit.NSMenuDelegate>>(),
    fields: Array<FieldEdits>(),
    pages: Array<Page>(),
    owner: Option.none,
    app: weak app,
    arranging: false,
  });
  content.attach(host);
  native.attach(host);
  host.roots.push(LayoutRoot({ node: root, view: content }));
  let top = host.mount(in window.content, content);
  top.setStyle(filling(top.style()));
  root.append(top);
  // Effects reach native views through their imported AppKit types.
  const titled: WebKit.NSWindow = native;
  const title = window.title;
  host.effects.items.push(move (): void => {
    titled.title = title();
  });
  const link = weak app;
  const { fullscreen, minimized, zoomed, focused, ref } = move window;
  match (ref) {
    some(handle) => {
      let bound = handle;
      bound.bind(host);
    }
    none => {}
  }
  const events = new WindowEvents({
    window: titled,
    fullscreen: fullscreen,
    minimized: minimized,
    zoomed: zoomed,
    focused: focused,
    settle: move (): void => settleApp(in link),
  });
  const moves = events.effects();
  const delegate = objc.adapt<WebKit.NSWindowDelegate>(events);
  native.delegate = delegate;
  host.events = Option.some(delegate);
  let item: usize = 0;
  while (item < moves.length) {
    host.effects.items.push(moves[item]);
    item = item + 1;
  }
  const effects = host.effects;
  host.owner = Option.some(rt.root(move (): void => {
    let index: usize = 0;
    while (index < effects.items.length) {
      rt.effect(effects.items[index]);
      index = index + 1;
    }
  }));
  native.center();
  native.makeKeyAndOrderFront(null);
  return host;
}

// The native window for `window`'s options, not yet shown.
internal function makeWindow(in window: Window): AppWindow on thread.main {
  const minWidth = f64(window.minWidth);
  const minHeight = f64(window.minHeight);
  // AppKit applies the minimum only to the user's resizing.
  const width = f64(window.width) < minWidth ? minWidth : f64(window.width);
  const height = f64(window.height) < minHeight ? minHeight : f64(window.height);
  let style = WebKit.NSWindowStyleMaskTitled | WebKit.NSWindowStyleMaskClosable | WebKit.NSWindowStyleMaskMiniaturizable;
  if (window.resizable) style = style | WebKit.NSWindowStyleMaskResizable;
  const hidden = match (window.titleBar) {
    standard => false;
    hidden => true;
  };
  if (hidden) style = style | WebKit.NSWindowStyleMaskFullSizeContentView;
  let native = new AppWindow(WebKit.NSMakeRect(0, 0, width, height), style);
  native.releasedWhenClosed = false;
  native.contentMinSize = WebKit.NSMakeSize(minWidth, minHeight);
  if (hidden) {
    native.titlebarAppearsTransparent = true;
    native.titleVisibility = WebKit.NSWindowTitleHidden;
  }
  return native;
}

function filling(style: Style): Style {
  return Style({
    ...style,
    width: isFit(style.width) ? Length.grow(1) : style.width,
    height: isFit(style.height) ? Length.grow(1) : style.height,
  });
}

function isFit(length: Length): boolean {
  match (length) {
    fit => {
      return true;
    }
    fixed(points) => {
      return false;
    }
    grow(weight) => {
      return false;
    }
  }
}

function fixedPoints(length: Length): f32 {
  match (length) {
    fixed(points) => {
      return points;
    }
    fit => {
      return 0;
    }
    grow(weight) => {
      return 0;
    }
  }
}

function isSidebar(in view: View): boolean {
  match (in view) {
    sidebar(stack) => {
      return true;
    }
    _ => {
      return false;
    }
  }
}

function sameFrame(left: Frame, right: Frame): boolean {
  return left.x == right.x && left.y == right.y && left.width == right.width && left.height == right.height;
}

function measureNothing(): Measure {
  return Measure.create((proposal: Proposal): Size => Size({ width: 0, height: 0 }));
}

// A control's fitting size; an empty text field reports width 0.
function measureFitting(view: WebKit.NSView): Measure {
  return Measure.create(move (proposal: Proposal): Size => {
    const fitting = view.fittingSize;
    return Size({ width: f32(fitting.width), height: f32(fitting.height) });
  });
}

// A wrapping label's size at the proposed width; none asks for one line.
function measureText(label: WebKit.NSTextField): Measure {
  return Measure.create(move (proposal: Proposal): Size => {
    let width: f64 = 0;
    match (proposal.width) {
      some(proposed) => {
        width = f64(proposed);
      }
      none => {}
    }
    label.preferredMaxLayoutWidth = width;
    const fitting = label.fittingSize;
    return Size({ width: f32(fitting.width), height: f32(fitting.height) });
  });
}

// A layout root's view (a window's content or a split pane): top-left origin
// like layout's Frame, and lays the window out when AppKit resizes it. Native
// subclasses hold Z state weakly and keep none of their own, because AppKit
// calls back into them.
class HostView extends WebKit.NSView on thread.main {
  private host: Option<Weak<WindowHost>>;

  constructor(frame: WebKit.NSRect) {
    super.initWithFrame(frame);
    this.host = Option.none;
  }

  function attach(inout this, host: WindowHost): void {
    this.host = Option.some(weak host);
  }

  override function isFlipped(): boolean as "isFlipped" {
    return true;
  }

  override function resizeSubviews(oldSize: WebKit.NSSize): void as "resizeSubviewsWithOldSize:" {
    match (in this.host) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(host) => {
            host.arrange();
          }
          failure(error) => {}
        }
      }
      none => {}
    }
  }
}

// A container's view: top-left origin; layout places its children.
class FlippedView extends WebKit.NSView on thread.main {
  constructor(frame: WebKit.NSRect) {
    super.initWithFrame(frame);
  }

  override function isFlipped(): boolean as "isFlipped" {
    return true;
  }

  override function resizeSubviews(oldSize: WebKit.NSSize): void as "resizeSubviewsWithOldSize:" {}
}

// A page's WebView with its options; loads nothing.
internal function makeWebView(in web: WebView, configuration: WebKit.WKWebViewConfiguration): PageWebView on thread.main {
  match (in web.userAgentSuffix) {
    some(suffix) => configuration.applicationNameForUserAgent = copy suffix;
    none => {}
  }
  const webview = new PageWebView(WebKit.CGRectMake(0, 0, 0, 0), configuration);
  webview.inspectable = web.inspectable;
  webview.pageZoom = web.zoom;
  webview.allowsMagnification = web.pinchToZoom;
  match (in web.underPageColor) {
    some(color) => webview.underPageBackgroundColor = WebKit.NSColor.colorWithSRGBRed(color.red, green: color.green, blue: color.blue, alpha: color.alpha);
    none => {}
  }
  match (in web.userAgent) {
    some(agent) => webview.customUserAgent = copy agent;
    none => {}
  }
  return webview;
}

// A page's WebView. WebKit's own context menu loses Reload and Back/Forward,
// which would reload or navigate the app's page away.
class PageWebView extends WebKit.WKWebView on thread.main {
  constructor(frame: WebKit.NSRect, configuration: WebKit.WKWebViewConfiguration) {
    super.initWithFrame(frame, configuration: configuration);
  }

  override function willOpenMenu(in menu: WebKit.NSMenu, in event: WebKit.NSEvent): void as "willOpenMenu:withEvent:" {
    super.willOpenMenu(menu, withEvent: event);
    dropPageNavigation(in menu);
  }
}

// A sidebar's container: flipped like FlippedView, drawn with the sidebar
// material behind the window.
class SidebarView extends WebKit.NSVisualEffectView on thread.main {
  constructor(frame: WebKit.NSRect) {
    super.initWithFrame(frame);
    this.material = WebKit.NSVisualEffectMaterialSidebar;
    this.blendingMode = WebKit.NSVisualEffectBlendingModeBehindWindow;
  }

  override function isFlipped(): boolean as "isFlipped" {
    return true;
  }

  override function resizeSubviews(oldSize: WebKit.NSSize): void as "resizeSubviewsWithOldSize:" {}
}

// Side-by-side panes. When the split resizes, a leading sidebar keeps its
// width and the other panes share the rest in proportion, or equally while
// they are all 0 wide. AppKit drags the dividers. Holding priorities would
// do this, but only under Auto Layout, which Zapp doesn't use.
class SplitView extends WebKit.NSSplitView on thread.main {
  private holdsFirst: boolean;

  constructor(holdsFirst: boolean) {
    super.initWithFrame(WebKit.NSMakeRect(0, 0, 0, 0));
    this.holdsFirst = holdsFirst;
    this.vertical = true;
    this.dividerStyle = WebKit.NSSplitViewDividerStyleThin;
  }

  override function resizeSubviews(oldSize: WebKit.NSSize): void as "resizeSubviewsWithOldSize:" {
    const panes = this.subviews;
    const count = panes.count;
    if (count == 0) return;
    const size = this.bounds.size;
    const divider = this.dividerThickness;
    let available = size.width - divider * f64(count - 1);
    if (available < 0) available = 0;
    let held: f64 = 0;
    let flexible: f64 = 0;
    let index: usize = 0;
    while (index < count) {
      const pane = panes.objectAtIndex(index);
      if (pane instanceof WebKit.NSView) {
        if (index == 0 && this.holdsFirst) held = pane.frame.size.width;
        else flexible = flexible + pane.frame.size.width;
      }
      index = index + 1;
    }
    // A sidebar alone fills the split, and shrinks when the split is narrower.
    if (count == 1 || held > available) held = available;
    const rest = available - held;
    const shares = f64(this.holdsFirst ? count - 1 : count);
    let x: f64 = 0;
    index = 0;
    while (index < count) {
      const pane = panes.objectAtIndex(index);
      if (pane instanceof WebKit.NSView) {
        let width = held;
        if (index > 0 || !this.holdsFirst) {
          width = flexible > 0 ? pane.frame.size.width * rest / flexible : rest / shares;
        }
        pane.frame = this.backingAlignedRect(WebKit.NSMakeRect(x, 0, width, size.height), options: WebKit.NSAlignAllEdgesNearest);
        x = x + width + divider;
      }
      index = index + 1;
    }
  }
}

// A window that tells its host when it closes; the last one ends run().
class AppWindow extends WebKit.NSWindow on thread.main {
  private host: Option<Weak<WindowHost>>;

  constructor(rect: WebKit.NSRect, style: WebKit.NSWindowStyleMask) {
    super.initWithContentRect(
      rect,
      styleMask: style,
      backing: WebKit.NSBackingStoreBuffered,
      defer: false
    );
    this.host = Option.none;
  }

  function attach(inout this, host: WindowHost): void {
    this.host = Option.some(weak host);
  }

  override function close(): void as "close" {
    super.close();
    match (in this.host) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(host) => {
            host.closed();
          }
          failure(error) => {}
        }
      }
      none => {}
    }
  }
}

// A text field that reports each edit.
class EditableField extends WebKit.NSTextField on thread.main {
  private edits: Option<Weak<FieldEdits>>;

  constructor(frame: WebKit.NSRect) {
    super.initWithFrame(frame);
    this.edits = Option.none;
  }

  function attach(inout this, edits: FieldEdits): void {
    this.edits = Option.some(weak edits);
  }

  override function textDidChange(in notification: WebKit.NSNotification): void as "textDidChange:" {
    super.textDidChange(notification);
    match (in this.edits) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(edits) => {
            edits.changed();
          }
          failure(error) => {}
        }
      }
      none => {}
    }
  }
}

// Writes a text field's edits to its signal as they happen.
class FieldEdits on thread.main {
  control: EditableField;
  value: Signal<String>;
  app: Weak<App>;

  function changed(): void {
    const edited: String = this.control.stringValue;
    this.value.set(edited);
    const link = this.app;
    settleApp(in link);
  }
}

// A WebView's page: its files, and its bridge session when it has one.
class Page on thread.main {
  view: WebKit.WKWebView;
  controller: WebKit.WKUserContentController;
  files: objc.Adapter<WebKit.WKURLSchemeHandler>;
  session: Option<BridgeSession>;

  function attach(inout this, session: BridgeSession): void {
    this.session = Option.some(session);
  }

  // From the message handler: a main-frame message on the app origin.
  function receive(in text: String): void {
    match (this.session) {
      some(session) => {
        let live = session;
        live.receive(in text);
      }
      none => {}
    }
  }

  // Replaces the document-start script with current values, so the next
  // document reads them at load. Its hello then fetches anything newer.
  function refresh(): void {
    match (this.session) {
      some(session) => {
        const source = session.snapshot();
        const script = WebKit.WKUserScript.alloc().initWithSource(
          move source,
          injectionTime: WebKit.WKUserScriptInjectionTimeAtDocumentStart,
          forMainFrameOnly: true
        );
        this.controller.removeAllUserScripts();
        this.controller.addUserScript(script);
      }
      none => {}
    }
  }

  function send(): void {
    match (this.session) {
      some(session) => {
        let live = session;
        const script = live.batch();
        if (script != "") this.view.evaluateJavaScript(move script, completionHandler: (result, error): void => {});
      }
      none => {}
    }
  }

  function dispose(): void {
    match (this.session) {
      some(session) => {
        let live = session;
        live.dispose();
      }
      none => {}
    }
  }
}

// Bridge messages count only from the main frame on the app origin: srcdoc
// and same-origin iframes report zapp://app too, so the origin alone is not
// enough.
class Messages on thread.main implements WebKit.WKScriptMessageHandler {
  page: Weak<Page>;
  app: Weak<App>;

  function receive(
    in controller: WebKit.WKUserContentController,
    in message: WebKit.WKScriptMessage
  ): void as "userContentController:didReceiveScriptMessage:" {
    const frame = message.frameInfo;
    const origin = frame.securityOrigin;
    const scheme: String = origin.protocol;
    const host: String = origin.host;
    if (!frame.mainFrame || scheme != "zapp" || host != "app") return;
    const body = message.body;
    if (body instanceof WebKit.NSString) {
      const text: String = body;
      const link = this.page;
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(page) => {
          page.receive(in text);
        }
        failure(error) => {}
      }
      const app = this.app;
      settleApp(in app);
    }
  }
}

// The main frame stays on the app origin; web links open in the default
// browser. Each main-frame load on the app origin gets a fresh snapshot.
class Navigation on thread.main implements WebKit.WKNavigationDelegate {
  page: Weak<Page>;
  downloads: objc.Adapter<WebKit.WKDownloadDelegate>;   // a download holds its delegate weakly

  function decide(
    in webView: WebKit.WKWebView,
    in action: WebKit.WKNavigationAction,
    in decisionHandler: (policy: WebKit.WKNavigationActionPolicy) => void
  ): void as "webView:decidePolicyForNavigationAction:decisionHandler:" {
    const url = action.request.URL;
    if (url == null) {
      decisionHandler(WebKit.WKNavigationActionPolicyCancel);
      return;
    }
    const scheme = url.scheme;
    const host = url.host;
    const onApp = scheme != null && host != null && scheme.isEqualToString("zapp") && host.isEqualToString("app");
    const target = action.targetFrame;
    // `<a download>` of a blob: or data: URL in the app's own page. WebKit's
    // downloader can't fetch zapp:// URLs, and an iframe can't save files.
    if (action.shouldPerformDownload) {
      const saves = scheme != null && (scheme.isEqualToString("blob") || scheme.isEqualToString("data"));
      if (saves && target != null && target.mainFrame) {
        decisionHandler(WebKit.WKNavigationActionPolicyDownload);
      } else {
        decisionHandler(WebKit.WKNavigationActionPolicyCancel);
      }
      return;
    }
    if (target != null && !target.mainFrame) {
      decisionHandler(WebKit.WKNavigationActionPolicyAllow);  // iframes can't reach the bridge
      return;
    }
    if (target != null && onApp) {
      const link = this.page;
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(page) => {
          page.refresh();
        }
        failure(error) => {}
      }
      decisionHandler(WebKit.WKNavigationActionPolicyAllow);
      return;
    }
    openOutside(in url);
    decisionHandler(WebKit.WKNavigationActionPolicyCancel);
  }

  function becameDownload(
    in webView: WebKit.WKWebView,
    in action: WebKit.WKNavigationAction,
    in download: WebKit.WKDownload
  ): void as "webView:navigationAction:didBecomeDownload:" {
    download.delegate = this.downloads;
  }
}

// Serves zapp://app/<path> from the entry's folder. shortcut: files come from
// the working directory; embedded builds (std/embed) and the Vite dev server
// come with the web tooling.
class Files on thread.main implements WebKit.WKURLSchemeHandler {
  root: String;

  function start(
    in webView: WebKit.WKWebView,
    in task: WebKit.WKURLSchemeTask
  ): void as "webView:startURLSchemeTask:" {
    const url = task.request.URL;
    if (url == null) {
      refuse(task, 400);
      return;
    }
    const host = url.host;
    const requested = url.path;
    if (host == null || requested == null || !host.isEqualToString("app") || requested.containsString("..")) {
      refuse(task, 403);
      return;
    }
    const path: String = requested;
    const file: WebKit.NSString = `${this.root}${path}`;
    const data = WebKit.NSData.dataWithContentsOfFile(file);
    if (data == null) {
      refuse(task, 404);
      return;
    }
    const response = WebKit.NSURLResponse.alloc().initWithURL(
      url,
      MIMEType: mimeType(requested),
      expectedContentLength: isize(data.length),
      textEncodingName: "utf-8"
    );
    task.didReceiveResponse(response);
    task.didReceiveData(data);
    task.didFinish();
  }

  function stop(
    in webView: WebKit.WKWebView,
    in task: WebKit.WKURLSchemeTask
  ): void as "webView:stopURLSchemeTask:" {}
}

// WebKit needs exact types for module scripts and stylesheets; it sniffs the rest.
function mimeType(in path: WebKit.NSString): WebKit.NSString on thread.main {
  if (path.hasSuffix(".html")) return "text/html";
  if (path.hasSuffix(".js") || path.hasSuffix(".mjs")) return "text/javascript";
  if (path.hasSuffix(".css")) return "text/css";
  if (path.hasSuffix(".json")) return "application/json";
  if (path.hasSuffix(".svg")) return "image/svg+xml";
  if (path.hasSuffix(".wasm")) return "application/wasm";
  return "application/octet-stream";
}

function refuse(in task: WebKit.WKURLSchemeTask, status: isize): void on thread.main {
  task.didFailWithError(WebKit.NSError.errorWithDomain("zapp", code: status, userInfo: null));
}
