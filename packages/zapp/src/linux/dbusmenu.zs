// Menus the desktop draws, as com.canonical.dbusmenu describes them over
// D-Bus: the tray's, and the one of the app's icon in the dock.
@thread(main);

import names from "../shared/names.h";
import { zapp_app_name } from "./app.zs";
import { emit, property, reply, textIn } from "./bus.zs";
import { LinuxItem, LinuxServed, tell } from "./desk.zs";
import gnome from "./gnome.h";
import { asked, chosen, menuAt } from "./menus.zs";
import { quoted } from "./notice.zs";

const MENU: String = "com.canonical.dbusmenu";

// The tray's item that does what a click does, and the line after it. The
// app's own are their places and 1, since 0 is the menu itself.
const OPEN: i32 = 1000000;
const LINE: i32 = 1000001;

// Answers for the menu at `path`, for as long as the connection is open.
internal function serveMenu(in connection: gnome.GObject, in path: String, menu: LinuxServed): void {
  const about = `<node><interface name="${MENU}"><method name="GetLayout"><arg type="i" direction="in"/><arg type="i" direction="in"/><arg type="as" direction="in"/><arg type="u" direction="out"/><arg type="(ia{sv}av)" direction="out"/></method><method name="GetGroupProperties"><arg type="ai" direction="in"/><arg type="as" direction="in"/><arg type="a(ia{sv})" direction="out"/></method><method name="Event"><arg type="i" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="in"/><arg type="u" direction="in"/></method><method name="EventGroup"><arg type="a(isvu)" direction="in"/><arg type="ai" direction="out"/></method><method name="AboutToShow"><arg type="i" direction="in"/><arg type="b" direction="out"/></method><method name="AboutToShowGroup"><arg type="ai" direction="in"/><arg type="ai" direction="out"/><arg type="ai" direction="out"/></method><property name="Version" type="u" access="read"/><property name="TextDirection" type="s" access="read"/><property name="Status" type="s" access="read"/><property name="IconThemePath" type="as" access="read"/></interface></node>`;
  gnome.g_dbus_connection_register_called(connection, path, about, move (method, given, reply) => menuAsked(menu, String.from(method), copy given, copy reply));
}

// Another menu is there, or its items' titles or states have changed.
internal function menuChanged(in connection: gnome.GObject, in path: String, menu: LinuxServed): void {
  let served = menu;
  served.changes = served.changes + 1;
  emit(in connection, in path, MENU, "LayoutUpdated", `(uint32 ${served.changes}, 0)`);
}

function menuAsked(menu: LinuxServed, method: String, given: gnome.GVariant, to: gnome.GObject): void {
  let served = menu;
  if (method == "Get" || method == "GetAll") {
    property(move to, in method, in given, "{'Version': <uint32 3>, 'TextDirection': <'ltr'>, 'Status': <'normal'>, 'IconThemePath': <@as []>}");
    return;
  }
  if (method == "GetLayout") {
    reply(move to, `(uint32 ${served.changes}, ${layout(served, numberIn(in given, 0))})`);
    return;
  }
  if (method == "GetGroupProperties") {
    const wanted = gnome.g_variant_get_child_value(given, 0);
    const count = gnome.g_variant_n_children(wanted);
    let list = "";
    let index: usize = 0;
    while (index < count) {
      const item = numberIn(in wanted, index);
      list = `${list}${index == 0 ? "" : ", "}(${item}, ${looks(served, item)})`;
      index = index + 1;
    }
    reply(move to, `(@a(ia{sv}) [${list}],)`);
    return;
  }
  if (method == "AboutToShow") {   // the titles may be others by now
    served.changes = served.changes + 1;
    reply(move to, "(true,)");
    return;
  }
  // Libraries that see version 3 ask for several at once, even for one.
  if (method == "AboutToShowGroup") {
    served.changes = served.changes + 1;
    reply(move to, "([0], @ai [])");
    return;
  }
  if (method == "EventGroup") {
    reply(move to, "(@ai [],)");
    const events = gnome.g_variant_get_child_value(given, 0);
    const count = gnome.g_variant_n_children(events);
    let index: usize = 0;
    while (index < count) {
      const event = gnome.g_variant_get_child_value(events, index);
      happened(served, in event);
      index = index + 1;
    }
    return;
  }
  reply(move to, "()");
  happened(served, in given);
}

// An item's number, and what the user did with it.
function happened(served: LinuxServed, in event: gnome.GVariant): void {
  if (textIn(in event, 1) != "clicked") return;
  const item = numberIn(in event, 0);
  if (item == OPEN) tell(names.ZAPP_ICON, 0, 0, "");
  else chosen(served.menu, item - 1);
}

function numberIn(in values: gnome.GVariant, place: usize): i32 {
  const value = gnome.g_variant_get_child_value(values, place);
  return gnome.g_variant_get_int32(value);
}

// An item and what's under it: its number, its looks, and those.
function layout(served: LinuxServed, item: i32): String {
  let under = "";
  if (item == 0 && served.opens) {
    under = `<${layout(served, OPEN)}>`;
    match (menuAt(served.menu)) {
      some(menu) => under = `${under}, <${layout(served, LINE)}>`;
      none => {}
    }
  }
  match (menuAt(served.menu)) {
    some(menu) => {
      let index: usize = 0;
      while (index < menu.items.length) {
        const own = menu.items[index];
        const place = i32(index);
        if (own.parent == item - 1) {
          if (own.kind == names.ZAPP_ITEM) asked(served.menu, place, own);
          under = `${under}${under == "" ? "" : ", "}<${layout(served, place + 1)}>`;
        }
        index = index + 1;
      }
    }
    none => {}
  }
  return `(${item}, ${looks(served, item)}, @av [${under}])`;
}

function looks(served: LinuxServed, item: i32): String {
  if (item == 0) return "{'children-display': <'submenu'>}";
  if (item == LINE) return "{'type': <'separator'>}";
  if (item == OPEN) return `{'label': <${label(served, `Open ${zapp_app_name()}`)}>}`;
  match (menuAt(served.menu)) {
    some(menu) => {
      if (item < 0 || usize(item) > menu.items.length) return "@a{sv} {}";
      const own = menu.items[usize(item - 1)];
      if (own.kind == names.ZAPP_SEPARATOR) return "{'type': <'separator'>}";
      // The desktop draws it, so only an icon its theme has.
      const named = copy own.icon;
      const icon = named == "" || named.startsWith("/") ? "" : `, 'icon-name': <${quoted(in named)}>`;
      if (own.kind == names.ZAPP_SUBMENU) return `{'label': <${label(served, copy own.title)}>, 'children-display': <'submenu'>${icon}}`;
      const mark = (own.flags & names.ZAPP_ITEM_RADIO) != 0 ? "radio" : (own.flags & names.ZAPP_ITEM_CHECKS) != 0 ? "checkmark" : "";
      return `{'label': <${label(served, copy own.title)}>, 'enabled': <${(own.flags & names.ZAPP_ITEM_ON) != 0}>, 'visible': <${(own.flags & names.ZAPP_ITEM_HIDDEN) == 0}>, 'toggle-type': <'${mark}'>, 'toggle-state': <${(own.flags & names.ZAPP_ITEM_CHECKED) != 0 ? 1 : 0}>${icon}}`;
    }
    none => return "@a{sv} {}";
  }
}

// An item's title, with each "_" doubled where one underlines the next letter.
function label(served: LinuxServed, title: String): String {
  if (!served.marks) return quoted(in title);
  let text = "";
  let start: usize = 0;
  let index: usize = 0;
  while (index < title.byteLength) {
    if (title.byteAt(index) == 95) {
      text = `${text}${title.copyBytes(start, index)}__`;
      start = index + 1;
    }
    index = index + 1;
  }
  return quoted(`${text}${title.copyBytes(start, title.byteLength)}`);
}
