// Sleeping and waking, from logind. While the app holds a lock of its kind the
// computer waits for it, five seconds at most: letting go says it's ready.
@thread(main);

import names from "../shared/names.h";
import { zapp_app_name } from "./app.zs";
import { connect, variant } from "./bus.zs";
import { desk, say, tell } from "./desk.zs";
import gnome from "./gnome.h";
import { quoted } from "./notice.zs";

const SERVICE: String = "org.freedesktop.login1";
const PLACE: String = "/org/freedesktop/login1";
const MANAGER: String = "org.freedesktop.login1.Manager";

export function zapp_listen_sleep(): void {
  const connection = connect(gnome.G_BUS_TYPE_SYSTEM);
  if (connection == null) {
    say("onSleep and onWake need systemd's logind, which didn't answer.");
    return;
  }
  let all = desk();
  all.system = Option.some(copy connection);
  hold();
  const number = gnome.g_dbus_connection_signal_subscribe_or_null(connection, SERVICE, MANAGER, "PrepareForSleep", PLACE, "", gnome.G_DBUS_SIGNAL_FLAGS_NONE, move (source, sender, path, group, signal, values) => {
    const told = gnome.g_variant_get_child_value(values, 0);
    heard(gnome.g_variant_get_boolean(told) != 0);
  });
}

function heard(sleeps: boolean): void {
  tell(names.ZAPP_SLEEPS, 0, sleeps ? 1 : 0, "");
  let all = desk();
  if (sleeps) all.lock = Option.none;
  else hold();
}

// The lock is an open file, which closes with the list it came in.
function hold(): void {
  let all = desk();
  const system = copy all.system;
  match (system) {
    some(connection) => {
      const app = zapp_app_name();
      const values = variant(`('sleep', ${quoted(in app)}, 'Finishing its work', 'delay')`);
      const files = gnome.g_dbus_connection_call_for_files(connection, SERVICE, PLACE, MANAGER, "Inhibit", values);
      if (files != null) all.lock = Option.some(files);
    }
    none => {}
  }
}
