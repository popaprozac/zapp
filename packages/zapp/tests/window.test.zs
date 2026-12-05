// Windows are built but never ordered front, so nothing shows on screen.
import { expect } from "std/test";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { TitleBar, View, Window, WindowRef, centeredFrame, makeWindow } from "../src/zapp.zs";

function has(in window: WebKit.NSWindow, mask: WebKit.NSWindowStyleMask): boolean on thread.main {
  return (window.styleMask & mask) == mask;
}

test "a default window is titled, resizable, and has no minimum" on thread.main {
  const options = Window({ title: () => "", content: View.spacer });
  const native: WebKit.NSWindow = makeWindow(in options);
  expect(has(in native, WebKit.NSWindowStyleMaskTitled)).toEqual(true);
  expect(has(in native, WebKit.NSWindowStyleMaskResizable)).toEqual(true);
  expect(has(in native, WebKit.NSWindowStyleMaskFullSizeContentView)).toEqual(false);
  expect(native.titlebarAppearsTransparent).toEqual(false);
  const content = native.contentRectForFrameRect(native.frame);
  expect(content.size.width).toEqual(800.0);
  expect(native.contentMinSize.width).toEqual(0.0);
}

test "minWidth and minHeight set the content's minimum and grow a smaller start" on thread.main {
  const options = Window({ title: () => "", width: 300, height: 500, minWidth: 480, minHeight: 320, content: View.spacer });
  const native: WebKit.NSWindow = makeWindow(in options);
  expect(native.contentMinSize.width).toEqual(480.0);
  expect(native.contentMinSize.height).toEqual(320.0);
  const content = native.contentRectForFrameRect(native.frame);
  expect(content.size.width).toEqual(480.0);
  expect(content.size.height).toEqual(500.0);
}

test "resizable: false drops the resize style" on thread.main {
  const options = Window({ title: () => "", resizable: false, content: View.spacer });
  const native: WebKit.NSWindow = makeWindow(in options);
  expect(has(in native, WebKit.NSWindowStyleMaskResizable)).toEqual(false);
  expect(has(in native, WebKit.NSWindowStyleMaskClosable)).toEqual(true);
}

test "a hidden title bar puts the content under it and hides the title" on thread.main {
  const options = Window({ title: () => "", titleBar: TitleBar.hidden, content: View.spacer });
  const native: WebKit.NSWindow = makeWindow(in options);
  expect(has(in native, WebKit.NSWindowStyleMaskFullSizeContentView)).toEqual(true);
  expect(native.titlebarAppearsTransparent).toEqual(true);
  expect(native.titleVisibility == WebKit.NSWindowTitleHidden).toEqual(true);
}

// Bound refs act on a shown window, so they're checked on screen.
test "a ref does nothing before its window opens" on thread.main {
  const ref = new WindowRef();
  ref.minimize();
  ref.zoom();
  ref.center();
  ref.focus();
  ref.close();
  const options = Window({ title: () => "", ref: ref, content: View.spacer });
  expect(options.width).toEqual(800.0);
}

test "center puts a window in the middle of the area outside the menu bar and Dock" on thread.main {
  // A 1440x900 screen with a 25-point menu bar on top and a 75-point Dock below.
  const area = WebKit.NSMakeRect(0, 75, 1440, 800);
  const centered = centeredFrame(WebKit.NSMakeRect(10, 10, 400, 300), area);
  expect(centered.origin.x).toEqual(520.0);
  expect(centered.origin.y).toEqual(325.0);
  expect(centered.size.width).toEqual(400.0);
  expect(centered.size.height).toEqual(300.0);
  // Taller than the area: the top edge stays at the area's top.
  const tall = centeredFrame(WebKit.NSMakeRect(0, 0, 400, 1000), area);
  expect(tall.origin.y).toEqual(-125.0);
  expect(tall.origin.y + tall.size.height).toEqual(875.0);
}
