// Window actions by NSWindow.windowNumber. A window that's gone is left alone.

import AppKit from "AppKit/AppKit.h";
import { thread } from "std/thread";

@thread(main)
internal function found(window: isize): AppKit.NSWindow | null {
  return AppKit.NSApplication.sharedApplication.windowWithWindowNumber(window);
}

// Runs `act` with `bit` in the window's style mask, so a button the user
// can't use doesn't stop the app's own call; AppKit draws the buttons after
// the event, so the button never shows enabled.
@thread(main)
internal function allowing(native: AppKit.NSWindow, bit: AppKit.NSWindowStyleMask, act: @thread(main) (window: AppKit.NSWindow) => void): void {
  const had = (native.styleMask & bit) == bit;
  if (!had) native.styleMask = native.styleMask | bit;
  act(native);
  if (!had && (native.styleMask & bit) == bit) native.styleMask = native.styleMask ^ bit;
}

@thread(main)
export function minimize(window: isize): void {
  const native = found(window);
  if (native != null) allowing(native, AppKit.NSWindowStyleMaskMiniaturizable, move (window: AppKit.NSWindow) => window.miniaturize(null));
}

@thread(main)
export function zoom(window: isize): void {
  const native = found(window);
  if (native != null) native.zoom(null);
}

// Like the close button, after the current event: closing tears down views
// whose callback may be the caller.
@thread(main)
export function close(window: isize): void {
  const native = found(window);
  if (native != null) {
    AppKit.NSOperationQueue.mainQueue.addOperationWithBlock(move () => {
      allowing(native, AppKit.NSWindowStyleMaskClosable, move (window: AppKit.NSWindow) => window.performClose(null));
    });
  }
}

// After the current event, as close() is, and only if it's still open.
// NSWindow's close doesn't ask the delegate; AppWindow's ends the sheets
// first.
@thread(main)
export function destroy(window: isize): void {
  AppKit.NSOperationQueue.mainQueue.addOperationWithBlock(move () => {
    const native = found(window);
    if (native != null) native.close();
  });
}

// Brings the window and the app to the front. macOS may keep another app
// in front when the user wasn't acting in this one.
@thread(main)
export function focus(window: isize): void {
  const native = found(window);
  if (native == null) return;
  AppKit.NSApplication.sharedApplication.activate();
  native.makeKeyAndOrderFront(null);
}

// Like Window > Center: the middle of the screen's area outside the menu
// bar and Dock. (A new window opens where NSWindow.center puts it, a little
// above the middle, as Mac windows do.) The system's Center has no public
// API; this copies it.
@thread(main)
export function center(window: isize, animate: boolean): void {
  const native = found(window);
  if (native == null) return;
  let screen = native.screen;
  if (screen == null) screen = AppKit.NSScreen.mainScreen;
  if (screen == null) return;
  const target = centeredFrame(native.frame, screen.visibleFrame);
  if (animate) {
    slide(native, target);
  } else {
    native.setFrame(target, display: true);
  }
}

// `frame` moved to the middle of `area`. A window taller than the area keeps
// its top edge at the area's top, so its title bar stays reachable.
internal function centeredFrame(frame: AppKit.NSRect, area: AppKit.NSRect): AppKit.NSRect {
  const width = frame.size.width;
  const height = frame.size.height;
  const x = area.origin.x + (area.size.width - width) / 2;
  let y = area.origin.y + (area.size.height - height) / 2;
  if (height > area.size.height) y = area.origin.y + area.size.height - height;
  return AppKit.NSMakeRect(x, y, width, height);
}

// Moves a window to `frame` in a fixed time, by eye against Window > Center;
// AppKit's default grows with the distance moved.
@thread(main)
function slide(window: AppKit.NSWindow, frame: AppKit.NSRect): void {
  AppKit.NSAnimationContext.runAnimationGroup(move (context: AppKit.NSAnimationContext): void => {
    context.duration = 0.2;
    window.animator().setFrame(frame, display: true);
  });
}

// A page asks on mouse-down. By the time its message arrives, the app's
// current event is usually the press or a drag, but it can be another event
// while the button is still down. Then the drag starts from a press made at
// the mouse, as tao does. Once the button is up there's nothing to drag.
@thread(main)
export function startDragging(window: isize): void {
  const application = AppKit.NSApplication.sharedApplication;
  const native = found(window);
  if (native == null || (AppKit.NSEvent.pressedMouseButtons & 1) == 0) return;
  const event = application.currentEvent;
  if (event != null && (event.type == AppKit.NSEventTypeLeftMouseDown || event.type == AppKit.NSEventTypeLeftMouseDragged)) {
    native.performWindowDragWithEvent(event);
    return;
  }
  const press = AppKit.NSEvent.mouseEventWithType(
    AppKit.NSEventTypeLeftMouseDown,
    location: native.mouseLocationOutsideOfEventStream,
    modifierFlags: AppKit.NSEvent.modifierFlags,
    timestamp: AppKit.NSProcessInfo.processInfo.systemUptime,
    windowNumber: native.windowNumber,
    context: null,
    eventNumber: 0,
    clickCount: 1,
    pressure: 1
  );
  if (press != null) native.performWindowDragWithEvent(press);
}

// What double-clicking a title bar does, as set in System Settings > Desktop
// & Dock.
internal enum TitleBarAction {
  zoom,
  fill,
  minimize,
  nothing,
}

// The action for an AppleActionOnDoubleClick value. Any other value zooms,
// as in Chromium and Zed.
internal function titleBarAction(setting: String): TitleBarAction {
  if (setting == "Fill") return TitleBarAction.fill;
  if (setting == "Minimize") return TitleBarAction.minimize;
  if (setting == "None") return TitleBarAction.nothing;
  return TitleBarAction.zoom;
}

// Fill has no public API, so this copies Window > Fill as center copies
// Center.
@thread(main)
export function doubleClickTitleBar(window: isize): void {
  const native = found(window);
  if (native == null) return;
  let setting: String = "";   // unset zooms
  const stored = AppKit.NSUserDefaults.standardUserDefaults.stringForKey("AppleActionOnDoubleClick");
  if (stored != null) setting = stored;
  // The user's double-click: off where the button is.
  const zoomButton = native.standardWindowButton(AppKit.NSWindowZoomButton);
  const zooms = zoomButton == null || zoomButton.enabled;
  match (titleBarAction(setting)) {
    zoom => {
      if (zooms) native.zoom(null);
    }
    minimize => {
      const bit = AppKit.NSWindowStyleMaskMiniaturizable;
      if ((native.styleMask & bit) == bit) native.miniaturize(null);
    }
    nothing => {}
    fill => {
      if (!zooms) return;
      let screen = native.screen;
      if (screen == null) screen = AppKit.NSScreen.mainScreen;
      // shortcut: ignores "Tiled windows have margins"; inset by the margin
      // if Fill looks off next to the system's.
      if (screen != null) slide(native, screen.visibleFrame);
    }
  }
}
