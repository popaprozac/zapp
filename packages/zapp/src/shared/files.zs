// What a page's address names: the parts of a URL, and the file under the
// page's folder that zapp://app/<path> means. And the text a file dialog takes
// and answers. Plain text.

import { NavigationRequest, NavigationTarget } from "../navigation.zs";

// The navigation to `address`, as navigationPolicy takes it.
export function navigationTo(in address: String, target: NavigationTarget): NavigationRequest {
  const scheme = schemeOf(in address);
  let host = "";
  const start = scheme.byteLength + 3;
  if (scheme != "" && address.byteLength >= start && address.copyBytes(scheme.byteLength, start) == "://") {
    host = lower(address.copyBytes(start, endOf(in address, start, true)));
  }
  return NavigationRequest({ scheme: scheme, host: host, target: target, download: false });
}

// `address`'s scheme in lowercase; "" when it has none. A single letter is a
// drive, not a scheme.
export function schemeOf(in address: String): String {
  let index: usize = 0;
  while (index < address.byteLength) {
    const byte = address.byteAt(index);
    if (byte == 58) return index > 1 ? lower(address.copyBytes(0, index)) : "";   // ":"
    const letter = (byte | 32) >= 97 && (byte | 32) <= 122;
    const later = (byte >= 48 && byte <= 57) || byte == 43 || byte == 45 || byte == 46;   // digits + - .
    if (!letter && (index == 0 || !later)) return "";
    index = index + 1;
  }
  return "";
}

// The path of the file zapp://app/<path> names, under the page's folder and
// starting with "/"; none for an address that isn't one, or that could name a
// file outside the folder.
export function pageFile(in address: String): Option<String> {
  const origin = "zapp://app/";
  if (!address.startsWith(origin)) return Option.none;
  const start = origin.byteLength - 1;
  const encoded = address.copyBytes(start, endOf(in address, start, false));
  let bytes = Array<u8>();
  let index: usize = 0;
  while (index < encoded.byteLength) {
    let byte = encoded.byteAt(index);
    if (byte == 37) {   // "%" and two hex digits
      if (index + 2 >= encoded.byteLength) return Option.none;
      const high = hexDigit(encoded.byteAt(index + 1));
      const low = hexDigit(encoded.byteAt(index + 2));
      if (high > 15 || low > 15) return Option.none;
      byte = high * 16 + low;
      index = index + 2;
    }
    // "\" is a separator to Windows and ":" names a drive or a hidden stream.
    if (byte < 32 || byte == 92 || byte == 58) return Option.none;
    bytes.push(byte);
    index = index + 1;
  }
  match (attempt String.fromBytes(bytes.slice(0, bytes.length))) {
    success(path) => return hasParent(in path) ? Option.none : Option.some(path);
    failure(error) => return Option.none;
  }
}

// Where a file on the web is, for a download.
export struct Place {
  secure: boolean;
  host: String;
  port: u16;
  path: String;
}

export function placeOf(in address: String): Place throws String {
  const secure = address.startsWith("https://");
  if (!secure && !address.startsWith("http://")) throw "it isn't a web address";
  const start: usize = secure ? 8 : 7;
  let slash = start;
  while (slash < address.byteLength && address.byteAt(slash) != 47) { slash = slash + 1; }   // "/"
  let colon = start;
  while (colon < slash && address.byteAt(colon) != 58) { colon = colon + 1; }   // ":"
  let port: u32 = secure ? 443 : 80;
  if (colon < slash) {
    port = 0;
    let index = colon + 1;
    while (index < slash) {
      const digit = address.byteAt(index);
      if (digit < 48 || digit > 57 || port > 6553) throw "its port is wrong";
      port = port * 10 + u32(digit - 48);
      index = index + 1;
    }
    if (port > 65535) throw "its port is wrong";
  }
  const path = slash == address.byteLength ? "/" : address.copyBytes(slash, address.byteLength);
  return Place({ secure: secure, host: address.copyBytes(start, colon), port: u16(port), path: path });
}

// Why a page didn't load, from the status it was answered with.
export function refusal(status: i32): String {
  if (status == 404) return "The app has no such file.";
  if (status == 502) return "The dev server didn't answer.";
  return `The answer was an error, ${status}.`;
}

// The Content-Type a file is served with. Module scripts and stylesheets need
// theirs exact; the browser works the rest out from the bytes.
export function contentType(in path: String): String {
  if (path.endsWith(".html")) return "text/html; charset=utf-8";
  if (path.endsWith(".js") || path.endsWith(".mjs")) return "text/javascript; charset=utf-8";
  if (path.endsWith(".css")) return "text/css; charset=utf-8";
  if (path.endsWith(".json")) return "application/json; charset=utf-8";
  if (path.endsWith(".svg")) return "image/svg+xml; charset=utf-8";
  if (path.endsWith(".wasm")) return "application/wasm";
  return "application/octet-stream";
}

// Whether a part of `path` is "..".
function hasParent(in path: String): boolean {
  let start: usize = 0;
  let index: usize = 0;
  while (index <= path.byteLength) {
    if (index == path.byteLength || path.byteAt(index) == 47) {
      if (path.copyBytes(start, index) == "..") return true;
      start = index + 1;
    }
    index = index + 1;
  }
  return false;
}

// Where the host, or the path, that starts at `start` ends.
function endOf(in address: String, start: usize, host: boolean): usize {
  let index = start;
  while (index < address.byteLength) {
    const byte = address.byteAt(index);
    if (byte == 63 || byte == 35 || (host && byte == 47)) return index;   // ? # /
    index = index + 1;
  }
  return index;
}

// 0 to 15; more when it isn't a hex digit.
export function hexDigit(byte: u8): u8 {
  if (byte >= 48 && byte <= 57) return byte - 48;
  const letter = byte | 32;
  if (letter >= 97 && letter <= 102) return letter - 87;
  return 16;
}

internal function lower(text: String): String {
  let bytes = Array<u8>();
  let index: usize = 0;
  while (index < text.byteLength) {
    const byte = text.byteAt(index);
    bytes.push(byte >= 65 && byte <= 90 ? byte + 32 : byte);
    index = index + 1;
  }
  match (attempt String.fromBytes(bytes.slice(0, bytes.length))) {
    success(made) => return made;
    failure(error) => return "";
  }
}

// A file filter as native.h takes it, "*.png;*.jpg".
export function patternOf(in extensions: Array<String>): String {
  let pattern = "";
  for (const extension of extensions) {
    pattern = pattern == "" ? `*.${extension}` : `${pattern};*.${extension}`;
  }
  return pattern;
}

// The paths a dialog answered, one to a line. None for none, as when the user
// cancels.
export function linesOf(in paths: String): Option<Array<String>> {
  if (paths == "") return Option.none;
  let lines = Array<String>();
  let start: usize = 0;
  let index: usize = 0;
  while (index <= paths.byteLength) {
    if (index == paths.byteLength || paths.byteAt(index) == 10) {
      lines.push(paths.copyBytes(start, index));
      start = index + 1;
    }
    index = index + 1;
  }
  return Option.some(move lines);
}

export function firstOf(paths: Option<Array<String>>): Option<String> {
  match (in paths) {
    some(all) => return Option.some(copy all[0]);
    none => return Option.none;
  }
}
