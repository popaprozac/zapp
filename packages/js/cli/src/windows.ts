// The Windows half of zapp build and zapp dev: the resources in the app's
// .exe, which hold its name, version, id, icon and manifest. z builds for the
// PC it runs on, with llvm-mingw's clang; windres, from the same toolchain,
// compiles the resources.

import { createHash } from "node:crypto";
import { copyFileSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { BuildError, iconSource, run } from "./build.ts";
import type { AppSettings } from "./settings.ts";

export type WindowsApp = Pick<AppSettings, "id" | "version" | "description" | "author" | "homepage" | "copyright" | "icon" | "urlSchemes" | "fileTypes" | "updates" | "updateKey" | "windows"> & { name: string };

// What an update for this kind of PC is named after, and its listing, which has
// one per kind: zapp package builds for the PC it runs on.
export const system = `windows-${process.arch}`;
export const listingName = `update-${system}.json`;

// What `z build` takes after the folder to put the app's resources in the .exe
// and open no console window with it. Makes them in build/.windows; an icon
// that can't be made throws a BuildError. `files` is what the manifest says about
// the files beside the .exe.
export async function linkArguments(folder: string, app: WindowsApp, log: (line: string) => void, files = ""): Promise<string[]> {
  const made = join(folder, "build", ".windows");
  rmSync(made, { recursive: true, force: true });
  mkdirSync(made, { recursive: true });
  const hash = createHash("sha256");
  const write = (name: string, contents: string | Buffer) => {
    hash.update(contents);
    writeFileSync(join(made, name), contents);
  };
  if (app.icon !== undefined) write("app.ico", await makeIco(folder, app.icon, made, log));
  write("app.manifest", manifest(files));
  write("app.rc", resourceScript(app));
  // Named for what's in it: z reuses its last build when its arguments and the
  // code are the same, and doesn't look in a file that's only linked.
  const resources = join(made, `app-${hash.digest("hex").slice(0, 16)}.res.o`);
  await run("windres", "windres", ["-c", "65001", "app.rc", "-O", "coff", "-o", resources], made, (line) => log(`[icon] ${line}`));
  // Straight to the linker: z compiles every file it names itself as C.
  return ["--", "-Xlinker", resources, "-Wl,--subsystem,windows"];
}

// Puts Microsoft's WebView2Loader.dll, which an app's pages start with, beside
// the .exe, and its license, which has whoever ships it keep the text.
// shortcut: an app without a page has them too, 0.2 MB; leave them out there once
// the build can tell.
export function addLoader(app: string): void {
  const from = join(import.meta.dir, "..", "webview2");
  copyFileSync(join(from, process.arch, "WebView2Loader.dll"), join(app, "WebView2Loader.dll"));   // z builds for the PC it runs on
  copyFileSync(join(from, "WebView2-LICENSE.txt"), join(app, "WebView2-LICENSE.txt"));
}

// The .exe's file name, without the characters Windows keeps for itself. The
// app shows the whole name, from its resources.
export function exeName(name: string): string {
  return `${name.replace(/[<>:"/\\|?*]/g, "-").replace(/[. ]+$/, "")}.exe`;
}

// Common controls 6, which message dialogs need; that the app runs as the user,
// or Windows asks for an administrator when the file's name has "Setup" in it;
// and Windows 10, without which Windows leaves out what older versions didn't
// have.
const manifest = (files: string) => `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <dependency><dependentAssembly><assemblyIdentity type="win32" name="Microsoft.Windows.Common-Controls" version="6.0.0.0" processorArchitecture="*" publicKeyToken="6595b64144ccf1df" language="*"/></dependentAssembly></dependency>
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v3"><security><requestedPrivileges><requestedExecutionLevel level="asInvoker" uiAccess="false"/></requestedPrivileges></security></trustInfo>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1"><application><supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}"/></application></compatibility>
${files}</assembly>
`;

// Text 1 is the app's id, 2 its name and 3 its URL schemes, which the app reads
// back (system.h and opened.h in packages/zapp/src/windows). An app that updates
// itself has the listing's address in 4 and its key in 5, and one without WinUI
// has a 6. 7 to 10 are its author, description, homepage and copyright. Each of
// its file types is a text from 100 on, like "note|Note", with a * first for its
// own format. Explorer shows the version block, and the Task Manager its
// FileDescription as the app's name.
export function resourceScript(app: WindowsApp): string {
  const text = (value: string) => `"${value.replace(/\\/g, "\\\\").replace(/"/g, '""')}"`;
  const version = app.version ? `${app.version.replaceAll(".", ",")},0` : "0,0,0,0";
  const values = [["FileDescription", app.name], ["ProductName", app.name], ...(app.version ? [["FileVersion", app.version], ["ProductVersion", app.version]] : []), ["CompanyName", app.author], ["Comments", app.description], ["LegalCopyright", app.copyright]].filter(([, value]) => value !== undefined);
  const facts = [app.author, app.description, app.homepage, app.copyright];
  return `1 24 "app.manifest"
${app.icon === undefined ? "" : '1 ICON "app.ico"\n'}1 VERSIONINFO
FILEVERSION ${version}
PRODUCTVERSION ${version}
BEGIN
  BLOCK "StringFileInfo"
  BEGIN
    BLOCK "040904B0"
    BEGIN
${values.map(([name, value]) => `      VALUE "${name}", ${text(value!)}\n`).join("")}    END
  END
  BLOCK "VarFileInfo"
  BEGIN
    VALUE "Translation", 0x409, 1200
  END
END
STRINGTABLE
BEGIN
  1, ${text(app.id)}
  2, ${text(app.name)}
${app.urlSchemes?.length ? `  3, ${text(app.urlSchemes.join(" "))}\n` : ""}${app.updates && app.updateKey ? `  4, ${text(`${app.updates}/${listingName}`)}\n  5, ${text(app.updateKey)}\n` : ""}${app.windows?.winui === "none" ? '  6, "none"\n' : ""}${facts.map((fact, index) => (fact === undefined ? "" : `  ${7 + index}, ${text(fact)}\n`)).join("")}${(app.fileTypes ?? []).map((type, index) => `  ${100 + index}, ${text(`${type.own ? "*" : ""}${type.extensions.join(" ")}|${type.name}`)}\n`).join("")}END
`;
}

// An .ico of the .png at the sizes Windows shows at common display scales.
async function makeIco(folder: string, icon: string, made: string, log: (line: string) => void): Promise<Buffer> {
  const source = iconSource(folder, icon);
  const sizes = [16, 20, 24, 32, 40, 48, 64, 256];
  const quoted = (path: string) => `'${path.replaceAll("'", "''")}'`;
  const script = `$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$from = [Drawing.Image]::FromFile(${quoted(source)})
foreach ($size in ${sizes.join(",")}) {
  $to = New-Object Drawing.Bitmap $size, $size
  $draw = [Drawing.Graphics]::FromImage($to)
  $draw.InterpolationMode = 'HighQualityBicubic'
  $draw.PixelOffsetMode = 'HighQuality'
  $draw.DrawImage($from, 0, 0, $size, $size)
  $to.Save((Join-Path ${quoted(made)} ([string]$size + '.png')))
}`;
  await run("PowerShell", "powershell", ["-NoProfile", "-NonInteractive", "-Command", script], folder, (line) => log(`[icon] ${line}`));
  return ico(sizes.map((size) => ({ size, png: readFileSync(join(made, `${size}.png`)) })));
}

// An .ico file: a list of its images, then the images, as the PNGs they are.
export function ico(images: { size: number; png: Uint8Array }[]): Buffer {
  const list = Buffer.alloc(6 + images.length * 16);
  list.writeUInt16LE(1, 2); // icons, not cursors
  list.writeUInt16LE(images.length, 4);
  let offset = list.length;
  images.forEach(({ size, png }, index) => {
    const at = 6 + index * 16;
    list[at] = list[at + 1] = size % 256; // 0 is 256
    list.writeUInt16LE(1, at + 4);
    list.writeUInt16LE(32, at + 6); // bits a pixel
    list.writeUInt32LE(png.length, at + 8);
    list.writeUInt32LE(offset, at + 12);
    offset += png.length;
  });
  return Buffer.concat([list, ...images.map(({ png }) => png)]);
}

// shortcut: z.json names one platform, and Zapp's apps name macOS for its
// oldest version; drop this once z takes that version per platform, so one
// z.json builds on all of them.
export function checkTarget(folder: string, manifest: { target?: { platform?: unknown } }, on: "win32" | "linux"): void {
  const platform = manifest.target?.platform;
  const [own, name] = on === "win32" ? ["windows", "Windows"] : ["linux", "Linux"];
  if (platform !== undefined && platform !== own) {
    throw new BuildError(`${join(folder, "z.json")} builds for ${JSON.stringify(platform)} only; take "platform" and "minimumVersion" out of its "target" to build on ${name}`);
  }
}
