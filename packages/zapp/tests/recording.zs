// A Host for tests: it records what core code asks of the platform, one line
// per call, and lets a test act as the user (press, edit, submit, resize,
// close, change the window's state). Nothing here touches AppKit.

import math from "std/math";
import { thread } from "std/thread";
import { Frame, Insets, Measure, Position, Proposal, Size } from "layout";
import { BridgeSession } from "../src/bridge.zs";
import { Cookie, CookieAnswer, CookieStep } from "../src/cookies.zs";
import { Accent, Animation, Appearance, Box, ButtonKind, CalendarDate, CanvasStep, Color, ControlSize, Curve, Font, Host, ImageScaling, ImageSource, Interaction, KeyPress, Locale, Matrix, MenuPlace, NativeTray, NativeWindow, Outline, PageAction, PageFind, PageMatches, PageSpec, Paint, PaneLimits, PathPart, CanvasPicture, PointerEvent, PointerMove, PointerStep, PopoverEdge, PressableRole, RowChange, RowColumn, RowSelection, RowSpan, Screen, ScriptAnswer, Shadow, StartedBy, TextAlign, TextMetrics, TextStyle, ToolbarGroup, ToolbarKind, ToolbarSlot, TrayPanelHost, TreePlace, ViewId, WindowBackground, WindowButton, WindowPane, WindowSpec, WindowState, Rgb } from "../src/host.zs";
import { iconName } from "../src/macos/icons.zs";
import { NotificationClick } from "../src/platform.zs";
import { Menu, MenuItem, Shortcut, shortcutText } from "../src/menu.zs";
import { Covered } from "../src/titlebar.zs";

// The calls in order. A host and its windows share one.
export class Log {
  lines: Array<String>;

  function add(inout this, line: String): void {
    this.lines.push(line);
  }

  // The lines since the last take or clear, joined with newlines.
  function take(inout this): String {
    let joined = "";
    let index: usize = 0;
    while (index < this.lines.length) {
      joined = index == 0 ? `${this.lines[index]}` : `${joined}\n${this.lines[index]}`;
      index = index + 1;
    }
    this.lines = Array<String>();
    return joined;
  }

  // Like take, keeping only the lines that start with one of `prefixes`.
  function takeStarting(inout this, in prefixes: Array<String>): String {
    let joined = "";
    let index: usize = 0;
    while (index < this.lines.length) {
      let kept = false;
      let prefix: usize = 0;
      while (prefix < prefixes.length) {
        if (this.lines[index].startsWith(prefixes[prefix])) kept = true;
        prefix = prefix + 1;
      }
      if (kept) joined = joined == "" ? `${this.lines[index]}` : `${joined}\n${this.lines[index]}`;
      index = index + 1;
    }
    this.lines = Array<String>();
    return joined;
  }

  function clear(inout this): void {
    this.lines = Array<String>();
  }
}

// What later() queued; RecordingHost.runLater runs it.
@thread(main)
export class Later {
  runs: Array<@thread(main) () => void>;

  function add(inout this, run: @thread(main) () => void): void {
    this.runs.push(run);
  }

  function take(inout this): Array<@thread(main) () => void> {
    const taken = copy this.runs;
    this.runs = Array<@thread(main) () => void>();
    return taken;
  }
}

@thread(main)
export class RecordingHost implements Host {
  log: Log;
  windows: Array<RecordingWindow>;   // in the order opened
  queued: Later;
  app: AppHooks;   // what listenApp gave it
  trays: Array<RecordingTray>;       // in the order added
  system: SystemHooks;               // what listenSystem and listenSleep gave it, and what it answers
  private dockTitles: Array<@thread(main) () => String>;

  constructor(log: Log) {
    this.log = log;
    this.windows = Array<RecordingWindow>();
    this.queued = new Later({ runs: Array<@thread(main) () => void>() });
    this.app = new AppHooks({ opened: Option.none, openedFile: Option.none, reopened: Option.none, clicked: Option.none, quitting: Option.none, ending: Option.none, given: Option.none, globalPressed: Option.none });
    this.trays = Array<RecordingTray>();
    this.dockTitles = Array<@thread(main) () => String>();
    this.system = new SystemHooks({
      changed: Option.none,
      sleeping: Option.none,
      woke: Option.none,
      active: true,
      look: Appearance.light,
      contrast: false,
      appAccent: true,
      displays: Array<Screen>(testScreen(1, "Built-in", 0, 0, 1440, 900, true)),
      folder: "",
      locale: Locale({ languages: Array<String>("en-US"), region: "US" }),
      opensAtLogin: Option.some(false),
      refusesLogin: false,
      startedBy: StartedBy.user,
    });
  }

  // As the app coming to the front or leaving it.
  function activate(active: boolean): void {
    let system = this.system;
    system.active = active;
    this.systemChanged();
  }

  // As the user turning the system's contrast setting on or off.
  function changeContrast(more: boolean): void {
    let system = this.system;
    system.contrast = more;
    this.systemChanged();
  }

  // As the user switching between light and dark.
  function changeAppearance(look: Appearance): void {
    let system = this.system;
    system.look = look;
    this.systemChanged();
  }

  // As the user changing their languages or region.
  function changeLocale(locale: Locale): void {
    let system = this.system;
    system.locale = locale;
    this.systemChanged();
  }

  // As a display being connected, removed or rearranged.
  function changeScreens(displays: Array<Screen>): void {
    let system = this.system;
    system.displays = displays;
    this.systemChanged();
  }

  // As the computer going to sleep, or waking.
  function sleep(): void {
    const sleeping = this.system.sleeping;
    match (sleeping) {
      some(run) => run();
      none => {}
    }
  }

  function wake(): void {
    const woke = this.system.woke;
    match (woke) {
      some(run) => run();
      none => {}
    }
  }

  private function systemChanged(): void {
    const changed = this.system.changed;
    match (changed) {
      some(run) => run();
      none => {}
    }
  }

  // As the system asking the app to open `url`.
  function openURL(in url: String): void {
    const hooks = this.app;
    const opened = hooks.opened;
    match (opened) {
      some(open) => open(in url);
      none => {}
    }
  }

  // As the user opening the file at `path` with the app.
  function openFile(in path: String): void {
    const hooks = this.app;
    const opened = hooks.openedFile;
    match (opened) {
      some(open) => open(in path);
      none => {}
    }
  }

  // As the Dock's Quit: logs "terminate true" or "terminate false" once
  // the app answers.
  function systemQuit(): void {
    const hooks = this.app;
    const quitting = hooks.quitting;
    const log = this.log;
    match (quitting) {
      some(asks) => asks(move (agreed: boolean): void => {
        let lines = log;
        lines.add(`terminate ${agreed}`);
      });
      none => log.add("terminate true");
    }
  }

  // As the system ending the app, which has agreed or wasn't asked.
  function systemEnds(): void {
    const hooks = this.app;
    const ending = hooks.ending;
    match (ending) {
      some(run) => run();
      none => {}
    }
  }

  // As the user starting the app with `arguments` in `folder`: whether it took them.
  function start(in arguments: Array<String>, in folder: String): boolean {
    const hooks = this.app;
    const given = hooks.given;
    match (given) {
      some(run) => return run(in arguments, in folder);
      none => return false;
    }
  }

  // As the user pressing global shortcut `index`, from any app.
  function pressGlobal(index: usize): void {
    const hooks = this.app;
    const pressed = hooks.globalPressed;
    match (pressed) {
      some(press) => press(index);
      none => {}
    }
  }

  // As the user clicking one of the app's notifications, or a button on it.
  function clickNotification(in click: NotificationClick): void {
    const hooks = this.app;
    const clicked = hooks.clicked;
    match (clicked) {
      some(handle) => handle(in click);
      none => {}
    }
  }

  // As the user clicking the app's Dock icon.
  function reopen(visibleWindows: boolean): void {
    const hooks = this.app;
    const reopened = hooks.reopened;
    match (reopened) {
      some(reopen) => reopen(visibleWindows);
      none => {}
    }
  }

  // Runs what later() queued, in order, as the run loop would after the
  // current event. Not logged: a request is made for most writes.
  function runLater(): void {
    let queued = this.queued;
    const runs = queued.take();
    let index: usize = 0;
    while (index < runs.length) {
      const run = runs[index];
      run();
      index = index + 1;
    }
  }

  function setMenuBar(inout this, in menu: Menu, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    this.log.add(`menu bar, ${menu.items.length} menus`);
  }

  function openWindow(inout this, in spec: WindowSpec): NativeWindow {
    const sidebar = spec.sidebar ? `, sidebar ${f64(spec.sidebarWidth)}` : "";
    const inspector = spec.inspector ? `, inspector ${f64(spec.inspectorWidth)}` : "";
    const bar = spec.noTitleBar ? ", no title bar" : "";
    const headers = `${spec.sidebarHeader ? ", sidebar header" : ""}${spec.inspectorHeader ? ", inspector header" : ""}`;
    const panes = `${sidebar}${inspector}${headers}${bar}`;
    this.log.add(`open ${i32(spec.width)}x${i32(spec.height)}${panes}${spec.hasBackground ? ", own background" : ""}`);
    let window = new RecordingWindow(this.log, spec.width, spec.height);
    match (in spec.position) {
      some(at) => {
        this.log.add(`at ${i32(at.x)},${i32(at.y)}`);
        window.drag(at.x, at.y);
      }
      none => {}
    }
    this.windows.push(window);
    return window;
  }

  function addFont(in path: String): void {
    let log = this.log;
    log.add(`font ${path}`);
  }

  function run(): void {
    let log = this.log;
    log.add("run");
  }

  function stop(): void {
    let log = this.log;
    log.add("stop");
  }

  function restart(inout this): void {
    let log = this.log;
    log.add("restart");
  }

  function later(run: @thread(main) () => void): void {
    let queued = this.queued;
    queued.add(run);
  }

  function listenApp(inout this, opened: @thread(main) (in url: String) => void, openedFile: @thread(main) (in path: String) => void, reopened: @thread(main) (visibleWindows: boolean) => void, clicked: @thread(main) (in click: NotificationClick) => void, quitting: @thread(main) (answer: @thread(main) (agreed: boolean) => void) => void, ending: @thread(main) () => void, given: @thread(main) (in arguments: Array<String>, in folder: String) => boolean): void {
    let hooks = this.app;
    hooks.opened = Option.some(opened);
    hooks.openedFile = Option.some(openedFile);
    hooks.reopened = Option.some(reopened);
    hooks.clicked = Option.some(clicked);
    hooks.quitting = Option.some(quitting);
    hooks.ending = Option.some(ending);
    hooks.given = Option.some(given);
  }

  function addTray(inout this, clicked: @thread(main) (secondary: boolean) => void): NativeTray {
    this.log.add("tray added");
    const tray = new RecordingTray(this.log, clicked);
    this.trays.push(tray);
    return tray;
  }

  function setDockShown(shown: boolean): void {
    let log = this.log;
    log.add(`dock shown ${shown}`);
  }

  function setDockBadge(in label: String): void {
    let log = this.log;
    log.add(`dock badge "${label}"`);
  }

  function setDockProgress(percent: i32): void {
    let log = this.log;
    log.add(`dock progress ${percent}`);
  }

  function addRecentFile(in path: String): void {
    let log = this.log;
    log.add(`recent ${path}`);
  }

  function forgetRecentFiles(in paths: Array<String>): void {
    let log = this.log;
    log.add(`forget ${paths.length} recent`);
  }

  function setDockMenu(inout this, in menu: Option<Menu>, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    let titles = Array<@thread(main) () => String>();
    match (in menu) {
      some(items) => {
        this.log.add(`dock menu, ${items.items.length} items`);
        for (const item of items.items) {
          match (in item) {
            item(entry) => titles.push(entry.title);
            _ => {}
          }
        }
      }
      none => this.log.add("dock menu, none");
    }
    this.dockTitles = titles;
  }

  // Reads the titles, as a system that keeps the menu does.
  function refreshDockMenu(): void {
    let log = this.log;
    let index: usize = 0;
    while (index < this.dockTitles.length) {
      const title = this.dockTitles[index];
      log.add(`dock item "${title()}"`);
      index = index + 1;
    }
  }

  // Refuses a key the list already named, as macOS refuses a key the app
  // already registered.
  function listenSystem(inout this, changed: @thread(main) () => void): void {
    let system = this.system;
    system.changed = Option.some(changed);
  }

  function listenSleep(inout this, sleeping: @thread(main) () => void, woke: @thread(main) () => void): void {
    this.log.add("listen sleep");
    let system = this.system;
    system.sleeping = Option.some(sleeping);
    system.woke = Option.some(woke);
  }

  function isActive(): boolean {
    return this.system.active;
  }

  function appearance(): Appearance {
    return this.system.look;
  }

  function placesWindows(): boolean {
    return true;
  }

  function opensAtLogin(): Option<boolean> {
    return this.system.opensAtLogin;
  }

  function setOpensAtLogin(on: boolean): void {
    let system = this.system;
    let log = this.log;
    log.add(on && system.refusesLogin ? "login settings" : `login ${on}`);
    if (!system.refusesLogin) system.opensAtLogin = Option.some(on);
  }

  function startedBy(): StartedBy {
    return this.system.startedBy;
  }

  function settingsFolder(): String {
    return copy this.system.folder;
  }

  function stateFolder(): String {
    return copy this.system.folder;
  }

  function locale(): Locale {
    return copy this.system.locale;
  }

  function highContrast(): boolean {
    return this.system.contrast;
  }

  function cornerRadius(): f32 {
    return 7;
  }

  function announce(in message: String): void {
    let log = this.log;
    log.add(`announce ${message}`);
  }

  function setAccent(inout this, in accent: Option<Accent>): boolean {
    const line = match (in accent) {
      some(own) => `accent ${parts(own.color.light)} under ${parts(own.on.light)}, dark ${parts(own.color.dark)} under ${parts(own.on.dark)}`;
      none => "accent the user's";
    };
    this.log.add(line);
    return this.system.appAccent;
  }

  function screens(): Array<Screen> {
    return copy this.system.displays;
  }

  function setGlobalShortcuts(inout this, in shortcuts: Array<Shortcut>, in titles: Array<String>, pressed: @thread(main) (index: usize) => void): Array<usize> {
    let hooks = this.app;
    hooks.globalPressed = Option.some(pressed);
    let names = Array<String>();
    let refused = Array<usize>();
    let line = "";
    let index: usize = 0;
    while (index < shortcuts.length) {
      const name = shortcutText(in shortcuts[index]);
      for (const earlier of names) {
        if (earlier == name) {
          refused.push(index);
          break;
        }
      }
      names.push(copy name);
      const shown = titles[index] == "" ? name : `${name} "${titles[index]}"`;
      line = line == "" ? shown : `${line}, ${shown}`;
      index = index + 1;
    }
    this.log.add(`global shortcuts [${line}]`);
    return refused;
  }
}

// The app's icon in the menu bar, as core code sets it. Its panel is a
// RecordingWindow whose view 1 is the icon.
@thread(main)
export class RecordingTray implements NativeTray {
  private log: Log;
  private clicked: @thread(main) (secondary: boolean) => void;
  private menuOnAnyClick: boolean;
  window: Option<RecordingWindow>;

  constructor(log: Log, clicked: @thread(main) (secondary: boolean) => void) {
    this.log = log;
    this.clicked = clicked;
    this.menuOnAnyClick = false;
    this.window = Option.none;
  }

  // As the user clicking the icon; a secondary click is a right-click.
  function click(secondary: boolean): void {
    if (this.menuOnAnyClick) {
      this.openMenu();
      return;
    }
    const run = this.clicked;
    run(secondary);
  }

  function setIcon(in icon: ImageSource): void {
    let log = this.log;
    match (in icon) {
      file(path) => log.add(`tray icon file ${path}`);
      _ => log.add(`tray icon ${iconShown(in icon)}`);
    }
  }

  function setTitle(in title: String): void {
    let log = this.log;
    log.add(`tray title "${title}"`);
  }

  function setTooltip(in tooltip: String): void {
    let log = this.log;
    log.add(`tray tooltip "${tooltip}"`);
  }

  function setVisible(visible: boolean): void {
    let log = this.log;
    log.add(`tray visible ${visible}`);
  }

  function setMenu(inout this, in menu: Menu, onAnyClick: boolean, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    this.menuOnAnyClick = onAnyClick;
    const opens = onAnyClick ? "on any click" : "on request";
    this.log.add(`tray menu, ${menu.items.length} items, ${opens}`);
  }

  function openMenu(): void {
    let log = this.log;
    log.add("tray menu opens");
  }

  function panel(inout this): TrayPanelHost {
    let made = new RecordingWindow(this.log, 0, 0);
    const anchor = made.addAnchor();
    this.window = Option.some(made);
    this.log.add("tray panel window");
    return TrayPanelHost({ window: made, anchor: anchor });
  }

  function remove(inout this): void {
    this.log.add("tray removed");
  }
}

@thread(main)
class SystemHooks {
  changed: Option<@thread(main) () => void>;
  sleeping: Option<@thread(main) () => void>;
  woke: Option<@thread(main) () => void>;
  active: boolean;
  look: Appearance;
  contrast: boolean;
  appAccent: boolean;   // the controls take the app's accent by themselves
  displays: Array<Screen>;
  folder: String;       // where the app keeps its files; "" for nowhere
  locale: Locale;
  opensAtLogin: Option<boolean>;   // none for an app in development
  refusesLogin: boolean;           // the user turned it off in the system's settings
  startedBy: StartedBy;
}

// A display for tests: its visible frame leaves 25 points at the top for a
// menu bar.
export function testScreen(id: u32, name: String, x: f32, y: f32, width: f32, height: f32, primary: boolean): Screen {
  return Screen({
    id: id,
    name: name,
    frame: Frame({ x: x, y: y, width: width, height: height }),
    visibleFrame: Frame({ x: x, y: y + 25, width: width, height: height - 25 }),
    scale: 2,
    primary: primary,
  });
}

@thread(main)
class AppHooks {
  opened: Option<@thread(main) (in url: String) => void>;
  openedFile: Option<@thread(main) (in path: String) => void>;
  reopened: Option<@thread(main) (visibleWindows: boolean) => void>;
  clicked: Option<@thread(main) (in click: NotificationClick) => void>;
  quitting: Option<@thread(main) (answer: @thread(main) (agreed: boolean) => void) => void>;
  ending: Option<@thread(main) () => void>;
  given: Option<@thread(main) (in arguments: Array<String>, in folder: String) => boolean>;
  globalPressed: Option<@thread(main) (index: usize) => void>;
}

// A callback core code gave the window: what fires it, and for which view
// (its ViewId's index; 0 for the window's own).
struct Hook {
  event: String;    // "press", "submit", "resize", "close", "change", "dismiss", "closing", or "ended"
  view: usize;
  run: @thread(main) () => void;
}

// A page's setPageLoads.
@thread(main)
class PageLoads {
  view: usize;
  loaded: @thread(main) () => void;
  failed: @thread(main) (in reason: String) => void;
}

struct PressHook {
  view: usize;
  run: @thread(main) (state: Interaction) => void;
}

struct PointerHook {
  view: usize;
  run: @thread(main) (step: PointerStep) => void;
}

struct HoverHook {
  view: usize;
  run: @thread(main) (how: PointerMove, event: PointerEvent) => void;
}

struct DropHook {
  view: usize;
  over: @thread(main) (over: boolean) => void;
  dropped: @thread(main) (paths: Array<String>) => void;
}

struct EditHook {
  view: usize;
  run: @thread(main) (in text: String) => void;
}

struct ToggleHook {
  view: usize;
  run: @thread(main) (checked: boolean) => void;
}

struct SlideHook {
  view: usize;
  run: @thread(main) (value: f64) => void;
}

struct ChoiceHook {
  view: usize;
  run: @thread(main) (index: usize) => void;
}

struct DateHook {
  view: usize;
  run: @thread(main) (in date: CalendarDate) => void;
}

struct KeyHook {
  view: usize;
  run: @thread(main) (in press: KeyPress) => boolean;
}

// What setToolbar gave the window.
struct ToolbarHooks {
  pressed: @thread(main) (index: usize) => void;
  edited: @thread(main) (index: usize, in text: String) => void;
  submitted: @thread(main) (index: usize) => void;
}

struct ListHook {
  view: usize;
  rowHeight: f32;
  columns: Array<RowColumn>;
  pressed: @thread(main) (column: usize) => void;
  row: @thread(main) (index: usize, column: usize, container: ViewId) => void;
  resized: @thread(main) (container: ViewId) => void;
  removed: @thread(main) (container: ViewId) => void;
  selected: @thread(main) (in rows: Array<RowSpan>) => void;
  opened: Option<@thread(main) (index: usize) => void>;
  moved: Option<@thread(main) (index: usize, to: usize) => void>;
  isTitle: Option<@thread(main) (index: usize) => boolean>;
}

// What the window shows, by ViewId: a class, so calls that aren't inout can
// change it.
class Shown {
  texts: Array<String>;
  sizes: Array<Size>;
  parents: Array<usize>;     // by view; the content's is itself
  removed: Array<boolean>;   // by view
  offsets: Array<f32>;       // by view: a scroll's
  across: Array<usize>;      // the scrolls that go sideways
  bar: f32;                  // what a scroll bar takes of a scroll's width; 0 where it's over the content
  past: f32;                 // how far past its edge a scroll that bounces is
  contents: Array<usize>;    // by view: a scroll's content view
  options: Array<String>;    // by view: a choice's, joined with ", "
  cut: Array<usize>;         // the texts with one line, which take less than their width
  covered: Covered;          // what the window's buttons are over of each pane
  state: WindowState;
  focus: Option<usize>;      // the view with keyboard focus
  search: Option<usize>;     // or the toolbar's search field, by its slot
  cookies: Array<Cookie>;
  found: Option<@thread(main) (found: PageMatches) => void>;   // who waits for a find
  position: Position;           // the window's top-left corner
  screen: u32;               // the Screen it's on
  scale: f32;                // and that one's scale
}

// What a window's display refreshes call while views move.
@thread(main)
class Ticker {
  run: Option<@thread(main) (time: f64) => boolean>;
  covered: boolean;   // the window is, so nothing moves
}

// Every view measures 100 by 20, times the display's scale. That starts at 1,
// so frames are whole points. Pages aren't loaded, and sendPages isn't
// recorded: every settle calls it.
@thread(main)
export class RecordingWindow implements NativeWindow {
  private log: Log;
  private shown: Shown;
  private hooks: Array<Hook>;
  private pageLoads: Array<PageLoads>;
  private edits: Array<EditHook>;
  private interactions: Array<PressHook>;
  private pointers: Array<PointerHook>;
  private hovers: Array<HoverHook>;
  private drops: Array<DropHook>;
  private toggles: Array<ToggleHook>;
  private slides: Array<SlideHook>;
  private choices: Array<ChoiceHook>;
  private dates: Array<DateHook>;
  private keys: Array<KeyHook>;
  private lists: Array<ListHook>;
  private tabs: Array<usize>;     // tabs' views
  private toolbar: Option<ToolbarHooks>;
  private shortcutPressed: Option<@thread(main) (index: usize) => boolean>;
  private ticker: Ticker;
  private closing: Option<@thread(main) () => boolean>;   // listen's
  private opened: Array<MenuItem>;   // openMenu's
  private settles: Option<@thread(main) () => void>;

  constructor(log: Log, width: f32, height: f32) {
    this.log = log;
    this.shown = new Shown({
      texts: Array<String>(""),
      sizes: Array<Size>(Size({ width: width, height: height })),
      parents: Array<usize>(0),
      removed: Array<boolean>(false),
      offsets: Array<f32>(0),
      across: Array<usize>(),
      bar: 0,
      past: 0,
      contents: Array<usize>(0),
      options: Array<String>(""),
      state: WindowState({ fullscreen: false, minimized: false, zoomed: false, focused: false }),
      focus: Option.none,
      search: Option.none,
      cookies: Array<Cookie>(),
      found: Option.none,
      position: Position({ x: 0, y: 0 }),
      screen: 1,
      cut: Array<usize>(),
      covered: Covered(),
      scale: 1,
    });
    this.hooks = Array<Hook>();
    this.pageLoads = Array<PageLoads>();
    this.edits = Array<EditHook>();
    this.interactions = Array<PressHook>();
    this.pointers = Array<PointerHook>();
    this.hovers = Array<HoverHook>();
    this.drops = Array<DropHook>();
    this.toggles = Array<ToggleHook>();
    this.slides = Array<SlideHook>();
    this.choices = Array<ChoiceHook>();
    this.dates = Array<DateHook>();
    this.keys = Array<KeyHook>();
    this.lists = Array<ListHook>();
    this.tabs = Array<usize>();
    this.toolbar = Option.none;
    this.shortcutPressed = Option.none;
    this.ticker = new Ticker({ run: Option.none, covered: false });
    this.closing = Option.none;
    this.opened = Array<MenuItem>();
    this.settles = Option.none;
  }

  // The user clicking toolbar item `index`, typing `text` in it, or pressing
  // Return in it.
  // As if the window's shortcut at `index` matched a key: whether it ran.
  function pressShortcut(index: usize): boolean {
    match (in this.shortcutPressed) {
      some(pressed) => return pressed(index);
      none => return false;
    }
  }

  function pressToolbar(index: usize): void {
    match (in this.toolbar) {
      some(hooks) => {
        const run = hooks.pressed;
        run(index);
      }
      none => {}
    }
  }

  function editToolbar(index: usize, text: String): void {
    match (in this.toolbar) {
      some(hooks) => {
        const run = hooks.edited;
        run(index, in text);
      }
      none => {}
    }
  }

  function submitToolbar(index: usize): void {
    match (in this.toolbar) {
      some(hooks) => {
        const run = hooks.submitted;
        run(index);
      }
      none => {}
    }
  }

  // Acting as the user. A view is its ViewId's index, as the log shows it.
  function press(view: usize): void {
    this.fire("press", view);
  }

  // The pointer went down on a pressable, moved while it's held, or, `ended`,
  // was let go: `x` points to the right of where it went down, at `time`.
  function dragPress(view: usize, x: f32, time: f64, ended: boolean, y: f32 = 0): void {
    let index: usize = 0;
    while (index < this.pointers.length) {
      if (this.pointers[index].view == view && !this.shown.removed[view]) {
        const run = this.pointers[index].run;
        run(PointerStep({ x: x, y: y, time: time, ended: ended }));
      }
      index = index + 1;
    }
  }

  // As a page having loaded, or failing to, for `reason`.
  function loadPage(view: usize): void {
    for (const page of this.pageLoads) {
      if (page.view == view && !this.shown.removed[view]) {
        const run = page.loaded;
        run();
      }
    }
  }

  function failPage(view: usize, in reason: String): void {
    for (const page of this.pageLoads) {
      if (page.view == view && !this.shown.removed[view]) {
        const run = page.failed;
        run(in reason);
      }
    }
  }

  // As a page's web process ending: it crashed, or the system reclaimed it.
  function endProcess(view: usize): void {
    this.fire("ended", view);
  }

  // What a pressable reports: the pointer over it, the mouse down on it,
  // keyboard focus.
  function interact(view: usize, hovered: boolean, pressed: boolean, focused: boolean): void {
    let index: usize = 0;
    while (index < this.interactions.length) {
      if (this.interactions[index].view == view && !this.shown.removed[view]) {
        const run = this.interactions[index].run;
        run(Interaction({ hovered: hovered, pressed: pressed, focused: focused }));
      }
      index = index + 1;
    }
  }

  // A drag carrying files comes over a drop target (true) or leaves (false).
  function dragOver(view: usize, over: boolean): void {
    let index: usize = 0;
    while (index < this.drops.length) {
      if (this.drops[index].view == view && !this.shown.removed[view]) {
        const run = this.drops[index].over;
        run(over);
      }
      index = index + 1;
    }
  }

  // Files dropped on a drop target: it leaves, then takes them, as AppKit's does.
  function drop(view: usize, paths: Array<String>): void {
    let index: usize = 0;
    while (index < this.drops.length) {
      if (this.drops[index].view == view && !this.shown.removed[view]) {
        const leave = this.drops[index].over;
        leave(false);
        const run = this.drops[index].dropped;
        run(copy paths);
      }
      index = index + 1;
    }
  }

  function submit(view: usize): void {
    this.fire("submit", view);
  }

  function edit(view: usize, text: String): void {
    let index: usize = 0;
    while (index < this.edits.length) {
      if (this.edits[index].view == view && !this.shown.removed[view]) {
        const run = this.edits[index].run;
        run(in text);
      }
      index = index + 1;
    }
  }

  // The user turning a toggle on or off.
  function toggle(view: usize, checked: boolean): void {
    let index: usize = 0;
    while (index < this.toggles.length) {
      if (this.toggles[index].view == view && !this.shown.removed[view]) {
        const run = this.toggles[index].run;
        run(checked);
      }
      index = index + 1;
    }
  }

  // The user dragging a slider to `value`.
  function slide(view: usize, value: f64): void {
    let index: usize = 0;
    while (index < this.slides.length) {
      if (this.slides[index].view == view && !this.shown.removed[view]) {
        const run = this.slides[index].run;
        run(value);
      }
      index = index + 1;
    }
  }

  // The user picking a choice's option.
  function choose(view: usize, option: usize): void {
    let index: usize = 0;
    while (index < this.choices.length) {
      if (this.choices[index].view == view && !this.shown.removed[view]) {
        const run = this.choices[index].run;
        run(option);
      }
      index = index + 1;
    }
  }

  // The user picking a day in a date picker.
  function pick(view: usize, date: CalendarDate): void {
    let index: usize = 0;
    while (index < this.dates.length) {
      if (this.dates[index].view == view && !this.shown.removed[view]) {
        const run = this.dates[index].run;
        run(in date);
      }
      index = index + 1;
    }
  }

  // A key pressed while `view` has the keyboard: each handler from it outward,
  // until one uses it. Whether one did.
  function key(view: usize, press: KeyPress): boolean {
    let at = view;
    while (true) {
      let index: usize = 0;
      while (index < this.keys.length) {
        if (this.keys[index].view == at && !this.shown.removed[at]) {
          const run = this.keys[index].run;
          if (run(in press)) return true;
        }
        index = index + 1;
      }
      if (at == 0) return false;
      at = this.shown.parents[at];
    }
    return false;
  }

  // The list `list` puts row `index` on screen, as when it scrolls there: in
  // a new container as wide as the list and a row tall. A table does with the
  // row's cell in `column`, as wide as that. Returns the container's index.
  function showRow(list: usize, index: usize, column: usize = 0): usize {
    for (const hook of this.lists) {
      if (hook.view == list && !this.shown.removed[list]) {
        const container = this.add(ViewId({ index: list }));
        let shown = this.shown;
        const table = column < hook.columns.length;
        shown.sizes[container.index] = Size({ width: table ? hook.columns[column].width : shown.sizes[list].width, height: hook.rowHeight });
        this.record(table ? `cell ${container.index} in ${list} for ${index}, ${column}` : `row ${container.index} in ${list} for ${index}`);
        const run = hook.row;
        run(index, column, container);
        return container.index;
      }
    }
    return 0;
  }

  // The list drops the row in `container`, as when it scrolls off screen.
  function dropRow(list: usize, container: usize): void {
    for (const hook of this.lists) {
      if (hook.view == list && !this.shown.removed[list]) {
        const run = hook.removed;
        run(ViewId({ index: container }));
      }
    }
  }

  // The list makes a row's container `width` wide, as when the list resizes.
  function resizeRow(list: usize, container: usize, width: f32): void {
    let shown = this.shown;
    shown.sizes[container] = Size({ width: width, height: shown.sizes[container].height });
    for (const hook of this.lists) {
      if (hook.view == list && !this.shown.removed[list]) {
        const run = hook.resized;
        run(ViewId({ index: container }));
      }
    }
  }

  // The user selects these rows of `list`, and no others.
  function pickRows(list: usize, in rows: Array<RowSpan>): void {
    for (const hook of this.lists) {
      if (hook.view == list && !this.shown.removed[list]) {
        const run = hook.selected;
        run(in rows);
      }
    }
  }

  // The user clicks the title of a table's `column`.
  function pressColumn(table: usize, column: usize): void {
    for (const hook of this.lists) {
      if (hook.view == table && !this.shown.removed[table]) {
        const run = hook.pressed;
        run(column);
      }
    }
  }

  // The user double-clicks row `index` of `list`.
  function openRow(list: usize, index: usize): void {
    for (const hook of this.lists) {
      if (hook.view == list && !this.shown.removed[list]) {
        match (in hook.opened) {
          some(run) => run(index);
          none => {}
        }
      }
    }
  }

  // The user drags row `index` of `list` to a new place, `to` its index once
  // moved, if its rows drag.
  function moveRow(list: usize, index: usize, to: usize): void {
    for (const hook of this.lists) {
      if (hook.view == list && !this.shown.removed[list]) {
        match (in hook.moved) {
          some(run) => run(index, to);
          none => {}
        }
      }
    }
  }

  // Holds every scroll `past` its edge, as a trackpad's bounce does.
  function bounce(past: f32): void {
    let shown = this.shown;
    shown.past = past;
  }

  // Scrolls `view`, a scroll, as the user's wheel or trackpad does.
  function scroll(view: usize, y: f32): void {
    let shown = this.shown;
    shown.offsets[view] = y;
  }

  // The user closes the popover or the sheet whose content is `content`: a
  // click outside a popover, or Esc.
  function dismiss(content: usize): void {
    this.fire("dismiss", content);
  }

  // As a desktop whose scroll bars take `width` beside what they scroll.
  function showScrollBars(width: f32): void {
    let shown = this.shown;
    shown.bar = width;
  }

  // The content's new size, as when the user drags the window's edge: like
  // AppKit, it lays out and reports a change.
  function resize(width: f32, height: f32): void {
    let shown = this.shown;
    shown.sizes[0] = Size({ width: width, height: height });
    this.fire("resize", 0);
    this.fire("change", 0);
  }

  // The window went to a display with another scale, at the same size.
  function rescale(scale: f32): void {
    let shown = this.shown;
    shown.scale = scale;
    this.fire("resize", 0);
  }

  // As the user dragging the window to `x`, `y`.
  function drag(x: f32, y: f32): void {
    let shown = this.shown;
    shown.position = Position({ x: x, y: y });
    this.fire("change", 0);
  }

  // As the user moving the window onto another display.
  function moveToScreen(id: u32): void {
    let shown = this.shown;
    shown.screen = id;
    this.fire("change", 0);
  }

  function close(): void {
    this.fire("close", 0);
  }

  // Logs "destroy" and closes without asking.
  function destroy(): void {
    const log = this.log;
    log.add("destroy");
    this.fire("close", 0);
  }

  // As the close button does: closes if the window agrees, and says whether
  // it did.
  function requestClose(): boolean {
    match (in this.closing) {
      some(asks) => {
        if (!asks()) return false;
      }
      none => {}
    }
    this.fire("close", 0);
    return true;
  }

  // The user moving keyboard focus to `view`, or out of every view; the
  // window reports it as a change.
  function moveFocus(view: Option<usize>): void {
    let shown = this.shown;
    shown.focus = view;
    shown.search = Option.none;
    this.fire("change", 0);
  }

  // Keyboard focus moved to the toolbar's search field at `index`.
  function moveToSearch(index: usize): void {
    let shown = this.shown;
    shown.focus = Option.none;
    shown.search = Option.some(index);
    this.fire("change", 0);
  }

  // The window's state as the user changed it: full screen, Dock, and so on.
  function change(state: WindowState): void {
    let shown = this.shown;
    shown.state = state;
    this.fire("change", 0);
  }

  function listen(inout this, resized: @thread(main) () => void, closed: @thread(main) () => void, changed: @thread(main) () => void, closing: @thread(main) () => boolean): void {
    this.closing = Option.some(closing);
    this.hooks.push(Hook({ event: "resize", view: 0, run: resized }));
    this.hooks.push(Hook({ event: "close", view: 0, run: closed }));
    this.hooks.push(Hook({ event: "change", view: 0, run: changed }));
  }

  function number(): isize {
    return 1;
  }

  function scale(): f32 {
    return this.shown.scale;
  }

  function setTitle(in title: String): void {
    this.record(`title ${title}`);
  }

  function show(): void {
    this.record("show");
  }

  function state(): WindowState {
    return this.shown.state;
  }

  function contentSize(): Size {
    return this.shown.sizes[0];
  }

  function setContentSize(size: Size): void {
    this.record(`window size ${i32(size.width)}x${i32(size.height)}`);
    let shown = this.shown;
    shown.sizes[0] = size;
    this.fire("resize", 0);
    this.fire("change", 0);
  }

  function position(): Position {
    return this.shown.position;
  }

  function setPosition(position: Position): void {
    this.record(`window position ${i32(position.x)},${i32(position.y)}`);
    let shown = this.shown;
    shown.position = position;
    this.fire("change", 0);
  }

  function screen(): u32 {
    return this.shown.screen;
  }

  function isFocused(view: ViewId): boolean {
    match (this.shown.focus) {
      some(index) => {
        return index == view.index;
      }
      none => {
        return false;
      }
    }
  }

  // A real window reports the move after the current event; this one doesn't
  // report it.
  function setFocus(view: ViewId, focused: boolean): void {
    this.record(`focus ${view.index} ${focused}`);
    let shown = this.shown;
    shown.focus = focused ? Option.some(view.index) : Option.none;
    if (focused) shown.search = Option.none;
  }

  // A real window reports its new state later; this one has it at once.
  function setFullscreen(value: boolean): void {
    this.record(`fullscreen ${value}`);
    let shown = this.shown;
    shown.state.fullscreen = value;
  }

  function setMinimized(value: boolean): void {
    this.record(`minimized ${value}`);
    let shown = this.shown;
    shown.state.minimized = value;
  }

  function setZoomed(value: boolean): void {
    this.record(`zoomed ${value}`);
    let shown = this.shown;
    shown.state.zoomed = value;
  }

  function content(): ViewId {
    return ViewId({ index: 0 });
  }

  // 200 wide and as tall as the content.
  function windowPane(inout this, pane: WindowPane, resized: @thread(main) () => void): ViewId {
    const view = this.add(ViewId({ index: 0 }));
    let shown = this.shown;
    shown.sizes[view.index] = Size({ width: 200, height: shown.sizes[0].height });
    this.hooks.push(Hook({ event: "resize", view: view.index, run: resized }));
    this.record(`${paneName(pane)} pane ${view.index}`);
    return view;
  }

  function coveredPane(view: ViewId): Covered {
    return this.shown.covered;
  }

  // The window's buttons are over this much of each pane from the next layout
  // on, or from the next state change.
  function floatButtons(covered: Covered): void {
    let shown = this.shown;
    shown.covered = covered;
  }

  // A real window reports the change later; this one has it at once.
  function setPaneShown(pane: WindowPane, shown: boolean): void {
    this.record(`${paneName(pane)} shown ${shown}`);
    let current = this.shown;
    match (pane) {
      sidebar => current.state.sidebarShown = shown;
      inspector => current.state.inspectorShown = shown;
    }
  }

  function setPaneLimits(pane: WindowPane, limits: PaneLimits): void {
    const resizes = limits.resizable ? `${f64(limits.minWidth)} to ${f64(limits.maxWidth)}` : "fixed";
    const hides = limits.collapsible ? "" : ", can't hide";
    this.record(`${paneName(pane)} limits ${resizes}${hides}`);
  }

  function setPaneHighlight(pane: WindowPane, in color: Color): void {
    this.record(`${paneName(pane)} highlight ${colorName(in color)}`);
  }

  function setDividerHighlight(split: ViewId, in color: Color): void {
    this.record(`divider highlight ${split.index} = ${colorName(in color)}`);
  }

  function openPopover(inout this, anchor: ViewId, edge: PopoverEdge, closed: @thread(main) () => void): ViewId {
    const content = this.add(anchor);
    this.hooks.push(Hook({ event: "dismiss", view: content.index, run: closed }));
    this.record(`popover ${content.index} at ${anchor.index} ${edgeName(edge)}`);
    return content;
  }

  function openSheet(inout this, over: ViewId, closed: @thread(main) () => void): ViewId {
    const content = this.add(over);
    this.hooks.push(Hook({ event: "dismiss", view: content.index, run: closed }));
    this.record(`sheet ${content.index} over ${over.index}`);
    return content;
  }

  function closePresented(inout this, content: ViewId): void {
    this.record(`close ${content.index}`);
    this.fire("closing", content.index);
  }

  // Runs `run` as `content` closes, as a desktop that tells the app at once
  // what hiding a window changed.
  function onClosing(inout this, content: usize, run: @thread(main) () => void): void {
    this.hooks.push(Hook({ event: "closing", view: content, run: run }));
  }

  function setPresentedSize(content: ViewId, size: Size): void {
    this.record(`size ${content.index} = ${i32(size.width)}x${i32(size.height)}`);
    let shown = this.shown;
    shown.sizes[content.index] = size;
  }

  function setButtonEnabled(button: WindowButton, enabled: boolean): void {
    const name = match (button) {
      close => "close";
      minimize => "minimize";
      zoom => "zoom";
    };
    this.record(`button ${name} ${enabled}`);
  }

  function setAlwaysOnTop(on: boolean): void {
    this.record(`alwaysOnTop ${on}`);
  }

  function setBackground(in background: WindowBackground): void {
    const name = match (in background) {
      standard => "standard";
      clear => "clear";
      blurred => "blurred";
      material(own) => "material";
    };
    this.record(`background ${name}`);
  }

  function setClickThrough(on: boolean): void {
    this.record(`clickThrough ${on}`);
  }

  function setShortcuts(inout this, in shortcuts: Array<Shortcut>, pressed: @thread(main) (index: usize) => Option<@thread(main) () => void>): void {
    this.shortcutPressed = Option.some(move (index: usize): boolean => {
      match (pressed(index)) {
        some(run) => {
          run();
          return true;
        }
        none => return false;
      }
    });
    this.record(`shortcuts ${shortcuts.length}`);
  }

  function setToolbar(inout this, in items: Array<ToolbarSlot>, pressed: @thread(main) (index: usize) => void, edited: @thread(main) (index: usize, in text: String) => void, submitted: @thread(main) (index: usize) => void): void {
    let names = "";
    for (const item of items) {
      const name = `${groupName(item.group)} ${toolbarKindName(item.kind)}`;
      names = names == "" ? name : `${names}, ${name}`;
    }
    this.toolbar = Option.some(ToolbarHooks({ pressed: pressed, edited: edited, submitted: submitted }));
    this.record(`toolbar ${names}`);
  }

  function setToolbarEnabled(index: usize, enabled: boolean): void {
    this.record(`toolbar enabled ${index} = ${enabled}`);
  }

  function setToolbarText(index: usize, in text: String): void {
    this.record(`toolbar text ${index} = ${text}`);
  }

  function setToolbarLabel(index: usize, in label: String): void {
    this.record(`toolbar label ${index} = ${label}`);
  }

  function setToolbarIcon(index: usize, in icon: ImageSource): void {
    match (in icon) {
      file(path) => this.record(`toolbar icon ${index} = file ${path}`);
      _ => this.record(`toolbar icon ${index} = ${iconShown(in icon)}`);
    }
  }

  function isToolbarFocused(index: usize): boolean {
    match (this.shown.search) {
      some(at) => return at == index;
      none => return false;
    }
  }

  function setToolbarFocus(index: usize, focused: boolean): void {
    this.record(`toolbar focus ${index} ${focused}`);
    let shown = this.shown;
    shown.search = focused ? Option.some(index) : Option.none;
    if (focused) shown.focus = Option.none;
  }

  function release(inout this): void {
    this.record("release");
  }

  // Acting on a removed view does nothing: its hooks don't fire.
  function removeView(inout this, view: ViewId): Array<ViewId> {
    let removed = Array<ViewId>();
    let names = "";
    let index: usize = 0;
    while (index < this.shown.parents.length) {
      if (!this.shown.removed[index] && this.within(index, view.index)) {
        removed.push(ViewId({ index: index }));
        let shown = this.shown;
        shown.removed[index] = true;
        names = names == "" ? `${index}` : `${names} ${index}`;
      }
      index = index + 1;
    }
    this.record(`remove ${names}`);
    return removed;
  }

  function addContainer(inout this, parent: ViewId): ViewId {
    const view = this.add(parent);
    this.record(`container ${view.index} in ${parent.index}`);
    return view;
  }

  function addLayer(inout this, parent: ViewId): ViewId {
    const view = this.add(parent);
    this.record(`layer ${view.index} in ${parent.index}`);
    return view;
  }

  function addText(inout this, parent: ViewId): ViewId {
    const view = this.add(parent);
    this.record(`text ${view.index} in ${parent.index}`);
    return view;
  }

  function addButton(inout this, parent: ViewId, pressed: @thread(main) () => void): ViewId {
    const view = this.add(parent);
    this.hooks.push(Hook({ event: "press", view: view.index, run: pressed }));
    this.record(`button ${view.index} in ${parent.index}`);
    return view;
  }

  function addTextField(inout this, parent: ViewId, password: boolean, edited: @thread(main) (in text: String) => void, submitted: Option<@thread(main) () => void>): ViewId {
    const view = this.add(parent);
    if (password) this.record(`password ${view.index}`);
    this.edits.push(EditHook({ view: view.index, run: edited }));
    match (submitted) {
      some(submit) => this.hooks.push(Hook({ event: "submit", view: view.index, run: submit }));
      none => {}
    }
    this.record(`field ${view.index} in ${parent.index}`);
    return view;
  }

  function addToggle(inout this, parent: ViewId, isSwitch: boolean, toggled: @thread(main) (checked: boolean) => void): ViewId {
    const view = this.add(parent);
    this.toggles.push(ToggleHook({ view: view.index, run: toggled }));
    if (isSwitch) this.record(`switch ${view.index} in ${parent.index}`);
    else this.record(`checkbox ${view.index} in ${parent.index}`);
    return view;
  }

  function addSlider(inout this, parent: ViewId, slid: @thread(main) (value: f64) => void): ViewId {
    const view = this.add(parent);
    this.slides.push(SlideHook({ view: view.index, run: slid }));
    this.record(`slider ${view.index} in ${parent.index}`);
    return view;
  }

  // Its edits, like a text field's, come from edit(); setFieldText records
  // what it shows.
  function addTextArea(inout this, parent: ViewId, edited: @thread(main) (in text: String) => void): ViewId {
    const view = this.add(parent);
    this.edits.push(EditHook({ view: view.index, run: edited }));
    this.record(`text area ${view.index} in ${parent.index}`);
    return view;
  }

  // Its steps, like a slider's drags, come from slide().
  function addStepper(inout this, parent: ViewId, stepped: @thread(main) (value: f64) => void): ViewId {
    const view = this.add(parent);
    this.slides.push(SlideHook({ view: view.index, run: stepped }));
    this.record(`stepper ${view.index} in ${parent.index}`);
    return view;
  }

  function addDatePicker(inout this, parent: ViewId, calendar: boolean, picked: @thread(main) (in date: CalendarDate) => void): ViewId {
    const view = this.add(parent);
    this.dates.push(DateHook({ view: view.index, run: picked }));
    if (calendar) this.record(`calendar ${view.index} in ${parent.index}`);
    else this.record(`date field ${view.index} in ${parent.index}`);
    return view;
  }

  function addChoice(inout this, parent: ViewId, segmented: boolean, chosen: @thread(main) (index: usize) => void): ViewId {
    const view = this.add(parent);
    this.choices.push(ChoiceHook({ view: view.index, run: chosen }));
    if (segmented) this.record(`segmented ${view.index} in ${parent.index}`);
    else this.record(`popup ${view.index} in ${parent.index}`);
    return view;
  }

  function addImage(inout this, parent: ViewId, scaling: ImageScaling): ViewId {
    const view = this.add(parent);
    this.record(`image ${view.index} in ${parent.index}, ${scalingName(scaling)}`);
    return view;
  }

  function setImage(view: ViewId, in source: ImageSource): void {
    match (in source) {
      file(path) => this.record(`image ${view.index} = file ${path}`);
      _ => this.record(`image ${view.index} = ${iconShown(in source)}`);
    }
  }

  function addProgress(inout this, parent: ViewId, spinner: boolean, indeterminate: boolean): ViewId {
    const view = this.add(parent);
    const kind = spinner ? "spinner" : "bar";
    if (indeterminate) this.record(`indeterminate ${kind} ${view.index} in ${parent.index}`);
    else this.record(`${kind} ${view.index} in ${parent.index}`);
    return view;
  }

  function addSplit(inout this, parent: ViewId, holdsFirst: boolean, minPaneWidth: f32): ViewId {
    const view = this.add(parent);
    const holds = holdsFirst ? ", holds first" : "";
    const least = minPaneWidth > 0 ? `, panes at least ${i32(minPaneWidth)}` : "";
    this.record(`split ${view.index} in ${parent.index}${holds}${least}`);
    return view;
  }

  function addPane(inout this, split: ViewId, width: f32, resized: @thread(main) () => void): ViewId {
    const view = this.add(split);
    this.shown.sizes[view.index] = Size({ width: width, height: 0 });
    this.hooks.push(Hook({ event: "resize", view: view.index, run: resized }));
    this.record(`pane ${view.index} in ${split.index}, ${i32(width)} wide`);
    return view;
  }

  // The user selecting a tab is `choose`.
  function addTabs(inout this, parent: ViewId, selected: @thread(main) (index: usize) => void): ViewId {
    const view = this.add(parent);
    this.choices.push(ChoiceHook({ view: view.index, run: selected }));
    this.record(`tabs ${view.index} in ${parent.index}`);
    return view;
  }

  function addTab(inout this, tabs: ViewId): ViewId {
    const view = this.add(tabs);
    this.tabs.push(view.index);
    this.record(`tab ${view.index} in ${tabs.index}`);
    return view;
  }

  // The user going back until `depth` screens stay over the first is `choose`.
  function addStack(inout this, parent: ViewId, popped: @thread(main) (depth: usize) => void): ViewId {
    const view = this.add(parent);
    this.choices.push(ChoiceHook({ view: view.index, run: popped }));
    this.record(`stack ${view.index} in ${parent.index}`);
    return view;
  }

  function addStackScreen(inout this, stack: ViewId, resized: @thread(main) () => void): ViewId {
    const view = this.add(stack);
    this.tabs.push(view.index);
    this.hooks.push(Hook({ event: "resize", view: view.index, run: resized }));
    this.record(`screen ${view.index} in ${stack.index}`);
    return view;
  }

  function setStackScreens(inout this, stack: ViewId, in screens: Array<ViewId>): void {
    let named = "";
    for (const screen of screens) {
      named = `${named} ${screen.index}`;
    }
    this.record(`screens of ${stack.index} =${named}`);
  }

  function setStackTitle(screen: ViewId, in title: String): void {
    this.record(`screen title ${screen.index} = ${title}`);
  }

  function addScroll(inout this, parent: ViewId, across: boolean): ViewId {
    const view = this.add(parent);
    let shown = this.shown;
    if (across) shown.across.push(view.index);
    this.record(`scroll ${view.index} in ${parent.index}${across ? " across" : ""}`);
    return view;
  }

  function addScrollContent(inout this, scroll: ViewId): ViewId {
    const view = this.add(scroll);
    let shown = this.shown;
    shown.contents[scroll.index] = view.index;
    this.record(`scroll content ${view.index} in ${scroll.index}`);
    return view;
  }

  // As AppKit does, the offset stays within what the content allows, but for a bounce.
  function visibleRect(scroll: ViewId): Frame {
    const size = this.shown.sizes[scroll.index];
    const content = this.shown.sizes[this.shown.contents[scroll.index]];
    let y = this.shown.offsets[scroll.index];
    for (const view of this.shown.across) {
      if (view != scroll.index) continue;
      if (y > content.width - size.width) y = content.width - size.width;
      if (y < 0) y = 0;
      return Frame({ x: y + this.shown.past, y: 0, width: size.width, height: size.height });
    }
    if (y > content.height - size.height) y = content.height - size.height;
    if (y < 0) y = 0;
    y = y + this.shown.past;
    const bar = content.height > size.height ? this.shown.bar : f32(0);
    return Frame({ x: 0, y: y, width: size.width - bar, height: size.height });
  }

  function scrollTo(scroll: ViewId, place: f32): void {
    this.record(`scroll ${scroll.index} to ${i32(place)}`);
    let shown = this.shown;
    shown.offsets[scroll.index] = place;
  }

  function addWebView(inout this, parent: ViewId, in page: PageSpec, session: Option<BridgeSession>, settle: @thread(main) () => void): ViewId {
    const view = this.add(parent);
    this.record(`page ${view.index} in ${parent.index}: ${page.entry}`);
    return view;
  }

  function setProcessEnded(inout this, view: ViewId, ended: @thread(main) () => void): void {
    this.hooks.push(Hook({ event: "ended", view: view.index, run: ended }));
  }

  function showSite(view: ViewId, in url: String): void {
    this.record(`site ${view.index}: ${url}`);
  }

  function setPageLoads(inout this, view: ViewId, loaded: @thread(main) () => void, failed: @thread(main) (in reason: String) => void): void {
    this.pageLoads.push(new PageLoads({ view: view.index, loaded: loaded, failed: failed }));
  }

  function setContextMenu(inout this, view: ViewId, items: @thread(main) () => Array<MenuItem>, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    this.record(`context menu on ${view.index}`);
  }

  function setMenuBar(inout this, in menu: Menu, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    this.record(`menu bar, ${menu.items.length} menus`);
  }

  function openMenu(inout this, place: MenuPlace, items: Array<MenuItem>, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    const where = match (place) {
      view(view) => `under ${view.index}`;
      tool(index) => `under tool ${index}`;
      pointer => "at the pointer";
      point(at) => `at ${f64(at.x)},${f64(at.y)}`;
    };
    this.record(`menu ${where}, ${items.length} items`);
    this.opened = items;
    this.settles = Option.some(settle);
  }

  // The user chooses the open menu's item at `index`.
  function chooseItem(inout this, index: usize): void {
    match (in this.opened[index]) {
      item(entry) => {
        const run = entry.onSelect;
        run();
      }
      _ => {}
    }
    match (this.settles) {
      some(settle) => settle();
      none => {}
    }
  }

  function setKeyHandler(inout this, view: ViewId, pressed: @thread(main) (in press: KeyPress) => boolean): void {
    this.keys.push(KeyHook({ view: view.index, run: pressed }));
  }

  function setTooltip(view: ViewId, in text: String): void {
    this.record(`tooltip ${view.index} = ${text}`);
  }

  function setText(view: ViewId, in text: String): boolean {
    this.record(`text ${view.index} = ${text}`);
    if (this.shown.texts[view.index] == text) return false;
    let shown = this.shown;
    shown.texts[view.index] = copy text;
    return true;
  }

  function setEnabled(view: ViewId, enabled: boolean): void {
    this.record(`enabled ${view.index} = ${enabled}`);
  }

  function setLayerHidden(inout this, layer: ViewId, hidden: boolean): void {
    this.record(`layer ${layer.index} hidden = ${hidden}`);
  }

  function setFieldText(view: ViewId, in text: String): void {
    this.record(`field ${view.index} = ${text}`);
  }

  function setOn(view: ViewId, checked: boolean): void {
    this.record(`on ${view.index} = ${checked}`);
  }

  function setRange(view: ViewId, min: f64, max: f64): void {
    this.record(`range ${view.index} = ${min} to ${max}`);
  }

  function setStep(view: ViewId, step: f64): void {
    this.record(`step ${view.index} = ${step}`);
  }

  function setPlaceholder(view: ViewId, in placeholder: String): void {
    this.record(`placeholder ${view.index} = ${placeholder}`);
  }

  function setTabLabel(tab: ViewId, in label: String): void {
    this.record(`tab label ${tab.index} = ${label}`);
  }

  function setPageZoom(view: ViewId, zoom: f64): void {
    this.record(`zoom ${view.index} = ${zoom}`);
  }

  function pageAction(view: ViewId, action: PageAction): void {
    const name = match (action) {
      reload => "reload";
      back => "back";
      forward => "forward";
      print => "print";
    };
    this.record(`page ${view.index} ${name}`);
  }

  // Answers once answerFind says so, as a page takes a while.
  function findInPage(view: ViewId, in text: String, step: PageFind, done: @thread(main) (found: PageMatches) => void): void {
    const way = match (step) {
      text => "find";
      next => "next";
      previous => "previous";
    };
    this.record(`${way} ${view.index}: ${text}`);
    let shown = this.shown;
    shown.found = Option.some(done);
  }

  // As the page having found the text, at `at` of `count` matches.
  function answerFind(at: i32, count: i32): void {
    let shown = this.shown;
    const waits = shown.found;
    shown.found = Option.none;
    match (waits) {
      some(done) => done(PageMatches({ at: at, count: count }));
      none => this.record("no find waits");
    }
  }

  // A path that starts with "/gone" can't be written.
  function savePage(view: ViewId, in path: String, done: @thread(main) (in trouble: String) => void): void {
    this.record(`save ${view.index}: ${path}`);
    const trouble = path.startsWith("/gone") ? "There's no such folder." : "";
    done(in trouble);
  }

  // Keeps what's set, and has those of one address only. "https://gone.test"
  // has no store.
  function askCookies(view: ViewId, in url: String, in step: CookieStep, done: @thread(main) (answer: CookieAnswer) => void): void {
    let shown = this.shown;
    match (in step) {
      read => this.record(`cookies ${view.index}: ${url}`);
      set(cookie) => {
        this.record(`set cookie ${view.index}: ${url} ${cookie.name}=${cookie.value}`);
        shown.cookies.push(copy cookie);
      }
      drop(name) => {
        this.record(`delete cookie ${view.index}: ${url} ${name}`);
        let left = Array<Cookie>();
        for (const cookie of shown.cookies) {
          if (cookie.name != name) left.push(copy cookie);
        }
        shown.cookies = left;
      }
    }
    done(CookieAnswer({ found: copy shown.cookies, trouble: url.startsWith("https://gone.test") ? "There's no store." : "" }));
  }

  function showDevTools(view: ViewId): void {
    this.record(`dev tools ${view.index}`);
  }

  function setPageMuted(view: ViewId, muted: boolean): void {
    this.record(`muted ${view.index} = ${muted}`);
  }

  // Answers at once: a script that starts with "throw " fails with the rest,
  // and any other returns its own text.
  function evaluateScript(view: ViewId, in script: String, done: @thread(main) (answer: ScriptAnswer) => void): void {
    this.record(`script ${view.index}: ${script}`);
    const thrown = "throw ";
    if (script.startsWith(thrown)) {
      done(ScriptAnswer.failed(script.copyBytes(thrown.byteLength, script.byteLength)));
      return;
    }
    done(ScriptAnswer.returned(copy script));
  }

  function setValue(view: ViewId, value: f64): void {
    this.record(`value ${view.index} = ${value}`);
  }

  function setDate(view: ViewId, in date: CalendarDate): void {
    this.record(`date ${view.index} = ${date.year}-${date.month}-${date.day}`);
  }

  function setOptions(view: ViewId, in options: Array<String>): boolean {
    let joined = "";
    let index: usize = 0;
    while (index < options.length) {
      if (index > 0) joined = `${joined}, `;
      joined = `${joined}${options[index]}`;
      index = index + 1;
    }
    if (this.shown.options[view.index] == joined) return false;
    this.record(`options ${view.index} = ${joined}`);
    let shown = this.shown;
    shown.options[view.index] = move joined;
    return true;
  }

  function setSelection(view: ViewId, index: usize): void {
    this.record(`selection ${view.index} = ${index}`);
  }

  function setBox(view: ViewId, in box: Box, animation: Option<Animation>): void {
    const faded = box.opacity < 1 ? `, opacity ${i32(box.opacity * 100)}%` : "";
    this.record(`box ${view.index} = ${colorName(in box.background)}, border ${i32(box.border.width)} ${colorName(in box.border.color)}, radius ${i32(box.radius)}, shadow ${shadowName(box.shadow)}${faded}${animated(in animation)}`);
  }

  function setTurn(view: ViewId, scale: f32, degrees: f32): void {
    this.record(`turn ${view.index} = ${i32(math.floor(scale * 100 + 0.5))}%, ${i32(math.floor(degrees + 0.5))}`);
  }

  function setFont(view: ViewId, in font: Font): void {
    this.record(`font ${view.index} = ${fontName(in font)}`);
  }

  function setBare(view: ViewId, in padding: Insets): void {
    this.record(`bare ${view.index} inside ${i32(padding.top)} ${i32(padding.right)} ${i32(padding.bottom)} ${i32(padding.left)}`);
  }

  function setTextColor(view: ViewId, in color: Color): void {
    this.record(`color ${view.index} = ${colorName(in color)}`);
  }

  function addList(inout this, parent: ViewId, rowHeight: f32, selection: RowSelection, row: @thread(main) (index: usize, column: usize, container: ViewId) => void, resized: @thread(main) (container: ViewId) => void, removed: @thread(main) (container: ViewId) => void, selected: @thread(main) (in rows: Array<RowSpan>) => void, opened: Option<@thread(main) (index: usize) => void>, moved: Option<@thread(main) (index: usize, to: usize) => void>, isTitle: Option<@thread(main) (index: usize) => boolean>, in columns: Array<RowColumn>, pressed: @thread(main) (column: usize) => void): ViewId {
    const view = this.add(parent);
    const drags = match (in moved) {
      some(run) => ", rows drag";
      none => "";
    };
    const opens = match (in opened) {
      some(run) => ", rows open";
      none => "";
    };
    const titles = match (in isTitle) {
      some(asks) => ", titles";
      none => "";
    };
    const selects = match (selection) {
      none => "";
      one => ", selectable";
      several => ", several selectable";
    };
    const tall = rowHeight > 0 ? `${i32(rowHeight)} tall` : columns.length > 0 ? "as tall as usual" : "as tall as their content";
    let across = "";
    for (const column of columns) {
      across = `${across}${across == "" ? ", columns " : " and "}${i32(column.width)}${column.sortable ? " sortable" : ""}`;
    }
    this.lists.push(ListHook({ view: view.index, rowHeight: rowHeight, columns: copy columns, pressed: pressed, row: row, resized: resized, removed: removed, selected: selected, opened: opened, moved: moved, isTitle: isTitle }));
    this.record(`list ${view.index} in ${parent.index}, rows ${tall}${selects}${opens}${drags}${titles}${across}`);
    return view;
  }

  function setColumnTitle(table: ViewId, column: usize, in title: String): void {
    this.record(`column ${column} of ${table.index} is ${title}`);
  }

  function setSorted(table: ViewId, column: Option<usize>, descending: boolean): void {
    match (column) {
      some(place) => this.record(`table ${table.index} sorted by ${place}${descending ? " down" : ""}`);
      none => this.record(`table ${table.index} not sorted`);
    }
  }

  function setRowHeight(container: ViewId, height: f32): void {
    let shown = this.shown;
    if (shown.sizes[container.index].height == height) return;
    shown.sizes[container.index] = Size({ width: shown.sizes[container.index].width, height: height });
    this.record(`row ${container.index} is ${i32(height)} tall`);
  }

  function selectRows(list: ViewId, in rows: Array<RowSpan>): void {
    let shown = "";
    for (const span of rows) {
      shown = `${shown}${shown == "" ? "" : ", "}${span.at}${span.count > 1 ? `+${span.count}` : ""}`;
    }
    this.record(`selection ${list.index} = ${shown == "" ? "none" : shown}`);
  }

  function goToRow(list: ViewId, index: usize, above: usize): void {
    const over = above == index ? "" : `, with ${above}`;
    this.record(`go to ${index} in ${list.index}${over}`);
  }

  function scrollToRow(list: ViewId, index: usize): void {
    this.record(`show ${index} in ${list.index}`);
  }

  function isListFocused(list: ViewId): boolean {
    return this.isFocused(list);
  }

  function setRowPlace(container: ViewId, in place: TreePlace): void {
    this.record(`row ${container.index} is ${place.level} deep${place.opens ? place.open ? ", open" : ", closed" : ""}`);
  }

  function updateRows(list: ViewId, in changes: Array<RowChange>): void {
    let line = "";
    for (const change of changes) {
      const part = match (in change) {
        inserted(span) => `insert ${span.at}+${span.count}`;
        removed(span) => `remove ${span.at}+${span.count}`;
        moved(step) => `move ${step.row} to ${step.to}`;
      };
      line = line == "" ? part : `${line}, ${part}`;
    }
    this.record(`rows ${list.index}: ${line}`);
  }

  function addPressable(inout this, parent: ViewId, role: PressableRole, pressed: @thread(main) () => void, changed: @thread(main) (state: Interaction) => void): ViewId {
    const view = this.add(parent);
    this.hooks.push(Hook({ event: "press", view: view.index, run: pressed }));
    this.interactions.push(PressHook({ view: view.index, run: changed }));
    const name = match (role) {
      button => "pressable";
      checkbox => "pressable checkbox";
      toggle => "pressable switch";
      disclosure => "pressable disclosure";
      arrow => "pressable arrow";
    };
    this.record(`${name} ${view.index} in ${parent.index}`);
    return view;
  }

  function trackPointer(inout this, view: ViewId, moved: @thread(main) (step: PointerStep) => void): void {
    this.pointers.push(PointerHook({ view: view.index, run: moved }));
  }

  function addDropTarget(inout this, parent: ViewId, over: @thread(main) (over: boolean) => void, dropped: @thread(main) (paths: Array<String>) => void): ViewId {
    const view = this.add(parent);
    this.drops.push(DropHook({ view: view.index, over: over, dropped: dropped }));
    this.record(`drop target ${view.index} in ${parent.index}`);
    return view;
  }

  function setAccessibilityLabel(view: ViewId, in label: String): void {
    this.record(`label ${view.index} = ${label}`);
  }

  function setTextAlign(view: ViewId, align: TextAlign): void {
    this.record(`align ${view.index} = ${alignName(align)}`);
  }

  function setSelectable(view: ViewId, selectable: boolean): void {
    this.record(`selectable ${view.index} = ${selectable}`);
  }

  function setLines(view: ViewId, lines: u32): void {
    let shown = this.shown;
    if (lines == 1) shown.cut.push(view.index);
    this.record(`lines ${view.index} = ${lines}`);
  }

  function setButtonKind(view: ViewId, kind: ButtonKind): void {
    this.record(`kind ${view.index} = ${kindName(kind)}`);
  }

  function setControlSize(view: ViewId, size: ControlSize): void {
    this.record(`size ${view.index} = ${sizeName(size)}`);
  }

  function setTint(view: ViewId, in color: Option<Color>): void {
    const name = match (in color) {
      some(tint) => colorName(in tint);
      none => "none";
    };
    this.record(`tint ${view.index} = ${name}`);
  }

  function setFontFamily(inout this, in family: String): void {
    this.record(`font family ${family}`);
  }

  function size(view: ViewId): Size {
    return this.shown.sizes[view.index];
  }

  function canAnimate(): boolean {
    return !this.ticker.covered;
  }

  function startTicks(tick: @thread(main) (time: f64) => boolean): void {
    let ticker = this.ticker;
    this.record("ticks");
    ticker.run = Option.some(tick);
  }

  function addCanvas(inout this, parent: ViewId, focuses: boolean): ViewId {
    const view = this.add(parent);
    this.record(`canvas ${view.index} in ${parent.index}${focuses ? ", focuses" : ""}`);
    return view;
  }

  // Each step, and the outline it's with.
  function setPicture(view: ViewId, picture: CanvasPicture): void {
    let steps = "";
    for (const step of picture.steps) {
      steps = `${steps}\n  ${stepName(in step, in picture.parts)}`;
    }
    this.record(`picture ${view.index}:${steps}`);
  }

  function hearPointer(inout this, view: ViewId, presses: boolean, heard: @thread(main) (how: PointerMove, event: PointerEvent) => void): void {
    this.hovers.push(HoverHook({ view: view.index, run: heard }));
  }

  // As if the pointer did that at a place in the canvas.
  function hover(view: usize, how: PointerMove, event: PointerEvent): void {
    for (const hook of this.hovers) {
      if (hook.view != view) continue;
      const run = hook.run;
      run(how, event);
    }
  }

  // 10 points for each byte.
  function measureText(in text: String, in font: Font): TextMetrics {
    return TextMetrics({ width: f32(text.byteLength) * 10, fontBoundingBoxAscent: 15, fontBoundingBoxDescent: 5 });
  }

  function setOver(view: ViewId, under: Option<ViewId>): void {
    this.record(`stack ${view.index} over ${match (under) {
      some(beside) => `${beside.index}`;
      none => "all";
    }}`);
  }

  function setUnder(view: ViewId, over: ViewId): void {
    this.record(`stack ${view.index} under ${over.index}`);
  }

  function setClipped(view: ViewId, clipped: boolean): void {
    this.record(`clip ${view.index} ${clipped ? "on" : "off"}`);
  }

  function setOpacity(inout this, view: ViewId, opacity: f32, animation: Option<Animation>): void {
    this.record(`opacity ${view.index} = ${i32(opacity * 100)}%${animated(in animation)}`);
  }

  // Another window covers it, whole.
  function cover(): void {
    let ticker = this.ticker;
    ticker.covered = true;
  }

  // A display refresh at `time` seconds.
  function tick(time: f64): void {
    let ticker = this.ticker;
    const current = copy ticker.run;
    match (current) {
      some(run) => {
        if (!run(time)) {
          ticker.run = Option.none;
          this.record("ticks end");
        }
      }
      none => {}
    }
  }

  function setFrame(view: ViewId, frame: Frame): void {
    this.record(`frame ${view.index} = ${i32(frame.x)},${i32(frame.y)} ${i32(frame.width)}x${i32(frame.height)}`);
    let shown = this.shown;
    shown.sizes[view.index] = Size({ width: frame.width, height: frame.height });
    // Like AppKit, a tab's view takes the tab view's content area: here, all of it.
    for (const tab of this.tabs) {
      if (shown.parents[tab] == view.index) shown.sizes[tab] = Size({ width: frame.width, height: frame.height });
    }
  }

  function measure(view: ViewId): Measure {
    const shown = this.shown;
    return Measure.create(move (proposal: Proposal): Size => {
      const whole = 100 * shown.scale;
      let width = whole;
      for (const text of shown.cut) {
        const offered = proposal.width ?? whole;
        if (text == view.index && offered < whole) width = offered;
      }
      return Size({ width: width, height: 20 * shown.scale });
    });
  }

  function sendPages(): void {}

  // A view core code didn't make, in the content view, for a popover to
  // point at: a tray panel's icon.
  function addAnchor(): ViewId {
    return this.add(ViewId({ index: 0 }));
  }

  private function add(parent: ViewId): ViewId {
    let shown = this.shown;
    shown.texts.push("");
    shown.sizes.push(Size({ width: 0, height: 0 }));
    shown.parents.push(parent.index);
    shown.removed.push(false);
    shown.offsets.push(0);
    shown.contents.push(0);
    shown.options.push("");
    return ViewId({ index: shown.texts.length - 1 });
  }

  // Whether `view` is `top` or inside it.
  private function within(view: usize, top: usize): boolean {
    let current = view;
    while (current != 0) {
      if (current == top) return true;
      current = this.shown.parents[current];
    }
    return top == 0;
  }

  private function fire(event: String, view: usize): void {
    let index: usize = 0;
    while (index < this.hooks.length) {
      if (this.hooks[index].view == view && this.hooks[index].event == event && !this.shown.removed[view]) {
        const run = this.hooks[index].run;
        run();
      }
      index = index + 1;
    }
  }

  private function record(line: String): void {
    let log = this.log;
    log.add(line);
  }
}

// Each part as a percentage.
function parts(color: Rgb): String {
  return `${i32(color.red * 100)}-${i32(color.green * 100)}-${i32(color.blue * 100)}`;
}

function stepName(in step: CanvasStep, in parts: Array<PathPart>): String {
  match (in step) {
    rect(filled) => return `rect ${frameOf(filled.frame)} ${paintName(in filled.paint)}`;
    fill(filled) => return `fill ${paintName(in filled.paint)}:${outlineText(filled.outline, in parts)}`;
    stroke(drawn) => {
      const cap = match (drawn.line.cap) { butt => "butt"; round => "round"; square => "square"; };
      const join = match (drawn.line.join) { miter => "miter"; round => "round"; bevel => "bevel"; };
      return `stroke ${f64(drawn.line.width)} ${cap} ${join}${match (drawn.stretch) { some(matrix) => matrixText(matrix); none => ""; }} ${paintName(in drawn.paint)}:${outlineText(drawn.outline, in parts)}`;
    }
    clip(outline) => return `clip:${outlineText(outline, in parts)}`;
    unclip => return "unclip";
    text(drawn) => return `text ${drawn.text} at ${places(Position({ x: drawn.x, y: drawn.y }))}${matrixText(drawn.matrix)} ${paintName(in drawn.paint)}`;
    image(drawn) => {
      const shown = match (in drawn.source) { file(path) => copy path; _ => iconShown(in drawn.source); };
      return `image ${shown} at ${places(Position({ x: drawn.x, y: drawn.y }))}${match (drawn.size) { some(size) => ` ${f64(size.width)}x${f64(size.height)}`; none => ""; }}${matrixText(drawn.matrix)} ${paintName(in drawn.paint)}`;
    }
  }
}

function paintName(in paint: Paint): String {
  return paint.opacity == 1 ? colorName(in paint.color) : `${colorName(in paint.color)} ${hundredth(paint.opacity)}`;
}

function outlineText(outline: Outline, in parts: Array<PathPart>): String {
  let text = "";
  let index = outline.start;
  while (index < outline.end) {
    const next = match (parts[index]) {
      move(to) => `move ${places(to)}`;
      line(to) => `line ${places(to)}`;
      curve(bend) => `curve ${places(bend.first)} ${places(bend.second)} ${places(bend.end)}`;
      arc(given) => `arc ${places(given.center)} ${hundredth(given.radius)} ${hundredth(given.from)} ${hundredth(given.sweep)}`;
      close => "close";
    };
    text = `${text} ${next}`;
    index = index + 1;
  }
  return text;
}

function frameOf(frame: Frame): String {
  return `${places(Position({ x: frame.x, y: frame.y }))} ${hundredth(frame.width)}x${hundredth(frame.height)}`;
}

function places(at: Position): String {
  return `${hundredth(at.x)},${hundredth(at.y)}`;
}

// "" for one that leaves everything where it is.
function matrixText(matrix: Matrix): String {
  if (matrix.a == 1 && matrix.b == 0 && matrix.c == 0 && matrix.d == 1 && matrix.x == 0 && matrix.y == 0) return "";
  return ` [${hundredth(matrix.a)} ${hundredth(matrix.b)} ${hundredth(matrix.c)} ${hundredth(matrix.d)} ${places(Position({ x: matrix.x, y: matrix.y }))}]`;
}

// To two decimals, and none that are 0.
function hundredth(value: f32): String {
  const near = i64(math.floor(f64(value) * 100 + 0.5));
  const whole = near < 0 ? 0 - near : near;
  const cents = whole % 100;
  const rest = cents == 0 ? "" : cents % 10 == 0 ? `.${cents / 10}` : cents < 10 ? `.0${cents}` : `.${cents}`;
  return `${near < 0 ? "-" : ""}${whole / 100}${rest}`;
}

function colorName(in color: Color): String {
  match (in color) {
    label => return "label";
    secondaryLabel => return "secondaryLabel";
    tertiaryLabel => return "tertiaryLabel";
    accent => return "accent";
    onAccent => return "onAccent";
    background => return "background";
    surface => return "surface";
    selection => return "selection";
    separator => return "separator";
    fill => return "fill";
    danger => return "danger";
    success => return "success";
    warning => return "warning";
    link => return "link";
    clear => return "clear";
    rgb(value) => return "rgb";
    adaptive(value) => return "adaptive";
  }
}

function edgeName(edge: PopoverEdge): String {
  match (edge) {
    bottom => return "bottom";
    top => return "top";
    leading => return "leading";
    trailing => return "trailing";
  }
}

function paneName(pane: WindowPane): String {
  match (pane) {
    sidebar => return "sidebar";
    inspector => return "inspector";
  }
}

function groupName(group: ToolbarGroup): String {
  match (group) {
    sidebar => return "sidebar";
    content => return "content";
    inspector => return "inspector";
  }
}

function toolbarKindName(kind: ToolbarKind): String {
  match (kind) {
    button => return "button";
    search => return "search";
    space => return "space";
    flexibleSpace => return "flexibleSpace";
    toggleSidebar => return "toggleSidebar";
    toggleInspector => return "toggleInspector";
  }
}

// By Apple's names, as on macOS.
function iconShown(in source: ImageSource): String {
  return match (in source) {
    icon(which) => `symbol ${iconName(which)}`;
    symbol(own) => `symbol ${own.apple}`;
    file(path) => "";
  };
}

function scalingName(scaling: ImageScaling): String {
  match (scaling) {
    fit => return "fit";
    fill => return "fill";
    stretch => return "stretch";
    none => return "none";
  }
}

function fontName(in font: Font): String {
  match (in font) {
    text(style) => return textStyleName(style);
    system(spec) => return `system ${i32(spec.size)}`;
    monospaced(spec) => return `monospaced ${i32(spec.size)}`;
    custom(spec) => return `${spec.family} ${i32(spec.size)}`;
  }
}

function textStyleName(style: TextStyle): String {
  match (style) {
    largeTitle => return "largeTitle";
    title => return "title";
    subtitle => return "subtitle";
    headline => return "headline";
    body => return "body";
    callout => return "callout";
    caption => return "caption";
  }
}

// Nothing for a change that shows at once.
function animated(in animation: Option<Animation>): String {
  match (in animation) {
    some(how) => return `, animated ${i32(how.duration * 1000)}ms ${curveName(how.curve)}`;
    none => return "";
  }
}

function curveName(curve: Curve): String {
  match (curve) {
    linear => return "linear";
    easeIn => return "ease in";
    easeOut => return "ease out";
    easeInOut => return "ease in out";
    spring(bounce) => return `spring ${i32(math.floor(bounce * 100 + 0.5))}%`;
  }
}

function shadowName(shadow: Shadow): String {
  match (shadow) {
    none => return "none";
    small => return "small";
    medium => return "medium";
    large => return "large";
  }
}

function kindName(kind: ButtonKind): String {
  match (kind) {
    standard => return "standard";
    primary => return "primary";
    destructive => return "destructive";
    plain => return "plain";
  }
}

function sizeName(size: ControlSize): String {
  match (size) {
    small => return "small";
    regular => return "regular";
    large => return "large";
  }
}

function alignName(align: TextAlign): String {
  match (align) {
    leading => return "leading";
    center => return "center";
    trailing => return "trailing";
  }
}
