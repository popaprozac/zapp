// The Linux half of zapp build and zapp dev: how the desktop knows the app. A
// file app-id beside the executable has the app's id, and <id>.desktop, once
// it's in one of the folders the desktop looks in, gives that id its name, its
// icon, what starts it, and the schemes of the links that do. The app reads
// those from url-schemes, beside app-id.

import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";

export type LinuxApp = {
  id: string;
  name: string;
  program: string; // paths in full: a .desktop file has no folder of its own to start from
  version?: string;
  icon?: string;
  urlSchemes?: string[];
};

// In a .desktop file that zapp dev wrote, so that it never touches another.
const dev = "X-Zapp-Dev=true\n";

// StartupNotify has the desktop let a second copy bring the first one forward,
// and SingleMainWindow has it offer no "New Window", since that's all it'd do.
export function desktopEntry(app: LinuxApp): string {
  const schemes = app.urlSchemes ?? [];
  const command = `${quoted(app.program).replaceAll("%", "%%")}${schemes.length ? " %u" : ""}`; // % is what's opened with it
  return `[Desktop Entry]
Type=Application
Name=${text(app.name)}
Exec=${text(command)}
StartupNotify=true
SingleMainWindow=true
${app.icon === undefined ? "" : `Icon=${text(app.icon)}\n`}${schemes.length ? `MimeType=${schemes.map((scheme) => `x-scheme-handler/${scheme};`).join("")}\n` : ""}`;
}

// The file that has D-Bus start an installed app by its id, as the desktop does
// for a click on a notification when the app has quit. D-Bus has no names with
// a digit first in a part, so an app with such an id has none.
export function serviceEntry({ id, program }: Pick<LinuxApp, "id" | "program">): string | undefined {
  return /(^|\.)\d/.test(id) ? undefined : `[D-BUS Service]\nName=${id}\nExec=${text(quoted(program))}\n`;
}

// In a file of either kind; Exec has quotes of its own inside the file's.
const text = (value: string) => value.replaceAll("\\", "\\\\").replaceAll("\n", "\\n");
const quoted = (program: string) => `"${program.replace(/["`$\\]/g, "\\$&")}"`;

// Writes what the app reads about itself beside its executable.
export function writeFacts(folder: string, { id, version, urlSchemes }: Pick<LinuxApp, "id" | "version" | "urlSchemes">): void {
  writeFileSync(join(folder, "app-id"), id);
  for (const file of ["app-version", "url-schemes"]) rmSync(join(folder, file), { force: true }); // zapp dev's folder stays
  if (version) writeFileSync(join(folder, "app-version"), version);
  if (urlSchemes?.length) writeFileSync(join(folder, "url-schemes"), urlSchemes.join("\n"));
}

// Has the desktop know the app in development, without a place among the user's
// apps, and returns what takes that back. The app may be installed too: then
// its own .desktop file has the same id, and stays as it is.
export function introduce(app: LinuxApp): () => void {
  const file = join(process.env.XDG_DATA_HOME || join(homedir(), ".local", "share"), "applications", `${app.id}.desktop`);
  const ours = () => !existsSync(file) || readFileSync(file, "utf8").includes(dev);
  if (!ours()) return () => {};
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, `${desktopEntry(app)}NoDisplay=true\n${dev}`);
  // Links are looked up in a list made from the folder's files.
  const list = () => app.urlSchemes?.length && Bun.which("update-desktop-database") && Bun.spawnSync(["update-desktop-database", dirname(file)]);
  list();
  return () => {
    if (!ours()) return;
    rmSync(file, { force: true });
    list();
  };
}
