// What the app was started with in a terminal. macOS opens an app only once,
// but a terminal starts its executable itself: such a copy gives what it has to
// the one that runs, and ends. Two copies of the .app in different folders are
// two apps, so `zapp dev` runs beside an installed one.

import json from "std/json";
import objc from "std/objc";
import process from "std/process";
import { Once, OnceLifetime, OnceState } from "std/sync";
import { thread } from "std/thread";
import AppKit from "AppKit/AppKit.h";
import c from "stdlib.h";
import { schemeOf } from "../navigation.zs";

// What one copy sends another, as JSON.
struct Sent {
  from: i32;   // its process
  folder: String;
  arguments: Array<String>;
}

// The app's arguments, without those AppKit reads itself: -NSSomething and
// -AppleSomething with a value each, as Xcode gives.
internal function ownArguments(): Array<String> {
  let own = Array<String>();
  let skips = false;
  const all = process.args();
  for (const each of all) {
    if (skips) {
      skips = false;
      continue;
    }
    skips = each.startsWith("-NS") || each.startsWith("-Apple");
    if (!skips && !each.startsWith("-psn_")) own.push(copy each);
  }
  return own;
}

@thread(main)
internal function workingFolder(): String {
  return AppKit.NSFileManager.defaultManager.currentDirectoryPath;
}

// Ends this copy when another runs and takes its arguments. Without any it's
// not a terminal's: restart() and an update start a second copy too.
@thread(main)
internal function giveToFirst(): void {
  startInBundle();
  const arguments = ownArguments();
  if (arguments.length == 0) return;
  const first = firstCopy();
  if (first == null) return;
  const own = AppKit.NSProcessInfo.processInfo.processIdentifier;   // NSRunningApplication has -1 until the app is up
  const sent = Sent({ from: own, folder: workingFolder(), arguments: arguments });
  const text: AppKit.NSString = match (attempt json.encode(in sent)) {
    success(made) => copy made;
    failure(error) => "";
  };
  const center = AppKit.NSDistributedNotificationCenter.defaultCenter();
  const answer = new Answer({ came: false });
  const hears = answer;
  const observer = center.addObserverForName(answerName(own), object: null, queue: AppKit.NSOperationQueue.mainQueue, usingBlock: move (note: AppKit.NSNotification): void => hears.comes());
  // That one may still be starting, so ask for 2 seconds. One that hangs or is
  // ending leaves this copy to run.
  let waits = 0;
  while (!answer.came && waits < 100) {
    if (waits % 5 == 0) center.postNotificationName(channel(), object: text, userInfo: null, deliverImmediately: true);
    AppKit.NSRunLoop.currentRunLoop.runUntilDate(AppKit.NSDate.dateWithTimeIntervalSinceNow(0.02));
    waits = waits + 1;
  }
  if (answer.came) {
    // The other can't come in front of the terminal by itself, but this one,
    // which the terminal started, may ask for it.
    const asked = first.activateWithOptions(AppKit.NSApplicationActivateAllWindows);
    c.exit(0);
  }
  center.removeObserver(observer);
}

@thread(main)
class Answer {
  came: boolean;

  function comes(inout this): void {
    this.came = true;
  }
}

// A name on the PATH that links to the executable starts it outside its .app,
// so without the app's id and files: it then starts once more, from where it is.
// Objective-C, as Z has no C array of its arguments.
@thread(main)
@raw(objc)
function startInBundle(): void {
  extern char ***_NSGetArgv(void);
  char real[PATH_MAX];
  if ([NSBundle.mainBundle.bundlePath hasSuffix:@".app"]) return;
  if (realpath(NSBundle.mainBundle.executablePath.fileSystemRepresentation, real) && strstr(real, ".app/Contents/MacOS/")) execv(real, *_NSGetArgv());
}

@thread(main)
function firstCopy(): AppKit.NSRunningApplication | null {
  const id = AppKit.NSBundle.mainBundle.bundleIdentifier;
  if (id == null) return null;
  const here = placeOf(AppKit.NSBundle.mainBundle.bundleURL);
  const own = AppKit.NSProcessInfo.processInfo.processIdentifier;
  const copies = AppKit.NSRunningApplication.runningApplicationsWithBundleIdentifier(id);
  let index: usize = 0;
  while (index < copies.count) {
    const each = copies.objectAtIndex(index);
    if (each instanceof AppKit.NSRunningApplication && each.processIdentifier != own && !each.terminated) {
      const place = each.bundleURL;
      if (place != null && placeOf(place) == here) return each;
    }
    index = index + 1;
  }
  return null;
}

// Where an .app is, the same for each copy whatever links its own path has.
@thread(main)
function placeOf(app: AppKit.NSURL): String {
  const real = app.URLByResolvingSymlinksInPath;
  if (real == null) return "";
  const path = real.path;
  if (path == null) return "";
  return path;
}

@thread(main)
function channel(): String {
  return `zapp started ${placeOf(AppKit.NSBundle.mainBundle.bundleURL)}`;
}

@thread(main)
function answerName(process: i32): String {
  return `${channel()} ${process}`;
}

// The copy that runs, which hears the others.
@thread(main)
class First {
  hears: boolean;
  last: i32;   // the process it last heard, which goes on sending until it has the answer
  observer: objc.Object | null;
  life: Option<OnceLifetime<First>>;

  function takes(inout this, from: i32): boolean {
    if (from == this.last) return false;
    this.last = from;
    return true;
  }
}

const first = Once<First>();

// Calls `started` with each later copy's arguments and its folder.
@thread(main)
internal function listenToCopies(started: @thread(main) (in arguments: Array<String>, in folder: String) => void): void {
  if (first.state() == OnceState.initialized || !AppKit.NSBundle.mainBundle.bundlePath.hasSuffix(".app")) return;
  const made = new First({ hears: true, last: 0, observer: null, life: Option.none });
  let kept = made;
  kept.observer = AppKit.NSDistributedNotificationCenter.defaultCenter().addObserverForName(channel(), object: null, queue: AppKit.NSOperationQueue.mainQueue, usingBlock: move (note: AppKit.NSNotification): void => {
    const text = note.object;
    if (text instanceof AppKit.NSString) heard(text, started);
  });
  kept.life = Option.some(first.initialize(move made));
}

// While the app starts again or updates, a copy with arguments has to run: this
// one is about to end.
@thread(main)
internal function hearCopies(on: boolean): void {
  if (first.state() != OnceState.initialized) return;
  let one = first.get();
  one.hears = on;
}

@thread(main)
function heard(text: String, started: @thread(main) (in arguments: Array<String>, in folder: String) => void): void {
  let one = first.get();
  if (!one.hears) return;
  match (attempt json.decode<Sent>(text)) {
    success(sent) => {
      AppKit.NSDistributedNotificationCenter.defaultCenter().postNotificationName(answerName(sent.from), object: null, userInfo: null, deliverImmediately: true);
      if (one.takes(sent.from)) started(in sent.arguments, in sent.folder);
    }
    failure(error) => {}   // another program's
  }
}

// What one argument opens: a link with one of the app's schemes, or a file,
// which has its full path here. None for anything else.
internal struct Openable {
  text: String;
  file: boolean;
}

@thread(main)
internal function openable(in argument: String, in folder: String): Option<Openable> {
  const scheme = schemeOf(in argument);
  if (scheme != "" && hasScheme(in scheme)) return Option.some(Openable({ text: copy argument, file: false }));
  const path = filePath(copy argument, copy folder);
  if (path == null) return Option.none;
  return Option.some(Openable({ text: path, file: true }));
}

@thread(main)
@raw(objc)
function filePath(argument: AppKit.NSString, folder: AppKit.NSString): AppKit.NSString | null {
  if (!argument.length) return nil;
  NSString *path = [NSURL fileURLWithPath:argument relativeToURL:[NSURL fileURLWithPath:folder isDirectory:YES]].path.stringByStandardizingPath;
  BOOL isFolder = NO;
  return [NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&isFolder] && !isFolder ? path : nil;
}

@thread(main)
function hasScheme(in scheme: String): boolean {
  const kinds = AppKit.NSBundle.mainBundle.objectForInfoDictionaryKey("CFBundleURLTypes");
  if (!(kinds instanceof AppKit.NSArray)) return false;
  const key: AppKit.NSString = "CFBundleURLSchemes";
  const wanted: AppKit.NSString = copy scheme;
  let index: usize = 0;
  while (index < kinds.count) {
    const kind = kinds.objectAtIndex(index);
    if (kind instanceof AppKit.NSDictionary) {
      const schemes = kind.objectForKey(key);
      if (schemes instanceof AppKit.NSArray && schemes.containsObject(wanted)) return true;
    }
    index = index + 1;
  }
  return false;
}
