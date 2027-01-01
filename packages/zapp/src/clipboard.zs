// The system clipboard: a text, files or an image. Main thread only.

import { Channel } from "std/channel";
import { thread } from "std/thread";
import { answer, answered } from "./dialog.zs";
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

// The files and folders the user copied, as in the Finder or File Explorer, by
// path; empty for none.
@thread(main)
export function readFiles(): Array<String> {
  return platform().readClipboardFiles();
}

// Replaces everything on the clipboard with the files and folders at `paths`,
// which another app then copies from where they are.
@thread(main)
export function writeFiles(in paths: Array<String>): void throws ClipboardError {
  if (paths.length == 0) clear();
  else try platform().writeClipboardFiles(in paths);
}

// The clipboard's image as the bytes of a PNG, whatever kind the other app put
// there, or none when it holds no image.
@thread(main)
export async function readImage(): Option<Array<u8>> {
  const { sender, receiver } = Channel<Option<Array<u8>>>.oneshot();
  platform().readClipboardImage(answer<Array<u8>>(sender));
  return await answered<Array<u8>>(receiver);
}

// Replaces everything on the clipboard with an image, given as the bytes of a
// PNG.
@thread(main)
export function writeImage(in png: Array<u8>): void throws ClipboardError {
  if (!isPNG(in png)) throw ClipboardError({ message: "the image isn't a PNG" });
  try platform().writeClipboardImage(in png);
}

// Whether `bytes` start as each PNG does.
function isPNG(in bytes: Array<u8>): boolean {
  const start = Array<u8>(137, 80, 78, 71, 13, 10, 26, 10);
  if (bytes.length < start.length) return false;
  let index: usize = 0;
  while (index < start.length) {
    if (bytes[index] != start[index]) return false;
    index = index + 1;
  }
  return true;
}

@thread(main)
export function clear(): void {
  platform().clearClipboard();
}
