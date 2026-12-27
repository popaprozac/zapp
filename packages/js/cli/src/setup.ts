// zapp package on Windows: builds the app with zapp build, signs it with the
// developer's own command, and makes build/<name> <version> Setup.exe. That's
// the app's .exe with the app's folder in it, compressed. Opened, it installs
// the app; packages/zapp/src/windows/setup.h does that, and reads what's packed
// here. WinUI goes in too, unless zapp.json has the app use the PC's.
//
// With app.updates and app.updateKey, build/updates/ gets what to put at that
// address: the setup, which is also the whole app for a copy that updates
// itself, a patch from the release that's there, and a signed listing of both.

import type { KeyObject } from "node:crypto";
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs";
import { basename, join } from "node:path";
import { BuildError, build, run } from "./build.ts";
import type { PackageOptions } from "./package.ts";
import { isSigned, privateKey, signed } from "./key.ts";
import { type AppSettings, SettingsError, readSettings } from "./settings.ts";
import { type AppFile, type Release, appHash, changes, readApp, readRelease, served, sha256 } from "./update.ts";
import { listingName, system } from "./windows.ts";
import { readWinUI } from "./winui.ts";

// The oldest Windows that WinUI runs on.
const oldestWindows = "10.0.17763";

// Returns the setup's path. Logs what build does, and [winui], [sign], [setup]
// and [updates] lines.
export async function packageSetup(folder: string, options: PackageOptions): Promise<string> {
  const log = options.log ?? ((line: string) => console.log(line));
  const { app: settings } = await readSettings(folder);
  if (settings && !settings.version) throw new SettingsError(`zapp.json: "app.version" is missing, and the setup is named for it; set it, like "1.2.0"`);
  const command = options.unsigned ? undefined : process.env.ZAPP_SIGN_COMMAND;
  if (!options.unsigned && !command) {
    throw new BuildError(`set ZAPP_SIGN_COMMAND to the command that signs a file with your certificate, like signtool sign /a /fd SHA256 /tr <timestamp server> /td SHA256; the file's path goes after it. zapp package --unsigned takes none`);
  }
  const line = (text: string) => log(`[sign] ${text}`);
  // Through cmd, as typed there, which takes the outer quotes off.
  const sign = async (file: string) => {
    if (command) await run("ZAPP_SIGN_COMMAND", "cmd", ["/d", "/s", "/c", `"${command} "${file}""`], folder, line, { windowsVerbatimArguments: true });
  };

  // Both checked before the build, which takes a while.
  const key = settings?.updates && settings.updateKey ? privateKey(settings) : undefined;
  const last = key && (await lastRelease(settings!, key));
  if (settings?.updates && !key) log(`[updates] zapp.json has no app.updateKey, so there are no update files for Windows; zapp update-key makes one`);

  const winui = settings?.windows?.winui === "shared" ? undefined : await readWinUI(log);
  const app = await build(folder, { ...options, winui, updates: key !== undefined });
  const exe = `${basename(app)}.exe`;
  const setup = join(folder, "build", `${basename(app)} ${settings?.version} Setup.exe`);
  const updates = join(folder, "build", "updates");
  rmSync(setup, { force: true });
  rmSync(updates, { recursive: true, force: true });
  // The setup and the updates get their places in build/ only once they're finished.
  const work = mkdtempSync(join(folder, "build", ".package-"));
  try {
    const made = join(work, "setup.exe");
    copyFileSync(join(app, exe), made); // before it's signed: a signature covers what's in the file
    await sign(join(app, exe));
    const powershell = (does: "Make" | "Open") => run("PowerShell", "powershell", ["-NoProfile", "-NonInteractive", "-Command", script(does)], work, (text) => log(`[setup] ${text}`));
    writeFileSync(join(work, "files"), packFiles(app, exe));
    let patch: Buffer | undefined;
    if (last && last.release.version !== settings!.version) {
      writeFileSync(join(work, "last.exe"), last.whole);
      await powershell("Open");
      patch = patchFrom(readFiles(readFileSync(join(work, "last"))), readApp(app));
      if (patch) writeFileSync(join(work, "patch"), patch);
    }
    await powershell("Make");
    await sign(made);
    if (key) {
      const files = join(work, "updates");
      mkdirSync(files);
      const name = basename(app).replace(/[^A-Za-z0-9._-]+/g, "-"); // it goes in a URL
      const add = (from: string, file: string) => {
        const bytes = readFileSync(join(work, from));
        writeFileSync(join(files, file), bytes);
        log(`[updates] ${file}, ${Math.ceil(bytes.length / 1024)} KB`);
        return { file, size: bytes.length, sha256: sha256(bytes) };
      };
      const version = settings!.version!;
      const release: Release = { for: `${settings!.id}/${listingName}`, version, minimumSystem: oldestWindows, app: appHash(app), exe, ...add("setup.exe", `${name}-${version}-${system}-Setup.exe`) };
      const smaller = patch && statSync(join(work, "patch.update")).size < release.size!;
      if (smaller) release.patch = { version: last!.release.version, ...add("patch.update", `${name}-${last!.release.version}-to-${version}-${system}.update`) };
      else if (!last) log("[updates] app.updates has no release for this kind of PC yet, so there's no patch");
      else if (last.release.version === version) log(`[updates] app.updates already has ${version}: raise app.version, or no copy of the app will update`);
      else log("[updates] too much changed for a patch, so each copy gets the whole app");
      const text = JSON.stringify(release);
      writeFileSync(join(files, listingName), `${JSON.stringify({ release: text, signature: signed(text, key) }, null, 2)}\n`);
      renameSync(files, updates);
    }
    renameSync(made, setup);
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
  return setup;
}

// What app.updates serves now for this kind of PC, and its setup; undefined
// before the first release.
async function lastRelease(app: AppSettings, key: KeyObject): Promise<{ release: Release; whole: Uint8Array } | undefined> {
  const listing = await served(app.updates!, listingName);
  if (!listing) return undefined;
  let text: unknown, signature: unknown;
  try {
    ({ release: text, signature } = JSON.parse(Buffer.from(listing).toString()));
  } catch {}
  const release = typeof text === "string" && typeof signature === "string" && isSigned(text, signature, key) ? readRelease(text) : undefined;
  if (!release) throw new BuildError(`app.updates, ${app.updates}, serves an ${listingName} that wasn't signed with this app's key; delete it there if the key is a new one`);
  const whole = await served(app.updates!, release.file);
  if (!whole || sha256(whole) !== release.sha256) throw new BuildError(`app.updates, ${app.updates}, has an ${listingName} but not its ${release.file}, or another file by that name`);
  return { release, whole };
}

// The changes from one version's files to the next. Undefined when they're many,
// which takes 16 bytes of memory for each one here, and makes a patch about as
// big as the setup.
function patchFrom(before: Map<string, AppFile>, now: Map<string, AppFile>): Buffer | undefined {
  const after = new Map([...now].map(([path, { bytes }]) => [path, { mode: 0, bytes }])); // Windows has no modes
  let changed = 0;
  for (const [path, { bytes }] of before) if (!after.get(path)?.bytes.equals(bytes)) changed += bytes.length;
  return changed > 32 << 20 ? undefined : changes(after, before);
}

// The app's files as setup.h reads them, one after another: the length of each
// one's path and of its data, then both. The app's .exe is first.
export function packFiles(app: string, exe: string): Buffer {
  const files = readApp(app);
  const parts: Buffer[] = [];
  for (const path of [exe, ...[...files.keys()].filter((path) => path !== exe)]) {
    const [name, { bytes }] = [Buffer.from(path), files.get(path)!];
    const lengths = Buffer.alloc(8);
    lengths.writeUInt32LE(name.length);
    lengths.writeUInt32LE(bytes.length, 4);
    parts.push(lengths, name, bytes);
  }
  return Buffer.concat(parts);
}

// Reads packFiles' files back.
function readFiles(packed: Buffer): Map<string, AppFile> {
  const files = new Map<string, AppFile>();
  for (let at = 0; at < packed.length; ) {
    const [name, size] = [packed.readUInt32LE(at), packed.readUInt32LE(at + 4)];
    const data = at + 8 + name;
    files.set(packed.toString("utf8", at + 8, data), { mode: 0, bytes: packed.subarray(data, data + size) });
    at = data + size;
  }
  return files;
}

// With Windows' own compressor (5 is LZMS) and its calls for an .exe's
// resources, in the folder it runs in. Make compresses `files` and puts it in
// `setup.exe`, and compresses `patch`, if there is one, as `patch.update`. Open
// takes what's in the setup `last.exe` out again, as `last`.
const script = (does: "Make" | "Open") => `$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
public static class Setup {
  [DllImport("cabinet.dll", SetLastError = true)] static extern bool CreateCompressor(uint algorithm, IntPtr routines, out IntPtr with);
  [DllImport("cabinet.dll", SetLastError = true)] static extern bool SetCompressorInformation(IntPtr with, int what, ref uint value, UIntPtr size);
  [DllImport("cabinet.dll", SetLastError = true)] static extern bool Compress(IntPtr with, byte[] data, UIntPtr size, byte[] to, UIntPtr room, out UIntPtr used);
  [DllImport("cabinet.dll", SetLastError = true)] static extern bool CreateDecompressor(uint algorithm, IntPtr routines, out IntPtr with);
  [DllImport("cabinet.dll", SetLastError = true)] static extern bool Decompress(IntPtr with, byte[] data, UIntPtr size, byte[] to, UIntPtr room, out UIntPtr used);
  [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern IntPtr LoadLibraryEx(string file, IntPtr none, uint how);
  [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern IntPtr FindResource(IntPtr file, IntPtr name, string type);
  [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr LoadResource(IntPtr file, IntPtr found);
  [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr LockResource(IntPtr loaded);
  [DllImport("kernel32.dll", SetLastError = true)] static extern uint SizeofResource(IntPtr file, IntPtr found);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool FreeLibrary(IntPtr file);
  [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern IntPtr BeginUpdateResource(string file, bool deleteAll);
  [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool UpdateResource(IntPtr file, string type, IntPtr name, ushort language, byte[] data, uint size);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool EndUpdateResource(IntPtr file, bool discard);
  static void Check(bool worked) { if (!worked) throw new Win32Exception(); }
  static byte[] Pack(string file) {
    byte[] data = File.ReadAllBytes(file);
    IntPtr with;
    UIntPtr size;
    Check(CreateCompressor(5, IntPtr.Zero, out with));
    uint block = 64 << 20; // how much it looks at together: with less, WinUI takes a quarter more
    Check(SetCompressorInformation(with, 1, ref block, (UIntPtr)4));
    Compress(with, data, (UIntPtr)data.Length, null, UIntPtr.Zero, out size); // fails, and says how much room it takes
    byte[] packed = new byte[(int)size];
    Check(Compress(with, data, (UIntPtr)data.Length, packed, size, out size));
    Array.Resize(ref packed, (int)size);
    return packed;
  }
  public static void Make(string folder) {
    string patch = Path.Combine(folder, "patch");
    if (File.Exists(patch)) File.WriteAllBytes(patch + ".update", Pack(patch));
    byte[] packed = Pack(Path.Combine(folder, "files"));
    IntPtr file = BeginUpdateResource(Path.Combine(folder, "setup.exe"), false);
    Check(file != IntPtr.Zero);
    Check(UpdateResource(file, "ZAPPSETUP", (IntPtr)1, 0, packed, (uint)packed.Length));
    Check(EndUpdateResource(file, false));
  }
  public static void Open(string folder) {
    IntPtr file = LoadLibraryEx(Path.Combine(folder, "last.exe"), IntPtr.Zero, 2); // its data only: none of it runs
    Check(file != IntPtr.Zero);
    IntPtr found = FindResource(file, (IntPtr)1, "ZAPPSETUP");
    Check(found != IntPtr.Zero);
    byte[] packed = new byte[SizeofResource(file, found)];
    Marshal.Copy(LockResource(LoadResource(file, found)), packed, 0, packed.Length);
    FreeLibrary(file);
    IntPtr with;
    UIntPtr size;
    Check(CreateDecompressor(5, IntPtr.Zero, out with));
    Decompress(with, packed, (UIntPtr)packed.Length, null, UIntPtr.Zero, out size); // as in Pack
    byte[] data = new byte[(int)size];
    Check(Decompress(with, packed, (UIntPtr)packed.Length, data, size, out size));
    File.WriteAllBytes(Path.Combine(folder, "last"), data);
  }
}
'@
[Setup]::${does}((Get-Location).ProviderPath)`;
