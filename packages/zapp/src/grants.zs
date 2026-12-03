// Platform calls a bridge may grant its page. Each function returns one
// command for a bridge's `commands`, named `zapp.<module>.<call>`; the page
// calls it through @zapp/client/clipboard, /shell, or /dialog.

import AppKit from "AppKit/AppKit.h";
import { thread } from "std/thread";
import { BridgeCommand, Nothing } from "./bridge.zs";
import { ClipboardError, readText, writeText } from "./clipboard.zs";
import { MessageOptions, OpenDialogOptions, SaveDialogOptions, message, openDirectory, openFile, openFiles, saveFile } from "./dialog.zs";
import { ShellError, openURL } from "./shell.zs";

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
