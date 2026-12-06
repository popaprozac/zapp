// Platform calls a bridge may grant its page. Each function returns one
// command for a bridge's `commands`, named `zapp.<module>.<call>`; the page
// calls it through @zapp/client/clipboard, /shell, /dialog, /window, or /menu.

import { thread } from "std/thread";
import { BridgeCommand, Caller, Nothing } from "./bridge.zs";
import { ClipboardError, readText, writeText } from "./clipboard.zs";
import { MessageOptions, OpenDialogOptions, SaveDialogOptions, message, openDirectory, openFile, openFiles, saveFile } from "./dialog.zs";
import { PagePopup } from "./platform.zs";
import { ShellError, openURL } from "./shell.zs";
import { platform } from "./target.zs";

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
  const scheme = platform().urlScheme(in address);
  match (scheme) {
    some(name) => {
      if (name != "https" && name != "http" && name != "mailto") {
        throw ShellError({ message: `pages may open only http, https, and mailto links, not ${address}` });
      }
    }
    none => throw ShellError({ message: `not a URL: ${address}` });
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

// The calling page's own window; one that's gone is left alone.
function pageMinimize(in caller: Caller, in input: Nothing): Nothing throws Nothing on thread.main {
  platform().minimizeWindow(caller.window);
  return Nothing({});
}

function pageZoom(in caller: Caller, in input: Nothing): Nothing throws Nothing on thread.main {
  platform().zoomWindow(caller.window);
  return Nothing({});
}

// After this message: closing tears down the page's WebView, which is still
// delivering it.
function pageClose(in caller: Caller, in input: Nothing): Nothing throws Nothing on thread.main {
  platform().closeWindow(caller.window);
  return Nothing({});
}

function pageStartDragging(in caller: Caller, in input: Nothing): Nothing throws Nothing on thread.main {
  platform().startDraggingWindow(caller.window);
  return Nothing({});
}

function pageDoubleClickTitleBar(in caller: Caller, in input: Nothing): Nothing throws Nothing on thread.main {
  platform().doubleClickTitleBar(caller.window);
  return Nothing({});
}

function pagePopup(in caller: Caller, in popup: PagePopup): Option<i32> throws Nothing on thread.main {
  return platform().popUpMenu(caller.window, in popup);
}
