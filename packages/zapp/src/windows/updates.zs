// Downloads, checks and prepares an update with what Windows has: WinHTTP, its
// hashes and signatures, and its own compressor. An app needs no certificate on
// Windows, so what's signed is the listing, with the app's own key: it has the
// hash of every file and of the app they make. setup.ts in packages/js/cli
// makes all of that, and setup.h puts the new app in this one's place.

import { Channel, SyncSender } from "std/channel";
import fs from "std/fs";
import json from "std/json";
import { thread } from "std/thread";
import { applyPatch } from "../patch.zs";
import { UpdateError, UpdateFile, UpdateSource } from "../platform.zs";
import { hexDigit, linesOf, placeOf } from "../shared/files.zs";
import win from "./updates.h";

// Windows' numbers.
const AUTOMATIC_PROXY: u32 = 4;
const SECURE: u32 = 8388608;
const LZMS: u32 = 5;
const SERVER_NOT_FOUND: u32 = 12007;
const CANNOT_CONNECT: u32 = 12029;
const TIMED_OUT: u32 = 12002;
const NOT_SECURE: u32 = 12175;

// This copy of the app, which a setup installed.
struct Here {
  address: String;   // the listing's
  key: String;       // the public half of the one that signs it, in hex
  id: String;
  version: String;
  system: String;    // Windows' version
  failed: String;    // the last update that didn't start, "" for none
  folder: String;    // where the app is
}

@thread(main)
function here(): Option<Here> {
  const said = String.from(win.win_update_here());
  match (linesOf(in said)) {
    some(lines) => return Option.some(Here({ address: copy lines[0], key: copy lines[1], id: copy lines[2], version: copy lines[3], system: copy lines[4], failed: copy lines[5], folder: copy lines[6] }));
    none => return Option.none;
  }
}

@thread(main)
function installed(): Here throws UpdateError {
  match (here()) {
    some(app) => return app;
    none => throw UpdateError({ message: "this copy of the app takes no updates" });
  }
}

@thread(main)
export function updateSource(): Option<UpdateSource> {
  match (here()) {
    some(app) => {
      const at = lastSlash(in app.address);
      return Option.some(UpdateSource({ address: app.address.copyBytes(0, at), listing: app.address.copyBytes(at + 1, app.address.byteLength), version: copy app.version, system: copy app.system, failed: copy app.failed }));
    }
    none => return Option.none;
  }
}

// Beside the app, so the new one gets its place by a rename. Each is named by
// the process it's for: one that an app left as it quit goes when the next asks.
@thread(main)
export function updateFolder(): String throws UpdateError {
  const app = try installed();
  const all = `${app.folder}.update`;
  const own = `${win.GetCurrentProcessId()}-`;
  match (attempt newFolder(in all, in own)) {
    success(made) => return made;
    failure(problem) => throw UpdateError({ message: `the app can't replace itself in ${app.folder}: ${problem}` });
  }
}

function newFolder(in all: String, in own: String): String throws String {
  try fs.createDirectories(all);
  const names = try fs.list(all);
  for (const name of names) {
    if (!name.startsWith(own)) try fs.deleteTree(`${all}/${name}`);
  }
  let number = 1;
  while (fs.exists(`${all}/${own}${number}`)) { number = number + 1; }
  const made = `${all}/${own}${number}`;
  try fs.createDirectories(made);
  return made;
}

@thread(main)
export function deleteUpdateFolder(path: String): void {
  const gone = attempt fs.deleteTree(path);
  const all = path.copyBytes(0, lastSlash(in path));
  const last = attempt fs.delete(all);   // refused while it has another
}

@thread(main)
export async function download(address: String, path: String, progress: @thread(main) (got: u64) => void): void throws UpdateError {
  const { sender, receiver } = Channel<u64>.bounded(1);
  const source = copy address;
  const worker = thread.spawn(move (): void throws String => {
    const told = sender.sync();
    const came = attempt get(in source, in told);
    sender.close();   // or the wait below never ends
    match (came) {
      success(all) => try fs.writeBytes(path, all);
      failure(problem) => throw problem;
    }
  });
  let coming = true;
  while (coming) {
    match (await receiver.receive()) {
      some(got) => progress(got);
      none => coming = false;
    }
  }
  match (attempt await worker) {
    success => {}
    failure(problem) => throw UpdateError({ message: `couldn't download ${address}: ${problem}` });
  }
}

// What `address` serves. Tells how much has come a few times a second, and stops
// when nobody listens anymore, as when the app quits.
// shortcut: all of it is in memory, about 17 MB with WinUI; write it in pieces
// once std/fs can add to a file.
function get(in address: String, in told: SyncSender<u64>): Array<u8> throws String {
  const place = try placeOf(in address);
  const session = win.WinHttpOpen("Zapp", AUTOMATIC_PROXY, null, null);
  if (session == null) throw problem();
  const server = win.WinHttpConnect(session, place.host, place.port);
  if (server == null) throw problem();
  const request = win.WinHttpOpenRequest(server, null, place.path, null, null, null, place.secure ? SECURE : 0);
  if (request == null) throw problem();
  if (win.WinHttpSendRequest(request, null, null) == 0 || win.WinHttpReceiveResponse(request, null) == 0) throw problem();
  const status = win.win_http_status(request);
  if (status != 200) throw `the server answered ${status}`;
  let all = Array<u8>();
  let room = Array<u8>();
  room.appendRepeated(0, 65536);
  let last = win.GetTickCount64();
  while (true) {
    let got: u32;
    if (win.WinHttpReadData(request, inout room, out got) == 0) throw problem();
    if (got == 0) return all;
    all.append(room.slice(0, usize(got)));
    const now = win.GetTickCount64();
    if (now - last >= 100) {
      last = now;
      match (attempt told.send(u64(all.length))) {
        success => {}
        failure(_) => throw "it was stopped";
      }
    }
  }
}

// Why the last call failed.
function problem(): String {
  const error = win.GetLastError();
  if (error == SERVER_NOT_FOUND) return "the server wasn't found";
  if (error == CANNOT_CONNECT) return "there's no connection to the server";
  if (error == TIMED_OUT) return "the server took too long";
  if (error == NOT_SECURE) return "the server's certificate isn't valid";
  return `Windows' error ${error}`;
}

// The listing as setup.ts writes it: a text, and its signature.
struct Signed {
  release: String;
  signature: String;
}

// Which listing it is: another app's or system's, signed with the same key,
// isn't this one's.
struct Named {
  listing: String;
}

@thread(main)
export function readListing(path: String): String throws UpdateError {
  const app = try installed();
  match (attempt read(in path, in app)) {
    success(release) => return release;
    failure(problem) => throw UpdateError({ message: `${app.address} ${problem}` });
  }
}

function read(in path: String, in app: Here): String throws String {
  const text = try fs.readText(path);
  let signed = Signed({ release: "", signature: "" });
  match (attempt json.decode<Signed>(text)) {
    success(listing) => signed = listing;
    failure(error) => throw `is wrong: ${error.message}`;
  }
  const good = try isSigned(in signed.release, in signed.signature, in app.key);
  if (!good) throw "wasn't signed with this app's key";
  const own = `${app.id}/${app.address.copyBytes(lastSlash(in app.address) + 1, app.address.byteLength)}`;
  match (attempt json.decode<Named>(signed.release)) {
    success(named) => if (named.listing != own) throw `is ${named.listing}, not ${own}`;
    failure(error) => throw `is wrong: ${error.message}`;
  }
  return copy signed.release;
}

// Whether `signature` is one that the other half of `key` made of `text`.
internal function isSigned(in text: String, in signature: String, in key: String): boolean throws String {
  const said = try bytesOfHex(in signature);
  // Windows' form of a key: "ECS1" for ECDSA on P-256, 32 bytes for each number, then both.
  let blob = Array<u8>(69, 67, 83, 49, 32, 0, 0, 0);
  const numbers = try bytesOfHex(in key);
  blob.append(numbers);
  const hash = try hashOf(in text);
  let ecdsa: win.BCRYPT_ALG_HANDLE | null;
  try checked(attempt win.BCryptOpenAlgorithmProvider(out ecdsa, "ECDSA_P256", null));
  if (ecdsa == null) throw "Windows has no ECDSA";
  let half: win.BCRYPT_KEY_HANDLE | null;
  try checked(attempt win.BCryptImportKeyPair(ecdsa, null, "ECCPUBLICBLOB", out half, blob));
  if (half == null) throw "Windows took no key";
  match (attempt win.BCryptVerifySignature(half, null, hash, said)) {
    success => return true;
    failure(_) => return false;
  }
}

// Says which of Windows' statuses a call gave.
function checked(result: Result<void, i32>): void throws String {
  match (result) {
    success => {}
    failure(status) => throw `Windows' status ${status}`;
  }
}

@thread(main)
export async function prepareUpdate(update: UpdateFile): void throws UpdateError {
  const app = try installed();
  const folder = copy app.folder;
  const worker = thread.spawn(move (): void throws String => {
    try make(in update, in folder);
  });
  match (attempt await worker) {
    success => {}
    failure(problem) => throw UpdateError({ message: problem });
  }
}

// Makes update.app from the update file and, for a patch, the app at `folder`.
function make(in update: UpdateFile, in folder: String): void throws String {
  const bytes = try fs.readBytes(update.file);
  const hash = try sha256(bytes);
  if (hash != update.hash) throw "the update that came isn't the one that was released";
  const cleared = try fs.deleteTree(update.app);
  if (update.patch) {
    try copyFolder(in folder, in update.app);
    const plain = try decompressed(bytes);
    const files = try applyPatch(in plain, in update.app);
  } else if (win.win_update_unpack(update.file, update.app) == 0) {
    throw "the update can't be unpacked";
  }
  const made = try appHash(in update.app);
  if (made != update.appHash) throw "the new version isn't whole";
}

function copyFolder(in source: String, in to: String): void throws String {
  try fs.createDirectories(to);
  const names = try fs.list(source);
  for (const name of names) {
    const file = `${source}/${name}`;
    const target = `${to}/${name}`;
    if (fs.isDirectory(file)) {
      try copyFolder(in file, in target);
    } else if (win.CopyFileW(file, target) == 0) {
      throw `couldn't copy ${name}`;
    }
  }
}

function decompressed(packed: Slice<u8>): Array<u8> throws String {
  let made: win.COMPRESSOR_HANDLE | null;   // a decompressor's is the same type
  if (win.CreateDecompressor(LZMS, null, out made) == 0 || made == null) throw problem();
  let plain = Array<u8>();
  let size: u64;
  const asked = win.Decompress(made, packed, inout plain, out size);   // fails, and says how much there is
  plain.appendRepeated(0, usize(size));
  if (size == 0 || win.Decompress(made, packed, inout plain, out size) == 0 || size != u64(plain.length)) throw "the update can't be decompressed";
  return plain;
}

// The hash update.ts's appHash gives an app: of each file's path and hash, in
// the order a walk through the folders meets them, names sorted by their bytes.
internal function appHash(in app: String): String throws String {
  let all = Array<u8>();
  try addFolder(in app, "", inout all);
  return try sha256(all);
}

function addFolder(in folder: String, in prefix: String, inout all: Array<u8>): void throws String {
  const names = try fs.list(folder);
  for (const name of names) {
    const path = `${folder}/${name}`;
    if (fs.isDirectory(path)) {
      try addFolder(in path, `${prefix}${name}/`, inout all);
    } else {
      const bytes = try fs.readBytes(path);
      const hash = try sha256(bytes);
      const line = bytesOf(`${prefix}${name}\n${hash}\n`);
      all.append(line);
    }
  }
}

function sha256(bytes: Slice<u8>): String throws String {
  const hash = try hashed(bytes);
  return hexOf(hash);
}

function hashOf(in text: String): Array<u8> throws String {
  const bytes = bytesOf(copy text);
  return try hashed(bytes);
}

function hashed(bytes: Slice<u8>): Array<u8> throws String {
  let sha: win.BCRYPT_ALG_HANDLE | null;
  try checked(attempt win.BCryptOpenAlgorithmProvider(out sha, "SHA256", null));
  if (sha == null) throw "Windows has no SHA-256";
  let hash = Array<u8>();
  hash.appendRepeated(0, 32);
  try checked(attempt win.BCryptHash(sha, null, bytes, inout hash));
  return hash;
}

function bytesOf(text: String): Array<u8> {
  let bytes = Array<u8>.withCapacity(text.byteLength);
  let index: usize = 0;
  while (index < text.byteLength) {
    bytes.push(text.byteAt(index));
    index = index + 1;
  }
  return bytes;
}

internal function hexOf(bytes: Slice<u8>): String {
  const digits = "0123456789abcdef";
  let text = "";
  for (const byte of bytes) {
    text = `${text}${digits.copyBytes(usize(byte / 16), usize(byte / 16) + 1)}${digits.copyBytes(usize(byte % 16), usize(byte % 16) + 1)}`;
  }
  return text;
}

internal function bytesOfHex(in text: String): Array<u8> throws String {
  let bytes = Array<u8>.withCapacity(text.byteLength / 2);
  let index: usize = 0;
  while (index < text.byteLength) {
    const high = hexDigit(text.byteAt(index));
    const low = index + 1 < text.byteLength ? hexDigit(text.byteAt(index + 1)) : u8(16);
    if (high > 15 || low > 15) throw "has a signature that isn't one";
    bytes.push(high * 16 + low);
    index = index + 2;
  }
  return bytes;
}

@thread(main)
export async function replaceApp(app: String, version: String, exe: String): void throws UpdateError {
  // setup.h's copy of this app does the rest once this one has quit, and brings
  // it back if the new one doesn't start.
  if (win.win_update_install(app, version, exe) == 0) throw UpdateError({ message: `Windows wouldn't let version ${version} take this one's place` });
}

function lastSlash(in path: String): usize {
  let at = path.byteLength;
  while (at > 0 && path.byteAt(at - 1) != 47) { at = at - 1; }
  return at > 0 ? at - 1 : 0;
}
