// Where a WebView keeps a store of its own, on every platform.

import { TextBuffer } from "std/text";

// The id a named store is kept under, since WebKit takes only a UUID and
// WebView2 few characters and no capitals: a version 8 UUID (made by the app),
// from two FNV-1a hashes of the name's UTF-8 bytes. It must never change, or
// every app's named stores move to new, empty folders.
internal function storeId(in name: String): String {
  const salted = `zapp:${name}`;
  const high = (fnv(in name) & 0xffffffffffff0fff) | 0x8000;
  const low = (fnv(in salted) & 0x3fffffffffffffff) | 0x8000000000000000;
  let text = TextBuffer();
  hexDigits(inout text, high, 0, 8);
  text.appendCodePoint(45);
  hexDigits(inout text, high, 8, 12);
  text.appendCodePoint(45);
  hexDigits(inout text, high, 12, 16);
  text.appendCodePoint(45);
  hexDigits(inout text, low, 0, 4);
  text.appendCodePoint(45);
  hexDigits(inout text, low, 4, 16);
  return text.finish();
}

function fnv(in text: String): u64 {
  let hash: u64 = 14695981039346656037;
  let index: usize = 0;
  while (index < text.byteLength) {
    hash = (hash ^ u64(text.byteAt(index))).wrappingMultiply(1099511628211);
    index = index + 1;
  }
  return hash;
}

// Hex digits `start` to `end` of `value`'s 16, most significant first.
function hexDigits(inout text: TextBuffer, value: u64, start: usize, end: usize): void {
  const digits = "0123456789abcdef";
  let at = start;
  while (at < end) {
    const digit = usize((value >> u64((15 - at) * 4)) & 15);
    text.appendCodePoint(u32(digits.byteAt(digit)));
    at = at + 1;
  }
}
