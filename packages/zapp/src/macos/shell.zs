// Hands URLs and files to macOS: the default browser or app, Finder, the
// Trash. Main thread only, like all AppKit.

import AppKit from "AppKit/AppKit.h";
import { thread } from "std/thread";
import { ShellError } from "../platform.zs";

// Opens `address` in its default app: web URLs in the browser, mailto in Mail.
export function openURL(in address: String): void throws ShellError on thread.main {
  const url = AppKit.NSURL.URLWithString(copy address);
  if (url == null) throw ShellError({ message: `not a URL: ${address}` });
  // macOS 14 percent-encodes text it can't parse instead of refusing it.
  if (url.scheme == null) throw ShellError({ message: `not a URL: ${address}` });
  if (!AppKit.NSWorkspace.sharedWorkspace.openURL(url)) throw ShellError({ message: `nothing opened ${address}` });
}

// Opens a file or folder in its default app.
export function openPath(in path: String): void throws ShellError on thread.main {
  const url = try existing(in path);
  if (!AppKit.NSWorkspace.sharedWorkspace.openURL(url)) throw ShellError({ message: `nothing opened ${path}` });
}

// Shows the file or folder selected in a Finder window.
export function reveal(in path: String): void throws ShellError on thread.main {
  const url = try existing(in path);
  AppKit.NSWorkspace.sharedWorkspace.activateFileViewerSelectingURLs(AppKit.NSArray.arrayWithObject(url));
}

// Moves the file or folder to the Trash.
export function trash(in path: String): void throws ShellError on thread.main {
  const url = try existing(in path);
  const problem = trashItem(url);
  if (problem != null) {
    const reason: String = problem;
    throw ShellError({ message: `could not move ${path} to the Trash: ${reason}` });
  }
}

internal function existing(in path: String): AppKit.NSURL throws ShellError on thread.main {
  if (!AppKit.NSFileManager.defaultManager.fileExistsAtPath(copy path)) throw ShellError({ message: `no file at ${path}` });
  return AppKit.NSURL.fileURLWithPath(copy path);
}

// NSError** methods aren't imported, so this one call is Objective-C.
function trashItem(in url: AppKit.NSURL): AppKit.NSString | null on thread.main = raw objc {
  NSError *error = nil;
  if ([[NSFileManager defaultManager] trashItemAtURL:url resultingItemURL:nil error:&error]) return nil;
  return error.localizedDescription;
}

// `address`'s scheme in lowercase, or none when it isn't a URL.
export function urlScheme(in address: String): Option<String> on thread.main {
  const url = AppKit.NSURL.URLWithString(copy address);
  if (url == null) return Option.none;
  const scheme = url.scheme;
  if (scheme == null) return Option.none;
  const lower: String = scheme.lowercaseString;
  return Option.some(move lower);
}
