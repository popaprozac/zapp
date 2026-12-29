// A file for each secret, for a platform that keeps them in the app's folder:
// Windows, encrypted, and a Mac's dev builds, as they are.

import fs from "std/fs";

// The old one stays whole until the new one is.
internal function writeSecretFile(in folder: String, in name: String, in bytes: Array<u8>): void throws String {
  const path = fileFor(in folder, in name);
  try fs.writeBytes(`${path}.new`, bytes);
  try fs.replace(`${path}.new`, path);
}

internal function readSecretFile(in folder: String, in name: String): Option<Array<u8>> throws String {
  const path = fileFor(in folder, in name);
  if (!fs.exists(path)) return Option.none;
  const bytes = try fs.readBytes(path);
  return Option.some(bytes);
}

internal function deleteSecretFile(in folder: String, in name: String): void throws String {
  const path = fileFor(in folder, in name);
  if (fs.exists(path)) try fs.delete(path);
}

// Named in hex: a name may have a letter that a file's can't, and "Token" and
// "token" are one file to Windows.
function fileFor(in folder: String, in name: String): String {
  const bytes = bytesOf(copy name);
  return `${folder}/${hexOf(bytes)}`;
}

internal function bytesOf(text: String): Array<u8> {
  let bytes = Array<u8>.withCapacity(text.byteLength);
  let index: usize = 0;
  while (index < text.byteLength) {
    bytes.push(text.byteAt(index));
    index = index + 1;
  }
  return bytes;
}

internal function textIn(bytes: Slice<u8>): String throws String {
  match (attempt String.fromBytes(bytes)) {
    success(text) => return text;
    failure(error) => throw "what was kept isn't text";
  }
}

internal function hexOf(bytes: Slice<u8>): String {
  const digits = "0123456789abcdef";
  let text = "";
  for (const byte of bytes) {
    text = `${text}${digits.copyBytes(usize(byte / 16), usize(byte / 16) + 1)}${digits.copyBytes(usize(byte % 16), usize(byte % 16) + 1)}`;
  }
  return text;
}
