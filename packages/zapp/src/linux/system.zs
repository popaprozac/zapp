// Files, the clipboard, dialogs and displays.
@thread(main);

import math from "std/math";
import names from "../shared/names.h";
import { zapp_folder } from "./app.zs";
import { LinuxDialog, desk, partsOf, say, tell, windowAt } from "./desk.zs";
import gnome from "./gnome.h";
import { zapp_in_front } from "./windows.zs";

export function zapp_missing(in what: String): void {
  say(`${what} isn't on Linux yet`);
}

export function zapp_got(): String {
  return copy desk().got;
}

export function zapp_font_add(in path: String): i32 {
  const fonts = gnome.pango_cairo_font_map_get_default();
  return gnome.pango_font_map_add_font_file(fonts, `${zapp_folder()}/${path}`, null);
}

export function zapp_font_family(in family: String): String {
  return copy family;
}

export function zapp_outside(in address: String): i32 {
  return gnome.g_app_info_launch_default_for_uri(address, null, null);
}

// GDK answers later; Zapp's answer is due when this returns.
export function zapp_clipboard_read(): i32 {
  const display = gnome.gdk_display_get_default();
  if (display == null) return 0;
  const clipboard = gnome.gdk_display_get_clipboard(display);
  let all = desk();
  all.got = "";
  all.waits = true;
  gnome.gdk_clipboard_read_text_async_then(clipboard, null, move (source, result) => {
    let answered = desk();
    const text = gnome.gdk_clipboard_read_text_finish(source, result, null);
    answered.got = text == null ? "" : String.from(text);
    answered.picked = text == null ? 0 : 1;
    answered.waits = false;
  });
  while (all.waits) {
    gnome.g_main_context_iteration(null, 1);
  }
  return all.picked;
}

export function zapp_clipboard_write(in text: String): i32 {
  const display = gnome.gdk_display_get_default();
  if (display == null) return 0;
  const clipboard = gnome.gdk_display_get_clipboard(display);
  gnome.gdk_clipboard_set_text(clipboard, text);
  return 1;
}

// The files on the clipboard, which zapp_got then has, each on a line. It waits
// as zapp_clipboard_read does.
export function zapp_clipboard_files(): i32 {
  const display = gnome.gdk_display_get_default();
  if (display == null) return 0;
  const clipboard = gnome.gdk_display_get_clipboard(display);
  let all = desk();
  all.got = "";
  all.waits = true;
  gnome.gdk_clipboard_read_value_async_then(clipboard, gnome.gdk_file_list_get_type(), 0, null, move (source, result) => {
    let answered = desk();
    const value = gnome.gdk_clipboard_read_value_finish(source, result, null);
    if (value != null) answered.got = filesIn(value);
    answered.waits = false;
  });
  while (all.waits) {
    gnome.g_main_context_iteration(null, 1);
  }
  return all.got == "" ? 0 : 1;
}

// The files in what was copied or dropped, by path, each on a line.
internal function filesIn(in value: gnome.GValue): String {
  const list = gnome.g_value_get_boxed(value);
  if (list == null) return "";
  const files = gnome.gdk_file_list_get_files(list);
  let lines = "";
  let index: u32 = 0;
  while (true) {
    const file = gnome.g_slist_nth_data(files, index);
    if (file == null) break;
    const path = pathOf(file);
    if (path != "") lines = lines == "" ? path : `${lines}\n${path}`;
    index = index + 1;
  }
  return lines;
}

// Puts files there, each path on a line, as the list every desktop reads.
export function zapp_clipboard_put(in paths: String): i32 {
  const display = gnome.gdk_display_get_default();
  if (display == null) return 0;
  let list = "";
  const each = paths.split("\n");
  for (const path of each) {
    const address = gnome.g_filename_to_uri_or_null(path, "", null);
    if (address == null) return 0;
    list = `${list}${String.from(address)}\r\n`;
  }
  let bytes = Array<u8>();
  let index: usize = 0;
  while (index < list.byteLength) {
    bytes.push(list.byteAt(index));
    index = index + 1;
  }
  const given = gnome.g_bytes_new(bytes);
  const files = gnome.gdk_content_provider_new_for_bytes("text/uri-list", given);
  const clipboard = gnome.gdk_display_get_clipboard(display);
  return gnome.gdk_clipboard_set_content(clipboard, files);
}

export function zapp_clipboard_clear(): void {
  const display = gnome.gdk_display_get_default();
  if (display == null) return;
  const clipboard = gnome.gdk_display_get_clipboard(display);
  gnome.gdk_clipboard_set_content(clipboard, null);
}

export function zapp_exists(in path: String): i32 {
  return gnome.g_file_test(path, gnome.G_FILE_TEST_EXISTS);
}

export function zapp_open_path(in path: String): i32 {
  const address = gnome.g_filename_to_uri_or_null(path, "", null);
  if (address == null) return 0;
  const link = String.from(address);
  return gnome.g_app_info_launch_default_for_uri(link, null, null);
}

export function zapp_reveal(in path: String): i32 {
  const file = gnome.g_file_new_for_path(path);
  const launcher = gnome.gtk_file_launcher_new(file);
  gnome.gtk_file_launcher_open_containing_folder(launcher, null, null, null, null);
  return 1;
}

export function zapp_trash(in path: String): i32 {
  const file = gnome.g_file_new_for_path(path);
  return gnome.g_file_trash(file, null, null);
}

// The desktop's list, which its file dialogs and file manager show. Other apps
// add to it, but what is taken out is out for them too.
export function zapp_recent_add(in path: String): void {
  const address = gnome.g_filename_to_uri_or_null(path, "", null);
  if (address == null) return;
  const link = String.from(address);
  const added = gnome.gtk_recent_manager_add_item(gnome.gtk_recent_manager_get_default(), link);
}

export function zapp_recent_forget(in path: String): void {
  const address = gnome.g_filename_to_uri_or_null(path, "", null);
  if (address == null) return;
  const link = String.from(address);
  const known = gnome.gtk_recent_manager_remove_item(gnome.gtk_recent_manager_get_default(), link, null);
}

// A file's path, or "" for one that is only on a server.
internal function pathOf(in file: gnome.GObject): String {
  const path = gnome.g_file_get_path(file);
  return path == null ? "" : String.from(path);
}

export function zapp_ask(kind: i32, window: i32, in title: String, in detail: String, in name: String): void {
  const filters = gnome.g_list_store_new(gnome.gtk_file_filter_get_type());
  const dialog = kind == names.ZAPP_ASK ? gnome.adw_alert_dialog_new_or_null(title, detail) : gnome.gtk_file_dialog_new();
  let all = desk();
  all.dialog = Option.some(new LinuxDialog({ kind: kind, window: window, dialog: dialog, filters: filters, buttons: Array<String>() }));
  if (kind == names.ZAPP_ASK) return;
  if (title != "") gnome.gtk_file_dialog_set_title(dialog, title);
  if (name != "") gnome.gtk_file_dialog_set_initial_name_or_null(dialog, name);
  if (detail != "") gnome.gtk_file_dialog_set_initial_folder(dialog, gnome.g_file_new_for_path(detail));
}

// A button, or a kind of file.
export function zapp_ask_add(in name: String, in pattern: String): void {
  const dialog = desk().dialog;
  match (dialog) {
    some(found) => {
      if (found.kind == names.ZAPP_ASK) {
        let asked = found;
        asked.buttons.push(copy name);
        return;
      }
      const filter = gnome.gtk_file_filter_new();
      gnome.gtk_file_filter_set_name_or_null(filter, name);
      const parts = partsOf(in pattern, 59);   // ";"
      for (const part of parts) {
        const wanted = part == "*.*" ? "*" : copy part;
        gnome.gtk_file_filter_add_pattern(filter, wanted);
      }
      gnome.g_list_store_append(found.filters, filter);
    }
    none => {}
  }
}

// Its number, which ZAPP_ANSWERED comes with.
export function zapp_ask_show(critical: i32): i32 {
  let all = desk();
  const dialog = all.dialog;
  all.dialog = Option.none;
  match (dialog) {
    some(asked) => {
      all.dialogs = all.dialogs + 1;
      const number = all.dialogs;
      match (windowAt(asked.window != 0 ? asked.window : zapp_in_front())) {
        some(window) => showDialog(asked, number, window.handle, critical != 0);
        none => showDialog(asked, number, null, critical != 0);
      }
      return number;
    }
    none => return 0;
  }
}

function showDialog(asked: LinuxDialog, number: i32, over: gnome.GObject | null, critical: boolean): void {
  const dialog = asked.dialog;
  if (asked.kind == names.ZAPP_ASK) {
    // GNOME has the default button last; Zapp's first is the default.
    let index = asked.buttons.length;
    while (index > 0) {
      index = index - 1;
      gnome.adw_alert_dialog_add_response(dialog, `${index}`, asked.buttons[index]);
    }
    gnome.adw_alert_dialog_set_default_response_or_null(dialog, "0");
    gnome.adw_alert_dialog_set_close_response(dialog, "none");
    if (!critical) gnome.adw_alert_dialog_set_response_appearance(dialog, "0", gnome.ADW_RESPONSE_SUGGESTED);
    const count = asked.buttons.length;
    gnome.adw_alert_dialog_choose_then(dialog, over, null, move (source, result) => {
      const given = gnome.adw_alert_dialog_choose_finish(source, result);
      const button = String.from(given);
      answered(number, buttonOf(in button, count), "");
    });
    return;
  }
  if (gnome.g_list_model_get_n_items(asked.filters) > 0) gnome.gtk_file_dialog_set_filters(dialog, asked.filters);
  if (asked.kind == names.ZAPP_OPEN_FILE) {
    gnome.gtk_file_dialog_open_then(dialog, over, null, move (source, result) => {
      const file = gnome.gtk_file_dialog_open_finish(source, result, null);
      answered(number, -1, file == null ? "" : pathOf(file));
    });
  }
  if (asked.kind == names.ZAPP_OPEN_FOLDER) {
    gnome.gtk_file_dialog_select_folder_then(dialog, over, null, move (source, result) => {
      const file = gnome.gtk_file_dialog_select_folder_finish(source, result, null);
      answered(number, -1, file == null ? "" : pathOf(file));
    });
  }
  if (asked.kind == names.ZAPP_SAVE_FILE) {
    gnome.gtk_file_dialog_save_then(dialog, over, null, move (source, result) => {
      const file = gnome.gtk_file_dialog_save_finish(source, result, null);
      answered(number, -1, file == null ? "" : pathOf(file));
    });
  }
  if (asked.kind == names.ZAPP_OPEN_FILES) {
    gnome.gtk_file_dialog_open_multiple_then(dialog, over, null, move (source, result) => {
      const files = gnome.gtk_file_dialog_open_multiple_finish(source, result, null);
      answered(number, -1, files == null ? "" : pathsOf(files));
    });
  }
}

function answered(dialog: i32, button: i32, paths: String): void {
  tell(names.ZAPP_ANSWERED, dialog, button, paths);
}

function buttonOf(in given: String, count: usize): i32 {
  let index: usize = 0;
  while (index < count) {
    if (given == `${index}`) return i32(index);
    index = index + 1;
  }
  return -1;
}

function pathsOf(in files: gnome.GObject): String {
  let lines = "";
  const count = gnome.g_list_model_get_n_items(files);
  let index: u32 = 0;
  while (index < count) {
    const file = gnome.g_list_model_get_object(files, index);
    if (file != null) {
      const path = pathOf(file);
      if (path != "") lines = lines == "" ? path : `${lines}\n${path}`;
    }
    index = index + 1;
  }
  return lines;
}

function monitors(): gnome.GObject | null {
  const display = gnome.gdk_display_get_default();
  if (display == null) return null;
  return gnome.gdk_display_get_monitors(display);
}

function monitorAt(screen: i32): gnome.GObject | null {
  const all = monitors();
  if (all == null) return null;
  return gnome.g_list_model_get_object(all, u32(screen));
}

export function zapp_screens(): i32 {
  const all = monitors();
  return all == null ? 0 : i32(gnome.g_list_model_get_n_items(all));
}

export function zapp_screen_id(screen: i32): i32 {
  return screen + 1;
}

// x, y, width and height, twice: Wayland doesn't say what panels cover. Then
// the scale.
export function zapp_screen_part(screen: i32, part: i32): f32 {
  const monitor = monitorAt(screen);
  if (monitor == null) return 0;
  if (part == 8) {
    const scale = gnome.gdk_monitor_get_scale(monitor);
    return math.toF32(scale);
  }
  let at;
  gnome.gdk_monitor_get_geometry(monitor, out at);
  const side = part % 4;
  return f32(side == 0 ? at.x : side == 1 ? at.y : side == 2 ? at.width : at.height);
}

export function zapp_screen_name(screen: i32): String {
  const monitor = monitorAt(screen);
  if (monitor == null) return "";
  const name = gnome.gdk_monitor_get_model(monitor);
  return name == null ? "" : String.from(name);
}
