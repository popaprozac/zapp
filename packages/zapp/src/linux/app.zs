// Which app this is: its folder, its name and its id.

import { build } from "std/build";
import fs from "std/fs";
import { Folder } from "../platform.zs";
import names from "../shared/names.h";
import gnome from "./gnome.h";

internal function executable(): String {
  const path = gnome.g_file_read_link("/proc/self/exe", null);
  return path == null ? "./App" : String.from(path);
}

// Where the app's files are: beside the executable, or in `zapp dev`, whose
// executable is under build/, in the app's own folder.
export function zapp_folder(): String {
  if comptime (!build.release) {
    const app = gnome.g_getenv("ZAPP_DEV_FOLDER");
    if (app != null) return String.from(app);
  }
  return beside();
}

// One of the app's image files, inside the program or in its folder, or any by
// its full path. Or null.
// shortcut: an SVG is read at its own size, so it's soft where it shows larger;
// draw it at that size when someone asks
export function appImage(in path: String): gnome.GObject | null {
  const inside = gnome.g_bytes_new_embedded(path);
  if (inside != null) return gnome.gdk_texture_new_from_bytes(inside, null);
  const file = path.startsWith("/") ? copy path : `${zapp_folder()}/${path}`;
  return gnome.gdk_texture_new_from_filename(file, null);
}

internal function beside(): String {
  const path = executable();
  const folder = gnome.g_path_get_dirname(path);
  return String.from(folder);
}

export function zapp_app_name(): String {   // the executable's
  const path = executable();
  const name = gnome.g_path_get_basename(path);
  return String.from(name);
}

// Its .desktop file's name too, by which the desktop knows it, or "". It's in
// the file app-id beside the executable.
internal function appId(): String {
  return said("app-id");
}

export function zapp_app_version(): String {   // zapp.json's app.version, or ""
  return said("app-version");
}

export function zapp_app_fact(which: i32): String {
  if (which == names.ZAPP_AUTHOR) return said("app-author");
  if (which == names.ZAPP_DESCRIPTION) return said("app-description");
  if (which == names.ZAPP_HOMEPAGE) return said("app-homepage");
  return said("app-copyright");
}

// What the user chose goes with their other settings, and what the app noted
// itself with other apps' state, as the desktops ask for.
export function zapp_settings_folder(): String {
  return `${String.from(gnome.g_get_user_config_dir())}/${ownName()}`;
}

export function zapp_state_folder(): String {
  return `${String.from(gnome.g_get_user_state_dir())}/${ownName()}`;
}

export function folderAt(which: Folder): String {
  return match (which) {
    data => `${String.from(gnome.g_get_user_data_dir())}/${ownName()}`;
    cache => `${String.from(gnome.g_get_user_cache_dir())}/${ownName()}`;
    log => `${zapp_state_folder()}/logs`;
    resources => zapp_folder();
    home => String.from(gnome.g_get_home_dir());
    desktop => known(gnome.G_USER_DIRECTORY_DESKTOP);
    documents => known(gnome.G_USER_DIRECTORY_DOCUMENTS);
    downloads => known(gnome.G_USER_DIRECTORY_DOWNLOAD);
  };
}

// By the name the user's language gives it, or their home where they have none,
// as on a computer without a desktop.
function known(which: gnome.GUserDirectory): String {
  const path = gnome.g_get_user_special_dir(which);
  return path == null ? String.from(gnome.g_get_home_dir()) : String.from(path);
}

internal function ownName(): String {
  const id = appId();
  return id == "" ? zapp_app_name() : id;
}

// zapp.json's app.urlSchemes, one on each line of the file url-schemes there.
internal function appSchemes(): String {
  return said("url-schemes");
}

// Its icon, app.icon in zapp.json, which zapp puts there too, or "".
internal function appIcon(): String {
  const file = `${beside()}/${appId()}.png`;
  return gnome.g_file_test(file, gnome.G_FILE_TEST_EXISTS) != 0 ? file : "";
}

// Whether the desktop is `name`: "GNOME", which Ubuntu's is too, or "KDE".
internal function onDesktop(in name: String): boolean {
  const known = gnome.g_getenv("XDG_CURRENT_DESKTOP");
  return known != null && String.from(known).endsWith(name);
}

// What zapp wrote in a file beside the executable, or "".
function said(in file: String): String {
  match (attempt fs.readText(`${beside()}/${file}`)) {
    success(text) => return copy text;
    failure(problem) => return "";
  }
}
