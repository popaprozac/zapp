// Zapp: native host, view DSL, and webview bridge. See docs/architecture.md.
//
// An app describes each window's views once as a `View` value. Zapp mounts it
// through the platform's Host (mount.zs), one native view and layout node per
// view, and binds reactive props with effects. After every callback Zapp
// dispatches (an action, an edit, a resize), it flushes the runtime and lays
// out what changed.

import { TaskScope } from "std/async";
import console from "std/console";
import { Once, OnceLifetime } from "std/sync";
import { thread } from "std/thread";
import { AsyncMemo, AsyncValue, Memo, NotReady, Owner, Runtime, RuntimeOptions, Scheduler, Signal } from "signals";
import { Size } from "layout";
import { Animation, Host, NativeWindow, WindowPane, WindowSpec } from "./host.zs";
import { Menu, defaultMenu } from "./menu.zs";
import { Dock, Tray, TrayState, makeTray } from "./tray.zs";
import { Toolbar } from "./toolbar.zs";
import { Inspector, Sidebar } from "./panes.zs";
import { View, WindowTree, agreesToClose, within } from "./mount.zs";
import { MessageOptions, OpenDialogOptions, SaveDialogOptions, messageOn, openDirectoryOn, openFileOn, openFilesOn, saveFileOn } from "./dialog.zs";
import { platform, platformHost } from "./target.zs";

// The view DSL: the View trait (mount.zs) and its kinds (view.zs).
export { View } from "./mount.zs";
export {
  Async,
  Button,
  Checkbox,
  Column,
  DatePicker,
  DatePickerKind,
  DropState,
  DropTarget,
  Each,
  Image,
  List,
  Overlay,
  Picker,
  Popover,
  PressState,
  Pressable,
  Progress,
  ProgressKind,
  Row,
  Scroll,
  ScrollAnchor,
  Segmented,
  Sheet,
  Show,
  Slider,
  Spacer,
  Split,
  Stepper,
  Switch,
  Tab,
  Tabs,
  Text,
  TextArea,
  TextField,
  WebView,
} from "./view.zs";
// Colors, paint, fonts, and animations the view kinds take (host.zs).
export {
  Adaptive,
  Animation,
  Border,
  Box,
  ButtonKind,
  CalendarDate,
  Color,
  ControlSize,
  Curve,
  CustomFont,
  Font,
  ImageScaling,
  ImageSource,
  PopoverEdge,
  Rgb,
  Shadow,
  SystemFont,
  TextAlign,
  TextStyle,
  WebStorage,
} from "./host.zs";
// A window's toolbar (toolbar.zs).
export { Toolbar, ToolbarButton, ToolbarItem, ToolbarSearch } from "./toolbar.zs";
export { Inspector, Sidebar } from "./panes.zs";
export { Dock, Tray } from "./tray.zs";
export { Size } from "layout";

// The runtime App.create() made, for as long as that App lives, so app code
// makes its state with signal() and the rest without passing a runtime.
const published = Once<Runtime>();

// signal, signalWith, asyncValue, memo, memoWith, asyncMemo, and effect make
// state in the runtime App.create() published, like the Runtime methods they
// are named for. Calling one before App.create() or after the App is gone
// stops the program.
@thread(main)
export function signal<T>(value: T): Signal<T> {
  const rt = published.get();
  return rt.signal(value);
}

@thread(main)
export function signalWith<T>(value: T, equals: @thread(main) (in previous: T, in next: T) => boolean): Signal<T> {
  const rt = published.get();
  return rt.signalWith(value, equals);
}

@thread(main)
export function asyncValue<T>(): AsyncValue<T> {
  const rt = published.get();
  return rt.asyncValue<T>();
}

@thread(main)
export function memo<T>(compute: @thread(main) () => T): Memo<T> {
  const rt = published.get();
  return rt.memo(compute);
}

@thread(main)
export function memoWith<T>(compute: @thread(main) () => T, equals: @thread(main) (in previous: T, in next: T) => boolean): Memo<T> {
  const rt = published.get();
  return rt.memoWith(compute, equals);
}

@thread(main)
export function asyncMemo<T>(compute: @thread(main) () => T throws NotReady): AsyncMemo<T> {
  const rt = published.get();
  return rt.asyncMemo(compute);
}

@thread(main)
export function effect(run: @thread(main) () => void throws NotReady): void {
  const rt = published.get();
  rt.effect(run);
}

// One signal for which of several views has keyboard focus, as SwiftUI's
// @FocusState with an enum: `focusOn(editing, Field.email)` is the `focused`
// signal for Field.email's view. Setting `focus` to some(value) focuses that
// view and none gives focus back to the window; the user's moves set it.
// Values compare with ==: an enum without payloads, a String, a number. Its
// two effects belong to the current owner, as effect's do: in a Show, Each,
// or List builder they stop with it, in a window-building function they last
// as long as the App.
@thread(main)
export function focusOn<T>(focus: Signal<Option<T>>, value: T): Signal<boolean> {
  return focusOnIn(published.get(), focus, value);
}

// focusOn in `rt`.
@thread(main)
internal function focusOnIn<T>(rt: Runtime, focus: Signal<Option<T>>, value: T): Signal<boolean> {
  const focused = rt.signal(holds(focus.peek(), copy value));
  const shown = focused;
  const read = focus;
  const mine = copy value;
  rt.effect(move (): void => {
    const now = holds(read.get(), copy mine);
    if (shown.peek() != now) shown.set(now);
  });
  const wanted = focused;
  const written = focus;
  const own = copy value;
  rt.effect(move (): void => {
    const want = wanted.get();
    if (want) {
      if (!holds(written.peek(), copy own)) written.set(Option.some(copy own));
      return;
    }
    // update, not set: another view's effect may have just set it to that view.
    const gone = copy own;
    written.update(move (in current: Option<T>): Option<T> => holds(copy current, copy gone) ? Option.none : copy current);
  });
  return focused;
}

function holds<T>(option: Option<T>, value: T): boolean {
  match (option) {
    some(current) => {
      return current == value;
    }
    none => {
      return false;
    }
  }
}

// The App App.create() made schedules spawn()'s work, for as long as it lives.
const spawning = Once<Spawner>();

// Runs `work` on the main thread for the App App.create() made, like
// App.spawn. Calling it before App.create() or after the App is gone stops
// the program.
@thread(main)
export function spawn(work: @thread(main) async () => void): void {
  const spawner = spawning.get();
  spawner.spawn(work);
}

// The App App.create() made opens the windows openWindow, openNamed, and the
// windowOpen grant ask for, for as long as it lives.
const opening = Once<AppLink>();

@thread(main)
class AppLink {
  app: Weak<App>;
}

// Opens `window` in the App App.create() made, like App.open, from code that
// has no App to call: a button's onPress, a bridge command, a menu item.
// Calling it before App.create() or after the App is gone stops the program.
@thread(main)
export function openWindow(window: Window): void {
  match (liveApp()) {
    some(app) => {
      let live = app;
      live.open(window);
    }
    none => {}
  }
}

// Runs `run` and animates what its writes change on screen, in the App
// App.create() made, like App.animate.
@thread(main)
export function animate(in run: @thread(main) () => void, animation: Animation = Animation()): void {
  match (liveApp()) {
    some(app) => {
      app.animateNext(animation);
      run();
      app.animatedNext();
    }
    none => run();
  }
}

// Opens the window named `name` in the App App.create() made, like
// App.openNamed.
@thread(main)
export function openNamed(name: String): void {
  match (liveApp()) {
    some(app) => {
      let live = app;
      live.openNamed(name);
    }
    none => {}
  }
}

// Like openNamed, for the windowOpen grant: false when the app has no window
// by that name.
@thread(main)
internal function openPublishedName(in name: String): boolean {
  match (liveApp()) {
    some(app) => {
      let live = app;
      return live.openName(in name);
    }
    none => {}
  }
  return false;
}

// The App App.create() made, or none while it is being dropped: a window
// closing then may still call back, and opens nothing.
@thread(main)
function liveApp(): Option<App> {
  const link = opening.get();
  const upgraded = attempt link.app.upgrade();
  match (upgraded) {
    success(app) => {
      return Option.some(app);
    }
    failure(error) => {}
  }
  return Option<App>.none;
}

// A window the app opens by name: from Z with openNamed, or from a page with
// the windowOpen grant. Each opening makes another window, unless it is
// single: then an opening while one is open brings that one to the front.
export struct NamedWindow {
  name: String;
  window: @thread(main) () => Window;
  single: boolean = false;
}

export struct Window {
  title: @thread(main) () => String;
  width: f32 = 800;                // initial content size in points, unless `size` is set
  height: f32 = 600;
  minWidth: f32 = 0;               // smallest content size the user can drag to
  minHeight: f32 = 0;
  maxWidth: f32 = 0;               // largest; 0 for no limit
  maxHeight: f32 = 0;
  resizable: boolean = true;
  titleBar: TitleBar = TitleBar.standard;
  // Two-way: the user's changes set them, and setting them moves the window.
  fullscreen?: Signal<boolean>;
  minimized?: Signal<boolean>;
  zoomed?: Signal<boolean>;
  focused?: Signal<boolean>;       // the window is key; set by the window only
  // The content size: the window opens at it, writes it as the user resizes,
  // and resizes to what's set, keeping its top-left corner. Under animate()
  // it moves there over the animation.
  size?: Signal<Size>;
  ref?: WindowRef;                 // for actions on this window, from any callback
  // Asked before the close button, Close in the menu, WindowRef.close() or a
  // quit closes the window, which stays open until it answers: false keeps
  // it open, as for unsaved changes. It can await a sheet first.
  // WindowRef.destroy() doesn't ask.
  onCloseRequest?: @thread(main) async () => boolean;
  onClosed?: @thread(main) () => void;   // once it has closed, however it closed; not at quit
  toolbar?: Toolbar;
  // The panes beside the content, the window's full height. In markup a
  // <Sidebar> or an <Inspector> child fills them.
  sidebar?: Sidebar;
  inspector?: Inspector;
  content: View;
}

export struct CenterOptions {
  animate: boolean = false;   // slide there, like Window > Center
}

// A handle for acting on a window: make one, pass it as Window.ref, and call
// it from callbacks, including the window's own views. Before its window
// opens and after it closes, its calls do nothing.
@thread(main)
export class WindowRef {
  private tree: Option<Weak<WindowTree>>;

  constructor() {
    this.tree = Option.none;
  }

  internal function bind(inout this, tree: WindowTree): void {
    this.tree = Option.some(weak tree);
  }

  // Like the close button, after the current event: closing tears down the
  // views whose callback may be calling this.
  function close(): void {
    platform().closeWindow(this.number());
  }

  // Closes the window after the current event without asking its
  // onCloseRequest, and ends its sheets: a dialog waiting on one gets no
  // answer.
  function destroy(): void {
    match (in this.tree) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(tree) => tree.native.destroy();
          failure(error) => {}
        }
      }
      none => {}
    }
  }

  function minimize(): void {
    platform().minimizeWindow(this.number());
  }

  function zoom(): void {
    platform().zoomWindow(this.number());
  }

  // Like Window > Center: the middle of the screen's area outside the menu
  // bar and Dock. (A new window opens a little above the middle, as Mac
  // windows do.)
  function center(options: CenterOptions = CenterOptions()): void {
    platform().centerWindow(this.number(), options.animate);
  }

  // Brings the window to the front of the app's windows. Doesn't bring the
  // app in front of other apps.
  function focus(): void {
    platform().focusWindow(this.number());
  }

  // Sheets on this window: the user answers without leaving it, and other
  // windows keep working. Each is none when the user cancels or the window
  // isn't open. zapp/dialog has the same calls for the app's own panels.
  async function openFile(in options: OpenDialogOptions): Option<String> {
    const window = this.number();
    if (window == 0) return Option.none;
    return await openFileOn(in options, window);
  }

  async function openFiles(in options: OpenDialogOptions): Option<Array<String>> {
    const window = this.number();
    if (window == 0) return Option.none;
    return await openFilesOn(in options, window);
  }

  async function openDirectory(in options: OpenDialogOptions): Option<String> {
    const window = this.number();
    if (window == 0) return Option.none;
    return await openDirectoryOn(in options, window);
  }

  // Where to save, or none. Nothing is written.
  async function saveFile(in options: SaveDialogOptions): Option<String> {
    const window = this.number();
    if (window == 0) return Option.none;
    return await saveFileOn(in options, window);
  }

  // The index of the button pressed, or none.
  async function message(in options: MessageOptions): Option<usize> {
    const window = this.number();
    if (window == 0) return Option.none;
    return await messageOn(in options, window);
  }

  // The platform's number for the window; 0, which names none, when it isn't
  // open.
  private function number(): isize {
    match (in this.tree) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(tree) => {
            return tree.native.number();
          }
          failure(error) => {}
        }
      }
      none => {}
    }
    return 0;
  }
}

export enum TitleBar {
  standard,
  hidden,          // no title text; the content runs under the traffic lights
}

// How the app behaves for the whole run, given to App.create. What the app
// is (its id, name and URL schemes) is zapp.json's, as the system reads it
// from the bundle.
export struct AppOptions {
  // Quit when the last window closes. With false the app keeps running with
  // no windows, as many macOS apps do, until quit(); onReopen hears the Dock
  // icon.
  quitsWithLastWindow: boolean = true;
}

@thread(main)
export class App {
  private rt: Runtime;
  private trees: Array<WindowTree>;     // the open windows
  private named: Array<NamedWindow>;    // what openNamed can open
  private code: i32;
  private host: Host;
  private menuSet: boolean;
  private lifetime: Option<OnceLifetime<Runtime>>;   // set when this app published rt
  private later: SettleLater;                        // rt's scheduler
  private spawner: Spawner;
  private spawnLifetime: Option<OnceLifetime<Spawner>>;   // set when this app published spawner
  private openLifetime: Option<OnceLifetime<AppLink>>;   // set when this app published itself
  private quitsWithLastWindow: boolean;
  private urlHandler: Option<@thread(main) (url: String) => void>;
  private waitingURLs: Array<String>;   // asked for before there was a handler
  private reopenHandler: Option<@thread(main) (visibleWindows: boolean) => void>;
  private clickHandler: Option<@thread(main) (id: String) => void>;
  private waitingClicks: Array<String>;   // clicked before there was a handler
  private trayState: Option<TrayState>;
  private dockOwner: Option<Owner>;        // the Dock's effects
  private askingToQuit: boolean;           // a quit is waiting on the windows' answers

  private constructor(rt: Runtime, host: Host, later: SettleLater, options: AppOptions) {
    this.rt = rt;
    this.trees = Array<WindowTree>();
    this.named = Array<NamedWindow>();
    this.code = 0;
    this.host = host;
    this.menuSet = false;
    this.lifetime = Option.none;
    this.later = later;
    this.spawner = new Spawner();
    this.spawnLifetime = Option.none;
    this.openLifetime = Option.none;
    this.quitsWithLastWindow = options.quitsWithLastWindow;
    this.urlHandler = Option.none;
    this.waitingURLs = Array<String>();
    this.reopenHandler = Option.none;
    this.clickHandler = Option.none;
    this.waitingClicks = Array<String>();
    this.trayState = Option.none;
    this.dockOwner = Option.none;
    this.askingToQuit = false;
  }

  // The platform's application and a runtime. Zapp flushes it after each
  // callback it dispatches, then lays out the windows; a write made anywhere
  // else, such as a task resolving an asyncValue, is flushed after the current
  // event. The runtime is the one signal() and the rest use until this App is
  // gone. Call it once: a second call stops the program.
  static function create(options: AppOptions = AppOptions({})): App {
    return App.publishing(platformHost(), options);
  }

  // An app on `host` with a runtime of its own: tests pass one that records,
  // and may make many.
  internal static function withHost(host: Host, options: AppOptions = AppOptions({})): App {
    const later = new SettleLater();
    let app = new App(new Runtime(RuntimeOptions({ scheduler: SettleScheduler({ later: copy later }) })), host, later, options);
    later.app = Option.some(weak app);
    const opens = weak app;
    const reopens = weak app;
    const clicks = weak app;
    const quits = weak app;
    app.host.listenApp(
      move (in url: String): void => openedApp(in opens, url),
      move (visibleWindows: boolean): void => reopenedApp(in reopens, visibleWindows),
      move (in id: String): void => clickedApp(in clicks, id),
      move (answer: @thread(main) (agreed: boolean) => void): void => systemQuitting(in quits, answer)
    );
    return app;
  }

  // An app on `host` whose runtime signal() and the rest use, and whose
  // spawn() spawn uses. Once per process.
  internal static function publishing(host: Host, options: AppOptions = AppOptions({})): App {
    let app = App.withHost(host, options);
    const shared = app.rt;
    app.lifetime = Option.some(published.initialize(move shared));
    const spawner = app.spawner;
    app.spawnLifetime = Option.some(spawning.initialize(move spawner));
    const link = new AppLink({ app: weak app });
    app.openLifetime = Option.some(opening.initialize(move link));
    return app;
  }

  function runtime(): Runtime {
    return this.rt;
  }

  // Runs `work` on the main thread, starting now: it runs until it first
  // waits, and its writes so far show when the current callback settles.
  // Writes it makes after that show after the event they come in, like any
  // write outside Zapp's callbacks. When the App goes, after run() returns,
  // work still running is cancelled where it waits, and the App waits for it
  // to stop.
  function spawn(work: @thread(main) async () => void): void {
    this.spawner.spawn(work);
  }

  // Runs `run`, then animates what its writes change on screen when they
  // show, as `animation` says: views that move or resize as the layout
  // changes go a step at each display refresh, what Show or Each adds grows
  // in and what they take away shrinks out, and a box's opacity fades.
  // Everything else shows at once, as do all changes with Reduce Motion on
  // or in a hidden window. Writes that change nothing animate nothing later.
  function animate(in run: @thread(main) () => void, animation: Animation): void {
    this.animateNext(animation);
    run();
    this.animatedNext();
  }

  // The next settle animates as `animation` says...
  internal function animateNext(animation: Animation): void {
    let later = this.later;
    later.animation = Option.some(animation);
  }

  // ...if writes since are waiting for it.
  internal function animatedNext(): void {
    let later = this.later;
    if (!later.owed) later.animation = Option.none;
  }

  function open(inout this, window: Window): void {
    this.openAs(window, "");
  }

  // The windows openNamed and the windowOpen grant can open; the last call
  // wins.
  function windows(inout this, named: Array<NamedWindow>): void {
    this.named = named;
  }

  // Opens the window named `name` with windows(). A name it doesn't have logs
  // a line and opens nothing.
  function openNamed(inout this, name: String): void {
    if (!this.openName(in name)) console.log(`No window named "${name}" to open; name it with app.windows()`);
  }

  internal function openName(inout this, in name: String): boolean {
    let index: usize = 0;
    while (index < this.named.length) {
      if (this.named[index].name == name) {
        if (this.named[index].single) {
          let open: usize = 0;
          while (open < this.trees.length) {
            const tree = this.trees[open];
            if (tree.name == name) {
              platform().focusWindow(tree.native.number());
              return true;
            }
            open = open + 1;
          }
        }
        const make = this.named[index].window;
        this.openAs(make(), copy name);
        return true;
      }
      index = index + 1;
    }
    return false;
  }

  private function openAs(inout this, window: Window, name: String): void {
    const spec = specOf(in window);
    const native = this.host.openWindow(in spec);
    let tree = mountWindow(this, this.rt, window, native);
    tree.name = name;
    this.trees.push(tree);
    this.settle();    // effects run at a flush: the title, props, and layout
    tree.show();
  }

  // Sets the menu bar; the last call wins. An app that sets none gets the
  // default when it runs. Items settle the app after they run; Quit quits it,
  // so run() returns.
  function menu(inout this, menu: Menu): void {
    const settles = weak this;
    const quits = weak this;
    this.host.setMenuBar(in menu, move (): void => settleApp(in settles), move (): void => quitApp(in quits));
    this.menuSet = true;
  }

  // Gives the app an icon in the menu bar, as Tray says; the last call wins.
  // A tray doesn't keep the app running when its last window closes:
  // App.create(AppOptions({ quitsWithLastWindow: false })) does.
  function tray(inout this, tray: Tray): void {
    match (this.trayState) {
      some(state) => {
        let old = state;
        old.remove();
      }
      none => {}
    }
    this.trayState = Option.none;
    const clicks = weak this;
    const native = this.host.addTray(move (secondary: boolean): void => trayClickedApp(in clicks, secondary));
    const settles = weak this;
    const quits = weak this;
    this.trayState = Option.some(makeTray(native, this.rt, tray, move (): void => settleApp(in settles), move (): void => quitApp(in quits)));
    this.settle();
  }

  // Sets the app's Dock icon, as Dock says; the last call wins.
  function dock(inout this, dock: Dock): void {
    match (this.dockOwner) {
      some(owner) => owner.dispose();
      none => {}
    }
    const settles = weak this;
    const quits = weak this;
    this.host.setDockMenu(in dock.menu, move (): void => settleApp(in settles), move (): void => quitApp(in quits));
    if (!hasBadge(in dock)) this.host.setDockBadge("");   // a badge an earlier Dock set
    let effects = Array<@thread(main) () => void throws NotReady>();
    match (dock.shown) {
      some(read) => effects.push(dockShownEffect(weak this, read));
      none => {}
    }
    match (dock.badge) {
      some(read) => effects.push(dockBadgeEffect(weak this, read));
      none => {}
    }
    const running = new DockEffects({ items: effects });
    const rt = this.rt;
    this.dockOwner = Option.some(this.rt.root(move (): void => {
      for (const effect of running.items) {
        rt.effect(effect);
      }
    }));
    this.settle();
  }

  internal function showDock(shown: boolean): void {
    this.host.setDockShown(shown);
  }

  internal function badgeDock(in label: String): void {
    this.host.setDockBadge(in label);
  }

  // Calls `handle` with each URL the app is asked to open: a link with one of
  // zapp.json's app.urlSchemes, from a browser, another app, or `open`, at
  // launch or while the app runs. URLs that come before there is a handler
  // wait for one, so a link that launches the app isn't lost. The last call
  // wins; the app settles after each URL.
  function onOpenURL(inout this, handle: @thread(main) (url: String) => void): void {
    const waiting = copy this.waitingURLs;
    this.waitingURLs = Array<String>();
    for (const url of waiting) {
      handle(copy url);
      this.settle();   // so the next one sees what this one wrote
    }
    this.urlHandler = Option.some(handle);
  }

  // Calls `handle` when the user asks for the running app again: its Dock
  // icon, or launching it a second time, which on macOS comes here rather
  // than starting another copy. `visibleWindows` is whether any of its
  // windows show; with none, an app that keeps running without windows
  // usually opens one. The last call wins; the app settles after.
  function onReopen(inout this, handle: @thread(main) (visibleWindows: boolean) => void): void {
    this.reopenHandler = Option.some(handle);
  }

  // Calls `handle` with the id of each of the app's notifications the user
  // clicks (zapp/notification's notify). A click on one while the app isn't
  // running starts it, and that click waits for a handler like any that
  // comes before one, so set it before run(). The last call wins; the app
  // settles after each click.
  function onNotificationClick(inout this, handle: @thread(main) (id: String) => void): void {
    const waiting = copy this.waitingClicks;
    this.waitingClicks = Array<String>();
    for (const id of waiting) {
      handle(copy id);
      this.settle();   // so the next one sees what this one wrote
    }
    this.clickHandler = Option.some(handle);
  }

  internal function opened(inout this, in url: String): void {
    const handler = this.urlHandler;
    match (handler) {
      some(handle) => {
        handle(copy url);
        this.settle();
      }
      none => {
        this.waitingURLs.push(copy url);
      }
    }
  }

  internal function clicked(inout this, in id: String): void {
    const handler = this.clickHandler;
    match (handler) {
      some(handle) => {
        handle(copy id);
        this.settle();
      }
      none => {
        this.waitingClicks.push(copy id);
      }
    }
  }

  internal function trayClicked(secondary: boolean): void {
    match (in this.trayState) {
      some(state) => state.clicked(secondary);
      none => {}
    }
    this.settle();
  }

  internal function reopened(visibleWindows: boolean): void {
    const handler = this.reopenHandler;
    match (handler) {
      some(handle) => {
        handle(visibleWindows);
        this.settle();
      }
      none => {}
    }
  }

  // Font files whose families text can name with Font.custom, before the
  // windows that use them open. Each path is like a page's entry: from the
  // working folder, or the app's Resources once bundled (ship them with
  // build.resources). A file that can't be added logs a line.
  function fonts(files: Array<String>): void {
    let index: usize = 0;
    while (index < files.length) {
      this.host.addFont(in files[index]);
      index = index + 1;
    }
  }

  // Runs until the last window closes (unless AppOptions says to keep
  // running) or quit(); returns the quit code.
  function run(inout this): i32 {
    if (!this.menuSet) this.menu(defaultMenu());
    this.settle();
    this.host.run();
    return this.code;
  }

  // Asks each window's onCloseRequest first, in the order they opened,
  // waiting for each answer: the first no keeps the app running, with every
  // window open. A quit while the windows are still answering does nothing.
  function quit(inout this, code: i32): void {
    const stops = weak this;
    this.askToQuit(move (agreed: boolean): void => {
      if (!agreed) return;
      const upgraded = attempt stops.upgrade();
      match (upgraded) {
        success(app) => {
          let live = app;
          live.code = code;
          live.host.stop();
        }
        failure(error) => {}
      }
    });
  }

  // Asks the open windows, then calls `done` with whether they all agreed.
  internal function askToQuit(inout this, done: @thread(main) (agreed: boolean) => void): void {
    if (this.askingToQuit) {
      done(false);
      return;
    }
    this.askingToQuit = true;
    let windows = Array<Weak<WindowTree>>();
    for (const tree of this.trees) {
      windows.push(weak tree);
    }
    const asks = weak this;
    this.spawner.spawn(async move (): void => {
      let agreed = true;
      let index: usize = 0;
      while (agreed && index < windows.length) {
        const upgraded = attempt windows[index].upgrade();
        match (upgraded) {
          success(tree) => agreed = await agreesToClose(tree);
          failure(error) => {}   // closed meanwhile
        }
        index = index + 1;
      }
      const app = attempt asks.upgrade();
      match (app) {
        success(found) => {
          let live = found;
          live.askingToQuit = false;
        }
        failure(error) => {}
      }
      done(agreed);
    });
  }

  // Has the host settle after the current event; SettleLater calls it.
  internal function settleLater(): void {
    const later = this.later;
    this.host.later(move (): void => later.fire());
  }

  // Applies queued signal writes, runs effects, and lays out every window.
  internal function settle(): void {
    let later = this.later;
    later.owed = false;
    const animation = later.animation;
    later.animation = Option.none;
    for (const tree of this.trees) {
      let animating = tree;
      animating.animation = animation;
    }
    const panel = this.panelTree();
    match (in panel) {
      some(tree) => {
        let animating = tree;
        animating.animation = animation;
      }
      none => {}
    }
    this.rt.flush();
    let index: usize = 0;
    while (index < this.trees.length) {
      let tree = this.trees[index];
      tree.arrange();
      tree.send();
      tree.animation = Option.none;
      index = index + 1;
    }
    match (panel) {
      some(tree) => {
        let open = tree;
        open.arrange();
        open.send();
        open.animation = Option.none;
      }
      none => {}
    }
  }

  // The tray panel's views, which settle with the windows'.
  private function panelTree(): Option<WindowTree> {
    match (in this.trayState) {
      some(state) => return state.panel;
      none => return Option.none;
    }
  }

  internal function closed(inout this, closing: WindowTree): void {
    let kept = Array<WindowTree>();
    let index: usize = 0;
    while (index < this.trees.length) {
      let tree = this.trees[index];
      if (tree == closing) {
        tree.dispose();
      } else {
        kept.push(tree);
      }
      index = index + 1;
    }
    this.trees = kept;
    if (this.trees.length == 0 && this.quitsWithLastWindow) this.quit(0);
  }
}

// The App's spawned work. Its TaskScope goes with the last reference to it,
// the App's or spawn()'s, and dropping it cancels the work still running and
// waits for it to stop.
@thread(main)
class Spawner {
  tasks: TaskScope;

  constructor() {
    this.tasks = new TaskScope();
  }

  function spawn(work: @thread(main) async () => void): void {
    this.tasks.schedule(thread.main, async move (): void => await work());
  }
}

// The App's runtime scheduler. The runtime asks once per batch of writes; this
// asks the host to settle after the current event, which is what shows a write
// made outside Zapp's callbacks. A callback settles on its own first, and then
// nothing is owed when the late settle comes. SettleLater keeps the state:
// requestFlush can't change this.
@thread(main)
struct SettleScheduler implements Scheduler {
  later: SettleLater;

  function requestFlush(): void {
    const later = this.later;
    later.request();
  }
}

@thread(main)
class SettleLater {
  app: Option<Weak<App>>;
  owed: boolean;      // a write is queued that no settle has flushed
  waiting: boolean;   // the host has a late settle queued
  animation: Option<Animation>;   // how the next settle animates: animate()'s

  constructor() {
    this.app = Option.none;
    this.owed = false;
    this.waiting = false;
    this.animation = Option.none;
  }

  function request(inout this): void {
    this.owed = true;
    if (this.waiting) return;
    const link = this.app;
    match (link) {
      some(found) => {
        const upgraded = attempt found.upgrade();
        match (upgraded) {
          success(app) => {
            this.waiting = true;
            app.settleLater();
          }
          failure(error) => {}
        }
      }
      none => {}
    }
  }

  function fire(inout this): void {
    this.waiting = false;
    if (!this.owed) return;
    const link = this.app;
    match (link) {
      some(found) => settleApp(in found);
      none => {}
    }
  }
}

@thread(main)
function quitApp(in link: Weak<App>): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      live.quit(0);
    }
    failure(error) => {}
  }
}

// The system asking the app to quit: `answer` hears whether every window
// agrees, once they all have.
@thread(main)
function systemQuitting(in link: Weak<App>, answer: @thread(main) (agreed: boolean) => void): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      live.askToQuit(answer);
    }
    failure(error) => answer(true);
  }
}

@thread(main)
function openedApp(in link: Weak<App>, in url: String): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      live.opened(in url);
    }
    failure(error) => {}
  }
}

@thread(main)
function clickedApp(in link: Weak<App>, in id: String): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      live.clicked(in id);
    }
    failure(error) => {}
  }
}

@thread(main)
class DockEffects {
  items: Array<@thread(main) () => void throws NotReady>;
}

@thread(main)
function hasBadge(in dock: Dock): boolean {
  match (in dock.badge) {
    some(read) => return true;
    none => return false;
  }
}

@thread(main)
function dockShownEffect(link: Weak<App>, read: @thread(main) () => boolean throws NotReady): @thread(main) () => void throws NotReady {
  return move (): void => {
    const value = try read();
    dockShownApp(in link, value);
  };
}

@thread(main)
function dockBadgeEffect(link: Weak<App>, read: @thread(main) () => String throws NotReady): @thread(main) () => void throws NotReady {
  return move (): void => {
    const label = try read();
    dockBadgeApp(in link, label);
  };
}

@thread(main)
function dockShownApp(in link: Weak<App>, shown: boolean): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => app.showDock(shown);
    failure(error) => {}
  }
}

@thread(main)
function dockBadgeApp(in link: Weak<App>, in label: String): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => app.badgeDock(in label);
    failure(error) => {}
  }
}

@thread(main)
function trayClickedApp(in link: Weak<App>, secondary: boolean): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => app.trayClicked(secondary);
    failure(error) => {}
  }
}

@thread(main)
function reopenedApp(in link: Weak<App>, visibleWindows: boolean): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      app.reopened(visibleWindows);
    }
    failure(error) => {}
  }
}

@thread(main)
function settleApp(in link: Weak<App>): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      app.settle();
    }
    failure(error) => {}
  }
}

@thread(main)
function closeWindow(in link: Weak<App>, closing: WindowTree): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      live.closed(closing);
    }
    failure(error) => {}
  }
}

// Mounts `window` into its native window, not yet shown.
@thread(main)
function mountWindow(app: App, rt: Runtime, window: Window, native: NativeWindow): WindowTree {
  const settles = weak app;
  const quits = weak app;
  let tree = WindowTree.create(native, rt, move (): void => settleApp(in settles), move (): void => quitApp(in quits));
  tree.mountContent(in window.content);
  let sidebarOpen = Option<Signal<boolean>>.none;
  match (in window.sidebar) {
    some(pane) => {
      tree.mountWindowPane(WindowPane.sidebar, in pane.children, pane.style, pane.contextMenu);
      tree.bindPaneLimits(WindowPane.sidebar, pane.minWidth, pane.maxWidth, pane.resizable, pane.collapsible);
      sidebarOpen = pane.open;
    }
    none => {}
  }
  let inspectorOpen = Option<Signal<boolean>>.none;
  match (in window.inspector) {
    some(pane) => {
      tree.mountWindowPane(WindowPane.inspector, in pane.children, pane.style, pane.contextMenu);
      tree.bindPaneLimits(WindowPane.inspector, pane.minWidth, pane.maxWidth, pane.resizable, pane.collapsible);
      inspectorOpen = pane.open;
    }
    none => {}
  }
  match (in window.toolbar) {
    some(toolbar) => tree.mountToolbar(in toolbar);
    none => {}
  }
  tree.bindTitle(window.title);
  const limits = Size({ width: window.maxWidth, height: window.maxHeight });
  const least = Size({ width: window.minWidth, height: window.minHeight });
  const { fullscreen, minimized, zoomed, focused, size, ref, onCloseRequest, onClosed } = move window;
  match (ref) {
    some(handle) => {
      let bound = handle;
      bound.bind(tree);
    }
    none => {}
  }
  tree.bindState(fullscreen, minimized, zoomed, focused);
  match (size) {
    some(signal) => tree.bindSize(signal, least, limits);
    none => {}
  }
  tree.bindPanes(sidebarOpen, inspectorOpen);
  const closes = weak app;
  tree.listen(move (closing: WindowTree): void => closeWindow(in closes, closing), onCloseRequest, onClosed);
  tree.start();
  return tree;
}

// What the platform makes `window`'s native window from.
@thread(main)
internal function specOf(in window: Window): WindowSpec {
  const hidden = match (window.titleBar) {
    standard => false;
    hidden => true;
  };
  const asked = match (in window.size) {
    some(signal) => signal.peek();
    none => Size({ width: window.width, height: window.height });
  };
  // Platforms apply the limits only to the user's resizing.
  const opening = within(asked, Size({ width: window.minWidth, height: window.minHeight }), Size({ width: window.maxWidth, height: window.maxHeight }));
  return WindowSpec({
    width: opening.width,
    height: opening.height,
    minWidth: window.minWidth,
    minHeight: window.minHeight,
    maxWidth: window.maxWidth,
    maxHeight: window.maxHeight,
    resizable: window.resizable,
    hiddenTitleBar: hidden,
    sidebar: match (in window.sidebar) {
      some(pane) => true;
      none => false;
    },
    inspector: match (in window.inspector) {
      some(pane) => true;
      none => false;
    },
    sidebarWidth: match (in window.sidebar) {
      some(pane) => pane.width;
      none => 220;
    },
    inspectorWidth: match (in window.inspector) {
      some(pane) => pane.width;
      none => 270;
    },
  });
}
