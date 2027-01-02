// Windows are built but never ordered front, and WebViews load nothing, so
// nothing shows on screen.
import math from "std/math";
import objc from "std/objc";
import { TextBuffer } from "std/text";
import { Channel, OneshotSender } from "std/channel";
import { expect } from "std/test";
import { thread } from "std/thread";
import AppKit from "AppKit/AppKit.h";
import WebKit from "WebKit/WebKit.h";
import { Runtime, RuntimeOptions } from "signals";
import { Frame, Insets, Length, Node, Position, Proposal, Size, Stack, Style, layout } from "layout";
import { makeWebView, pageFolder } from "../src/macos/page.zs";
import { storeId } from "../src/storage.zs";
import { pageSpecOf } from "../src/view.zs";
import { nsColor } from "../src/macos/color.zs";
import { DividerLight } from "../src/macos/divider.zs";
import { showFocused } from "../src/macos/focus.zs";
import { imageView, measureImage, nsImage } from "../src/macos/image.zs";
import { PressableView } from "../src/macos/pressable.zs";
import { nsControlSize, styleButton, tintButton } from "../src/macos/button.zs";
import { watchAppearance } from "../src/macos/screen.zs";
import { addFontFile, appFile, nsFont, symbolConfiguration } from "../src/macos/font.zs";
import { Inspector, Sidebar } from "../src/panes.zs";
import { PageWebView } from "../src/macos/page.zs";
import { FlippedView, MacWindow, interpolateFrame, makeWindow, movedTo, paintContainer, underButtons } from "../src/macos/views.zs";
import { nsTextAlignment } from "../src/macos/text.zs";
import { Animation, CalendarDate, Curve, ImageSource, Interaction, KeyPress, PaneLimits, PointerEvent, PointerMove, PressableRole, RowColumn, RowSelection, RowSpan, ToolbarGroup, ToolbarKind, ToolbarSlot, ViewId, WindowButton, WindowPane } from "../src/host.zs";
import { Icon } from "../src/icon.zs";
import { TitleBarAction, allowing, center, centeredFrame, titleBarAction, zoom } from "../src/macos/window.zs";
import { filePaths } from "../src/macos/drop.zs";
import { message } from "../src/macos/dialog.zs";
import { MessageOptions } from "../src/platform.zs";
import { Adaptive, App, Border, Box, ButtonKind, Color, ControlSize, CustomFont, Font, FontWeight, ImageScaling, MacMaterial, Materials, Rgb, Shadow, Spacer, SystemFont, Text, TextAlign, TextStyle, View, WebStorage, WebView, WindowBackground, specOf } from "../src/zapp.zs";
import { Covered, sameCovered } from "../src/titlebar.zs";
import { allowSeeThroughPages } from "../src/private.zs";
import { TitleBar, Window, WindowRef } from "../src/window.zs";
import { Key, Shortcut } from "../src/menu.zs";
import { WindowTree } from "../src/mount.zs";
import { Each, Overlay, Show, TextField } from "../src/view.zs";
import { Log, RecordingHost } from "./recording.zs";

@thread(main)
function has(in window: WebKit.NSWindow, mask: WebKit.NSWindowStyleMask): boolean {
  return (window.styleMask & mask) == mask;
}

@thread(main)
test "a default window is titled, resizable, and has no minimum" {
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

@thread(main)
test "minWidth and minHeight set the content's minimum and grow a smaller start" {
  const options = Window({ title: () => "", width: 300, height: 500, minWidth: 480, minHeight: 320, content: Spacer() });
  const spec = specOf(in options);
  const native: WebKit.NSWindow = makeWindow(in spec);
  expect(native.contentMinSize.width).toEqual(480.0);
  expect(native.contentMinSize.height).toEqual(320.0);
  const content = native.contentRectForFrameRect(native.frame);
  expect(content.size.width).toEqual(480.0);
  expect(content.size.height).toEqual(500.0);
}

@thread(main)
test "maxWidth and maxHeight set the content's maximum and shrink a larger start" {
  const options = Window({ title: () => "", width: 1200, height: 500, maxWidth: 900, content: Spacer() });
  const spec = specOf(in options);
  const native: WebKit.NSWindow = makeWindow(in spec);
  expect(native.contentMaxSize.width).toEqual(900.0);
  expect(native.contentMaxSize.height > 100000.0).toEqual(true);
  const content = native.contentRectForFrameRect(native.frame);
  expect(content.size.width).toEqual(900.0);
  expect(content.size.height).toEqual(500.0);
}

@thread(main)
test "setting a window's content size keeps its top-left corner" {
  const options = Window({ title: () => "", width: 400, height: 300, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native != null) {
    const before = native.frame;
    window.setContentSize(Size({ width: 600, height: 500 }));
    const after = native.frame;
    expect(window.contentSize().width).toEqual(f32(600));
    expect(window.contentSize().height).toEqual(f32(500));
    expect(after.origin.x).toEqual(before.origin.x);
    expect(after.origin.y + after.size.height).toEqual(before.origin.y + before.size.height);
  }
}

@thread(main)
test "resizable: false drops the resize style" {
  const options = Window({ title: () => "", resizable: false, content: Spacer() });
  const spec = specOf(in options);
  const native: WebKit.NSWindow = makeWindow(in spec);
  expect(has(in native, WebKit.NSWindowStyleMaskResizable)).toEqual(false);
  expect(has(in native, WebKit.NSWindowStyleMaskClosable)).toEqual(true);
}

@thread(main)
test "a hidden title bar puts the content under it and hides the title" {
  const options = Window({ title: () => "", titleBar: TitleBar.hidden, content: Spacer() });
  const spec = specOf(in options);
  const native: WebKit.NSWindow = makeWindow(in spec);
  expect(has(in native, WebKit.NSWindowStyleMaskFullSizeContentView)).toEqual(true);
  expect(native.titlebarAppearsTransparent).toEqual(true);
  expect(native.titleVisibility == WebKit.NSWindowTitleHidden).toEqual(true);
}

@thread(main)
test "no title bar hides the buttons and lets the content's background move the window" {
  const options = Window({ title: () => "", titleBar: TitleBar.none, content: Spacer() });
  const spec = specOf(in options);
  const native: WebKit.NSWindow = makeWindow(in spec);
  expect(has(in native, WebKit.NSWindowStyleMaskTitled)).toEqual(true);   // keeps corners, shadow and key focus
  expect(has(in native, WebKit.NSWindowStyleMaskFullSizeContentView)).toEqual(true);
  expect(native.titleVisibility == WebKit.NSWindowTitleHidden).toEqual(true);
  const close = native.standardWindowButton(WebKit.NSWindowCloseButton);
  const zoom = native.standardWindowButton(WebKit.NSWindowZoomButton);
  expect(close != null && close.hidden).toEqual(true);
  expect(zoom != null && zoom.hidden).toEqual(true);
  expect(native.movableByWindowBackground).toEqual(true);
}

// What the window's buttons are over of a view as large as its content.
@thread(main)
function overContent(in options: Window): Covered {
  const spec = specOf(in options);
  const window = makeWindow(in spec);
  const content = window.contentView;
  return content == null ? Covered() : underButtons(content);
}

@thread(main)
test "the traffic lights are over the start of what's under a hidden title bar, and over nothing under another" {
  const hidden = Window({ title: () => "", titleBar: TitleBar.hidden, content: Spacer() });
  const covered = overContent(in hidden);
  expect(covered.left > 50 && covered.left < 120).toEqual(true);
  expect(covered.right).toEqual(0);
  expect(covered.height > 20 && covered.height < 60).toEqual(true);
  const standard = Window({ title: () => "", content: Spacer() });
  expect(sameCovered(overContent(in standard), Covered())).toEqual(true);
  const none = Window({ title: () => "", titleBar: TitleBar.none, content: Spacer() });
  expect(sameCovered(overContent(in none), Covered())).toEqual(true);
}

@thread(main)
test "the user's close, minimize and zoom turn off and on; zoom stays off through a new style mask and takes full screen with it" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  const zoom = native.standardWindowButton(WebKit.NSWindowZoomButton);
  expect(zoom != null && zoom.enabled).toEqual(true);
  window.setButtonEnabled(WindowButton.zoom, false);
  expect(zoom != null && zoom.enabled).toEqual(false);
  const none = WebKit.NSWindowCollectionBehaviorFullScreenNone;
  expect((native.collectionBehavior & none) == none).toEqual(true);
  window.setButtonEnabled(WindowButton.close, false);
  window.setButtonEnabled(WindowButton.minimize, false);
  expect(has(in native, WebKit.NSWindowStyleMaskClosable)).toEqual(false);
  expect(has(in native, WebKit.NSWindowStyleMaskMiniaturizable)).toEqual(false);
  expect(zoom != null && zoom.enabled).toEqual(false);   // AppKit turns it back on with each style mask
  window.setButtonEnabled(WindowButton.close, true);
  window.setButtonEnabled(WindowButton.zoom, true);
  expect(has(in native, WebKit.NSWindowStyleMaskClosable)).toEqual(true);
  expect(zoom != null && zoom.enabled).toEqual(true);
  expect((native.collectionBehavior & none) == none).toEqual(false);
}

@thread(main)
test "zooming goes to AppKit's frame within the maximum, and back to where it was" {
  const options = Window({ title: () => "", width: 500, height: 400, maxWidth: 900, content: Spacer() });
  const window = new MacWindow(specOf(in options));
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  const start = native.frame;
  let round = 0;
  while (round < 2) {
    window.setZoomed(true);
    expect(native.zoomed).toEqual(true);
    expect(native.frame.size.width).toEqual(900.0);
    expect(native.frame.size.height > 400.0).toEqual(true);
    window.setZoomed(false);
    expect(native.zoomed).toEqual(false);
    expect(native.frame.origin.x == start.origin.x && native.frame.origin.y == start.origin.y).toEqual(true);
    expect(native.frame.size.width).toEqual(start.size.width);
    expect(native.frame.size.height).toEqual(start.size.height);
    round = round + 1;
  }
}

// What shows of each view of a window's content, outer first.
@thread(main)
function showing(in view: WebKit.NSView): String {
  let all = view.hidden ? "hidden" : view.alphaValue < 0.01 ? "unseen" : view.alphaValue < 1 ? "faint" : "shown";
  if (view instanceof WebKit.WKWebView) return `page ${all}${view.acceptsFirstResponder ? "" : " unfocusable"}${view.accessibilityHidden ? " silent" : ""}`;
  let index: usize = 0;
  while (index < view.subviews.count) {
    const child = view.subviews.objectAtIndex(index);
    if (child instanceof WebKit.NSView && !(child instanceof WebKit.NSBox)) all = `${all} (${showing(in child)})`;
    index = index + 1;
  }
  return all;
}

@thread(main)
test "in a hidden layer what holds a page stays, unseen and without the keyboard, and the rest hides" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  const content = native.contentView;
  expect(content != null).toEqual(true);
  if (content == null) return;
  const page = pageSpecOf(WebView({ entry: "web/missing.html" }));
  const layer = window.addLayer(window.content());
  window.setLayerHidden(layer, true);
  const box = window.addContainer(layer);
  const beside = window.addContainer(layer);
  const view = window.addWebView(box, in page, Option.none, (): void => {});
  expect(showing(in content)).toEqual("shown (unseen (page unseen unfocusable silent)) (hidden)");
  window.setBox(box, Box({ opacity: 0.5 }), Option.none);   // a look doesn't show it early
  expect(showing(in content)).toEqual("shown (unseen (page unseen unfocusable silent)) (hidden)");
  window.setFocus(view, true);   // it gets the keyboard as it shows
  expect(window.isFocused(view)).toEqual(false);
  window.setLayerHidden(layer, false);
  expect(showing(in content)).toEqual("shown (faint (page unseen)) (shown)");   // until the page's first frame
  expect(window.isFocused(view)).toEqual(true);
}

@thread(main)
test "always on top floats the window, and back" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  window.setAlwaysOnTop(true);
  expect(native.level == WebKit.NSFloatingWindowLevel).toEqual(true);
  window.setAlwaysOnTop(false);
  expect(native.level == WebKit.NSNormalWindowLevel).toEqual(true);
}

// How much the window's own color covers what's behind it.
@thread(main)
function alphaBehind(window: WebKit.NSWindow): f64 {
  const color = window.backgroundColor;
  return color == null ? 1.0 : color.alphaComponent;
}

@thread(main)
test "a window's background is clear, a material behind the content's own color, or AppKit's again" {
  const options = Window({ title: () => "", background: () => WindowBackground.clear, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  const clear = WindowBackground.clear;
  window.setBackground(in clear);
  expect(native.opaque).toEqual(false);
  expect(alphaBehind(native)).toEqual(0.0);
  expect(native.hasShadow).toEqual(false);
  window.setClickThrough(true);
  expect(native.ignoresMouseEvents).toEqual(true);

  const red = Color.rgb(Rgb({ red: 1, green: 0, blue: 0, alpha: 0.5 }));
  window.setBox(window.content(), Box({ background: red }), Option.none);
  expect(alphaBehind(native)).toEqual(0.5);
  expect(native.hasShadow).toEqual(true);
  expect(native.ignoresMouseEvents).toEqual(true);   // painting it doesn't end that

  const material = WindowBackground.material(Materials({ mac: MacMaterial.sidebar }));
  window.setBackground(in material);
  const pane = native.contentView;
  expect(pane != null).toEqual(true);
  if (pane == null) return;
  const shown = pane.subviews.objectAtIndex(0);
  expect(shown instanceof WebKit.NSVisualEffectView).toEqual(true);
  if (!(shown instanceof WebKit.NSVisualEffectView)) return;
  expect(shown.material == WebKit.NSVisualEffectMaterialSidebar).toEqual(true);
  expect(shown.hidden).toEqual(false);
  expect(shown.frame.size.width).toEqual(pane.bounds.size.width);
  expect(alphaBehind(native)).toEqual(1.0);   // the title bar's; the content's color is over the material

  const standard = WindowBackground.standard;
  window.setBackground(in standard);
  const bare = Box();
  window.setBox(window.content(), in bare, Option.none);
  expect(shown.hidden).toEqual(true);
  expect(native.opaque).toEqual(true);
  const again = native.backgroundColor;
  expect(again != null && again.isEqual(WebKit.NSColor.windowBackgroundColor)).toEqual(true);
}

// Bound refs act on a shown window, so they're checked on screen.
@thread(main)
test "a zoom transition eases from its start frame to its target" {
  const start = WebKit.NSMakeRect(0, 0, 400, 300);
  const target = WebKit.NSMakeRect(100, 50, 800, 700);
  expect(interpolateFrame(start, target, -0.5).size.width).toEqual(400.0);
  expect(interpolateFrame(start, target, 0.25).size.width).toEqual(425.0);   // eased: a sixteenth of the way
  const middle = interpolateFrame(start, target, 0.5);
  expect(middle.origin.x).toEqual(50.0);
  expect(middle.origin.y).toEqual(25.0);
  expect(middle.size.width).toEqual(600.0);
  expect(middle.size.height).toEqual(500.0);
  expect(interpolateFrame(start, target, 0.75).size.width).toEqual(775.0);
  expect(interpolateFrame(start, target, 1.5).size.height).toEqual(700.0);
}

@thread(main)
test "a hidden window zooms and unzooms at once, back to its own frame" {
  const options = Window({ title: () => "Zoom", content: Spacer() });
  const spec = specOf(in options);
  const native: WebKit.NSWindow = makeWindow(in spec);
  native.setFrame(WebKit.NSMakeRect(120, 140, 400, 300), display: false);
  const before = native.frame;
  native.zoom(null);
  expect(native.zoomed).toEqual(true);
  expect(native.frame.size.width > before.size.width).toEqual(true);
  native.zoom(null);
  expect(native.zoomed).toEqual(false);
  const after = native.frame;
  expect(after.origin.x).toEqual(before.origin.x);
  expect(after.origin.y).toEqual(before.origin.y);
  expect(after.size.width).toEqual(before.size.width);
  expect(after.size.height).toEqual(before.size.height);
  native.close();
}

// The animated path runs only on screen; Zach checks it there.
@thread(main)
test "a hidden window moved after a zoom and unzoom unzooms back to where it was moved" {
  const options = Window({ title: () => "Zoom", content: Spacer() });
  const spec = specOf(in options);
  const native: WebKit.NSWindow = makeWindow(in spec);
  native.setFrame(WebKit.NSMakeRect(120, 140, 400, 300), display: false);
  native.zoom(null);
  native.zoom(null);
  native.setFrameOrigin(WebKit.NSMakePoint(300, 200));
  native.zoom(null);
  native.zoom(null);
  expect(native.frame.origin.x).toEqual(300.0);
  expect(native.frame.origin.y).toEqual(200.0);
  native.close();
}

@thread(main)
test "an animated frame change on a hidden window applies at once" {
  const options = Window({ title: () => "Resize", content: Spacer() });
  const spec = specOf(in options);
  const native: WebKit.NSWindow = makeWindow(in spec);
  native.setFrame(WebKit.NSMakeRect(100, 100, 500, 400), display: false, animate: true);
  expect(native.frame.size.width).toEqual(500.0);
  expect(native.frame.size.height).toEqual(400.0);
  native.close();
}

// What each sheet's dialog answered, in order.
@thread(main)
class Ended {
  answers: Array<String>;

  function add(inout this, in answer: Option<usize>): void {
    match (answer) {
      some(index) => this.answers.push(`${index}`);
      none => this.answers.push("none");
    }
  }
}

@thread(main)
test "closing a window ends its sheets, so each dialog answers none" {
  const options = Window({ title: () => "", content: Spacer() });
  const spec = specOf(in options);
  const native = makeWindow(in spec);
  native.releasedWhenClosed = false;
  let ended = new Ended({ answers: Array<String>() });
  const ask = MessageOptions({ message: "Save changes?" });
  message(in ask, native.windowNumber, move (answer: Option<usize>): void => ended.add(in answer));
  message(in ask, native.windowNumber, move (answer: Option<usize>): void => ended.add(in answer));   // queued behind the first
  expect(ended.answers.length).toEqual(usize(0));
  native.close();
  expect(ended.answers.length).toEqual(usize(2));
  expect(ended.answers[0]).toEqual("none");
  expect(ended.answers[1]).toEqual("none");
}

// What a window's close callbacks saw.
@thread(main)
class CloseCount {
  asked: usize;
  closed: usize;
}

@thread(main)
test "with the user's close off, Close doesn't ask the window; the app's close still does" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  let count = new CloseCount({ asked: 0, closed: 0 });
  const asks = count;
  window.listen(
    move (): void => {},
    move (): void => {},
    move (): void => {},
    move (): boolean => {
      let seen = asks;
      seen.asked = seen.asked + 1;
      return false;
    }
  );
  window.setButtonEnabled(WindowButton.close, false);
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  native.performClose(null);   // the menu's Close and Cmd-W
  expect(count.asked).toEqual(usize(0));
  allowing(native, AppKit.NSWindowStyleMaskClosable, move (each: AppKit.NSWindow): void => each.performClose(null));
  expect(count.asked).toEqual(usize(1));
  expect(has(in native, WebKit.NSWindowStyleMaskClosable)).toEqual(false);   // still off for the user
}

@thread(main)
test "the close button asks the window first; close() itself, as destroy uses, doesn't" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  let count = new CloseCount({ asked: 0, closed: 0 });
  const asks = count;
  const closes = count;
  window.listen(
    move (): void => {},
    move (): void => {
      let seen = closes;
      seen.closed = seen.closed + 1;
    },
    move (): void => {},
    move (): boolean => {
      let seen = asks;
      seen.asked = seen.asked + 1;
      return false;
    }
  );
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native != null) {
    native.performClose(null);
    expect(count.asked).toEqual(usize(1));
    expect(count.closed).toEqual(usize(0));
    native.close();
    expect(count.asked).toEqual(usize(1));
    expect(count.closed).toEqual(usize(1));
  }
}

@thread(main)
test "a ref does nothing before its window opens" {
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

@thread(main)
test "center puts a window in the middle of the area outside the menu bar and Dock" {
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

@thread(main)
test "a title bar double click follows the System Settings value; anything else zooms" {
  expect(titleBarAction("Fill") == TitleBarAction.fill).toEqual(true);
  expect(titleBarAction("Minimize") == TitleBarAction.minimize).toEqual(true);
  expect(titleBarAction("None") == TitleBarAction.nothing).toEqual(true);
  expect(titleBarAction("Maximize") == TitleBarAction.zoom).toEqual(true);
  expect(titleBarAction("") == TitleBarAction.zoom).toEqual(true);
  expect(titleBarAction("Squish") == TitleBarAction.zoom).toEqual(true);
}

@thread(main)
test "an app's font file is in Resources when bundled, else in the working folder" {
  const path = "fonts/Archivo.ttf";
  expect(appFile(in path, Option.none)).toEqual("fonts/Archivo.ttf");
  expect(appFile(in path, Option.some("/Applications/Demo.app/Contents/Resources"))).toEqual("/Applications/Demo.app/Contents/Resources/fonts/Archivo.ttf");
}

@thread(main)
test "a missing font file adds nothing, and its family stays the system font" {
  const missing = "fonts/No Such Font.ttf";
  addFontFile(in missing);
  const custom = Font.custom(CustomFont({ family: "No Such Font", size: 14 }));
  const font = nsFont(in custom);
  expect(font.isEqual(WebKit.NSFont.systemFontOfSize(14))).toEqual(true);
}

// WebKit's private Inspect Element preference.
@thread(main)
function developerExtras(configuration: WebKit.WKWebViewConfiguration): boolean {
  const value = configuration.preferences.valueForKey("developerExtrasEnabled");
  if (value instanceof WebKit.NSNumber) return value.boolValue;
  return false;
}

@thread(main)
test "a default WebView isn't inspectable, unzoomed, unpinchable, and keeps WebKit's user agent" {
  const web = WebView({ entry: "web/index.html" });
  const configuration = WebKit.WKWebViewConfiguration.new();
  const spec = pageSpecOf(in web);
  const view: WebKit.WKWebView = makeWebView(in spec, configuration, false);
  expect(view.inspectable).toEqual(false);
  expect(developerExtras(configuration)).toEqual(false);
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

@thread(main)
test "a WebView keeps the app's shared store unless it asks for an ephemeral one" {
  const shared = WebView({ entry: "web/index.html" });
  const configuration = WebKit.WKWebViewConfiguration.new();
  const spec = pageSpecOf(in shared);
  const view: WebKit.WKWebView = makeWebView(in spec, configuration, false);
  const store = view.configuration.websiteDataStore;
  expect(store.persistent).toEqual(true);
  expect(store.identifier == null).toEqual(true);   // the default store has no id
  const ephemeral = WebView({ entry: "web/index.html", storage: WebStorage.ephemeral });
  const fresh = WebKit.WKWebViewConfiguration.new();
  const ephemeralSpec = pageSpecOf(in ephemeral);
  const kept: WebKit.WKWebView = makeWebView(in ephemeralSpec, fresh, false);
  expect(kept.configuration.websiteDataStore.persistent).toEqual(false);
}

// A named store isn't made here: WebKit would make its folder on disk.
test "a named store's id is a version 8 UUID that stays the same for its name" {
  expect(storeId("account-1")).toEqual("de637fc2-4868-8e56-ba7e-3bd88d1232fb");
  expect(storeId("work")).toEqual(storeId("work"));
  expect(storeId("work") == storeId("Work")).toEqual(false);
  const id = storeId("");
  expect(id.byteLength).toEqual(36);
  expect(id.byteAt(14)).toEqual(56);   // "8": version 8
}

@thread(main)
test "in dev mode a default WebView is inspectable and has Inspect Element" {
  const web = WebView({ entry: "web/index.html" });
  const configuration = WebKit.WKWebViewConfiguration.new();
  const spec = pageSpecOf(in web);
  const view: WebKit.WKWebView = makeWebView(in spec, configuration, true);
  expect(view.inspectable).toEqual(true);
  expect(developerExtras(configuration)).toEqual(true);
}

// WebKit keeps 8 bits a channel.
function near(value: f64, expected: f64): boolean {
  const difference = value - expected;
  return difference < 0.005 && difference > -0.005;
}

@thread(main)
test "WebView options reach the WebView and its configuration" {
  const web = WebView({
    entry: "web/index.html",
    inspectable: true,
    pinchToZoom: true,
    underPageColor: Color.rgb(Rgb({ red: 0.25, green: 0.5, blue: 0.75 })),
    userAgent: "Notes/2.0",
    userAgentSuffix: "Notes/1.0",
  });
  const configuration = WebKit.WKWebViewConfiguration.new();
  const spec = pageSpecOf(in web);
  const view: WebKit.WKWebView = makeWebView(in spec, configuration, false);
  expect(view.inspectable).toEqual(true);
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

@thread(main)
test "a page paints white until the app allows a clear one" {
  const web = WebView({ entry: "web/index.html", background: Color.clear });
  const spec = pageSpecOf(in web);
  const refused = makeWebView(in spec, WebKit.WKWebViewConfiguration.new(), false);
  const before = refused.valueForKey("drawsBackground");
  expect(before instanceof WebKit.NSNumber && before.boolValue).toEqual(true);
  allowSeeThroughPages();
  allowSeeThroughPages();   // again does nothing
  const allowed = makeWebView(in spec, WebKit.WKWebViewConfiguration.new(), false);
  const after = allowed.valueForKey("drawsBackground");
  expect(after instanceof WebKit.NSNumber && !after.boolValue).toEqual(true);
}

test "a page's files come from its entry's folder, inside the bundle's Resources when there is one" {
  const nested = "web/index.html";
  const top = "index.html";
  expect(pageFolder(in nested, Option.none)).toEqual("web");
  expect(pageFolder(in top, Option.none)).toEqual(".");
  expect(pageFolder(in nested, Option.some("/Applications/Demo.app/Contents/Resources"))).toEqual("/Applications/Demo.app/Contents/Resources/web");
  expect(pageFolder(in top, Option.some("/Applications/Demo.app/Contents/Resources"))).toEqual("/Applications/Demo.app/Contents/Resources");
}

@thread(main)
test "a box paints a container's backdrop below its children with AppKit's colors" {
  const view = new FlippedView(WebKit.NSMakeRect(0, 0, 0, 0));
  view.addSubview(WebKit.NSTextField.labelWithString("Inbox"));
  const card = Box({ background: Color.surface, border: Border({ width: 1 }), radius: 10, shadow: Shadow.small });
  paintContainer(view, in card);
  view.frame = WebKit.NSMakeRect(0, 0, 200, 100);
  expect(view.subviews.count).toEqual(2);
  const first = view.subviews.objectAtIndex(0);
  expect(first instanceof WebKit.NSBox).toEqual(true);
  if (first instanceof WebKit.NSBox) {
    expect(first.boxType == WebKit.NSBoxCustom).toEqual(true);
    expect(first.fillColor.isEqual(WebKit.NSColor.clearColor)).toEqual(false);
    expect(first.borderColor.isEqual(WebKit.NSColor.separatorColor)).toEqual(true);
    expect(first.borderWidth).toEqual(1.0);
    expect(first.cornerRadius).toEqual(10.0);
    expect(first.shadow != null).toEqual(true);
    expect(first.frame.size.width).toEqual(200.0);
    expect(first.frame.size.height).toEqual(100.0);
  }
  const plain = Box();
  paintContainer(view, in plain);
  expect(view.subviews.count).toEqual(2);
  const again = view.subviews.objectAtIndex(0);
  if (again instanceof WebKit.NSBox) {
    expect(again.fillColor.isEqual(WebKit.NSColor.clearColor)).toEqual(true);
    expect(again.shadow == null).toEqual(true);
  }
}

@thread(main)
test "a box's opacity fades the container with its children" {
  const view = new FlippedView(WebKit.NSMakeRect(0, 0, 0, 0));
  view.addSubview(WebKit.NSTextField.labelWithString("Inbox"));
  const faded = Box({ background: Color.surface, opacity: 0.5 });
  paintContainer(view, in faded);
  expect(view.alphaValue).toEqual(0.5);
  const solid = Box({ background: Color.surface });
  paintContainer(view, in solid);
  expect(view.alphaValue).toEqual(1.0);
}

@thread(main)
test "a view keeps its opacity as its box changes and its layer hides, and a page's waits for its first frame" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  const content = native.contentView;
  expect(content != null).toEqual(true);
  if (content == null) return;
  const layer = window.addLayer(window.content());
  const box = window.addContainer(layer);
  const page = pageSpecOf(WebView({ entry: "web/missing.html" }));
  const view = window.addWebView(box, in page, Option.none, (): void => {});
  window.setOpacity(box, 0.5, Option.none);
  window.setBox(box, Box({ opacity: 0.5 }), Option.none);
  const shown = content.subviews.objectAtIndex(0);
  expect(shown instanceof FlippedView).toEqual(true);
  if (!(shown instanceof FlippedView)) return;
  expect(shown.alphaValue).toEqual(0.25);
  window.setLayerHidden(layer, true);
  window.setLayerHidden(layer, false);
  expect(shown.alphaValue).toEqual(0.25);
  const inner = shown.subviews.lastObject;
  expect(inner instanceof PageWebView).toEqual(true);
  if (!(inner instanceof PageWebView)) return;
  let web = inner;
  window.setOpacity(view, 0.5, Option.none);
  expect(web.alphaValue < 0.1).toEqual(true);
  web.draw();
  expect(web.shows()).toEqual(0.5);
}

// The texts `holder` draws, the lowest first.
@thread(main)
function drawnIn(in holder: WebKit.NSView): String {
  const views = holder.subviews;
  let all = "";
  let index: usize = 0;
  while (index < views.count) {
    const view = views.objectAtIndex(index);
    if (view instanceof WebKit.NSTextField) all = `${all}${view.stringValue}`;
    index = index + 1;
  }
  return all;
}

@thread(main)
test "what Show and Each add or move later is drawn where it's written, and keeps the keyboard" {
  const options = Window({ title: () => "", content: Spacer() });
  const window = new MacWindow(specOf(in options));
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  const rt = new Runtime(RuntimeOptions());
  const first = rt.signal(false);
  const inner = rt.signal(false);
  const last = rt.signal(false);
  const items = rt.signal(Array<String>("1", "2", "3"));
  const said = rt.signal("3");
  const content: View = Overlay({ children: Array<View>(
    Show({ when: move () => first.get(), child: (): View => Text({ value: () => "a" }) }),
    Text({ value: () => "b" }),
    Each<String>({
      items: move () => items.get(),
      key: (in item) => copy item,
      view: move (item) => {
        if (item() == "3") return TextField({ value: said });
        return Text({ value: move () => item() });
      },
    }),
    Show({ when: move () => last.get(), child: move (): View => Show({ when: move () => inner.get(), child: (): View => Text({ value: () => "d" }) }) }),
    Text({ value: () => "e" })
  ) });
  let tree = WindowTree.create(window, rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  tree.start();
  rt.flush();
  tree.arrange();
  const root = native.contentView;
  expect(root != null).toEqual(true);
  if (root == null) return;
  const overlay = root.subviews.objectAtIndex(0);
  expect(overlay instanceof WebKit.NSView).toEqual(true);
  if (!(overlay instanceof WebKit.NSView)) return;
  expect(drawnIn(in overlay)).toEqual("b123e");
  last.set(true);
  rt.flush();
  inner.set(true);
  rt.flush();
  first.set(true);
  rt.flush();
  expect(drawnIn(in overlay)).toEqual("ab123de");
  const field = overlay.subviews.objectAtIndex(4);
  expect(field instanceof WebKit.NSTextField).toEqual(true);
  if (!(field instanceof WebKit.NSTextField)) return;
  native.makeFirstResponder(field);
  expect(field.currentEditor() != null).toEqual(true);
  items.set(Array<String>("3", "4", "1", "2"));
  rt.flush();
  expect(drawnIn(in overlay)).toEqual("ab3412de");
  items.set(Array<String>("4", "1", "3"));
  rt.flush();
  expect(drawnIn(in overlay)).toEqual("ab413de");
  expect(field.currentEditor() != null).toEqual(true);
  tree.dispose();
}

@thread(main)
test "a clipping box cuts its children inside its border, and its shadow stays outside the cut" {
  const view = new FlippedView(WebKit.NSMakeRect(0, 0, 0, 0));
  const header = WebKit.NSTextField.labelWithString("Header");
  view.addSubview(header);
  header.frame = WebKit.NSMakeRect(0, 0, 200, 20);
  const card = Box({ border: Border({ width: 2 }), radius: 10, shadow: Shadow.small, clip: true });
  paintContainer(view, in card);
  view.frame = WebKit.NSMakeRect(0, 0, 200, 100);
  expect(view.clipsToBounds).toEqual(false);
  expect(view.subviews.count).toEqual(2);
  expect(view.subviews.objectAtIndex(0) instanceof WebKit.NSBox).toEqual(true);
  const clipper = view.subviews.objectAtIndex(1);
  expect(clipper instanceof WebKit.NSView).toEqual(true);
  if (clipper instanceof WebKit.NSView) {
    expect(clipper.subviews.count).toEqual(1);
    expect(clipper.clipsToBounds).toEqual(true);
    expect(clipper.frame.origin.x).toEqual(2.0);
    expect(clipper.frame.size.width).toEqual(196.0);
    expect(clipper.frame.size.height).toEqual(96.0);
    const layer = clipper.layer;
    expect(layer != null).toEqual(true);
    if (layer != null) {
      expect(layer.masksToBounds).toEqual(true);
      expect(layer.cornerRadius).toEqual(8.0);
    }
    // The child keeps its place in the container.
    const placed = view.convertRect(header.frame, fromView: clipper);
    expect(placed.origin.x).toEqual(0.0);
    expect(placed.origin.y).toEqual(0.0);
    expect(placed.size.width).toEqual(200.0);
  }
  const open = Box({ border: Border({ width: 2 }), radius: 10 });
  paintContainer(view, in open);
  if (clipper instanceof WebKit.NSView) {
    expect(clipper.clipsToBounds).toEqual(false);
    expect(clipper.frame.origin.x).toEqual(0.0);
    expect(clipper.frame.size.width).toEqual(200.0);
    const placed = view.convertRect(header.frame, fromView: clipper);
    expect(placed.origin.x).toEqual(0.0);
  }
}

// A color's sRGB parts as drawn in some appearance.
class Parts {
  red: f64;
  green: f64;
  blue: f64;
}

@thread(main)
function resolve(appearance: WebKit.NSAppearance, color: WebKit.NSColor): Parts {
  const parts = new Parts({ red: -1, green: -1, blue: -1 });
  appearance.performAsCurrentDrawingAppearance(move (): void => {
    const resolved = color.colorUsingColorSpace(WebKit.NSColorSpace.sRGBColorSpace);
    if (resolved != null) {
      parts.red = resolved.redComponent;
      parts.green = resolved.greenComponent;
      parts.blue = resolved.blueComponent;
    }
  });
  return parts;
}

@thread(main)
test "a font is AppKit's for its text style, the system font at its size, or its monospaced design" {
  const titleFont = Font.text(TextStyle.title);
  const title = nsFont(in titleFont);
  expect(title.isEqual(WebKit.NSFont.preferredFontForTextStyle(WebKit.NSFontTextStyleTitle1, options: WebKit.NSDictionary.dictionary()))).toEqual(true);
  const systemFont = Font.system(SystemFont({ size: 15 }));
  const system = nsFont(in systemFont);
  expect(system.isEqual(WebKit.NSFont.systemFontOfSize(15))).toEqual(true);
  const boldFont = Font.system(SystemFont({ size: 15, weight: FontWeight.bold }));
  const bold = nsFont(in boldFont);
  expect(bold.isEqual(WebKit.NSFont.boldSystemFontOfSize(15))).toEqual(true);
  const monoFont = Font.monospaced(SystemFont({ size: 12 }));
  const mono = nsFont(in monoFont);
  expect(mono.pointSize).toEqual(12.0);
  expect(mono.fixedPitch).toEqual(true);
}

@thread(main)
test "a symbol's own size holds all it draws, so its frame doesn't shrink it" {
  const shown = imageView(ImageScaling.fit);
  const symbol = ImageSource.icon(Icon.home);
  const image = nsImage(in symbol);
  const font = Font.system(SystemFont({ size: 14 }));
  const how = symbolConfiguration(in font);
  shown.image = image;
  shown.symbolConfiguration = how;
  expect(image != null).toEqual(true);
  if (image == null) return;
  const drawn = image.imageWithSymbolConfiguration(how);
  expect(drawn != null).toEqual(true);
  if (drawn == null) return;
  let node = Node.leaf(Style(), measureImage(shown));
  let row = Node.container(Style({ stack: Stack.row }));
  row.append(node);
  layout(row, Proposal({}), 2);
  expect(f64(node.frame().width) >= drawn.size.width).toEqual(true);
  expect(f64(node.frame().height) >= drawn.size.height).toEqual(true);
}

@thread(main)
test "a custom font is its installed family in any case, or the system font when it isn't installed" {
  const georgiaFont = Font.custom(CustomFont({ family: "georgia", size: 15 }));
  const georgia = nsFont(in georgiaFont);
  const family = georgia.familyName;
  expect(family != null).toEqual(true);
  if (family != null) {
    const name: String = family;
    expect(name).toEqual("Georgia");
  }
  expect(georgia.pointSize).toEqual(15.0);
  const missingFont = Font.custom(CustomFont({ family: "No Such Family", size: 14 }));
  const missing = nsFont(in missingFont);
  expect(missing.isEqual(WebKit.NSFont.systemFontOfSize(14))).toEqual(true);
}

@thread(main)
test "leading and trailing follow the layout direction" {
  const ltr = WebKit.NSUserInterfaceLayoutDirectionLeftToRight;
  const rtl = WebKit.NSUserInterfaceLayoutDirectionRightToLeft;
  expect(nsTextAlignment(TextAlign.leading, ltr) == WebKit.NSTextAlignmentLeft).toEqual(true);
  expect(nsTextAlignment(TextAlign.trailing, ltr) == WebKit.NSTextAlignmentRight).toEqual(true);
  expect(nsTextAlignment(TextAlign.leading, rtl) == WebKit.NSTextAlignmentRight).toEqual(true);
  expect(nsTextAlignment(TextAlign.trailing, rtl) == WebKit.NSTextAlignmentLeft).toEqual(true);
  expect(nsTextAlignment(TextAlign.center, rtl) == WebKit.NSTextAlignmentCenter).toEqual(true);
}

@thread(main)
test "a text can't be selected unless it opts in" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const label = window.addText(window.content());
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native != null) {
    const content = native.contentView;
    expect(content != null).toEqual(true);
    if (content != null) {
      const view = content.subviews.objectAtIndex(0);
      expect(view instanceof WebKit.NSTextField).toEqual(true);
      if (view instanceof WebKit.NSTextField) {
        expect(view.selectable).toEqual(false);
        window.setSelectable(label, true);
        expect(view.selectable).toEqual(true);
      }
    }
  }
}

@thread(main)
test "a text wraps within the width it's offered, so a button beside it stays in the row" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const label = window.addText(window.content());
  const press = window.addButton(window.content(), () => {});
  const text = "The quick brown fox jumps over the lazy dog, then runs back.";
  const title = "Try Again";
  const shown = window.setText(label, in text);
  const titled = window.setText(press, in title);
  expect(shown && titled).toEqual(true);
  let words = Node.leaf(Style(), window.measure(label));
  let button = Node.leaf(Style(), window.measure(press));
  let row = Node.container(Style({ width: Length.grow(1), stack: Stack.row, gap: 10 }));
  row.append(words);
  row.append(button);
  let width: f32 = 200;
  while (width < 420) {
    layout(row, Proposal({ width: width }), 2);
    const end = button.frame().x + button.frame().width;
    if (end > width) expect(`${f64(width)} wide, the button ends at ${f64(end)}`).toEqual("");
    width = width + 1;
  }
}

@thread(main)
test "a line limit caps a text's height, and a one-line text cuts itself short at its width" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const label = window.addText(window.content());
  const text = "The quick brown fox jumps over the lazy dog, then runs back across the field again.";
  const shown = window.setText(label, in text);
  let node = Node.leaf(Style(), window.measure(label));
  let column = Node.container(Style({ width: Length.fixed(120), stack: Stack.column }));
  column.append(node);
  layout(column, Proposal({ width: 120 }), 2);
  const free = node.frame();
  window.setLines(label, 2);
  node.invalidate();
  layout(column, Proposal({ width: 120 }), 2);
  const two = node.frame();
  window.setLines(label, 1);
  node.invalidate();
  layout(column, Proposal({ width: 120 }), 2);
  const one = node.frame();
  expect(shown).toEqual(true);
  expect(two.height < free.height).toEqual(true);
  expect(one.height < two.height).toEqual(true);
  expect(one.width == 120).toEqual(true);
}

@thread(main)
class Tally {
  presses: i32;
  pressed: boolean;
}

@thread(main)
function mouse(type: WebKit.NSEventType, in view: WebKit.NSView, x: f64, y: f64): WebKit.NSEvent | null {
  const point = view.convertPoint(WebKit.NSMakePoint(x, y), toView: null);
  const window = view.window;
  let number: isize = 0;
  if (window != null) number = window.windowNumber;
  return WebKit.NSEvent.mouseEventWithType(type, location: point,
    modifierFlags: WebKit.NSEventModifierFlagCapsLock ^ WebKit.NSEventModifierFlagCapsLock,
    timestamp: 0, windowNumber: number, context: null, eventNumber: 0, clickCount: 1, pressure: 1);
}

@thread(main)
class Returns {
  primary: i32;
  submits: i32;
}

class Unlock {
  on: boolean;
}

// Runs what waits for the current event to end.
@thread(main)
function runQueued(): void {
  const last = new Unlock({ on: false });
  WebKit.NSOperationQueue.mainQueue.addOperationWithBlock(move (): void => {
    last.on = true;
  });
  const start = WebKit.NSDate.date();
  while (!last.on && start.timeIntervalSinceNow > -5) {
    WebKit.NSRunLoop.currentRunLoop.runUntilDate(WebKit.NSDate.dateWithTimeIntervalSinceNow(0.01));
  }
}

// ⌘ and a letter, as AppKit asks the window about a key equivalent.
@thread(main)
function commandKey(native: WebKit.NSWindow, letter: String, keyCode: u16): boolean {
  const event = WebKit.NSEvent.keyEventWithType(WebKit.NSEventTypeKeyDown, location: WebKit.NSMakePoint(0, 0),
    modifierFlags: WebKit.NSEventModifierFlagCommand, timestamp: 0, windowNumber: native.windowNumber,
    context: null, characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: keyCode);
  if (event == null) return false;
  return native.performKeyEquivalent(event);
}

@thread(main)
test "a window's shortcut runs ahead of a page that has focus; one that doesn't run leaves the key to the window" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const presses = new Presses({ count: 0 });
  const unlock = new Unlock({ on: false });
  const keys = Array<Shortcut>(Shortcut({ key: Key.k }), Shortcut({ key: Key.j }));
  window.setShortcuts(in keys, move (index: usize): Option<@thread(main) () => void> => {
    if (index == 1 && !unlock.on) return Option.none;
    return Option.some(move (): void => {
      presses.count = presses.count + 1;
    });
  });
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  const page = WebKit.WKWebView.alloc().initWithFrame(WebKit.NSMakeRect(0, 0, 100, 100), configuration: WebKit.WKWebViewConfiguration.alloc().init());
  const content = native.contentView;
  if (content != null) content.addSubview(page);
  native.makeFirstResponder(page);
  expect(commandKey(native, "k", 40)).toEqual(true);   // kVK_ANSI_K
  expect(presses.count).toEqual(0);    // it runs once the window is done with the key
  runQueued();
  expect(presses.count).toEqual(1);
  const passed = commandKey(native, "j", 38);          // kVK_ANSI_J, while it can't run
  runQueued();
  expect(presses.count).toEqual(1);
  native.makeFirstResponder(null);
  expect(commandKey(native, "j", 38)).toEqual(false);  // nothing else in the window takes it
  unlock.on = true;
  expect(commandKey(native, "j", 38)).toEqual(true);
  runQueued();
  expect(presses.count).toEqual(2);
  expect(commandKey(native, "x", 7)).toEqual(false);   // no shortcut
  expect(presses.count).toEqual(2);
}

// Each of these changes the window, which it can't take while it's answering
// AppKit about the key.
@thread(main)
test "a window's shortcut can start views moving, and zoom and center its window" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const number = window.number();
  const presses = new Presses({ count: 0 });
  const moving = weak window;
  const keys = Array<Shortcut>(Shortcut({ key: Key.k }));
  window.setShortcuts(in keys, move (index: usize): Option<@thread(main) () => void> => {
    const link = copy moving;
    return Option.some(move (): void => {
      match (attempt link.upgrade()) {
        success(live) => {
          let ticking = live;
          ticking.startTicks((time: f64): boolean => false);
        }
        failure(error) => {}
      }
      zoom(number);
      center(number, false);
      presses.count = presses.count + 1;
    });
  });
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(number);
  expect(native != null).toEqual(true);
  if (native == null) return;
  expect(commandKey(native, "k", 40)).toEqual(true);
  runQueued();
  expect(presses.count).toEqual(1);
}

// A key as the app gets it. Whether anything heard it: `log` has what.
@thread(main)
function typeKey(native: WebKit.NSWindow, character: u32, code: u16, flags: u64 = 0): void {
  const app = WebKit.NSApplication.sharedApplication;
  let text = TextBuffer();
  text.appendCodePoint(character);
  const characters = text.finish();
  const event = WebKit.NSEvent.keyEventWithType(WebKit.NSEventTypeKeyDown, location: WebKit.NSMakePoint(0, 0),
    modifierFlags: flags, timestamp: 0, windowNumber: native.windowNumber, context: null,
    characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code);
  if (event != null) app.sendEvent(event);
}

@thread(main)
test "a view hears the keys pressed in it, after the window's shortcuts, by name and by what they type, until it goes" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  let log = new Log({ lines: Array<String>() });
  const outer = window.addContainer(ViewId({ index: 0 }));
  const field = window.addTextField(outer, false, (in text: String): void => {}, Option.none);
  window.setKeyHandler(outer, move (in press: KeyPress): boolean => {
    log.add(`outer ${press.text}`);
    return true;
  });
  window.setKeyHandler(field, move (in press: KeyPress): boolean => {
    log.add(`${press.text}|${press.key == Key.a}${press.key == Key.delete}${press.key == Key.left}${press.key == Key.enter}${press.key == Key.other}|${press.command}${press.shift}`);
    return press.key != Key.escape;
  });
  const keys = Array<Shortcut>(Shortcut({ key: Key.k, command: false }));
  window.setShortcuts(in keys, move (index: usize): Option<@thread(main) () => void> => {
    return Option.some(move (): void => log.add("shortcut"));
  });
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  typeKey(native, 97, 0);   // nothing has the keyboard
  expect(log.take()).toEqual("");
  window.setFocus(field, true);
  typeKey(native, 97, 0);
  typeKey(native, 65, 0, u64(WebKit.NSEventModifierFlagShift));
  typeKey(native, 97, 0, u64(WebKit.NSEventModifierFlagCommand));
  typeKey(native, 0x7F, 51);
  typeKey(native, 0xF702, 123);
  typeKey(native, 13, 36);
  typeKey(native, 0xA7, 10);   // a European keyboard's extra key
  typeKey(native, 107, 40);
  runQueued();
  typeKey(native, 27, 53);
  expect(log.take()).toEqual("a|truefalsefalsefalsefalse|falsefalse\nA|truefalsefalsefalsefalse|falsetrue\n|truefalsefalsefalsefalse|truefalse\n|falsetruefalsefalsefalse|falsefalse\n|falsefalsetruefalsefalse|falsefalse\n|falsefalsefalsetruefalse|falsefalse\n§|falsefalsefalsefalsetrue|falsefalse\nshortcut\n|falsefalsefalsefalsefalse|falsefalse\nouter ");
  const gone = window.removeView(field);
  typeKey(native, 97, 0);
  expect(log.take()).toEqual("");
  window.release();
}

@thread(main)
test "a view's tooltip is AppKit's; an empty one is none" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const box = window.addContainer(ViewId({ index: 0 }));
  const shows = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  if (shows == null) return;
  const content = shows.contentView;
  if (content == null) return;
  const native = content.subviews.objectAtIndex(0);
  if (!(native instanceof WebKit.NSView)) return;
  window.setTooltip(box, "Saves the file");
  const shown: String = native.toolTip ?? "";
  expect(shown).toEqual("Saves the file");
  window.setTooltip(box, "");
  expect(native.toolTip == null).toEqual(true);
}

// Return, typed into whatever has keyboard focus in `window`.
@thread(main)
function typeReturn(window: MacWindow, in focus: WebKit.NSView): void {
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  if (native == null) return;
  native.makeFirstResponder(focus);
  const event = WebKit.NSEvent.keyEventWithType(WebKit.NSEventTypeKeyDown, location: WebKit.NSMakePoint(0, 0),
    modifierFlags: WebKit.NSEventModifierFlagCapsLock ^ WebKit.NSEventModifierFlagCapsLock,
    timestamp: 0, windowNumber: native.windowNumber, context: null, characters: "\r",
    charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36);
  if (event != null) native.sendEvent(event);
}

@thread(main)
test "Return in a field submits it; in a field without onSubmit, it presses the primary button" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const tally = new Returns({ primary: 0, submits: 0 });
  const button = window.addButton(window.content(), move (): void => {
    tally.primary = tally.primary + 1;
  });
  window.setButtonKind(button, ButtonKind.primary);
  const own = window.addTextField(window.content(), false, (in text: String): void => {}, Option.some(move (): void => {
    tally.submits = tally.submits + 1;
  }));
  const plain = window.addTextField(window.content(), false, (in text: String): void => {}, Option.none);
  const submitting = viewAt(window, Array<usize>(1));
  const passing = viewAt(window, Array<usize>(2));
  expect(submitting != null && passing != null).toEqual(true);
  if (submitting != null) typeReturn(window, in submitting);
  expect(tally.submits).toEqual(1);
  expect(tally.primary).toEqual(0);
  if (passing != null) typeReturn(window, in passing);
  expect(tally.submits).toEqual(1);
  expect(tally.primary).toEqual(1);
  window.setEnabled(button, false);
  if (passing != null) typeReturn(window, in passing);
  expect(tally.primary).toEqual(1);
}

@thread(main)
class Presses {
  count: i32;
}

@thread(main)
test "a scroll shows its content from the offset it's scrolled to, within the content, with no inset under a hidden title bar" {
  const options = Window({ title: () => "", titleBar: TitleBar.hidden, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const scroll = window.addScroll(window.content(), false);
  const content = window.addScrollContent(scroll);
  window.setFrame(scroll, Frame({ x: 0, y: 0, width: 200, height: 100 }));
  window.setFrame(content, Frame({ x: 0, y: 0, width: 200, height: 500 }));
  const start = window.visibleRect(scroll);
  expect(start.y).toEqual(0.0);
  expect(start.height).toEqual(100.0);
  window.scrollTo(scroll, 150);
  expect(window.visibleRect(scroll).y).toEqual(150.0);
  window.scrollTo(scroll, 1000);
  expect(window.visibleRect(scroll).y).toEqual(400.0);
  window.setFrame(content, Frame({ x: 0, y: 0, width: 200, height: 300 }));
  expect(window.visibleRect(scroll).y).toEqual(200.0);
}

// The first view in a scroll's content.
@thread(main)
function firstIn(scroll: WebKit.NSScrollView): WebKit.NSView | null {
  const content = scroll.documentView;
  if (content == null || content.subviews.count == 0) return null;
  const first = content.subviews.objectAtIndex(0);
  if (first instanceof WebKit.NSView) return first;
  return null;
}

// A mouse wheel's turn, or with `fingers` a trackpad's move.
@thread(main)
function wheel(view: WebKit.NSView, down: i32, across: i32, fingers: boolean): void {
  const unit = fingers ? AppKit.kCGScrollEventUnitPixel : AppKit.kCGScrollEventUnitLine;
  const turned = AppKit.CGEventCreateScrollWheelEvent2(null, unit, 2, down, across, 0);
  if (turned == null) return;
  const event = WebKit.NSEvent.eventWithCGEvent(turned);
  if (event != null) view.scrollWheel(event);
  WebKit.NSRunLoop.currentRunLoop.runUntilDate(WebKit.NSDate.dateWithTimeIntervalSinceNow(0.3));   // a wheel's glides
}

@thread(main)
test "a sideways scroll is as high as its content, without bars; a wheel turns it, except in another scroll, and a key's focus comes into view, its ring inside" {
  const options = Window({ title: () => "", width: 400, height: 300, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const row = window.addScroll(window.content(), true);
  const tabs = window.addScrollContent(row);
  window.setFrame(row, Frame({ x: 0, y: 0, width: 200, height: 26 }));
  window.setFrame(tabs, Frame({ x: 0, y: 0, width: 900, height: 26 }));
  const shown = window.visibleRect(row);
  expect(shown.width == 200 && shown.height == 26).toEqual(true);
  window.scrollTo(row, 150);
  expect(window.visibleRect(row).x).toEqual(150.0);
  window.scrollTo(row, 1000);
  expect(window.visibleRect(row).x).toEqual(700.0);
  window.scrollTo(row, 0);
  const native = viewAt(window, Array<usize>(0));
  expect(native instanceof WebKit.NSScrollView).toEqual(true);
  if (native instanceof WebKit.NSScrollView) {
    expect(native.hasHorizontalScroller || native.hasVerticalScroller).toEqual(false);
    expect(native.contentView.mouseDownCanMoveWindow).toEqual(true);
    wheel(native, -3, 0, false);
    const turned = window.visibleRect(row);
    expect(turned.x > 0 && turned.y == 0).toEqual(true);
    wheel(native, 30, 0, false);
    expect(window.visibleRect(row).x).toEqual(0.0);
  }
  const field = window.addTextField(tabs, false, (in text: String): void => {}, Option.none);
  window.setFrame(field, Frame({ x: 500, y: 2, width: 100, height: 22 }));
  if (native instanceof WebKit.NSScrollView) {
    const inner = firstIn(native);
    if (inner != null) showFocused(inner);
  }
  const came = window.visibleRect(row);
  expect(came.x >= 400 && came.x <= 500).toEqual(true);

  const tab = window.addPressable(tabs, PressableRole.button, (): void => {}, (state: Interaction): void => {});
  window.setFrame(tab, Frame({ x: 0, y: 0, width: 100, height: 26 }));
  if (native instanceof WebKit.NSScrollView) {
    const content = native.documentView;
    if (content != null) {
      const last = content.subviews.lastObject;
      expect(last instanceof PressableView).toEqual(true);
      if (last instanceof PressableView) expect(last.focusRingMaskBounds.size.height).toEqual(20.0);   // the ring is inside
    }
  }

  const page = window.addScroll(window.content(), false);
  const long = window.addScrollContent(page);
  window.setFrame(page, Frame({ x: 0, y: 40, width: 200, height: 100 }));
  window.setFrame(long, Frame({ x: 0, y: 0, width: 200, height: 900 }));
  const nested = window.addScroll(long, true);
  const wide = window.addScrollContent(nested);
  window.setFrame(nested, Frame({ x: 0, y: 0, width: 200, height: 26 }));
  window.setFrame(wide, Frame({ x: 0, y: 0, width: 900, height: 26 }));
  const outer = viewAt(window, Array<usize>(1));
  if (outer instanceof WebKit.NSScrollView) {
    const inner = firstIn(outer);
    expect(inner instanceof WebKit.NSScrollView).toEqual(true);
    if (inner instanceof WebKit.NSScrollView) {
      wheel(inner, -3, 0, false);
      expect(window.visibleRect(nested).x).toEqual(0.0);
      expect(window.visibleRect(page).y > 0).toEqual(true);
      const before = window.visibleRect(page).y;
      wheel(inner, -40, 0, true);
      expect(window.visibleRect(page).y > before).toEqual(true);
      expect(window.visibleRect(nested).x).toEqual(0.0);
      const down = window.visibleRect(page).y;
      wheel(inner, 0, -40, true);
      expect(window.visibleRect(nested).x > 0).toEqual(true);
      expect(window.visibleRect(page).y == down).toEqual(true);
    }
  }

  // A column in a board: each scrolls its own way.
  const column = window.addScroll(tabs, false);
  const cards = window.addScrollContent(column);
  window.setFrame(column, Frame({ x: 0, y: 0, width: 100, height: 26 }));
  window.setFrame(cards, Frame({ x: 0, y: 0, width: 100, height: 500 }));
  window.scrollTo(row, 0);
  if (native instanceof WebKit.NSScrollView) {
    const content = native.documentView;
    let inner: WebKit.NSView | null = null;
    if (content != null) {
      const last = content.subviews.lastObject;
      if (last instanceof WebKit.NSView) inner = last;
    }
    expect(inner instanceof WebKit.NSScrollView).toEqual(true);
    if (inner instanceof WebKit.NSScrollView) {
      wheel(inner, 0, -40, true);
      wheel(inner, -40, 0, true);
      expect(window.visibleRect(row).x).toEqual(40.0);
      expect(window.visibleRect(column).y).toEqual(40.0);
    }
  }
}

@thread(main)
test "removing a view takes it and the views inside it out of the window, and drops their targets" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const tally = new Presses({ count: 0 });
  const group = window.addContainer(window.content());
  const label = window.addText(group);
  const button = window.addButton(group, move (): void => {
    tally.count = tally.count + 1;
  });
  const kept = window.addText(window.content());
  const found = viewAt(window, Array<usize>(0, 1));
  // A click autoreleases the button's target; drain it, as each event does.
  objc.pool((): void => {
    if (found instanceof WebKit.NSButton) found.performClick(null);
  });
  expect(tally.count).toEqual(1);
  const removed = window.removeView(group);
  expect(removed.length).toEqual(3);
  expect(removed[0].index == group.index && removed[1].index == label.index && removed[2].index == button.index).toEqual(true);
  const left = viewAt(window, Array<usize>(0));
  expect(left instanceof WebKit.NSTextField).toEqual(true);
  expect(viewAt(window, Array<usize>(1)) == null).toEqual(true);
  expect(kept.index).toEqual(4);
  if (found instanceof WebKit.NSButton) found.performClick(null);
  expect(tally.count).toEqual(1);
}

@thread(main)
test "removing a view takes only what's still inside it: not what went before, and a scroll's content with the scroll" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const group = window.addContainer(window.content());
  const first = window.addText(group);
  expect(window.removeView(first).length).toEqual(usize(1));
  const second = window.addText(group);
  const scroll = window.addScroll(group, false);
  const content = window.addScrollContent(scroll);
  const inner = window.addText(content);
  const kept = window.addText(window.content());
  const removed = window.removeView(group);
  expect(removed.length).toEqual(usize(5));
  expect(removed[0].index == group.index && removed[1].index == second.index && removed[2].index == scroll.index).toEqual(true);
  expect(removed[3].index == content.index && removed[4].index == inner.index).toEqual(true);
  expect(viewAt(window, Array<usize>(0)) instanceof WebKit.NSTextField).toEqual(true);
  expect(viewAt(window, Array<usize>(1)) == null).toEqual(true);
  expect(window.removeView(kept).length).toEqual(usize(1));
}

@thread(main)
test "a view added to a clipping box after it clips goes in its clipper, so it's cut too" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const card = window.addContainer(window.content());
  window.addText(card);
  const clipping = Box({ radius: 10, clip: true });
  window.setBox(card, in clipping, Option.none);
  window.addText(card);
  const view = viewAt(window, Array<usize>(0));
  expect(view != null).toEqual(true);
  if (view != null) {
    expect(view.subviews.count).toEqual(usize(2));
    const clipper = view.subviews.objectAtIndex(1);
    if (clipper instanceof WebKit.NSView) expect(clipper.subviews.count).toEqual(usize(2));
  }
}

@thread(main)
test "an animated fade ends at its new opacity, and the backdrop follows the frame" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const card = window.addContainer(window.content());
  const painted = Box({ background: Color.surface });
  window.setBox(card, in painted, Option.none);
  window.setFrame(card, Frame({ x: 0, y: 0, width: 100, height: 40 }));
  window.setFrame(card, Frame({ x: 10, y: 20, width: 200, height: 80 }));
  const quick = Animation({ duration: 0.05, curve: Curve.linear });
  const faded = Box({ background: Color.surface, opacity: 0.5 });
  window.setBox(card, in faded, Option.some(quick));
  // A hidden window's views have no layers, so AppKit steps them on a timer.
  WebKit.NSRunLoop.currentRunLoop.runUntilDate(WebKit.NSDate.dateWithTimeIntervalSinceNow(0.3));
  const view = viewAt(window, Array<usize>(0));
  expect(view != null).toEqual(true);
  if (view != null) {
    expect(view.frame.origin.x).toEqual(10.0);
    expect(view.frame.size.width).toEqual(200.0);
    expect(view.alphaValue).toEqual(0.5);
    const backdrop = view.subviews.objectAtIndex(0);
    if (backdrop instanceof WebKit.NSBox) expect(backdrop.frame.size.height).toEqual(80.0);
  }
}

@thread(main)
test "a lone pane fills its split, held or not" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const plain = window.addSplit(window.content(), false, 0);
  window.addPane(plain, 0, move (): void => {});
  window.setFrame(plain, Frame({ x: 0, y: 0, width: 300, height: 200 }));
  const pane = viewAt(window, Array<usize>(0, 0));
  expect(pane != null).toEqual(true);
  if (pane != null) expect(pane.frame.size.width).toEqual(300.0);
  const holding = window.addSplit(window.content(), true, 0);
  window.addPane(holding, 240, move (): void => {});
  window.setFrame(holding, Frame({ x: 0, y: 0, width: 300, height: 200 }));
  const held = viewAt(window, Array<usize>(1, 0));
  if (held != null) expect(held.frame.size.width).toEqual(300.0);
}

// The widths of the panes of the content's split at `at`, as "250 541".
@thread(main)
function paneWidths(window: MacWindow, at: usize): String {
  const split = viewAt(window, Array<usize>(at));
  if (split == null) return "no split";
  let widths = "";
  let index: usize = 0;
  while (index < split.subviews.count) {
    const pane = split.subviews.objectAtIndex(index);
    if (pane instanceof WebKit.NSView) widths = `${widths}${index > 0 ? " " : ""}${i32(math.floor(pane.frame.size.width + 0.5))}`;
    index = index + 1;
  }
  return widths;
}

// Moves a divider as the user's drag does: AppKit applies the same limits.
@thread(main)
function drag(window: MacWindow, at: usize, divider: isize, position: f64): void {
  const split = viewAt(window, Array<usize>(at));
  if (split instanceof WebKit.NSSplitView) split.setPosition(position, ofDividerAtIndex: divider);
}

@thread(main)
test "no pane goes under a split's minPaneWidth, dragged or resized, while they all fit" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const two = window.addSplit(window.content(), false, 200);
  window.addPane(two, 0, move (): void => {});
  window.addPane(two, 0, move (): void => {});
  window.setFrame(two, Frame({ x: 0, y: 0, width: 801, height: 200 }));
  expect(paneWidths(window, 0)).toEqual("400 400");
  drag(window, 0, 0, 300);
  expect(paneWidths(window, 0)).toEqual("300 500");
  drag(window, 0, 0, 50);
  expect(paneWidths(window, 0)).toEqual("200 600");
  drag(window, 0, 0, 790);
  expect(paneWidths(window, 0)).toEqual("600 200");
  // Narrower, the second pane stays at the least width and the first gives way.
  window.setFrame(two, Frame({ x: 0, y: 0, width: 501, height: 200 }));
  expect(paneWidths(window, 0)).toEqual("300 200");
  // Too narrow for both, they share.
  window.setFrame(two, Frame({ x: 0, y: 0, width: 301, height: 200 }));
  expect(paneWidths(window, 0)).toEqual("150 150");

  // A held first pane gives way too, once the others are at the least width.
  const three = window.addSplit(window.content(), true, 100);
  window.addPane(three, 240, move (): void => {});
  window.addPane(three, 0, move (): void => {});
  window.addPane(three, 0, move (): void => {});
  window.setFrame(three, Frame({ x: 0, y: 0, width: 842, height: 200 }));
  expect(paneWidths(window, 1)).toEqual("240 300 300");
  window.setFrame(three, Frame({ x: 0, y: 0, width: 402, height: 200 }));
  expect(paneWidths(window, 1)).toEqual("200 100 100");
  window.setFrame(three, Frame({ x: 0, y: 0, width: 842, height: 200 }));
  expect(paneWidths(window, 1)).toEqual("200 320 320");
  drag(window, 1, 1, 700);
  drag(window, 1, 0, 10);
  expect(paneWidths(window, 1)).toEqual("100 599 141");
  window.setFrame(three, Frame({ x: 0, y: 0, width: 402, height: 200 }));
  expect(paneWidths(window, 1)).toEqual("100 200 100");
  window.setFrame(three, Frame({ x: 0, y: 0, width: 302, height: 200 }));
  expect(paneWidths(window, 1)).toEqual("100 100 100");

  // With no least width, a drag can hide a pane.
  const free = window.addSplit(window.content(), false, 0);
  window.addPane(free, 0, move (): void => {});
  window.addPane(free, 0, move (): void => {});
  window.setFrame(free, Frame({ x: 0, y: 0, width: 801, height: 200 }));
  drag(window, 2, 0, 0);
  expect(paneWidths(window, 2)).toEqual("0 800");
}

// Return that reaches the window from `focus`, as a key the focus didn't use.
@thread(main)
function returnReaching(window: WebKit.NSWindow, focus: WebKit.NSView | null): void {
  window.makeFirstResponder(focus);
  const event = WebKit.NSEvent.keyEventWithType(WebKit.NSEventTypeKeyDown, location: WebKit.NSMakePoint(0, 0),
    modifierFlags: WebKit.NSEventModifierFlagCapsLock ^ WebKit.NSEventModifierFlagCapsLock,
    timestamp: 0, windowNumber: window.windowNumber, context: null, characters: "\r",
    charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36);
  if (event != null) window.keyDown(event);
}

@thread(main)
test "Return a page didn't use stays in it; from elsewhere it presses the primary button" {
  const options = Window({ title: () => "", content: Spacer() });
  const spec = specOf(in options);
  const native: WebKit.NSWindow = makeWindow(in spec);
  const presses = new Presses({ count: 0 });
  const button = WebKit.NSButton.alloc().initWithFrame(WebKit.NSMakeRect(0, 0, 100, 30));
  button.keyEquivalent = "\r";
  const link = objc.connect(button, move (): void => {
    presses.count = presses.count + 1;
  });
  const page = WebKit.WKWebView.alloc().initWithFrame(WebKit.NSMakeRect(0, 40, 200, 100), configuration: WebKit.WKWebViewConfiguration.alloc().init());
  const content = native.contentView;
  if (content != null) {
    content.addSubview(button);
    content.addSubview(page);
  }
  returnReaching(native, page);
  expect(presses.count).toEqual(0);
  returnReaching(native, null);
  expect(presses.count).toEqual(1);
}

// The view at `path`, each step a subview index, from the window's content.
@thread(main)
function viewAt(window: MacWindow, path: Array<usize>): WebKit.NSView | null {
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  if (native == null) return null;
  let view = native.contentView;
  let index: usize = 0;
  while (index < path.length) {
    if (view == null) return null;
    const children = view.subviews;
    if (path[index] >= children.count) return null;
    const child = children.objectAtIndex(path[index]);
    if (child instanceof WebKit.NSView) view = child;
    else return null;
    index = index + 1;
  }
  return view;
}

@thread(main)
test "a click on a pressable's label reaches it: pressed while down and inside, a press on release inside" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const tally = new Tally({ presses: 0, pressed: false });
  const pressable = window.addPressable(window.content(), PressableRole.button, move (): void => {
    tally.presses = tally.presses + 1;
  }, move (state: Interaction): void => {
    tally.pressed = state.pressed;
  });
  const surface = window.addContainer(pressable);
  const label = window.addText(surface);
  const text = "Inbox";
  const shown = window.setText(label, in text);
  window.setFrame(pressable, Frame({ x: 0, y: 0, width: 200, height: 40 }));
  window.setFrame(label, Frame({ x: 10, y: 10, width: 100, height: 20 }));
  const found = viewAt(window, Array<usize>(0, 0, 0));
  expect(found != null).toEqual(true);
  if (found != null) {
    const target = found;
    const down = mouse(WebKit.NSEventTypeLeftMouseDown, in target, 20, 10);
    if (down != null) target.mouseDown(down);
    expect(tally.pressed).toEqual(true);
    const away = mouse(WebKit.NSEventTypeLeftMouseDragged, in target, 500, 10);
    if (away != null) target.mouseDragged(away);
    expect(tally.pressed).toEqual(false);
    const back = mouse(WebKit.NSEventTypeLeftMouseDragged, in target, 20, 10);
    if (back != null) target.mouseDragged(back);
    expect(tally.pressed).toEqual(true);
    const up = mouse(WebKit.NSEventTypeLeftMouseUp, in target, 20, 10);
    if (up != null) target.mouseUp(up);
    expect(tally.pressed).toEqual(false);
    expect(tally.presses).toEqual(1);
    const outsideDown = mouse(WebKit.NSEventTypeLeftMouseDown, in target, 20, 10);
    if (outsideDown != null) target.mouseDown(outsideDown);
    const outsideUp = mouse(WebKit.NSEventTypeLeftMouseUp, in target, 500, 10);
    if (outsideUp != null) target.mouseUp(outsideUp);
    expect(tally.presses).toEqual(1);
    window.setEnabled(pressable, false);
    const disabledDown = mouse(WebKit.NSEventTypeLeftMouseDown, in target, 20, 10);
    if (disabledDown != null) target.mouseDown(disabledDown);
    const disabledUp = mouse(WebKit.NSEventTypeLeftMouseUp, in target, 20, 10);
    if (disabledUp != null) target.mouseUp(disabledUp);
    expect(tally.presses).toEqual(1);
  }
  expect(shown).toEqual(true);
}

@thread(main)
test "dragging a pressable doesn't move a window dragged by its background, and dragging what's around it does" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const pressable = window.addPressable(window.content(), PressableRole.button, move (): void => {}, (state: Interaction): void => {});
  const around = window.addContainer(window.content());
  const button = viewAt(window, Array<usize>(0));
  expect(button != null && !button.mouseDownCanMoveWindow).toEqual(true);
  const beside = viewAt(window, Array<usize>(1));
  expect(beside != null && beside.mouseDownCanMoveWindow).toEqual(true);
}

@thread(main)
test "a canvas is an image to accessibility once it has a label" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const canvas = window.addCanvas(window.content(), false);
  const found = viewAt(window, Array<usize>(0));
  expect(found != null).toEqual(true);
  if (found != null) {
    expect(found.accessibilityElement).toEqual(false);
    const name = "Sales";
    window.setAccessibilityLabel(canvas, in name);
    expect(found.accessibilityElement).toEqual(true);
    expect(found.accessibilityRole == WebKit.NSAccessibilityImageRole).toEqual(true);
    expect(spoken(in found)).toEqual("Sales");
    const none = "";
    window.setAccessibilityLabel(canvas, in none);
    expect(found.accessibilityElement).toEqual(false);
  }
}

@thread(main)
test "a canvas tells of the pointer as it comes, moves and leaves, and keeps a press it hears" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const log = new Log({ lines: Array<String>() });
  const canvas = window.addCanvas(window.content(), false);
  window.setFrame(canvas, Frame({ x: 10, y: 10, width: 100, height: 50 }));
  window.hearPointer(canvas, true, move (how: PointerMove, event: PointerEvent): void => {
    let own = log;
    const step = match (how) { down => "down"; move => "move"; up => "up"; leave => "leave"; };
    own.lines.push(`${step} ${f64(event.x)},${f64(event.y)}${event.pressed ? " pressed" : ""}`);
  });
  const found = viewAt(window, Array<usize>(0));
  expect(found != null).toEqual(true);
  if (found != null) {
    const moved = mouse(WebKit.NSEventTypeMouseMoved, in found, 5, 6);
    const down = mouse(WebKit.NSEventTypeLeftMouseDown, in found, 5, 6);
    const dragged = mouse(WebKit.NSEventTypeLeftMouseDragged, in found, 120, 6);
    const up = mouse(WebKit.NSEventTypeLeftMouseUp, in found, 120, 6);
    if (moved != null) found.mouseEntered(moved);
    if (down != null) found.mouseDown(down);
    if (dragged != null) found.mouseDragged(dragged);
    if (up != null) {
      found.mouseUp(up);
      found.mouseExited(up);
    }
  }
  let heard = log;
  expect(heard.take()).toEqual("move 5,6\ndown 5,6 pressed\nmove 120,6 pressed\nup 120,6\nleave 120,6");
}

@thread(main)
test "a pressable is a button to accessibility, with its label, and a screen reader's press presses it" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const tally = new Tally({ presses: 0, pressed: false });
  const pressable = window.addPressable(window.content(), PressableRole.button, move (): void => {
    tally.presses = tally.presses + 1;
  }, (state: Interaction): void => {});
  const name = "Inbox";
  window.setAccessibilityLabel(pressable, in name);
  const found = viewAt(window, Array<usize>(0));
  expect(found != null).toEqual(true);
  if (found != null) {
    expect(found.accessibilityRole == WebKit.NSAccessibilityButtonRole).toEqual(true);
    const label = found.accessibilityLabel;
    expect(label != null).toEqual(true);
    if (label != null) {
      const said: String = label;
      expect(said).toEqual("Inbox");
    }
    expect(found.accessibilityPerformPress()).toEqual(true);
    expect(tally.presses).toEqual(1);
  }
}

@thread(main)
test "a switch Zapp draws is one to accessibility, and says whether it's on" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const drawn = window.addPressable(window.content(), PressableRole.toggle, (): void => {}, (state: Interaction): void => {});
  const found = viewAt(window, Array<usize>(0));
  expect(found != null).toEqual(true);
  if (found != null) {
    expect(found.accessibilityRole == WebKit.NSAccessibilityCheckBoxRole).toEqual(true);
    expect(found.accessibilitySubrole == WebKit.NSAccessibilitySwitchSubrole).toEqual(true);
    expect(saysOn(found)).toEqual(false);
    window.setOn(drawn, true);
    expect(saysOn(found)).toEqual(true);
  }
}

@thread(main)
function saysOn(view: WebKit.NSView): boolean {
  const value = view.accessibilityValue;
  return value instanceof WebKit.NSNumber && value.boolValue;
}

@thread(main)
test "a bare field has no frame, makes room around its text, and still submits on Return" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const tally = new Returns({ primary: 0, submits: 0 });
  const field = window.addTextField(window.content(), false, (in text: String): void => {}, Option.some(move (): void => {
    tally.submits = tally.submits + 1;
  }));
  const name = "Ada";
  const none = Insets();
  window.setBare(field, in none);
  window.setFieldText(field, in name);
  let alone = Node.leaf(Style(), window.measure(field));
  layout(alone, Proposal({}), 2);
  const tight = alone.frame();
  const inside = Insets.axes(10, 6);
  window.setBare(field, in inside);
  let around = Node.leaf(Style(), window.measure(field));
  layout(around, Proposal({}), 2);
  const roomy = around.frame();
  expect(roomy.height - tight.height).toEqual(12);
  const found = viewAt(window, Array<usize>(0));
  if (found instanceof WebKit.NSTextField) {
    expect(found.bezeled).toEqual(false);
    expect(found.drawsBackground).toEqual(false);
    expect(found.editable).toEqual(true);
    const text: String = found.stringValue;
    expect(text).toEqual("Ada");
    window.setFrame(field, Frame({ x: 0, y: 0, width: 200, height: 30 }));
    const host = found.window;
    if (host != null) expect(host.makeFirstResponder(found)).toEqual(true);
    const cell = found.cell;
    const editor = found.currentEditor();
    expect(cell != null && editor != null).toEqual(true);
    if (cell != null && editor != null) {
      const drawn = cell.drawingRectForBounds(found.bounds);
      const typed = editor.convertRect(editor.bounds, toView: found);
      expect(drawn.origin.x).toEqual(8);   // where AppKit adds 2
      expect(drawn.origin.y).toEqual(6);
      expect(typed.origin.x).toEqual(drawn.origin.x);   // so the text doesn't move as it's edited
      expect(typed.origin.y).toEqual(drawn.origin.y);
      expect(typed.size.width).toEqual(drawn.size.width);
    }
    typeReturn(window, in found);
  }
  expect(tally.submits).toEqual(1);
}

@thread(main)
test "a drop target takes file URLs, and its container fills it" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const target = window.addDropTarget(window.content(), (over: boolean): void => {}, (paths: Array<String>): void => {});
  const surface = window.addContainer(target);
  window.setFrame(target, Frame({ x: 0, y: 0, width: 200, height: 40 }));
  const found = viewAt(window, Array<usize>(0));
  expect(found != null).toEqual(true);
  if (found != null) {
    const types = found.registeredDraggedTypes;
    expect(types.count).toEqual(1);
    expect(types.containsObject(WebKit.NSPasteboardTypeFileURL)).toEqual(true);
    const filled = viewAt(window, Array<usize>(0, 0));
    expect(filled != null).toEqual(true);
    if (filled != null) {
      expect(filled.frame.size.width).toEqual(200);
      expect(filled.frame.size.height).toEqual(40);
    }
  }
}

@thread(main)
test "a pasteboard's file URL reads as its path; text alone has none" {
  const board = WebKit.NSPasteboard.pasteboardWithUniqueName();
  board.clearContents();
  const file = WebKit.NSURL.fileURLWithPath("/tmp/a b.txt");
  const link = file.absoluteString;
  if (link != null) board.setString(link, forType: WebKit.NSPasteboardTypeFileURL);
  const paths = filePaths(in board);
  expect(paths.length).toEqual(1);
  if (paths.length == 1) expect(copy paths[0]).toEqual("/tmp/a b.txt");
  board.clearContents();
  const note: WebKit.NSString = "hello";
  board.setString(note, forType: WebKit.NSPasteboardTypeString);
  expect(filePaths(in board).length).toEqual(0);
  board.releaseGlobally();
}

@thread(main)
test "a row dropped above a row lands at that row's index, one less when it came from above" {
  expect(movedTo(0, 3)).toEqual(2);     // the first of four, dropped at the end
  expect(movedTo(3, 0)).toEqual(0);     // the last, dropped at the top
  expect(movedTo(1, 1)).toEqual(1);     // above itself: no move
  expect(movedTo(1, 2)).toEqual(1);     // below itself: no move
  expect(movedTo(2, 1)).toEqual(1);
}

@thread(main)
test "a list's table takes its own row drags only when the list has moved" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const none = Array<RowColumn>();
  const fixed = window.addList(window.content(), 24, RowSelection.none, (index: usize, column: usize, container: ViewId): void => {}, (container: ViewId): void => {}, (container: ViewId): void => {}, (in rows: Array<RowSpan>): void => {}, Option.none, Option.none, Option.none, in none, (column: usize): void => {});
  const sorted = window.addList(window.content(), 24, RowSelection.none, (index: usize, column: usize, container: ViewId): void => {}, (container: ViewId): void => {}, (container: ViewId): void => {}, (in rows: Array<RowSpan>): void => {}, Option.none, Option.some((index: usize, to: usize): void => {}), Option.none, in none, (column: usize): void => {});
  expect(draggedTypes(window, 0)).toEqual(0);
  expect(draggedTypes(window, 1)).toEqual(1);
}

// How many pasteboard types the table in the content's `index`th scroll takes.
@thread(main)
function draggedTypes(window: MacWindow, index: usize): usize {
  const found = viewAt(window, Array<usize>(index));
  if (found instanceof WebKit.NSScrollView) {
    const table = found.documentView;
    if (table instanceof WebKit.NSTableView) return table.registeredDraggedTypes.count;
  }
  return 99;
}

@thread(main)
test "a kind sets the default key, the destructive flag, or the border; the tint follows the border" {
  const button = WebKit.NSButton.alloc().init();
  button.bezelStyle = WebKit.NSBezelStylePush;
  styleButton(button, ButtonKind.primary);
  const primaryKey: String = button.keyEquivalent;
  expect(primaryKey).toEqual("\r");
  expect(button.bordered).toEqual(true);
  styleButton(button, ButtonKind.destructive);
  const destructiveKey: String = button.keyEquivalent;
  expect(destructiveKey).toEqual("");
  expect(button.hasDestructiveAction).toEqual(true);
  const danger = Color.danger;
  const red = nsColor(in danger);
  tintButton(button, red);
  expect(button.bezelColor != null).toEqual(true);
  expect(button.contentTintColor == null).toEqual(true);
  styleButton(button, ButtonKind.plain);
  expect(button.bordered).toEqual(false);
  expect(button.hasDestructiveAction).toEqual(false);
  expect(button.bezelColor == null).toEqual(true);
  const moved = button.contentTintColor;
  expect(moved != null).toEqual(true);
  if (moved != null) expect(moved.isEqual(red)).toEqual(true);
}

@thread(main)
test "a small button is smaller than a regular one, its title's font included" {
  const button = WebKit.NSButton.alloc().init();
  button.bezelStyle = WebKit.NSBezelStylePush;
  button.title = "Archive all";
  const regular = button.fittingSize;
  button.controlSize = nsControlSize(ControlSize.small);
  const small = button.fittingSize;
  expect(small.height < regular.height).toEqual(true);
  expect(small.width < regular.width).toEqual(true);
  button.controlSize = nsControlSize(ControlSize.large);
  expect(button.fittingSize.height > regular.height).toEqual(true);
}

@thread(main)
test "an adaptive color resolves to its light or its dark color" {
  const pair = Color.adaptive(Adaptive({ light: Rgb({ red: 1, green: 0.5, blue: 0 }), dark: Rgb({ red: 0, green: 0.25, blue: 1 }) }));
  const color = nsColor(in pair);
  const light = WebKit.NSAppearance.appearanceNamed(WebKit.NSAppearanceNameAqua);
  const dark = WebKit.NSAppearance.appearanceNamed(WebKit.NSAppearanceNameDarkAqua);
  expect(light != null && dark != null).toEqual(true);
  if (light != null && dark != null) {
    const inLight = resolve(light, color);
    expect(near(inLight.red, 1) && near(inLight.green, 0.5) && near(inLight.blue, 0)).toEqual(true);
    const inDark = resolve(dark, color);
    expect(near(inDark.red, 0) && near(inDark.green, 0.25) && near(inDark.blue, 1)).toEqual(true);
  }
}

@thread(main)
test "a surface is the content background in a light window, and a faint fill over a dark one" {
  const surface = Color.surface;
  const color = nsColor(in surface);
  const light = WebKit.NSAppearance.appearanceNamed(WebKit.NSAppearanceNameAqua);
  const dark = WebKit.NSAppearance.appearanceNamed(WebKit.NSAppearanceNameDarkAqua);
  expect(light != null && dark != null).toEqual(true);
  if (light != null && dark != null) {
    const inLight = resolve(light, color);
    const content = resolve(light, WebKit.NSColor.textBackgroundColor);
    expect(near(inLight.red, content.red) && near(inLight.blue, content.blue)).toEqual(true);
    const inDark = resolve(dark, color);
    const fill = resolve(dark, WebKit.NSColor.quaternarySystemFillColor);
    expect(near(inDark.red, fill.red) && near(inDark.blue, fill.blue)).toEqual(true);
    expect(near(inDark.red, resolve(dark, WebKit.NSColor.textBackgroundColor).red)).toEqual(false);
  }
}

// What controls reported, in order.
@thread(main)
class Reported {
  text: String;
}

@thread(main)
test "a checkbox and a switch report a click's new state; setOn shows a state without reporting it" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const seen = new Reported({ text: "" });
  const checkbox = window.addToggle(window.content(), false, move (checked: boolean): void => {
    seen.text = `${seen.text}checkbox ${checked}; `;
  });
  const toggle = window.addToggle(window.content(), true, move (checked: boolean): void => {
    seen.text = `${seen.text}switch ${checked}; `;
  });
  const title = "Agree";
  expect(window.setText(checkbox, in title)).toEqual(true);
  const box = viewAt(window, Array<usize>(0));
  const flip = viewAt(window, Array<usize>(1));
  expect(box instanceof WebKit.NSButton).toEqual(true);
  expect(flip instanceof WebKit.NSSwitch).toEqual(true);
  objc.pool((): void => {
    if (box instanceof WebKit.NSButton) box.performClick(null);
    if (flip instanceof WebKit.NSSwitch) flip.performClick(null);
  });
  expect(seen.text).toEqual("checkbox true; switch true; ");
  window.setOn(checkbox, false);
  window.setOn(toggle, false);
  if (box instanceof WebKit.NSButton) expect(box.state == WebKit.NSControlStateValueOff).toEqual(true);
  if (flip instanceof WebKit.NSSwitch) expect(flip.state == WebKit.NSControlStateValueOff).toEqual(true);
  expect(seen.text).toEqual("checkbox true; switch true; ");
}

@thread(main)
test "a slider is horizontal in its range, shows a value set on it, and reports the user's" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const seen = new Reported({ text: "" });
  const slider = window.addSlider(window.content(), move (value: f64): void => {
    seen.text = `${seen.text}${value}; `;
  });
  window.setRange(slider, 0, 10);
  window.setValue(slider, 5);
  const found = viewAt(window, Array<usize>(0));
  expect(found instanceof WebKit.NSSlider).toEqual(true);
  if (found instanceof WebKit.NSSlider) {
    expect(found.vertical).toEqual(false);
    expect(found.maxValue).toEqual(10.0);
    expect(found.doubleValue).toEqual(5.0);
    expect(found.fittingSize.width < found.fittingSize.height * 10).toEqual(true);
    objc.pool((): void => {
      found.accessibilityPerformIncrement();
    });
    expect(seen.text).toEqual(`${found.doubleValue}; `);
    expect(found.doubleValue > 5.0).toEqual(true);
  }
}

@thread(main)
test "a text area is a plain-text view in a scroll view that shows text set on it, reports the user's edits, and stops editing when disabled" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const seen = new Reported({ text: "" });
  const notes = window.addTextArea(window.content(), move (in text: String): void => {
    seen.text = `${seen.text}${text}; `;
  });
  window.setFieldText(notes, "one\ntwo");
  const found = viewAt(window, Array<usize>(0));
  expect(found instanceof WebKit.NSScrollView).toEqual(true);
  if (found instanceof WebKit.NSScrollView) {
    const area = found.documentView;
    expect(area instanceof WebKit.NSTextView).toEqual(true);
    if (area instanceof WebKit.NSTextView) {
      const shown: String = area.string;
      expect(shown).toEqual("one\ntwo");
      expect(area.richText).toEqual(false);
      // Text set on it isn't the user's.
      expect(seen.text).toEqual("");
      objc.pool((): void => {
        area.replaceCharactersInRange(WebKit.NSMakeRange(7, 0), withString: "!");
        area.didChangeText();
      });
      expect(seen.text).toEqual("one\ntwo!; ");
      window.setEnabled(notes, false);
      expect(area.editable).toEqual(false);
      window.setEnabled(notes, true);
      expect(area.editable).toEqual(true);
    }
  }
}

@thread(main)
test "a stepper has its step and range and reports the user's steps" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const seen = new Reported({ text: "" });
  const stepper = window.addStepper(window.content(), move (value: f64): void => {
    seen.text = `${seen.text}${value}; `;
  });
  window.setStep(stepper, 2);
  window.setRange(stepper, 0, 5);
  window.setValue(stepper, 2);
  const found = viewAt(window, Array<usize>(0));
  expect(found instanceof WebKit.NSStepper).toEqual(true);
  if (found instanceof WebKit.NSStepper) {
    expect(found.increment).toEqual(2.0);
    expect(found.minValue).toEqual(0.0);
    expect(found.maxValue).toEqual(5.0);
    expect(found.doubleValue).toEqual(2.0);
    expect(found.autorepeat).toEqual(true);
    expect(seen.text).toEqual("");
    // As a click on its up arrow does.
    found.doubleValue = 4;
    objc.pool((): void => {
      const sent = found.sendAction(found.action, to: found.target);
    });
    expect(seen.text).toEqual("4; ");
  }
}

@thread(main)
test "a date picker shows a day set on it, rolls a day past its month's end over, and reports the user's pick" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const seen = new Reported({ text: "" });
  const field = window.addDatePicker(window.content(), false, move (in date: CalendarDate): void => {
    seen.text = `${seen.text}${date.year}-${date.month}-${date.day}; `;
  });
  const month = window.addDatePicker(window.content(), true, move (in date: CalendarDate): void => {});
  window.setDate(field, CalendarDate({ year: 2026, month: 12, day: 18 }));
  const found = viewAt(window, Array<usize>(0));
  const grid = viewAt(window, Array<usize>(1));
  expect(found instanceof WebKit.NSDatePicker).toEqual(true);
  if (grid instanceof WebKit.NSDatePicker) expect(grid.datePickerStyle == WebKit.NSDatePickerStyleClockAndCalendar).toEqual(true);
  if (found instanceof WebKit.NSDatePicker) {
    expect(found.datePickerStyle == WebKit.NSDatePickerStyleTextFieldAndStepper).toEqual(true);
    const calendar = WebKit.NSCalendar.currentCalendar;
    expect(calendar.component(WebKit.NSCalendarUnitDay, fromDate: found.dateValue)).toEqual(isize(18));
    window.setDate(field, CalendarDate({ year: 2027, month: 2, day: 30 }));
    expect(calendar.component(WebKit.NSCalendarUnitMonth, fromDate: found.dateValue)).toEqual(isize(3));
    expect(calendar.component(WebKit.NSCalendarUnitDay, fromDate: found.dateValue)).toEqual(isize(2));
    expect(seen.text).toEqual("");
    objc.pool((): void => {
      const sent = found.sendAction(found.action, to: found.target);
    });
    expect(seen.text).toEqual("2027-3-2; ");
  }
}

@thread(main)
test "a pop-up and a segmented control show their options, repeats included, and a selection past them shows none" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const seen = new Reported({ text: "" });
  const popUp = window.addChoice(window.content(), false, move (index: usize): void => {
    seen.text = `${seen.text}pop-up ${index}; `;
  });
  const segmented = window.addChoice(window.content(), true, move (index: usize): void => {
    seen.text = `${seen.text}segmented ${index}; `;
  });
  const names = Array<String>("One", "Two", "One");
  expect(window.setOptions(popUp, in names)).toEqual(true);
  expect(window.setOptions(popUp, in names)).toEqual(false);
  expect(window.setOptions(segmented, in names)).toEqual(true);
  expect(window.setOptions(segmented, in names)).toEqual(false);
  window.setSelection(popUp, 2);
  window.setSelection(segmented, 1);
  const menu = viewAt(window, Array<usize>(0));
  const bar = viewAt(window, Array<usize>(1));
  expect(menu instanceof WebKit.NSPopUpButton).toEqual(true);
  expect(bar instanceof WebKit.NSSegmentedControl).toEqual(true);
  if (menu instanceof WebKit.NSPopUpButton) {
    expect(menu.numberOfItems).toEqual(isize(3));
    expect(menu.indexOfSelectedItem).toEqual(isize(2));
    const items = menu.menu;
    if (items != null) {
      objc.pool((): void => {
        items.performActionForItemAtIndex(1);
      });
    }
    expect(menu.indexOfSelectedItem).toEqual(isize(1));
    window.setSelection(popUp, 7);
    expect(menu.indexOfSelectedItem).toEqual(isize(-1));
  }
  if (bar instanceof WebKit.NSSegmentedControl) {
    expect(bar.segmentCount).toEqual(isize(3));
    expect(bar.selectedSegment).toEqual(isize(1));
    bar.selectedSegment = 2;
    objc.pool((): void => {
      bar.performClick(null);
    });
    window.setSelection(segmented, 7);
    expect(bar.selectedSegment).toEqual(isize(-1));
  }
  expect(seen.text).toEqual("pop-up 1; segmented 2; ");
}

@thread(main)
test "a progress is a bar or a spinner from 0 to 1; an indeterminate one has no value" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const bar = window.addProgress(window.content(), false, false);
  const spinner = window.addProgress(window.content(), true, true);
  window.setValue(bar, 0.25);
  const shownBar = viewAt(window, Array<usize>(0));
  const shownSpinner = viewAt(window, Array<usize>(1));
  expect(shownBar instanceof WebKit.NSProgressIndicator).toEqual(true);
  expect(shownSpinner instanceof WebKit.NSProgressIndicator).toEqual(true);
  if (shownBar instanceof WebKit.NSProgressIndicator) {
    expect(shownBar.style == WebKit.NSProgressIndicatorStyleBar).toEqual(true);
    expect(shownBar.indeterminate).toEqual(false);
    expect(shownBar.maxValue).toEqual(1.0);
    expect(shownBar.doubleValue).toEqual(0.25);
  }
  if (shownSpinner instanceof WebKit.NSProgressIndicator) {
    expect(shownSpinner.style == WebKit.NSProgressIndicatorStyleSpinning).toEqual(true);
    expect(shownSpinner.indeterminate).toEqual(true);
    expect(shownSpinner.fittingSize.width > 0.0).toEqual(true);
  }
}

@thread(main)
function toolbarNames(in toolbar: WebKit.NSToolbar): String {
  let names = "";
  const items = toolbar.items;
  let index: usize = 0;
  while (index < items.count) {
    const item = items.objectAtIndex(index);
    if (item instanceof WebKit.NSToolbarItem) {
      const name: String = item.itemIdentifier;
      names = names == "" ? name : `${names}, ${name}`;
    }
    index = index + 1;
  }
  return names;
}

@thread(main)
test "a toolbar's search field reports its text as the user types, and submits on Return" {
  const options = Window({ title: () => "", width: 600, height: 400, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const seen = new Reported({ text: "" });
  const slots = Array<ToolbarSlot>(ToolbarSlot({ group: ToolbarGroup.content, kind: ToolbarKind.search }));
  window.setToolbar(in slots, (index: usize): void => {}, move (index: usize, in text: String): void => {
    seen.text = `${seen.text}${text}; `;
  }, move (index: usize): void => {
    seen.text = `${seen.text}submit; `;
  });
  let native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native != null) {
    const toolbar = native.toolbar;
    expect(toolbar != null).toEqual(true);
    if (toolbar != null) {
      const item = toolbar.items.objectAtIndex(0);
      expect(item instanceof WebKit.NSSearchToolbarItem).toEqual(true);
      if (item instanceof WebKit.NSSearchToolbarItem) {
        const field = item.searchField;
        // Text set on it isn't the user's.
        window.setToolbarText(0, "a");
        expect(seen.text).toEqual("");
        // A keystroke: AppKit's field editor tells the field its text changed.
        const editor = native.fieldEditor(true, forObject: field);
        expect(editor != null).toEqual(true);
        if (editor != null) {
          objc.pool((): void => {
            field.stringValue = "ab";
            editor.string = "ab";
            field.textDidChange(WebKit.NSNotification.notificationWithName(WebKit.NSTextDidChangeNotification, object: editor));
          });
        }
        expect(seen.text).toEqual("ab; ");
        field.performClick(null);
        expect(seen.text).toEqual("ab; ab; submit; ");
        // The keyboard leaves the field: no Return.
        if (editor != null) {
          objc.pool((): void => {
            field.textDidEndEditing(WebKit.NSNotification.notificationWithName(WebKit.NSTextDidEndEditingNotification, object: editor));
          });
        }
        expect(seen.text).toEqual("ab; ab; submit; ");
      }
    }
  }
}

@thread(main)
test "a toolbar's search field given the keyboard before its window shows has it from then, unless it's given back" {
  const options = Window({ title: () => "", width: 600, height: 400, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const slots = Array<ToolbarSlot>(
    ToolbarSlot({ group: ToolbarGroup.content, kind: ToolbarKind.search }),
    ToolbarSlot({ group: ToolbarGroup.content, kind: ToolbarKind.search })
  );
  window.setToolbar(in slots, (index: usize): void => {}, (index: usize, in text: String): void => {}, (index: usize): void => {});
  expect(window.isToolbarFocused(1)).toEqual(false);
  window.setToolbarFocus(1, true);
  expect(window.isToolbarFocused(1)).toEqual(true);
  expect(window.isToolbarFocused(0)).toEqual(false);
  window.setToolbarFocus(1, false);
  expect(window.isToolbarFocused(1)).toEqual(false);
}

@thread(main)
test "a toolbar button's label and icon, and a search field's placeholder, change after the toolbar is set" {
  const options = Window({ title: () => "", width: 600, height: 400, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const slots = Array<ToolbarSlot>(
    ToolbarSlot({ group: ToolbarGroup.content, kind: ToolbarKind.button }),
    ToolbarSlot({ group: ToolbarGroup.content, kind: ToolbarKind.search })
  );
  window.setToolbar(in slots, (index: usize): void => {}, (index: usize, in text: String): void => {}, (index: usize): void => {});
  window.setToolbarLabel(0, "Play");
  const icon = ImageSource.icon(Icon.play);
  window.setToolbarIcon(0, in icon);
  window.setToolbarLabel(1, "Search 3 notes");
  window.setToolbarLabel(0, "Pause");
  let native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native != null) {
    const toolbar = native.toolbar;
    expect(toolbar != null).toEqual(true);
    if (toolbar != null) {
      const button = toolbar.items.objectAtIndex(0);
      expect(button instanceof WebKit.NSToolbarItem).toEqual(true);
      if (button instanceof WebKit.NSToolbarItem) {
        const label: String = button.label;
        expect(label).toEqual("Pause");
        expect(button.image != null).toEqual(true);
      }
      const search = toolbar.items.objectAtIndex(1);
      expect(search instanceof WebKit.NSSearchToolbarItem).toEqual(true);
      if (search instanceof WebKit.NSSearchToolbarItem) {
        const placeholder = search.searchField.placeholderString;
        expect(placeholder != null).toEqual(true);
        if (placeholder != null) {
          const text: String = placeholder;
          expect(text).toEqual("Search 3 notes");
        }
      }
    }
  }
}

@thread(main)
class Typed {
  text: String;
}

// What a screen reader calls the view, "" for nothing.
@thread(main)
function spoken(in view: WebKit.NSView): String {
  const element = WebKit.NSAccessibilityUnignoredDescendant(view);
  if (element instanceof WebKit.NSCell) {
    const label = element.accessibilityLabel;
    if (label == null) return "";
    const text: String = label;
    return text;
  }
  const label = view.accessibilityLabel;
  if (label == null) return "";
  const text: String = label;
  return text;
}

@thread(main)
test "a control's label reaches the part of it a screen reader meets" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const root = window.content();
  const views = Array<ViewId>(
    window.addTextField(root, false, (in text: String): void => {}, Option.none),
    window.addTextField(root, true, (in text: String): void => {}, Option.none),
    window.addSlider(root, (value: f64): void => {}),
    window.addStepper(root, (value: f64): void => {}),
    window.addDatePicker(root, false, (in date: CalendarDate): void => {}),
  );
  let index: usize = 0;
  while (index < views.length) {
    const shown = viewAt(window, Array<usize>(index));
    expect(shown != null).toEqual(true);
    if (shown != null) {
      window.setAccessibilityLabel(views[index], "Volume");
      expect(spoken(in shown)).toEqual("Volume");
      window.setAccessibilityLabel(views[index], "");
      expect(spoken(in shown)).toEqual("");
    }
    index = index + 1;
  }
  const field = viewAt(window, Array<usize>(0));
  window.setAccessibilityLabel(views[0], "Email");
  const room = Insets.axes(10, 6);
  window.setBare(views[0], in room);   // which gives it another cell
  if (field != null) expect(spoken(in field)).toEqual("Email");
}

@thread(main)
test "a password field hides its text, also without its frame, tells what's typed, and can be turned off" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const typed = new Typed({ text: "" });
  const field = window.addTextField(window.content(), true, move (in text: String): void => {
    let now = typed;
    now.text = copy text;
  }, Option.none);
  const found = viewAt(window, Array<usize>(0));
  expect(found instanceof WebKit.NSTextField).toEqual(true);
  if (found instanceof WebKit.NSTextField) {
    expect(found.cell instanceof WebKit.NSSecureTextFieldCell).toEqual(true);
    expect(found.bezeled).toEqual(true);
    const inside = Insets.axes(10, 6);
    window.setBare(field, in inside);
    window.setFieldText(field, "old");
    window.setFrame(field, Frame({ x: 0, y: 0, width: 200, height: 30 }));
    const cell = found.cell;
    expect(cell instanceof WebKit.NSSecureTextFieldCell).toEqual(true);
    expect(found.bezeled).toEqual(false);
    if (cell != null) expect(cell.drawingRectForBounds(found.bounds).origin.x).toEqual(8);
    const host = found.window;
    if (host != null) expect(host.makeFirstResponder(found)).toEqual(true);
    const editor = found.currentEditor();
    expect(editor instanceof WebKit.NSTextView).toEqual(true);
    if (editor instanceof WebKit.NSTextView) {
      const word: WebKit.NSString = "secret";   // over all of it, which focus selected
      editor.insertText(word, replacementRange: editor.selectedRange);
    }
    expect(typed.text).toEqual("secret");
    window.setEnabled(field, false);
    expect(found.enabled).toEqual(false);
  }
}

@thread(main)
test "a field's placeholder and each tab's label change in AppKit" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const field = window.addTextField(window.content(), false, (in text: String): void => {}, Option.none);
  window.setPlaceholder(field, "Name");
  const tabs = window.addTabs(window.content(), (index: usize): void => {});
  const first = window.addTab(tabs);
  const second = window.addTab(tabs);
  window.setTabLabel(second, "Advanced");
  window.setTabLabel(first, "General");
  const typed = viewAt(window, Array<usize>(0));
  expect(typed instanceof WebKit.NSTextField).toEqual(true);
  if (typed instanceof WebKit.NSTextField) {
    const placeholder = typed.placeholderString;
    expect(placeholder != null).toEqual(true);
    if (placeholder != null) {
      const text: String = placeholder;
      expect(text).toEqual("Name");
    }
  }
  const tabView = viewAt(window, Array<usize>(1));
  expect(tabView instanceof WebKit.NSTabView).toEqual(true);
  if (tabView instanceof WebKit.NSTabView) {
    const general: String = tabView.tabViewItemAtIndex(0).label;
    const advanced: String = tabView.tabViewItemAtIndex(1).label;
    expect(`${general}, ${advanced}`).toEqual("General, Advanced");
  }
}

@thread(main)
test "a window with a sidebar and an inspector splits into AppKit's panes, and its toolbar follows their edges" {
  const options = Window({ title: () => "", width: 900, height: 500, sidebar: Sidebar(), inspector: Inspector(), content: Spacer() });
  let window = new MacWindow(specOf(in options));
  let native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native != null) {
    expect(has(in native, WebKit.NSWindowStyleMaskFullSizeContentView)).toEqual(true);
    expect(native.contentRectForFrameRect(native.frame).size.width).toEqual(900.0);   // not grown to the panes' widths
    const controller = native.contentViewController;
    expect(controller instanceof WebKit.NSSplitViewController).toEqual(true);
    if (controller instanceof WebKit.NSSplitViewController) expect(controller.splitViewItems.count).toEqual(usize(3));
    const slots = Array<ToolbarSlot>(
      ToolbarSlot({ group: ToolbarGroup.sidebar, kind: ToolbarKind.toggleSidebar }),
      ToolbarSlot({ group: ToolbarGroup.content, kind: ToolbarKind.button }),
      ToolbarSlot({ group: ToolbarGroup.content, kind: ToolbarKind.search }),
      ToolbarSlot({ group: ToolbarGroup.inspector, kind: ToolbarKind.toggleInspector })
    );
    window.setToolbar(in slots, (index: usize): void => {}, (index: usize, in text: String): void => {}, (index: usize): void => {});
    const toolbar = native.toolbar;
    expect(toolbar != null).toEqual(true);
    if (toolbar != null) expect(toolbarNames(in toolbar)).toEqual("NSToolbarToggleSidebarItem, NSToolbarSidebarTrackingSeparatorItemIdentifier, zapp.item.1, zapp.item.2, NSToolbarInspectorTrackingSeparatorItemIdentifier, NSToolbarToggleInspectorItem");
  }
  expect(window.state().sidebarShown).toEqual(true);
  expect(window.state().inspectorShown).toEqual(true);
  window.setPaneShown(WindowPane.inspector, false);
  expect(window.state().inspectorShown).toEqual(false);
  expect(window.state().sidebarShown).toEqual(true);
}

// How far each pane's layout root stays below the window's top edge.
@thread(main)
function paneGap(in window: MacWindow, index: usize): f64 {
  const item = paneItem(in window, index);
  if (item == null) return -1;
  const pane = item.viewController.view;
  pane.layoutSubtreeIfNeeded();
  const inner = pane.subviews.objectAtIndex(0);
  if (!(inner instanceof WebKit.NSView)) return -1;
  return pane.bounds.size.height - inner.frame.size.height;
}

@thread(main)
test "beside a sidebar the content runs to the top under a hidden title bar, and stays below a standard one" {
  const hidden = Window({ title: () => "", width: 900, height: 500, titleBar: TitleBar.hidden, sidebar: Sidebar(), content: Spacer() });
  const under = new MacWindow(specOf(in hidden));
  expect(paneGap(in under, 0) > 0.0).toEqual(true);
  expect(paneGap(in under, 1)).toEqual(0.0);
  // The traffic lights are over the sidebar, but the title bar is over both.
  const content = paneItem(in under, 1);
  if (content != null) {
    const covered = underButtons(content.viewController.view);
    expect(covered.left).toEqual(0);
    expect(covered.height > 20).toEqual(true);
  }
  expect(content != null).toEqual(true);
  const standard = Window({ title: () => "", width: 900, height: 500, sidebar: Sidebar(), content: Spacer() });
  const below = new MacWindow(specOf(in standard));
  expect(paneGap(in below, 1) > 0.0).toEqual(true);
}

// The view a click at this point of `view` goes to.
@thread(main)
function clicked(in view: WebKit.NSView, x: f64, y: f64): WebKit.NSView | null {
  const window = view.window;
  if (window == null) return null;
  const content = window.contentView;
  if (content == null) return null;
  const frame = content.superview;
  if (frame == null) return null;
  return frame.hitTest(view.convertPoint(WebKit.NSMakePoint(x, y), toView: frame));
}

@thread(main)
test "a sidebar with a header starts at the top, beside the traffic lights, and a press up there reaches its view" {
  const header: View = Spacer();
  const options = Window({ title: () => "", width: 900, height: 500, titleBar: TitleBar.hidden, sidebar: Sidebar({ header: header }), content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const pane = window.windowPane(WindowPane.sidebar, (): void => {});
  expect(paneGap(in window, 0)).toEqual(0.0);
  const covered = window.coveredPane(pane);
  expect(covered.left > 50 && covered.left < 100).toEqual(true);
  expect(covered.right).toEqual(0);
  expect(covered.height > 20 && covered.height < 50).toEqual(true);
  const tally = new Tally({ presses: 0, pressed: false });
  const row = window.addContainer(pane);
  window.setFrame(row, Frame({ x: 0, y: 0, width: 220, height: covered.height }));
  const button = window.addPressable(row, PressableRole.button, move (): void => {
    tally.presses = tally.presses + 1;
  }, (state: Interaction): void => {});
  window.setFrame(button, Frame({ x: covered.left, y: 3, width: 26, height: 26 }));
  const item = paneItem(in window, 0);
  expect(item != null).toEqual(true);
  if (item == null) return;
  const inner = item.viewController.view.subviews.objectAtIndex(0);
  if (!(inner instanceof WebKit.NSView)) return;
  const x = f64(covered.left) + 13;
  const target = clicked(in inner, x, 16);
  const down = mouse(WebKit.NSEventTypeLeftMouseDown, in inner, x, 16);
  const up = mouse(WebKit.NSEventTypeLeftMouseUp, in inner, x, 16);
  if (target != null && down != null && up != null) {
    target.mouseDown(down);
    target.mouseUp(up);
  }
  expect(tally.presses).toEqual(1);
  // Like a button, it doesn't move the window. What's beside it does.
  expect(target != null && !target.mouseDownCanMoveWindow).toEqual(true);
  const beside = clicked(in inner, x + 60, 16);
  expect(beside != null && beside.mouseDownCanMoveWindow).toEqual(true);
  // AppKit slides the pane past the window's edge. Its header doesn't shift in it.
  window.setPaneShown(WindowPane.sidebar, false);
  let step = 0;
  while (step < 8) {
    expect(sameCovered(window.coveredPane(pane), covered)).toEqual(true);
    WebKit.NSRunLoop.currentRunLoop.runUntilDate(WebKit.NSDate.dateWithTimeIntervalSinceNow(0.03));
    step = step + 1;
  }
}

@thread(main)
test "a pane's header stays below a title bar, a toolbar, and has the whole width where the window has no buttons" {
  const header: View = Spacer();
  const standard = Window({ title: () => "", width: 900, height: 500, sidebar: Sidebar({ header: header }), content: Spacer() });
  let titled = new MacWindow(specOf(in standard));
  const below = titled.windowPane(WindowPane.sidebar, (): void => {});
  expect(paneGap(in titled, 0) > 0.0).toEqual(true);
  expect(sameCovered(titled.coveredPane(below), Covered())).toEqual(true);
  const top: View = Spacer();
  const hidden = Window({ title: () => "", width: 900, height: 500, titleBar: TitleBar.hidden, sidebar: Sidebar({ header: top }), content: Spacer() });
  let tooled = new MacWindow(specOf(in hidden));
  const under = tooled.windowPane(WindowPane.sidebar, (): void => {});
  expect(paneGap(in tooled, 0)).toEqual(0.0);
  const slots = Array<ToolbarSlot>(ToolbarSlot({ group: ToolbarGroup.content, kind: ToolbarKind.button }));
  tooled.setToolbar(in slots, (index: usize): void => {}, (index: usize, in text: String): void => {}, (index: usize): void => {});
  expect(paneGap(in tooled, 0) > 40.0).toEqual(true);
  expect(sameCovered(tooled.coveredPane(under), Covered())).toEqual(true);
  const first: View = Spacer();
  const last: View = Spacer();
  const none = Window({ title: () => "", width: 900, height: 500, titleBar: TitleBar.none, sidebar: Sidebar({ header: first }), inspector: Inspector({ header: last }), content: Spacer() });
  let bare = new MacWindow(specOf(in none));
  const start = bare.windowPane(WindowPane.sidebar, (): void => {});
  expect(paneGap(in bare, 0)).toEqual(0.0);
  expect(paneGap(in bare, 2)).toEqual(0.0);
  expect(sameCovered(bare.coveredPane(start), Covered())).toEqual(true);
}

// The window's split items, in order: sidebar, content, inspector.
@thread(main)
function paneItem(in window: MacWindow, index: usize): WebKit.NSSplitViewItem | null {
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  if (native == null) return null;
  const controller = native.contentViewController;
  if (!(controller instanceof WebKit.NSSplitViewController)) return null;
  const item = controller.splitViewItems.objectAtIndex(index);
  if (item instanceof WebKit.NSSplitViewItem) return item;
  return null;
}

@thread(main)
test "a pane's limits set how far AppKit lets the user drag it and whether they can hide it" {
  const options = Window({ title: () => "", width: 900, height: 500, sidebar: Sidebar({ width: 200 }), inspector: Inspector(), content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const sidebar = paneItem(in window, 0);
  const inspector = paneItem(in window, 2);
  expect(sidebar != null && inspector != null).toEqual(true);
  if (sidebar == null || inspector == null) return;
  // The panes start at the widths asked for.
  expect(sidebar.viewController.view.frame.size.width).toEqual(200.0);
  expect(inspector.viewController.view.frame.size.width).toEqual(270.0);
  window.setPaneLimits(WindowPane.sidebar, PaneLimits({ minWidth: 180, maxWidth: 320, resizable: true, collapsible: false }));
  expect(sidebar.minimumThickness).toEqual(180.0);
  expect(sidebar.maximumThickness).toEqual(320.0);
  expect(sidebar.canCollapse).toEqual(false);
  // No limits: AppKit's own minimum, and no maximum, which unpins an inspector.
  window.setPaneLimits(WindowPane.inspector, PaneLimits({ minWidth: 0, maxWidth: 0, resizable: true, collapsible: true }));
  expect(inspector.minimumThickness).toEqual(270.0);
  expect(inspector.maximumThickness).toEqual(-1.0);
  expect(inspector.canCollapse).toEqual(true);
  // Not resizable: it stays at the width it has.
  window.setPaneLimits(WindowPane.sidebar, PaneLimits({ minWidth: 0, maxWidth: 0, resizable: false, collapsible: true }));
  expect(sidebar.minimumThickness).toEqual(200.0);
  expect(sidebar.maximumThickness).toEqual(200.0);
  // A sidebar that starts narrower than AppKit's minimum keeps its width.
  const narrow = Window({ title: () => "", width: 900, height: 500, sidebar: Sidebar({ width: 120 }), content: Spacer() });
  let small = new MacWindow(specOf(in narrow));
  small.setPaneLimits(WindowPane.sidebar, PaneLimits({ minWidth: 0, maxWidth: 0, resizable: true, collapsible: true }));
  const item = paneItem(in small, 0);
  if (item != null) expect(item.minimumThickness).toEqual(120.0);
}

// The lights in `around`, from left to right.
@thread(main)
function lightsIn(around: WebKit.NSView): Array<DividerLight> {
  let lights = Array<DividerLight>();
  let index: usize = 0;
  while (index < around.subviews.count) {
    const view = around.subviews.objectAtIndex(index);
    if (view instanceof DividerLight) lights.push(view);
    index = index + 1;
  }
  return lights;
}

// Where a light's middle is.
@thread(main)
function middle(light: DividerLight): f64 {
  return light.frame.origin.x + light.frame.size.width / 2;
}

// AppKit puts a view on whole pixels.
@thread(main)
function isAt(light: DividerLight, x: f64): boolean {
  return middle(light) > x - 1 && middle(light) < x + 1;
}

@thread(main)
test "a sidebar's divider lights over AppKit's own, which keeps the clicks, until the drag ends" {
  const options = Window({ title: () => "", width: 900, height: 500, sidebar: Sidebar({ width: 200 }), inspector: Inspector(), content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  const controller = native.contentViewController;
  expect(controller instanceof WebKit.NSSplitViewController).toEqual(true);
  if (!(controller instanceof WebKit.NSSplitViewController)) return;
  const around = controller.view;
  expect(lightsIn(around).length).toEqual(usize(0));   // no color, no light
  window.setPaneHighlight(WindowPane.sidebar, Color.accent);
  window.setPaneHighlight(WindowPane.sidebar, Color.danger);
  around.layoutSubtreeIfNeeded();
  const lights = lightsIn(around);
  expect(lights.length).toEqual(usize(1));
  let light = lights[0];
  expect(isAt(light, 200)).toEqual(true);
  expect(light.frame.size.height).toEqual(around.bounds.size.height);
  const under = around.hitTest(WebKit.NSMakePoint(200, 100));
  expect(under == controller.splitView).toEqual(true);
  const layer = light.layer;
  if (layer != null) expect(layer.zPosition).toEqual(1.0);
  expect(light.lit()).toEqual(false);
  light.follow(true, false);
  expect(light.lit()).toEqual(true);
  light.follow(false, true);   // the pointer ran ahead of the drag
  expect(light.lit()).toEqual(true);
  light.follow(false, false);
  expect(light.lit()).toEqual(false);
  // It goes with the pane, and comes back unlit.
  light.follow(true, false);
  const sidebar = paneItem(in window, 0);
  if (sidebar != null) sidebar.collapsed = true;
  expect(light.hidden).toEqual(true);
  if (sidebar != null) sidebar.collapsed = false;
  expect(light.hidden).toEqual(false);
  expect(light.lit()).toEqual(false);
  // A pane that stops being resizable puts it out.
  light.follow(true, false);
  window.setPaneLimits(WindowPane.sidebar, PaneLimits({ minWidth: 0, maxWidth: 0, resizable: false, collapsible: true }));
  expect(light.lit()).toEqual(false);
  window.setPaneLimits(WindowPane.sidebar, PaneLimits({ minWidth: 0, maxWidth: 0, resizable: true, collapsible: true }));
  expect(light.lit()).toEqual(true);
  window.setPaneHighlight(WindowPane.inspector, Color.accent);
  around.layoutSubtreeIfNeeded();
  const both = lightsIn(around);
  expect(both.length).toEqual(usize(2));
  const inspector = paneItem(in window, 2);
  if (inspector != null) {
    const pane = inspector.viewController.view;
    const edge = around.convertRect(pane.bounds, fromView: pane).origin.x;
    expect(isAt(both[0], edge) || isAt(both[1], edge)).toEqual(true);
  }
}

// The user's drag of a window's divider at `start`, through AppKit's own
// tracking of the mouse, and the button coming up at the last of `through`.
@thread(main)
function dragPaneEdge(controller: WebKit.NSSplitViewController, start: f64, through: Array<f64>): void {
  const around = controller.view;
  const application = WebKit.NSApplication.sharedApplication;
  let last = start;
  for (const x of through) {
    const moved = mouse(WebKit.NSEventTypeLeftMouseDragged, in around, x, 100);
    if (moved != null) application.postEvent(moved, atStart: false);
    last = x;
  }
  const up = mouse(WebKit.NSEventTypeLeftMouseUp, in around, last, 100);
  if (up != null) application.postEvent(up, atStart: false);
  const down = mouse(WebKit.NSEventTypeLeftMouseDown, in around, start, 100);
  if (down != null) controller.splitView.mouseDown(down);
}

@thread(main)
test "a divider's light lasts through a drag that closes its pane and opens it again" {
  const options = Window({ title: () => "", width: 900, height: 500, sidebar: Sidebar({ width: 200 }), inspector: Inspector({ width: 200 }), content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  if (native == null) return;
  const controller = native.contentViewController;
  expect(controller instanceof WebKit.NSSplitViewController).toEqual(true);
  if (!(controller instanceof WebKit.NSSplitViewController)) return;
  const around = controller.view;
  const limits = PaneLimits({ minWidth: 160, maxWidth: 320, resizable: true, collapsible: true });
  window.setPaneLimits(WindowPane.sidebar, copy limits);
  window.setPaneHighlight(WindowPane.sidebar, Color.accent);
  around.layoutSubtreeIfNeeded();
  let light = lightsIn(around)[0];
  const sidebar = paneItem(in window, 0);
  if (sidebar == null) return;
  light.follow(true, false);
  dragPaneEdge(controller, 200, Array<f64>(120, 20, 180));
  expect(sidebar.collapsed).toEqual(false);
  expect(light.hidden).toEqual(false);
  expect(light.lit()).toEqual(true);
  WebKit.NSRunLoop.currentRunLoop.runUntilDate(WebKit.NSDate.dateWithTimeIntervalSinceNow(0.2));
  expect(light.lit()).toEqual(false);   // the button is up
  // Let go while it's closed, it isn't lit when the app shows the pane.
  light.follow(true, false);
  dragPaneEdge(controller, 180, Array<f64>(120, 20));
  expect(sidebar.collapsed).toEqual(true);
  WebKit.NSRunLoop.currentRunLoop.runUntilDate(WebKit.NSDate.dateWithTimeIntervalSinceNow(0.2));
  sidebar.collapsed = false;
  expect(light.hidden).toEqual(false);
  expect(light.lit()).toEqual(false);
  light.follow(true, false);
  expect(light.lit()).toEqual(true);
  // The inspector's, from the other side.
  window.setPaneLimits(WindowPane.inspector, copy limits);
  window.setPaneHighlight(WindowPane.inspector, Color.accent);
  around.layoutSubtreeIfNeeded();
  const inspector = paneItem(in window, 2);
  if (inspector == null) return;
  light.follow(false, false);
  let other = lightsIn(around)[0];
  if (middle(other) < 450) other = lightsIn(around)[1];
  other.follow(true, false);
  dragPaneEdge(controller, middle(other), Array<f64>(780, 880, 720));
  expect(inspector.collapsed).toEqual(false);
  expect(other.lit()).toEqual(true);
  expect(light.lit()).toEqual(false);
  WebKit.NSRunLoop.currentRunLoop.runUntilDate(WebKit.NSDate.dateWithTimeIntervalSinceNow(0.2));
  expect(other.lit()).toEqual(false);
}

@thread(main)
test "each of a split's dividers has a light, which follows a drag and a resize and isn't a pane" {
  const options = Window({ title: () => "", content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const three = window.addSplit(window.content(), true, 100);
  window.addPane(three, 200, move (): void => {});
  window.addPane(three, 0, move (): void => {});
  window.addPane(three, 0, move (): void => {});
  window.setFrame(three, Frame({ x: 0, y: 0, width: 802, height: 200 }));
  window.setDividerHighlight(three, Color.accent);
  window.setDividerHighlight(three, Color.danger);
  const split = viewAt(window, Array<usize>(0));
  expect(split instanceof WebKit.NSSplitView).toEqual(true);
  if (!(split instanceof WebKit.NSSplitView)) return;
  expect(split.arrangedSubviews.count).toEqual(usize(3));
  const lights = lightsIn(split);
  expect(lights.length).toEqual(usize(2));
  expect(`${middle(lights[0])} ${middle(lights[1])}`).toEqual("200.5 501.5");
  split.setPosition(300, ofDividerAtIndex: 0);
  expect(`${middle(lights[0])} ${middle(lights[1])}`).toEqual("300.5 501.5");
  window.setFrame(three, Frame({ x: 0, y: 0, width: 1002, height: 300 }));
  expect(middle(lights[0])).toEqual(300.5);
  expect(middle(lights[1]) > 501.5).toEqual(true);
  expect(lights[1].frame.size.height).toEqual(300.0);
  expect(split.hitTest(WebKit.NSMakePoint(split.frame.origin.x + 300.5, split.frame.origin.y + 100)) == split).toEqual(true);
}

// An App over a RecordingHost, here for AppKit's run loop, where an ask
// resumes.
@thread(main)
test "onCloseRequest keeps a window open until it answers, for a close, a quit, the Dock's Quit and a restart" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const closes = rt.signal(0);
  let asked = new Asked({ senders: Array<OneshotSender<boolean>>(), heard: 0 });
  const asks = asked;
  const draft: View = Text({ value: () => "Draft" });
  const other: View = Text({ value: () => "Other" });
  app.open(Window({
    title: () => "Draft",
    onCloseRequest: async move (): boolean => await waitFor(asks),
    onClosed: move (): void => closes.set(closes.peek() + 1),
    content: draft,
  }));
  app.open(Window({ title: () => "Other", content: other }));
  log.clear();
  // The close button: the window stays open while it asks, and a second
  // click doesn't ask again.
  expect(host.windows[0].requestClose()).toEqual(false);
  expect(host.windows[0].requestClose()).toEqual(false);
  expect(asked.senders.length).toEqual(1);
  asked.answer(false);
  expect(log.take()).toEqual("");
  // Quit and the Dock's Quit wait for its answer: a no keeps the app running.
  app.quit(3);
  app.quit(3);   // while it asks: nothing more
  expect(asked.senders.length).toEqual(2);
  asked.answer(false);
  expect(log.take()).toEqual("");
  host.systemQuit();
  expect(log.take()).toEqual("");
  asked.answer(false);
  expect(log.take()).toEqual("terminate false");
  // A yes lets the quit go ahead, past a window with no onCloseRequest.
  host.systemQuit();
  asked.answer(true);
  expect(log.take()).toEqual("terminate true");
  app.quit(0);
  asked.answer(true);
  expect(log.take()).toEqual("stop");
  app.restart();
  asked.answer(false);
  expect(log.take()).toEqual("");
  app.restart();
  asked.answer(true);
  expect(log.take()).toEqual("restart");
  // A yes to the close button closes it, without asking again, and onClosed
  // runs once.
  expect(host.windows[0].requestClose()).toEqual(false);
  asked.answer(true);
  expect(log.take()).toEqual("destroy\nrelease");
  expect(asked.senders.length).toEqual(8);
  host.runLater();
  expect(closes.peek()).toEqual(1);
}

@thread(main)
test "onQuitRequest is asked before the windows, the last one stays open until both agree, and onQuit runs at the end" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const closes = rt.signal(0);
  let whole = new Asked({ senders: Array<OneshotSender<boolean>>(), heard: 0 });
  let asked = new Asked({ senders: Array<OneshotSender<boolean>>(), heard: 0 });
  const wholes = whole;
  const asks = asked;
  app.onQuitRequest(async move (): boolean => await waitFor(wholes));
  const quits = log;
  app.onQuit(move (): void => {
    let lines = quits;
    lines.add("on quit");
  });
  const draft: View = Text({ value: () => "Draft" });
  const other: View = Text({ value: () => "Other" });
  app.open(Window({ title: () => "Other", content: other }));
  app.open(Window({
    title: () => "Draft",
    onCloseRequest: async move (): boolean => await waitFor(asks),
    onClosed: move (): void => closes.set(closes.peek() + 1),
    content: draft,
  }));
  log.clear();
  // The app's no is the end of it. After its yes the window is asked.
  app.quit(0);
  whole.answer(false);
  expect(asked.senders.length).toEqual(0);
  app.quit(0);
  whole.answer(true);
  asked.answer(false);
  expect(log.take()).toEqual("");
  // The system may still not end an app that agreed, so onQuit waits for that.
  host.systemQuit();
  whole.answer(true);
  asked.answer(true);
  expect(log.take()).toEqual("terminate true");
  // A window that isn't the last one closes without asking the app.
  expect(host.windows[0].requestClose()).toEqual(true);
  host.windows[0].close();
  log.clear();
  // The last one asks it first, and stays open on a no from either.
  expect(host.windows[1].requestClose()).toEqual(false);
  expect(host.windows[1].requestClose()).toEqual(false);   // while it asks: nothing more
  expect(whole.senders.length).toEqual(4);
  whole.answer(false);
  expect(host.windows[1].requestClose()).toEqual(false);
  whole.answer(true);
  asked.answer(false);
  expect(log.take()).toEqual("");
  // On a yes from both it closes, and the app quits without asking again.
  expect(host.windows[1].requestClose()).toEqual(false);
  whole.answer(true);
  asked.answer(true);
  expect(log.take()).toEqual("destroy\nrelease\non quit\nstop");
  expect(closes.peek()).toEqual(1);
  expect(whole.senders.length).toEqual(6);
}

@thread(main)
test "once the system ends the app, a window it closes asks nothing and onQuit has run" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const asks = log;
  app.onQuitRequest(async move (): boolean => {
    let lines = asks;
    lines.add("asked");
    return true;
  });
  const quits = log;
  app.onQuit(move (): void => {
    let lines = quits;
    lines.add("on quit");
  });
  const draft: View = Text({ value: () => "Draft" });
  app.open(Window({ title: () => "Draft", content: draft }));
  log.clear();
  host.systemQuit();
  host.systemEnds();
  expect(log.take()).toEqual("asked\nterminate true\non quit");
  host.windows[0].close();
  expect(log.take()).toEqual("release");
}

// The answers a test gives an onCloseRequest or onQuitRequest, to its latest ask.
@thread(main)
class Asked {
  senders: Array<OneshotSender<boolean>>;
  heard: usize;   // how many answers have arrived

  function answer(agreed: boolean): void {
    const before = this.heard;
    const sent = attempt this.senders[this.senders.length - 1].send(agreed);
    match (sent) {
      success => {}
      failure(_) => {}
    }
    // shortcut: runs the run loop, where main's work runs, until the ask has
    // resumed and a little longer for what follows it; use thread.drainMain()
    // once it works under z test.
    let turns = 0;
    while (this.heard == before && turns < 250) {
      AppKit.NSRunLoop.currentRunLoop.runUntilDate(AppKit.NSDate.dateWithTimeIntervalSinceNow(0.02));
      turns = turns + 1;
    }
    AppKit.NSRunLoop.currentRunLoop.runUntilDate(AppKit.NSDate.dateWithTimeIntervalSinceNow(0.02));
  }
}

// One ask: waits for the test's answer.
@thread(main)
async function waitFor(asked: Asked): boolean {
  const { sender, receiver } = Channel<boolean>.oneshot();
  let live = asked;
  live.senders.push(sender);
  const got = await receiver.receive();
  live.heard = live.heard + 1;
  return got ?? false;
}

@thread(main)
test "a window zooms and goes back to its place and size, and a fixed-size one is never zoomed" {
  const options = Window({ title: () => "", width: 500, height: 350, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  window.setPosition(Position({ x: 200, y: 150 }));
  window.setZoomed(true);
  expect(window.state().zoomed).toEqual(true);
  window.setZoomed(false);
  expect(window.state().zoomed).toEqual(false);
  expect(window.position().x).toEqual(f32(200));
  expect(window.contentSize().width).toEqual(f32(500));
  const fixed = Window({ title: () => "", width: 300, height: 200, resizable: false, content: Spacer() });
  let small = new MacWindow(specOf(in fixed));
  expect(small.state().zoomed).toEqual(false);
  small.setZoomed(true);
  expect(small.contentSize().width).toEqual(f32(300));
}

@thread(main)
test "a change of the app's appearance is heard at once, with no window open" {
  const application = WebKit.NSApplication.sharedApplication;
  let heard = new Heard({ times: 0 });
  const watch = watchAppearance(move (): void => heard.add());
  const names = Array<WebKit.NSString>(WebKit.NSAppearanceNameDarkAqua, WebKit.NSAppearanceNameAqua, WebKit.NSAppearanceNameDarkAqua);
  for (const name of names) {
    const before = heard.times;
    application.appearance = WebKit.NSAppearance.appearanceNamed(name);
    expect(watch.view.effectiveAppearance.name.isEqualToString(name)).toEqual(true);
    // The first pass also redraws what the tests before this one left.
    let waits = 0;
    while (heard.times == before && waits < 50) {
      WebKit.NSRunLoop.currentRunLoop.runUntilDate(WebKit.NSDate.dateWithTimeIntervalSinceNow(0.1));
      waits = waits + 1;
    }
    expect(heard.times).toEqual(before + 1);
  }
  watch.view.unbind("appearance");
  application.appearance = null;
}

@thread(main)
class Heard {
  times: i32;

  function add(inout this): void {
    this.times = this.times + 1;
  }
}
