// zapp build: builds the pages with build.command, compiles .zx files with zx,
// and builds the app with `z build --release`, with the files in build.embed
// inside it (see embed.ts), while it writes the page's types (zapp.gen.d.ts).
// Then it makes the app for the system it runs on. On macOS, in an app bundle,
// build/<name>.app: the executable in Contents/MacOS, each build.resources folder
// and the icon in Contents/Resources, and an Info.plist. Signed ad hoc, so the
// signature seals Resources. On Windows, in a folder, build/<name>: <name>.exe,
// with the icon in it, and each build.resources folder beside it. On
// Linux the same, in build/linux/<name>, as build/<name> can be z's own
// executable there, with the app's id, icon and .desktop file (see linux.ts).

import { type SpawnOptions, spawn } from "node:child_process";
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, join, relative, resolve } from "node:path";
import { createInterface } from "node:readline";
import { ZxError, generate, sourceLocations } from "../../zx/src/zx.ts";
import { writeEmbedded } from "./embed.ts";
import { desktopEntry, writeFacts } from "./linux.ts";
import { type AppSettings, type FileType, SettingsError, readManifest, readSettings } from "./settings.ts";
import { logTypes } from "./types.ts";
import { addLoader, checkTarget, exeName, linkArguments } from "./windows.ts";
import type { WinUI } from "./winui.ts";

export class BuildError extends Error {}

export type BuildOptions = {
  log?: (line: string) => void; // each output line, labeled [build], [zx], [z], [types], [icon], or [sign]
  updates?: boolean; // the app looks for updates at app.updates; not one that couldn't tell whether they're its developer's
  winui?: WinUI; // goes beside the .exe, which then doesn't need the PC's
  platform?: NodeJS.Platform; // the system to build as; tests pass the other one
};

// Returns the path of the app bundle, or of the app's folder on Windows and Linux.
export async function build(folder: string, options: BuildOptions = {}): Promise<string> {
  const log = options.log ?? ((line: string) => console.log(line));
  const platform = options.platform ?? process.platform;
  const windows = platform === "win32";
  const linux = platform === "linux";
  if (!windows && !linux && platform !== "darwin") throw new BuildError("zapp build makes macOS, Windows and Linux apps");
  const settings = await readSettings(folder);
  if (settings.app === undefined) {
    throw new SettingsError(`zapp.json: "app.id" must be a bundle identifier like "com.example.notes"`);
  }
  if (windows || linux) checkTarget(folder, await readManifest(folder), platform);
  const target = await readTarget(folder);
  const name = settings.app.name ?? target.name;

  const command = settings.build?.command;
  if (command) await run("the build command", ...shell(command), folder, (line) => log(`[build] ${line}`));
  const markup = await zx(folder, log);
  const link = windows ? await linkArguments(folder, { ...settings.app, name, updates: options.updates ? settings.app.updates : undefined }, log, options.winui?.manifest) : [];
  const embedded = writeEmbedded(folder, settings.build?.embed ?? {}, platform);
  if (embedded) link.push(...(link.length ? [] : ["--"]), embedded);
  await Promise.all([
    run("z build", "z", ["build", folder, "--release", ...link], folder, (line) => log(`[z] ${sourceLocations(line, markup, folder)}`)),
    logTypes(folder, log),
  ]);
  const executable = join(folder, "build", windows ? `${target.name}.exe` : target.name);
  if (!existsSync(executable)) throw new BuildError(`z build made no ${executable}`);

  const app = join(folder, "build", linux ? join("linux", name) : windows ? exeName(name).slice(0, -4) : `${name}.app`);
  const contents = join(app, "Contents");
  const resources = windows || linux ? app : join(contents, "Resources");
  rmSync(app, { recursive: true, force: true });
  mkdirSync(resources, { recursive: true });
  if (!windows && !linux) mkdirSync(join(contents, "MacOS"));
  cpSync(executable, linux ? join(app, name) : windows ? join(app, exeName(name)) : join(contents, "MacOS", target.name));
  if (windows) addLoader(app);
  if (options.winui) cpSync(options.winui.files, app, { recursive: true });
  for (const [to, from] of Object.entries(settings.build?.resources ?? {})) {
    const source = join(folder, from);
    if (!existsSync(source)) throw new BuildError(`build.resources: ${from} doesn't exist; did the build command make it?`);
    if (linux && to.split("/")[0] === name) throw new BuildError(`build.resources: ${to} has the name of the app's executable, which is beside it; change one of them`);
    cpSync(source, join(resources, to), { recursive: true });
  }
  if (windows) return app;
  if (linux) {
    const { id, icon, urlSchemes, fileTypes } = settings.app;
    const inside = (file: string) => join(resolve(app), file);
    if (icon !== undefined) cpSync(iconSource(folder, icon), inside(`${id}.png`));
    writeFacts(app, settings.app);
    writeFileSync(inside(`${id}.desktop`), desktopEntry({ id, name, program: inside(name), icon: icon && inside(`${id}.png`), urlSchemes, fileTypes }));
    return app;
  }
  const icon = await makeIcon(folder, settings.app, target, resources, log);
  writeFileSync(join(contents, "Info.plist"), infoPlist({ ...settings.app, updates: options.updates ? settings.app.updates : undefined, executable: target.name, name, minimumVersion: target.minimumVersion, icon }));
  await run("codesign", "codesign", ["--force", "--sign", "-", app], folder, (line) => log(`[sign] ${line}`));
  return app;
}

// Each generated .zs and its .zx.
async function zx(folder: string, log: (line: string) => void): Promise<Map<string, string>> {
  try {
    const { files, written } = await generate(folder);
    for (const file of written) log(`[zx] wrote ${relative(folder, file)}`);
    return files;
  } catch (error) {
    if (error instanceof ZxError) throw new BuildError(error.message);
    throw error;
  }
}

export type Target = { name: string; minimumVersion?: string };

export async function readTarget(folder: string): Promise<Target> {
  const manifest = (await readManifest(folder)) as { target?: Record<string, unknown> };
  const { name, minimumVersion } = manifest.target ?? {};
  if (typeof name !== "string") throw new SettingsError(`zapp builds z.json's target, and ${folder}/z.json has no "target.name"`);
  return typeof minimumVersion === "string" ? { name, minimumVersion } : { name };
}

// The icon's names in Info.plist: `file` is an .icns, and `layered` the one in
// Assets.car that macOS 26 and later draw instead.
export type Icon = { file: string; layered?: string };

// Makes the app's icon in the folder `to`, if zapp.json has one: AppIcon.icns
// from a .png, or Assets.car and an .icns for older macOS from a .icon, which
// only Xcode's actool reads.
export async function makeIcon(folder: string, app: AppSettings, target: Target, to: string, log: (line: string) => void): Promise<Icon | undefined> {
  const icon = app.macos?.icon ?? app.icon;
  if (icon === undefined) return undefined;
  const line = (text: string) => log(`[icon] ${text}`);

  if (icon.endsWith(".icon")) {
    const source = resolve(folder, icon);
    if (!existsSync(source)) throw new BuildError(missingIcon(icon));
    const name = basename(icon, ".icon");
    const args = ["--compile", to, "--platform", "macosx", "--minimum-deployment-target", target.minimumVersion ?? "14.0", "--app-icon", name];
    const errors: string[] = [];
    try {
      await run("actool", "xcrun", ["actool", source, ...args, "--output-partial-info-plist", "/dev/null", "--output-format", "human-readable-text"], folder, (text) => errors.push(text));
    } catch (error) {
      errors.forEach(line);
      throw new BuildError(`couldn't make the icon from ${icon}, which takes Xcode 26 or later: ${(error as Error).message}`);
    }
    // An older actool may not know .icon files, and say nothing.
    if (!existsSync(join(to, "Assets.car")) || !existsSync(join(to, `${name}.icns`))) {
      throw new BuildError(`Xcode's actool made no icon from ${icon}, which takes Xcode 26 or later`);
    }
    return { file: name, layered: name };
  }

  const source = iconSource(folder, icon);
  const work = mkdtempSync(join(tmpdir(), "zapp-icon-"));
  try {
    const set = join(work, "AppIcon.iconset");
    mkdirSync(set);
    const scaled = (pixels: number, name: string) =>
      run("sips", "sips", ["-z", `${pixels}`, `${pixels}`, source, "--out", join(set, name)], folder, () => {});
    // No 16 or 32: macOS 26 and later shrink those onto a gray tile, and scale
    // the larger ones well.
    await Promise.all(
      [128, 256, 512].flatMap((points) => [
        scaled(points, `icon_${points}x${points}.png`),
        scaled(points * 2, `icon_${points}x${points}@2x.png`),
      ]),
    );
    await run("iconutil", "iconutil", ["--convert", "icns", "--output", join(to, "AppIcon.icns"), set], folder, line);
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
  return { file: "AppIcon" };
}

// The path of the .png an icon is made from, once it's known to be big enough.
export function iconSource(folder: string, icon: string): string {
  const source = resolve(folder, icon);
  if (!existsSync(source)) throw new BuildError(missingIcon(icon));
  const size = pngSize(readFileSync(source));
  if (!size || size.width !== size.height || size.width < 1024) {
    throw new BuildError(`the icon ${icon} must be a square PNG, at least 1024 by 1024 pixels${size ? `, not ${size.width} by ${size.height}` : ""}`);
  }
  return source;
}

function missingIcon(icon: string): string {
  return `the icon ${icon} doesn't exist`;
}

// Undefined when the bytes aren't a PNG's.
function pngSize(bytes: Buffer): { width: number; height: number } | undefined {
  if (bytes.length < 24 || bytes.toString("latin1", 1, 4) !== "PNG") return undefined;
  return { width: bytes.readUInt32BE(16), height: bytes.readUInt32BE(20) };
}

export type PlistApp = {
  executable: string;
  id: string;
  name: string;
  version?: string;
  description?: string;
  homepage?: string;
  copyright?: string;
  icon?: Icon;
  minimumVersion?: string;
  urlSchemes?: string[];
  fileTypes?: FileType[];
  dock?: boolean;
  updates?: string;
};

export function infoPlist(app: PlistApp): string {
  const kind = (type: FileType) => `${app.id}.${type.extensions[0]}`;
  const own = app.fileTypes?.filter((type) => type.own);
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
${plist({
    CFBundleExecutable: app.executable,
    CFBundleIdentifier: app.id,
    CFBundleInfoDictionaryVersion: "6.0",
    CFBundleName: app.name,
    CFBundlePackageType: "APPL",
    CFBundleShortVersionString: app.version,
    CFBundleVersion: app.version,
    NSHumanReadableCopyright: app.copyright,
    ZappDescription: app.description, // the About panel reads these two
    ZappHomepage: app.homepage,
    CFBundleIconFile: app.icon?.file,
    CFBundleIconName: app.icon?.layered,
    LSMinimumSystemVersion: app.minimumVersion,
    ZappUpdates: app.updates, // zapp/updates reads it
    // The schemes LaunchServices sends to this app, which hands them to app.onOpenURL.
    CFBundleURLTypes: app.urlSchemes?.length ? [{ CFBundleURLName: app.id, CFBundleURLSchemes: app.urlSchemes }] : undefined,
    // The files it opens, for app.onOpenFile. As an Alternate it's only offered for them.
    CFBundleDocumentTypes: app.fileTypes?.map((type) => ({
      CFBundleTypeName: type.name,
      CFBundleTypeRole: "Editor",
      ...(type.own ? { LSHandlerRank: "Owner", LSItemContentTypes: [kind(type)] } : { LSHandlerRank: "Alternate", CFBundleTypeExtensions: type.extensions }),
    })),
    UTExportedTypeDeclarations: own?.map((type) => ({
      UTTypeIdentifier: kind(type),
      UTTypeDescription: type.name,
      UTTypeConformsTo: ["public.data"],
      UTTypeTagSpecification: { "public.filename-extension": type.extensions },
    })),
    LSUIElement: app.dock === false || undefined, // an agent app: no Dock icon or menu bar from launch, until app.dock shows them
    NSHighResolutionCapable: true,
  })}</plist>
`;
}

type Plist = string | true | Plist[] | { [key: string]: Plist | undefined };

// A property list's XML, without what's undefined.
function plist(value: Plist, indent = ""): string {
  const inner = `${indent}  `;
  if (value === true) return `${indent}<true/>\n`;
  if (typeof value === "string") return `${indent}<string>${xml(value)}</string>\n`;
  if (Array.isArray(value)) return `${indent}<array>\n${value.map((item) => plist(item, inner)).join("")}${indent}</array>\n`;
  const entries = Object.entries(value).map(([key, item]) => (item === undefined ? "" : `${inner}<key>${key}</key>\n${plist(item, inner)}`));
  return `${indent}<dict>\n${entries.join("")}${indent}</dict>\n`;
}

export function xml(text: string): string {
  return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

// What runs a command line from zapp.json: sh, or on Windows, which has none,
// Bun's own shell, which knows the same commands.
export function shell(command: string): [string, string[]] {
  return process.platform === "win32" ? [process.execPath, ["exec", command]] : ["sh", ["-c", command]];
}

// In this process group, so Ctrl-C stops it too.
export function run(name: string, command: string, args: string[], folder: string, line: (text: string) => void, options: SpawnOptions = {}): Promise<void> {
  return new Promise((resolve, reject) => {
    const child = spawn(command, args, { ...options, cwd: folder, stdio: ["ignore", "pipe", "pipe"] });
    if (child.stdout) createInterface({ input: child.stdout }).on("line", line);
    if (child.stderr) createInterface({ input: child.stderr }).on("line", line);
    child.once("error", (error) => reject(new BuildError(`couldn't start ${name}: ${error.message}`)));
    child.once("close", (code, signal) => (code === 0 ? resolve() : reject(new BuildError(`${name} failed (${code ?? signal})`))));
  });
}
