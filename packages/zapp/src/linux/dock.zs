// The app's icon in the desktop's dock: a number on it, and items in its menu,
// as Unity's launcher first took them over D-Bus. Ubuntu's dock still does.
// GNOME by itself has neither. The dock shows submenus, but none inside one.
@thread(main);

import { appId } from "./app.zs";
import { bus, emit, textIn } from "./bus.zs";
import { menuChanged, serveMenu } from "./dbusmenu.zs";
import { desk } from "./desk.zs";
import gnome from "./gnome.h";
import { quoted } from "./notice.zs";

const ENTRY: String = "com.canonical.Unity.LauncherEntry";
const PLACE: String = "/com/canonical/Unity/LauncherEntry";
const MENU_PLACE: String = "/com/canonical/Unity/LauncherEntry/Menu";
const LAUNCHER: String = "com.canonical.Unity";   // the dock's name on the bus

export function zapp_badge(in shown: String, in label: String): void {
  let icon = desk().icon;
  if (icon.badge == shown) return;
  icon.badge = copy shown;
  update();
}

// A bar over it: 0 to 100, or -1 for none.
export function zapp_progress(percent: i32): void {
  let icon = desk().icon;
  if (icon.percent == percent) return;
  icon.percent = percent;
  update();
}

export function zapp_icon_menu(menu: i32, in list: String): void {
  const icon = desk().icon;
  let served = icon.menu;
  const known = served.menu == menu;
  if (known && menu == 0) return;
  served.menu = menu;
  if (!known) update();
  const connection = bus();
  if (connection != null) menuChanged(in connection, MENU_PLACE, served);
}

// Tells the dock all there is: it keeps the last of each, until it starts
// again or the app ends.
function update(): void {
  let icon = desk().icon;
  const app = appId();
  const connection = bus();
  if (connection == null || app == "") return;   // the dock goes by the app's .desktop file
  if (!icon.told) {
    icon.told = true;
    serveMenu(in connection, MENU_PLACE, icon.menu);
    const number = gnome.g_dbus_connection_signal_subscribe_or_null(connection, "org.freedesktop.DBus", "org.freedesktop.DBus", "NameOwnerChanged", "/org/freedesktop/DBus", LAUNCHER, gnome.G_DBUS_SIGNAL_FLAGS_NONE, move (source, sender, path, group, signal, values) => {
      const change = copy values;
      if (textIn(in change, 2) != "") update();
    });
  }
  const file = `application://${app}.desktop`;
  const counted = icon.badge != "";
  emit(in connection, PLACE, ENTRY, "Update", `(${quoted(in file)}, {'count': <int64 ${counted ? copy icon.badge : "0"}>, 'count-visible': <${counted}>, 'progress': <double ${f64(icon.percent) / 100}>, 'progress-visible': <${icon.percent >= 0}>, 'quicklist': <'${icon.menu.menu == 0 ? "" : MENU_PLACE}'>})`);
}
