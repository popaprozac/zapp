// The tray: an icon with a menu, as KDE's StatusNotifierItem describes them
// over D-Bus. KDE shows it itself; GNOME needs an extension, which Ubuntu has.
// The desktop draws the icon and the menu, so what is here only answers. GNOME
// opens the menu on a click and tells of a double one, so what a click does is
// in the menu too. The panel is a window: Wayland lets no app place one by its
// icon.
@thread(main);

import names from "../shared/names.h";
import { appId, zapp_app_name } from "./app.zs";
import { call, connect, countIn, reply, textIn, variant } from "./bus.zs";
import { LinuxItem, LinuxMenu, desk, later, say, tell, viewAt, windowAt } from "./desk.zs";
import gnome from "./gnome.h";
import { asked, chosen, menuAt } from "./menus.zs";
import { quoted } from "./notice.zs";
import { present, zapp_resize } from "./windows.zs";

const ITEM: String = "org.kde.StatusNotifierItem";
const ITEM_PLACE: String = "/StatusNotifierItem";
const MENU: String = "com.canonical.dbusmenu";
const MENU_PLACE: String = "/Menu";
const WATCHER: String = "org.kde.StatusNotifierWatcher";

// The menu's item that does what a click does, and the line after it. The
// app's own are their places and 1, since 0 is the menu itself.
const OPEN: i32 = 1000000;
const LINE: i32 = 1000001;

export function zapp_tray_show(on: i32): void {
  let tray = desk().tray;
  if (tray.shown == (on != 0)) return;
  tray.shown = on != 0;
  if (on != 0) {
    later(() => appear());   // once it has its menu
    return;
  }
  const connection = copy tray.connection;
  tray.connection = Option.none;
  match (connection) {
    some(own) => gnome.g_dbus_connection_close(own, null, null, null);
    none => {}
  }
}

function appear(): void {
  let tray = desk().tray;
  const known = copy tray.connection;
  match (known) {
    some(connection) => return;
    none => {}
  }
  if (!tray.shown) return;
  const connection = connect();
  if (connection == null) return;
  // Without Activate, GNOME opens the menu at once: it has no double click to wait for.
  const activates = tray.clicks ? `<method name="Activate"><arg type="i" direction="in"/><arg type="i" direction="in"/></method><method name="ProvideXdgActivationToken"><arg type="s" direction="in"/></method>` : "";
  const item = `<node><interface name="${ITEM}">${activates}<property name="Category" type="s" access="read"/><property name="Id" type="s" access="read"/><property name="Title" type="s" access="read"/><property name="Status" type="s" access="read"/><property name="IconName" type="s" access="read"/><property name="ToolTip" type="(sa(iiay)ss)" access="read"/><property name="Menu" type="o" access="read"/><property name="ItemIsMenu" type="b" access="read"/><property name="XAyatanaLabel" type="s" access="read"/></interface></node>`;
  const menu = `<node><interface name="${MENU}"><method name="GetLayout"><arg type="i" direction="in"/><arg type="i" direction="in"/><arg type="as" direction="in"/><arg type="u" direction="out"/><arg type="(ia{sv}av)" direction="out"/></method><method name="GetGroupProperties"><arg type="ai" direction="in"/><arg type="as" direction="in"/><arg type="a(ia{sv})" direction="out"/></method><method name="Event"><arg type="i" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="in"/><arg type="u" direction="in"/></method><method name="AboutToShow"><arg type="i" direction="in"/><arg type="b" direction="out"/></method><property name="Version" type="u" access="read"/><property name="TextDirection" type="s" access="read"/><property name="Status" type="s" access="read"/><property name="IconThemePath" type="as" access="read"/></interface></node>`;
  gnome.g_dbus_connection_register_called(connection, ITEM_PLACE, item, move (method, given, reply) => itemAsked(String.from(method), copy given, copy reply));
  gnome.g_dbus_connection_register_called(connection, MENU_PLACE, menu, move (method, given, reply) => menuAsked(String.from(method), copy given, copy reply));
  // The desktop's part may start after the app, or again.
  const number = gnome.g_dbus_connection_signal_subscribe_or_null(connection, "org.freedesktop.DBus", "org.freedesktop.DBus", "NameOwnerChanged", "/org/freedesktop/DBus", WATCHER, gnome.G_DBUS_SIGNAL_FLAGS_NONE, move (source, sender, path, group, signal, values) => {
    const change = copy values;
    if (textIn(in change, 2) != "") announce();
  });
  tray.connection = Option.some(copy connection);
  announce();
}

function announce(): void {
  const known = copy desk().tray.connection;
  match (known) {
    some(connection) => {
      const own = gnome.g_dbus_connection_get_unique_name(connection);
      if (own == null) return;
      const name = String.from(own);
      if (call(in connection, WATCHER, "/StatusNotifierWatcher", WATCHER, "RegisterStatusNotifierItem", `(${quoted(in name)},)`) == null) say("This desktop has no place for a tray icon. GNOME gets one from the extension AppIndicator and KStatusNotifierItem Support");
    }
    none => {}
  }
}

// Tells the desktop that something changed.
function changed(in path: String, in group: String, in signal: String, in values: String): void {
  const known = copy desk().tray.connection;
  match (known) {
    some(connection) => {
      const given = variant(in values);
      const sent = gnome.g_dbus_connection_emit_signal_or_null(connection, "", path, group, signal, given, null);
    }
    none => {}
  }
}

// Answers Get and GetAll from all the values there are.
function property(to: gnome.GObject, in method: String, in given: gnome.GVariant, in values: String): void {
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

function itemAsked(method: String, given: gnome.GVariant, to: gnome.GObject): void {
  let all = desk();
  if (method == "Get" || method == "GetAll") {
    const tray = all.tray;
    const app = appId();
    const name = zapp_app_name();
    const icon = tray.icon == "" ? ownIcon(in app) : copy tray.icon;
    const tip = copy tray.tip;
    const beside = copy tray.title;
    property(move to, in method, in given, `{'Category': <'ApplicationStatus'>, 'Id': <${quoted(in name)}>, 'Title': <${quoted(in name)}>, 'Status': <'Active'>, 'IconName': <${quoted(in icon)}>, 'ToolTip': <('', @a(iiay) [], ${quoted(in tip)}, '')>, 'Menu': <objectpath '${MENU_PLACE}'>, 'ItemIsMenu': <${!tray.clicks}>, 'XAyatanaLabel': <${quoted(in beside)}>}`);
    return;
  }
  if (method == "ProvideXdgActivationToken") all.token = textIn(in given, 0);
  reply(move to, "()");
  if (method == "Activate") tell(names.ZAPP_ICON, 0, 0, "");
}

function ownIcon(in app: String): String {
  const display = gnome.gdk_display_get_default();
  if (app == "" || display == null) return "application-x-executable-symbolic";
  const theme = gnome.gtk_icon_theme_get_for_display(display);
  return gnome.gtk_icon_theme_has_icon(theme, app) != 0 ? copy app : "application-x-executable-symbolic";
}

function menuAsked(method: String, given: gnome.GVariant, to: gnome.GObject): void {
  let tray = desk().tray;
  if (method == "Get" || method == "GetAll") {
    property(move to, in method, in given, "{'Version': <uint32 3>, 'TextDirection': <'ltr'>, 'Status': <'normal'>, 'IconThemePath': <@as []>}");
    return;
  }
  if (method == "GetLayout") {
    reply(move to, `(uint32 ${tray.changes}, ${layout(numberIn(in given, 0))})`);
    return;
  }
  if (method == "GetGroupProperties") {
    const wanted = gnome.g_variant_get_child_value(given, 0);
    const count = gnome.g_variant_n_children(wanted);
    let list = "";
    let index: usize = 0;
    while (index < count) {
      const item = numberIn(in wanted, index);
      list = `${list}${index == 0 ? "" : ", "}(${item}, ${looks(item)})`;
      index = index + 1;
    }
    reply(move to, `(@a(ia{sv}) [${list}],)`);
    return;
  }
  if (method == "AboutToShow") {   // the titles may be others by now
    tray.changes = tray.changes + 1;
    reply(move to, "(true,)");
    return;
  }
  reply(move to, "()");
  if (textIn(in given, 1) != "clicked") return;
  const item = numberIn(in given, 0);
  if (item == OPEN) tell(names.ZAPP_ICON, 0, 0, "");
  else chosen(tray.menu, item - 1);
}

function numberIn(in values: gnome.GVariant, place: usize): i32 {
  const value = gnome.g_variant_get_child_value(values, place);
  return gnome.g_variant_get_int32(value);
}

// An item and what's under it: its number, its looks, and those.
function layout(item: i32): String {
  const tray = desk().tray;
  let under = "";
  if (item == 0 && tray.clicks) {
    under = `<${layout(OPEN)}>`;
    match (menuAt(tray.menu)) {
      some(menu) => under = `${under}, <${layout(LINE)}>`;
      none => {}
    }
  }
  match (menuAt(tray.menu)) {
    some(menu) => {
      let index: usize = 0;
      while (index < menu.items.length) {
        const own = menu.items[index];
        const place = i32(index);
        if (own.parent == item - 1) {
          if (own.kind == names.ZAPP_ITEM) asked(tray.menu, place, own);
          under = `${under}${under == "" ? "" : ", "}<${layout(place + 1)}>`;
        }
        index = index + 1;
      }
    }
    none => {}
  }
  return `(${item}, ${looks(item)}, @av [${under}])`;
}

function looks(item: i32): String {
  if (item == 0) return "{'children-display': <'submenu'>}";
  if (item == LINE) return "{'type': <'separator'>}";
  if (item == OPEN) return `{'label': <${label(`Open ${zapp_app_name()}`)}>}`;
  match (menuAt(desk().tray.menu)) {
    some(menu) => {
      if (item < 0 || usize(item) > menu.items.length) return "@a{sv} {}";
      const own = menu.items[usize(item - 1)];
      if (own.kind == names.ZAPP_SEPARATOR) return "{'type': <'separator'>}";
      if (own.kind == names.ZAPP_SUBMENU) return `{'label': <${label(copy own.title)}>, 'children-display': <'submenu'>}`;
      const checks = (own.flags & names.ZAPP_ITEM_CHECKS) != 0;
      return `{'label': <${label(copy own.title)}>, 'enabled': <${(own.flags & names.ZAPP_ITEM_ON) != 0}>, 'visible': <${(own.flags & names.ZAPP_ITEM_HIDDEN) == 0}>, 'toggle-type': <'${checks ? "checkmark" : ""}'>, 'toggle-state': <${(own.flags & names.ZAPP_ITEM_CHECKED) != 0 ? 1 : 0}>}`;
    }
    none => return "@a{sv} {}";
  }
}

// A menu's text: one "_" there underlines the next letter.
function label(title: String): String {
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

export function zapp_tray_holds(menu: i32, clicks: i32): void {
  let tray = desk().tray;
  tray.menu = menu;
  tray.clicks = clicks != 0;
  tray.changes = tray.changes + 1;
  changed(MENU_PLACE, MENU, "LayoutUpdated", `(uint32 ${tray.changes}, 0)`);
}

export function zapp_tray_menu(menu: i32): void {}   // the desktop opens it

export function zapp_tray_tip(in text: String): void {
  let tray = desk().tray;
  tray.tip = copy text;
  changed(ITEM_PLACE, ITEM, "NewToolTip", "()");
}

export function zapp_tray_title(in title: String): void {
  let tray = desk().tray;
  tray.title = copy title;
  changed(ITEM_PLACE, ITEM, "XAyatanaNewLabel", `(${quoted(in title)}, '')`);
}

export function zapp_tray_icon(in shown: String, icon: i32): i32 {
  let tray = desk().tray;
  const before = tray.drawn ? copy tray.icon : "";
  tray.icon = shown == "" || icon != 0 ? copy shown : drawn(in shown);
  tray.drawn = icon == 0 && tray.icon != "";
  if (before != "") {
    const old = gnome.g_file_new_for_path(before);
    const gone = gnome.g_file_delete(old, null, null);
  }
  changed(ITEM_PLACE, ITEM, "NewIcon", "()");
  return shown == "" || tray.icon != "" ? 1 : 0;
}

// Where the image is in the panel's color, or "" when it can't be read. GNOME's
// panel is dark in a light system too; the others' go with the system.
function drawn(in path: String): String {
  const image = gnome.gdk_texture_new_from_filename(path, null);
  if (image == null) return "";
  const style = gnome.adw_style_manager_get_default();
  const known = gnome.g_getenv("XDG_CURRENT_DESKTOP");
  const desktop = known == null ? "" : String.from(known);
  const dark = desktop.endsWith("GNOME") || gnome.adw_style_manager_get_dark(style) != 0;
  const shade: f32 = dark ? 1 : 0;
  const size = gnome.graphene_size_t({ width: f32(gnome.gdk_texture_get_width(image)), height: f32(gnome.gdk_texture_get_height(image)) });
  const whole = gnome.graphene_rect_t({ origin: gnome.graphene_point_t({ x: 0, y: 0 }), size: size });
  const color = gnome.GdkRGBA({ red: shade, green: shade, blue: shade, alpha: 1 });
  const shot = gnome.gtk_snapshot_new();
  gnome.gtk_snapshot_push_mask(shot, gnome.GSK_MASK_MODE_ALPHA);
  gnome.gtk_snapshot_append_texture(shot, image, whole);
  gnome.gtk_snapshot_pop(shot);
  gnome.gtk_snapshot_append_color(shot, color, whole);
  gnome.gtk_snapshot_pop(shot);
  const node = gnome.gtk_snapshot_to_node(shot);
  if (node == null) return "";
  const renderer = gnome.gsk_cairo_renderer_new();
  if (gnome.gsk_renderer_realize(renderer, null, null) == 0) return "";
  const result = gnome.gsk_renderer_render_texture(renderer, node, whole);
  gnome.gsk_renderer_unrealize(renderer);
  const folder = gnome.g_get_user_runtime_dir();
  const file = `${String.from(folder)}/zapp-tray-${gnome.g_random_int()}.png`;
  return gnome.gdk_texture_save_to_png(result, file) != 0 ? file : "";
}

export function zapp_panel(number: i32, view: i32): void {
  match (viewAt(number, view)) {
    some(own) => {
      if (own.width <= 0) return;
      zapp_resize(number, own.width, own.height);
      match (windowAt(number)) {
        some(found) => {
          let window = found;
          if (window.panel == view) return;
          window.panel = view;
          window.looked = false;
          present(window);
        }
        none => {}
      }
    }
    none => {}
  }
}

export function zapp_panel_close(number: i32): void {
  match (windowAt(number)) {
    some(found) => {
      let window = found;
      window.panel = -1;
      gnome.gtk_widget_set_visible(window.handle, 0);
    }
    none => {}
  }
}
