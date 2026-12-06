// Windows are built but never ordered front, and WebViews load nothing, so
// nothing shows on screen.
import { expect } from "std/test";
import { thread } from "std/thread";
import AppKit from "AppKit/AppKit.h";
import WebKit from "WebKit/WebKit.h";
import { makeWebView } from "../src/macos/page.zs";
import { pageSpecOf } from "../src/view.zs";
import { makeWindow } from "../src/macos/views.zs";
import { TitleBarAction, centeredFrame, titleBarAction } from "../src/macos/window.zs";
import { Color, Spacer, TitleBar, WebView, Window, WindowRef, specOf } from "../src/zapp.zs";

function has(in window: WebKit.NSWindow, mask: WebKit.NSWindowStyleMask): boolean on thread.main {
  return (window.styleMask & mask) == mask;
}

test "a default window is titled, resizable, and has no minimum" on thread.main {
  const options = Window({ title: () => "", content: Spacer() });
  const spec = specOf(in options);
  const native: WebKit.NSWindow = makeWindow(in spec);
  expect(has(in native, WebKit.NSWindowStyleMaskTitled)).toEqual(true);
  expect(has(in native, WebKit.NSWindowStyleMaskResizable)).toEqual(true);
  expect(has(in native, WebKit.NSWindowStyleMaskFullSizeContentView)).toEqual(false);
  expect(native.titlebarAppearsTransparent).toEqual(false);
  const content = native.contentRectForFrameRect(native.frame);
  expect(content.size.width).toEqual(800.0);
  expect(native.contentMinSize.width).toEqual(0.0);
}

test "minWidth and minHeight set the content's minimum and grow a smaller start" on thread.main {
  const options = Window({ title: () => "", width: 300, height: 500, minWidth: 480, minHeight: 320, content: Spacer() });
  const spec = specOf(in options);
  const native: WebKit.NSWindow = makeWindow(in spec);
  expect(native.contentMinSize.width).toEqual(480.0);
  expect(native.contentMinSize.height).toEqual(320.0);
  const content = native.contentRectForFrameRect(native.frame);
  expect(content.size.width).toEqual(480.0);
  expect(content.size.height).toEqual(500.0);
}

test "resizable: false drops the resize style" on thread.main {
  const options = Window({ title: () => "", resizable: false, content: Spacer() });
  const spec = specOf(in options);
  const native: WebKit.NSWindow = makeWindow(in spec);
  expect(has(in native, WebKit.NSWindowStyleMaskResizable)).toEqual(false);
  expect(has(in native, WebKit.NSWindowStyleMaskClosable)).toEqual(true);
}

test "a hidden title bar puts the content under it and hides the title" on thread.main {
  const options = Window({ title: () => "", titleBar: TitleBar.hidden, content: Spacer() });
  const spec = specOf(in options);
  const native: WebKit.NSWindow = makeWindow(in spec);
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
  ref.center({ animate: true });
  ref.focus();
  ref.close();
  const options = Window({ title: () => "", ref: ref, content: Spacer() });
  expect(options.width).toEqual(800.0);
}

test "center puts a window in the middle of the area outside the menu bar and Dock" on thread.main {
  // A 1440x900 screen with a 25-point menu bar on top and a 75-point Dock below.
  const area = AppKit.NSMakeRect(0, 75, 1440, 800);
  const centered = centeredFrame(AppKit.NSMakeRect(10, 10, 400, 300), area);
  expect(centered.origin.x).toEqual(520.0);
  expect(centered.origin.y).toEqual(325.0);
  expect(centered.size.width).toEqual(400.0);
  expect(centered.size.height).toEqual(300.0);
  // Taller than the area: the top edge stays at the area's top.
  const tall = centeredFrame(AppKit.NSMakeRect(0, 0, 400, 1000), area);
  expect(tall.origin.y).toEqual(-125.0);
  expect(tall.origin.y + tall.size.height).toEqual(875.0);
}

test "a title bar double click follows the System Settings value; anything else zooms" on thread.main {
  expect(titleBarAction("Fill") == TitleBarAction.fill).toEqual(true);
  expect(titleBarAction("Minimize") == TitleBarAction.minimize).toEqual(true);
  expect(titleBarAction("None") == TitleBarAction.nothing).toEqual(true);
  expect(titleBarAction("Maximize") == TitleBarAction.zoom).toEqual(true);
  expect(titleBarAction("") == TitleBarAction.zoom).toEqual(true);
  expect(titleBarAction("Squish") == TitleBarAction.zoom).toEqual(true);
}

test "a default WebView isn't inspectable, unzoomed, unpinchable, and keeps WebKit's user agent" on thread.main {
  const web = WebView({ entry: "web/index.html" });
  const configuration = WebKit.WKWebViewConfiguration.new();
  const spec = pageSpecOf(in web);
  const view: WebKit.WKWebView = makeWebView(in spec, configuration);
  expect(view.inspectable).toEqual(false);
  expect(view.pageZoom).toEqual(1.0);
  expect(view.allowsMagnification).toEqual(false);
  const agent = view.customUserAgent;   // WebKit's default is empty: no override
  if (agent != null) {
    const text: String = agent;
    expect(text).toEqual("");
  }
  const kept = configuration.applicationNameForUserAgent;
  const fresh = WebKit.WKWebViewConfiguration.new().applicationNameForUserAgent;
  if (kept != null && fresh != null) {
    const text: String = kept;
    const expected: String = fresh;
    expect(text).toEqual(expected);
  } else {
    expect(kept == null && fresh == null).toEqual(true);
  }
}

// WebKit keeps 8 bits a channel.
function near(value: f64, expected: f64): boolean {
  const difference = value - expected;
  return difference < 0.005 && difference > -0.005;
}

test "WebView options reach the WebView and its configuration" on thread.main {
  const web = WebView({
    entry: "web/index.html",
    inspectable: true,
    zoom: 1.25,
    pinchToZoom: true,
    underPageColor: Color({ red: 0.25, green: 0.5, blue: 0.75 }),
    userAgent: "Notes/2.0",
    userAgentSuffix: "Notes/1.0",
  });
  const configuration = WebKit.WKWebViewConfiguration.new();
  const spec = pageSpecOf(in web);
  const view: WebKit.WKWebView = makeWebView(in spec, configuration);
  expect(view.inspectable).toEqual(true);
  expect(view.pageZoom).toEqual(1.25);
  expect(view.allowsMagnification).toEqual(true);
  const agent = view.customUserAgent;
  expect(agent != null).toEqual(true);
  if (agent != null) {
    const text: String = agent;
    expect(text).toEqual("Notes/2.0");
  }
  const suffix = configuration.applicationNameForUserAgent;
  expect(suffix != null).toEqual(true);
  if (suffix != null) {
    const text: String = suffix;
    expect(text).toEqual("Notes/1.0");
  }
  const under = view.underPageBackgroundColor;
  expect(under != null).toEqual(true);
  if (under != null) {
    const color = under.colorUsingColorSpace(WebKit.NSColorSpace.sRGBColorSpace);
    expect(color != null).toEqual(true);
    if (color != null) {
      expect(near(color.redComponent, 0.25)).toEqual(true);
      expect(near(color.greenComponent, 0.5)).toEqual(true);
      expect(near(color.blueComponent, 0.75)).toEqual(true);
      expect(near(color.alphaComponent, 1.0)).toEqual(true);
    }
  }
}
