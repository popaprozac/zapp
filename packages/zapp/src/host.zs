// What a platform backend implements for the app's native side: the parts
// it builds and keeps: the menu bar, windows, and their views. App holds one
// Host; target.zs makes it. platform.zs has the calls that need no state.

import { thread } from "std/thread";
import { Frame, Measure, Size } from "layout";
import { BridgeSession } from "./bridge.zs";
import { Menu, MenuItem } from "./menu.zs";

export trait Host on thread.main {
  // Makes `menu` the menu bar, replacing any before it. An item calls
  // `settle` after its onSelect; the quit role calls `quit`.
  function setMenuBar(inout this, in menu: Menu, settle: () => void on thread.main, quit: () => void on thread.main): void;
  // A new window with an empty content view, not yet shown.
  function openWindow(inout this, in spec: WindowSpec): NativeWindow;
  // Brings the app to the front and handles events until stop().
  function run(): void;
  // Ends run() after the current event.
  function stop(): void;
}

// A view in a NativeWindow: the backend's number for it while the window is
// open. The content view is the first.
export struct ViewId {
  index: usize;
}

// What a window is made with. Sizes are the content's, in points.
export struct WindowSpec {
  width: f32;
  height: f32;
  minWidth: f32;            // the smallest the user can drag it to
  minHeight: f32;
  resizable: boolean;
  hiddenTitleBar: boolean;  // no title text; the content runs under the title bar
}

// What a page is made with: a WebView's options.
export struct PageSpec {
  entry: String;                   // "web/index.html", never a URL
  inspectable: boolean;
  zoom: f64;
  pinchToZoom: boolean;
  underPageColor: Option<Color>;
  userAgent: Option<String>;
  userAgentSuffix: Option<String>;
}

// An sRGB color, each part from 0 to 1.
export struct Color {
  red: f64;
  green: f64;
  blue: f64;
  alpha: f64 = 1;
}

export struct WindowState {
  fullscreen: boolean;
  minimized: boolean;
  zoomed: boolean;
  focused: boolean;         // the key window
}

// One window's native side: the window and the views in it, kept until
// release(). Core code reaches views only by ViewId.
export trait NativeWindow on thread.main {
  // `resized` after the content view's size changes, `closed` when the
  // window closes, `changed` when its WindowState may have changed.
  function listen(inout this, resized: () => void on thread.main, closed: () => void on thread.main, changed: () => void on thread.main): void;
  // The platform's number for the window, which Platform's window calls take.
  function number(): isize;
  function scale(): f32;    // backing pixels per point
  function setTitle(in title: String): void;
  function show(): void;    // centered and in front
  function state(): WindowState;
  function setFullscreen(value: boolean): void;
  function setMinimized(value: boolean): void;
  function setZoomed(value: boolean): void;
  function content(): ViewId;
  // Drops every view and page: the window is closing.
  function release(inout this): void;

  // Each add puts a new view last in `parent` and returns it.
  // A container: top-left origin; layout places its children.
  function addContainer(inout this, parent: ViewId, sidebar: boolean): ViewId;
  function addText(inout this, parent: ViewId): ViewId;   // wraps to its width
  function addButton(inout this, parent: ViewId, pressed: () => void on thread.main): ViewId;
  function addTextField(inout this, parent: ViewId, in placeholder: String, edited: (in text: String) => void on thread.main, submitted: Option<() => void on thread.main>): ViewId;
  // Side-by-side panes; when it resizes, a leading sidebar (holdsFirst)
  // keeps its width.
  function addSplit(inout this, parent: ViewId, holdsFirst: boolean): ViewId;
  // A pane `width` wide in `split`, laid out on its own: `resized` after its
  // size changes.
  function addPane(inout this, split: ViewId, width: f32, resized: () => void on thread.main): ViewId;
  // A page and its bridge session; `settle` after each message it handles.
  function addWebView(inout this, parent: ViewId, in page: PageSpec, session: Option<BridgeSession>, settle: () => void on thread.main): ViewId;
  // A menu built from `items` each time it opens. A view without one passes
  // the right-click to its parent.
  function setContextMenu(inout this, view: ViewId, items: () => Array<MenuItem> on thread.main, settle: () => void on thread.main, quit: () => void on thread.main): void;

  // A text's value or a button's title; whether it changed.
  function setText(view: ViewId, in text: String): boolean;
  function setEnabled(view: ViewId, enabled: boolean): void;
  function setFieldText(view: ViewId, in text: String): void;   // a text field's, when it differs
  function size(view: ViewId): Size;
  function setFrame(view: ViewId, frame: Frame): void;   // relative to its parent
  // How layout sizes the view: a text wraps to the proposed width (none: one
  // line); any other view takes its fitting size.
  function measure(view: ViewId): Measure;
  // Sends each page what its bridge session queued. After a flush.
  function sendPages(): void;
}
