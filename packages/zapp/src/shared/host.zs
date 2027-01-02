// The app: its event loop, its windows, its look and its displays.

import { OnceLifetime } from "std/sync";
import { target } from "std/target";
import { thread } from "std/thread";
import { Frame } from "layout";
import console from "../console.zs";
import { Accent, Appearance, Host, Locale, NativeTray, NativeWindow, Screen, StartedBy, WindowSpec } from "../host.zs";
import { Menu, Shortcut } from "../menu.zs";
import { NotificationClick } from "../platform.zs";
import { Dialogs, publishDialogs } from "./dialog.zs";
import { schemeOf } from "../navigation.zs";
import { modifiersOf } from "./keys.zs";
import { startedAtLogin } from "./login.zs";
import { SharedMenu, isStandard } from "./menu.zs";
import { missing } from "./missing.zs";
import names from "./names.h";
@if(!target.linux)
import native from "./native.h";
@if(target.linux)
import native from "../linux/native.zs";
import { clickOn } from "./notice.zs";
import { accentLook, answerText, badgeText, cardCorner, eventText, givenText, keyCode, locale, opensAtLogin, screenName, setOpensAtLogin, settingsFolder, startSystem, stateFolder } from "./system.zs";
import { SharedTray } from "./tray.zs";
import { SharedWindow } from "./window.zs";

@thread(main)
export class SharedHost implements Host {
  private events: Events;
  private dialogs: OnceLifetime<Dialogs>;

  constructor() {
    startSystem();
    const dialogs = new Dialogs();
    this.events = new Events({ windows: Array<SharedWindow>(), queue: Array<@thread(main) () => void>(), changed: Option.none, bar: Option.none, dialogs: dialogs, tray: Option.none, icon: Option.none, opened: Option.none, openedFile: Option.none, reopened: Option.none, clicked: Option.none, quitting: Option.none, ending: Option.none, given: Option.none, pressed: Option.none, sleeping: Option.none, woke: Option.none, asleep: false, restarts: false });
    this.dialogs = publishDialogs(dialogs);
    const events = this.events;
    native.zapp_listen(move (kind: i32, window: i32, view: i32): i32 => events.heard(kind, window, view));
  }

  function setMenuBar(inout this, in menu: Menu, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    let events = this.events;
    const before = events.bar;
    events.bar = isStandard(in menu) ? Option<SharedMenu>.none : Option.some(new SharedMenu(in menu.items, settle, quit));
    const bar = events.bar;
    match (bar) {
      some(shown) => native.zapp_menu_bar(0, shown.number);
      none => native.zapp_menu_bar(0, 0);
    }
    match (before) {
      some(old) => old.dispose();
      none => {}
    }
  }

  function openWindow(inout this, in spec: WindowSpec): NativeWindow {
    const window = new SharedWindow(in spec, false);
    let events = this.events;
    events.windows.push(window);
    return window;
  }

  function addFont(in path: String): void {
    if (native.zapp_font_add(path) == 0) console.log(`No font file at ${path}, so text in its family uses the system font. A packaged app needs it in build.resources, not build.embed`);
  }

  function run(): void {
    // On Linux Z's own work doesn't wake the platform's loop by itself.
    const wake = thread.mainWakeDescriptor();
    match (wake) {
      some(descriptor) => native.zapp_watch(descriptor);
      none => {}
    }
    native.zapp_run();
    if (this.events.restarts) native.zapp_start_again();
  }

  function stop(): void {
    native.zapp_stop();
  }

  function restart(inout this): void {
    let events = this.events;
    events.restarts = true;
    native.zapp_stop();
  }

  function later(run: @thread(main) () => void): void {
    let events = this.events;
    events.queue.push(run);
    native.zapp_wake();
  }

  function listenApp(inout this, opened: @thread(main) (in url: String) => void, openedFile: @thread(main) (in path: String) => void, reopened: @thread(main) (visibleWindows: boolean) => void, clicked: @thread(main) (in click: NotificationClick) => void, quitting: @thread(main) (answer: @thread(main) (agreed: boolean) => void) => void, ending: @thread(main) () => void, given: @thread(main) (in arguments: Array<String>, in folder: String) => boolean): void {
    let events = this.events;
    events.opened = Option.some(opened);
    events.openedFile = Option.some(openedFile);
    events.reopened = Option.some(reopened);
    events.clicked = Option.some(clicked);
    events.quitting = Option.some(quitting);
    events.ending = Option.some(ending);
    events.given = Option.some(given);
    native.zapp_notice_listen();
  }

  function addTray(inout this, clicked: @thread(main) (secondary: boolean) => void): NativeTray {
    const windows = this.events;
    const tray = new SharedTray(clicked, move (window: SharedWindow): void => {
      let events = windows;
      events.windows.push(window);
    });
    let events = this.events;
    events.tray = Option.some(tray);
    return tray;
  }

  function setDockShown(shown: boolean): void {}   // only macOS hides it

  function setDockBadge(in label: String): void {
    const shown = badgeText(in label);
    if (shown == "" && label != "") missing("A badge that isn't a whole number");
    native.zapp_badge(shown, label);
  }

  function setDockProgress(percent: i32): void {
    native.zapp_progress(percent);
  }

  // refreshDockMenu shows it.
  function setDockMenu(inout this, in menu: Option<Menu>, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    let events = this.events;
    const before = events.icon;
    match (in menu) {
      some(given) => events.icon = Option.some(new SharedMenu(in given.items, settle, quit));
      none => {
        events.icon = Option.none;
        native.zapp_icon_menu(0, "");
      }
    }
    match (before) {
      some(old) => old.dispose();
      none => {}
    }
  }

  function refreshDockMenu(): void {
    const menu = this.events.icon;
    match (menu) {
      some(shown) => {
        const list = shown.list();
        native.zapp_icon_menu(shown.number, list);
      }
      none => {}
    }
  }

  function addRecentFile(in path: String): void {
    native.zapp_recent_add(path);
  }

  function forgetRecentFiles(in paths: Array<String>): void {
    for (const path of paths) {
      native.zapp_recent_forget(path);
    }
  }

  // The system gives a key to one app only, and refuses the others.
  function setGlobalShortcuts(inout this, in shortcuts: Array<Shortcut>, in titles: Array<String>, pressed: @thread(main) (index: usize) => void): Array<usize> {
    let events = this.events;
    events.pressed = Option.some(pressed);
    native.zapp_globals_drop();
    let refused = Array<usize>();
    let index: usize = 0;
    while (index < shortcuts.length) {
      if (native.zapp_global(i32(index), keyCode(shortcuts[index].key), modifiersOf(in shortcuts[index]), titles[index]) == 0) refused.push(index);
      index = index + 1;
    }
    return refused;
  }

  function listenSystem(inout this, changed: @thread(main) () => void): void {
    let events = this.events;
    events.changed = Option.some(changed);
  }

  function listenSleep(inout this, sleeping: @thread(main) () => void, woke: @thread(main) () => void): void {
    let events = this.events;
    events.sleeping = Option.some(sleeping);
    events.woke = Option.some(woke);
    native.zapp_listen_sleep();
  }

  function opensAtLogin(): Option<boolean> {
    return opensAtLogin();
  }

  function setOpensAtLogin(on: boolean): void {
    setOpensAtLogin(on);
  }

  function startedBy(): StartedBy {
    if (startedAtLogin()) return StartedBy.login;
    const by = native.zapp_started();
    if (by == names.ZAPP_BY_LINK) return StartedBy.link;
    if (by == names.ZAPP_BY_FILE) return StartedBy.file;
    if (by == names.ZAPP_BY_NOTIFICATION) return StartedBy.notification;
    return StartedBy.user;
  }

  function isActive(): boolean {
    return native.zapp_active() != 0;
  }

  function appearance(): Appearance {
    return native.zapp_dark() != 0 ? Appearance.dark : Appearance.light;
  }

  function placesWindows(): boolean {
    return !target.linux;
  }

  function settingsFolder(): String {
    return settingsFolder();
  }

  function stateFolder(): String {
    return stateFolder();
  }

  function locale(): Locale {
    return locale();
  }

  function highContrast(): boolean {
    return native.zapp_contrast() != 0;
  }

  function setAccent(inout this, in accent: Option<Accent>): boolean {
    const look = match (in accent) {
      some(own) => accentLook(in own, native.zapp_dark() != 0);
      none => "";
    };
    native.zapp_accent(look);
    return true;
  }

  function cornerRadius(): f32 {
    return cardCorner;
  }

  function announce(in message: String): void {
    native.zapp_announce(message);
  }

  function screens(): Array<Screen> {
    let found = Array<Screen>();
    const count = native.zapp_screens();
    let index: i32 = 0;
    while (index < count) {
      found.push(Screen({
        id: u32(native.zapp_screen_id(index)),
        name: screenName(index),
        frame: screenFrame(index, 0),
        visibleFrame: screenFrame(index, 4),
        scale: native.zapp_screen_part(index, 8),
        primary: index == 0,
      }));
      index = index + 1;
    }
    return found;
  }
}

@thread(main)
function screenFrame(screen: i32, first: i32): Frame {
  return Frame({
    x: native.zapp_screen_part(screen, first),
    y: native.zapp_screen_part(screen, first + 1),
    width: native.zapp_screen_part(screen, first + 2),
    height: native.zapp_screen_part(screen, first + 3),
  });
}

// Hears everything native.h tells, and passes it to its window.
@thread(main)
internal class Events {
  windows: Array<SharedWindow>;                // the open ones, and the tray panel's
  queue: Array<@thread(main) () => void>;       // later()'s
  changed: Option<@thread(main) () => void>;    // listenSystem's
  bar: Option<SharedMenu>;                     // the menu bar, when the app has one
  dialogs: Dialogs;
  tray: Option<SharedTray>;                    // the last one, if any
  icon: Option<SharedMenu>;                    // the menu of the app's icon in the taskbar or dock
  opened: Option<@thread(main) (in url: String) => void>;                 // listenApp's, as the next four
  openedFile: Option<@thread(main) (in path: String) => void>;
  reopened: Option<@thread(main) (visibleWindows: boolean) => void>;
  clicked: Option<@thread(main) (in click: NotificationClick) => void>;
  quitting: Option<@thread(main) (answer: @thread(main) (agreed: boolean) => void) => void>;
  ending: Option<@thread(main) () => void>;
  given: Option<@thread(main) (in arguments: Array<String>, in folder: String) => boolean>;
  pressed: Option<@thread(main) (index: usize) => void>;                  // setGlobalShortcuts'
  sleeping: Option<@thread(main) () => void>;   // listenSleep's, as the next
  woke: Option<@thread(main) () => void>;
  asleep: boolean;
  restarts: boolean;   // the app starts again once run()'s loop has ended

  // 1 to refuse what's about to happen.
  function heard(kind: i32, number: i32, view: i32): i32 {
    if (kind == names.ZAPP_LATER) {
      this.runQueue();
      return 0;
    }
    if (kind == names.ZAPP_AWAKE) {
      const next = thread.drainMain();   // the descriptor tells its timers too
      return 0;
    }
    if (kind == names.ZAPP_SYSTEM) {
      this.systemChanged();
      return 0;
    }
    if (kind == names.ZAPP_SLEEPS) {
      this.sleeps(view != 0);
      return 0;
    }
    if (kind == names.ZAPP_ICON) {
      const tray = this.tray;
      match (tray) {
        some(icon) => icon.heard(view != 0);
        none => {}
      }
      return 0;
    }
    if (kind == names.ZAPP_GLOBAL) {
      const pressed = this.pressed;
      match (pressed) {
        some(run) => run(usize(view));
        none => {}
      }
      return 0;
    }
    if (kind == names.ZAPP_CLICKED) {
      this.notificationClicked();
      return 0;
    }
    if (kind == names.ZAPP_OPENED) {
      this.appOpened(view != 0);
      return 0;
    }
    if (kind == names.ZAPP_LISTED) {
      const line = eventText();
      const icon = this.icon;
      match (icon) {
        some(menu) => menu.choose(in line);
        none => {}
      }
      return 0;
    }
    if (kind == names.ZAPP_QUITTING) {
      const quitting = this.quitting;
      match (quitting) {
        some(ask) => ask((agreed: boolean): void => native.zapp_quits(agreed ? 1 : 0));
        none => native.zapp_quits(1);
      }
      return 0;
    }
    if (kind == names.ZAPP_ENDING) {
      const ending = this.ending;
      match (ending) {
        some(run) => run();
        none => {}
      }
      return 0;
    }
    if (kind == names.ZAPP_GIVEN) return this.appGiven() ? 1 : 0;
    if (kind == names.ZAPP_ANSWERED) {
      const paths = eventText();
      this.dialogs.answered(number, view, in paths);
      return 0;
    }
    if (kind == names.ZAPP_SHOWS || kind == names.ZAPP_CHOSEN || kind == names.ZAPP_KEY) {
      const menu = this.menuAt(number);
      match (menu) {
        some(found) => return found.heard(kind, view);
        none => return 0;   // a page's, or gone
      }
    }
    const at = this.indexOf(number);
    if (at == this.windows.length) return 0;
    const window = this.windows[at];
    const answer = window.heard(kind, view);
    if (kind == names.ZAPP_CLOSED) this.drop(number);
    return answer;
  }

  private function appOpened(visibleWindows: boolean): void {
    const link = eventText();
    if (link == "") {
      const reopened = this.reopened;
      match (reopened) {
        some(run) => run(visibleWindows);
        none => {}
      }
      return;
    }
    // The systems hand over a link or a file's full path, which has no scheme.
    const opened = schemeOf(in link) == "" ? this.openedFile : this.opened;
    match (opened) {
      some(run) => run(in link);
      none => {}
    }
  }

  private function appGiven(): boolean {
    const count = i32(native.zapp_event_number());
    let arguments = Array<String>();
    let index: i32 = 0;
    while (index < count) {
      arguments.push(givenText(index));
      index = index + 1;
    }
    const folder = givenText(-1);
    const given = this.given;
    match (given) {
      some(run) => return run(in arguments, in folder);
      none => return false;
    }
  }

  private function notificationClicked(): void {
    const name = eventText();
    const click = clickOn(in name, answerText());
    const clicked = this.clicked;
    match (click) {
      some(made) => {
        if (made.action == "") native.zapp_come_forward();   // as macOS does, though not for a button
        match (clicked) {
          some(run) => run(in made);
          none => {}
        }
      }
      none => {}
    }
  }

  private function runQueue(): void {
    let events = this;
    const runs = copy events.queue;
    events.queue = Array<@thread(main) () => void>();
    let index: usize = 0;
    while (index < runs.length) {
      const run = runs[index];
      run();
      index = index + 1;
    }
  }

  private function systemChanged(): void {
    let index: usize = 0;
    while (index < this.windows.length) {
      const window = this.windows[index];
      window.restyle();
      index = index + 1;
    }
    const changed = this.changed;
    match (changed) {
      some(run) => run();
      none => {}
    }
  }

  // Windows can say either one twice.
  private function sleeps(asleep: boolean): void {
    let events = this;
    if (asleep == events.asleep) return;
    events.asleep = asleep;
    const told = asleep ? events.sleeping : events.woke;
    match (told) {
      some(run) => run();
      none => {}
    }
  }

  private function menuAt(number: i32): Option<SharedMenu> {
    const bar = this.bar;
    match (bar) {
      some(menu) => {
        if (menu.number == number) return Option.some(menu);
      }
      none => {}
    }
    const icon = this.icon;
    match (icon) {
      some(menu) => {
        if (menu.number == number) return Option.some(menu);
      }
      none => {}
    }
    const tray = this.tray;
    match (tray) {
      some(shown) => {
        const menu = shown.menuAt(number);
        match (menu) {
          some(found) => return Option.some(found);
          none => {}
        }
      }
      none => {}
    }
    const windows = copy this.windows;
    for (const window of windows) {
      const menu = window.menuAt(number);
      match (menu) {
        some(found) => return Option.some(found);
        none => {}
      }
    }
    return Option.none;
  }

  private function indexOf(number: i32): usize {
    let index: usize = 0;
    while (index < this.windows.length) {
      if (this.windows[index].window == number) return index;
      index = index + 1;
    }
    return index;
  }

  // Its close may have opened or closed others, so look it up again.
  private function drop(number: i32): void {
    let events = this;
    let kept = Array<SharedWindow>();
    for (const window of events.windows) {
      if (window.window != number) kept.push(window);
    }
    events.windows = kept;
  }
}
