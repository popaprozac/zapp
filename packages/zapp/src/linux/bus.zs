// The desktop's services, which answer over D-Bus: notifications, global
// shortcuts, the tray and the dock. What they're given is GVariant's text, as in
// ('Zapp', uint32 1).
@thread(main);

import { appId } from "./app.zs";
import { desk, say } from "./desk.zs";
import gnome from "./gnome.h";
import { quoted } from "./notice.zs";

// A connection of the app's own. By the time Zapp can say which app this is,
// GTK has used the shared one; and a tray icon lasts as long as its connection.
// The computer's services are on a bus of their own.
internal function connect(kind: gnome.GBusType = gnome.G_BUS_TYPE_SESSION): gnome.GObject | null {
  const address = gnome.g_dbus_address_get_for_bus_sync(kind, null, null);
  if (address == null) return null;
  const place = String.from(address);
  return gnome.g_dbus_connection_new_for_address_sync(place, gnome.G_DBUS_CONNECTION_FLAGS_AUTHENTICATION_CLIENT | gnome.G_DBUS_CONNECTION_FLAGS_MESSAGE_BUS_CONNECTION, null, null, null);
}

// The one that has the app's name, and for notifications and shortcuts.
internal function bus(): gnome.GObject | null {
  let all = desk();
  const known = copy all.bus;
  match (known) {
    some(connection) => return connection;
    none => {}
  }
  const made = connect();
  if (made == null) return null;
  all.bus = Option.some(copy made);
  return made;
}

// The desktop's portal, for what the user decides about an app. It goes by the
// app's .desktop file, so it's told which that is before anything else.
internal const PORTAL: String = "org.freedesktop.portal.Desktop";
internal const PORTALS: String = "/org/freedesktop/portal/desktop";
internal function portal(): gnome.GObject | null {
  const connection = bus();
  let all = desk();
  if (connection == null || all.portal) return connection;
  all.portal = true;
  const app = appId();
  const known = call(in connection, PORTAL, PORTALS, "org.freedesktop.host.portal.Registry", "Register", `(${quoted(in app)}, @a{sv} {})`);
  return connection;
}

internal function variant(in text: String): gnome.GVariant {
  const made = gnome.g_variant_parse_or_null(null, text, "", "", null);
  if (made != null) return made;
  say(`Not GVariant's text: ${text}`);   // a mistake here, not the app's
  return gnome.g_variant_new_string("");
}

// What a service answers, or null when there is none or it refuses.
internal function call(in connection: gnome.GObject, in service: String, in path: String, in group: String, in method: String, in given: String): gnome.GVariant | null {
  const values = variant(in given);
  return gnome.g_dbus_connection_call_sync_or_null(connection, service, path, group, method, values, null, gnome.G_DBUS_CALL_FLAGS_NONE, 5000, null, null);
}

// Tells whoever listens to one of the app's own objects.
internal function emit(in connection: gnome.GObject, in path: String, in group: String, in signal: String, in values: String): void {
  const given = variant(in values);
  const sent = gnome.g_dbus_connection_emit_signal_or_null(connection, "", path, group, signal, given, null);
}

// Answers Get and GetAll from all the values there are.
internal function property(to: gnome.GObject, in method: String, in given: gnome.GVariant, in values: String): void {
  if (method != "Get") {
    reply(move to, `(${values},)`);
    return;
  }
  const all = variant(in values);
  const name = textIn(in given, 1);
  const value = gnome.g_variant_lookup_value(all, name, null);
  if (value == null) return;   // GIO asks only for what the interface has
  const text = gnome.g_variant_print(value, 1);
  reply(move to, `(<${String.from(text)}>,)`);
}

// Answers a call to one of the app's own objects.
internal function reply(to: gnome.GObject, in values: String): void {
  const answer = variant(in values);
  gnome.g_dbus_method_invocation_return_value(move to, answer);
}

// The text at `place` in a list of values, and the number.
internal function textIn(in values: gnome.GVariant, place: usize): String {
  const value = gnome.g_variant_get_child_value(values, place);
  return textOf(in value);
}

internal function textOf(in value: gnome.GVariant): String {
  const kind = String.from(gnome.g_variant_get_type_string(value));
  if (kind != "s" && kind != "o") return "";   // any program can call the app
  let length: usize;
  const text = gnome.g_variant_get_string(value, out length);
  return String.from(text);
}

internal function textsIn(in values: gnome.GVariant): Array<String> {
  let all = Array<String>();
  if (String.from(gnome.g_variant_get_type_string(values)) != "as") return all;
  const count = gnome.g_variant_n_children(values);
  let index: usize = 0;
  while (index < count) {
    all.push(textIn(in values, index));
    index = index + 1;
  }
  return all;
}

internal function countIn(in values: gnome.GVariant, place: usize): u32 {
  const value = gnome.g_variant_get_child_value(values, place);
  return gnome.g_variant_get_uint32(value);
}
