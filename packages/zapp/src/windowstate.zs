// A window's state as two-way signals (Window.fullscreen, minimized, zoomed,
// focused), like TextField.value: the window writes each one when the user
// changes it, and setting one moves the window. The window wins: after a
// change, every signal holds what the window shows.

import WebKit from "WebKit/WebKit.h";
import { thread } from "std/thread";
import { Signal } from "signals";

export class WindowEvents on thread.main implements WebKit.NSWindowDelegate {
  window: WebKit.NSWindow;
  fullscreen: Option<Signal<boolean>>;
  minimized: Option<Signal<boolean>>;
  zoomed: Option<Signal<boolean>>;
  focused: Option<Signal<boolean>>;
  settle: () => void on thread.main;

  function didMiniaturize(in notification: WebKit.NSNotification): void as "windowDidMiniaturize:" {
    this.update();
  }

  function didDeminiaturize(in notification: WebKit.NSNotification): void as "windowDidDeminiaturize:" {
    this.update();
  }

  function didEnterFullScreen(in notification: WebKit.NSNotification): void as "windowDidEnterFullScreen:" {
    this.update();
  }

  function didExitFullScreen(in notification: WebKit.NSNotification): void as "windowDidExitFullScreen:" {
    this.update();
  }

  // Zooming resizes the window.
  function didResize(in notification: WebKit.NSNotification): void as "windowDidResize:" {
    this.update();
  }

  function didBecomeKey(in notification: WebKit.NSNotification): void as "windowDidBecomeKey:" {
    this.update();
  }

  function didResignKey(in notification: WebKit.NSNotification): void as "windowDidResignKey:" {
    this.update();
  }

  // Sets each signal that differs from the window, then settles once.
  function update(): void {
    const window = this.window;
    let changed = false;
    match (in this.fullscreen) {
      some(signal) => {
        changed = report(in signal, isFullscreen(in window)) || changed;
      }
      none => {}
    }
    match (in this.minimized) {
      some(signal) => {
        changed = report(in signal, window.miniaturized) || changed;
      }
      none => {}
    }
    match (in this.zoomed) {
      some(signal) => {
        changed = report(in signal, window.zoomed) || changed;
      }
      none => {}
    }
    match (in this.focused) {
      some(signal) => {
        changed = report(in signal, window.keyWindow) || changed;
      }
      none => {}
    }
    if (changed) {
      const settle = this.settle;
      settle();
    }
  }

  // One effect per two-way signal, moving the window when the signal
  // differs. focused has none: setting it doesn't take focus.
  function effects(): Array<() => void> {
    let items = Array<() => void>();
    match (in this.fullscreen) {
      some(signal) => {
        const wanted = signal;
        const target = this.window;
        items.push(move (): void => {
          if (wanted.get() != isFullscreen(in target)) target.toggleFullScreen(null);
        });
      }
      none => {}
    }
    match (in this.minimized) {
      some(signal) => {
        const wanted = signal;
        const target = this.window;
        items.push(move (): void => {
          const want = wanted.get();
          if (want && !target.miniaturized) target.miniaturize(null);
          if (!want && target.miniaturized) target.deminiaturize(null);
        });
      }
      none => {}
    }
    match (in this.zoomed) {
      some(signal) => {
        const wanted = signal;
        const target = this.window;
        items.push(move (): void => {
          if (wanted.get() != target.zoomed) target.zoom(null);
        });
      }
      none => {}
    }
    return items;
  }
}

function report(in signal: Signal<boolean>, actual: boolean): boolean on thread.main {
  if (signal.get() == actual) return false;
  signal.set(actual);
  return true;
}

function isFullscreen(in window: WebKit.NSWindow): boolean {
  return (window.styleMask & WebKit.NSWindowStyleMaskFullScreen) == WebKit.NSWindowStyleMaskFullScreen;
}
