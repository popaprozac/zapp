// Reading and saving a file, reading a folder, and making and renaming what's in
// one. All wait for the disk, so editors.zs and folder.zs call them on a thread
// of their own.
import fs from "std/fs";
import { target } from "std/target";

export const most: usize = 5000000;

// Its bytes, once it's known to be text the editor can show.
export function readFile(in path: String): Array<u8> throws String {
  if (fs.isDirectory(path)) throw "it's a folder";
  const bytes = try fs.readBytes(path);
  try checkText(bytes);
  return bytes;
}

export function checkText(in bytes: Array<u8>): void throws String {
  if (bytes.length > most) throw "it's over 5 MB";
  for (const byte of bytes) {
    if (byte == 0) throw "it isn't text";
  }
  match (attempt String.fromBytes(bytes)) {
    success(_) => {}
    failure(_) => throw "it isn't UTF-8 text";
  }
}

// Those with nothing there any more.
export function gone(in paths: Array<String>): Array<String> {
  let all = Array<String>();
  for (const path of paths) {
    if (!fs.exists(path)) all.push(copy path);
  }
  return all;
}

// What a path that's opened has: a folder, or a file's bytes.
export struct Opened {
  folder: boolean;
  bytes: Array<u8> = Array<u8>();
}

export function readPath(in path: String): Opened throws String {
  if (fs.isDirectory(path)) return Opened({ folder: true });
  return Opened({ folder: false, bytes: try readFile(path) });
}

// A file or a folder in a folder.
export struct Entry {
  path: String;
  name: String;
  folder: boolean;
}

// The folders and then the files right in a folder, each by name.
export function readFolder(in path: String): Array<Entry> throws String {
  const names = try fs.list(path);
  let folders = Array<String>();
  let files = Array<String>();
  for (const name of names) {
    if (name == ".git" || name == ".DS_Store") continue;
    const at = pathIn(path, name);
    if (fs.isDirectory(at)) folders.push(copy name);
    else files.push(copy name);
  }
  let all = Array<Entry>();
  const first = byName(folders, 0, folders.length);
  for (const at of first) {
    all.push(Entry({ path: pathIn(path, folders[at]), name: copy folders[at], folder: true }));
  }
  const then = byName(files, 0, files.length);
  for (const at of then) {
    all.push(Entry({ path: pathIn(path, files[at]), name: copy files[at], folder: false }));
  }
  return all;
}

// The places of names[start..end] in the order to show them, where A and a are
// the same letter.
// shortcut: only A to Z have no case; Z needs Unicode's tables for the rest.
function byName(in names: Array<String>, start: usize, end: usize): Array<usize> {
  let all = Array<usize>();
  if (end - start < 2) {
    if (start < end) all.push(start);
    return all;
  }
  const middle = start + (end - start) / 2;
  const left = byName(names, start, middle);
  const right = byName(names, middle, end);
  let mine: usize = 0;
  let its: usize = 0;
  while (mine < left.length || its < right.length) {
    if (mine == left.length || (its < right.length && isBefore(names[right[its]], names[left[mine]]))) {
      all.push(right[its]);
      its = its + 1;
    } else {
      all.push(left[mine]);
      mine = mine + 1;
    }
  }
  return all;
}

function isBefore(in one: String, in other: String): boolean {
  let at: usize = 0;
  while (at < one.byteLength && at < other.byteLength) {
    const mine = small(one.byteAt(at));
    const its = small(other.byteAt(at));
    if (mine != its) return mine < its;
    at = at + 1;
  }
  return one.byteLength < other.byteLength;
}

export function small(byte: u8): u8 {
  return byte >= 65 && byte <= 90 ? byte + 32 : byte;
}

export struct Saved {
  done: boolean;
  now: Array<u8> = Array<u8>();   // if not: what another program wrote there since
}

// `before` is what the file had when it was read or saved last. One that's
// gone since is made again.
export function saveFile(in path: String, in before: Array<u8>, in text: Array<u8>): Saved throws String {
  if (fs.exists(path)) {
    const now = try fs.readBytes(path);
    if (!same(now, before)) return Saved({ done: false, now: now });
  }
  try fs.saveBytes(path, text);
  return Saved({ done: true });
}

export function same(in one: Array<u8>, in other: Array<u8>): boolean {
  if (one.length != other.length) return false;
  let index: usize = 0;
  while (index < one.length) {
    if (one[index] != other[index]) return false;
    index = index + 1;
  }
  return true;
}

// What a typed name is for.
export enum Kind { file, folder, rename }

// A name as it's typed, without the spaces around it. A path in it has the same
// slashes on every system.
export function nameFrom(in typed: String): String {
  let start: usize = 0;
  let end = typed.byteLength;
  while (start < end && isSpace(typed.byteAt(start))) {
    start = start + 1;
  }
  while (end > start && isSpace(typed.byteAt(end - 1))) {
    end = end - 1;
  }
  const name = typed.copyBytes(start, end);
  if (!target.windows) return name;
  const parts = name.split("\\");
  let all = "";
  for (const part of parts) {
    all = all == "" ? copy part : `${all}/${part}`;
  }
  return all;
}

function isSpace(byte: u8): boolean {
  return byte == 32 || byte == 9;
}

// Why a name can't be used, or "". Until it's `done`, its end may be on the way
// to one that can: "web/" or ".".
export function nameProblem(in name: String, kind: Kind, done: boolean): String {
  if (kind == Kind.rename && name.contains("/")) return "A name can't have / in it";
  const parts = name.split("/");
  let at: usize = 0;
  while (at < parts.length) {
    const part = copy parts[at];
    at = at + 1;
    if (target.windows) {
      for (const mark of ["\\", ":", "*", "?", "\"", "<", ">", "|"]) {
        if (part.contains(mark)) return `A name can't have ${mark} in it`;
      }
    }
    if (at == parts.length && !done) return "";
    if (part == "") return "A name is missing beside /";
    if (part == "." || part == "..") return `A name can't be ${part}`;
    if (target.windows && (part.endsWith(".") || part.endsWith(" "))) return "A name can't end with a dot or a space";
  }
  return "";
}

// The path of a name that may have folders in it.
export function pathOf(in folder: String, in name: String): String {
  const parts = name.split("/");
  let path = copy folder;
  for (const part of parts) {
    path = pathIn(path, part);
  }
  return path;
}

export function takenBy(in name: String): String {
  return `“${name}” is already there`;
}

export struct Placed {
  path: String;
  inside: Array<Entry>;   // what its folder has now
}

// Makes an empty file or a folder in `folder`, with the folders around it, or
// gives the one called `before` its new name. What has the name already stays.
// shortcut: another program can take the name between the look and the rename;
// std/fs has no rename that refuses then.
export function place(kind: Kind, in folder: String, in before: String, in name: String): Placed throws String {
  const path = pathOf(folder, name);
  if (kind == Kind.rename) {
    if (try isTaken(folder, before, name)) throw takenBy(name);
    const old = pathIn(folder, before);
    try fs.replace(old, path);
  } else {
    if (fs.exists(path)) throw takenBy(name);
    const made = kind == Kind.folder ? copy path : parentOf(path);
    try fs.createDirectories(made);
    if (kind == Kind.file) try fs.writeText(path, "");
  }
  return Placed({ path: path, inside: try readFolder(folder) });
}

// Most Macs and Windows find a.ts as A.ts too. Only the folder's list tells a
// file from itself with other capitals.
function isTaken(in folder: String, in before: String, in name: String): boolean throws String {
  const path = pathIn(folder, name);
  if (!fs.exists(path)) return false;
  if (!isSame(before, name)) return true;
  const names = try fs.list(folder);
  for (const each of names) {
    if (each == name) return true;
  }
  return false;
}

function isSame(in one: String, in other: String): boolean {
  return !isBefore(one, other) && !isBefore(other, one);
}

// Whether a path is `folder`, or in it.
export function isIn(in path: String, in folder: String): boolean {
  return path == folder || path.startsWith(pathIn(folder, ""));
}

// Where a path is, once what was at `from` is at `to`.
export function moved(in path: String, in from: String, in to: String): String {
  return isIn(path, from) ? `${to}${path.copyBytes(from.byteLength, path.byteLength)}` : copy path;
}

export function nameOf(in path: String): String {
  return path.copyBytes(folderEnd(path), path.byteLength);
}

// The path of `name` in a folder, with the slash the folder's own path has.
export function pathIn(in folder: String, in name: String): String {
  const slash = folder.contains("\\") ? "\\" : "/";
  return folder.endsWith(slash) ? `${folder}${name}` : `${folder}${slash}${name}`;
}

// The path of what a path is in; "" for one with no slash. A drive keeps its
// own: C:\.
export function parentOf(in path: String): String {
  const end = folderEnd(path);
  return path.copyBytes(0, end > 1 && path.byteAt(end - 2) != 58 ? end - 1 : end);
}

// The folder a file is in, with ~ for the user's own.
export function folderOf(in path: String, in home: String): String {
  const folder = parentOf(path);
  if (home == "" || !folder.startsWith(home)) return folder;
  const rest = folder.copyBytes(home.byteLength, folder.byteLength);
  return rest == "" || rest.startsWith("/") || rest.startsWith("\\") ? `~${rest}` : folder;
}

// The end of a folder's path, for where there's little room: its start says
// the least.
export function endOf(in folder: String): String {
  const last = folderEnd(folder);
  const before = folder.copyBytes(0, last > 1 ? last - 1 : 0);
  const start = folderEnd(before);
  return start < 4 ? copy folder : `…${folder.copyBytes(start - 1, folder.byteLength)}`;
}

function folderEnd(in path: String): usize {
  match (path.lastByteIndexOf("/")) {
    some(slash) => return slash + 1;
    none => {}
  }
  match (path.lastByteIndexOf("\\")) {
    some(slash) => return slash + 1;
    none => return 0;
  }
}
