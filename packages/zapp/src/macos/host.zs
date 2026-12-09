// The macOS Host: the AppKit application, its menu bar, and its windows.
// Making one makes the process a regular app (Dock icon, menu bar).

import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { Host, NativeWindow, WindowSpec } from "../host.zs";
import { Menu } from "../menu.zs";
import { addFontFile } from "./font.zs";
import { NativeMenu, installMenuBar } from "./menu.zs";
import { MacWindow } from "./views.zs";

export class MacHost on thread.main implements Host {
  private bar: Option<NativeMenu>;

  constructor() {
    this.bar = Option.none;
    const application = WebKit.NSApplication.sharedApplication;
    application.setActivationPolicy(WebKit.NSApplicationActivationPolicyRegular);
  }

  function setMenuBar(inout this, in menu: Menu, settle: () => void on thread.main, quit: () => void on thread.main): void {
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

  function later(run: () => void on thread.main): void {
    WebKit.NSOperationQueue.mainQueue.addOperationWithBlock(move () => run());
  }
}
