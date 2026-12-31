// Reading and saving a file. Both wait for the disk, so editors.zs calls them
// on a thread of their own.
import fs from "std/fs";

const most: usize = 5000000;

// Its bytes, once it's known to be text the editor can show.
export function readFile(in path: String): Array<u8> throws String {
  if (fs.isDirectory(path)) throw "it's a folder";
  const bytes = try fs.readBytes(path);
  if (bytes.length > most) throw "it's over 5 MB";
  for (const byte of bytes) {
    if (byte == 0) throw "it isn't text";
  }
  match (attempt String.fromBytes(bytes)) {
    success(_) => return bytes;
    failure(_) => throw "it isn't UTF-8 text";
  }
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

// The folder a file is in, with ~ for the user's own.
export function folderOf(in path: String, in home: String): String {
  const end = folderEnd(path);
  const folder = path.copyBytes(0, end > 1 ? end - 1 : end);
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

export struct Language {
  label: String;     // in the status row
  grammar: String;   // what the page colors it as, or "" for plain text
}

// By the end of its name. Z reads enough like TypeScript to be colored as it.
export function languageOf(in name: String): Language {
  const dot = name.lastByteIndexOf(".") ?? 0;
  const ending = name.copyBytes(dot, name.byteLength);
  if (ending == ".ts" || ending == ".mts" || ending == ".cts") return Language({ label: "TypeScript", grammar: "ts" });
  if (ending == ".tsx") return Language({ label: "TypeScript JSX", grammar: "tsx" });
  if (ending == ".js" || ending == ".mjs" || ending == ".cjs" || ending == ".jsx") return Language({ label: "JavaScript", grammar: "tsx" });
  if (ending == ".zs") return Language({ label: "Z", grammar: "ts" });
  if (ending == ".zx") return Language({ label: "Z markup", grammar: "tsx" });
  return Language({ label: "Plain text", grammar: "" });
}
