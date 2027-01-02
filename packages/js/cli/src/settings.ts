// zapp.json: Zapp's settings, next to the app's z.json (which Z keeps to its
// own fields). Unknown fields are errors, so a typo doesn't pass silently.

export type DevSettings = {
  command: string; // starts the dev server, run by the shell from zapp.json's folder
  url?: string; // where it serves; found in its output when left out
};

export type AppSettings = {
  id: string; // the bundle identifier, like "com.example.notes"
  name?: string; // shown in the menu bar and Finder; z.json's target name when left out
  version?: string; // like "1.2.0"
  description?: string; // what it does, in a line; with the three below, in its About window and where the system lists it
  author?: string; // who makes it
  homepage?: string; // its web page
  copyright?: string; // like "© 2026 Example"
  icon?: string; // a square .png here, at least 1024 pixels wide, that any platform can use
  macos?: MacOSSettings;
  windows?: WindowsSettings;
  linux?: LinuxSettings;
  urlSchemes?: string[]; // links like notes://open/1 open the app and reach app.onOpenURL
  fileTypes?: FileType[]; // files the app opens, which reach app.onOpenFile
  dock?: boolean; // false: the app starts with no Dock icon or menu bar, as a menu bar app does
  updates?: string; // the web folder that serves what zapp package puts in build/updates
  updateKey?: string; // the public half of the key that signs updates on Windows; zapp update-key makes it
};

export type FileType = {
  name: string; // what the system calls such a file, like "Note"
  extensions: string[]; // like "note"
  own?: boolean; // true: the app's own format, so it opens those files itself; else the user finds it among the others that do
};

// What macOS takes in place of the fields above, or beside them.
export type MacOSSettings = {
  icon?: string; // a .png, or a .icon made with Apple's Icon Composer
};

export type WindowsSettings = {
  // Not in the setup zapp package makes: the app uses the PC's copy ("shared"),
  // or shows only pages, with Windows' classic menus ("none").
  winui?: "shared" | "none";
};

export type LinuxSettings = {
  appImage?: boolean; // true: zapp package makes an AppImage beside the .deb
};

export type BuildSettings = {
  command?: string; // builds the pages, run by the shell from zapp.json's folder
  embed?: Record<string, string>; // inside the program <- folder or file here, like { "web": "web/dist" }
  resources?: Record<string, string>; // in the app's Resources, as files <- folder or file here, like { "fonts": "fonts" }
};

export type Settings = { app?: AppSettings; build?: BuildSettings; dev?: DevSettings };

export class SettingsError extends Error {}

// The app's z.json, or {} when there is none.
export async function readManifest(folder: string): Promise<Record<string, any>> {
  const file = Bun.file(`${folder}/z.json`);
  if (!(await file.exists())) return {};
  try {
    return (await file.json()) ?? {};
  } catch (error) {
    throw new SettingsError(`${folder}/z.json isn't JSON: ${(error as Error).message}`);
  }
}

// Plain http on this machine, as the app accepts it in ZAPP_DEV_URL.
export const localURL = /^http:\/\/(localhost|127\.0\.0\.1|\[::1\])(:\d+)?\/?$/;

export function parseSettings(text: string): Settings {
  let root: unknown;
  try {
    root = JSON.parse(text);
  } catch (error) {
    throw new SettingsError(`zapp.json isn't JSON: ${(error as Error).message}`);
  }
  const settings = record(root, "zapp.json");
  only(settings, ["app", "build", "dev"], "");
  const parsed: Settings = {};
  if (settings.app !== undefined) parsed.app = parseApp(record(settings.app, "app"));
  if (settings.build !== undefined) parsed.build = parseBuild(record(settings.build, "build"));
  if (settings.dev !== undefined) parsed.dev = parseDev(record(settings.dev, "dev"));
  return parsed;
}

export const bundleID = /^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$/;

// A URL scheme as RFC 3986 spells one, in lowercase: the system matches
// schemes without case.
export const urlScheme = /^[a-z][a-z0-9+.-]*$/;

function parseApp(app: Record<string, unknown>): AppSettings {
  only(app, ["id", "name", "version", "description", "author", "homepage", "copyright", "icon", "macos", "windows", "linux", "urlSchemes", "fileTypes", "dock", "updates", "updateKey"], "app.");
  if (typeof app.id !== "string" || !bundleID.test(app.id)) {
    throw new SettingsError(`zapp.json: "app.id" must be a bundle identifier like "com.example.notes"`);
  }
  const parsed: AppSettings = { id: app.id };
  if (app.name !== undefined) {
    if (typeof app.name !== "string" || app.name.trim() === "" || app.name.includes("/")) {
      throw new SettingsError(`zapp.json: "app.name" must be the app's name, without "/"`);
    }
    parsed.name = app.name;
  }
  if (app.version !== undefined) {
    if (typeof app.version !== "string" || !/^\d+\.\d+\.\d+$/.test(app.version)) {
      throw new SettingsError(`zapp.json: "app.version" must be three numbers, like "1.2.0"`);
    }
    parsed.version = app.version;
  }
  for (const field of ["description", "author", "copyright"] as const) {
    const text = app[field];
    if (text === undefined) continue;
    if (typeof text !== "string" || text.trim() === "" || /[\x00-\x1f]/.test(text)) throw new SettingsError(`zapp.json: "app.${field}" must be a line of text`);
    parsed[field] = text;
  }
  if (app.homepage !== undefined) {
    if (typeof app.homepage !== "string" || !/^https?:\/\/[^\s/]+\S*$/.test(app.homepage)) {
      throw new SettingsError(`zapp.json: "app.homepage" must be a web address, like "https://example.com"`);
    }
    parsed.homepage = app.homepage;
  }
  if (app.icon !== undefined) {
    if (typeof app.icon !== "string" || !inside(app.icon) || !app.icon.endsWith(".png")) {
      throw new SettingsError(`zapp.json: "app.icon" must be a .png in the app's folder, like "icon.png"; a .icon goes in "app.macos.icon"`);
    }
    parsed.icon = app.icon;
  }
  if (app.macos !== undefined) parsed.macos = parseMacOS(record(app.macos, "app.macos"));
  if (app.windows !== undefined) parsed.windows = parseWindows(record(app.windows, "app.windows"));
  if (app.linux !== undefined) parsed.linux = parseLinux(record(app.linux, "app.linux"));
  if (app.urlSchemes !== undefined) {
    const schemes = app.urlSchemes;
    if (!Array.isArray(schemes) || !schemes.every((scheme) => typeof scheme === "string" && urlScheme.test(scheme))) {
      throw new SettingsError(`zapp.json: "app.urlSchemes" must list URL schemes like "notes": lowercase letters, digits, "+", "-" and "."`);
    }
    parsed.urlSchemes = [...new Set(schemes as string[])];
  }
  if (app.fileTypes !== undefined) parsed.fileTypes = parseFileTypes(app.fileTypes);
  if (app.dock !== undefined) {
    if (typeof app.dock !== "boolean") throw new SettingsError(`zapp.json: "app.dock" must be true or false`);
    parsed.dock = app.dock;
  }
  if (app.updates !== undefined) {
    if (typeof app.updates !== "string" || !/^https:\/\/[^\s?#]+$/.test(app.updates)) {
      throw new SettingsError(`zapp.json: "app.updates" must be the https address of a folder, like "https://example.com/notes"`);
    }
    parsed.updates = app.updates.replace(/\/+$/, "");
  }
  if (app.updateKey !== undefined) {
    if (typeof app.updateKey !== "string" || !/^[0-9a-f]{128}$/.test(app.updateKey)) {
      throw new SettingsError(`zapp.json: "app.updateKey" must be the key that zapp update-key puts there`);
    }
    parsed.updateKey = app.updateKey;
  }
  return parsed;
}

function parseFileTypes(types: unknown): FileType[] {
  if (!Array.isArray(types)) throw new SettingsError(`zapp.json: "app.fileTypes" must be a list, like [{ "name": "Note", "extensions": ["note"], "own": true }]`);
  const seen = new Set<string>();
  return types.map((type, index) => {
    const at = `app.fileTypes[${index}]`;
    const { name, extensions, own } = record(type, at);
    only(type as Record<string, unknown>, ["name", "extensions", "own"], `${at}.`);
    if (typeof name !== "string" || name.trim() === "" || /[\x00-\x1f]/.test(name)) {
      throw new SettingsError(`zapp.json: "${at}.name" must be what the system calls such a file, like "Note"`);
    }
    if (!Array.isArray(extensions) || extensions.length === 0 || !extensions.every((end) => typeof end === "string" && /^[a-z0-9][a-z0-9-]*$/.test(end))) {
      throw new SettingsError(`zapp.json: "${at}.extensions" must list what such files' names end in, like "note": lowercase letters, digits and "-", without the "."`);
    }
    for (const end of extensions as string[]) {
      if (seen.has(end)) throw new SettingsError(`zapp.json: "app.fileTypes" has the extension "${end}" twice`);
      seen.add(end);
    }
    if (own !== undefined && typeof own !== "boolean") throw new SettingsError(`zapp.json: "${at}.own" must be true or false`);
    return { name, extensions: extensions as string[], ...(own === undefined ? {} : { own }) };
  });
}

function parseMacOS(macos: Record<string, unknown>): MacOSSettings {
  only(macos, ["icon"], "app.macos.");
  if (macos.icon === undefined) return {};
  if (typeof macos.icon !== "string" || !inside(macos.icon) || !/\.(png|icon)$/.test(macos.icon)) {
    throw new SettingsError(`zapp.json: "app.macos.icon" must be a .png or .icon in the app's folder, like "Notes.icon"`);
  }
  return { icon: macos.icon };
}

function parseWindows(windows: Record<string, unknown>): WindowsSettings {
  only(windows, ["winui"], "app.windows.");
  if (windows.winui === undefined) return {};
  if (windows.winui !== "shared" && windows.winui !== "none") {
    throw new SettingsError(`zapp.json: "app.windows.winui" can only be "none", for an app whose windows hold only pages, or "shared", to use the PC's WinUI; leave it out to put WinUI in the setup`);
  }
  return { winui: windows.winui };
}

function parseLinux(linux: Record<string, unknown>): LinuxSettings {
  only(linux, ["appImage"], "app.linux.");
  if (linux.appImage === undefined) return {};
  if (typeof linux.appImage !== "boolean") throw new SettingsError(`zapp.json: "app.linux.appImage" must be true or false`);
  return { appImage: linux.appImage };
}

function parseBuild(build: Record<string, unknown>): BuildSettings {
  only(build, ["command", "embed", "resources"], "build.");
  const parsed: BuildSettings = {};
  if (build.command !== undefined) {
    if (typeof build.command !== "string" || build.command.trim() === "") {
      throw new SettingsError(`zapp.json: "build.command" must be the command that builds the pages`);
    }
    parsed.command = build.command;
  }
  for (const field of ["embed", "resources"] as const) {
    if (build[field] === undefined) continue;
    const files = record(build[field], `build.${field}`);
    for (const [to, from] of Object.entries(files)) {
      if (!inside(to) || typeof from !== "string" || !inside(from)) {
        throw new SettingsError(
          `zapp.json: "build.${field}" maps folders in the app to folders here, like { "web": "web/dist" }, with relative paths and no ".."`,
        );
      }
    }
    parsed[field] = files as Record<string, string>;
  }
  return parsed;
}

function parseDev(dev: Record<string, unknown>): DevSettings {
  only(dev, ["command", "url"], "dev.");
  if (typeof dev.command !== "string" || dev.command.trim() === "") {
    throw new SettingsError(`zapp.json: "dev.command" must be the command that starts the dev server`);
  }
  if (dev.url === undefined) return { command: dev.command };
  if (typeof dev.url !== "string" || !localURL.test(dev.url)) {
    throw new SettingsError(`zapp.json: "dev.url" must be plain http on this machine, like "http://localhost:5173"`);
  }
  return { command: dev.command, url: dev.url.replace(/\/$/, "") };
}

// A relative path that stays inside its folder.
function inside(path: string): boolean {
  return path !== "" && !path.startsWith("/") && !path.split("/").includes("..");
}

export async function readSettings(folder: string): Promise<Settings> {
  const file = Bun.file(`${folder}/zapp.json`);
  if (!(await file.exists())) throw new SettingsError(`no zapp.json in ${folder}`);
  return parseSettings(await file.text());
}

function record(value: unknown, name: string): Record<string, unknown> {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw new SettingsError(`zapp.json: "${name}" must be an object`);
  }
  return value as Record<string, unknown>;
}

function only(value: Record<string, unknown>, known: string[], prefix: string) {
  for (const key of Object.keys(value)) {
    if (!known.includes(key)) throw new SettingsError(`zapp.json: unknown field "${prefix}${key}"`);
  }
}
