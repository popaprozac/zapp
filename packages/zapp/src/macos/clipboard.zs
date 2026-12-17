// The system clipboard's text on macOS. Main thread only, like all AppKit.

import AppKit from "AppKit/AppKit.h";
import { thread } from "std/thread";
import { ClipboardError } from "../platform.zs";

// The clipboard's text, or none when it holds no text.
@thread(main)
export function readText(): Option<String> {
  return textOf(AppKit.NSPasteboard.generalPasteboard);
}

// Replaces everything on the clipboard with `text`.
@thread(main)
export function writeText(in text: String): void throws ClipboardError {
  try putText(AppKit.NSPasteboard.generalPasteboard, in text);
}

@thread(main)
export function clear(): void {
  AppKit.NSPasteboard.generalPasteboard.clearContents();
}

// Tests pass a private pasteboard so they never touch the user's clipboard.
@thread(main)
internal function textOf(in board: AppKit.NSPasteboard): Option<String> {
  const value = board.stringForType(AppKit.NSPasteboardTypeString);
  if (value == null) return Option.none;
  const text: String = value;
  return Option.some(move text);
}

@thread(main)
internal function putText(in board: AppKit.NSPasteboard, in text: String): void throws ClipboardError {
  board.clearContents();
  if (!board.setString(copy text, forType: AppKit.NSPasteboardTypeString)) {
    throw ClipboardError({ message: "the clipboard refused the text" });
  }
}
