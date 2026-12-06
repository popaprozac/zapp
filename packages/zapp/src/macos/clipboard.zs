// The system clipboard's text on macOS. Main thread only, like all AppKit.

import AppKit from "AppKit/AppKit.h";
import { thread } from "std/thread";
import { ClipboardError } from "../platform.zs";

// The clipboard's text, or none when it holds no text.
export function readText(): Option<String> on thread.main {
  return textOf(AppKit.NSPasteboard.generalPasteboard);
}

// Replaces everything on the clipboard with `text`.
export function writeText(in text: String): void throws ClipboardError on thread.main {
  try putText(AppKit.NSPasteboard.generalPasteboard, in text);
}

export function clear(): void on thread.main {
  AppKit.NSPasteboard.generalPasteboard.clearContents();
}

// Tests pass a private pasteboard so they never touch the user's clipboard.
internal function textOf(in board: AppKit.NSPasteboard): Option<String> on thread.main {
  const value = board.stringForType(AppKit.NSPasteboardTypeString);
  if (value == null) return Option.none;
  const text: String = value;
  return Option.some(move text);
}

internal function putText(in board: AppKit.NSPasteboard, in text: String): void throws ClipboardError on thread.main {
  board.clearContents();
  if (!board.setString(copy text, forType: AppKit.NSPasteboardTypeString)) {
    throw ClipboardError({ message: "the clipboard refused the text" });
  }
}
