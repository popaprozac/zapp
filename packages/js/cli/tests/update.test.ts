// The update format, read back the way packages/zapp's patch.zs does.
import { afterEach, expect, test } from "bun:test";
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { brotliCompressSync, brotliDecompressSync } from "node:zlib";
import { type UpdateHeader, diff, makeUpdate, unpackApp } from "../src/update.ts";

let folder = "";
afterEach(() => {
  if (folder) rmSync(folder, { recursive: true });
  folder = "";
});

type Files = Record<string, { bytes: Uint8Array; mode?: number }>;

function write(name: string, files: Files): string {
  folder ||= mkdtempSync(join(tmpdir(), "zapp-update-"));
  for (const [path, { bytes, mode }] of Object.entries(files)) {
    const file = join(folder, name, path);
    mkdirSync(dirname(file), { recursive: true });
    writeFileSync(file, bytes);
    chmodSync(file, mode ?? 0o644);
  }
  return join(folder, name);
}

const read = (app: string) =>
  Object.fromEntries(
    readdirSync(app, { recursive: true, withFileTypes: true })
      .filter((entry) => entry.isFile())
      .map((entry) => join(entry.parentPath, entry.name))
      .sort()
      .map((path) => [path.slice(app.length + 1), { mode: statSync(path).mode & 0o777, bytes: readFileSync(path).toString("base64") }]),
  );

function header(update: Uint8Array): UpdateHeader {
  const plain = brotliDecompressSync(update.subarray(4));
  expect(plain.length).toBe(Buffer.from(update).readUInt32LE());
  return JSON.parse(plain.toString("utf8", 4, 4 + plain.readUInt32LE()));
}

function patched(from: Uint8Array, { steps, differences, additions }: ReturnType<typeof diff>): Uint8Array {
  const made: number[] = [];
  let [at, differing, added] = [0, 0, 0];
  for (const { add, copy, seek } of steps) {
    for (let i = 0; i < add; i++) made.push((from[at + i]! + differences[differing++]!) & 255);
    for (let i = 0; i < copy; i++) made.push(additions[added++]!);
    at += add + seek;
  }
  return Uint8Array.from(made);
}

// The same bytes each run.
function noise(length: number, seed: number): Uint8Array {
  return Uint8Array.from({ length }, () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) >> 16);
}

test("a patch's steps make the new bytes from the old ones", () => {
  const old = noise(4000, 1);
  const moved = Uint8Array.from([...old.subarray(2000), ...noise(50, 2), ...old.subarray(0, 2000)]);
  const nudged = old.map((byte, i) => (i % 40 === 0 ? byte + 1 : byte));
  const repeated = new Uint8Array(3000).fill(7);
  const empty = new Uint8Array();
  for (const [from, to] of [[old, old], [old, moved], [old, nudged], [old, old.subarray(100, 900)], [old, empty], [empty, old], [empty, empty], [repeated, repeated.subarray(1)], [repeated, old]] as const) {
    expect(patched(from, diff(from, to))).toEqual(Uint8Array.from(to));
  }
  // What moved or was nudged comes from the old bytes.
  expect(diff(old, moved).additions.length).toBeLessThan(100);
  expect(diff(old, nudged).additions.length).toBe(0);
});

test("a whole update holds every file, and a patch only what changed", () => {
  const program = noise(5000, 3);
  const old = write("1.app", {
    "Contents/MacOS/notes": { bytes: program, mode: 0o755 },
    "Contents/Info.plist": { bytes: Buffer.from("version 1") },
    "Contents/Resources/same.txt": { bytes: Buffer.from("same") },
    "Contents/Resources/gone.txt": { bytes: Buffer.from("gone") },
  });
  const now = write("2.app", {
    "Contents/MacOS/notes": { bytes: program.map((byte, i) => (i === 9 ? byte + 1 : byte)), mode: 0o755 },
    "Contents/Info.plist": { bytes: Buffer.from("version 2") },
    "Contents/Resources/same.txt": { bytes: Buffer.from("same") },
    "Contents/Resources/page é.html": { bytes: Buffer.from("new") },
  });
  const whole = makeUpdate(now);
  unpackApp(whole, join(folder, "unpacked.app"));
  expect(read(join(folder, "unpacked.app"))).toEqual(read(now));

  const patch = makeUpdate(now, old);
  expect(header(patch).old).toEqual(["Contents/Info.plist", "Contents/MacOS/notes", "Contents/Resources/gone.txt"]);
  expect(header(patch).files).toEqual([
    { path: "Contents/Info.plist", mode: 0o644, size: 9 },
    { path: "Contents/MacOS/notes", mode: 0o755, size: 5000 },
    { path: "Contents/Resources/page é.html", mode: 0o644, size: 3 },
  ]);
  expect(patch.length).toBeLessThan(whole.length / 10);
});

test("an app with a link in it, or an update that names a file outside the app, is refused", () => {
  const app = write("linked.app", { "Contents/a": { bytes: Buffer.from("a") } });
  symlinkSync("a", join(app, "Contents", "b"));
  expect(() => makeUpdate(app)).toThrow(`${join(app, "Contents", "b")} is a link`);
  for (const path of ["../out", "/out", "a/../../out", ""]) {
    const json = Buffer.from(JSON.stringify({ old: [], files: [{ path, mode: 0o644, size: 0 }], steps: [] }));
    const length = Buffer.alloc(4);
    length.writeUInt32LE(json.length);
    const update = Buffer.concat([Buffer.alloc(4), brotliCompressSync(Buffer.concat([length, json]))]);
    expect(() => unpackApp(update, join(folder, "unpacked.app"))).toThrow("outside the app");
  }
});

// packages/zapp's updates.test.zs applies these to the same apps.
test("makes the updates that packages/zapp's tests apply", () => {
  const at = join(import.meta.dir, "../../../zapp/tests/update");
  const parts = (update: Uint8Array) => {
    const plain = brotliDecompressSync(update.subarray(4));
    const { files, ...rest } = header(update);
    // A checkout sets its own modes.
    return { ...rest, files: files.map(({ path, size }) => ({ path, size })), bytes: plain.subarray(4 + plain.readUInt32LE()).toString("base64") };
  };
  const saved = (name: string) => parts(readFileSync(join(at, name)));
  expect(parts(makeUpdate(join(at, "2.app"), join(at, "1.app")))).toEqual(saved("patch.update"));
  expect(parts(makeUpdate(join(at, "2.app")))).toEqual(saved("whole.update"));
});
