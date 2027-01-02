// The Linux half of zapp build and zapp dev: how the desktop knows the app. A
// file app-id beside the executable has the app's id, and <id>.desktop, once
// it's in one of the folders the desktop looks in, gives that id its name, its
// icon, what starts it, and the schemes of the links that do. The app reads
// those from url-schemes, beside app-id. The same .desktop file has the files
// the app opens, by the names mimeTypes finds or makes for them.

import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { xml } from "./build.ts";
import type { FileType } from "./settings.ts";

export type LinuxApp = {
  id: string;
  name: string;
  program: string; // paths in full: a .desktop file has no folder of its own to start from
  version?: string;
  description?: string;
  author?: string;
  homepage?: string;
  copyright?: string;
  icon?: string;
  urlSchemes?: string[];
  fileTypes?: FileType[];
};

// In a .desktop file that zapp dev wrote, so that it never touches another.
const dev = "X-Zapp-Dev=true\n";

// StartupNotify has the desktop let a second copy bring the first one forward,
// and SingleMainWindow has it offer no "New Window", since that's all it'd do.
export function desktopEntry(app: LinuxApp): string {
  const types = [...(app.urlSchemes ?? []).map((scheme) => `x-scheme-handler/${scheme}`), ...mimeTypes(app).names];
  const command = `${quoted(app.program).replaceAll("%", "%%")}${types.length ? " %U" : ""}`; // % is what's opened with it
  return `[Desktop Entry]
Type=Application
Name=${text(app.name)}
Exec=${text(command)}
StartupNotify=true
SingleMainWindow=true
${app.icon === undefined ? "" : `Icon=${text(app.icon)}\n`}${types.length ? `MimeType=${types.join(";")};\n` : ""}`;
}

// What the desktop calls the files the app opens. `list` has its names for
// common ones, in lines like 50:text/markdown:*.md. The rest, and the app's own
// formats, get names from here, in the file `made`, which the desktop reads
// once it's in a folder mime/packages of its own.
export function mimeTypes({ id, fileTypes = [] }: Pick<LinuxApp, "id" | "fileTypes">, list = "/usr/share/mime/globs2"): { names: string[]; made?: string } {
  const prefix = `application/x-${id}.`.toLowerCase();
  // Without what an installed copy of the app added, or this one would lack it.
  const known = (existsSync(list) ? readFileSync(list, "utf8") : "").split("\n").map((line) => line.split(":")).filter(([, type]) => type && !type.startsWith(prefix));
  const names = new Set<string>();
  let made = "";
  for (const { name, extensions, own } of fileTypes) {
    const rest = extensions.filter((end) => {
      const found = own ? [] : known.filter(([, , pattern]) => pattern === `*.${end}`);
      for (const [, type] of found) names.add(type!);
      return found.length === 0;
    });
    if (rest.length === 0) continue;
    names.add(prefix + rest[0]);
    made += `  <mime-type type="${prefix}${rest[0]}">\n    <comment>${xml(name)}</comment>\n${rest.map((end) => `    <glob pattern="*.${end}"/>\n`).join("")}  </mime-type>\n`;
  }
  return {
    names: [...names],
    made: made === "" ? undefined : `<?xml version="1.0" encoding="UTF-8"?>\n<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">\n${made}</mime-info>\n`,
  };
}

// The file that has D-Bus start an installed app by its id, as the desktop does
// for a click on a notification when the app has quit: opened.zs in
// packages/zapp/src/linux knows that by the argument. D-Bus has no names with a
// digit first in a part, so an app with such an id has none.
export function serviceEntry({ id, program }: Pick<LinuxApp, "id" | "program">): string | undefined {
  return /(^|\.)\d/.test(id) ? undefined : `[D-BUS Service]\nName=${id}\nExec=${text(quoted(program))} --by-notification\n`;
}

// In a file of either kind; Exec has quotes of its own inside the file's.
const text = (value: string) => value.replaceAll("\\", "\\\\").replaceAll("\n", "\\n");
const quoted = (program: string) => `"${program.replace(/["`$\\]/g, "\\$&")}"`;

// Writes what the app reads about itself beside its executable.
export function writeFacts(folder: string, app: Omit<LinuxApp, "name" | "program">): void {
  writeFileSync(join(folder, "app-id"), app.id);
  const facts = { version: app.version, description: app.description, author: app.author, homepage: app.homepage, copyright: app.copyright };
  for (const [name, fact] of Object.entries(facts)) writeFact(join(folder, `app-${name}`), fact);
  writeFact(join(folder, "url-schemes"), app.urlSchemes?.join("\n"));
}

// zapp dev's folder stays, so what the app no longer has goes.
function writeFact(file: string, fact?: string): void {
  if (fact) writeFileSync(file, fact);
  else rmSync(file, { force: true });
}

// Has the desktop know the app in development, without a place among the user's
// apps, and returns what takes that back. The app may be installed too: then
// its own .desktop file has the same id, and stays as it is.
export function introduce(app: LinuxApp): () => void {
  const data = process.env.XDG_DATA_HOME || join(homedir(), ".local", "share");
  const file = join(data, "applications", `${app.id}.desktop`);
  const ours = () => !existsSync(file) || readFileSync(file, "utf8").includes(dev);
  if (!ours()) return () => {};
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, `${desktopEntry(app)}NoDisplay=true\n${dev}`);
  const { made } = mimeTypes(app);
  const types = join(data, "mime", "packages", `${app.id}.dev.xml`);
  if (made) {
    mkdirSync(dirname(types), { recursive: true });
    writeFileSync(types, made);
  }
  // Links and files are looked up in lists made from the folders' files.
  const update = (tool: string, folder: string) => Bun.which(tool) && Bun.spawnSync([tool, folder]);
  const list = () => {
    if (made) update("update-mime-database", join(data, "mime"));
    if (app.urlSchemes?.length || app.fileTypes?.length) update("update-desktop-database", dirname(file));
  };
  list();
  return () => {
    if (!ours()) return;
    rmSync(file, { force: true });
    rmSync(types, { force: true });
    list();
  };
}
