// The system clipboard's text. Main thread only.

import { thread } from "std/thread";
import { ClipboardError } from "./platform.zs";
import { platform } from "./target.zs";

export { ClipboardError } from "./platform.zs";

// The clipboard's text, or none when it holds no text.
@thread(main)
export function readText(): Option<String> {
  return platform().readClipboardText();
}

// Replaces everything on the clipboard with `text`.
@thread(main)
export function writeText(in text: String): void throws ClipboardError {
  try platform().writeClipboardText(in text);
}

@thread(main)
export function clear(): void {
  platform().clearClipboard();
}
