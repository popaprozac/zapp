// The patch format, its reading on macOS, and version numbers. update/ holds
// two small apps and the updates packages/js/cli made from them, whose own
// tests (update.test.ts) check that it still makes the same ones.
import embed from "std/embed";
import fs from "std/fs";
import { expect } from "std/test";
import { thread } from "std/thread";
import AppKit from "AppKit/AppKit.h";
import xattr from "sys/xattr.h";
import { clearQuarantine, unpack } from "../src/macos/updates.zs";
import { applyPatch, checkPath } from "../src/patch.zs";
import { UpdateFile } from "../src/platform.zs";
import { newer } from "../src/updates.zs";

const oldProgram: embed.StaticBytes = embed.bytes("./update/1.app/Contents/MacOS/notes");
const newProgram: embed.StaticBytes = embed.bytes("./update/2.app/Contents/MacOS/notes");
const patchUpdate: embed.StaticBytes = embed.bytes("./update/patch.update");
const wholeUpdate: embed.StaticBytes = embed.bytes("./update/whole.update");

@thread(main)
function scratchFolder(): String {
  const base: String = AppKit.NSTemporaryDirectory();
  const id: String = AppKit.NSUUID.UUID().UUIDString;
  const folder = `${base}zapp-updates-${id}`;
  const made = attempt fs.createDirectories(folder);
  return folder;
}

function writeEmbedded(in path: String, content: embed.StaticBytes): void throws String {
  let bytes = Array<u8>.withCapacity(content.length);
  bytes.append(content);
  try fs.writeBytes(path, bytes);
}

function writeApp(in app: String): void throws String {
  try fs.createDirectories(`${app}/Contents/MacOS`);
  try fs.createDirectories(`${app}/Contents/Resources`);
  try writeEmbedded(`${app}/Contents/MacOS/notes`, oldProgram);
  try fs.writeText(`${app}/Contents/Info.plist`, "version 1\n");
  try fs.writeText(`${app}/Contents/Resources/same.txt`, "same\n");
  try fs.writeText(`${app}/Contents/Resources/gone.txt`, "gone\n");
}

// "" when `app` is update/2.app to the byte, or what differs.
function difference(in app: String): String throws String {
  const program = try fs.readBytes(`${app}/Contents/MacOS/notes`);
  if (program.length != newProgram.length) return "the program's length";
  let index: usize = 0;
  while (index < program.length) {
    if (program[index] != newProgram[index]) return `byte ${index} of the program`;
    index = index + 1;
  }
  const list = try fs.readText(`${app}/Contents/Info.plist`);
  if (list != "version 2\n") return `Info.plist: ${list}`;
  const same = try fs.readText(`${app}/Contents/Resources/same.txt`);
  if (same != "same\n") return `same.txt: ${same}`;
  const page = try fs.readText(`${app}/Contents/Resources/web/page 1.html`);
  if (page != "new\n") return `the page: ${page}`;
  if (fs.exists(`${app}/Contents/Resources/gone.txt`)) return "gone.txt is still there";
  return "";
}

@thread(main)
function updated(patch: boolean): String throws String {
  const folder = scratchFolder();
  const here = `${folder}/1.app`;
  try writeApp(in here);
  const file = `${folder}/update`;
  if (patch) {
    try writeEmbedded(in file, patchUpdate);
  } else {
    try writeEmbedded(in file, wholeUpdate);
  }
  const app = `${folder}/2.app`;
  const update = UpdateFile({ file: copy file, app: copy app, patch: patch, version: "2", hash: "", appHash: "" });
  try unpack(in update, in here);
  const differs = try difference(in app);
  const runs = AppKit.NSFileManager.defaultManager.isExecutableFileAtPath(`${app}/Contents/MacOS/notes`);
  const kept = try fs.readText(`${here}/Contents/Info.plist`);
  try fs.deleteTree(folder);
  return `${differs}${runs ? "" : "can't run "}${kept == "version 1\n" ? "" : "the old app changed"}`;
}

function why(in result: Result<String, String>): String {
  return match (in result) {
    success(text) => copy text;
    failure(problem) => `failed: ${problem}`;
  };
}

@thread(main)
test "a patch and a whole update both make the new app, and leave the old one alone" {
  const patched = attempt updated(true);
  expect(why(patched)).toEqual("");
  const whole = attempt updated(false);
  expect(why(whole)).toEqual("");
}

@raw(objc)
function markDownloaded(in path: AppKit.NSString): void {
  setxattr(path.fileSystemRepresentation, "com.apple.quarantine", "0081;0;Zapp;", 12, 0, 0);
}

@raw(objc)
function downloaded(in path: AppKit.NSString): boolean {
  return getxattr(path.fileSystemRepresentation, "com.apple.quarantine", NULL, 0, 0, 0) >= 0;
}

@thread(main)
test "an app that's ready has no mark of a downloaded one" {
  const folder = scratchFolder();
  const wrote = attempt writeApp(in folder);
  const app: AppKit.NSString = copy folder;
  const program: AppKit.NSString = `${folder}/Contents/MacOS/notes`;
  markDownloaded(in app);
  markDownloaded(in program);
  expect(downloaded(in app) && downloaded(in program)).toEqual(true);
  clearQuarantine(in app);
  expect(downloaded(in app) || downloaded(in program)).toEqual(false);
  const gone = attempt fs.deleteTree(folder);
}

// An update with this header and body, before compression.
function plain(in header: String, in body: Array<u8>): Array<u8> {
  let bytes = Array<u8>(u8(header.byteLength), 0, 0, 0);
  let index: usize = 0;
  while (index < header.byteLength) {
    bytes.push(header.byteAt(index));
    index = index + 1;
  }
  bytes.append(body);
  return bytes;
}

@thread(main)
function applied(in header: String, in body: Array<u8>): String {
  const folder = scratchFolder();
  const app = `${folder}/1.app`;
  const wrote = attempt writeApp(in app);
  const update = plain(in header, in body);
  const result = attempt applyPatch(in update, in app);
  const gone = attempt fs.deleteTree(folder);
  return match (result) {
    success(files) => `${files.length} files`;
    failure(problem) => problem;
  };
}

@thread(main)
test "a folder goes with its last file, and so does one that was empty" {
  const folder = scratchFolder();
  const app = `${folder}/1.app`;
  const wrote = attempt writeApp(in app);
  const resources = `${app}/Contents/Resources`;
  const made = attempt fs.createDirectories(`${resources}/web/pages`);
  const page = attempt fs.writeText(`${resources}/web/pages/a.html`, "a");
  const left = attempt fs.createDirectories(`${resources}/images`);
  const none = Array<u8>();
  const update = plain(`{"old":["Contents/Resources/web/pages/a.html"],"files":[],"steps":[]}`, in none);
  const result = attempt applyPatch(in update, in app);
  expect(match (result) { success(files) => `${files.length} files`; failure(problem) => problem; }).toEqual("0 files");
  expect(fs.exists(`${resources}/web`)).toEqual(false);
  expect(fs.exists(`${resources}/images`)).toEqual(false);
  expect(fs.exists(`${resources}/same.txt`)).toEqual(true);
  const gone = attempt fs.deleteTree(folder);
}

@thread(main)
test "an update that doesn't fit is refused, never read past its end" {
  const list = "Contents/Info.plist";   // 10 bytes
  const none = Array<u8>();
  const two = Array<u8>(1, 2);
  expect(applied(`{"old":[],"files":[{"path":"a é","mode":420,"size":2}],"steps":[{"add":0,"copy":2,"seek":0}]}`, in two)).toEqual("1 files");
  expect(applied(`{"old":[],"files":[],"steps":[{"add":0,"copy":3,"seek":0}]}`, in two)).toEqual("the update doesn't fit this app");
  expect(applied(`{"old":[],"files":[],"steps":[{"add":2,"copy":0,"seek":0}]}`, in two)).toEqual("the update doesn't fit this app");
  expect(applied(`{"old":["${list}"],"files":[],"steps":[{"add":3,"copy":0,"seek":0}]}`, in two)).toEqual("the update doesn't fit this app");
  expect(applied(`{"old":["${list}"],"files":[],"steps":[{"add":1,"copy":0,"seek":10}]}`, in two)).toEqual("the update doesn't fit this app");
  expect(applied(`{"old":["${list}"],"files":[],"steps":[{"add":1,"copy":0,"seek":-2}]}`, in two)).toEqual("the update doesn't fit this app");
  expect(applied(`{"old":["${list}"],"files":[],"steps":[{"add":1,"copy":0,"seek":-9223372036854775808}]}`, in two)).toEqual("the update doesn't fit this app");
  expect(applied(`{"old":[],"files":[{"path":"a","mode":420,"size":3}],"steps":[{"add":0,"copy":2,"seek":0}]}`, in two)).toEqual("the update's files don't add up");
  expect(applied(`{"old":[],"files":[],"steps":[{"add":0,"copy":2,"seek":0}]}`, in two)).toEqual("the update's files don't add up");
  expect(applied(`{"old":[],"files":[{"path":"../a","mode":420,"size":0}],"steps":[]}`, in none)).toEqual("the update names a file outside the app: ../a");
  expect(applied(`{"old":["/etc/hosts"],"files":[],"steps":[]}`, in none)).toEqual("the update names a file outside the app: /etc/hosts");
  const short = attempt applyPatch(in two, "/nonexistent");
  expect(match (short) { success(_) => "applied"; failure(problem) => problem; }).toEqual("the update is cut short");
  const long = Array<u8>(255, 255, 255, 255, 1);
  const past = attempt applyPatch(in long, "/nonexistent");
  expect(match (past) { success(_) => "applied"; failure(problem) => problem; }).toEqual("the update is cut short");
}

test "a path in an update stays in the app" {
  const paths = Array<String>("a", "a/b.txt", "a/..b/c", "", "/a", "a/", "a//b", ".", "a/./b", "..", "a/../b");
  let fits = "";
  for (const path of paths) {
    const checked = attempt checkPath(in path);
    match (checked) {
      success => fits = `${fits}[${path}]`;
      failure(_) => {}
    }
  }
  expect(fits).toEqual("[a][a/b.txt][a/..b/c]");
}

test "versions compare number by number" {
  expect(newer("1.10.0", "1.9.2")).toEqual(true);
  expect(newer("1.9.2", "1.10.0")).toEqual(false);
  expect(newer("1.2.0", "1.2.0")).toEqual(false);
  expect(newer("2", "1.9.9")).toEqual(true);
  expect(newer("14.0", "14.0.0")).toEqual(false);
  expect(newer("", "15.1.0")).toEqual(false);
  expect(newer("1.2.1", "1.2")).toEqual(true);
}
