// An app that's opened: one copy of it runs, as on a Mac, and a link with one
// of its schemes opens it, or files. The desktop starts the executable for any
// of them, so a second copy tells the first one what it was opened with, and
// ends. A name on D-Bus says which is first, and goes when that one ends. By
// that name the desktop hands an installed app the clicks on its notifications
// as well, and starts it for one.
@thread(main);

import { build } from "std/build";
import fs from "std/fs";
import process from "std/process";
import c from "stdlib.h";
import { schemeOf } from "../shared/files.zs";
import { appId, appSchemes } from "./app.zs";
import { call, connect, countIn, reply, textIn, textOf } from "./bus.zs";
import { desk, has, later, partsOf } from "./desk.zs";
import gnome from "./gnome.h";
import { CLICK, busName, objectPath, quoted } from "./notice.zs";
import { clicked } from "./notices.zs";

const BUS: String = "org.freedesktop.DBus";
const APP: String = "org.freedesktop.Application";

// Makes this the app's one copy, or tells the one there is and ends. Returns
// the connection that has the name. `opened` hears each link and each file's
// full path, once the app handles events, or "" when the user only opened the
// app again. `forward` brings its front window to the front.
internal function onlyCopy(opened: @thread(main) (given: String) => void, forward: @thread(main) () => void): gnome.GObject | null {
  const id = appId();
  if (id == "") return null;
  const connection = connect();
  if (connection == null) return null;
  // Before the name, so whoever finds that finds this.
  const place = objectPath(in id);
  gnome.g_dbus_connection_register_called(connection, place, `<node><interface name="${APP}"><method name="Activate"><arg type="a{sv}" direction="in"/></method><method name="Open"><arg type="as" direction="in"/><arg type="a{sv}" direction="in"/></method><method name="ActivateAction"><arg type="s" direction="in"/><arg type="av" direction="in"/><arg type="a{sv}" direction="in"/></method></interface></node>`, move (method, given, answer) => asked(String.from(method), copy given, copy answer, opened, forward));
  let name = busName(in id);
  if comptime (!build.release) name = `${name}.Dev`;   // `zapp dev` runs beside the installed app
  let given = Array<String>();
  const all = process.args();
  for (const argument of all) {
    const found = openable(copy argument);
    if (found != "") given.push(found);
  }
  let listed = "";
  for (const each of given) {
    const word = quoted(in each);
    listed = listed == "" ? word : `${listed}, ${word}`;
  }
  const leave = givenLeave();
  const beside = `{'activation-token': <${quoted(in leave)}>}`;
  // The first copy may be ending, and then its name is free the next time. One
  // that hangs leaves this copy to run.
  let tries = 0;
  while (tries < 2) {
    const got = call(in connection, BUS, "/org/freedesktop/DBus", BUS, "RequestName", `(${quoted(in name)}, uint32 ${gnome.G_BUS_NAME_OWNER_FLAGS_DO_NOT_QUEUE})`);
    if (got == null || countIn(in got, 0) != 3) break;   // 3: another has it
    const told = call(in connection, name, place, APP, "Open", `(@as [${listed}], ${beside})`);
    if (told != null) c.exit(0);
    tries = tries + 1;
  }
  if comptime (!build.release) {
    // A link or a file can come while `zapp dev` builds the app. The desktop
    // starts the last build for it, which would then be in the new one's way.
    if (gnome.g_getenv("ZAPP_DEV_FOLDER") == null) c.exit(0);
  }
  for (const each of given) {
    const found = copy each;
    later(move () => opened(copy found));
  }
  return connection;
}

// `text` if it's a link with one of the app's schemes, the full path of the
// file it names, or "". Any program can send one: nothing else gets through.
// The desktop names a file by its path or a file:// address.
function openable(text: String): String {
  if (isLink(in text)) return text;
  const file = gnome.g_file_new_for_commandline_arg(text);
  const path = gnome.g_file_get_path(file);   // none for one that isn't on this computer
  if (path == null || gnome.g_file_query_file_type(file, gnome.G_FILE_QUERY_INFO_NONE, null) != gnome.G_FILE_TYPE_REGULAR) return "";
  return String.from(path);
}

// The desktop's leave to come to the front, or "", as for an app that D-Bus
// starts: its leave comes with the first call. GTK takes it out of the
// environment before any of this runs, so it's from what that was at first.
internal function givenLeave(): String {
  const wanted = "XDG_ACTIVATION_TOKEN=";
  match (attempt fs.readBytes("/proc/self/environ")) {
    success(all) => {
      let start: usize = 0;
      let index: usize = 0;
      while (index < all.length) {
        if (all[index] == 0) {   // each variable ends with one
          match (attempt String.fromBytes(all.slice(start, index))) {
            success(text) => if (text.startsWith(wanted)) return text.copyBytes(wanted.byteLength, text.byteLength);
            failure(problem) => {}   // another's value can be any bytes
          }
          start = index + 1;
        }
        index = index + 1;
      }
    }
    failure(problem) => {}
  }
  return "";
}

function isLink(in text: String): boolean {
  const scheme = schemeOf(in text);
  const lines = appSchemes();
  const schemes = partsOf(in lines, 10);
  return scheme != "" && has(in schemes, in scheme);
}

// Another copy of the app sent what it was opened with, a link, files or
// nothing, or the desktop a click on a notification.
function asked(method: String, given: gnome.GVariant, to: gnome.GObject, opened: @thread(main) (given: String) => void, forward: @thread(main) () => void): void {
  reply(move to, "()");
  const beside = gnome.g_variant_get_child_value(given, gnome.g_variant_n_children(given) - 1);
  const leave = gnome.g_variant_lookup_value(beside, "activation-token", null);
  let all = desk();
  if (leave != null) all.token = textOf(in leave);
  const starts = !all.begun;
  all.begun = true;
  if (method == "ActivateAction") {
    const values = gnome.g_variant_get_child_value(given, 1);
    if (textIn(in given, 0) != CLICK || gnome.g_variant_n_children(values) == 0) return;
    const boxed = gnome.g_variant_get_child_value(values, 0);
    const value = gnome.g_variant_get_variant(boxed);
    // To the desktop an app is still starting until a window of its takes the
    // leave that came with what started it. A button that didn't start the app
    // leaves its windows where they are.
    if (starts) forward();
    clicked(textOf(in value));
    return;
  }
  if (method == "Activate") {
    opened("");
    return;
  }
  const links = gnome.g_variant_get_child_value(given, 0);
  const count = gnome.g_variant_n_children(links);
  if (count == 0) opened("");
  let index: usize = 0;
  while (index < count) {
    const found = openable(textIn(in links, index));
    if (found != "") opened(found);
    index = index + 1;
  }
}
