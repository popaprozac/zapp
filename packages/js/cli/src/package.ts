// zapp package: builds the app with zapp build and puts it in a disk image,
// build/<name> <version>.dmg, beside a link to the Applications folder to drag
// it to. The app keeps zapp build's ad hoc signature, and the image has none.

import { chmodSync, mkdtempSync, rmSync, symlinkSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, join } from "node:path";
import { type BuildOptions, build, run } from "./build.ts";
import { SettingsError, readSettings } from "./settings.ts";

// Returns the disk image's path. Logs what build does, and [dmg] lines.
export async function packageApp(folder: string, options: BuildOptions = {}): Promise<string> {
  const log = options.log ?? ((line: string) => console.log(line));
  const { app: settings } = await readSettings(folder);
  if (settings && !settings.version) throw new SettingsError(`zapp.json: "app.version" is missing, and the .dmg is named for it; set it, like "1.2.0"`);
  const app = await build(folder, options);
  const name = basename(app, ".app");
  const image = join(folder, "build", `${name} ${settings?.version}.dmg`);
  const contents = mkdtempSync(join(tmpdir(), "zapp-dmg-"));
  chmodSync(contents, 0o755); // the volume gets this folder's permissions, and mkdtemp keeps others out
  try {
    await run("ditto", "ditto", [app, join(contents, basename(app))], folder, (line) => log(`[dmg] ${line}`));
    symlinkSync("/Applications", join(contents, "Applications"));
    // shortcut: macOS 27 deprecates hdiutil, use `diskutil image create from` once every Mac that builds Zapp apps has it.
    await run("hdiutil", "hdiutil", ["create", "-volname", name, "-srcfolder", contents, "-format", "ULFO", "-ov", image], folder, (line) => {
      if (!line.includes("deprecated")) log(`[dmg] ${line}`);
    });
  } finally {
    rmSync(contents, { recursive: true, force: true });
  }
  return image;
}
