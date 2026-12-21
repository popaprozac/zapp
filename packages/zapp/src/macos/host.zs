// The macOS Host: the AppKit application, its menu bar, Dock icon and tray,
// and its windows. Making one makes the process a regular app (Dock icon,
// menu bar), unless its Info.plist says LSUIElement, as zapp.json's
// app.dock false writes.

import objc from "std/objc";
import { thread } from "std/thread";
import UN from "UserNotifications/UserNotifications.h";
import WebKit from "WebKit/WebKit.h";
import { Host, NativeTray, NativeWindow, WindowSpec } from "../host.zs";
import { Menu, Shortcut } from "../menu.zs";
import { addFontFile } from "./font.zs";
import { HotKeys } from "./hotkey.zs";
import { NativeMenu, buildMenu, installMenuBar } from "./menu.zs";
import { NotificationEvents, listen as listenToNotifications } from "./notification.zs";
import { MacTray } from "./tray.zs";
import { MacWindow } from "./views.zs";

@thread(main)
export class MacHost implements Host {
  private bar: Option<NativeMenu>;
  private events: Option<AppEvents>;
  private delegate: Option<objc.Adapter<WebKit.NSApplicationDelegate>>;   // NSApplication holds it weakly
  private notificationEvents: Option<NotificationEvents>;
  private notificationDelegate: Option<objc.Adapter<UN.UNUserNotificationCenterDelegate>>;   // the center holds it weakly
  private dockMenu: Option<NativeMenu>;   // its connections run the items
  private hotKeys: HotKeys;   // registers nothing until set

  constructor() {
    this.bar = Option.none;
    this.events = Option.none;
    this.delegate = Option.none;
    this.notificationEvents = Option.none;
    this.notificationDelegate = Option.none;
    this.dockMenu = Option.none;
    this.hotKeys = new HotKeys();
    // A bare executable, as z build makes, has no Dock icon until this.
    const application = WebKit.NSApplication.sharedApplication;
    if (!agentApp()) application.setActivationPolicy(WebKit.NSApplicationActivationPolicyRegular);
  }

  function setMenuBar(inout this, in menu: Menu, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    this.bar = Option.some(installMenuBar(in menu, settle, quit));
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

  // app.stop takes effect after the current event, so post one to end the loop.
  function stop(): void {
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

  function later(run: @thread(main) () => void): void {
    WebKit.NSOperationQueue.mainQueue.addOperationWithBlock(move () => run());
  }

  // The application's delegate. Set before run(), so a link that launches
  // the app, which AppKit hands over while it finishes launching, reaches it.
  function listenApp(inout this, opened: @thread(main) (in url: String) => void, reopened: @thread(main) (visibleWindows: boolean) => void, clicked: @thread(main) (in id: String) => void, quitting: @thread(main) (answer: @thread(main) (agreed: boolean) => void) => void): void {
    const events = new AppEvents({ opened: opened, reopened: reopened, quitting: quitting, dockMenu: null });
    const delegate = objc.adapt<WebKit.NSApplicationDelegate>(events);
    WebKit.NSApplication.sharedApplication.delegate = delegate;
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

  // The activation policy: regular, or accessory, which has no Dock icon or
  // menu bar.
  function setDockShown(shown: boolean): void {
    const application = WebKit.NSApplication.sharedApplication;
    application.setActivationPolicy(shown ? WebKit.NSApplicationActivationPolicyRegular : WebKit.NSApplicationActivationPolicyAccessory);
  }

  function setDockBadge(in label: String): void {
    const tile = WebKit.NSApplication.sharedApplication.dockTile;
    if (label == "") {
      tile.badgeLabel = null;
    } else {
      tile.badgeLabel = copy label;
    }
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

  function setGlobalShortcuts(inout this, in shortcuts: Array<Shortcut>, pressed: @thread(main) (index: usize) => void): Array<usize> {
    let keys = this.hotKeys;
    return keys.set(in shortcuts, pressed);
  }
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
  reopened: @thread(main) (visibleWindows: boolean) => void;
  quitting: @thread(main) (answer: @thread(main) (agreed: boolean) => void) => void;
  dockMenu: WebKit.NSMenu | null;   // setDockMenu's

  // Links with one of the app's schemes (Info.plist's CFBundleURLTypes), at
  // launch or while it runs.
  function openURLs(in application: WebKit.NSApplication, in urls: WebKit.NSArray): void as "application:openURLs:" {
    let index: usize = 0;
    while (index < urls.count) {
      const url = urls.objectAtIndex(index);
      if (url instanceof WebKit.NSURL) {
        const link = url.absoluteString;
        if (link != null) {
          const text: String = link;
          this.opened(in text);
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
