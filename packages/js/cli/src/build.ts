// zapp build: builds the pages with build.command, compiles .zx files with zx,
// and builds the app with `z build --release` while it writes the page's types
// (zapp.gen.d.ts), then puts the app and the pages in a macOS app
// bundle, build/<name>.app:
// the executable in Contents/MacOS, each build.resources folder in
// Contents/Resources, and an Info.plist. Signed ad hoc, so the signature seals
// Resources. An app run from the bundle serves its pages from Resources.

import { spawn } from "node:child_process";
import { cpSync, existsSync, mkdirSync, rmSync, writeFileSync } from "node:fs";
import { join, relative } from "node:path";
import { createInterface } from "node:readline";
import { ZxError, generate, sourceLocations } from "../../zx/src/zx.ts";
import { SettingsError, readManifest, readSettings } from "./settings.ts";
import { logTypes } from "./types.ts";

export class BuildError extends Error {}

export type BuildOptions = {
  log?: (line: string) => void; // each output line, labeled [build], [zx], [z], [types], or [sign]
};

// Returns the app bundle's path.
export async function build(folder: string, options: BuildOptions = {}): Promise<string> {
  const log = options.log ?? ((line: string) => console.log(line));
  if (process.platform !== "darwin") throw new BuildError("zapp build makes macOS apps only, for now");
  const settings = await readSettings(folder);
  if (settings.app === undefined) {
    throw new SettingsError(`zapp.json: "app.id" must be a bundle identifier like "com.example.notes"`);
  }
  const target = await readTarget(folder);
  const name = settings.app.name ?? target.name;

  const command = settings.build?.command;
  if (command) await run("the build command", "sh", ["-c", command], folder, (line) => log(`[build] ${line}`));
  const markup = await zx(folder, log);
  await Promise.all([
    run("z build", "z", ["build", folder, "--release"], folder, (line) => log(`[z] ${sourceLocations(line, markup, folder)}`)),
    logTypes(folder, log),
  ]);
  const executable = join(folder, "build", target.name);
  if (!existsSync(executable)) throw new BuildError(`z build made no ${executable}`);

  const app = join(folder, "build", `${name}.app`);
  const contents = join(app, "Contents");
  rmSync(app, { recursive: true, force: true });
  mkdirSync(join(contents, "MacOS"), { recursive: true });
  mkdirSync(join(contents, "Resources"));
  cpSync(executable, join(contents, "MacOS", target.name));
  for (const [to, from] of Object.entries(settings.build?.resources ?? {})) {
    const source = join(folder, from);
    if (!existsSync(source)) throw new BuildError(`build.resources: ${from} doesn't exist; did the build command make it?`);
    cpSync(source, join(contents, "Resources", to), { recursive: true });
  }
  writeFileSync(
    join(contents, "Info.plist"),
    infoPlist({ executable: target.name, id: settings.app.id, name, minimumVersion: target.minimumVersion, urlSchemes: settings.app.urlSchemes, dock: settings.app.dock }),
  );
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

type Target = { name: string; minimumVersion?: string };

export async function readTarget(folder: string): Promise<Target> {
  const manifest = (await readManifest(folder)) as { target?: Record<string, unknown> };
  const { name, minimumVersion } = manifest.target ?? {};
  if (typeof name !== "string") throw new SettingsError(`zapp builds z.json's target, and ${folder}/z.json has no "target.name"`);
  return typeof minimumVersion === "string" ? { name, minimumVersion } : { name };
}

export function infoPlist(app: { executable: string; id: string; name: string; minimumVersion?: string; urlSchemes?: string[]; dock?: boolean }): string {
  const strings: [string, string][] = [
    ["CFBundleExecutable", app.executable],
    ["CFBundleIdentifier", app.id],
    ["CFBundleInfoDictionaryVersion", "6.0"],
    ["CFBundleName", app.name],
    ["CFBundlePackageType", "APPL"],
  ];
  if (app.minimumVersion) strings.push(["LSMinimumSystemVersion", app.minimumVersion]);
  const entries = strings.map(([key, value]) => `  <key>${key}</key>\n  <string>${xml(value)}</string>\n`).join("");
  // The schemes LaunchServices sends to this app, which hands them to app.onOpenURL.
  const schemes = app.urlSchemes?.length
    ? `  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key>
      <string>${xml(app.id)}</string>
      <key>CFBundleURLSchemes</key>
      <array>
${app.urlSchemes.map((scheme) => `        <string>${xml(scheme)}</string>\n`).join("")}      </array>
    </dict>
  </array>
`
    : "";
  // An agent app: no Dock icon or menu bar from launch, until app.dock shows them.
  const agent = app.dock === false ? `  <key>LSUIElement</key>\n  <true/>\n` : "";
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
${entries}${schemes}${agent}  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
`;
}

function xml(text: string): string {
  return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

// In this process group, so Ctrl-C stops it too.
function run(name: string, command: string, args: string[], folder: string, line: (text: string) => void): Promise<void> {
  return new Promise((resolve, reject) => {
    const child = spawn(command, args, { cwd: folder, stdio: ["ignore", "pipe", "pipe"] });
    if (child.stdout) createInterface({ input: child.stdout }).on("line", line);
    if (child.stderr) createInterface({ input: child.stderr }).on("line", line);
    child.once("error", (error) => reject(new BuildError(`couldn't start ${name}: ${error.message}`)));
    child.once("close", (code, signal) => (code === 0 ? resolve() : reject(new BuildError(`${name} failed (${code ?? signal})`))));
  });
}
