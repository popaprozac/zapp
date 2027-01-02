// Logging out, from GNOME's session manager. It asks each app it knows, and
// gives them a second. Then it shows the user the ones that aren't ready, to
// go back or log out anyway, on a dialog that covers the app's own windows.
@thread(main);

import names from "../shared/names.h";
import { appId } from "./app.zs";
import { bus, call, textIn } from "./bus.zs";
import { desk, tell } from "./desk.zs";
import gnome from "./gnome.h";
import { quoted } from "./notice.zs";

const SERVICE: String = "org.gnome.SessionManager";
const PLACE: String = "/org/gnome/SessionManager";
const CLIENT: String = "org.gnome.SessionManager.ClientPrivate";

// Has the desktop ask this app too. One without GNOME's session manager
// doesn't, and closes the app as it logs out.
internal function joinSession(): void {
  const connection = bus();
  if (connection == null) return;
  const app = appId();
  const known = call(in connection, SERVICE, PLACE, SERVICE, "RegisterClient", `(${quoted(in app)}, '')`);
  if (known == null) return;
  let all = desk();
  all.client = textIn(in known, 0);
  const number = gnome.g_dbus_connection_signal_subscribe_or_null(connection, SERVICE, CLIENT, "", all.client, "", gnome.G_DBUS_SIGNAL_FLAGS_NONE, move (source, sender, path, group, signal, values) => heard(String.from(signal)));
}

function heard(signal: String): void {
  let all = desk();
  if (signal == "QueryEndSession") {
    all.leaves = all.leaves + 1;
    all.leaving = true;
    const time = all.leaves;
    gnome.g_timeout_add_full(0, 700, move () => {
      if (desk().leaves == time) respond(false, "It has a question for you.");
      return 0;
    });
    tell(names.ZAPP_QUITTING, 0, 0, "");
  }
  if (signal == "CancelEndSession") all.leaving = false;
  const ends = signal == "EndSession" || signal == "Stop";
  if (ends) tell(names.ZAPP_ENDING, 0, 0, "");
  if (signal == "EndSession") {
    all.leaving = true;
    respond(true, "");
  }
  if (ends) gnome.g_main_loop_quit(all.loop);
}

// An answer after the desktop has had one, or after the user went back,
// changes nothing: the app stays open.
export function zapp_quits(agreed: i32): void {
  respond(agreed != 0, agreed != 0 ? "" : "It can't close yet.");
}

function respond(agreed: boolean, reason: String): void {
  let all = desk();
  if (!all.leaving) return;
  all.leaving = false;
  const connection = bus();
  if (connection == null) return;
  const reply = call(in connection, SERVICE, all.client, CLIENT, "EndSessionResponse", `(${agreed ? "true" : "false"}, ${quoted(in reason)})`);
}
