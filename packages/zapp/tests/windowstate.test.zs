// The window's events writing its state signals. The window is never shown,
// so it is never full screen, minimized, or key.
import { expect } from "std/test";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { Runtime, RuntimeOptions } from "signals";
import { WindowEvents } from "../src/windowstate.zs";

class Settles {
  count: i32;

  function add(inout this): void {
    this.count = this.count + 1;
  }
}

function hidden(): WebKit.NSWindow on thread.main {
  return WebKit.NSWindow.alloc().initWithContentRect(
    WebKit.NSMakeRect(0, 0, 200, 100),
    styleMask: WebKit.NSWindowStyleMaskTitled,
    backing: WebKit.NSBackingStoreBuffered,
    defer: false
  );
}

test "an event sets each signal that differs from the window, then settles once" on thread.main {
  const rt = new Runtime(RuntimeOptions());
  const fullscreen = rt.signal(true);
  const minimized = rt.signal(true);
  const focused = rt.signal(false);
  const settles = new Settles({ count: 0 });
  const events = new WindowEvents({
    window: hidden(),
    fullscreen: Option.some(fullscreen),
    minimized: Option.some(minimized),
    zoomed: Option.none,
    focused: Option.some(focused),
    settle: move (): void => settles.add(),
  });
  events.update();
  rt.flush();
  expect(fullscreen.get()).toEqual(false);
  expect(minimized.get()).toEqual(false);
  expect(focused.get()).toEqual(false);
  expect(settles.count).toEqual(1);
  events.update();
  rt.flush();
  expect(settles.count).toEqual(1);
}
