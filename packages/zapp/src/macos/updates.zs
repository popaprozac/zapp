// Downloads, checks and installs an update with what macOS has: NSURLSession,
// its Brotli decoder, its code signature check, and a rename that swaps two
// app bundles in one step.

import { TaskScope } from "std/async";
import { Channel } from "std/channel";
import fs from "std/fs";
import { thread } from "std/thread";
import { delay } from "std/time";
import AppKit from "AppKit/AppKit.h";
import Security from "Security/Security.h";
import compression from "compression.h";
import stat from "sys/stat.h";
import stdio from "sys/stdio.h";
import xattr from "sys/xattr.h";
import console from "../console.zs";
import { applyPatch } from "../patch.zs";
import { UpdateError, UpdateFile, UpdateSource } from "../platform.zs";
import { hearCopies } from "./given.zs";

// The user default that holds the version that didn't start, so it isn't
// offered again.
const failedKey = "ZappFailedUpdate";

@thread(main)
export function source(): Option<UpdateSource> {
  const address = info("ZappUpdates");
  if (address == "") return Option.none;
  const system: String = systemVersion();
  let failed = "";
  const kept = AppKit.NSUserDefaults.standardUserDefaults.stringForKey(copy failedKey);
  if (kept != null) {
    const text: String = kept;
    failed = text;
  }
  return Option.some(UpdateSource({
    address: address,
    listing: "update-macos.json",
    version: appVersion(),
    system: system,
    failed: failed,
  }));
}

// Z doesn't import NSProcessInfo's operatingSystemVersion, a struct.
@thread(main)
@raw(objc)
function systemVersion(): AppKit.NSString {
  NSOperatingSystemVersion version = NSProcessInfo.processInfo.operatingSystemVersion;
  return [NSString stringWithFormat:@"%ld.%ld.%ld", (long)version.majorVersion, (long)version.minorVersion, (long)version.patchVersion];
}

@thread(main)
export function appVersion(): String {
  return info("CFBundleShortVersionString");
}

@thread(main)
internal function info(in key: String): String {
  const value = AppKit.NSBundle.mainBundle.objectForInfoDictionaryKey(copy key);
  if (value instanceof AppKit.NSString) {
    const text: String = value;
    return text;
  }
  return "";
}

@thread(main)
export function workFolder(): String throws UpdateError {
  const here = AppKit.NSBundle.mainBundle.bundlePath;
  const files = AppKit.NSFileManager.defaultManager;
  const parent: String = here.stringByDeletingLastPathComponent;
  // Swapping writes to both: a folder that moves is written to as well.
  if (!files.isWritableFileAtPath(here) || !files.isWritableFileAtPath(copy parent)) {
    throw UpdateError({ message: `the app can't replace itself in ${parent}` });
  }
  const folder = replacementFolder();
  if (folder == null) throw UpdateError({ message: `macOS has no temporary folder on ${parent}'s disk` });
  const path: String = folder;
  return path;
}

// NSError** methods aren't imported, so this one call is Objective-C.
@thread(main)
@raw(objc)
function replacementFolder(): AppKit.NSString | null {
  return [NSFileManager.defaultManager URLForDirectory:NSItemReplacementDirectory inDomain:NSUserDomainMask appropriateForURL:NSBundle.mainBundle.bundleURL create:YES error:nil].path;
}

// Not fs.deleteTree: macOS lets nothing but NSFileManager take a folder out of
// the one that holds these.
@thread(main)
export function deleteFolder(in path: String): void {
  const folder: AppKit.NSString = copy path;
  removeItem(in folder);
}

@thread(main)
@raw(objc)
function removeItem(in path: AppKit.NSString): void {
  [NSFileManager.defaultManager removeItemAtPath:path error:nil];
}

// Lets the timer below reach the download: a closure for another task can't
// take an Objective-C object by itself.
@thread(main)
class Download {
  job: AppKit.NSURLSessionDataTask;
}

@thread(main)
export async function download(address: String, path: String, progress: @thread(main) (got: u64) => void): void throws UpdateError {
  const url = AppKit.NSURL.URLWithString(copy address);
  if (url == null) throw UpdateError({ message: `not a URL: ${address}` });
  const { sender, receiver } = Channel<String>.oneshot();
  const target = copy path;
  // Ephemeral: an update must not come from a cache.
  const session = AppKit.NSURLSession.sessionWithConfiguration(AppKit.NSURLSessionConfiguration.ephemeralSessionConfiguration);
  const job = session.dataTaskWithURL(url, completionHandler: move (data: AppKit.NSData | null, response: AppKit.NSURLResponse | null, error: AppKit.NSError | null): void => {
    const sent = attempt sender.send(saved(data, response, error, in target));
  });
  job.resume();
  session.finishTasksAndInvalidate();
  const runs = new Download({ job: job });
  const timer = new TaskScope();
  timer.schedule(thread.main, async move (): void => {
    while (true) {
      await delay(100);
      const got = runs.job.countOfBytesReceived;
      if (got > 0) progress(u64(got));
    }
  });
  const problem = (await receiver.receive()) ?? "the download was dropped";
  await timer.cancel();
  if (problem != "") throw UpdateError({ message: `couldn't download ${address}: ${problem}` });
}

// Writes the answer to `path`: "", or what's wrong.
@thread(any)
function saved(data: AppKit.NSData | null, response: AppKit.NSURLResponse | null, error: AppKit.NSError | null, in path: String): String {
  if (error != null) {
    const text: String = error.localizedDescription;
    return text;
  }
  if (response instanceof AppKit.NSHTTPURLResponse && response.statusCode != 200) return `the server answered ${response.statusCode}`;
  if (data == null || !data.writeToFile(copy path, atomically: true)) return `couldn't write ${path}`;
  return "";
}

@thread(main)
export async function prepare(update: UpdateFile): void throws UpdateError {
  const here: String = AppKit.NSBundle.mainBundle.bundlePath;
  const worker = thread.spawn(move (): void throws String => {
    try make(in update, in here);
  });
  match (attempt await worker) {
    success => {}
    failure(problem) => throw UpdateError({ message: problem });
  }
}

@thread(any)
function make(in update: UpdateFile, in here: String): void throws String {
  try unpack(in update, in here);
  const app: AppKit.NSString = copy update.app;
  const status = signedAsThisApp(in app);
  if (status != 0) throw `the new version isn't whole, or isn't signed as this app is (${status})`;
  const version: AppKit.NSString = copy update.version;
  if (!isVersion(in app, in version)) throw `the new version doesn't say it's ${update.version}`;
  clearQuarantine(in app);
}

// Makes update.app from the update file and, for a patch, the app at `here`.
@thread(any)
internal function unpack(in update: UpdateFile, in here: String): void throws String {
  const cleared = try fs.deleteTree(update.app);
  if (update.patch) {
    const now: AppKit.NSString = copy here;
    const next: AppKit.NSString = copy update.app;
    if (!copyApp(in now, in next)) throw "couldn't copy the app";
  } else {
    try fs.createDirectories(update.app);
  }
  const plain = `${update.file}.plain`;
  const packed: AppKit.NSString = copy update.file;
  const unpacked: AppKit.NSString = copy plain;
  if (!decompress(in packed, in unpacked)) throw "the update can't be decompressed";
  const bytes = try fs.readBytes(plain);
  const files = try applyPatch(in bytes, in update.app);
  for (const file of files) {
    if (stat.chmod(`${update.app}/${file.path}`, u16(file.mode & 511)) != 0) throw `couldn't set the mode of ${file.path}`;
  }
}

// APFS clones the files, so the copy takes no time or space.
@thread(any)
@raw(objc)
function copyApp(in app: AppKit.NSString, in to: AppKit.NSString): boolean {
  return [NSFileManager.defaultManager copyItemAtPath:app toPath:to error:nil];
}

// Brotli, after the length it decompresses to: update.ts in packages/js/cli.
@thread(any)
@raw(objc)
function decompress(in packed: AppKit.NSString, in plain: AppKit.NSString): boolean {
  NSData *data = [NSData dataWithContentsOfFile:packed];
  if (data.length < 4) return false;
  const uint8_t *bytes = data.bytes;
  size_t size = bytes[0] | (size_t)bytes[1] << 8 | (size_t)bytes[2] << 16 | (size_t)bytes[3] << 24;
  NSMutableData *made = [NSMutableData dataWithLength:size];
  if (!made) return false;
  return compression_decode_buffer(made.mutableBytes, size, bytes + 4, data.length - 4, NULL, COMPRESSION_BROTLI) == size && [made writeToFile:plain atomically:NO];
}

// 0 when the app at `path` is whole and meets the requirement macOS holds this
// app to: for a Developer ID app, its id and its developer's team. Security
// hands its objects back through pointers, which Z can't import yet.
@thread(any)
@raw(objc)
function signedAsThisApp(in path: AppKit.NSString): i32 {
  SecCodeRef running = NULL;
  SecRequirementRef rule = NULL;
  SecStaticCodeRef app = NULL;
  OSStatus status = SecCodeCopySelf(kSecCSDefaultFlags, &running);
  if (status == 0) status = SecCodeCopyDesignatedRequirement((SecStaticCodeRef)running, kSecCSDefaultFlags, &rule);
  if (status == 0) status = SecStaticCodeCreateWithPath((__bridge CFURLRef)[NSURL fileURLWithPath:path], kSecCSDefaultFlags, &app);
  if (status == 0) status = SecStaticCodeCheckValidity(app, kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode, rule);
  if (app) CFRelease(app);
  if (rule) CFRelease(rule);
  if (running) CFRelease(running);
  return status;
}

// Read from the signed app: update-macos.json isn't signed, and could name an
// old version as a new one.
@thread(any)
@raw(objc)
function isVersion(in app: AppKit.NSString, in version: AppKit.NSString): boolean {
  NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[app stringByAppendingPathComponent:@"Contents/Info.plist"]];
  return [info[@"CFBundleShortVersionString"] isEqual:version];
}

// A patched copy keeps the mark macOS puts on a downloaded app, which would
// have it ask the user, or Apple, about the new version before it starts. The
// signature has said it comes from the developer this app was opened from.
@thread(any)
@raw(objc)
internal function clearQuarantine(in app: AppKit.NSString): void {
  removexattr(app.fileSystemRepresentation, "com.apple.quarantine", XATTR_NOFOLLOW);
  for (NSString *path in [NSFileManager.defaultManager enumeratorAtPath:app]) {
    removexattr([app stringByAppendingPathComponent:path].fileSystemRepresentation, "com.apple.quarantine", XATTR_NOFOLLOW);
  }
}

@thread(main)
export async function replace(app: String, version: String): void throws UpdateError {
  const here: String = AppKit.NSBundle.mainBundle.bundlePath;
  if (!swap(in app, in here)) throw UpdateError({ message: `macOS wouldn't replace ${here}` });
  hearCopies(false);
  const inDock = hideApp();
  const pid = await start(copy here);
  if (pid > 0) await delay(1500);   // a crash right after the start counts too
  if (pid > 0 && !ended(pid)) return;

  stopHung();
  const back = swap(in app, in here);
  const failed: AppKit.NSString = copy version;
  AppKit.NSUserDefaults.standardUserDefaults.setObject(failed, forKey: copy failedKey);
  showApp(inDock);
  hearCopies(true);
  throw UpdateError({ message: back ? `version ${version} didn't start, so this one is back` : `version ${version} didn't start, and macOS wouldn't put this one back` });
}

// Hides the windows and the Dock icon, for the new copy's; whether there was
// an icon.
@thread(main)
function hideApp(): boolean {
  const application = AppKit.NSApplication.sharedApplication;
  const inDock = application.activationPolicy() == AppKit.NSApplicationActivationPolicyRegular;
  application.hide(null);
  application.setActivationPolicy(AppKit.NSApplicationActivationPolicyAccessory);
  return inDock;
}

@thread(main)
function showApp(inDock: boolean): void {
  const application = AppKit.NSApplication.sharedApplication;
  if (inDock) application.setActivationPolicy(AppKit.NSApplicationActivationPolicyRegular);
  application.unhide(null);
}

// Each app takes the other's place, in one step.
@thread(main)
function swap(in a: String, in b: String): boolean {
  return stdio.renamex_np(a, b, u32(stdio.RENAME_SWAP)) == 0;
}

// Opens a second copy of this app, for a restart. False when macOS doesn't.
@thread(main)
internal async function startAnother(): boolean {
  const here: String = AppKit.NSBundle.mainBundle.bundlePath;
  if (!here.endsWith(".app")) {
    console.log("macOS opens only an .app again, as zapp makes, so this program goes on");
    return false;
  }
  const pid = await start(copy here);
  if (pid <= 0) console.log(`macOS didn't open ${here} again, so this copy goes on`);
  return pid > 0;
}

// Starts the app at `path` as a new copy: its process id once macOS says it
// has started, or 0 or less when it ends or hangs before that.
@thread(main)
async function start(path: String): i32 {
  const { sender, receiver } = Channel<i32>.oneshot();
  const setup = AppKit.NSWorkspaceOpenConfiguration.configuration();
  setup.createsNewApplicationInstance = true;
  const late = sender;
  AppKit.NSWorkspace.sharedWorkspace.openApplicationAtURL(AppKit.NSURL.fileURLWithPath(path), configuration: setup, completionHandler: move (app: AppKit.NSRunningApplication | null, error: AppKit.NSError | null): void => {
    const sent = attempt sender.send(app == null ? 0 : app.processIdentifier);
  });
  const timer = new TaskScope();
  timer.schedule(thread.main, async move (): void => {
    await delay(10000);
    const sent = attempt late.send(0);
  });
  const pid = await receiver.receive();
  await timer.cancel();
  return pid ?? 0;
}

@thread(main)
function ended(pid: i32): boolean {
  const app = AppKit.NSRunningApplication.runningApplicationWithProcessIdentifier(pid);
  return app == null || app.terminated;
}

// Stops the copy of this app that hangs before it has started.
@thread(main)
function stopHung(): void {
  const copies = AppKit.NSRunningApplication.runningApplicationsWithBundleIdentifier(info("CFBundleIdentifier"));
  let index: usize = 0;
  while (index < copies.count) {
    const app = copies.objectAtIndex(index);
    if (app instanceof AppKit.NSRunningApplication && !app.finishedLaunching) app.forceTerminate();
    index = index + 1;
  }
}
