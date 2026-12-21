// The macOS Host: the AppKit application, its menu bar, and its windows.
// Making one makes the process a regular app (Dock icon, menu bar).

import objc from "std/objc";
import { thread } from "std/thread";
import UN from "UserNotifications/UserNotifications.h";
import WebKit from "WebKit/WebKit.h";
import { Host, NativeWindow, WindowSpec } from "../host.zs";
import { Menu } from "../menu.zs";
import { addFontFile } from "./font.zs";
import { NativeMenu, installMenuBar } from "./menu.zs";
import { NotificationEvents, listen as listenToNotifications } from "./notification.zs";
import { MacWindow } from "./views.zs";

@thread(main)
export class MacHost implements Host {
  private bar: Option<NativeMenu>;
  private events: Option<AppEvents>;
  private delegate: Option<objc.Adapter<WebKit.NSApplicationDelegate>>;   // NSApplication holds it weakly
  private notificationEvents: Option<NotificationEvents>;
  private notificationDelegate: Option<objc.Adapter<UN.UNUserNotificationCenterDelegate>>;   // the center holds it weakly

  constructor() {
    this.bar = Option.none;
    this.events = Option.none;
    this.delegate = Option.none;
    this.notificationEvents = Option.none;
    this.notificationDelegate = Option.none;
    const application = WebKit.NSApplication.sharedApplication;
    application.setActivationPolicy(WebKit.NSApplicationActivationPolicyRegular);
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

  function run(): void {
    const application = WebKit.NSApplication.sharedApplication;
    application.activate();
    application.run();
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
  function listenApp(inout this, opened: @thread(main) (in url: String) => void, reopened: @thread(main) (visibleWindows: boolean) => void, clicked: @thread(main) (in id: String) => void): void {
    const events = new AppEvents({ opened: opened, reopened: reopened });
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
}

@thread(main)
class AppEvents implements WebKit.NSApplicationDelegate {
  opened: @thread(main) (in url: String) => void;
  reopened: @thread(main) (visibleWindows: boolean) => void;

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
}
