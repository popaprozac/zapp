// Makes the files an app updates itself from: the whole app, or a patch from
// the release before it. Both are one format, which packages/zapp's
// updates.zs applies; a whole app is a patch that starts from nothing.
//
// Decompressed, the file is: the header's length, the header (JSON), the
// differences, the additions. macOS gets it as a Brotli stream after its
// length once decompressed, and Windows as its own compressor packs it, where
// the whole app is the setup instead (setup.ts). Both lengths are 4 bytes,
// little endian. The files that changed
// are joined into one run of bytes, as are the old ones. Each step of the
// header takes `add` bytes of the old run and adds as many differences to them
// (a moved address in an executable changes a byte here and there), then
// takes `copy` bytes of additions, then moves `seek` bytes in the old run.
// This is bsdiff's method (Colin Percival, 2003).

import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, readdirSync, statSync, writeFileSync } from "node:fs";
import { dirname, join, sep } from "node:path";
import { brotliCompressSync, brotliDecompressSync, constants } from "node:zlib";
import { BuildError } from "./build.ts";

export type Step = { add: number; copy: number; seek: number };

export type UpdateHeader = {
  old: string[]; // the old app's files that changed or went, in the order the old run joins them
  files: { path: string; mode: number; size: number }[]; // the new app's, the same way
  steps: Step[];
};

// What the listing at app.updates says, as packages/zapp's updates.zs reads it.
// `size` is the file's, in bytes. The hashes and what follows them are only in
// Windows' listing, which is signed (setup.ts).
export type Release = {
  version: string;
  minimumSystem?: string;
  file: string; // the whole app
  size?: number;
  sha256?: string;
  patch?: { version: string; file: string; size?: number; sha256?: string };
  listing?: string; // the app's id and this listing's name, so another app's or system's isn't taken for it
  app?: string; // the hash of the app this makes, as appHash gives it
  exe?: string; // its .exe
};

// The file app.updates serves by this name; undefined when it has none, as
// before the first release. Some hosts answer 403 for a missing file.
export async function served(address: string, file: string): Promise<Uint8Array | undefined> {
  const url = `${address}/${file}`;
  const response = await fetch(url).catch((error: Error) => {
    throw new BuildError(`couldn't reach app.updates, ${url}: ${error.message}`);
  });
  if (response.ok) return new Uint8Array(await response.arrayBuffer());
  if (response.status === 404 || response.status === 403) return undefined;
  throw new BuildError(`app.updates, ${url}, answered ${response.status}`);
}

// What a listing's text says; undefined when zapp package didn't write it.
export function readRelease(text: string): Release | undefined {
  let release: Release | undefined;
  try {
    release = JSON.parse(text);
  } catch {}
  return typeof release?.version === "string" && /^[\d.]+$/.test(release.version) && typeof release.file === "string" ? release : undefined;
}

// The update from the app at `old`, or from nothing, to the one at `app`, for macOS.
export function makeUpdate(app: string, old?: string): Uint8Array {
  const plain = changes(readApp(app), old === undefined ? new Map() : readApp(old));
  const packed = brotliCompressSync(plain, { params: { [constants.BROTLI_PARAM_LGWIN]: constants.BROTLI_MAX_WINDOW_BITS, [constants.BROTLI_PARAM_SIZE_HINT]: plain.length } });
  return Buffer.concat([length(plain), packed]);
}

// The update from the files `before` to `after`, not compressed yet.
export function changes(after: Map<string, AppFile>, before: Map<string, AppFile>): Buffer {
  const same = (path: string) => {
    const [a, b] = [before.get(path), after.get(path)];
    return a !== undefined && b !== undefined && a.mode === b.mode && a.bytes.equals(b.bytes);
  };
  const gone = [...before.keys()].filter((path) => !same(path));
  const made = [...after].filter(([path]) => !same(path));
  const from = Buffer.concat(gone.map((path) => before.get(path)!.bytes));
  const to = Buffer.concat(made.map(([, file]) => file.bytes));

  const { steps, differences, additions } = diff(from, to);
  const header: UpdateHeader = { old: gone, files: made.map(([path, file]) => ({ path, mode: file.mode, size: file.bytes.length })), steps };
  const json = Buffer.from(JSON.stringify(header));
  return Buffer.concat([length(json), json, differences, additions]);
}

// The hash an updated app must have: of each file's path and hash, in the
// order a walk through the folders meets them, names sorted by their bytes.
export function appHash(app: string): string {
  const all = createHash("sha256");
  const walk = (folder: string, prefix: string) => {
    const entries = readdirSync(folder, { withFileTypes: true }).sort((a, b) => Buffer.compare(Buffer.from(a.name), Buffer.from(b.name)));
    for (const entry of entries) {
      const path = join(folder, entry.name);
      if (entry.isDirectory()) walk(path, `${prefix}${entry.name}/`);
      else all.update(`${prefix}${entry.name}\n${sha256(readFileSync(path))}\n`);
    }
  };
  walk(app, "");
  return all.digest("hex");
}

export const sha256 = (bytes: Uint8Array) => createHash("sha256").update(bytes).digest("hex");

// Writes the app a whole update holds to the folder `to`. The update came from
// the network, so it only gets to name files inside that folder.
export function unpackApp(update: Uint8Array, to: string): void {
  const plain = brotliDecompressSync(update.subarray(4));
  let at = 4 + plain.readUInt32LE();
  const { files } = JSON.parse(plain.toString("utf8", 4, at)) as UpdateHeader;
  for (const { path, mode, size } of files) {
    if (path.split("/").some((part) => part === "" || part === "." || part === "..")) throw new BuildError(`the last release names a file outside the app: ${path}`);
    const file = join(to, path);
    mkdirSync(dirname(file), { recursive: true });
    writeFileSync(file, plain.subarray(at, at + size), { mode });
    at += size;
  }
}

function length(bytes: Uint8Array): Buffer {
  const buffer = Buffer.alloc(4);
  buffer.writeUInt32LE(bytes.length);
  return buffer;
}

export type AppFile = { mode: number; bytes: Buffer };

// The app's files by path, with /, sorted. Zapp's apps hold no links.
export function readApp(app: string): Map<string, AppFile> {
  const files = new Map<string, AppFile>();
  for (const entry of readdirSync(app, { recursive: true, withFileTypes: true })) {
    if (entry.isDirectory()) continue;
    const path = join(entry.parentPath, entry.name);
    if (!entry.isFile()) throw new BuildError(`zapp package takes only plain files, and ${path} is a link`);
    files.set(path.slice(app.length + 1).replaceAll(sep, "/"), { mode: statSync(path).mode & 0o777, bytes: readFileSync(path) });
  }
  return new Map([...files].sort(([a], [b]) => (a < b ? -1 : 1)));
}

export function diff(from: Uint8Array, to: Uint8Array): { steps: Step[]; differences: Uint8Array; additions: Uint8Array } {
  const order = suffixes(from);
  const steps: Step[] = [];
  const [differences, additions] = [new Uint8Array(to.length), new Uint8Array(to.length)];
  let [differing, added] = [0, 0];
  let [scan, length, position] = [0, 0, 0];
  let [lastScan, lastPosition, lastOffset] = [0, 0, 0];
  while (scan < to.length) {
    // Find the next place where another part of the old run fits better than going on from here does.
    let score = 0;
    scan += length;
    for (let ahead = scan; scan < to.length; scan++) {
      [position, length] = longest(from, order, to, scan);
      for (; ahead < scan + length; ahead++) if (from[ahead + lastOffset] === to[ahead]) score++;
      if ((length === score && length !== 0) || length > score + 8) break;
      if (from[scan + lastOffset] === to[scan]) score--;
    }
    if (length === score && scan < to.length) continue;

    // Stretch the last match forward and this one back while most bytes agree.
    let forward = 0;
    for (let i = 0, agree = 0, best = 0; lastScan + i < scan && lastPosition + i < from.length; ) {
      if (from[lastPosition + i] === to[lastScan + i]) agree++;
      i++;
      if (agree * 2 - i > best * 2 - forward) [best, forward] = [agree, i];
    }
    let back = 0;
    if (scan < to.length) {
      for (let i = 1, agree = 0, best = 0; scan >= lastScan + i && position >= i; i++) {
        if (from[position - i] === to[scan - i]) agree++;
        if (agree * 2 - i > best * 2 - back) [best, back] = [agree, i];
      }
    }
    const overlap = lastScan + forward - (scan - back);
    if (overlap > 0) {
      let [gain, best, split] = [0, 0, 0];
      for (let i = 0; i < overlap; i++) {
        if (to[lastScan + forward - overlap + i] === from[lastPosition + forward - overlap + i]) gain++;
        if (to[scan - back + i] === from[position - back + i]) gain--;
        if (gain > best) [best, split] = [gain, i + 1];
      }
      forward += split - overlap;
      back -= split;
    }

    for (let i = 0; i < forward; i++) differences[differing++] = to[lastScan + i]! - from[lastPosition + i]!;
    for (let i = lastScan + forward; i < scan - back; i++) additions[added++] = to[i]!;
    steps.push({ add: forward, copy: scan - back - (lastScan + forward), seek: position - back - (lastPosition + forward) });
    [lastScan, lastPosition, lastOffset] = [scan - back, position - back, position - scan];
  }
  return { steps, differences: differences.subarray(0, differing), additions: additions.subarray(0, added) };
}

// Every position of `bytes`, sorted by the bytes from there on: by one byte,
// then by twice as many each round, using the ranks the round before gave.
// shortcut: 16 bytes of memory for each byte of the changed files; sort them
// file by file once an app changes hundreds of megabytes in one release.
function suffixes(bytes: Uint8Array): Int32Array {
  const size = bytes.length;
  const order = new Int32Array(size);
  const next = Int32Array.from(order, (_, i) => i);
  let rank = Int32Array.from(bytes);
  let ranks = new Int32Array(size);
  // Puts next's positions in order, by rank; equal ones stay as they were.
  const sort = (count: number) => {
    const starts = new Int32Array(count + 1);
    for (const each of rank) starts[each + 1]!++;
    for (let i = 1; i <= count; i++) starts[i]! += starts[i - 1]!;
    for (const at of next) order[starts[rank[at]!]!++] = at;
  };
  sort(256);
  for (let width = 1; ; width *= 2) {
    // Order holds for `width` bytes. The second half of twice that: nothing
    // for the last positions, which come first, and order's for the others.
    let filled = 0;
    for (let at = Math.max(0, size - width); at < size; at++) next[filled++] = at;
    for (const at of order) if (at >= width) next[filled++] = at - width;
    sort(Math.max(256, size));
    let count = 0;
    for (let i = 0; i < size; i++) {
      const [last, at] = [order[i - 1]!, order[i]!];
      if (i > 0 && (rank[last] !== rank[at] || rank[last + width] !== rank[at + width])) count++;
      ranks[at] = count;
    }
    [rank, ranks] = [ranks, rank];
    if (count >= size - 1) return order;
  }
}

// Where in `from` the longest match for `to` at `start` is, and its length.
function longest(from: Uint8Array, order: Int32Array, to: Uint8Array, start: number): [position: number, length: number] {
  let [low, high] = [0, order.length];
  const match = (at: number) => {
    let i = 0;
    while (at + i < from.length && start + i < to.length && from[at + i] === to[start + i]) i++;
    return i;
  };
  while (low < high) {
    const middle = (low + high) >> 1;
    const at = order[middle]!;
    const i = match(at);
    if (start + i === to.length || (at + i < from.length && from[at + i]! > to[start + i]!)) high = middle;
    else low = middle + 1;
  }
  let best: [number, number] = [0, 0];
  for (const near of [low - 1, low]) {
    const at = order[near];
    if (at === undefined) continue;
    const length = match(at);
    if (length > best[1]) best = [at, length];
  }
  return best;
}
