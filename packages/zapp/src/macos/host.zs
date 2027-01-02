// The macOS Host: the AppKit application, its menu bar, Dock icon and tray,
// and its windows. Making one makes the process a regular app (Dock icon,
// menu bar), unless its Info.plist says LSUIElement, as zapp.json's
// app.dock false writes.

import { TaskScope } from "std/async";
import objc from "std/objc";
import { thread } from "std/thread";
import UN from "UserNotifications/UserNotifications.h";
import WebKit from "WebKit/WebKit.h";
import { Accent, Appearance, Host, Locale, NativeTray, NativeWindow, Screen, StartedBy, WindowSpec } from "../host.zs";
import { Folder, NotificationClick } from "../platform.zs";
import { Menu, Shortcut } from "../menu.zs";
import { showProgress } from "./dockbar.zs";
import { addFontFile } from "./font.zs";
import { Openable, giveToFirst, hearCopies, listenToCopies, openable, ownArguments, workingFolder } from "./given.zs";
import { HotKeys } from "./hotkey.zs";
import { launchedAtLogin, opensAtLogin, setOpensAtLogin } from "./login.zs";
import { NativeMenu, buildMenu, menuBar } from "./menu.zs";
import { NotificationEvents, listen as listenToNotifications } from "./notification.zs";
import { bundleResources } from "./page.zs";
import { AppearanceWatch, appearance as currentAppearance, screens as allScreens, watchAppearance } from "./screen.zs";
import { MacTray } from "./tray.zs";
import { startAnother } from "./updates.zs";
import { MacWindow } from "./views.zs";

@thread(main)
export class MacHost implements Host {
  private events: Option<AppEvents>;
  private delegate: Option<objc.Adapter<WebKit.NSApplicationDelegate>>;   // NSApplication holds it weakly
  private notificationEvents: Option<NotificationEvents>;
  private notificationDelegate: Option<objc.Adapter<UN.UNUserNotificationCenterDelegate>>;   // the center holds it weakly
  private dockMenu: Option<NativeMenu>;   // its connections run the items
  private hotKeys: HotKeys;   // registers nothing until set
  // listenSystem's and listenSleep's, which the centers keep calling. shortcut:
  // four fields, since Z can't yet put an objc.Object a method returns in an
  // Array; one Array once it can.
  private sleepObserver: objc.Object | null;
  private wakeObserver: objc.Object | null;
  private contrastObserver: objc.Object | null;
  private localeObserver: objc.Object | null;
  private appearanceWatch: Option<AppearanceWatch>;   // listenSystem's
  private starting: TaskScope;   // restart()'s work
  private restarts: boolean;     // it has begun

  constructor() {
    this.events = Option.none;
    this.delegate = Option.none;
    this.notificationEvents = Option.none;
    this.notificationDelegate = Option.none;
    this.dockMenu = Option.none;
    this.hotKeys = new HotKeys();
    this.sleepObserver = null;
    this.wakeObserver = null;
    this.contrastObserver = null;
    this.localeObserver = null;
    this.appearanceWatch = Option.none;
    this.starting = new TaskScope();
    this.restarts = false;
    giveToFirst();   // before this copy has an icon in the Dock
    // A bare executable, as z build makes, has no Dock icon until this.
    const application = WebKit.NSApplication.sharedApplication;
    if (!agentApp()) application.setActivationPolicy(WebKit.NSApplicationActivationPolicyRegular);
  }

  function setMenuBar(inout this, in menu: Menu, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    let bar = menuBar();
    bar.setApp(buildMenu(in menu, settle, quit));
  }

  function openWindow(inout this, in spec: WindowSpec): NativeWindow {
    return new MacWindow(spec);
  }

  function addFont(in path: String): void {
    addFontFile(in path);
  }

  // Brings the app forward only through its windows, which show() brings
  // forward: an app with only a tray stays behind the app in front.
  function run(): void {
    WebKit.NSApplication.sharedApplication.run();
  }

  function stop(): void {
    stopRunning();
  }

  // The new copy first: macOS answers from its own threads, which this one
  // has to be there for.
  function restart(inout this): void {
    if (this.restarts) return;
    this.restarts = true;
    hearCopies(false);
    const waits = weak this;
    const opens: @thread(main) async () => void = async move (): void => {
      if (await startAnother()) {
        stopRunning();
        return;
      }
      match (attempt waits.upgrade()) {
        success(host) => {
          let live = host;
          live.restarts = false;
          hearCopies(true);
        }
        failure(error) => {}
      }
    };
    this.starting.schedule(thread.main, async move (): void => await opens());
  }

  function later(run: @thread(main) () => void): void {
    WebKit.NSOperationQueue.mainQueue.addOperationWithBlock(move () => run());
  }

  // The application's delegate. Set before run(), so a link that launches
  // the app, which AppKit hands over while it finishes launching, reaches it.
  function listenApp(inout this, opened: @thread(main) (in url: String) => void, openedFile: @thread(main) (in path: String) => void, reopened: @thread(main) (visibleWindows: boolean) => void, clicked: @thread(main) (in click: NotificationClick) => void, quitting: @thread(main) (answer: @thread(main) (agreed: boolean) => void) => void, ending: @thread(main) () => void, given: @thread(main) (in arguments: Array<String>, in folder: String) => boolean): void {
    const events = new AppEvents({ opened: opened, openedFile: openedFile, reopened: reopened, quitting: quitting, ending: ending, given: given, dockMenu: null, changed: (): void => {}, launched: false, startedBy: StartedBy.user, awaited: false });
    const delegate = objc.adapt<WebKit.NSApplicationDelegate>(events);
    WebKit.NSApplication.sharedApplication.delegate = delegate;
    const starts = events;
    listenToCopies(move (in arguments: Array<String>, in folder: String): void => {
      let live = starts;
      live.startedAgain(in arguments, in folder);
    });
    this.events = Option.some(events);
    this.delegate = Option.some(delegate);
    // Now, before run(): macOS hands a click that started the app to the
    // delegate the center has when the app finishes launching.
    const notifications = new NotificationEvents({ clicked: clicked });
    this.notificationDelegate = listenToNotifications(in notifications);
    this.notificationEvents = Option.some(notifications);
  }

  function addTray(inout this, clicked: @thread(main) (secondary: boolean) => void): NativeTray {
    return new MacTray(clicked);
  }

  function listenSleep(inout this, sleeping: @thread(main) () => void, woke: @thread(main) () => void): void {
    const queue = WebKit.NSOperationQueue.mainQueue;
    const workspace = WebKit.NSWorkspace.sharedWorkspace.notificationCenter;
    this.sleepObserver = workspace.addObserverForName(WebKit.NSWorkspaceWillSleepNotification, object: null, queue: queue, usingBlock: move (note: WebKit.NSNotification): void => sleeping());
    this.wakeObserver = workspace.addObserverForName(WebKit.NSWorkspaceDidWakeNotification, object: null, queue: queue, usingBlock: move (note: WebKit.NSNotification): void => woke());
  }

  // Active and the displays come to the app delegate listenApp set; the
  // contrast to the workspace's center; the appearance to a view.
  function listenSystem(inout this, changed: @thread(main) () => void): void {
    match (in this.events) {
      some(events) => {
        let live = events;
        live.changed = changed;
      }
      none => {}
    }
    const queue = WebKit.NSOperationQueue.mainQueue;
    const workspace = WebKit.NSWorkspace.sharedWorkspace.notificationCenter;
    const contrasts = changed;
    this.contrastObserver = workspace.addObserverForName(WebKit.NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification, object: null, queue: queue, usingBlock: move (note: WebKit.NSNotification): void => contrasts());
    const places = changed;
    this.localeObserver = WebKit.NSNotificationCenter.defaultCenter.addObserverForName(WebKit.NSCurrentLocaleDidChangeNotification, object: null, queue: queue, usingBlock: move (note: WebKit.NSNotification): void => places());
    this.appearanceWatch = Option.some(watchAppearance(changed));
  }

  function opensAtLogin(): Option<boolean> {
    return opensAtLogin();
  }

  function setOpensAtLogin(on: boolean): void {
    setOpensAtLogin(on);
  }

  // macOS says so only as the app finishes launching, which takes its event
  // loop: so that runs until then, and again in run(). What launches the app
  // meanwhile, such as a link, waits in App.
  function startedBy(): StartedBy {
    match (in this.events) {
      some(events) => {
        let live = events;
        if (!live.launched) {
          live.awaited = true;
          this.run();
          live.awaited = false;
        }
        return live.startedBy;
      }
      none => return StartedBy.user;
    }
  }

  function isActive(): boolean {
    return WebKit.NSApplication.sharedApplication.active;
  }

  function appearance(): Appearance {
    return currentAppearance();
  }

  function placesWindows(): boolean {
    return true;
  }

  function settingsFolder(): String {
    return dataFolder();
  }

  function stateFolder(): String {
    return dataFolder();
  }

  // Not NSLocale.currentLocale's language, which is one the bundle names: the
  // user's own, whatever the app is translated to.
  function locale(): Locale {
    let languages = Array<String>();
    const all = WebKit.NSLocale.preferredLanguages;
    let index: usize = 0;
    while (index < all.count) {
      const language = all.objectAtIndex(index);
      if (language instanceof WebKit.NSString) {
        const name: String = language;
        languages.push(name);
      }
      index = index + 1;
    }
    return Locale({ languages: languages, region: WebKit.NSLocale.currentLocale.regionCode ?? "" });
  }

  function highContrast(): boolean {
    return WebKit.NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
  }

  // AppKit reads an app's accent from its bundle alone, and uses it only for
  // a user who chose no accent of their own.
  function setAccent(inout this, in accent: Option<Accent>): boolean {
    return false;
  }

  function cornerRadius(): f32 {
    return 10;
  }

  function announce(in message: String): void {
    postAnnouncement(copy message);
  }

  function screens(): Array<Screen> {
    return allScreens();
  }

  // The activation policy: regular, or accessory, which has no Dock icon or
  // menu bar.
  function setDockShown(shown: boolean): void {
    const application = WebKit.NSApplication.sharedApplication;
    application.setActivationPolicy(shown ? WebKit.NSApplicationActivationPolicyRegular : WebKit.NSApplicationActivationPolicyAccessory);
    if (!shown) return;
    // The icon comes back after this call, without the badge App sets right
    // after it: set the tile's badge again once it has.
    WebKit.NSOperationQueue.mainQueue.addOperationWithBlock(move (): void => {
      const tile = WebKit.NSApplication.sharedApplication.dockTile;
      const label = tile.badgeLabel;
      if (label == null) return;
      tile.badgeLabel = null;   // the same label again could be skipped
      tile.badgeLabel = label;
      tile.display();
    });
  }

  // Showing the icon again clears its badge, so App sets it after each show.
  function setDockBadge(in label: String): void {
    const tile = WebKit.NSApplication.sharedApplication.dockTile;
    if (label == "") {
      tile.badgeLabel = null;
    } else {
      tile.badgeLabel = copy label;
    }
    tile.display();   // an app that started with no Dock icon shows the label only then
  }

  function setDockProgress(percent: i32): void {
    showProgress(percent);
  }

  // AppKit asks the delegate for it each time the Dock opens the menu.
  function setDockMenu(inout this, in menu: Option<Menu>, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    match (in menu) {
      some(items) => this.dockMenu = Option.some(buildMenu(in items, settle, quit));
      none => this.dockMenu = Option.none;
    }
    match (this.events) {
      some(events) => {
        let shared = events;
        match (in this.dockMenu) {
          some(built) => shared.dockMenu = built.native;
          none => shared.dockMenu = null;
        }
      }
      none => {}
    }
  }

  function refreshDockMenu(): void {}   // AppKit asks each item as the menu opens

  // macOS shows them in the Dock icon's menu, and gives a pick to openURLs.
  function addRecentFile(in path: String): void {
    WebKit.NSDocumentController.sharedDocumentController.noteNewRecentDocumentURL(WebKit.NSURL.fileURLWithPath(copy path));
  }

  function forgetRecentFiles(in paths: Array<String>): void {
    WebKit.NSDocumentController.sharedDocumentController.clearRecentDocuments(null);
  }

  function setGlobalShortcuts(inout this, in shortcuts: Array<Shortcut>, in titles: Array<String>, pressed: @thread(main) (index: usize) => void): Array<usize> {
    let keys = this.hotKeys;
    return keys.set(in shortcuts, pressed);
  }
}

@thread(main)
internal function dataFolder(): String {
  const home: String = WebKit.NSHomeDirectory();
  return `${home}/Library/Application Support/${ownName()}`;
}

@thread(main)
internal function folderAt(which: Folder): String {
  const home: String = WebKit.NSHomeDirectory();
  return match (which) {
    data => dataFolder();
    cache => `${home}/Library/Caches/${ownName()}`;
    log => `${home}/Library/Logs/${ownName()}`;
    resources => bundleResources() ?? workingFolder();   // `z run` makes no bundle
    home => copy home;
    desktop => `${home}/Desktop`;
    documents => `${home}/Documents`;
    downloads => `${home}/Downloads`;
  };
}

// What the app's files and secrets are by: its bundle's id, or the program's
// name when it has no bundle.
@thread(main)
internal function ownName(): String {
  const id = WebKit.NSBundle.mainBundle.bundleIdentifier;
  if (id != null) return id;
  return WebKit.NSProcessInfo.processInfo.processName;
}

@thread(main)
function visibleWindows(): boolean {
  const windows = WebKit.NSApplication.sharedApplication.windows;
  let index: usize = 0;
  while (index < windows.count) {
    const window = windows.objectAtIndex(index);
    if (window instanceof WebKit.NSWindow && window.visible && window.canBecomeMainWindow) return true;
    index = index + 1;
  }
  return false;
}

// app.stop takes effect after the current event, so post one to end the loop.
@thread(main)
function stopRunning(): void {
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

// Whether the bundle's Info.plist says LSUIElement: an app with no Dock
// icon, which macOS starts as an accessory.
@thread(main)
function agentApp(): boolean {
  const value = WebKit.NSBundle.mainBundle.objectForInfoDictionaryKey("LSUIElement");
  return value instanceof WebKit.NSNumber && value.boolValue;
}

@thread(main)
class AppEvents implements WebKit.NSApplicationDelegate {
  opened: @thread(main) (in url: String) => void;
  openedFile: @thread(main) (in path: String) => void;
  reopened: @thread(main) (visibleWindows: boolean) => void;
  quitting: @thread(main) (answer: @thread(main) (agreed: boolean) => void) => void;
  ending: @thread(main) () => void;
  given: @thread(main) (in arguments: Array<String>, in folder: String) => boolean;
  dockMenu: WebKit.NSMenu | null;   // setDockMenu's
  changed: @thread(main) () => void;   // listenSystem's
  launched: boolean;                   // the app has finished launching
  startedBy: StartedBy;                // what launched it, once it has
  awaited: boolean;                    // the host's startedBy waits for that

  // What launched the app is the event being handled now, and at no other time.
  // A link or a file has come before.
  function didFinishLaunching(in notification: WebKit.NSNotification): void as "applicationDidFinishLaunching:" {
    let events = this;
    events.launched = true;
    if (launchedAtLogin()) events.startedBy = StartedBy.login;
    const about = notification.userInfo;
    if (about != null && about.objectForKey(WebKit.NSApplicationLaunchUserNotificationKey) != null) events.startedBy = StartedBy.notification;
    const arguments = ownArguments();
    const folder = workingFolder();
    if (arguments.length > 0) events.start(in arguments, in folder, false);
    if (this.awaited) stopRunning();
  }

  // Opens what's in a terminal's arguments, unless there's more among them and
  // the app takes them all. False when there was nothing to open.
  function start(inout this, in arguments: Array<String>, in folder: String, again: boolean): boolean {
    let found = Array<Openable>();
    for (const each of arguments) {
      match (openable(in each, in folder)) {
        some(one) => found.push(copy one);
        none => {}
      }
    }
    const given = this.given;
    if (found.length < arguments.length) {
      if (given(in arguments, in folder)) return true;
    } else if (!again) this.startedBy = found[0].file ? StartedBy.file : StartedBy.link;
    for (const one of found) {
      if (one.file) this.openedFile(in one.text);
      else this.opened(in one.text);
    }
    return found.length > 0;
  }

  // Another copy gave its arguments. It brings this one to the front, and ends.
  function startedAgain(inout this, in arguments: Array<String>, in folder: String): void {
    if (!this.start(in arguments, in folder, true)) this.reopened(visibleWindows());
  }

  function willTerminate(in notification: WebKit.NSNotification): void as "applicationWillTerminate:" {
    this.ending();
  }

  function didBecomeActive(in notification: WebKit.NSNotification): void as "applicationDidBecomeActive:" {
    this.changed();
  }

  function didResignActive(in notification: WebKit.NSNotification): void as "applicationDidResignActive:" {
    this.changed();
  }

  // A display connected, removed, rearranged or rescaled, or the Dock moved.
  function didChangeScreens(in notification: WebKit.NSNotification): void as "applicationDidChangeScreenParameters:" {
    this.changed();
  }

  // Links with one of the app's schemes (Info.plist's CFBundleURLTypes), and
  // files the user opens with it, at launch or while it runs.
  function openURLs(in application: WebKit.NSApplication, in urls: WebKit.NSArray): void as "application:openURLs:" {
    let index: usize = 0;
    while (index < urls.count) {
      const url = urls.objectAtIndex(index);
      if (url instanceof WebKit.NSURL) {
        const file = url.fileURL;
        const given = file ? url.path : url.absoluteString;
        if (given != null) {
          const text: String = given;
          if (!this.launched) {
            let events = this;
            events.startedBy = file ? StartedBy.file : StartedBy.link;
          }
          if (file) this.openedFile(in text);
          else this.opened(in text);
        }
      }
      index = index + 1;
    }
  }

  // The Dock icon, or a second launch. AppKit then does its own part, such
  // as bringing back a minimized window.
  function shouldHandleReopen(in sender: WebKit.NSApplication, visibleWindows: boolean): boolean as "applicationShouldHandleReopen:hasVisibleWindows:" {
    this.reopened(visibleWindows);
    return true;
  }

  function applicationDockMenu(in sender: WebKit.NSApplication): WebKit.NSMenu | null as "applicationDockMenu:" {
    return this.dockMenu;
  }

  // terminate: asks: the Dock's Quit, logging out, shutting down. The app's
  // own Quit stops the run loop instead. An answer that comes later makes
  // AppKit wait, running the main thread's work and sheets meanwhile; that
  // waiting only works because terminate: comes as an event, not from a
  // main-queue block. Cancel during a logout stops the logout, and macOS
  // says this app stopped it.
  function shouldTerminate(in sender: WebKit.NSApplication): WebKit.NSApplicationTerminateReply as "applicationShouldTerminate:" {
    let reply = new TerminateReply({ returned: false, answered: false, agreed: false });
    const replies = reply;
    this.quitting(move (agreed: boolean): void => {
      let state = replies;
      if (state.returned) {
        WebKit.NSApplication.sharedApplication.replyToApplicationShouldTerminate(agreed);
        return;
      }
      state.answered = true;
      state.agreed = agreed;
    });
    reply.returned = true;
    if (!reply.answered) return WebKit.NSTerminateLater;
    if (reply.agreed) return WebKit.NSTerminateNow;
    return WebKit.NSTerminateCancel;
  }
}

// One terminate: ask: whether its answer came before shouldTerminate
// returned, and what it was.
@thread(main)
class TerminateReply {
  returned: boolean;
  answered: boolean;
  agreed: boolean;
}

// Z leaves out a C function that takes a typed collection, here an
// NSDictionary<Key, id>, so this call is Objective-C.
@thread(main)
@raw(objc)
function postAnnouncement(message: WebKit.NSString): void {
  NSAccessibilityPostNotificationWithUserInfo(NSApp, NSAccessibilityAnnouncementRequestedNotification, @{
    NSAccessibilityAnnouncementKey: message,
    NSAccessibilityPriorityKey: @(NSAccessibilityPriorityMedium),
  });
}
