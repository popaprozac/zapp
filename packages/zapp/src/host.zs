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
  // Makes the families in the font file at `path`, a path the app ships,
  // available by name for this run.
  function addFont(in path: String): void;
  // Brings the app to the front and handles events until stop().
  function run(): void;
  // Ends run() after the current event.
  function stop(): void;
  // Runs `run` once on the main thread, after the current event.
  function later(run: () => void on thread.main): void;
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

// A color by its role, which each platform draws its own way and which
// follows light and dark mode, or an exact sRGB color.
export enum Color {
  label,              // text
  secondaryLabel,     // less important text
  tertiaryLabel,      // placeholder-like text
  accent,             // the user's accent color
  onAccent,           // text on an accent fill
  background,         // a window's background
  surface,            // content on the background: a card, a list
  selection,          // a selected item's background
  separator,          // dividers and borders
  fill,               // a subtle fill, like a pressed background
  danger,
  success,
  warning,
  link,
  clear,
  rgb Rgb,            // the same in light and dark mode
  adaptive Adaptive,  // one color in light mode, another in dark
}

// An sRGB color, each part from 0 to 1.
export struct Rgb {
  red: f64;
  green: f64;
  blue: f64;
  alpha: f64 = 1;
}

export struct Adaptive {
  light: Rgb;
  dark: Rgb;
}

// How a container is painted. The border draws inside its frame and the
// shadow outside; neither changes layout.
export struct Box {
  background: Color = Color.clear;
  border: Border = Border();
  radius: f32 = 0;                 // corner radius, in points
  shadow: Shadow = Shadow.none;
  clip: boolean = false;           // cuts the children to its shape inside the border; the shadow stays
  opacity: f32 = 1;                // 0 to 1, for the container and its children as one
}

export struct Border {
  width: f32 = 0;
  color: Color = Color.separator;
}

// Each platform draws its own; larger sits higher.
export enum Shadow {
  none,
  small,
  medium,
  large,
}

// A text style, which each platform sizes its own way, the system font at a
// size, or an installed font family at a size.
export enum Font {
  text TextStyle,
  system SystemFont,
  monospaced SystemFont,   // the system's monospaced design
  custom CustomFont,
}

// Largest first; body is a platform's default text.
export enum TextStyle {
  largeTitle,
  title,
  subtitle,
  headline,   // body-sized, emphasized
  body,
  callout,
  caption,
}

export struct SystemFont {
  size: f32;   // points
}

// A family installed on the machine, in its regular face. Not installed:
// the system font at the same size.
export struct CustomFont {
  family: String;   // "Georgia"; any case
  size: f32;        // points
}

// Where a text's lines sit across its frame. Leading and trailing follow the
// layout direction: leading is the left in English, the right in Hebrew.
export enum TextAlign {
  leading,
  center,
  trailing,
}

// A button's role, which each platform draws its own way.
export enum ButtonKind {
  standard,
  primary,       // the window's default action: Return presses it, unless a focused field has onSubmit or a page has focus
  destructive,   // deletes or discards the user's data
  plain,         // no bezel: the title alone
}

// A control's size from the platform's own set.
export enum ControlSize {
  small,
  regular,
  large,
}

// What a pressable reports: the pointer is over it, the mouse is down on it
// (and inside it), it has keyboard focus.
export struct Interaction {
  hovered: boolean;
  pressed: boolean;
  focused: boolean;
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
  // Takes `view` and every view inside it out of the window, and drops what
  // each kept: its targets, listeners, menu, page. Returns them all.
  function removeView(inout this, view: ViewId): Array<ViewId>;

  // Each add puts a new view last in `parent` and returns it.
  // A container: top-left origin; layout places its children.
  function addContainer(inout this, parent: ViewId, sidebar: boolean): ViewId;
  function addText(inout this, parent: ViewId): ViewId;   // wraps to its width; not selectable
  function addButton(inout this, parent: ViewId, pressed: () => void on thread.main): ViewId;
  // Return in it calls `submitted`; without one, Return presses the window's
  // primary button.
  function addTextField(inout this, parent: ViewId, in placeholder: String, edited: (in text: String) => void on thread.main, submitted: Option<() => void on thread.main>): ViewId;
  // A checkbox, which setText titles, or a switch: `toggled` when the user
  // turns it on or off.
  function addToggle(inout this, parent: ViewId, isSwitch: boolean, toggled: (checked: boolean) => void on thread.main): ViewId;
  // A horizontal slider from 0 to 1 until setRange: `slid` with each value as
  // the user drags it.
  function addSlider(inout this, parent: ViewId, slid: (value: f64) => void on thread.main): ViewId;
  // A pop-up button, or a segmented control: `chosen` with the index of the
  // option the user picks.
  function addChoice(inout this, parent: ViewId, segmented: boolean, chosen: (index: usize) => void on thread.main): ViewId;
  // A bar or a spinner that shows how much is done, from 0 to 1, or,
  // indeterminate, animates while work goes on.
  function addProgress(inout this, parent: ViewId, spinner: boolean, indeterminate: boolean): ViewId;
  // Side-by-side panes; when it resizes, a leading sidebar (holdsFirst)
  // keeps its width.
  function addSplit(inout this, parent: ViewId, holdsFirst: boolean): ViewId;
  // A pane `width` wide in `split`, laid out on its own: `resized` after its
  // size changes.
  function addPane(inout this, split: ViewId, width: f32, resized: () => void on thread.main): ViewId;
  // A view that scrolls its content vertically; addScrollContent makes the
  // content. Its insets don't follow the title bar.
  function addScroll(inout this, parent: ViewId): ViewId;
  // What `scroll` scrolls: a container with a top-left origin, which setFrame
  // sizes.
  function addScrollContent(inout this, scroll: ViewId): ViewId;
  // The part of a scroll's content on screen; y is how far it's scrolled.
  function visibleRect(scroll: ViewId): Frame;
  // Scrolls so the content's `y` is at the top, within what the content allows.
  function scrollTo(scroll: ViewId, y: f32): void;
  // A view that takes every click inside it and holds one container, which
  // fills it: `pressed` on a press (a click released inside it, Space while
  // it has keyboard focus, or a screen reader's), `changed` when what it
  // reports changes. Disabled, it takes no press, hover, or focus.
  function addPressable(inout this, parent: ViewId, pressed: () => void on thread.main, changed: (state: Interaction) => void on thread.main): ViewId;
  // A page and its bridge session; `settle` after each message it handles.
  function addWebView(inout this, parent: ViewId, in page: PageSpec, session: Option<BridgeSession>, settle: () => void on thread.main): ViewId;
  // A menu built from `items` each time it opens. A view without one passes
  // the right-click to its parent.
  function setContextMenu(inout this, view: ViewId, items: () => Array<MenuItem> on thread.main, settle: () => void on thread.main, quit: () => void on thread.main): void;

  // A text's value or a button's title; whether it changed.
  function setText(view: ViewId, in text: String): boolean;
  function setEnabled(view: ViewId, enabled: boolean): void;      // a control's or a pressable's
  function setAccessibilityLabel(view: ViewId, in label: String): void;   // a pressable's
  function setFieldText(view: ViewId, in text: String): void;   // a text field's, when it differs
  function setOn(view: ViewId, checked: boolean): void;              // a toggle's, when it differs
  function setRange(view: ViewId, min: f64, max: f64): void;    // a slider's
  function setValue(view: ViewId, value: f64): void;            // a slider's or a progress's, when it differs
  // A choice's options, when they differ; whether they did.
  function setOptions(view: ViewId, in options: Array<String>): boolean;
  function setSelection(view: ViewId, index: usize): void;      // a choice's; past its options, none
  function setBox(view: ViewId, in box: Box): void;              // a container's paint
  function setFont(view: ViewId, in font: Font): void;           // a text's
  function setTextColor(view: ViewId, in color: Color): void;    // a text's
  function setTextAlign(view: ViewId, align: TextAlign): void;   // a text's
  function setSelectable(view: ViewId, selectable: boolean): void;   // a text's
  // A text's most lines, the last cut short with an ellipsis; 0: no limit.
  function setLines(view: ViewId, lines: u32): void;
  function setButtonKind(view: ViewId, kind: ButtonKind): void;  // a button's
  function setControlSize(view: ViewId, size: ControlSize): void;   // a control's
  // A button's bezel color, or a plain button's title color.
  function setTint(view: ViewId, in color: Color): void;
  function size(view: ViewId): Size;
  function setFrame(view: ViewId, frame: Frame): void;   // relative to its parent
  // How layout sizes the view: a text wraps to the proposed width (none: one
  // line); any other view takes its fitting size.
  function measure(view: ViewId): Measure;
  // Sends each page what its bridge session queued. After a flush.
  function sendPages(): void;
}
