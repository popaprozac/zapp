// An NSData's bytes, which Z has no way to read: each one of its own takes or
// gives a bare pointer.
// shortcut: a call for each byte, 8 ms for a megabyte; copy them at once when Z can take a buffer from Objective-C.

import AppKit from "AppKit/AppKit.h";

internal function bytesOf(data: AppKit.NSData): Array<u8> {
  let bytes = Array<u8>();
  const length = usize(data.length);
  let index: usize = 0;
  while (index < length) {
    bytes.push(byteIn(data, index));
    index = index + 1;
  }
  return bytes;
}

@raw(objc)
function byteIn(data: AppKit.NSData, index: usize): u8 {
  return ((const uint8_t *)data.bytes)[index];
}
