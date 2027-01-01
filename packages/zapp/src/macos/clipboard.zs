// The system clipboard on macOS. Main thread only, like all AppKit.

import AppKit from "AppKit/AppKit.h";
import { thread } from "std/thread";
import { ClipboardError } from "../platform.zs";
import { bytesOf } from "./bytes.zs";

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
export function readFiles(): Array<String> {
  return filesOf(AppKit.NSPasteboard.generalPasteboard);
}

@thread(main)
export function writeFiles(in paths: Array<String>): void throws ClipboardError {
  try putFiles(AppKit.NSPasteboard.generalPasteboard, in paths);
}

@thread(main)
export function readImage(): Option<Array<u8>> {
  return imageOf(AppKit.NSPasteboard.generalPasteboard);
}

@thread(main)
export function writeImage(in png: Array<u8>): void throws ClipboardError {
  try putImage(AppKit.NSPasteboard.generalPasteboard, in png);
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

@thread(main)
internal function filesOf(in board: AppKit.NSPasteboard): Array<String> {
  let paths = Array<String>();
  const items = board.pasteboardItems;
  if (items == null) return paths;
  let index: usize = 0;
  while (index < items.count) {
    const item = items.objectAtIndex(index);
    index = index + 1;
    if (!(item instanceof AppKit.NSPasteboardItem)) continue;
    const text = item.stringForType(AppKit.NSPasteboardTypeFileURL);
    if (text == null) continue;
    const url = AppKit.NSURL.URLWithString(text);
    if (url == null) continue;
    const place = url.path;   // the Finder's URLs name a file by number, which this looks up
    if (place == null) continue;
    const path: String = place;
    paths.push(move path);
  }
  return paths;
}

@thread(main)
internal function putFiles(in board: AppKit.NSPasteboard, in paths: Array<String>): void throws ClipboardError {
  const urls = AppKit.NSMutableArray.array();
  for (const path of paths) {
    urls.addObject(AppKit.NSURL.fileURLWithPath(copy path));
  }
  board.clearContents();
  if (!write(board, urls)) throw ClipboardError({ message: "the clipboard refused the files" });
}

// Z isn't offered this method: no Cocoa type says which objects it takes.
@raw(objc)
@thread(main)
function write(board: AppKit.NSPasteboard, items: AppKit.NSMutableArray): boolean {
  return [board writeObjects:items];
}

// macOS gives any kind of image as TIFF too, but makes no PNG of one.
// shortcut: on the main thread, a moment for a picture of the whole screen; make the PNG on another if that's felt.
@thread(main)
internal function imageOf(in board: AppKit.NSPasteboard): Option<Array<u8>> {
  const png = board.dataForType(AppKit.NSPasteboardTypePNG);
  if (png != null) return Option.some(bytesOf(png));
  const tiff = board.dataForType(AppKit.NSPasteboardTypeTIFF);
  if (tiff == null) return Option.none;
  const image = AppKit.NSBitmapImageRep.imageRepWithData(tiff);
  if (image == null) return Option.none;
  const made = image.representationUsingType(AppKit.NSBitmapImageFileTypePNG, properties: AppKit.NSDictionary.dictionary());
  if (made == null) return Option.none;
  return Option.some(bytesOf(made));
}

@thread(main)
internal function putImage(in board: AppKit.NSPasteboard, in png: Array<u8>): void throws ClipboardError {
  board.clearContents();
  if (!board.setData(AppKit.NSData.copy(png), forType: AppKit.NSPasteboardTypePNG)) {
    throw ClipboardError({ message: "the clipboard refused the image" });
  }
}
