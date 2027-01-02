// Rebuilds an app from an update `zapp package` made, whose format is
// described where it's made: packages/js/cli/src/update.ts. The bytes here are
// already decompressed.

import fs from "std/fs";
import json from "std/json";
import { thread } from "std/thread";

internal struct PatchFile {
  path: String;
  mode: u32;
  size: usize;
}

internal struct PatchStep {
  add: usize;
  copy: usize;
  seek: i64;
}

struct PatchHeader {
  old: Array<String>;
  files: Array<PatchFile>;
  steps: Array<PatchStep>;
}

// Applies `update` to the app at `app`: a copy of the one it was made from, or
// an empty folder for a whole app. Returns the files it wrote, whose modes the
// caller sets. An update that doesn't fit throws, and leaves `app` half done:
// only its signature says that it's right.
@thread(any)
internal function applyPatch(in update: Array<u8>, in app: String): Array<PatchFile> throws String {
  if (update.length < 4) throw "the update is cut short";
  const headerEnd = 4 + usize(update[0]) + usize(update[1]) * 256 + usize(update[2]) * 65536 + usize(update[3]) * 16777216;
  if (headerEnd > update.length) throw "the update is cut short";
  const header = try readHeader(in update, headerEnd);

  let old = Array<u8>();
  for (const path of header.old) {
    try checkPath(in path);
    const bytes = try fs.readBytes(`${app}/${path}`);
    old.append(bytes);
  }
  const made = try patched(in old, in update, headerEnd, in header.steps);

  for (const path of header.old) {
    const existed = try fs.delete(`${app}/${path}`);
  }
  let start: usize = 0;
  for (const file of header.files) {
    try checkPath(in file.path);
    if (file.size > made.length - start) throw "the update's files don't add up";
    const target = `${app}/${file.path}`;
    const folder = folderOf(in target);
    try fs.createDirectories(folder);
    let bytes = Array<u8>.withCapacity(file.size);
    bytes.append(made.slice(start, start + file.size));
    try fs.writeBytes(target, bytes);
    start = start + file.size;
  }
  if (start != made.length) throw "the update's files don't add up";
  try clearEmpty(in app);
  return copy header.files;
}

// Removes the folders in `folder` that hold no file, such as those whose last
// one the update took. A whole update doesn't make any either.
@thread(any)
function clearEmpty(in folder: String): void throws String {
  const names = try fs.list(folder);
  for (const name of names) {
    const path = `${folder}/${name}`;
    if (!fs.isDirectory(path)) continue;
    try clearEmpty(in path);
    const emptied = attempt fs.delete(path);   // fails when there's something in it
  }
}

// The new run of bytes: each step's part of the old one with the differences
// added, then its additions.
@thread(any)
internal function patched(in old: Array<u8>, in update: Array<u8>, start: usize, in steps: Array<PatchStep>): Array<u8> throws String {
  let adds: usize = 0;
  for (const step of steps) {
    if (step.add > update.length - start - adds) throw "the update doesn't fit this app";
    adds = adds + step.add;
  }
  let difference = start;
  let addition = start + adds;
  let reading: usize = 0;
  let made = Array<u8>();
  for (const step of steps) {
    if (step.add > old.length - reading || step.copy > update.length - addition) throw "the update doesn't fit this app";
    let index: usize = 0;
    while (index < step.add) {
      made.push(u8((u32(old[reading + index]) + u32(update[difference + index])) & 255));
      index = index + 1;
    }
    made.append(update.slice(addition, addition + step.copy));
    difference = difference + step.add;
    addition = addition + step.copy;
    const reached = i64(reading + step.add);
    const end = i64(old.length);
    if (step.seek < -reached || step.seek > end - reached) throw "the update doesn't fit this app";
    reading = usize(reached + step.seek);
  }
  return made;
}

// The update came from the network, and nothing has checked it yet: it only
// gets to name files inside the app.
@thread(any)
internal function checkPath(in path: String): void throws String {
  let start: usize = 0;
  let index: usize = 0;
  while (index <= path.byteLength) {
    if (index == path.byteLength || path.byteAt(index) == 47) {   // "/"
      const part = path.copyBytes(start, index);
      if (part == "" || part == "." || part == "..") throw `the update names a file outside the app: ${path}`;
      start = index + 1;
    }
    index = index + 1;
  }
}

@thread(any)
function readHeader(in update: Array<u8>, end: usize): PatchHeader throws String {
  match (attempt String.fromBytes(update.slice(4, end))) {
    success(text) => match (attempt json.decode<PatchHeader>(text)) {
      success(header) => return header;
      failure(error) => throw `the update's header is wrong: ${error.message}`;
    }
    failure(_) => throw "the update's header isn't text";
  }
}

// The folder of a path with a "/" in it.
@thread(any)
function folderOf(in path: String): String {
  let end = path.byteLength;
  while (end > 0 && path.byteAt(end - 1) != 47) {   // "/"
    end = end - 1;
  }
  return path.copyBytes(0, end);
}
