// Zapp: native host, view DSL, and webview bridge. See docs/architecture.md.
//
// An app describes each window's views once as a `View` value. Zapp mounts it
// through the platform's Host (mount.zs), one native view and layout node per
// view, and binds reactive props with effects. After every callback Zapp
// dispatches (an action, an edit, a resize), it flushes the runtime and lays
// out what changed.

import { TaskScope } from "std/async";
import { Once, OnceLifetime } from "std/sync";
import { thread } from "std/thread";
import { AsyncMemo, AsyncValue, Memo, NotReady, Runtime, RuntimeOptions, Scheduler, Signal } from "signals";
import {
  Adaptive as AdaptiveColor,
  Border as BoxBorder,
  Box as PaintBox,
  ButtonKind as ButtonRole,
  Color as PageColor,
  ControlSize as ControlScale,
  CustomFont as FamilyFont,
  Font as TextFont,
  Host,
  NativeWindow,
  Rgb as RgbColor,
  Shadow as BoxShadow,
  SystemFont as SystemTextFont,
  TextAlign as TextAlignment,
  TextStyle as FontTextStyle,
  WindowSpec,
} from "./host.zs";
import { Menu, defaultMenu } from "./menu.zs";
import { View as AnyView, WindowTree } from "./mount.zs";
import { platform, platformHost } from "./target.zs";
import {
  Async as AsyncView,
  Button as ButtonView,
  Checkbox as CheckboxView,
  Column as ColumnView,
  Overlay as OverlayView,
  Picker as PickerView,
  PressState as PressableState,
  Pressable as PressableView,
  Progress as ProgressView,
  ProgressKind as ProgressStyle,
  Row as RowView,
  Scroll as ScrollView,
  ScrollAnchor as ScrollEdge,
  Segmented as SegmentedView,
  Show as ShowView,
  Sidebar as SidebarView,
  Slider as SliderView,
  Spacer as SpacerView,
  Split as SplitView,
  Switch as SwitchView,
  Text as TextView,
  TextField as TextFieldView,
  WebView as WebViewView,
} from "./view.zs";

// The view DSL: the View trait (mount.zs) and its kinds (view.zs).
export type View = AnyView;
export type Row = RowView;
export type Scroll = ScrollView;
export type ScrollAnchor = ScrollEdge;
export type Show = ShowView;
export type Async = AsyncView;
export type Column = ColumnView;
export type Overlay = OverlayView;
export type Pressable = PressableView;
export type PressState = PressableState;
export type Sidebar = SidebarView;
export type Spacer = SpacerView;
export type Text = TextView;
export type Button = ButtonView;
export type TextField = TextFieldView;
export type Checkbox = CheckboxView;
export type Switch = SwitchView;
export type Slider = SliderView;
export type Picker = PickerView;
export type Segmented = SegmentedView;
export type Progress = ProgressView;
export type ProgressKind = ProgressStyle;
export type WebView = WebViewView;
export type Split = SplitView;
export type Color = PageColor;
export type Rgb = RgbColor;
export type Adaptive = AdaptiveColor;
export type Box = PaintBox;
export type Border = BoxBorder;
export type Shadow = BoxShadow;
export type Font = TextFont;
export type TextStyle = FontTextStyle;
export type SystemFont = SystemTextFont;
export type CustomFont = FamilyFont;
export type TextAlign = TextAlignment;
export type ButtonKind = ButtonRole;
export type ControlSize = ControlScale;

// The runtime App.create() made, for as long as that App lives, so app code
// makes its state with signal() and the rest without passing a runtime.
const published = Once<Runtime>();

// signal, signalWith, asyncValue, memo, memoWith, asyncMemo, and effect make
// state in the runtime App.create() published, like the Runtime methods they
// are named for. Calling one before App.create() or after the App is gone
// stops the program.
export function signal<T>(value: T): Signal<T> on thread.main {
  const rt = published.get();
  return rt.signal(value);
}

export function signalWith<T>(value: T, equals: (in previous: T, in next: T) => boolean on thread.main): Signal<T> on thread.main {
  const rt = published.get();
  return rt.signalWith(value, equals);
}

export function asyncValue<T>(): AsyncValue<T> on thread.main {
  const rt = published.get();
  return rt.asyncValue<T>();
}

export function memo<T>(compute: () => T on thread.main): Memo<T> on thread.main {
  const rt = published.get();
  return rt.memo(compute);
}

export function memoWith<T>(compute: () => T on thread.main, equals: (in previous: T, in next: T) => boolean on thread.main): Memo<T> on thread.main {
  const rt = published.get();
  return rt.memoWith(compute, equals);
}

export function asyncMemo<T>(compute: () => T throws NotReady on thread.main): AsyncMemo<T> on thread.main {
  const rt = published.get();
  return rt.asyncMemo(compute);
}

export function effect(run: () => void throws NotReady on thread.main): void on thread.main {
  const rt = published.get();
  rt.effect(run);
}

// The App App.create() made schedules spawn()'s work, for as long as it lives.
const spawning = Once<Spawner>();

// Runs `work` on the main thread for the App App.create() made, like
// App.spawn. Calling it before App.create() or after the App is gone stops
// the program.
export function spawn(work: async () => void on thread.main): void on thread.main {
  const spawner = spawning.get();
  spawner.spawn(work);
}

export struct Window {
  title: () => String on thread.main;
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

export class App on thread.main {
  private rt: Runtime;
  private windows: Array<WindowTree>;
  private code: i32;
  private host: Host;
  private menuSet: boolean;
  private lifetime: Option<OnceLifetime<Runtime>>;   // set when this app published rt
  private later: SettleLater;                        // rt's scheduler
  private spawner: Spawner;
  private spawnLifetime: Option<OnceLifetime<Spawner>>;   // set when this app published spawner

  private constructor(rt: Runtime, host: Host, later: SettleLater) {
    this.rt = rt;
    this.windows = Array<WindowTree>();
    this.code = 0;
    this.host = host;
    this.menuSet = false;
    this.lifetime = Option.none;
    this.later = later;
    this.spawner = new Spawner();
    this.spawnLifetime = Option.none;
  }

  // The platform's application and a runtime. Zapp flushes it after each
  // callback it dispatches, then lays out the windows; a write made anywhere
  // else, such as a task resolving an asyncValue, is flushed after the current
  // event. The runtime is the one signal() and the rest use until this App is
  // gone. Call it once: a second call stops the program.
  static function create(): App {
    return App.publishing(platformHost());
  }

  // An app on `host` with a runtime of its own: tests pass one that records,
  // and may make many.
  internal static function withHost(host: Host): App {
    const later = new SettleLater();
    let app = new App(new Runtime(RuntimeOptions({ scheduler: SettleScheduler({ later: copy later }) })), host, later);
    later.app = Option.some(weak app);
    return app;
  }

  // An app on `host` whose runtime signal() and the rest use, and whose
  // spawn() spawn uses. Once per process.
  internal static function publishing(host: Host): App {
    let app = App.withHost(host);
    const shared = app.rt;
    app.lifetime = Option.some(published.initialize(move shared));
    const spawner = app.spawner;
    app.spawnLifetime = Option.some(spawning.initialize(move spawner));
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
  function spawn(work: async () => void on thread.main): void {
    this.spawner.spawn(work);
  }

  function open(inout this, window: Window): void {
    const spec = specOf(in window);
    const native = this.host.openWindow(in spec);
    const tree = openWindow(this, this.rt, window, native);
    this.windows.push(tree);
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

  // Runs until the last window closes or quit(); returns the quit code.
  function run(inout this): i32 {
    if (!this.menuSet) this.menu(defaultMenu());
    this.settle();
    this.host.run();
    return this.code;
  }

  function quit(inout this, code: i32): void {
    this.code = code;
    this.host.stop();
  }

  // Has the host settle after the current event; SettleLater calls it.
  internal function settleLater(): void {
    const later = this.later;
    this.host.later(move (): void => later.fire());
  }

  // Applies queued signal writes, runs effects, and lays out every window.
  internal function settle(): void {
    const later = this.later;
    later.owed = false;
    this.rt.flush();
    let index: usize = 0;
    while (index < this.windows.length) {
      let tree = this.windows[index];
      tree.arrange();
      tree.send();
      index = index + 1;
    }
  }

  internal function closed(inout this, closing: WindowTree): void {
    let kept = Array<WindowTree>();
    let index: usize = 0;
    while (index < this.windows.length) {
      let tree = this.windows[index];
      if (tree == closing) {
        tree.dispose();
      } else {
        kept.push(tree);
      }
      index = index + 1;
    }
    this.windows = kept;
    if (this.windows.length == 0) this.quit(0);
  }
}

// The App's spawned work. Its TaskScope goes with the last reference to it,
// the App's or spawn()'s, and dropping it cancels the work still running and
// waits for it to stop.
class Spawner on thread.main {
  tasks: TaskScope;

  constructor() {
    this.tasks = new TaskScope();
  }

  function spawn(work: async () => void on thread.main): void {
    this.tasks.schedule(thread.main, async move (): void => await work());
  }
}

// The App's runtime scheduler. The runtime asks once per batch of writes; this
// asks the host to settle after the current event, which is what shows a write
// made outside Zapp's callbacks. A callback settles on its own first, and then
// nothing is owed when the late settle comes. SettleLater keeps the state:
// requestFlush can't change this.
struct SettleScheduler on thread.main implements Scheduler {
  later: SettleLater;

  function requestFlush(): void {
    const later = this.later;
    later.request();
  }
}

class SettleLater on thread.main {
  app: Option<Weak<App>>;
  owed: boolean;      // a write is queued that no settle has flushed
  waiting: boolean;   // the host has a late settle queued

  constructor() {
    this.app = Option.none;
    this.owed = false;
    this.waiting = false;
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

function closeWindow(in link: Weak<App>, closing: WindowTree): void on thread.main {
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
function openWindow(app: App, rt: Runtime, window: Window, native: NativeWindow): WindowTree on thread.main {
  const settles = weak app;
  const quits = weak app;
  let tree = WindowTree.create(native, rt, move (): void => settleApp(in settles), move (): void => quitApp(in quits));
  tree.mountContent(in window.content);
  tree.bindTitle(window.title);
  const { fullscreen, minimized, zoomed, focused, ref } = move window;
  match (ref) {
    some(handle) => {
      let bound = handle;
      bound.bind(tree);
    }
    none => {}
  }
  tree.bindState(fullscreen, minimized, zoomed, focused);
  const closes = weak app;
  tree.listen(move (closing: WindowTree): void => closeWindow(in closes, closing));
  tree.start();
  return tree;
}

// What the platform makes `window`'s native window from.
internal function specOf(in window: Window): WindowSpec {
  const hidden = match (window.titleBar) {
    standard => false;
    hidden => true;
  };
  return WindowSpec({
    width: window.width,
    height: window.height,
    minWidth: window.minWidth,
    minHeight: window.minHeight,
    resizable: window.resizable,
    hiddenTitleBar: hidden,
  });
}
