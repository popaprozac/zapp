// What a platform backend implements for the app's native side: the parts
// it builds and keeps: the menu bar, windows, and their views. App holds one
// Host; target.zs makes it. platform.zs has the calls that need no state.

import { thread } from "std/thread";
import { Frame, Insets, Measure, Position, Size } from "layout";
import { BridgeSession } from "./bridge.zs";
import { CookieAnswer, CookieStep } from "./cookies.zs";
import { ImageSource } from "./icon.zs";
import { Key, Menu, MenuItem, Shortcut } from "./menu.zs";
import { NavigationPolicy, NavigationRequest } from "./navigation.zs";
import { NotificationClick } from "./platform.zs";
import { PageRequest, PageResponse } from "./requests.zs";
import { Covered } from "./titlebar.zs";

export { ImageSource } from "./icon.zs";

@thread(main)
export trait Host {
  // Makes `menu` the menu bar, replacing any before it. An item calls
  // `settle` after its onSelect; the quit role calls `quit`.
  function setMenuBar(inout this, in menu: Menu, settle: @thread(main) () => void, quit: @thread(main) () => void): void;
  // A new window with an empty content view, not yet shown.
  function openWindow(inout this, in spec: WindowSpec): NativeWindow;
  // Makes the families in the font file at `path`, a path the app ships,
  // available by name for this run.
  function addFont(in path: String): void;
  // Brings the app to the front and handles events until stop().
  function run(): void;
  // Ends run() after the current event.
  function stop(): void;
  // Ends run() too, and opens the app again, with nothing of what it was
  // started with. On Linux run() then never returns. On macOS a program that
  // isn't in an .app can't be opened again, and goes on.
  function restart(inout this): void;
  // Runs `run` once on the main thread, after the current event.
  function later(run: @thread(main) () => void): void;
  // Before run(): calls `opened` with each URL the app is asked to open (a
  // link with one of its schemes, at launch or while it runs), `openedFile`
  // with the full path of each file it's asked to open, `reopened` when the
  // user asks for the running app again (its Dock icon, or
  // launching it a second time), with whether any of its windows show, and
  // `clicked` with what the user did with a notification of the app's, also
  // when that click started the app, and `quitting` when the system
  // asks the app to quit (the Dock's Quit, logging out). The app calls
  // `answer` once, at once or later, with whether to quit; the system waits
  // for it. The app's own Quit goes through App.quit, not `quitting`.
  // `ending` is the last it hears when the system then ends it, which another
  // app's no can still stop, or ends it without asking.
  // `given` has what the app was started with, in which folder, when that isn't
  // only links and files: at launch once it handles events, and when it's
  // started again while it runs. It answers whether the app took them. If not,
  // the links and files among them open, or with none the app is asked for again.
  function listenApp(inout this, opened: @thread(main) (in url: String) => void, openedFile: @thread(main) (in path: String) => void, reopened: @thread(main) (visibleWindows: boolean) => void, clicked: @thread(main) (in click: NotificationClick) => void, quitting: @thread(main) (answer: @thread(main) (agreed: boolean) => void) => void, ending: @thread(main) () => void, given: @thread(main) (in arguments: Array<String>, in folder: String) => boolean): void;
  // The app's icon in the menu bar, shown until its remove(). `clicked` runs
  // on a click on it, with whether it was a secondary click (the right
  // button, or Control and a click), except while its menu opens on any
  // click.
  function addTray(inout this, clicked: @thread(main) (secondary: boolean) => void): NativeTray;
  // The app's icon in the Dock, the taskbar or the desktop's dock. Only macOS
  // hides it, and with it the app's menu bar and its place in the app
  // switcher.
  function setDockShown(shown: boolean): void;
  function setDockBadge(in label: String): void;   // "" for none
  function setDockProgress(percent: i32): void;    // 0 to 100, or -1 for no bar
  // Items above the system's own when the user right-clicks the icon; none for
  // only the system's. Items settle after they run.
  function setDockMenu(inout this, in menu: Option<Menu>, settle: @thread(main) () => void, quit: @thread(main) () => void): void;
  // Reads that menu's titles and states again. App calls it in an effect, so
  // once more after each change of a signal they read, for a system that keeps
  // the menu itself. macOS asks as the menu opens, so there it does nothing.
  function refreshDockMenu(): void;
  // Adds a file to the system's own list for the app, or takes them out again.
  function addRecentFile(in path: String): void;
  function forgetRecentFiles(in paths: Array<String>): void;
  // Registers each of `shortcuts` system-wide, in place of any before, and
  // calls `pressed` with a shortcut's index when the user presses it, in
  // whatever app is in front. `titles` says what each does, "" for none, for
  // a system that asks the user. Answers the index of each one the system
  // refused; the others work.
  function setGlobalShortcuts(inout this, in shortcuts: Array<Shortcut>, in titles: Array<String>, pressed: @thread(main) (index: usize) => void): Array<usize>;
  // Before run(), after listenApp: calls `changed` when the app comes to the
  // front or leaves it, the system's appearance changes, or a display is
  // added, removed, rearranged or rescaled.
  function listenSystem(inout this, changed: @thread(main) () => void): void;
  // Calls `sleeping` before the computer sleeps, which waits a moment for it,
  // and `woke` after it wakes. Called once, by an app that hears either.
  function listenSleep(inout this, sleeping: @thread(main) () => void, woke: @thread(main) () => void): void;
  // Whether the system opens the app when the user logs in; none for an app in
  // development, which it never does. setOpensAtLogin asks it to, or not to, and
  // where the user said no in the system's settings, opens those instead.
  function opensAtLogin(): Option<boolean>;
  function setOpensAtLogin(on: boolean): void;
  // Before run(), after listenApp: what started the app.
  function startedBy(): StartedBy;
  function isActive(): boolean;          // the app is in front
  function appearance(): Appearance;
  function screens(): Array<Screen>;     // the primary one first
  function placesWindows(): boolean;     // false where the desktop does, and a window's position says nothing
  function highContrast(): boolean;      // the user asked for more contrast; `changed` hears it too
  // Where the app keeps what the user chose, and what it noted itself: the
  // same folder but on Linux. It may not be there yet; "" to keep nothing.
  function settingsFolder(): String;
  function stateFolder(): String;
  function locale(): Locale;             // `changed` hears it too, where the system says so
  // The accent of the platform's own controls, in place of the user's; none
  // for the user's. False: the platform has none for a whole app (macOS), so
  // Zapp tints each primary button, slider and segmented control.
  function setAccent(inout this, in accent: Option<Accent>): boolean;
  function cornerRadius(): f32;          // a card's, on this system
  function announce(in message: String): void;   // has a screen reader say it, once it's done speaking
}

// What started the app, for App's startedBy().
export enum StartedBy {
  user,           // its icon, a terminal, and what's none of these, as a restart or an update
  login,          // the user logged in, and openAtLogin() is on
  link,           // one with a scheme of the app's, which onOpenURL gets
  file,           // one or more, which onOpenFile gets
  notification,   // a click on one of the app's, which onNotificationClick gets
}

// The user's languages, best first, as web pages name them ("fr-CA"), and none
// when the system has none; and their region ("CA"), or "".
export struct Locale {
  languages: Array<String>;
  region: String;
}

// The system's light or dark look, which Adaptive colors follow.
export enum Appearance {
  light,
  dark,
}

// A display. Frames are in points from the primary display's top-left
// corner, x to the right and y down, as windows' positions are.
export struct Screen {
  id: u32;              // the same while the display stays connected
  name: String;
  frame: Frame;         // the whole display
  visibleFrame: Frame;  // without the menu bar and the Dock
  scale: f32;           // backing pixels per point
  primary: boolean;     // the one with the menu bar, whose top-left is (0, 0)
}

// The app's icon in the menu bar, from Host.addTray.
@thread(main)
export trait NativeTray {
  function setIcon(in icon: ImageSource): void;   // drawn as a template, in the menu bar's color
  function setTitle(in title: String): void;      // "" for none
  function setTooltip(in tooltip: String): void;  // "" for none
  function setVisible(visible: boolean): void;
  // Its menu. With `onAnyClick`, any click on the icon opens it and
  // `clicked` doesn't run; else openMenu() opens it. Items settle after they
  // run; the quit role calls `quit`.
  function setMenu(inout this, in menu: Menu, onAnyClick: boolean, settle: @thread(main) () => void, quit: @thread(main) () => void): void;
  function openMenu(): void;   // under the icon, as a click opens it
  // A window that is never shown, asked for once: its views go in a
  // popover that points at `anchor`, the icon.
  function panel(inout this): TrayPanelHost;
  // Takes the icon out of the menu bar and lets go of the panel's window.
  function remove(inout this): void;
}

export struct TrayPanelHost {
  window: NativeWindow;
  anchor: ViewId;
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
  maxWidth: f32 = 0;        // the largest; 0 for no limit
  maxHeight: f32 = 0;
  resizable: boolean;
  hiddenTitleBar: boolean;  // no title text; the content runs under the title bar
  noTitleBar: boolean = false;   // with hiddenTitleBar: no buttons either; the content's background moves the window
  hasBackground: boolean = false;   // setBackground is called for it: Windows has to know as it makes the window
  sidebar: boolean = false;     // a sidebar pane before the content, which windowPane gives
  inspector: boolean = false;   // an inspector pane after the content
  sidebarWidth: f32 = 220;      // where each pane starts
  inspectorWidth: f32 = 270;
  sidebarHeader: boolean = false;     // it has a header: with hiddenTitleBar the pane starts at the window's top edge
  inspectorHeader: boolean = false;
  position: Option<Position> = Option.none;   // where its top-left corner opens; none: centered
}

// What's behind a window's content, where neither it nor a page paints.
export enum WindowBackground {
  standard,            // the system's own for a window
  clear,               // nothing: what's behind the window shows
  blurred,             // that, blurred; standard where the system has no blur for windows, as on Linux
  material Materials,  // one of the system's own, by its name for it
}

// The one for each system that has them. Where it isn't given, and on Linux,
// the window's background is standard.
export struct Materials {
  mac?: MacMaterial;
  windows?: WindowsMaterial;
}

// AppKit's, by what macOS uses each for.
export enum MacMaterial {
  titlebar,
  selection,
  menu,
  popover,
  sidebar,
  headerView,
  sheet,
  windowBackground,
  hudWindow,
  fullScreenUI,
  toolTip,
  contentBackground,
  underWindowBackground,
  underPageBackground,
}

// Windows 11's, from version 22H2; before it, standard.
export enum WindowsMaterial {
  mica,      // the desktop picture's colors: a window's own there
  tabbed,    // Mica Alt: more of them, for a window with tabs
  acrylic,   // what's behind the window, blurred: for one that's open a short while
}

// A title-bar button, with the menu command and key that do the same.
export enum WindowButton {
  close,
  minimize,
  zoom,   // and full screen
}

// A window's pane beside its content.
export enum WindowPane {
  sidebar,
  inspector,
}

// How far the user can drag a window pane, and whether they can hide it.
export struct PaneLimits {
  minWidth: f32;        // 0: the platform's own minimum
  maxWidth: f32;        // 0: none
  resizable: boolean;   // false: it stays at the width it has
  collapsible: boolean; // false: the user can't hide it; setPaneShown still can
}

// The side of its anchor a popover opens on.
export enum PopoverEdge {
  bottom,
  top,
  leading,
  trailing,
}

// One toolbar item as setToolbar takes it.
export struct ToolbarSlot {
  group: ToolbarGroup;            // the pane it sits over
  kind: ToolbarKind;
  menu: boolean = false;          // a button that answers `pressed` with openMenu, under it
}

// Where openMenu opens a menu.
export enum MenuPlace {
  view ViewId,      // under it
  tool usize,       // under the toolbar's button at this index
  pointer,
  point Position,   // of the window's content
}

export enum ToolbarGroup {
  sidebar,
  content,
  inspector,
}

export enum ToolbarKind {
  button,
  search,
  space,            // a fixed gap
  flexibleSpace,    // takes the room left over
  toggleSidebar,    // shows or hides the window's sidebar
  toggleInspector,
}

// What a page is made with: a WebView's options.
export struct PageSpec {
  entry: String;                   // "web/index.html", never a URL; "" for a web site, which showSite says
  startScript: Option<String>;     // runs before each page's own
  asks: Option<@thread(main) (in going: NavigationRequest) => NavigationPolicy>;
  answers: Option<@thread(main) async (in request: PageRequest) => Option<PageResponse>>;
  inspectable: boolean;
  pinchToZoom: boolean;
  underPageColor: Option<Color>;
  background: Option<Color>;       // where the page paints none
  userAgent: Option<String>;
  userAgentSuffix: Option<String>;
  storage: WebStorage;
}

// Where a WebView keeps its cookies, localStorage, IndexedDB and cache.
export enum WebStorage {
  shared,          // the app's own store, kept across launches; every shared WebView sees the same data
  ephemeral,       // in memory and the WebView's alone, gone when it goes, like a private window
  named String,    // kept across launches; every WebView with this name shares it, apart from the rest
}

// A WebView's reload, back, forward and print, as in a browser.
export enum PageAction {
  reload,
  back,
  forward,
  print,   // the system's print dialog
}

// Where a find in a page goes from the match it's at.
export enum PageFind {
  text,       // nowhere, if the text is still there; else to the next one
  next,
  previous,
}

// Which of its matches a find is at, from 1: "3 of 121". 0 of 0 for none.
export struct PageMatches {
  at: i32 = 0;
  count: i32 = 0;
}

// What a page's script gave back: the JSON text of its value, or the message
// it threw.
export enum ScriptAnswer {
  returned String,
  failed String,
}

// The function body a platform runs for a page's script: the app's script in
// an async function, its value as JSON after "=", or what it threw after "!",
// so the platform gets back one string either way.
export function scriptBody(in script: String): String {
  return `try {\n  const value = await (async () => {\n${script}\n  })();\n  return "=" + (JSON.stringify(value) ?? "null");\n} catch (error) {\n  return "!" + String(error);\n}`;
}

// A WebView's startScript as each document runs it: in a block of its own, and
// not in an iframe.
export function startBody(in script: String): String {
  return `if (self === top) {\n${script}\n}`;
}

// Answers once the page has drawn, or at once in a document that isn't on
// screen, which gets no frames.
export const drawnScript: String = "if (document.visibilityState == 'visible') await new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done)));";

// How much of a page shows that must draw unseen: at 0, GTK gives it no frames.
export const unseen: f64 = 0.005;

// What scriptBody's string says.
export function scriptAnswer(in text: String): ScriptAnswer {
  if (text.startsWith("=")) return ScriptAnswer.returned(text.copyBytes(1, text.byteLength));
  if (text.startsWith("!")) return ScriptAnswer.failed(text.copyBytes(1, text.byteLength));
  return ScriptAnswer.failed("The page gave no answer.");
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

// An app's accent and what's drawn on it.
export struct Accent {
  color: Adaptive;
  on: Adaptive;
}

export function isClear(in color: Color): boolean {
  match (in color) {
    clear => return true;
    _ => return false;
  }
}

// Whether black reads better on `color` than white.
export function isLight(color: Rgb): boolean {
  return color.red * 0.299 + color.green * 0.587 + color.blue * 0.114 > 0.6;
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
  x: f32 = 0;                      // shown this far right of its place, over the views beside it; layout keeps its place
  y: f32 = 0;                      // and this far below it
  scale: f32 = 1;                  // drawn this much bigger, around its middle; layout keeps its size
  rotate: f32 = 0;                 // drawn turned this many degrees clockwise, around its middle; layout keeps its size
  transition?: Animation;          // how a new background, opacity, place, scale or turn comes in without animate(); at once when unset
}

// How a view that Show or Each adds, or a Loading held, looks before it has
// come in, under animate(), and again once it has gone. It moves to its place
// from there, in place of growing in.
export struct Enter {
  opacity: f32 = 1;
  x: f32 = 0;       // points from its place, to the right
  y: f32 = 0;       // and down
  edge?: Edge;      // past this edge of its own place: its whole width or height away
}

export enum Edge {
  top,
  bottom,
  leading,
  trailing,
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

// How a change on screen animates: over `duration` seconds, along `curve`.
export struct Animation {
  duration: f64 = 0.25;
  curve: Curve = Curve.easeInOut;
}

// How an animation's speed changes from start to end.
export enum Curve {
  linear,
  easeIn,       // starts slow
  easeOut,      // ends slow
  easeInOut,    // starts and ends slow
  // Like a weight on a spring: it gets there around `duration`, and passes it
  // by more the closer this is to 1 before it settles. At 0 it doesn't pass
  // it. Turned back on its way, it keeps its speed. What can't bounce, an
  // opacity or a color, ends slow instead.
  spring f64,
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
  weight: FontWeight = FontWeight.regular;
}

export enum FontWeight {
  regular,
  medium,
  semibold,
  bold,
}

// A family installed on the machine, in its regular face. Not installed:
// the system font at the same size.
export struct CustomFont {
  family: String;   // "Georgia"; any case
  size: f32;        // points
}

// What a Canvas' `draw` left: its steps in order, and the outlines they fill,
// stroke and cut to. All in points from the canvas' corner, with what
// translate, rotate and scale did in it already.
export struct CanvasPicture {
  size: Size;          // what it was drawn for
  steps: Array<CanvasStep>;
  parts: Array<PathPart>;
}

export enum CanvasStep {
  rect FilledRect,
  fill FilledPath,
  stroke StrokedPath,
  clip Outline,        // what follows shows only inside it, until its unclip
  unclip,              // one for each clip, the last one's first
  text DrawnText,
  image DrawnImage,
}

// `opacity` is over the color's own.
export struct Paint {
  color: Color;
  opacity: f32;
}

// Some of a picture's parts. They start with a move.
export struct Outline {
  start: usize;
  end: usize;     // past the last
}

export enum PathPart {
  move Position,
  line Position,
  curve PathCurve,
  arc PathArc,     // from where the last part ended
  close,           // a move follows, if anything does
}

export struct PathCurve {
  first: Position;     // the two it bends toward
  second: Position;
  end: Position;
}

// `sweep` radians from `from`, clockwise, or the other way below 0; all around at 2 pi.
export struct PathArc {
  center: Position;
  radius: f32;
  from: f32;
  sweep: f32;
}

export struct FilledRect {
  frame: Frame;
  paint: Paint;
}

export struct FilledPath {
  outline: Outline;
  paint: Paint;
}

// The pen is `line` seen through `stretch`, when that isn't the same both
// ways; the outline has it already.
export struct StrokedPath {
  outline: Outline;
  paint: Paint;
  line: CanvasLine;
  stretch?: Matrix;
}

export struct CanvasLine {
  width: f32;
  cap: LineCap;
  join: LineJoin;   // a miter longer than 10 times the width is a bevel
}

// How a line ends: there, or half its width on, round or square.
export enum LineCap { butt, round, square }

// And how two meet.
export enum LineJoin { miter, round, bevel }

// Through `matrix`, from `x` on the baseline `y`.
export struct DrawnText {
  text: String;
  font: Font;
  paint: Paint;
  x: f32;
  y: f32;
  matrix: Matrix;
}

// An icon is in the paint's color; a file only takes its opacity. Without a
// size, its own, or the font's for an icon.
export struct DrawnImage {
  source: ImageSource;
  font: Font;
  paint: Paint;
  x: f32;
  y: f32;
  size?: Size;
  matrix: Matrix;
}

// A point's place is (a * x + c * y + x0, b * x + d * y + y0).
export struct Matrix {
  a: f32 = 1;
  b: f32 = 0;
  c: f32 = 0;
  d: f32 = 1;
  x: f32 = 0;
  y: f32 = 0;
}

// How big a text in one line is, by the web's names: how wide, and how far
// its font goes over the baseline and under it.
export struct TextMetrics {
  width: f32;
  fontBoundingBoxAscent: f32;
  fontBoundingBoxDescent: f32;
}

// Where the pointer is, in points from a canvas' corner.
export struct PointerEvent {
  x: f32;
  y: f32;
  button: u32;         // as on the web: 0 the left one, 1 the middle one, 2 the right one
  pressed: boolean;    // it's held down
  shift: boolean;
  command: boolean;    // the platform's primary modifier, as a KeyPress': Ctrl on Windows and Linux
  option: boolean;     // Alt on Windows and Linux
  control: boolean;
}

export enum PointerMove { down, move, up, leave }

// Where a text's lines sit across its frame. Leading and trailing follow the
// layout direction: leading is the left in English, the right in Hebrew.
export enum TextAlign {
  leading,
  center,
  trailing,
}

// How an image fills its frame.
export enum ImageScaling {
  fit,       // all of it, its shape kept, as large as the frame allows
  fill,      // covers the frame, its shape kept; what overflows is cut
  stretch,   // fills the frame exactly, its shape changed
  none,      // its own size, centered; what overflows is cut
}

// A day in the user's calendar, with no time of day and no time zone: month
// 1 to 12, day 1 to 31.
export struct CalendarDate {
  year: i32;
  month: i32;
  day: i32;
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

// Where the pointer is while it's held down on a pressable.
export struct PointerStep {
  x: f32;           // how far it has gone since it went down, in points
  y: f32;
  time: f64;        // when, in seconds
  ended: boolean;   // it was let go there, or the platform took it away
}

// A key pressed, for a view's onKey. `key` is the one pressed, by its place
// for a letter of an alphabet Key doesn't have; `text` is what it types.
export struct KeyPress {
  key: Key;
  text: String;        // "" for a key that types nothing, or with Command or Control
  command: boolean;    // the platform's primary modifier, as a Shortcut's: Ctrl on Windows and Linux
  shift: boolean;
  option: boolean;     // Alt on Windows and Linux
  control: boolean;
  repeated: boolean;   // it's being held down
}

// What a pressable is to a screen reader. A disclosure is a button that opens
// and closes something; so is an arrow, a tree's, which leaves the keyboard to
// its list.
export enum PressableRole { button, checkbox, toggle, disclosure, arrow }

export struct WindowState {
  fullscreen: boolean;
  minimized: boolean;
  zoomed: boolean;
  focused: boolean;         // the key window
  sidebarShown: boolean = true;     // the sidebar pane, if there is one, isn't hidden
  inspectorShown: boolean = true;
}

// Where a tree's row is: under how many others, and whether it opens and is open.
export struct TreePlace {
  level: usize;
  opens: boolean;
  open: boolean;
}

// A change to a list's rows. Each one's indexes are the rows' after the
// changes before it.
export enum RowChange {
  inserted RowSpan,   // new rows at `at`
  removed RowSpan,    // the rows from `at`
  moved RowMove,      // row `row`, to `to`; the rows between shift over
}

// How many of a list's rows the user can select.
export enum RowSelection {
  none,
  one,
  several,
}

// A table's column.
export struct RowColumn {
  width: f32;          // 0: an equal share of what the others leave
  sortable: boolean;
}

export struct RowSpan {
  at: usize;
  count: usize;
}

export struct RowMove {
  row: usize;
  to: usize;
}

// One window's native side: the window and the views in it, kept until
// release(). Core code reaches views only by ViewId.
@thread(main)
export trait NativeWindow {
  // `resized` after the content view's size changes, `closed` when the
  // window closes, `changed` when its WindowState may have changed and,
  // after the current event, when keyboard focus moved in it or a sheet on
  // it, and `closing` before the close button, Close in the menu or
  // Platform.closeWindow closes it: false keeps it open. destroy() doesn't
  // ask.
  function listen(inout this, resized: @thread(main) () => void, closed: @thread(main) () => void, changed: @thread(main) () => void, closing: @thread(main) () => boolean): void;
  // Closes it after the current event without asking `closing`, and ends
  // its sheets: a dialog waiting on one gets no answer.
  function destroy(): void;
  // The platform's number for the window, which Platform's window calls take.
  function number(): isize;
  function scale(): f32;    // backing pixels per point
  function setTitle(in title: String): void;
  function show(): void;    // in front; centered unless the spec gave a position
  function state(): WindowState;
  function setFullscreen(value: boolean): void;
  function setMinimized(value: boolean): void;
  function setZoomed(value: boolean): void;
  // The content area's size, the size `width` and `height` open it at.
  // Setting it keeps the window's top-left corner where it is; the window
  // reports it as a change, and `resized` runs.
  function contentSize(): Size;
  function setContentSize(size: Size): void;
  // Where the window's top-left corner is, title bar included, in the
  // coordinates Screen's frames use. Setting it moves the window there; the
  // window reports a move as a change.
  function position(): Position;
  function setPosition(position: Position): void;
  function screen(): u32;   // the id of the Screen the window is on; 0 if none
  // Whether the view, or a view inside it, has keyboard focus in the window
  // it's in (the window, or a sheet on it), key or not.
  function isFocused(view: ViewId): boolean;
  // True: the view takes keyboard focus, if it can (a button only with
  // Keyboard navigation on). False: the window takes it back.
  function setFocus(view: ViewId, focused: boolean): void;
  function content(): ViewId;
  // Before any text: the family of text without one of its own.
  function setFontFamily(inout this, in family: String): void;
  // The sidebar or inspector the spec asked for: a view laid out on its own,
  // `resized` after its size changes. The user can hide it; state() says
  // whether it shows.
  function windowPane(inout this, pane: WindowPane, resized: @thread(main) () => void): ViewId;
  // What the title bar and the window's buttons are over of a window pane's
  // view: nothing below a title bar, or while the window shows no buttons.
  function coveredPane(view: ViewId): Covered;
  function setPaneShown(pane: WindowPane, shown: boolean): void;
  function setPaneLimits(pane: WindowPane, limits: PaneLimits): void;
  // The pane's divider in this color while the user can drag it there: with
  // the pointer on it, and until they let go of it.
  function setPaneHighlight(pane: WindowPane, in color: Color): void;
  // Whether the user can close, minimize or zoom the window: the button, its
  // menu command and key. The app's own calls still can, except that a window
  // the user can't zoom doesn't go full screen.
  function setButtonEnabled(button: WindowButton, enabled: boolean): void;
  function setAlwaysOnTop(on: boolean): void;   // above other apps' windows
  function setBackground(in background: WindowBackground): void;   // for a spec with hasBackground
  // The mouse goes to what's behind the window, wherever it is over it.
  function setClickThrough(on: boolean): void;
  // The window's own shortcuts, set once. While it's the key window, a key
  // that matches one calls `pressed` with its index, ahead of the focused
  // view, a page and the menu bar. `pressed` gives what it runs; with none, the
  // key goes on as if no shortcut matched. A platform whose window can't change
  // while it handles a key runs it right after.
  function setShortcuts(inout this, in shortcuts: Array<Shortcut>, pressed: @thread(main) (index: usize) => Option<@thread(main) () => void>): void;
  // The window's toolbar, replacing any before it; its buttons and search
  // fields are unlabeled until setToolbarLabel. `pressed` with a button's
  // index in `items`; `edited` with a search field's index and its text as the
  // user types; `submitted` with its index on Return.
  function setToolbar(inout this, in items: Array<ToolbarSlot>, pressed: @thread(main) (index: usize) => void, edited: @thread(main) (index: usize, in text: String) => void, submitted: @thread(main) (index: usize) => void): void;
  function setToolbarEnabled(index: usize, enabled: boolean): void;   // a button's
  function setToolbarText(index: usize, in text: String): void;       // a search field's, when it differs
  function setToolbarLabel(index: usize, in label: String): void;     // a button's label, a search field's placeholder
  function setToolbarIcon(index: usize, in icon: ImageSource): void;  // a button's
  // isFocused and setFocus, for a search field.
  function isToolbarFocused(index: usize): boolean;
  function setToolbarFocus(index: usize, focused: boolean): void;
  // The window's own menu bar, in place of Host.setMenuBar's; without items it
  // has none, or on a Mac the app's. Called once, before show().
  function setMenuBar(inout this, in menu: Menu, settle: @thread(main) () => void, quit: @thread(main) () => void): void;
  // Opens a menu once the current event is over, in place of the last one
  // opened so. Without items, or a view that's gone, none opens.
  function openMenu(inout this, place: MenuPlace, items: Array<MenuItem>, settle: @thread(main) () => void, quit: @thread(main) () => void): void;
  // A popover against `anchor`'s bounds, on `edge`, open once the window
  // shows. Returns its content: a view laid out on its own, the size
  // setPresentedSize gives it. `closed` runs after the user closes it (a
  // click outside it, Esc), not after closePresented does.
  function openPopover(inout this, anchor: ViewId, edge: PopoverEdge, closed: @thread(main) () => void): ViewId;
  // A sheet over the window `over` is in, or over the sheet it's in, open
  // once that shows. Returns its content, as openPopover does. `closed` runs
  // when the user presses Esc in it; core code then closes it.
  function openSheet(inout this, over: ViewId, closed: @thread(main) () => void): ViewId;
  function closePresented(inout this, content: ViewId): void;   // a popover's or a sheet's
  function setPresentedSize(content: ViewId, size: Size): void;
  // Drops every view and page: the window is closing.
  function release(inout this): void;
  // Takes `view` and every view inside it out of the window, and drops what
  // each kept: its targets, listeners, menu, page. Returns them all.
  function removeView(inout this, view: ViewId): Array<ViewId>;

  // Each add puts a new view last in `parent` and returns it.
  // A container: top-left origin; layout places its children.
  function addContainer(inout this, parent: ViewId): ViewId;
  // A layer has no view of its own: what's added to it goes into `parent` as
  // if added there, and hides and shows with the layer.
  function addLayer(inout this, parent: ViewId): ViewId;
  function addText(inout this, parent: ViewId): ViewId;   // wraps to its width; not selectable
  function addButton(inout this, parent: ViewId, pressed: @thread(main) () => void): ViewId;
  // Return in it calls `submitted`; without one, Return presses the window's
  // primary button. A `password` one hides its text.
  function addTextField(inout this, parent: ViewId, password: boolean, edited: @thread(main) (in text: String) => void, submitted: Option<@thread(main) () => void>): ViewId;
  // A checkbox, which setText titles, or a switch: `toggled` when the user
  // turns it on or off.
  function addToggle(inout this, parent: ViewId, isSwitch: boolean, toggled: @thread(main) (checked: boolean) => void): ViewId;
  // A horizontal slider from 0 to 1 until setRange: `slid` with each value as
  // the user drags it.
  function addSlider(inout this, parent: ViewId, slid: @thread(main) (value: f64) => void): ViewId;
  // A plain-text editor that wraps to its width and scrolls: `edited` with
  // the whole text after each change the user makes. Return starts a line.
  function addTextArea(inout this, parent: ViewId, edited: @thread(main) (in text: String) => void): ViewId;
  // Up and down arrows that change a value by 1 until setStep, from 0 to 1
  // until setRange: `stepped` with each new value. Holding an arrow repeats.
  function addStepper(inout this, parent: ViewId, stepped: @thread(main) (value: f64) => void): ViewId;
  // A compact field, or a month's calendar, that picks a day: `picked` with
  // each day the user picks.
  function addDatePicker(inout this, parent: ViewId, calendar: boolean, picked: @thread(main) (in date: CalendarDate) => void): ViewId;
  // A pop-up button, or a segmented control: `chosen` with the index of the
  // option the user picks.
  function addChoice(inout this, parent: ViewId, segmented: boolean, chosen: @thread(main) (index: usize) => void): ViewId;
  // A bar or a spinner that shows how much is done, from 0 to 1, or,
  // indeterminate, animates while work goes on.
  function addProgress(inout this, parent: ViewId, spinner: boolean, indeterminate: boolean): ViewId;
  // An image, empty until setImage, that fills its frame by `scaling`. A
  // screen reader skips it until it has a label.
  function addImage(inout this, parent: ViewId, scaling: ImageScaling): ViewId;
  // A view that shows a picture, none until setPicture, cut to its frame. Only
  // one that `focuses` can have the keyboard.
  function addCanvas(inout this, parent: ViewId, focuses: boolean): ViewId;
  // Shows it in place of the last one, and again by itself as the system goes
  // light or dark.
  function setPicture(view: ViewId, picture: CanvasPicture): void;
  // Runs `heard` as the pointer moves over a canvas or leaves it, and when it
  // `presses`, as it goes down there and until it's let go, wherever that is.
  // Otherwise a press is for what the canvas is in.
  function hearPointer(inout this, view: ViewId, presses: boolean, heard: @thread(main) (how: PointerMove, event: PointerEvent) => void): void;
  function measureText(in text: String, in font: Font): TextMetrics;   // as a canvas draws it
  // Side-by-side panes; when it resizes, the first pane keeps its width if
  // holdsFirst. Every pane stays at least minPaneWidth wide while they all fit.
  function addSplit(inout this, parent: ViewId, holdsFirst: boolean, minPaneWidth: f32): ViewId;
  // A pane `width` wide in `split`, laid out on its own: `resized` after its
  // size changes.
  function addPane(inout this, split: ViewId, width: f32, resized: @thread(main) () => void): ViewId;
  // As setPaneHighlight, for each divider of a split that has its panes.
  function setDividerHighlight(split: ViewId, in color: Color): void;
  // A tab view: `selected` with the index of each tab the user selects, not
  // the ones setSelection selects.
  function addTabs(inout this, parent: ViewId, selected: @thread(main) (index: usize) => void): ViewId;
  // A tab, unlabeled until setTabLabel, at the end of `tabs`, and the view it
  // shows, laid out on its own. While its tab is selected, the view fills the
  // tab view's content area and follows its resizes.
  function addTab(inout this, tabs: ViewId): ViewId;
  // A stack of screens, which shows the last one setStackScreens names. While
  // there's one below it, the platform's own ways back work: `popped` with how
  // many screens stay over the first, once the user has gone back. A window
  // shows Back and the titles of the stack added last.
  function addStack(inout this, parent: ViewId, popped: @thread(main) (depth: usize) => void): ViewId;
  // A screen for `stack`, laid out on its own: `resized` after its size
  // changes. It shows, and has a size, once setStackScreens names it last.
  function addStackScreen(inout this, stack: ViewId, resized: @thread(main) () => void): ViewId;
  // The stack's open screens, first to last. Remove one that closed after this.
  function setStackScreens(inout this, stack: ViewId, in screens: Array<ViewId>): void;
  // While the screen shows, its title replaces setTitle's.
  function setStackTitle(screen: ViewId, in title: String): void;
  // A view that scrolls its content vertically, or `across`, sideways;
  // addScrollContent makes the content. Its insets don't follow the title bar.
  // One that scrolls sideways shows no scroll bar, and a mouse wheel turns it
  // unless it's in one that scrolls vertically.
  function addScroll(inout this, parent: ViewId, across: boolean): ViewId;
  // What `scroll` scrolls: a container with a top-left origin, which setFrame
  // sizes.
  function addScrollContent(inout this, scroll: ViewId): ViewId;
  // The part of a scroll's content on screen, beside a scroll bar that takes
  // room; y, or x for one that scrolls sideways, is how far it's scrolled.
  function visibleRect(scroll: ViewId): Frame;
  // Scrolls so `place`, down or across the content, is at the start, within what
  // the content allows.
  function scrollTo(scroll: ViewId, place: f32): void;
  // A list that scrolls, its rows `rowHeight` tall, or with 0 each as tall as
  // setRowHeight says, made as they come on screen and dropped once they're off
  // it: `row` with each new row's index and its container, which the row fills,
  // `resized` after a container's size changes, `removed` with the container of
  // a row the list dropped. With `columns` it's a table: a header with their
  // titles stays over the rows, `row` runs for each column of a row, 0 for
  // `rowHeight` is the platform's own height, and `pressed` says which
  // sortable column's title the user clicked. The user can drag their edges.
  // `selected` with all the selected rows when the user changes them, not
  // when selectRows or updateRows does. `opened` with the row the user double-
  // clicks, or presses Return on. `moved` when the user drags a row to a new
  // place: its index, and the index it has once moved; with none, rows don't
  // drag. `isTitle` says which rows are titles, which the user can't select and
  // the arrow keys pass over; with none, no row is. It starts with no rows.
  function addList(inout this, parent: ViewId, rowHeight: f32, selection: RowSelection, row: @thread(main) (index: usize, column: usize, container: ViewId) => void, resized: @thread(main) (container: ViewId) => void, removed: @thread(main) (container: ViewId) => void, selected: @thread(main) (in rows: Array<RowSpan>) => void, opened: Option<@thread(main) (index: usize) => void>, moved: Option<@thread(main) (index: usize, to: usize) => void>, isTitle: Option<@thread(main) (index: usize) => boolean>, in columns: Array<RowColumn>, pressed: @thread(main) (column: usize) => void): ViewId;
  function setColumnTitle(table: ViewId, column: usize, in title: String): void;
  // Marks the one column a table's rows are in the order of, or none.
  function setSorted(table: ViewId, column: Option<usize>, descending: boolean): void;
  // How tall the row in `container` is, in a list whose rows have no height.
  function setRowHeight(container: ViewId, height: f32): void;
  // A list's rows changed: `changes` in order.
  function updateRows(list: ViewId, in changes: Array<RowChange>): void;
  // Selects these rows of a list, from its first to its last, and no others.
  function selectRows(list: ViewId, in rows: Array<RowSpan>): void;
  // Scrolls a list to its row `index`, and puts its keyboard there. `above` is
  // the same row, or the one over it if that should show too.
  function goToRow(list: ViewId, index: usize, above: usize): void;
  // Scrolls a list that has a size as little as it takes to show its row
  // `index`. The keyboard stays where it is.
  function scrollToRow(list: ViewId, index: usize): void;
  // Whether the keyboard is on the list itself, not on something in a row.
  function isListFocused(list: ViewId): boolean;
  // Where the tree's row in `container` is, for a screen reader.
  function setRowPlace(container: ViewId, in place: TreePlace): void;
  // A view that takes every click inside it and holds one container, which
  // fills it: `pressed` on a press (a click released inside it, Space while
  // it has keyboard focus, or a screen reader's), `changed` when what it
  // reports changes. Disabled, it takes no press, hover, or focus. With a role
  // that's on or off, or open or closed, setOn says which.
  function addPressable(inout this, parent: ViewId, role: PressableRole, pressed: @thread(main) () => void, changed: @thread(main) (state: Interaction) => void): ViewId;
  // Runs `moved` as the pointer goes down on a pressable, with each move until
  // it's let go, wherever that is, and then. A press it ends with comes first.
  function trackPointer(inout this, view: ViewId, moved: @thread(main) (step: PointerStep) => void): void;
  // A view that takes files dragged onto it and holds one container, which
  // fills it: `over` true when a drag carrying files comes over it, false
  // when it leaves or drops; `dropped` with the files' paths on a drop.
  function addDropTarget(inout this, parent: ViewId, over: @thread(main) (over: boolean) => void, dropped: @thread(main) (paths: Array<String>) => void): ViewId;
  // A page and its bridge session; `settle` after each message it handles.
  function addWebView(inout this, parent: ViewId, in page: PageSpec, session: Option<BridgeSession>, settle: @thread(main) () => void): ViewId;
  // A menu built from `items` each time it opens. A view without one passes
  // the right-click to its parent.
  function setContextMenu(inout this, view: ViewId, items: @thread(main) () => Array<MenuItem>, settle: @thread(main) () => void, quit: @thread(main) () => void): void;
  // `pressed` hears each key pressed while the keyboard is in the view or in
  // one inside it, except in a page: after the window's shortcuts, and before
  // the menu bar and the control with the keyboard. The innermost view with one
  // is first, and one in a popover or a sheet has none around it. True keeps the
  // key from everything after. An input method with text underway has its own.
  function setKeyHandler(inout this, view: ViewId, pressed: @thread(main) (in press: KeyPress) => boolean): void;
  function setTooltip(view: ViewId, in text: String): void;   // shows while the pointer rests on it; "" for none

  // A text's value or a button's title; whether it changed.
  function setText(view: ViewId, in text: String): boolean;
  function setEnabled(view: ViewId, enabled: boolean): void;      // a control's, a text area's or a pressable's
  // While a layer is hidden, what's in it doesn't show, take clicks or focus,
  // or show to accessibility. A page in it keeps drawing at its size, unseen,
  // so its scripts get their frames. A layer starts shown.
  function setLayerHidden(inout this, layer: ViewId, hidden: boolean): void;
  function setAccessibilityLabel(view: ViewId, in label: String): void;   // a pressable's or an image's
  function setFieldText(view: ViewId, in text: String): void;   // a text field's or a text area's, when it differs
  function setOn(view: ViewId, checked: boolean): void;              // a toggle's or a pressable's, when it differs
  function setRange(view: ViewId, min: f64, max: f64): void;    // a slider's or a stepper's
  function setStep(view: ViewId, step: f64): void;              // a stepper's
  function setPlaceholder(view: ViewId, in placeholder: String): void;   // a text field's
  function setTabLabel(tab: ViewId, in label: String): void;    // `tab` as addTab returned it
  function setPageZoom(view: ViewId, zoom: f64): void;          // a WebView's, like View > Zoom In in Safari
  function pageAction(view: ViewId, action: PageAction): void;   // a WebView's; back or forward with nowhere to go does nothing
  // Runs `script` in a WebView's page as the body of an async function, where
  // `return` gives the value and `await` waits, and answers with the JSON text
  // of the value ("null" for none) or the message it threw.
  function evaluateScript(view: ViewId, in script: String, done: @thread(main) (answer: ScriptAnswer) => void): void;
  // Finds `text` in a WebView's page, marks it and scrolls to it, without the
  // keyboard leaving where it is. After the last match comes the first. ""
  // ends the find. `done` runs once, unless the page goes.
  function findInPage(view: ViewId, in text: String, step: PageFind, done: @thread(main) (found: PageMatches) => void): void;
  // Writes a WebView's page to `path` as a PDF, over what's there. `done` gets
  // what went wrong, "" for nothing.
  function savePage(view: ViewId, in path: String, done: @thread(main) (in trouble: String) => void): void;
  // Reads, sets or deletes cookies a WebView's page sends to `url`, which its
  // store has. `done` runs once that's so, unless the page goes.
  function askCookies(view: ViewId, in url: String, in step: CookieStep, done: @thread(main) (answer: CookieAnswer) => void): void;
  function showDevTools(view: ViewId): void;                    // of a WebView that's inspectable, or any in a development build
  function setPageMuted(view: ViewId, muted: boolean): void;    // a WebView's sound, which plays on unheard
  // Calls `ended` when a WebView's web process ends (it crashed, or the
  // system reclaimed it), in place of loading the page again.
  function setProcessEnded(inout this, view: ViewId, ended: @thread(main) () => void): void;
  // Has a WebView made without an entry load the web site at `url`, or another.
  function showSite(view: ViewId, in url: String): void;
  // Calls `loaded` each time a WebView's page has loaded, and `failed` with
  // why when one couldn't start or couldn't load.
  function setPageLoads(inout this, view: ViewId, loaded: @thread(main) () => void, failed: @thread(main) (in reason: String) => void): void;
  function setValue(view: ViewId, value: f64): void;            // a slider's, a stepper's or a progress's, when it differs
  // A date picker's, when it differs. A day past its month's end rolls into
  // the next month, as the calendar counts it.
  function setDate(view: ViewId, in date: CalendarDate): void;
  // A choice's options, when they differ; whether they did.
  function setOptions(view: ViewId, in options: Array<String>): boolean;
  function setSelection(view: ViewId, index: usize): void;      // a choice's or a tab view's; past its options, none (a tab view keeps its tab)
  // A container's paint, or the content's: then only the window's background,
  // the platform's when clear. With an animation, its opacity changes over it.
  // All of a box but its scale and turn, which core steps with setTurn, and
  // its x and y, which are in the frames core sets. No
  // animation given here or to setOpacity is a spring.
  function setBox(view: ViewId, in box: Box, animation: Option<Animation>): void;
  // Draws a painted container `scale` its size and turned that many degrees
  // clockwise, around its middle.
  function setTurn(view: ViewId, scale: f32, degrees: f32): void;
  function setFont(view: ViewId, in font: Font): void;           // a text's, or an image's symbol's size and weight
  function setTextColor(view: ViewId, in color: Color): void;    // a text's, or a bare field's
  // Takes the frame, the background and the focus ring off a text field or a
  // text area, whose text then starts `padding` inside its edges.
  function setBare(view: ViewId, in padding: Insets): void;
  function setTextAlign(view: ViewId, align: TextAlign): void;   // a text's
  function setSelectable(view: ViewId, selectable: boolean): void;   // a text's
  // A text's most lines, the last cut short with an ellipsis; 0: no limit.
  function setLines(view: ViewId, lines: u32): void;
  function setButtonKind(view: ViewId, kind: ButtonKind): void;  // a button's
  function setControlSize(view: ViewId, size: ControlSize): void;   // a control's
  // A button's bezel color, a plain button's title color, a slider's filled
  // part, or an image's symbol's color; none for the platform's.
  function setTint(view: ViewId, in color: Option<Color>): void;
  // What an image shows. One that can't be found shows nothing and logs a
  // line.
  function setImage(view: ViewId, in source: ImageSource): void;
  function size(view: ViewId): Size;
  // Relative to its parent. A view starts at 0,0 0x0. Under an animation,
  // core code calls it again at each tick, a step closer each time.
  function setFrame(view: ViewId, frame: Frame): void;
  // Whether views may move now: not in a hidden window, or with Reduce Motion
  // on. Their changes show at once then.
  function canAnimate(): boolean;
  // Calls `tick` with the time in seconds at each display refresh until it
  // returns false. It waits while the window is hidden.
  function startTicks(tick: @thread(main) (time: f64) => boolean): void;
  // Cuts `view`'s children to its bounds, while it grows in or shrinks out.
  function setClipped(view: ViewId, clipped: boolean): void;
  // Has `view` draw and take clicks over the views beside it: all of them, as a
  // new one does, or with `under`, one of them, just over that one. The
  // keyboard and a screen reader go through them in that order too, where the
  // platform doesn't go by where they are.
  function setOver(view: ViewId, under: Option<ViewId>): void;
  // The same, just under `over`.
  function setUnder(view: ViewId, over: ViewId): void;
  // How much of `view` shows, of what its own box lets show, until the next
  // call: a new box keeps it. Under an animation it fades there.
  function setOpacity(inout this, view: ViewId, opacity: f32, animation: Option<Animation>): void;
  // How layout sizes the view: a text wraps to the proposed width (none: one
  // line); any other view takes its fitting size.
  function measure(view: ViewId): Measure;
  // Sends each page what its bridge session queued. After a flush.
  function sendPages(): void;
}
