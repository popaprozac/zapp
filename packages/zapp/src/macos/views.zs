// The macOS windows and views: MacWindow is a NativeWindow, keeping each view
// by its ViewId. Native subclasses keep no Z state of their own: they reach
// core code's callbacks through weak links to listeners MacWindow keeps.

import objc from "std/objc";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { Frame, Measure, Proposal, Size } from "layout";
import { BridgeSession } from "../bridge.zs";
import { NativeWindow, PageSpec, ViewId, WindowSpec, WindowState } from "../host.zs";
import { MenuItem } from "../menu.zs";
import { attachContextMenu } from "./menu.zs";
import { Page, openPage } from "./page.zs";

export class MacWindow on thread.main implements NativeWindow {
  private window: AppWindow;
  private root: HostView;
  private views: Array<WebKit.NSView>;        // by ViewId; the content view first
  private wraps: Array<boolean>;              // by ViewId: a text, measured wrapped
  private connections: Array<objc.Connection>;
  private menus: Array<objc.Adapter<WebKit.NSMenuDelegate>>;   // context menus hold theirs weakly
  private listeners: Array<Listener>;         // native views hold them weakly
  private edits: Array<EditListener>;
  private pages: Array<Page>;
  private events: Option<objc.Adapter<WebKit.NSWindowDelegate>>;   // the window holds it weakly

  constructor(spec: WindowSpec) {
    this.window = makeWindow(in spec);
    // AppKit resizes it to the content area.
    this.root = new HostView(WebKit.NSMakeRect(0, 0, f64(spec.width), f64(spec.height)));
    this.window.contentView = this.root;
    this.views = Array<WebKit.NSView>();
    this.views.push(this.root);
    this.wraps = Array<boolean>(false);
    this.connections = Array<objc.Connection>();
    this.menus = Array<objc.Adapter<WebKit.NSMenuDelegate>>();
    this.listeners = Array<Listener>();
    this.edits = Array<EditListener>();
    this.pages = Array<Page>();
    this.events = Option.none;
  }

  function listen(inout this, resized: () => void on thread.main, closed: () => void on thread.main, changed: () => void on thread.main): void {
    let content = this.root;
    content.listen(this.keep(resized));
    let window = this.window;
    window.listen(this.keep(closed));
    const events = new WindowEvents({ changed: changed });
    const delegate = objc.adapt<WebKit.NSWindowDelegate>(events);
    window.delegate = delegate;
    this.events = Option.some(delegate);
  }

  function number(): isize {
    return this.window.windowNumber;
  }

  function scale(): f32 {
    return f32(this.window.backingScaleFactor);
  }

  function setTitle(in title: String): void {
    const window = this.window;
    window.title = copy title;
  }

  function show(): void {
    const window = this.window;
    window.center();
    window.makeKeyAndOrderFront(null);
  }

  function state(): WindowState {
    const window = this.window;
    return WindowState({
      fullscreen: isFullscreen(in window),
      minimized: window.miniaturized,
      zoomed: window.zoomed,
      focused: window.keyWindow,
    });
  }

  function setFullscreen(value: boolean): void {
    const window = this.window;
    if (value != isFullscreen(in window)) window.toggleFullScreen(null);
  }

  function setMinimized(value: boolean): void {
    const window = this.window;
    if (value && !window.miniaturized) window.miniaturize(null);
    if (!value && window.miniaturized) window.deminiaturize(null);
  }

  function setZoomed(value: boolean): void {
    const window = this.window;
    if (value != window.zoomed) window.zoom(null);
  }

  function content(): ViewId {
    return ViewId({ index: 0 });
  }

  function release(inout this): void {
    let index: usize = 0;
    while (index < this.pages.length) {
      this.pages[index].dispose();
      index = index + 1;
    }
    this.pages = Array<Page>();
    this.connections = Array<objc.Connection>();
    this.menus = Array<objc.Adapter<WebKit.NSMenuDelegate>>();
    this.events = Option.none;
    this.listeners = Array<Listener>();
    this.edits = Array<EditListener>();
  }

  function addContainer(inout this, parent: ViewId, sidebar: boolean): ViewId {
    if (sidebar) return this.add(parent, new SidebarView(WebKit.NSMakeRect(0, 0, 0, 0)), false);
    return this.add(parent, new FlippedView(WebKit.NSMakeRect(0, 0, 0, 0)), false);
  }

  function addText(inout this, parent: ViewId): ViewId {
    return this.add(parent, WebKit.NSTextField.wrappingLabelWithString(""), true);
  }

  function addButton(inout this, parent: ViewId, pressed: () => void on thread.main): ViewId {
    const control = WebKit.NSButton.alloc().init();
    control.bezelStyle = WebKit.NSBezelStylePush;
    this.connections.push(objc.connect(control, move (): void => pressed()));
    return this.add(parent, control, false);
  }

  function addTextField(inout this, parent: ViewId, in placeholder: String, edited: (in text: String) => void on thread.main, submitted: Option<() => void on thread.main>): ViewId {
    let control = new EditableField(WebKit.NSMakeRect(0, 0, 0, 0));
    control.placeholderString = copy placeholder;
    const listener = new EditListener({ run: edited });
    control.listen(listener);
    this.edits.push(listener);
    match (submitted) {
      some(submit) => this.connections.push(objc.connect(control, move (): void => submit()));
      none => {}
    }
    return this.add(parent, control, false);
  }

  function addSplit(inout this, parent: ViewId, holdsFirst: boolean): ViewId {
    return this.add(parent, new SplitView(holdsFirst), false);
  }

  function addPane(inout this, split: ViewId, width: f32, resized: () => void on thread.main): ViewId {
    let pane = new HostView(WebKit.NSMakeRect(0, 0, f64(width), 0));
    pane.listen(this.keep(resized));
    return this.add(split, pane, false);
  }

  function addWebView(inout this, parent: ViewId, in spec: PageSpec, session: Option<BridgeSession>, settle: () => void on thread.main): ViewId {
    const page = openPage(in spec, session, settle);
    const view = page.view;
    this.pages.push(page);
    return this.add(parent, view, false);
  }

  function setContextMenu(inout this, view: ViewId, items: () => Array<MenuItem> on thread.main, settle: () => void on thread.main, quit: () => void on thread.main): void {
    this.menus.push(attachContextMenu(this.views[view.index], items, settle, quit));
  }

  function setText(view: ViewId, in text: String): boolean {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSButton) {
      const shown: String = native.title;
      if (shown == text) return false;
      native.title = copy text;
      return true;
    }
    if (native instanceof WebKit.NSTextField) {
      const shown: String = native.stringValue;
      if (shown == text) return false;
      native.stringValue = copy text;
      return true;
    }
    return false;
  }

  function setEnabled(view: ViewId, enabled: boolean): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSControl) native.enabled = enabled;
  }

  function setFieldText(view: ViewId, in text: String): void {
    const native = this.views[view.index];
    if (native instanceof WebKit.NSTextField) {
      const shown: String = native.stringValue;
      if (shown != text) native.stringValue = copy text;
    }
  }

  function size(view: ViewId): Size {
    const size = this.views[view.index].bounds.size;
    return Size({ width: f32(size.width), height: f32(size.height) });
  }

  function setFrame(view: ViewId, frame: Frame): void {
    const native = this.views[view.index];
    native.frame = WebKit.NSMakeRect(f64(frame.x), f64(frame.y), f64(frame.width), f64(frame.height));
  }

  function measure(view: ViewId): Measure {
    const native = this.views[view.index];
    if (this.wraps[view.index] && native instanceof WebKit.NSTextField) return measureText(native);
    return measureFitting(native);
  }

  function sendPages(): void {
    let index: usize = 0;
    while (index < this.pages.length) {
      this.pages[index].send();
      index = index + 1;
    }
  }

  private function keep(inout this, run: () => void on thread.main): Listener {
    const listener = new Listener({ run: run });
    this.listeners.push(listener);
    return listener;
  }

  private function add(inout this, parent: ViewId, view: WebKit.NSView, wraps: boolean): ViewId {
    this.views[parent.index].addSubview(view);
    this.views.push(view);
    this.wraps.push(wraps);
    return ViewId({ index: this.views.length - 1 });
  }
}

// The native window for `spec`, not yet shown.
internal function makeWindow(in spec: WindowSpec): AppWindow on thread.main {
  const minWidth = f64(spec.minWidth);
  const minHeight = f64(spec.minHeight);
  // AppKit applies the minimum only to the user's resizing.
  const width = f64(spec.width) < minWidth ? minWidth : f64(spec.width);
  const height = f64(spec.height) < minHeight ? minHeight : f64(spec.height);
  let style = WebKit.NSWindowStyleMaskTitled | WebKit.NSWindowStyleMaskClosable | WebKit.NSWindowStyleMaskMiniaturizable;
  if (spec.resizable) style = style | WebKit.NSWindowStyleMaskResizable;
  if (spec.hiddenTitleBar) style = style | WebKit.NSWindowStyleMaskFullSizeContentView;
  let native = new AppWindow(WebKit.NSMakeRect(0, 0, width, height), style);
  native.releasedWhenClosed = false;
  native.contentMinSize = WebKit.NSMakeSize(minWidth, minHeight);
  if (spec.hiddenTitleBar) {
    native.titlebarAppearsTransparent = true;
    native.titleVisibility = WebKit.NSWindowTitleHidden;
  }
  return native;
}

function isFullscreen(in window: WebKit.NSWindow): boolean on thread.main {
  return (window.styleMask & WebKit.NSWindowStyleMaskFullScreen) == WebKit.NSWindowStyleMaskFullScreen;
}

// A control's fitting size; an empty text field reports width 0. Layout
// calls it on the main thread.
function measureFitting(view: WebKit.NSView): Measure on thread.main {
  return Measure.create(move (proposal: Proposal): Size => {
    const fitting = view.fittingSize;
    return Size({ width: f32(fitting.width), height: f32(fitting.height) });
  });
}

// A wrapping label's size at the proposed width; none asks for one line.
function measureText(label: WebKit.NSTextField): Measure on thread.main {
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

// Tells the window's tree when its fullscreen, minimized, zoomed, or key
// state may have changed.
class WindowEvents on thread.main implements WebKit.NSWindowDelegate {
  changed: () => void on thread.main;

  function didMiniaturize(in notification: WebKit.NSNotification): void as "windowDidMiniaturize:" {
    this.report();
  }

  function didDeminiaturize(in notification: WebKit.NSNotification): void as "windowDidDeminiaturize:" {
    this.report();
  }

  function didEnterFullScreen(in notification: WebKit.NSNotification): void as "windowDidEnterFullScreen:" {
    this.report();
  }

  function didExitFullScreen(in notification: WebKit.NSNotification): void as "windowDidExitFullScreen:" {
    this.report();
  }

  // Zooming resizes the window.
  function didResize(in notification: WebKit.NSNotification): void as "windowDidResize:" {
    this.report();
  }

  function didBecomeKey(in notification: WebKit.NSNotification): void as "windowDidBecomeKey:" {
    this.report();
  }

  function didResignKey(in notification: WebKit.NSNotification): void as "windowDidResignKey:" {
    this.report();
  }

  function report(): void {
    const changed = this.changed;
    changed();
  }
}

// A callback from a native view.
class Listener on thread.main {
  run: () => void on thread.main;

  function call(): void {
    const run = this.run;
    run();
  }
}

class EditListener on thread.main {
  run: (in text: String) => void on thread.main;

  function call(in text: String): void {
    const run = this.run;
    run(in text);
  }
}

// A layout root's view (a window's content or a split pane): top-left origin
// like layout's Frame; reports when AppKit resizes it.
class HostView extends WebKit.NSView on thread.main {
  private resized: Option<Weak<Listener>>;

  constructor(frame: WebKit.NSRect) {
    super.initWithFrame(frame);
    this.resized = Option.none;
  }

  function listen(inout this, resized: Listener): void {
    this.resized = Option.some(weak resized);
  }

  override function isFlipped(): boolean as "isFlipped" {
    return true;
  }

  override function resizeSubviews(oldSize: WebKit.NSSize): void as "resizeSubviewsWithOldSize:" {
    match (in this.resized) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(listener) => listener.call();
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


// A window that reports when it closes; the last one ends run().
class AppWindow extends WebKit.NSWindow on thread.main {
  private closed: Option<Weak<Listener>>;

  constructor(rect: WebKit.NSRect, style: WebKit.NSWindowStyleMask) {
    super.initWithContentRect(
      rect,
      styleMask: style,
      backing: WebKit.NSBackingStoreBuffered,
      defer: false
    );
    this.closed = Option.none;
  }

  function listen(inout this, closed: Listener): void {
    this.closed = Option.some(weak closed);
  }

  override function close(): void as "close" {
    super.close();
    match (in this.closed) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(listener) => listener.call();
          failure(error) => {}
        }
      }
      none => {}
    }
  }
}

// A text field that reports each edit.
class EditableField extends WebKit.NSTextField on thread.main {
  private edited: Option<Weak<EditListener>>;

  constructor(frame: WebKit.NSRect) {
    super.initWithFrame(frame);
    this.edited = Option.none;
  }

  function listen(inout this, edited: EditListener): void {
    this.edited = Option.some(weak edited);
  }

  override function textDidChange(in notification: WebKit.NSNotification): void as "textDidChange:" {
    super.textDidChange(notification);
    match (in this.edited) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(listener) => {
            const text: String = this.stringValue;
            listener.call(in text);
          }
          failure(error) => {}
        }
      }
      none => {}
    }
  }
}
