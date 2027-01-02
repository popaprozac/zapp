// Opening the app when the user logs in: a .desktop file in the user's
// autostart folder, which every desktop reads. It's the user's own file, and a
// desktop with a page for it changes the same one, so the app may always write
// it again.

import { build } from "std/build";
import fs from "std/fs";
import console from "../console.zs";
import { AT_LOGIN } from "../shared/login.zs";
import { appIcon, appId, executable, zapp_app_name } from "./app.zs";
import gnome from "./gnome.h";

export function opensAtLogin(): Option<boolean> {
  if comptime (!build.release) return Option.none;
  if (appId() == "") return Option.some(false);
  const path = entryPath();
  match (attempt fs.readText(path)) {
    success(entry) => {
      const program = ownProgram();
      return Option.some(startsAtLogin(in entry, in program));
    }
    failure(problem) => return Option.some(false);
  }
}

export function setOpensAtLogin(on: boolean): void {
  if (appId() == "") return;
  match (attempt change(on)) {
    success => {}
    failure(problem) => console.log(`Opening at log-in couldn't be changed: ${problem}`);
  }
}

function change(on: boolean): void throws String {
  const path = entryPath();
  if (!on) {
    try fs.delete(path);
    return;
  }
  const program = ownProgram();
  const name = zapp_app_name();
  const place = folder();
  const icon = program == executable() ? appIcon() : "";   // an AppImage's is inside it
  const entry = loginEntry(in name, in program, in icon);
  try fs.createDirectories(place);
  try fs.writeText(path, entry);
}

function folder(): String {
  return `${String.from(gnome.g_get_user_config_dir())}/autostart`;
}

function entryPath(): String {
  return `${folder()}/${appId()}.desktop`;
}

// The AppImage the app came in, whose own files are gone once it quits, or the
// executable. A program that an AppImage starts has its variables too.
function ownProgram(): String {
  const own = executable();
  const image = gnome.g_getenv("APPIMAGE");
  const inside = gnome.g_getenv("APPDIR");
  if (image != null && inside != null && own.startsWith(`${String.from(inside)}/`)) return String.from(image);
  return own;
}

// TryExec has the desktop pass it over once the program is gone.
export function loginEntry(in name: String, in program: String, in icon: String): String {
  const command = replaced(quoted(in program), "%", "%%");   // % is what's opened with it
  return `[Desktop Entry]\nType=Application\nName=${text(in name)}\nExec=${text(`${command} ${AT_LOGIN}`)}\n${tried(in program)}\n${icon == "" ? "" : `Icon=${text(in icon)}\n`}`;
}

// Whether `entry` starts `program`. A desktop turns one off in either way.
export function startsAtLogin(in entry: String, in program: String): boolean {
  const wanted = tried(in program);
  const lines = entry.split("\n");
  let starts = false;
  for (const line of lines) {
    if (line == "Hidden=true" || line == "X-GNOME-Autostart-enabled=false") return false;
    if (line == wanted) starts = true;
  }
  return starts;
}

function tried(in program: String): String {
  return `TryExec=${text(in program)}`;
}

// A word of Exec, which has quotes of its own inside the file's.
function quoted(in program: String): String {
  const special = Array<String>("\\", "\"", "`", "$");
  let word = copy program;
  for (const each of special) {
    word = replaced(word, copy each, `\\${each}`);
  }
  return `"${word}"`;
}

// A value in the file.
function text(in value: String): String {
  return replaced(replaced(copy value, "\\", "\\\\"), "\n", "\\n");
}

function replaced(value: String, part: String, by: String): String {
  const parts = value.split(part);
  let made = copy parts[0];
  let index: usize = 1;
  while (index < parts.length) {
    made = `${made}${by}${parts[index]}`;
    index = index + 1;
  }
  return made;
}
