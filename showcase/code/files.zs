// Reading and saving a file, and reading a folder. All wait for the disk, so
// editors.zs and folder.zs call them on a thread of their own.
import fs from "std/fs";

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
