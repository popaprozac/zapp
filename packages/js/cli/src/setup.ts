// zapp package on Windows: builds the app with zapp build, signs it with the
// developer's own command, and makes build/<name> <version> Setup.exe. That's
// the app's .exe with the app's folder in it, compressed. Opened, it installs
// the app; packages/zapp/src/windows/setup.h does that, and reads what's packed
// here. WinUI goes in too, unless zapp.json has the app use the PC's.

import { copyFileSync, mkdtempSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { basename, join } from "node:path";
import { BuildError, build, run } from "./build.ts";
import type { PackageOptions } from "./package.ts";
import { SettingsError, readSettings } from "./settings.ts";
import { readApp } from "./update.ts";
import { readWinUI } from "./winui.ts";

// Returns the setup's path. Logs what build does, and [winui], [sign] and
// [setup] lines.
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

  const winui = settings?.windows?.winui === "shared" ? undefined : await readWinUI(log);
  const app = await build(folder, { ...options, winui });
  const exe = `${basename(app)}.exe`;
  const setup = join(folder, "build", `${basename(app)} ${settings?.version} Setup.exe`);
  rmSync(setup, { force: true });
  // The setup gets its place in build/ only once it's finished.
  const work = mkdtempSync(join(folder, "build", ".package-"));
  try {
    const made = join(work, "setup.exe");
    copyFileSync(join(app, exe), made); // before it's signed: a signature covers what's in the file
    await sign(join(app, exe));
    writeFileSync(join(work, "files"), packFiles(app, exe));
    await run("PowerShell", "powershell", ["-NoProfile", "-NonInteractive", "-Command", script], work, (text) => log(`[setup] ${text}`));
    await sign(made);
    renameSync(made, setup);
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
  return setup;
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

// Compresses `files` and puts it in `setup.exe`, both in the folder it runs in,
// with Windows' own compressor (5 is LZMS) and its calls for an .exe's resources.
const script = `$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
public static class Setup {
  [DllImport("cabinet.dll", SetLastError = true)] static extern bool CreateCompressor(uint algorithm, IntPtr routines, out IntPtr with);
  [DllImport("cabinet.dll", SetLastError = true)] static extern bool SetCompressorInformation(IntPtr with, int what, ref uint value, UIntPtr size);
  [DllImport("cabinet.dll", SetLastError = true)] static extern bool Compress(IntPtr with, byte[] data, UIntPtr size, byte[] to, UIntPtr room, out UIntPtr used);
  [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern IntPtr BeginUpdateResource(string file, bool deleteAll);
  [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool UpdateResource(IntPtr file, string type, IntPtr name, ushort language, byte[] data, uint size);
  [DllImport("kernel32.dll", SetLastError = true)] static extern bool EndUpdateResource(IntPtr file, bool discard);
  static void Check(bool worked) { if (!worked) throw new Win32Exception(); }
  public static void Make(string folder) {
    byte[] data = File.ReadAllBytes(Path.Combine(folder, "files"));
    IntPtr with;
    UIntPtr size;
    Check(CreateCompressor(5, IntPtr.Zero, out with));
    uint block = 64 << 20; // how much it looks at together: with less, WinUI takes a quarter more
    Check(SetCompressorInformation(with, 1, ref block, (UIntPtr)4));
    Compress(with, data, (UIntPtr)data.Length, null, UIntPtr.Zero, out size); // fails, and says how much room it takes
    byte[] packed = new byte[(int)size];
    Check(Compress(with, data, (UIntPtr)data.Length, packed, size, out size));
    IntPtr file = BeginUpdateResource(Path.Combine(folder, "setup.exe"), false);
    Check(file != IntPtr.Zero);
    Check(UpdateResource(file, "ZAPPSETUP", (IntPtr)1, 0, packed, (uint)size));
    Check(EndUpdateResource(file, false));
  }
}
'@
[Setup]::Make((Get-Location).ProviderPath)`;
