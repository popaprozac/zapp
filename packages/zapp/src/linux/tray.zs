// The tray: an icon with a menu, as KDE's StatusNotifierItem describes them
// over D-Bus. KDE shows it itself; GNOME needs an extension, which Ubuntu has.
// The desktop draws the icon and the menu, so what is here only answers. GNOME
// opens the menu on a click and tells of a double one, so what a click does is
// in the menu too. The panel is a window: Wayland lets no app place one by its
// icon.
@thread(main);

import names from "../shared/names.h";
import { appId, onDesktop, zapp_app_name } from "./app.zs";
import { call, connect, emit, property, reply, textIn } from "./bus.zs";
import { menuChanged, serveMenu } from "./dbusmenu.zs";
import { desk, later, say, tell, viewAt, windowAt } from "./desk.zs";
import gnome from "./gnome.h";
import { quoted } from "./notice.zs";
import { present, zapp_resize } from "./windows.zs";

const ITEM: String = "org.kde.StatusNotifierItem";
const ITEM_PLACE: String = "/StatusNotifierItem";
const MENU_PLACE: String = "/Menu";
const WATCHER: String = "org.kde.StatusNotifierWatcher";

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
  const activates = tray.menu.opens ? `<method name="Activate"><arg type="i" direction="in"/><arg type="i" direction="in"/></method><method name="ProvideXdgActivationToken"><arg type="s" direction="in"/></method>` : "";
  const item = `<node><interface name="${ITEM}">${activates}<property name="Category" type="s" access="read"/><property name="Id" type="s" access="read"/><property name="Title" type="s" access="read"/><property name="Status" type="s" access="read"/><property name="IconName" type="s" access="read"/><property name="ToolTip" type="(sa(iiay)ss)" access="read"/><property name="Menu" type="o" access="read"/><property name="ItemIsMenu" type="b" access="read"/><property name="XAyatanaLabel" type="s" access="read"/></interface></node>`;
  gnome.g_dbus_connection_register_called(connection, ITEM_PLACE, item, move (method, given, reply) => itemAsked(String.from(method), copy given, copy reply));
  serveMenu(in connection, MENU_PLACE, tray.menu);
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

// Tells the desktop that something of the icon's changed.
function changed(in signal: String, in values: String): void {
  const known = copy desk().tray.connection;
  match (known) {
    some(connection) => emit(in connection, ITEM_PLACE, ITEM, in signal, in values);
    none => {}
  }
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
    property(move to, in method, in given, `{'Category': <'ApplicationStatus'>, 'Id': <${quoted(in name)}>, 'Title': <${quoted(in name)}>, 'Status': <'Active'>, 'IconName': <${quoted(in icon)}>, 'ToolTip': <('', @a(iiay) [], ${quoted(in tip)}, '')>, 'Menu': <objectpath '${MENU_PLACE}'>, 'ItemIsMenu': <${!tray.menu.opens}>, 'XAyatanaLabel': <${quoted(in beside)}>}`);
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

export function zapp_tray_holds(menu: i32, clicks: i32): void {
  let tray = desk().tray;
  let served = tray.menu;
  served.menu = menu;
  served.opens = clicks != 0;
  const known = copy tray.connection;
  match (known) {
    some(connection) => menuChanged(in connection, MENU_PLACE, served);
    none => {}
  }
}

export function zapp_tray_menu(menu: i32): void {}   // the desktop opens it

export function zapp_tray_tip(in text: String): void {
  let tray = desk().tray;
  tray.tip = copy text;
  changed("NewToolTip", "()");
}

export function zapp_tray_title(in title: String): void {
  let tray = desk().tray;
  tray.title = copy title;
  changed("XAyatanaNewLabel", `(${quoted(in title)}, '')`);
}

export function zapp_tray_icon(in shown: String, icon: i32): i32 {
  let tray = desk().tray;
  tray.source = copy shown;
  tray.named = icon != 0;
  return draw() ? 1 : 0;
}

// False when the image can't be read.
function draw(): boolean {
  let tray = desk().tray;
  const before = tray.drawn ? copy tray.icon : "";
  const source = copy tray.source;
  const image = tray.named || source == "" ? iconToDraw(in source) : gnome.gdk_texture_new_from_filename(source, null);
  const file = image == null ? "" : drawn(in image);
  tray.drawn = file != "";
  tray.icon = tray.drawn ? file : tray.named ? copy source : "";
  if (before != "") {
    const old = gnome.g_file_new_for_path(before);
    const gone = gnome.g_file_delete(old, null, null);
  }
  changed("NewIcon", "()");
  if (tray.drawn && !tray.follows) {
    tray.follows = true;
    const style = gnome.adw_style_manager_get_default();
    gnome.adw_style_manager_on_notify_dark(style, move (self, what) => {
      if (desk().tray.drawn) draw();
    });
  }
  return source == "" || tray.icon != "";
}

// An icon the desktop wouldn't show well by itself, or null. GNOME colors any
// of its own. The others draw a file as it is, in black, and may have no icon
// of the name when GTK's theme isn't theirs.
function iconToDraw(in shown: String): gnome.GObject | null {
  const display = gnome.gdk_display_get_default();
  if (display == null || onDesktop("GNOME")) return null;
  if (shown.endsWith("-symbolic.svg")) {
    const file = gnome.g_file_new_for_path(shown);
    return gnome.gtk_icon_paintable_new_for_file(file, DRAWN, 1);
  }
  const theme = gnome.gtk_icon_theme_get_for_display(display);
  const name = gnome.gtk_icon_theme_get_theme_name(theme);
  if (!shown.endsWith("-symbolic") || String.from(name) != "Adwaita") return null;
  const direction = gnome.gtk_widget_get_default_direction();
  return gnome.gtk_icon_theme_lookup_icon(theme, shown, null, DRAWN, 1, direction, 0);
}
const DRAWN: i32 = 64;   // pixels: enough for a panel at twice the scale

// The file with the image in the panel's color, or "". GNOME's panel is dark in
// a light system too; the others' go with the system.
// shortcut: KDE's Breeze Twilight has a dark panel in a light system, draw for it when someone asks
function drawn(in image: gnome.GObject): String {
  const style = gnome.adw_style_manager_get_default();
  const dark = onDesktop("GNOME") || gnome.adw_style_manager_get_dark(style) != 0;
  const shade: f32 = dark ? 1 : 0;
  const width = gnome.gdk_paintable_get_intrinsic_width(image);
  const height = gnome.gdk_paintable_get_intrinsic_height(image);
  const size = gnome.graphene_size_t({ width: f32(width), height: f32(height) });
  const whole = gnome.graphene_rect_t({ origin: gnome.graphene_point_t({ x: 0, y: 0 }), size: size });
  const color = gnome.GdkRGBA({ red: shade, green: shade, blue: shade, alpha: 1 });
  const shot = gnome.gtk_snapshot_new();
  gnome.gtk_snapshot_push_mask(shot, gnome.GSK_MASK_MODE_ALPHA);
  gnome.gdk_paintable_snapshot(image, shot, f64(width), f64(height));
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
