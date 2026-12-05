// Platform calls a bridge may grant its page. Each function returns one
// command for a bridge's `commands`, named `zapp.<module>.<call>`; the page
// calls it through @zapp/client/clipboard, /shell, /dialog, /window, or /menu.

import AppKit from "AppKit/AppKit.h";
import { thread } from "std/thread";
import { BridgeCommand, Caller, Nothing } from "./bridge.zs";
import { ClipboardError, readText, writeText } from "./clipboard.zs";
import { MessageOptions, OpenDialogOptions, SaveDialogOptions, message, openDirectory, openFile, openFiles, saveFile } from "./dialog.zs";
import { PagePopup, popUpPageMenu } from "./menu.zs";
import { ShellError, openURL } from "./shell.zs";
import { doubleClickTitleBar } from "./zapp.zs";

export function clipboardReadText(): BridgeCommand on thread.main {
  return BridgeCommand.sync<Nothing, Option<String>, ClipboardError>("zapp.clipboard.readText", pageReadText);
}

export function clipboardWriteText(): BridgeCommand on thread.main {
  return BridgeCommand.sync<String, Nothing, ClipboardError>("zapp.clipboard.writeText", pageWriteText);
}

// Web and mail links only. Path actions (open, reveal, trash) have no grant:
// a page could name any file.
export function shellOpenURL(): BridgeCommand on thread.main {
  return BridgeCommand.sync<String, Nothing, ShellError>("zapp.shell.openURL", pageOpenURL);
}

// The user picks every path, so a page learns only what the user chose.
export function dialogOpenFile(): BridgeCommand on thread.main {
  return BridgeCommand.sync<OpenDialogOptions, Option<String>, Nothing>("zapp.dialog.openFile", pageOpenFile);
}

export function dialogOpenFiles(): BridgeCommand on thread.main {
  return BridgeCommand.sync<OpenDialogOptions, Option<Array<String>>, Nothing>("zapp.dialog.openFiles", pageOpenFiles);
}

export function dialogOpenDirectory(): BridgeCommand on thread.main {
  return BridgeCommand.sync<OpenDialogOptions, Option<String>, Nothing>("zapp.dialog.openDirectory", pageOpenDirectory);
}

export function dialogSaveFile(): BridgeCommand on thread.main {
  return BridgeCommand.sync<SaveDialogOptions, Option<String>, Nothing>("zapp.dialog.saveFile", pageSaveFile);
}

export function dialogMessage(): BridgeCommand on thread.main {
  return BridgeCommand.sync<MessageOptions, Option<i32>, Nothing>("zapp.dialog.message", pageMessage);
}

// The calling page's own window, and no other.
export function windowMinimize(): BridgeCommand on thread.main {
  return BridgeCommand.withCaller<Nothing, Nothing, Nothing>("zapp.window.minimize", pageMinimize);
}

export function windowZoom(): BridgeCommand on thread.main {
  return BridgeCommand.withCaller<Nothing, Nothing, Nothing>("zapp.window.zoom", pageZoom);
}

export function windowClose(): BridgeCommand on thread.main {
  return BridgeCommand.withCaller<Nothing, Nothing, Nothing>("zapp.window.close", pageClose);
}

// Moves the window with the mouse, like its title bar. Only while the user
// holds the button: the window server drags from the mouse-down.
export function windowStartDragging(): BridgeCommand on thread.main {
  return BridgeCommand.withCaller<Nothing, Nothing, Nothing>("zapp.window.startDragging", pageStartDragging);
}

// Does what double-clicking the title bar does, as set in System Settings:
// zoom, fill, minimize, or nothing. data-zapp-drag regions call it.
export function windowDoubleClickTitleBar(): BridgeCommand on thread.main {
  return BridgeCommand.withCaller<Nothing, Nothing, Nothing>("zapp.window.doubleClickTitleBar", pageDoubleClickTitleBar);
}

// A native menu the page describes, in the calling page's window, at the
// mouse or at a point in the page. Answers the chosen item's id, if any; the
// page runs that item's callback.
export function menuPopup(): BridgeCommand on thread.main {
  return BridgeCommand.withCaller<PagePopup, Option<i32>, Nothing>("zapp.menu.popup", pagePopup);
}

// Handlers are named and `on thread.main`: Z doesn't yet accept a plain
// function where a main-thread one is expected.
function pageReadText(in input: Nothing): Option<String> throws ClipboardError on thread.main {
  return readText();
}

function pageWriteText(in text: String): Nothing throws ClipboardError on thread.main {
  try writeText(in text);
  return Nothing({});
}

function pageOpenURL(in address: String): Nothing throws ShellError on thread.main {
  const url = AppKit.NSURL.URLWithString(copy address);
  if (url == null) throw ShellError({ message: `not a URL: ${address}` });
  const scheme = url.scheme;
  if (scheme == null) throw ShellError({ message: `not a URL: ${address}` });
  const lower = scheme.lowercaseString;
  if (!lower.isEqualToString("https") && !lower.isEqualToString("http") && !lower.isEqualToString("mailto")) {
    throw ShellError({ message: `pages may open only http, https, and mailto links, not ${address}` });
  }
  try openURL(in address);
  return Nothing({});
}

function pageOpenFile(in options: OpenDialogOptions): Option<String> throws Nothing on thread.main {
  return openFile(in options);
}

function pageOpenFiles(in options: OpenDialogOptions): Option<Array<String>> throws Nothing on thread.main {
  return openFiles(in options);
}

function pageOpenDirectory(in options: OpenDialogOptions): Option<String> throws Nothing on thread.main {
  return openDirectory(in options);
}

function pageSaveFile(in options: SaveDialogOptions): Option<String> throws Nothing on thread.main {
  return saveFile(in options);
}

// The index as i32: bridged types carry no 64-bit integers.
function pageMessage(in options: MessageOptions): Option<i32> throws Nothing on thread.main {
  const pressed = message(in options);
  return match (pressed) {
    some(index) => Option.some(i32(index));
    none => Option<i32>.none;
  };
}

// A window that's gone is left alone.
function pageMinimize(in caller: Caller, in input: Nothing): Nothing throws Nothing on thread.main {
  const window = AppKit.NSApplication.sharedApplication.windowWithWindowNumber(caller.window);
  if (window != null) window.miniaturize(null);
  return Nothing({});
}

function pageZoom(in caller: Caller, in input: Nothing): Nothing throws Nothing on thread.main {
  const window = AppKit.NSApplication.sharedApplication.windowWithWindowNumber(caller.window);
  if (window != null) window.zoom(null);
  return Nothing({});
}

// Like the close button. After this message: closing tears down the page's
// WebView, which is still delivering it.
function pageClose(in caller: Caller, in input: Nothing): Nothing throws Nothing on thread.main {
  const window = AppKit.NSApplication.sharedApplication.windowWithWindowNumber(caller.window);
  if (window != null) {
    AppKit.NSOperationQueue.mainQueue.addOperationWithBlock(move () => window.performClose(null));
  }
  return Nothing({});
}

// The page asks on mouse-down. By the time its message arrives, the app's
// current event is usually the press or a drag, but it can be another event
// while the button is still down. Then the drag starts from a press made at
// the mouse, as tao does. Once the button is up there's nothing to drag.
function pageStartDragging(in caller: Caller, in input: Nothing): Nothing throws Nothing on thread.main {
  const application = AppKit.NSApplication.sharedApplication;
  const window = application.windowWithWindowNumber(caller.window);
  if (window == null || (AppKit.NSEvent.pressedMouseButtons & 1) == 0) return Nothing({});
  const event = application.currentEvent;
  if (event != null && (event.type == AppKit.NSEventTypeLeftMouseDown || event.type == AppKit.NSEventTypeLeftMouseDragged)) {
    window.performWindowDragWithEvent(event);
    return Nothing({});
  }
  const press = AppKit.NSEvent.mouseEventWithType(
    AppKit.NSEventTypeLeftMouseDown,
    location: window.mouseLocationOutsideOfEventStream,
    modifierFlags: AppKit.NSEvent.modifierFlags,
    timestamp: AppKit.NSProcessInfo.processInfo.systemUptime,
    windowNumber: window.windowNumber,
    context: null,
    eventNumber: 0,
    clickCount: 1,
    pressure: 1
  );
  if (press != null) window.performWindowDragWithEvent(press);
  return Nothing({});
}

function pageDoubleClickTitleBar(in caller: Caller, in input: Nothing): Nothing throws Nothing on thread.main {
  doubleClickTitleBar(caller.window);
  return Nothing({});
}

function pagePopup(in caller: Caller, in popup: PagePopup): Option<i32> throws Nothing on thread.main {
  return popUpPageMenu(caller.window, in popup);
}
