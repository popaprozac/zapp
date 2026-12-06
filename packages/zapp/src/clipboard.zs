// The system clipboard's text. Main thread only.

import { thread } from "std/thread";
import { ClipboardError as PlatformClipboardError } from "./platform.zs";
import { platform } from "./target.zs";

export type ClipboardError = PlatformClipboardError;

// The clipboard's text, or none when it holds no text.
export function readText(): Option<String> on thread.main {
  return platform().readClipboardText();
}

// Replaces everything on the clipboard with `text`.
export function writeText(in text: String): void throws ClipboardError on thread.main {
  try platform().writeClipboardText(in text);
}

export function clear(): void on thread.main {
  platform().clearClipboard();
}
