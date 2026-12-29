// An AppImage of a Linux app: one file that runs without being installed, on
// any distribution. It's a small program from the AppImage project, the
// runtime, with the app's folder after it, compressed.
//
// It uses the system's GTK and WebKit, as the .deb does. Copies of them made
// here would need a system as new as this one, WebKit looks for its helpers in
// fixed places, and its security fixes would never arrive. AppRun, which the
// runtime starts, checks for them, and says what to install.

import { createHash } from "node:crypto";
import { chmodSync, cpSync, existsSync, mkdirSync, readFileSync, renameSync, symlinkSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, dirname, join } from "node:path";
import { BuildError, run } from "./build.ts";
import { desktopEntry } from "./linux.ts";
import type { AppSettings } from "./settings.ts";

const version = "20251108";
// Each runtime's SHA-256, so a changed download never reaches an app.
const runtimes = {
  aarch64: "00cbdfcf917cc6c0ff6d3347d59e0ca1f7f45a6df1a428a0d6d8a78664d87444",
  x86_64: "2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d",
};

// The runtime's path, in this user's cache once it's been downloaded.
export async function readRuntime(log: (line: string) => void, from = "https://github.com/AppImage/type2-runtime/releases/download", hashes: Record<string, string> = runtimes): Promise<string> {
  const system = process.arch === "x64" ? "x86_64" : "aarch64"; // z builds for the computer it runs on
  const file = join(process.env.XDG_CACHE_HOME || join(homedir(), ".cache"), "zapp", `appimage-runtime-${version}-${system}`);
  if (existsSync(file)) return file;
  const address = `${from}/${version}/runtime-${system}`;
  log(`[appimage] getting the AppImage runtime, about 1 MB, this once, from ${address}`);
  const response = await fetch(address).catch((error: Error) => new BuildError(`couldn't get ${address}: ${error.message}`));
  if (response instanceof Error) throw response;
  if (!response.ok) throw new BuildError(`couldn't get ${address}: ${response.status}`);
  const bytes = Buffer.from(await response.arrayBuffer());
  if (createHash("sha256").update(bytes).digest("hex") !== hashes[system]) throw new BuildError(`${address} isn't the file Zapp knows; its SHA-256 differs`);
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(`${file}.part`, bytes);
  renameSync(`${file}.part`, file);
  return file;
}

// Makes the AppImage `to` from the app's folder `app`, in the folder `work`.
export async function makeAppImage(app: string, { id, icon, urlSchemes, fileTypes }: AppSettings, runtime: string, work: string, to: string, log: (line: string) => void): Promise<void> {
  const name = basename(app);
  const root = join(work, "image");
  cpSync(app, root, { recursive: true });
  // As programs that list AppImages read them: the icon by its name, beside the .desktop file.
  writeFileSync(join(root, `${id}.desktop`), desktopEntry({ id, name, program: "AppRun", icon: icon && id, urlSchemes, fileTypes }));
  if (icon) symlinkSync(`${id}.png`, join(root, ".DirIcon"));
  writeFileSync(join(root, "AppRun"), appRun(name), { mode: 0o755 });
  const packed = join(work, "image.squashfs");
  const line = (text: string) => log(`[appimage] ${text}`);
  await run("chmod", "chmod", ["-R", "u=rwX,go=rX", root], work, line);
  await run("mksquashfs", "mksquashfs", [root, packed, "-all-root", "-noappend", "-comp", "zstd", "-Xcompression-level", "22", "-quiet", "-no-progress"], work, line);
  writeFileSync(to, Buffer.concat([readFileSync(runtime), readFileSync(packed)]));
  chmodSync(to, 0o755);
}

// Starts the app, or says what the system lacks: a library, or with a line that
// ends in the app's own path, a function that only a newer one has.
export function appRun(name: string): string {
  const quoted = (text: string) => `'${text.replaceAll("'", `'\\''`)}'`;
  return `#!/bin/sh
app="$(dirname "$(readlink -f "$0")")"/${quoted(name)}
if ldd -r "$app" 2>&1 | grep -qF -e 'not found' -e "($app)"; then
  text=${quoted(`${name} needs libadwaita 1.7 and WebKitGTK 6.0, or newer, from your system.`)}
  get=
  if command -v apt; then get='sudo apt install libadwaita-1-0 libwebkitgtk-6.0-4'
  elif command -v dnf; then get='sudo dnf install libadwaita webkitgtk6.0'
  elif command -v pacman; then get='sudo pacman -S libadwaita webkitgtk-6.0'
  fi >/dev/null
  [ -z "$get" ] || text="$text To get them, run: $get"
  echo "$text" >&2
  zenity --error --no-markup --text "$text" 2>/dev/null || kdialog --error "$text" 2>/dev/null
  exit 1
fi
exec "$app" "$@"
`;
}
