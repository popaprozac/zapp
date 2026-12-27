// Global shortcuts, from the desktop's portal. The user agrees to an app's
// once, in a dialog where they can pick other keys, and can change them later
// in the system's settings.
@thread(main);

import names from "../shared/names.h";
import { appId } from "./app.zs";
import { PORTAL, PORTALS, bus, call, countIn, portal, textIn, textOf } from "./bus.zs";
import { Global, desk, say, tell } from "./desk.zs";
import gnome from "./gnome.h";
import { stateOf } from "./menus.zs";
import { quoted } from "./notice.zs";

const SHORTCUTS: String = "org.freedesktop.portal.GlobalShortcuts";

export function zapp_globals_drop(): void {
  let all = desk();
  all.globals = Array<Global>();
  all.asked = "";
  const session = copy all.session;
  all.session = "";
  if (session == "") return;
  const connection = bus();
  if (connection == null) return;
  const reply = call(in connection, PORTAL, session, "org.freedesktop.portal.Session", "Close", "()");
}

// 0 when the desktop has none for this app, or it has these keys already. The
// user's answer comes later.
export function zapp_global(number: i32, key: i32, modifiers: i32, in title: String): i32 {
  const keys = keysOf(key, modifiers);
  let all = desk();
  for (const each of all.globals) {
    if (each.keys == keys) return 0;
  }
  if (all.asked == "" && !open()) return 0;
  const label = gnome.gtk_accelerator_get_label(u32(key), stateOf(modifiers));
  all.globals.push(Global({ number: number, keys: keys, title: title == "" ? String.from(label) : copy title }));
  return 1;
}

// The keys as the portal has them, like CTRL+ALT+k.
function keysOf(key: i32, modifiers: i32): String {
  const name = gnome.gdk_keyval_name(u32(key));
  return `${(modifiers & names.ZAPP_CONTROL) != 0 ? "CTRL+" : ""}${(modifiers & names.ZAPP_ALT) != 0 ? "ALT+" : ""}${(modifiers & names.ZAPP_SHIFT) != 0 ? "SHIFT+" : ""}${name == null ? "" : String.from(name)}`;
}

// Asks for a session, which each set of shortcuts needs a new one of. Its
// answer comes once the app has said all of them.
function open(): boolean {
  const connection = portal();
  if (connection == null) return false;
  let all = desk();
  const app = appId();
  if (all.sessions == 0) {
    const number = gnome.g_dbus_connection_signal_subscribe_or_null(connection, PORTAL, "", "", "", "", gnome.G_DBUS_SIGNAL_FLAGS_NONE, move (source, sender, path, group, signal, values) => heard(String.from(signal), String.from(path), copy values));
  }
  all.sessions = all.sessions + 1;
  const token = `zapp${all.sessions}`;
  const reply = call(in connection, PORTAL, PORTALS, SHORTCUTS, "CreateSession", `({'handle_token': <'${token}'>, 'session_handle_token': <'${token}'>},)`);
  if (reply == null) {
    say(app == "" ? "Global shortcuts need the app's id, in a file named app-id beside it" : `This desktop has no global shortcuts, or ${app}.desktop isn't in ~/.local/share/applications`);
    return false;
  }
  all.asked = textIn(in reply, 0);
  return true;
}

function heard(signal: String, path: String, values: gnome.GVariant): void {
  if (signal == "Response") answered(in path, in values);
  if (signal == "Activated") pressed(in values);
}

function answered(in path: String, in values: gnome.GVariant): void {
  let all = desk();
  if (path != all.asked) return;
  const agreed = countIn(in values, 0) == 0;
  if (!agreed) {
    say("The user didn't allow the app's global shortcuts");
    return;
  }
  if (all.session != "") return;   // it was about the shortcuts
  const session = found(in values, "session_handle");
  const connection = bus();
  if (connection == null) return;
  all.session = copy session;
  let list = "";
  for (const each of all.globals) {
    list = `${list}${list == "" ? "" : ", "}(${quoted(in each.keys)}, {'description': <${quoted(in each.title)}>, 'preferred_trigger': <${quoted(in each.keys)}>})`;
  }
  const reply = call(in connection, PORTAL, PORTALS, SHORTCUTS, "BindShortcuts", `(objectpath ${quoted(in session)}, @a(sa{sv}) [${list}], '', {'handle_token': <'keys${all.sessions}'>})`);
  if (reply != null) all.asked = textIn(in reply, 0);
}

function pressed(in values: gnome.GVariant): void {
  const keys = textIn(in values, 1);
  const beside = gnome.g_variant_get_child_value(values, 3);
  const token = gnome.g_variant_lookup_value(beside, "activation_token", null);
  let all = desk();
  if (token != null) all.token = textOf(in token);
  let number: i32 = -1;
  for (const each of all.globals) {
    if (each.keys == keys) number = each.number;
  }
  if (number >= 0) tell(names.ZAPP_GLOBAL, 0, number, "");
}

// The text `name` has in an answer's values.
function found(in values: gnome.GVariant, in name: String): String {
  const all = gnome.g_variant_get_child_value(values, 1);
  const value = gnome.g_variant_lookup_value(all, name, null);
  return value == null ? "" : textOf(in value);
}
