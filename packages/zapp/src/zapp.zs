// Zapp: native host, view DSL, and webview bridge. See docs/architecture.md.
//
// An app describes each window's views once as a `View` value. Zapp mounts it
// through the platform's Host (mount.zs), one native view and layout node per
// view, and binds reactive props with effects. After every callback Zapp
// dispatches (an action, an edit, a resize), it flushes the runtime and lays
// out what changed.

import { TaskScope } from "std/async";
import { build } from "std/build";
import math from "std/math";
import process from "std/process";
import { Once, OnceLifetime } from "std/sync";
import { thread } from "std/thread";
import { delay } from "std/time";
import { AsyncMemo, AsyncValue, Memo, NotReady, Owner, Runtime, RuntimeOptions, Scheduler, Signal } from "signals";
import { Position, Size } from "layout";
import { Attributes, withAttributes } from "./attributes.zs";
import console from "./console.zs";
import { Animation, Appearance, Host, Locale, NativeWindow, Screen, StartedBy, WindowButton, WindowPane, WindowSpec } from "./host.zs";
import { Menu, Shortcut, defaultMenu, shortcutText } from "./menu.zs";
import { Crashes, watchApp } from "./crash.zs";
import { began, handled, startTrace, worked } from "./trace.zs";
import { Dock, Tray, TrayState, makeTray } from "./tray.zs";
import { View, WindowTree, agreesToClose, within } from "./mount.zs";
import { platform, platformHost } from "./target.zs";
import { NamedWindow, OpenWindow, Window, WindowRef, WindowShortcut, Windowing, publishWindowing } from "./window.zs";
import { Recents, publishRecents, remaining } from "./recent.zs";
import { Login, publishLogin } from "./login.zs";
import { SavedValues } from "./saved.zs";
import { Placement, fitted, reachable, samePlacement, withPlacement } from "./placement.zs";
import { Screening, publishScreening, sameScreens } from "./screen.zs";
import { Updating, publishUpdating } from "./updates.zs";
import { NotificationClick } from "./platform.zs";
import { NavigationPath, OpenPlace } from "./stack.zs";
import { ControlLook, Theme, Theming } from "./theme.zs";

// The view DSL: the View trait (mount.zs) and its kinds (view.zs).
export { View } from "./mount.zs";
export { NavigationPath, NavigationScreen, NavigationStack } from "./stack.zs";
export {
  Async,
  Button,
  Checkbox,
  Column,
  DatePicker,
  DatePickerKind,
  DragState,
  DropState,
  DropTarget,
  Errored,
  Each,
  FieldKind,
  FieldState,
  Image,
  List,
  Loading,
  Overlay,
  Picker,
  Popover,
  PressState,
  Pressable,
  Progress,
  ProgressKind,
  PrintError,
  Row,
  ScriptError,
  Scroll,
  ScrollAnchor,
  ScrollAxis,
  Segmented,
  Sheet,
  Show,
  Slider,
  Spacer,
  Split,
  Stepper,
  Switch,
  Tab,
  Table,
  TableColumn,
  TableSort,
  Tabs,
  Text,
  TextArea,
  TextField,
  WebView,
  WebViewRef,
} from "./view.zs";
export { Canvas, CanvasContext } from "./canvas.zs";
// Colors, paint, fonts, and animations the view kinds take (host.zs).
export {
  Adaptive,
  Animation,
  Appearance,
  Border,
  Box,
  ButtonKind,
  CalendarDate,
  Color,
  ControlSize,
  Curve,
  CustomFont,
  Edge,
  Enter,
  Font,
  FontWeight,
  ImageScaling,
  ImageSource,
  KeyPress,
  LineCap,
  LineJoin,
  MacMaterial,
  Materials,
  PageMatches,
  PointerEvent,
  PopoverEdge,
  Rgb,
  Shadow,
  StartedBy,
  SystemFont,
  TextAlign,
  TextMetrics,
  TextStyle,
  WebStorage,
  WindowBackground,
  WindowsMaterial,
} from "./host.zs";
export { Key } from "./menu.zs";   // a KeyPress's; zapp/menu has it for shortcuts
export { Cookie, CookieError, SameSite } from "./cookies.zs";
export { NavigationPolicy, NavigationRequest } from "./navigation.zs";
export { PageHeader, PageRequest, PageResponse } from "./requests.zs";
export { Controls, Theme } from "./theme.zs";
export { Icon, Symbol } from "./icon.zs";
export { Dock, Tray } from "./tray.zs";
export { Position, Size } from "layout";
export { read } from "signals";   // what zx wraps a prop's value in

// The runtime App.create() made, for as long as that App lives, so app code
// makes its state with signal() and the rest without passing a runtime.
internal const published: Once<Runtime> = Once<Runtime>();

// That App's settings, for setting().
const saving = Once<SavedValues>();

// signal, asyncValue, memo, asyncMemo, and effect make state in the runtime
// App.create() published, like the Runtime methods they are named for. Calling
// one before App.create() or after the App is gone stops the program.
@thread(main)
export overload function signal<T>(value: T): Signal<T> {
  const rt = published.get();
  return rt.signal(value);
}

@thread(main)
export overload function signal<T>(value: T, equals: @thread(main) (in previous: T, in next: T) => boolean): Signal<T> {
  const rt = published.get();
  return rt.signal(value, equals);
}

// A signal that lasts: it starts as it was when the app last ran, or as
// `first`, and what it's set to is saved within a second and as the app quits.
// Make it with the app's state, for it's saved for as long as an effect made
// there runs. The same name again gives the same value.
//
//   const theme = setting("theme", "Platform");
//
// T is what a bridge can carry: a String, a boolean, a whole number, f64, a
// struct of those, or an Array or Option of them. When what was saved doesn't
// read as T, it's `first`. The file is settings.json in the app's own folder,
// as plain text: a password goes to saveSecret in "zapp/secrets".
@thread(main)
export function setting<T>(name: String, first: T): Signal<T> {
  let settings = saving.get();
  return settings.signal(name, first);
}

// A signal that resets to `compute`'s value when what it read changes.
@thread(main)
export overload function signal<T>(compute: @thread(main) () => T): Signal<T> {
  const rt = published.get();
  return rt.signal<T>(compute);
}

// The same, where `compute` may keep `previous`, the value until now.
@thread(main)
export overload function signal<T>(compute: @thread(main) (in previous: Option<T>) => T): Signal<T> {
  const rt = published.get();
  return rt.signal<T>(compute);
}

@thread(main)
export function asyncValue<T>(): AsyncValue<T> {
  const rt = published.get();
  return rt.asyncValue<T>();
}

@thread(main)
export overload function memo<T>(compute: @thread(main) () => T): Memo<T> {
  const rt = published.get();
  return rt.memo(compute);
}

// A memo an async function loads: `source` is what it watches, and `load`
// gets its value and does the work.
@thread(main)
export overload function memo<S, T>(source: @thread(main) () => S throws NotReady, load: @thread(main) async (value: S) => T throws NotReady): AsyncMemo<T> {
  const rt = published.get();
  return rt.memo<S, T>(source, load);
}

@thread(main)
export overload function memo<T>(compute: @thread(main) () => T, equals: @thread(main) (in previous: T, in next: T) => boolean): Memo<T> {
  const rt = published.get();
  return rt.memo(compute, equals);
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

// Calls `heard` with the value before and the new one, each time what `read`
// reads changes; not for the first value. It stops with the view it's made in,
// as an effect does. Only what `read` reads counts, and a value set again is a
// change too, unless its signal or memo has an `equals`.
@thread(main)
export function watch<T>(read: @thread(main) () => T throws NotReady, heard: @thread(main) (previous: T, next: T) => void): void {
  const rt = published.get();
  rt.watch(read, heard);
}

// The path a NavigationStack follows: which screens are open over its root,
// none at first.
@thread(main)
export function navigationPath<T>(): NavigationPath<T> {
  const rt = published.get();
  return new NavigationPath<T>(rt.signal(Array<OpenPlace<T>>()));
}

// One signal for which of several views has keyboard focus, as SwiftUI's
// @FocusState with an enum: `focusOn(editing, Field.email)` is the `focused`
// signal for Field.email's view. Setting `focus` to some(value) focuses that
// view and none gives focus back to the window; the user's moves set it.
// Values compare with ==: an enum without payloads, a String, a number. Its
// effect belongs to the current owner, as effect's do: in a Show, Each, or
// List builder it stops with it, in a window-building function it lasts as
// long as the App.
@thread(main)
export function focusOn<T>(focus: Signal<Option<T>>, value: T): Signal<boolean> {
  return focusOnIn(published.get(), focus, value);
}

// focusOn in `rt`.
@thread(main)
internal function focusOnIn<T>(rt: Runtime, focus: Signal<Option<T>>, value: T): Signal<boolean> {
  const focused = rt.signal(holds(focus.peek(), copy value));
  const agreed = rt.signal(focused.peek());
  const shown = focused;
  const named = focus;
  const mine = copy value;
  // One effect for both ways: with one each, a flush that finds the two apart
  // swaps them, and so does the next. Only one can differ from what they last
  // agreed on, and the other follows it.
  rt.effect(move (): void => {
    const now = holds(named.get(), copy mine);
    const want = shown.get();
    const was = agreed.peek();
    if (now == want) {
      if (was != now) agreed.set(now);
      return;
    }
    agreed.set(!was);
    if (now != was) {
      shown.set(now);
      return;
    }
    if (want) {
      named.set(Option.some(copy mine));
      return;
    }
    // update, not set: another view's effect may have just set it to that view.
    const gone = copy mine;
    named.update(move (in current: Option<T>): Option<T> => holds(copy current, copy gone) ? Option.none : copy current);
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

// What schedule() uses: the tasks of the App App.create() made, for as long
// as it lives.
const scheduling = Once<AppTasks>();

// Runs `work` on the main thread for the App App.create() made, like
// App.schedule. It starts no thread; Z's thread.spawn does. Calling it before
// App.create() or after the App is gone stops the program.
@thread(main)
export function schedule(work: @thread(main) async () => void): void {
  const tasks = scheduling.get();
  tasks.schedule(work);
}

// The App App.create() made, for as long as it lives: animate() and
// zapp/window's calls reach it through this.
const opening = Once<AppLink>();

@thread(main)
class AppLink {
  app: Weak<App>;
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

// zapp/window's calls, on the App App.create() made; while it's being dropped
// they do nothing.
@thread(main)
function openNamedLive(name: String, key: String): boolean {
  match (liveApp()) {
    some(app) => {
      let live = app;
      return live.openName(in name, in key);
    }
    none => return false;
  }
}

@thread(main)
function closeNamedLive(name: String, key: String): void {
  match (liveApp()) {
    some(app) => app.closeName(in name, in key);
    none => {}
  }
}

@thread(main)
function allWindowsLive(): Array<OpenWindow> {
  match (liveApp()) {
    some(app) => return app.openWindows();
    none => return Array<OpenWindow>();
  }
}

// Tracked: whether the app is in front, the one the keyboard goes to. False
// before App.create().
@thread(main)
export function appActive(): boolean {
  match (liveApp()) {
    some(app) => return app.isActive();
    none => return false;
  }
}

// What started the app, for one that then starts otherwise, as without a window
// when the user logged in. Ask in main(), after App.create() and before run().
@thread(main)
export function startedBy(): StartedBy {
  match (liveApp()) {
    some(app) => return app.startedBy();
    none => return StartedBy.user;
  }
}

// zapp.json's app.version, like "1.2.0", for an About page and the like. "" when
// the app has none, and in one that zapp didn't build.
@thread(main)
export function appVersion(): String {
  return platform().appVersion();
}

// Tracked: the corner of a card and the like, App.theme's or else the
// platform's own, for a component's box: `radius: cornerRadius()`.
@thread(main)
export function cornerRadius(): f32 {
  match (liveApp()) {
    some(app) => return app.corner();
    none => return 0;
  }
}

// Has the screen reader say `message`, if the user has one on: for something
// that shows up away from where they are, as a toast does.
@thread(main)
export function announce(message: String): void {
  match (liveApp()) {
    some(app) => app.announceNext(in message);
    none => {}
  }
}

// Tracked: the system's light or dark look. Light before App.create().
@thread(main)
export function appearance(): Appearance {
  match (liveApp()) {
    some(app) => return app.currentAppearance();
    none => return Appearance.light;
  }
}

@thread(main)
internal class UserLocale {
  languages: Signal<Array<String>>;
  region: Signal<String>;
}

// English for a system that names no language, as pages have it.
function spoken(locale: Locale): Locale {
  if (locale.languages.length > 0) return locale;
  return Locale({ languages: Array<String>("en"), region: copy locale.region });
}

function sameTexts(in a: Array<String>, in b: Array<String>): boolean {
  if (a.length != b.length) return false;
  let index: usize = 0;
  while (index < a.length) {
    if (a[index] != b[index]) return false;
    index = index + 1;
  }
  return true;
}

// Tracked: the user's languages, best first, named as in a page's
// navigator.languages: "fr-CA", "en-US". Never empty: "en" when the system
// has none.
@thread(main)
export function languages(): Array<String> {
  match (liveApp()) {
    some(app) => {
      let live = app;
      const locale = live.userLocale();
      return locale.languages.get();
    }
    none => return Array<String>("en");
  }
}

// Tracked: the region the user set, whose ways of writing dates and numbers
// they expect, whatever the language: "CA". "" when the system has none.
@thread(main)
export function region(): String {
  match (liveApp()) {
    some(app) => {
      let live = app;
      const locale = live.userLocale();
      return locale.region.get();
    }
    none => return "";
  }
}

@thread(main)
function openAtLoginLive(): Signal<boolean> {
  match (liveApp()) {
    some(app) => {
      let live = app;
      return live.openAtLogin();
    }
    none => return signal(false);
  }
}

@thread(main)
function allScreensLive(): Array<Screen> {
  match (liveApp()) {
    some(app) => return app.currentScreens();
    none => return Array<Screen>();
  }
}

@thread(main)
function systemChanged(in link: Weak<App>): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => app.systemChanged();
    failure(error) => {}
  }
}

@thread(main)
function chooseLoginApp(in link: Weak<App>, on: boolean): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => app.chooseLogin(on);
    failure(error) => {}
  }
}

@thread(main)
function systemSleeping(in link: Weak<App>): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => app.sleeping();
    failure(error) => {}
  }
}

@thread(main)
function systemWoke(in link: Weak<App>): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => app.woke();
    failure(error) => {}
  }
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

// How the app behaves for the whole run, given to App.create. What the app
// is (its id, name and URL schemes) is zapp.json's, as the system reads it
// from the bundle.
export struct AppOptions {
  // Quit when the last window closes, if onQuitRequest agrees. With false the
  // app keeps running with no windows, as many macOS apps do, until quit();
  // onReopen hears the Dock icon.
  quitsWithLastWindow: boolean = true;
}

// A key that runs onPress whichever app is in front, given to
// App.globalShortcuts; then Zapp settles. `title` says what it does, as
// "Bring Notes forward": Linux's desktops show it when they ask the user to
// allow the key, and show the key alone without one. macOS and Windows don't ask.
export struct GlobalShortcut {
  shortcut: Shortcut;
  title: String = "";
  onPress: @thread(main) () => void;
}

export struct GlobalShortcutError {
  message: String;
}

@thread(main)
export class App {
  private rt: Runtime;
  private trees: Array<WindowTree>;     // the open windows
  private named: Array<NamedWindow>;    // what openWindow can open
  private windowsChanged: Signal<u64>;  // set as windows open, close and take focus, for allWindows()
  private code: i32;
  private host: Host;
  private menuSet: boolean;
  private lifetime: Option<OnceLifetime<Runtime>>;   // set when this app published rt
  private later: SettleLater;                        // rt's scheduler
  private flushing: boolean;                         // a settle is running effects
  private redrawing: boolean;                        // or drawing the Canvases its layout resized
  private tasks: AppTasks;
  private tasksLifetime: Option<OnceLifetime<AppTasks>>;   // set when this app published tasks
  private openLifetime: Option<OnceLifetime<AppLink>>;   // set when this app published itself
  private windowLifetime: Option<OnceLifetime<Windowing>>;   // and its window calls
  private quitsWithLastWindow: boolean;
  private urlHandler: Option<@thread(main) (url: String) => void>;
  private waitingURLs: Array<String>;   // asked for before there was a handler
  private fileHandler: Option<@thread(main) (path: String) => void>;
  private waitingFiles: Array<String>;   // these too
  private reopenHandler: Option<@thread(main) (visibleWindows: boolean) => void>;
  private clickHandler: Option<@thread(main) (click: NotificationClick) => void>;
  private waitingClicks: Array<NotificationClick>;   // clicked before there was a handler
  private trayState: Option<TrayState>;
  private dockOwner: Option<Owner>;        // the Dock's effects
  private dockBar: DockBar;                // and the bar it shows
  private askingToQuit: boolean;           // a quit is waiting on the app's and the windows' answers
  private quitRequest: Option<@thread(main) async () => boolean>;
  private quitHandler: Option<@thread(main) () => void>;
  private lastAgreed: boolean;             // all agreed to the last window closing and the app quitting with it
  private gone: boolean;                   // the system ends the app now
  private argumentsHandler: Option<@thread(main) (arguments: Array<String>, folder: String) => void>;
  private waitingArguments: Array<Given>;   // given before there was a handler
  private globals: Array<GlobalShortcut>;  // the last globalShortcuts, by the host's index
  private active: Signal<boolean>;         // the app is in front, for appActive()
  private look: Signal<Appearance>;        // for appearance()
  private displays: Signal<Array<Screen>>; // for zapp/screen's allScreens()
  private contrast: Signal<boolean>;       // the user asked for more contrast, for the theme
  private theming: Option<Theming>;        // theme()'s
  private themeOwner: Option<Owner>;       // its memo and effect
  private crashLifetime: Option<OnceLifetime<Crashes>>;
  private created: i64;                    // when, for a trace
  private screenLifetime: Option<OnceLifetime<Screening>>;   // set when this app published its screens
  private updateLifetime: Option<OnceLifetime<Updating>>;    // and its updates
  private settings: Option<SavedValues>;                     // setting()'s
  private noted: Option<SavedValues>;                        // what the app remembers by itself
  private placements: Option<Signal<Array<Placement>>>;      // of it, the windows'
  private recent: Option<Signal<Array<String>>>;             // and zapp/files' list
  private recentLifetime: Option<OnceLifetime<Recents>>;     // its functions'
  private settingsLifetime: Option<OnceLifetime<SavedValues>>;
  private locale: Option<UserLocale>;                        // languages()'s and region()'s, once the app asks
  private login: Option<Signal<boolean>>;                    // openAtLogin()'s, once the app asks for it
  private loginOwner: Option<Owner>;                         // what tells the system
  private loginLifetime: Option<OnceLifetime<Login>>;
  private hearsSleep: boolean;   // the host has been asked to say so
  private sleepHandler: Option<@thread(main) () => void>;
  private wakeHandler: Option<@thread(main) () => void>;

  private constructor(rt: Runtime, host: Host, later: SettleLater, options: AppOptions) {
    this.rt = rt;
    this.trees = Array<WindowTree>();
    this.named = Array<NamedWindow>();
    this.windowsChanged = rt.signal<u64>(0);
    this.code = 0;
    this.host = host;
    this.menuSet = false;
    this.lifetime = Option.none;
    this.later = later;
    this.flushing = false;
    this.redrawing = false;
    this.tasks = new AppTasks();
    this.tasksLifetime = Option.none;
    this.openLifetime = Option.none;
    this.windowLifetime = Option.none;
    this.quitsWithLastWindow = options.quitsWithLastWindow;
    this.urlHandler = Option.none;
    this.waitingURLs = Array<String>();
    this.fileHandler = Option.none;
    this.waitingFiles = Array<String>();
    this.reopenHandler = Option.none;
    this.clickHandler = Option.none;
    this.waitingClicks = Array<NotificationClick>();
    this.trayState = Option.none;
    this.dockOwner = Option.none;
    this.dockBar = new DockBar({ percent: -1 });
    this.askingToQuit = false;
    this.quitRequest = Option.none;
    this.quitHandler = Option.none;
    this.lastAgreed = false;
    this.gone = false;
    this.argumentsHandler = Option.none;
    this.waitingArguments = Array<Given>();
    this.globals = Array<GlobalShortcut>();
    this.active = rt.signal(this.host.isActive());
    this.look = rt.signal(this.host.appearance());
    this.displays = rt.signal(this.host.screens());
    this.contrast = rt.signal(this.host.highContrast());
    this.theming = Option.none;
    this.themeOwner = Option.none;
    this.crashLifetime = Option.none;
    this.created = 0;
    this.screenLifetime = Option.none;
    this.updateLifetime = Option.none;
    this.settings = Option.none;
    this.noted = Option.none;
    this.placements = Option.none;
    this.recent = Option.none;
    this.recentLifetime = Option.none;
    this.settingsLifetime = Option.none;
    this.locale = Option.none;
    this.login = Option.none;
    this.loginOwner = Option.none;
    this.loginLifetime = Option.none;
    this.hearsSleep = false;
    this.sleepHandler = Option.none;
    this.wakeHandler = Option.none;
  }

  // The platform's application and a runtime. Zapp flushes it after each
  // callback it dispatches, then lays out the windows; a write made anywhere
  // else, such as a task resolving an asyncValue, is flushed after the current
  // event. The runtime is the one signal() and the rest use until this App is
  // gone. Call it once: a second call stops the program.
  static function create(options: AppOptions = AppOptions({})): App {
    startTrace(platform().appName());
    const created = began();
    const host = platformHost();   // a copy that only hands over what it was given ends in here
    const watching = watchApp();
    let app = App.publishing(host, options);
    app.crashLifetime = Option.some(watching);
    app.created = created;
    return app;
  }

  // An app on `host` with a runtime of its own: tests pass one that records,
  // and may make many.
  internal static function withHost(host: Host, options: AppOptions = AppOptions({})): App {
    const later = new SettleLater();
    let app = new App(new Runtime(RuntimeOptions({ scheduler: SettleScheduler({ later: copy later }) })), host, later, options);
    later.app = Option.some(weak app);
    const opens = weak app;
    const files = weak app;
    const reopens = weak app;
    const clicks = weak app;
    const quits = weak app;
    const ends = weak app;
    const gives = weak app;
    app.host.listenApp(
      move (in url: String): void => openedApp(in opens, url),
      move (in path: String): void => openedFileApp(in files, path),
      move (visibleWindows: boolean): void => reopenedApp(in reopens, visibleWindows),
      move (in click: NotificationClick): void => clickedApp(in clicks, click),
      move (answer: @thread(main) (agreed: boolean) => void): void => systemQuitting(in quits, answer),
      move (): void => endingApp(in ends, true),
      move (in arguments: Array<String>, in folder: String): boolean => givenApp(in gives, in arguments, in folder)
    );
    const changes = weak app;
    app.host.listenSystem(move (): void => systemChanged(in changes));
    const saves = weak app;
    app.settings = Option.some(new SavedValues(app.rt, app.host.settingsFolder(), "settings.json", move (): void => saveSoonApp(in saves)));
    const notes = weak app;
    let noted = new SavedValues(app.rt, app.host.stateFolder(), "windows.json", move (): void => saveSoonApp(in notes));
    app.placements = Option.some(noted.signal("windows", Array<Placement>()));
    app.recent = Option.some(noted.signal("recentFiles", Array<String>()));
    app.noted = Option.some(noted);
    return app;
  }

  // An app on `host` whose runtime signal() and the rest use, and whose
  // tasks schedule() uses. Once per process.
  internal static function publishing(host: Host, options: AppOptions = AppOptions({})): App {
    let app = App.withHost(host, options);
    const shared = app.rt;
    app.lifetime = Option.some(published.initialize(move shared));
    const tasks = app.tasks;
    app.tasksLifetime = Option.some(scheduling.initialize(move tasks));
    const link = new AppLink({ app: weak app });
    app.openLifetime = Option.some(opening.initialize(move link));
    const windows = new Windowing({
      open: move (name: String, key: String): boolean => openNamedLive(name, key),
      close: move (name: String, key: String): void => closeNamedLive(name, key),
      all: move (): Array<OpenWindow> => allWindowsLive(),
    });
    app.windowLifetime = Option.some(publishWindowing(windows));
    const screens = new Screening({ all: move (): Array<Screen> => allScreensLive() });
    app.screenLifetime = Option.some(publishScreening(screens));
    const asks = weak app;
    const leaves = weak app;
    const updates = new Updating({
      found: Option.none,
      version: "",
      folder: "",
      exe: "",
      shown: app.rt.signal(""),
      progress: app.rt.signal(Option<f64>.none),
      busy: false,
      askToQuit: move (done: @thread(main) (agreed: boolean) => void): void => updateQuitting(in asks, done),
      leave: move (): void => stopApp(in leaves),
    });
    app.updateLifetime = Option.some(publishUpdating(updates));
    app.loginLifetime = Option.some(publishLogin(new Login({
      signal: (): Signal<boolean> => openAtLoginLive(),
    })));
    const settings = app.settings;
    match (settings) {
      some(values) => {
        app.settingsLifetime = Option.some(saving.initialize(values));
      }
      none => {}
    }
    const recent = app.recent;
    match (recent) {
      some(paths) => {
        paths.update((in all: Array<String>): Array<String> => remaining(in all));
        const opens = weak app;
        const notes = weak app;
        const forgets = weak app;
        app.recentLifetime = Option.some(publishRecents(new Recents({
          paths: paths,
          open: move (in path: String): void => openedFileApp(in opens, path),
          note: move (in path: String): void => noteRecentApp(in notes, path),
          forget: move (in all: Array<String>): void => forgetRecentApp(in forgets, all),
        })));
      }
      none => {}
    }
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
  function schedule(work: @thread(main) async () => void): void {
    this.tasks.schedule(work);
  }

  // Runs `run`, then animates what its writes change on screen when they
  // show, as `animation` says: views that move or resize as the layout
  // changes go a step at each display refresh, what Show or Each adds grows
  // in and what they take away shrinks out, and a box's opacity fades.
  // Everything else shows at once, as do all changes with Reduce Motion on
  // or in a hidden window. Writes that change nothing animate nothing later.
  // In a watch or an effect, `run`'s writes wait for the next settle, which
  // animates them; the one going on keeps its own animation.
  function animate(in run: @thread(main) () => void, animation: Animation): void {
    this.animateNext(animation);
    run();
    this.animatedNext();
  }

  // The next settle animates as `animation` says...
  internal function animateNext(animation: Animation): void {
    let later = this.later;
    later.animation = Option.some(animation);
    this.rt.holdWrites();
  }

  // ...if writes since are waiting for it.
  internal function animatedNext(): void {
    this.rt.releaseWrites();
    let later = this.later;
    if (!later.owed) later.animation = Option.none;
  }

  function open(inout this, window: Window): void {
    this.openAs(window, "", "", false);
  }

  // The windows zapp/window's openWindow can open, and the windowOpen grant
  // those of them it lists; the last call wins.
  function windows(inout this, named: Array<NamedWindow>): void {
    this.named = named;
  }

  // openWindow: false when no NamedWindow has that name.
  internal function openName(inout this, in name: String, in key: String): boolean {
    let found = Option<NamedWindow>.none;
    for (const named of this.named) {
      if (named.name == name) {
        found = Option.some(copy named);
        break;
      }
    }
    match (found) {
      some(named) => {
        for (const tree of this.trees) {
          if (tree.name == name && (named.single || (key != "" && tree.key == key))) {
            platform().focusWindow(tree.native.number());
            return true;
          }
        }
        const make = named.window;
        this.openAs(make(copy key), copy name, copy key, named.savePlacement);
        return true;
      }
      none => return false;
    }
  }

  // closeWindow: every window open by `name`, or only the one with `key`.
  internal function closeName(in name: String, in key: String): void {
    for (const tree of this.trees) {
      if (tree.name == name && (key == "" || tree.key == key)) platform().closeWindow(tree.native.number());
    }
  }

  // allWindows: read in an effect, it re-runs as windows open, close and
  // take focus.
  internal function openWindows(): Array<OpenWindow> {
    this.windowsChanged.get();
    let all = Array<OpenWindow>();
    for (const tree of this.trees) {
      let ref = new WindowRef();
      ref.bind(tree);
      all.push(OpenWindow({ name: copy tree.name, key: copy tree.key, focused: tree.native.state().focused, screen: tree.native.screen(), ref: ref }));
    }
    return all;
  }

  internal function windowsMoved(): void {
    this.windowsChanged.set(this.windowsChanged.peek() + 1);
  }

  private function openAs(inout this, window: Window, name: String, key: String, savesPlacement: boolean): void {
    let spec = specOf(in window);
    let zooms = false;
    match (savesPlacement ? this.placementOf(in name) : Option<Placement>.none) {
      some(last) => {
        zooms = this.placeAgain(in last, in window, inout spec, key != "" || this.isOpen(in name));
      }
      none => {}
    }
    const native = this.host.openWindow(in spec);
    let tree = mountWindow(this, this.rt, window, native);
    tree.name = name;
    tree.key = key;
    tree.holding = this.flushing;   // an effect opens it
    this.trees.push(tree);
    this.windowsMoved();
    this.settle();    // effects run at a flush: the title, props, and layout
    if (zooms && !tree.native.state().zoomed) tree.native.setZoomed(true);
    tree.show();
    if (!savesPlacement) return;
    const at = spec.position ?? Position({ x: 0, y: 0 });
    const opened = Placement({ name: copy tree.name, x: f64(at.x), y: f64(at.y), width: f64(spec.width), height: f64(spec.height), zoomed: false });
    tree.placement = Option.some(placementNow(tree, in opened));
    const places = weak this;
    tree.placementMoved = Option.some(@thread(main) move (moved: WindowTree): void => placedApp(in places, moved));
  }

  private function isOpen(in name: String): boolean {
    for (const tree of this.trees) {
      if (tree.name == name) return true;
    }
    return false;
  }

  private function placementOf(in name: String): Option<Placement> {
    match (this.placements) {
      some(all) => {
        const saved = all.peek();
        for (const each of saved) {
          if (each.name == name) return Option.some(copy each);
        }
      }
      none => {}
    }
    return Option.none;
  }

  // Has `window` open as `last` says, its own signals too. Answers whether it
  // opens zoomed. `sizeOnly`, the platform places it, as with other windows.
  private function placeAgain(in last: Placement, in window: Window, inout spec: WindowSpec, sizeOnly: boolean): boolean {
    const screens = this.host.screens();
    let size = window.resizable ? Size({ width: math.toF32(last.width), height: math.toF32(last.height) }) : Size({ width: spec.width, height: spec.height });
    const places = !sizeOnly && this.host.placesWindows();
    if (places) {
      const at = reachable(Position({ x: math.toF32(last.x), y: math.toF32(last.y) }), size, in screens);
      const corner = Position({ x: at.x, y: at.y });
      size = Size({ width: at.width, height: at.height });
      spec.position = Option.some(corner);
      match (in window.position) {
        some(signal) => signal.set(corner);
        none => {}
      }
    } else if (screens.length > 0) size = fitted(size, screens[0].visibleFrame);
    if (window.resizable) {
      size = within(size, Size({ width: window.minWidth, height: window.minHeight }), Size({ width: window.maxWidth, height: window.maxHeight }));
      spec.width = size.width;
      spec.height = size.height;
      match (in window.size) {
        some(signal) => signal.set(size);
        none => {}
      }
    }
    if (sizeOnly) return false;
    match (in window.zoomed) {
      some(signal) => signal.set(last.zoomed);
      none => {}
    }
    return last.zoomed;
  }

  internal function noteRecent(in path: String): void {
    this.host.addRecentFile(in path);
  }

  internal function forgetRecent(in paths: Array<String>): void {
    this.host.forgetRecentFiles(in paths);
  }

  // Saves where a window is now, if that's another place or size than it had.
  internal function placed(tree: WindowTree): void {
    match (in tree.placement) {
      some(last) => {
        const now = placementNow(tree, in last);
        if (samePlacement(in now, in last)) return;
        let moved = tree;
        moved.placement = Option.some(copy now);
        match (this.placements) {
          some(all) => all.update(move (in saved: Array<Placement>): Array<Placement> => withPlacement(in saved, copy now));
          none => {}
        }
      }
      none => {}
    }
  }

  // Gives the app its own colors, corner and font, as Theme says, instead of
  // the platform's: in the windows and the tray made after it, so call it
  // before those. `read` may read signals, and the colors follow them.
  //
  //   app.theme(() => Theme({ accent: brand(), cornerRadius: 12 }));
  //
  // The platform's own controls keep their look, in the theme's accent. On
  // macOS only primary buttons, sliders and segmented controls take it: AppKit
  // gives an app no other way.
  function theme(inout this, read: @thread(main) () => Theme): void {
    match (this.themeOwner) {
      some(owner) => owner.dispose();
      none => {}
    }
    const rt = this.rt;
    const contrast = this.contrast;
    const made = new MadeTheme({ theming: Option.none });
    const accents = weak this;
    this.themeOwner = Option.some(rt.root(move (): void => {
      const theming = new Theming({ chosen: rt.memo<Theme>(read), contrast: contrast, tints: false });
      let into = made;
      into.theming = Option.some(theming);
      rt.effect(move (): void => accentApp(in accents, theming));
    }));
    this.theming = made.theming;
    this.settle();
  }

  // The accent again when the theme, light or dark, or the contrast changes.
  internal function setAccent(inout this, theming: Theming): void {
    this.look.get();
    const accent = theming.accent();
    let live = theming;
    live.tints = !this.host.setAccent(in accent);
  }

  internal function controlLook(): ControlLook {
    return new ControlLook({ theming: this.theming, contrast: this.contrast, corner: this.host.cornerRadius() });
  }

  internal function announceNext(in message: String): void {
    this.host.announce(in message);
  }

  internal function corner(): f32 {
    const look = this.controlLook();
    return look.cornerRadius();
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
    this.trayState = Option.some(makeTray(native, this.rt, tray, this.controlLook(), move (): void => settleApp(in settles), move (): void => quitApp(in quits)));
    this.settle();
  }

  // Sets the app's icon in the Dock, or in the taskbar or dock of Windows and
  // Linux, as Dock says; the last call wins.
  function dock(inout this, dock: Dock): void {
    match (this.dockOwner) {
      some(owner) => owner.dispose();
      none => {}
    }
    const settles = weak this;
    const quits = weak this;
    this.host.setDockMenu(in dock.menu, move (): void => settleApp(in settles), move (): void => quitApp(in quits));
    if (!hasBadge(in dock)) this.host.setDockBadge("");   // a badge an earlier Dock set
    match (dock.progress) {
      some(read) => {}
      none => this.progressDock(this.dockBar, -1);
    }
    // One effect for both, so the badge is set again after each show: macOS
    // clears it when the icon comes back.
    let effects = Array<@thread(main) () => void throws NotReady>();
    effects.push(dockEffect(weak this, dock.shown, dock.badge));
    match (dock.progress) {
      some(read) => {
        const shows = weak this;
        const bar = this.dockBar;
        effects.push(move (): void => {
          const done = percentOf(try read());
          dockProgressApp(in shows, bar, done);
        });
      }
      none => {}
    }
    const reads = weak this;
    effects.push(move (): void => dockMenuApp(in reads));
    const running = new DockEffects({ items: effects });
    const rt = this.rt;
    this.dockOwner = Option.some(this.rt.root(move (): void => {
      for (const effect of running.items) {
        rt.effect(effect);
      }
    }));
    this.settle();
  }

  // Registers keys that work whichever app is in front, such as one that
  // brings the app forward from anywhere. The last call wins; an empty array
  // removes them. Only native code can register them: no page grant reaches
  // this. The system refuses a key this app already registered, as when the
  // array names one twice, Windows one another app has, and a Linux desktop
  // without global shortcuts all of them: the rest still work, and this throws
  // naming the first.
  function globalShortcuts(inout this, shortcuts: Array<GlobalShortcut>): void throws GlobalShortcutError {
    let keys = Array<Shortcut>();
    let titles = Array<String>();
    for (const each of shortcuts) {
      keys.push(copy each.shortcut);
      titles.push(copy each.title);
    }
    this.globals = shortcuts;
    const presses = weak this;
    const refused = this.host.setGlobalShortcuts(in keys, in titles, move (index: usize): void => globalPressedApp(in presses, index));
    if (refused.length > 0) {
      throw GlobalShortcutError({ message: `The system refused the global shortcut ${shortcutText(in keys[refused[0]])}. This app already registered it, as when the array names it twice, another app has it on Windows, or a Linux desktop has no global shortcuts for this app. The rest work.` });
    }
  }

  internal function globalPressed(index: usize): void {
    if (index >= this.globals.length) return;
    const run = this.globals[index].onPress;
    const from = began();
    run();
    handled("global shortcut", from);
    this.settle();
  }

  internal function showDock(shown: boolean): void {
    this.host.setDockShown(shown);
  }

  internal function badgeDock(in label: String): void {
    this.host.setDockBadge(in label);
  }

  internal function progressDock(bar: DockBar, percent: i32): void {
    let shown = bar;
    if (shown.shows(percent)) this.host.setDockProgress(percent);
  }

  internal function readDockMenu(): void {
    this.host.refreshDockMenu();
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

  // Calls `handle` with the full path of each file the app is asked to open:
  // one of zapp.json's app.fileTypes the user opens, or any file they open
  // with this app, at launch or while it runs. Several at once come one by
  // one. Files that come before there is a handler wait for one. The last
  // call wins; the app settles after each file.
  function onOpenFile(inout this, handle: @thread(main) (path: String) => void): void {
    const waiting = copy this.waitingFiles;
    this.waitingFiles = Array<String>();
    for (const path of waiting) {
      handle(copy path);
      this.settle();   // so the next one sees what this one wrote
    }
    this.fileHandler = Option.some(handle);
  }

  // Calls `handle` with what the app was started with, as
  // `notes --new "Shopping list"` in a terminal, and with the full path of the
  // folder that was in, for a path that isn't full. At launch, and when it's
  // started again while it runs, which gives the running app the arguments and
  // comes to the front. Links and files alone go to onOpenURL and onOpenFile;
  // with anything else among them they're all here. Arguments that come before
  // there is a handler wait for one. Zapp's own, as for a log-in, aren't among
  // them. The last call wins; the app settles after.
  // macOS drops what `open --args` gives an app that runs.
  function onArguments(inout this, handle: @thread(main) (arguments: Array<String>, folder: String) => void): void {
    const waiting = copy this.waitingArguments;
    this.waitingArguments = Array<Given>();
    for (const given of waiting) {
      handle(copy given.arguments, copy given.folder);
      this.settle();   // so the next one sees what this one wrote
    }
    this.argumentsHandler = Option.some(handle);
  }

  // Asks `handle` before the app quits, and before any window's onCloseRequest:
  // for quit(), restart(), an update, the Dock's Quit, logging out, and the last
  // window closing where that quits the app, which then stays open meanwhile.
  // False keeps the app running, and that window open. The last call wins. What
  // the system ends without asking doesn't ask here either.
  function onQuitRequest(inout this, handle: @thread(main) async () => boolean): void {
    this.quitRequest = Option.some(handle);
  }

  // Calls `handle` once everything has agreed, as the last thing the app does:
  // what follows App.run() doesn't run when macOS quits the app, nor on Linux
  // after restart(). The last call wins. It isn't async: there's nothing left to
  // wait in. An update calls it before it replaces the app, as the new version
  // starts while this one is still there; if that one doesn't start, this one
  // goes on. An app that's stopped, or that crashes, doesn't call it.
  function onQuit(inout this, handle: @thread(main) () => void): void {
    this.quitHandler = Option.some(handle);
  }

  // Calls `handle` when the user asks for the running app again: its Dock
  // icon, or launching it a second time, which comes here rather than
  // starting another copy. `visibleWindows` is whether any of its
  // windows show; with none, an app that keeps running without windows
  // usually opens one. The last call wins; the app settles after.
  function onReopen(inout this, handle: @thread(main) (visibleWindows: boolean) => void): void {
    this.reopenHandler = Option.some(handle);
  }

  // Calls `handle` with what the user did with each of the app's
  // notifications (zapp/notification's notify): its id, the button pressed
  // ("" for the notification itself) and any text typed. A click on one while
  // the app isn't running starts it, and that click waits for a handler like
  // any that comes before one, so set it before run(). The last call wins;
  // the app settles after each click.
  function onNotificationClick(inout this, handle: @thread(main) (click: NotificationClick) => void): void {
    const waiting = copy this.waitingClicks;
    this.waitingClicks = Array<NotificationClick>();
    for (const click of waiting) {
      handle(copy click);
      this.settle();   // so the next one sees what this one wrote
    }
    this.clickHandler = Option.some(handle);
  }

  // Calls `handle` before the computer sleeps, as to pause a sync or close a
  // connection. The last call wins; the app settles after.
  function onSleep(inout this, handle: @thread(main) () => void): void {
    this.sleepHandler = Option.some(handle);
    this.listenSleep();
  }

  // Calls `handle` after the computer wakes from sleep. The last call wins;
  // the app settles after.
  function onWake(inout this, handle: @thread(main) () => void): void {
    this.wakeHandler = Option.some(handle);
    this.listenSleep();
  }

  private function listenSleep(inout this): void {
    if (this.hearsSleep) return;
    this.hearsSleep = true;
    const app = this;
    const sleeps = weak app;
    const wakes = weak app;
    this.host.listenSleep(move (): void => systemSleeping(in sleeps), move (): void => systemWoke(in wakes));
  }

  // Reads the system's state again, and sets what changed.
  internal function systemChanged(): void {
    let changed = false;
    const active = this.host.isActive();
    if (active != this.active.peek()) {
      this.active.set(active);
      changed = true;
    }
    const look = this.host.appearance();
    if (look != this.look.peek()) {
      this.look.set(look);
      changed = true;
    }
    const contrast = this.host.highContrast();
    if (contrast != this.contrast.peek()) {
      this.contrast.set(contrast);
      changed = true;
    }
    const screens = this.host.screens();
    const shown = this.displays.peek();
    if (!sameScreens(in screens, in shown)) {
      this.displays.set(screens);
      changed = true;
    }
    match (this.locale) {
      some(locale) => {
        const now = spoken(this.host.locale());
        const before = locale.languages.peek();
        if (!sameTexts(in now.languages, in before)) {
          locale.languages.set(copy now.languages);
          changed = true;
        }
        if (now.region != locale.region.peek()) {
          locale.region.set(copy now.region);
          changed = true;
        }
      }
      none => {}
    }
    match (this.login) {
      some(login) => {
        match (this.host.opensAtLogin()) {
          some(opens) => {
            if (opens != login.peek()) {
              login.set(opens);
              changed = true;
            }
          }
          none => {}
        }
      }
      none => {}
    }
    if (changed) this.settle();
  }

  internal function userLocale(inout this): UserLocale {
    match (this.locale) {
      some(locale) => return locale;
      none => {}
    }
    const now = spoken(this.host.locale());
    const locale = new UserLocale({ languages: this.rt.signal(copy now.languages), region: this.rt.signal(copy now.region) });
    this.locale = Option.some(locale);
    return locale;
  }

  // openAtLogin()'s signal, and the effect that tells the system what it's set
  // to. The system may refuse, so it's then set to what the system says.
  internal function openAtLogin(inout this): Signal<boolean> {
    match (this.login) {
      some(login) => return login;
      none => {}
    }
    const login = this.rt.signal(this.host.opensAtLogin() ?? false);
    this.login = Option.some(login);
    const rt = this.rt;
    const tells = weak this;
    this.loginOwner = Option.some(rt.root(move (): void => rt.effect(move (): void => chooseLoginApp(in tells, login.get()))));
    return login;
  }

  internal function chooseLogin(on: boolean): void {
    match (this.host.opensAtLogin()) {
      some(opens) => {
        if (opens == on) return;
        this.host.setOpensAtLogin(on);
        match (this.login) {
          some(login) => login.set(this.host.opensAtLogin() ?? on);
          none => {}
        }
      }
      none => {
        if (on) console.log("While developing, the system won't open the app when you log in. It opens a built one.");
      }
    }
  }

  internal function startedBy(): StartedBy {
    return this.host.startedBy();
  }

  internal function given(inout this, in arguments: Array<String>, in folder: String): boolean {
    const handler = this.argumentsHandler;
    match (handler) {
      some(handle) => {
        const from = began();
        handle(copy arguments, copy folder);
        handled("onArguments", from);
        this.settle();
        return true;
      }
      none => {
        this.waitingArguments.push(Given({ arguments: copy arguments, folder: copy folder }));
        return false;
      }
    }
  }

  internal function sleeping(): void {
    const handler = this.sleepHandler;
    match (handler) {
      some(handle) => {
        const from = began();
        handle();
        handled("onSleep", from);
        this.settle();
      }
      none => {}
    }
  }

  internal function woke(): void {
    const handler = this.wakeHandler;
    match (handler) {
      some(handle) => {
        const from = began();
        handle();
        handled("onWake", from);
        this.settle();
      }
      none => {}
    }
  }

  internal function isActive(): boolean {
    return this.active.get();
  }

  internal function currentAppearance(): Appearance {
    return this.look.get();
  }

  internal function currentScreens(): Array<Screen> {
    return this.displays.get();
  }

  internal function opened(inout this, in url: String): void {
    const handler = this.urlHandler;
    match (handler) {
      some(handle) => {
        const from = began();
        handle(copy url);
        handled("onOpenURL", from);
        this.settle();
      }
      none => {
        this.waitingURLs.push(copy url);
      }
    }
  }

  internal function openedFile(inout this, in path: String): void {
    const handler = this.fileHandler;
    match (handler) {
      some(handle) => {
        const from = began();
        handle(copy path);
        handled("onOpenFile", from);
        this.settle();
      }
      none => {
        this.waitingFiles.push(copy path);
      }
    }
  }

  internal function clicked(inout this, in click: NotificationClick): void {
    const handler = this.clickHandler;
    match (handler) {
      some(handle) => {
        const from = began();
        handle(copy click);
        handled("onNotificationClick", from);
        this.settle();
      }
      none => {
        this.waitingClicks.push(copy click);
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
        const from = began();
        handle(visibleWindows);
        handled("onReopen", from);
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
  // running), quit() or restart(); returns the quit code. After a restart() on
  // Linux it doesn't return: the new app runs in this one's process.
  function run(inout this): i32 {
    if (!this.menuSet) this.menu(defaultMenu());
    this.settle();
    handled("start", this.created);
    this.host.run();
    return this.code;
  }

  // Asks onQuitRequest first, then each window's onCloseRequest, in the order
  // they opened, waiting for each answer: the first no keeps the app running,
  // with every window open. A quit while they're still answering does nothing.
  function quit(inout this, code: i32): void {
    const ends = weak this;
    this.askToQuit(move (agreed: boolean): void => {
      if (agreed) endApp(in ends, code, false);
    });
  }

  // Quits as quit() does, and opens the app again: for a setting that's read
  // only as the app starts. What the app was started with, such as a file,
  // isn't passed on. On macOS it takes an app from zapp: a bare program, as
  // `z run` starts, goes on.
  function restart(inout this): void {
    const ends = weak this;
    this.askToQuit(move (agreed: boolean): void => {
      if (agreed) endApp(in ends, 0, true);
    });
  }

  internal function end(inout this, code: i32, restarts: boolean): void {
    this.ending(false);
    this.code = code;
    if (!restarts) {
      this.host.stop();
      return;
    }
    if comptime (!build.release) {
      // A copy of its own would lose the dev server's address and the terminal.
      if (inZappDev()) {
        this.code = STARTS_AGAIN;
        this.host.stop();
        return;
      }
    }
    this.host.restart();
  }

  // The app's last work.
  internal function ending(inout this, gone: boolean): void {
    this.gone = gone;
    const handler = this.quitHandler;
    match (handler) {
      some(run) => run();
      none => {}
    }
    this.settle();
    this.save();
  }

  // Ends run() without asking: an update has, and replaced the app.
  internal function leave(): void {
    this.host.stop();
  }

  // Whether closing `tree` quits the app and so has to wait for its answer. Then
  // it's closed once that and the window's own are a yes.
  internal function closesLast(inout this, tree: WindowTree): boolean {
    if (!this.quitsWithLastWindow || this.trees.length != 1) return false;
    match (in this.quitRequest) {
      some(asks) => {}
      none => return false;
    }
    const closes = weak this;
    const closing = weak tree;
    this.askToQuit(move (agreed: boolean): void => {
      if (agreed) closeLastApp(in closes, in closing);
    });
    return true;
  }

  internal function closeLast(inout this, in closing: Weak<WindowTree>): void {
    const upgraded = attempt closing.upgrade();
    match (upgraded) {
      success(tree) => {
        this.lastAgreed = this.trees.length == 1;   // the app may have opened one as it was asked
        tree.native.destroy();
      }
      failure(error) => {   // closed meanwhile
        if (this.trees.length == 0) this.end(0, false);
      }
    }
  }

  // Asks the app, then the open windows, and calls `done` with whether they all
  // agreed.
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
    const request = this.quitRequest;
    this.tasks.schedule(async move (): void => {
      let agreed = true;
      match (request) {
        some(ask) => agreed = await ask();
        none => {}
      }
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
          if (agreed) {
            live.settle();   // what a window wrote as it agreed
            live.save();
          }
        }
        failure(error) => {}
      }
      done(agreed);
    });
  }

  internal function save(): void {
    match (this.settings) {
      some(values) => {
        let live = values;
        live.save();
      }
      none => {}
    }
    match (this.noted) {
      some(values) => {
        let live = values;
        live.save();
      }
      none => {}
    }
  }

  // Has the host settle after the current event; SettleLater calls it.
  internal function settleLater(): void {
    const later = this.later;
    this.host.later(move (): void => later.fire());
  }

  // Applies queued signal writes, runs effects, and lays out every window. An
  // effect that hides a window can have the desktop call back here at once: the
  // settle it's in applies those writes too, and lays out when its effects are
  // through, not a panel that's half closed.
  internal function settle(): void {
    if (this.flushing) return;
    let app = this;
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
    app.flushing = true;
    const effects = began();
    this.runEffects();
    worked("effects", effects);
    app.flushing = false;
    let index: usize = 0;
    while (index < this.trees.length) {
      let tree = this.trees[index];
      const layout = began();
      tree.arrange();
      if (layout != 0) {
        const which = tree.name == "" ? `layout of window ${index + 1}` : `layout of ${tree.name}`;
        worked(in which, layout);
      }
      const pages = began();
      tree.send();
      worked("signals to the page", pages);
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
    this.redraw();
  }

  // Draws the Canvases layout gave another size, so they show with it. An app
  // whose `draw` sizes its own canvas anew each time goes on in a later settle.
  private function redraw(): void {
    let resized = false;
    const all = this.settling();
    for (const tree of all) {
      let told = tree;
      resized = told.resized || resized;
      told.resized = false;
    }
    if (!resized) return;
    if (this.redrawing) {
      this.settleLater();
      return;
    }
    let app = this;
    app.redrawing = true;
    this.settle();
    app.redrawing = false;
  }

  // Runs the effects, and then those that what the windows reported meanwhile
  // makes stale: a size the platform didn't allow. An app that undoes that each
  // time goes on in a later settle.
  private function runEffects(): void {
    let reported = true;
    let rounds = 0;
    while (reported && rounds < 10) {
      const before = this.settling();
      for (const tree of before) {
        let waits = tree;
        waits.holding = true;
      }
      this.rt.flush();
      reported = false;
      const after = this.settling();   // an effect may open or close one
      for (const tree of after) {
        let told = tree;
        reported = told.letGo() || reported;
      }
      rounds = rounds + 1;
    }
  }

  // The windows' views, and the tray panel's.
  private function settling(): Array<WindowTree> {
    let all = copy this.trees;
    match (this.panelTree()) {
      some(tree) => all.push(tree);
      none => {}
    }
    return all;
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
    this.windowsMoved();
    const agreed = this.lastAgreed;
    this.lastAgreed = false;
    if (this.gone || this.trees.length > 0 || !this.quitsWithLastWindow) return;
    if (agreed) this.end(0, false);
    else this.quit(0);
  }
}

// What the app was started with, and in which folder.
struct Given {
  arguments: Array<String>;
  folder: String;
}

// The App's scheduled work. Its TaskScope goes with the last reference to it,
// the App's or schedule()'s, and dropping it cancels the work still running and
// waits for it to stop.
@thread(main)
class AppTasks {
  tasks: TaskScope;

  constructor() {
    this.tasks = new TaskScope();
  }

  function schedule(work: @thread(main) async () => void): void {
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

// The exit code by which `zapp dev` starts the app again (dev.ts has it too).
const STARTS_AGAIN: i32 = 75;

function inZappDev(): boolean {
  match (attempt process.environment("ZAPP_DEV_FOLDER")) {
    success(folder) => {
      match (in folder) {
        some(path) => return true;
        none => return false;
      }
    }
    failure(problem) => return false;
  }
}

@thread(main)
function endApp(in link: Weak<App>, code: i32, restarts: boolean): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      live.end(code, restarts);
    }
    failure(error) => {}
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

@thread(main)
function stopApp(in link: Weak<App>): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      live.leave();
    }
    failure(error) => {}
  }
}

// Saves in half a second, with what changes until then.
@thread(main)
function saveSoonApp(in link: Weak<App>): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      const saves = weak app;
      app.schedule(async move (): void => {
        await delay(500);
        const upgraded = attempt saves.upgrade();
        match (upgraded) {
          success(live) => live.save();
          failure(error) => {}
        }
      });
    }
    failure(error) => {}
  }
}

// The app agreed, and now it ends. When it's the system that ends it, `gone`,
// macOS still closes the windows, which then ask nothing and quit nothing.
@thread(main)
function endingApp(in link: Weak<App>, gone: boolean): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      live.ending(gone);
    }
    failure(error) => {}
  }
}

@thread(main)
function givenApp(in link: Weak<App>, in arguments: Array<String>, in folder: String): boolean {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      return live.given(in arguments, in folder);
    }
    failure(error) => return false;
  }
}

@thread(main)
function closesLastApp(in link: Weak<App>, closing: WindowTree): boolean {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      return live.closesLast(closing);
    }
    failure(error) => return false;
  }
}

@thread(main)
function closeLastApp(in link: Weak<App>, in closing: Weak<WindowTree>): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      live.closeLast(in closing);
    }
    failure(error) => {}
  }
}

// An update asks as quitting does. The new version starts beside this one, so
// this one's last work is done before.
@thread(main)
function updateQuitting(in link: Weak<App>, answer: @thread(main) (agreed: boolean) => void): void {
  const ends = copy link;
  systemQuitting(in link, move (agreed: boolean): void => {
    if (agreed) endingApp(in ends, false);   // a new version that doesn't start leaves this one running
    answer(agreed);
  });
}

// The system asking the app to quit: `answer` hears whether the app and every
// window agree, once they all have.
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
function openedFileApp(in link: Weak<App>, in path: String): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      live.openedFile(in path);
    }
    failure(error) => {}
  }
}

@thread(main)
function clickedApp(in link: Weak<App>, in click: NotificationClick): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      live.clicked(in click);
    }
    failure(error) => {}
  }
}

// What App.theme's owner makes, out of it.
@thread(main)
class MadeTheme {
  theming: Option<Theming>;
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
function dockEffect(link: Weak<App>, shown: Option<@thread(main) () => boolean throws NotReady>, badge: Option<@thread(main) () => String throws NotReady>): @thread(main) () => void throws NotReady {
  return move (): void => {
    match (in shown) {
      some(read) => {
        const value = try read();
        dockShownApp(in link, value);
      }
      none => {}
    }
    match (in badge) {
      some(read) => {
        const label = try read();
        dockBadgeApp(in link, label);
      }
      none => {}
    }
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
function dockProgressApp(in link: Weak<App>, bar: DockBar, percent: i32): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => app.progressDock(bar, percent);
    failure(error) => {}
  }
}

// The bar on the app's icon, 0 to 100, or -1 for none. Apart from the App, whose
// dock() is still running when the first percent comes.
@thread(main)
class DockBar {
  percent: i32;

  // Whether that's a change: a download says how far it is far more often.
  function shows(inout this, percent: i32): boolean {
    if (percent == this.percent) return false;
    this.percent = percent;
    return true;
  }
}

// What a Dock's `progress` gives as the host takes it: 0 to 100, or -1 for no bar.
function percentOf(done: Option<f64>): i32 {
  return match (done) {
    some(part) => part >= 1 ? 100 : part > 0 ? i32(math.floor(part * 100)) : 0;   // not a number is 0
    none => -1;
  };
}

@thread(main)
function accentApp(in link: Weak<App>, theming: Theming): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      live.setAccent(theming);
    }
    failure(error) => {}
  }
}

@thread(main)
function dockMenuApp(in link: Weak<App>): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => app.readDockMenu();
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
function globalPressedApp(in link: Weak<App>, index: usize): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => app.globalPressed(index);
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
function closedApp(in link: Weak<App>, closing: WindowTree): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => {
      let live = app;
      live.closed(closing);
    }
    failure(error) => {}
  }
}

@thread(main)
function noteRecentApp(in link: Weak<App>, in path: String): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => app.noteRecent(in path);
    failure(error) => {}
  }
}

@thread(main)
function forgetRecentApp(in link: Weak<App>, in paths: Array<String>): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => app.forgetRecent(in paths);
    failure(error) => {}
  }
}

@thread(main)
function placedApp(in link: Weak<App>, tree: WindowTree): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => app.placed(tree);
    failure(error) => {}
  }
}

@thread(main)
function windowsMovedApp(in link: Weak<App>): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(app) => app.windowsMoved();
    failure(error) => {}
  }
}

// Where the window is, which was `last` before: minimized or in full screen
// it's still that, and zoomed it keeps the place and size it goes back to.
@thread(main)
function placementNow(tree: WindowTree, in last: Placement): Placement {
  const state = tree.native.state();
  let now = copy last;
  if (state.fullscreen || state.minimized) return now;
  now.zoomed = state.zoomed;
  if (state.zoomed) return now;
  const at = tree.native.position();
  const size = tree.native.contentSize();
  now.x = f64(at.x);
  now.y = f64(at.y);
  now.width = f64(size.width);
  now.height = f64(size.height);
  return now;
}

// Mounts `window` into its native window, not yet shown.
@thread(main)
function mountWindow(app: App, rt: Runtime, window: Window, native: NativeWindow): WindowTree {
  const settles = weak app;
  const quits = weak app;
  let tree = WindowTree.create(native, rt, move (): void => settleApp(in settles), move (): void => quitApp(in quits));
  tree.wear(app.controlLook());
  tree.mountContent(in window.content);
  let sidebarOpen = Option<Signal<boolean>>.none;
  match (in window.sidebar) {
    some(pane) => {
      tree.mountWindowPane(WindowPane.sidebar, in pane.header, in pane.children, withAttributes(pane.style, Attributes({ gap: pane.gap, padding: pane.padding, alignX: pane.alignX, alignY: pane.alignY })), pane.contextMenu);
      tree.bindPaneLimits(WindowPane.sidebar, pane.minWidth, pane.maxWidth, pane.resizable, pane.collapsible);
      tree.bindPaneHighlight(WindowPane.sidebar, pane.dividerHighlight);
      sidebarOpen = pane.open;
    }
    none => {}
  }
  let inspectorOpen = Option<Signal<boolean>>.none;
  match (in window.inspector) {
    some(pane) => {
      tree.mountWindowPane(WindowPane.inspector, in pane.header, in pane.children, withAttributes(pane.style, Attributes({ gap: pane.gap, padding: pane.padding, alignX: pane.alignX, alignY: pane.alignY })), pane.contextMenu);
      tree.bindPaneLimits(WindowPane.inspector, pane.minWidth, pane.maxWidth, pane.resizable, pane.collapsible);
      tree.bindPaneHighlight(WindowPane.inspector, pane.dividerHighlight);
      inspectorOpen = pane.open;
    }
    none => {}
  }
  match (in window.toolbar) {
    some(toolbar) => tree.mountToolbar(in toolbar);
    none => {}
  }
  match (in window.menu) {
    some(menu) => tree.native.setMenuBar(in menu, tree.settle, tree.quit);
    none => {}
  }
  mountShortcuts(inout tree, in window.shortcuts);
  match (in window.closable) {
    some(enabled) => tree.bindButton(WindowButton.close, enabled);
    none => {}
  }
  match (in window.minimizable) {
    some(enabled) => tree.bindButton(WindowButton.minimize, enabled);
    none => {}
  }
  match (in window.zoomable) {
    some(enabled) => tree.bindButton(WindowButton.zoom, enabled);
    none => {}
  }
  match (in window.alwaysOnTop) {
    some(on) => tree.bindAlwaysOnTop(on);
    none => {}
  }
  match (in window.background) {
    some(background) => tree.bindBackground(background);
    none => {}
  }
  match (in window.clickThrough) {
    some(on) => tree.bindClickThrough(on);
    none => {}
  }
  tree.bindTitle(window.title);
  const limits = Size({ width: window.maxWidth, height: window.maxHeight });
  const least = Size({ width: window.minWidth, height: window.minHeight });
  const { fullscreen, minimized, zoomed, focused, size, position, ref, onCloseRequest, onClosed } = move window;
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
  match (position) {
    some(signal) => tree.bindPosition(signal);
    none => {}
  }
  tree.bindPanes(sidebarOpen, inspectorOpen);
  const closes = weak app;
  tree.listen(move (closing: WindowTree): void => closedApp(in closes, closing), onCloseRequest, onClosed);
  const lasts = weak app;
  tree.lastClose = Option.some(move (closing: WindowTree): boolean => closesLastApp(in lasts, closing));
  const focuses = weak app;
  tree.focusMoved = Option.some(move (): void => windowsMovedApp(in focuses));
  tree.start();
  return tree;
}

// Gives the window its shortcuts: a press runs one that's enabled, then settles.
@thread(main)
function mountShortcuts(inout tree: WindowTree, in shortcuts: Array<WindowShortcut>): void {
  if (shortcuts.length == 0) return;
  let keys = Array<Shortcut>();
  for (const each of shortcuts) {
    keys.push(copy each.shortcut);
  }
  const all = copy shortcuts;
  const settle = tree.settle;
  tree.native.setShortcuts(in keys, move (index: usize): Option<@thread(main) () => void> => {
    match (in all[index].enabled) {
      some(enabled) => {
        if (!enabled()) return Option.none;
      }
      none => {}
    }
    const run = all[index].onPress;
    const settles = settle;
    return Option.some(move (): void => {
      run();
      settles();
    });
  });
}

@thread(main)
function hasView(in view: Option<View>): boolean {
  match (in view) {
    some(given) => return true;
    none => return false;
  }
}

// What the platform makes `window`'s native window from.
@thread(main)
internal function specOf(in window: Window): WindowSpec {
  const hidden = match (window.titleBar) {
    standard => false;
    hidden => true;
    none => true;
  };
  const none = match (window.titleBar) {
    none => true;
    standard => false;
    hidden => false;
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
    noTitleBar: none,
    hasBackground: match (in window.background) {
      some(background) => true;
      none => false;
    },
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
    sidebarHeader: match (in window.sidebar) {
      some(pane) => hasView(in pane.header);
      none => false;
    },
    inspectorHeader: match (in window.inspector) {
      some(pane) => hasView(in pane.header);
      none => false;
    },
    position: match (in window.position) {
      some(signal) => Option.some(signal.peek());
      none => Option<Position>.none;
    },
  });
}
