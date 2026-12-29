// Notifications. An installed app's come from the desktop's portal, which keeps
// them when the app ends and starts it for a click. Any other's come from
// org.freedesktop.Notifications, and go when the app ends.
@thread(main);

import { build } from "std/build";
import names from "../shared/names.h";
import { partName } from "../shared/notice.zs";
import { appIcon, appId, onDesktop, zapp_app_name } from "./app.zs";
import { PORTAL, PORTALS, bus, call, countIn, portal, textIn, variant } from "./bus.zs";
import { Notice, desk, has, tell } from "./desk.zs";
import gnome from "./gnome.h";
import { actionIn, plain, portalNotice, quoted, quotedList } from "./notice.zs";

const SERVICE: String = "org.freedesktop.Notifications";
const PLACE: String = "/org/freedesktop/Notifications";
const KEEPS: String = "org.freedesktop.portal.Notification";

export function zapp_notice_listen(): void {}   // the first one to show does

// The desktop doesn't say when the user has turned an app's off.
export function zapp_notice_allowed(): i32 {
  return names.ZAPP_ALLOWED;
}

export function zapp_notice_show(in id: String, in notice: String): String {
  const connection = bus();
  if (connection == null) return "this desktop has no notifications";
  const said = variant(`(${notice})`);
  const title = textIn(in said, 0);
  const text = textIn(in said, 1);
  const actions = textsIn(in said, 2);
  if (starts()) {
    // GNOME shows the app's icon anyway. Others show their own picture for one without: KDE's logo, Cinnamon's light bulb.
    const picture = onDesktop("GNOME") ? "" : appIcon();
    const given = portalNotice(in id, in title, in text, in actions, in picture);
    const asks = portal();
    if (asks != null) {
      const kept = call(in asks, PORTAL, PORTALS, KEEPS, "AddNotification", in given);
      if (kept != null) return "";
    }
  }
  listen(in connection);
  const shown = plain(in text);
  const name = zapp_app_name();
  const app = appId();
  const before = numberOf(in id);   // the new one takes its place
  const reply = call(in connection, SERVICE, PLACE, SERVICE, "Notify", `(${quoted(in name)}, uint32 ${before}, '', ${quoted(in title)}, ${quoted(in shown)}, ${quotedList(in actions)}, {'desktop-entry': <${quoted(in app)}>}, -1)`);
  if (reply == null) return "this desktop has no notifications";
  drop(before);
  let all = desk();
  all.notices.push(Notice({ id: copy id, number: countIn(in reply, 0) }));
  return "";
}

export function zapp_notice_remove(in id: String): void {
  const number = numberOf(in id);
  const connection = portal();
  if (connection == null) return;
  if (starts()) {
    const gone = call(in connection, PORTAL, PORTALS, KEEPS, "RemoveNotification", `(${quoted(in id)},)`);
  }
  if (number == 0) return;
  const reply = call(in connection, SERVICE, PLACE, SERVICE, "CloseNotification", `(uint32 ${number},)`);
}

// Whether the desktop can start this app by its name on D-Bus, as it can one
// `zapp package` made and the user installed. One in development isn't that
// app, though it may be installed too.
function starts(): boolean {
  if comptime (!build.release) return false;
  const app = appId();
  const connection = bus();
  if (app == "" || connection == null) return false;
  const known = call(in connection, "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ListActivatableNames", "()");
  if (known == null) return false;
  const apps = textsIn(in known, 0);
  return has(in apps, in app);
}

function textsIn(in values: gnome.GVariant, place: usize): Array<String> {
  const list = gnome.g_variant_get_child_value(values, place);
  const count = gnome.g_variant_n_children(list);
  let texts = Array<String>();
  let index: usize = 0;
  while (index < count) {
    texts.push(textIn(in list, index));
    index = index + 1;
  }
  return texts;
}

// A click the desktop called the app with (see opened.zs), on the part `name`.
internal function clicked(name: String): void {
  let all = desk();
  all.got = "";
  tell(names.ZAPP_CLICKED, 0, 0, name);
}

function numberOf(in id: String): u32 {
  const all = desk();
  for (const each of all.notices) {
    if (each.id == id) return each.number;
  }
  return 0;
}

function drop(number: u32): void {
  let all = desk();
  let left = Array<Notice>();
  for (const each of all.notices) {
    if (each.number != number) left.push(copy each);
  }
  all.notices = left;
}

function listen(in connection: gnome.GObject): void {
  let all = desk();
  if (all.hears) return;
  all.hears = true;
  const number = gnome.g_dbus_connection_signal_subscribe_or_null(connection, SERVICE, SERVICE, "", PLACE, "", gnome.G_DBUS_SIGNAL_FLAGS_NONE, move (source, sender, path, group, signal, values) => heard(String.from(signal), copy values));
}

function heard(signal: String, values: gnome.GVariant): void {
  const number = countIn(in values, 0);
  let all = desk();
  let id = "";
  let known = false;   // else it's another app's
  for (const each of all.notices) {
    if (each.number == number) {
      id = copy each.id;
      known = true;
    }
  }
  if (!known) return;
  if (signal == "NotificationClosed") drop(number);
  if (signal == "ActivationToken") all.token = textIn(in values, 1);
  if (signal == "ActionInvoked") {
    const part = textIn(in values, 1);
    const action = actionIn(in part);
    clicked(partName(in id, in action));
  }
}
