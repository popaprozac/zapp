// The menus: the button in each window's title bar, views' context menus and
// pages' menus. A menu is a list Z describes, made into GTK's each time it
// opens, so its titles are always the current ones.
@thread(main);

import math from "std/math";
import names from "../shared/names.h";
import { appImage } from "./app.zs";
import { LinuxItem, LinuxMenu, LinuxWindow, desk, later, tell, viewAt, viewOf, windowAt } from "./desk.zs";
import gnome from "./gnome.h";
import { setIcon } from "./icons.zs";

internal function menuAt(number: i32): Option<LinuxMenu> {
  const all = desk();
  if (number <= 0 || usize(number) >= all.menus.length) return Option.none;
  return all.menus[usize(number)];
}

function isFree(number: i32): boolean {
  match (menuAt(number)) {
    some(menu) => return false;
    none => return true;
  }
}

export function zapp_menu_new(): i32 {
  let all = desk();
  let number: usize = 1;   // 0 is none
  while (number < all.menus.length && !isFree(i32(number))) {
    number = number + 1;
  }
  const menu = new LinuxMenu({ items: Array<LinuxItem>() });
  if (number == all.menus.length) all.menus.push(Option.some(menu));
  else all.menus[number] = Option.some(menu);
  return i32(number);
}

export function zapp_menu_add(number: i32, parent: i32, kind: i32, in title: String, flags: i32): i32 {
  match (menuAt(number)) {
    some(found) => {
      let menu = found;
      menu.items.push(new LinuxItem({ kind: kind, parent: parent, title: copy title, flags: flags, key: 0, modifiers: 0, standard: false, icon: "", picture: null, tip: "" }));
      return i32(menu.items.length) - 1;
    }
    none => return -1;
  }
}

function itemAt(number: i32, item: i32): Option<LinuxItem> {
  match (menuAt(number)) {
    some(menu) => {
      if (item < 0 || usize(item) >= menu.items.length) return Option.none;
      const own = menu.items[usize(item)];
      return Option.some(own);
    }
    none => return Option.none;
  }
}

export function zapp_menu_icon(number: i32, item: i32, glyph: i32, in icon: String): i32 {
  match (itemAt(number, item)) {
    some(found) => {
      let own = found;
      own.icon = "";
      own.picture = null;
      if (glyph != 0) {
        own.icon = copy icon;
        return 1;
      }
      const picture = appImage(icon);
      own.picture = picture;
      return picture != null ? 1 : 0;
    }
    none => return 1;
  }
}

export function zapp_menu_tip(number: i32, item: i32, in tip: String): void {
  match (itemAt(number, item)) {
    some(found) => {
      let own = found;
      own.tip = copy tip;
    }
    none => {}
  }
}

export function zapp_menu_keys(number: i32, item: i32, in shown: String, key: i32, modifiers: i32): void {
  match (itemAt(number, item)) {
    some(found) => {
      let own = found;
      own.key = key;
      own.modifiers = modifiers;
      if (key != 0) return;
      let value: u32;   // a standard item's, from words.zs
      let state: i32;
      if (gnome.gtk_accelerator_parse(shown, out value, out state) == 0) return;
      own.key = i32(value);
      own.modifiers = modifiersFrom(state);
      own.standard = true;
    }
    none => {}
  }
}

export function zapp_menu_item(in title: String, flags: i32): void {
  const showing = desk().showing;
  match (showing) {
    some(found) => {
      let item = found;
      item.title = copy title;
      item.flags = flags;
    }
    none => {}
  }
}

export function zapp_menu_drop(number: i32): void {
  let all = desk();
  if (!isFree(number)) all.menus[usize(number)] = Option.none;
}

// Zapp's modifiers, from GDK's, and GDK's from Zapp's.
internal function modifiersFrom(state: i32): i32 {
  return ((state & gnome.GDK_CONTROL_MASK) != 0 ? names.ZAPP_CONTROL : 0) | ((state & gnome.GDK_SHIFT_MASK) != 0 ? names.ZAPP_SHIFT : 0) | ((state & gnome.GDK_ALT_MASK) != 0 ? names.ZAPP_ALT : 0);
}

internal function stateOf(modifiers: i32): i32 {
  return ((modifiers & names.ZAPP_CONTROL) != 0 ? gnome.GDK_CONTROL_MASK : 0) | ((modifiers & names.ZAPP_SHIFT) != 0 ? gnome.GDK_SHIFT_MASK : 0) | ((modifiers & names.ZAPP_ALT) != 0 ? gnome.GDK_ALT_MASK : 0);
}

internal function chosen(menu: i32, item: i32): void {
  let all = desk();
  if (all.popped == menu) {
    all.picked = item;
    return;
  }
  all.token = leaveNow();
  later(move () => {   // once the menu has closed
    tell(names.ZAPP_CHOSEN, menu, item, "");
    let after = desk();
    after.token = "";
  });
}

// The desktop's leave for the item to bring a window forward. It has to be
// asked for while the menu is there, or the click no longer counts.
function leaveNow(): String {
  const display = gnome.gdk_display_get_default();
  if (display == null || String.from(gnome.gdk_display_get_name(display)).startsWith(":")) return "";   // X11 needs none
  const leave = gnome.g_app_launch_context_get_startup_notify_id(gnome.gdk_display_get_app_launch_context(display), null, null);
  return leave == null ? "" : String.from(leave);
}

// The items under `parent`, as GTK's. `ask` lets Z change each before it shows.
function fill(number: i32, in menu: LinuxMenu, parent: i32, in actions: gnome.GObject, ask: boolean): gnome.GObject {
  const all = gnome.g_menu_new();
  let part = gnome.g_menu_new();   // between two separators
  let index: usize = 0;
  while (index < menu.items.length) {
    const item = menu.items[index];
    const place = i32(index);
    index = index + 1;
    if (item.parent == parent) {
      if (item.kind == names.ZAPP_SEPARATOR) {
        endPart(in all, in part);
        part = gnome.g_menu_new();
      } else if (item.kind == names.ZAPP_SUBMENU) {
        const under = fill(number, in menu, place, in actions, ask);
        const made = gnome.g_menu_item_new_submenu(item.title, under);
        mark(in made, place);
        gnome.g_menu_append_item(part, made);
      } else {
        addItem(number, place, item, in part, in actions, ask);
      }
    }
  }
  endPart(in all, in part);
  return all;
}

function endPart(in all: gnome.GObject, in part: gnome.GObject): void {
  if (gnome.g_menu_model_get_n_items(part) > 0) gnome.g_menu_append_section_or_null(all, "", part);
}

// Lets Z change an item before it shows.
internal function asked(menu: i32, place: i32, item: LinuxItem): void {
  let all = desk();
  all.showing = Option.some(item);
  tell(names.ZAPP_SHOWS, menu, place, "");
  all.showing = Option.none;
}

function addItem(menu: i32, place: i32, item: LinuxItem, in part: gnome.GObject, in actions: gnome.GObject, ask: boolean): void {
  if (ask) asked(menu, place, item);
  if ((item.flags & names.ZAPP_ITEM_HIDDEN) != 0) return;
  const name = `i${place}`;
  const radio = (item.flags & names.ZAPP_ITEM_RADIO) != 0;
  const action = if (radio) {   // GTK draws one for an action with a text, chosen while that is the item's
    const now = gnome.g_variant_new_string((item.flags & names.ZAPP_ITEM_CHECKED) != 0 ? "on" : "off");
    const text = gnome.g_variant_get_type(now);
    select gnome.g_simple_action_new_stateful(name, text, now);
  } else if ((item.flags & names.ZAPP_ITEM_CHECKS) != 0) {
    const checked = gnome.g_variant_new_boolean((item.flags & names.ZAPP_ITEM_CHECKED) != 0 ? 1 : 0);
    select gnome.g_simple_action_new_stateful(name, null, checked);
  } else {
    select gnome.g_simple_action_new(name, null);
  };
  gnome.g_simple_action_set_enabled(action, (item.flags & names.ZAPP_ITEM_ON) != 0 ? 1 : 0);
  gnome.g_simple_action_on_activate(action, move (self, value) => chosen(menu, place));
  gnome.g_action_map_add_action(actions, action);
  const made = gnome.g_menu_item_new(item.title, `m.${name}`);
  mark(in made, place);
  if (radio) {
    const wanted = gnome.g_variant_new_string("on");
    gnome.g_menu_item_set_action_and_target_value(made, `m.${name}`, wanted);
  }
  if (item.key != 0) {
    const keys = gnome.gtk_accelerator_name(u32(item.key), stateOf(item.modifiers));
    const text = String.from(keys);
    const shown = gnome.g_variant_new_string(text);
    gnome.g_menu_item_set_attribute_value(made, "accel", shown);
  }
  gnome.g_menu_append_item(part, made);
}

// GTK hides the icon of an item that has a title, and has no hints. So the
// icon it gets only says which item it is, for `dressItems`: a file's, named
// by the item's place.
function mark(in made: gnome.GObject, place: i32): void {
  const file = gnome.g_file_new_for_path(`/${place}`);
  const icon = gnome.g_file_icon_new(file);
  gnome.g_menu_item_set_icon(made, icon);
}

// Gives the items GTK made under `under` their icons and hints.
function dressItems(menu: LinuxMenu, in under: gnome.GObject): void {
  let child = gnome.gtk_widget_get_first_child(under);
  while (true) {
    const own = child;
    if (own == null) return;
    if (String.from(gnome.gtk_widget_get_css_name(own)) == "image") {
      const icon = gnome.gtk_image_get_gicon(own);
      if (icon != null) {
        const path = gnome.g_file_peek_path(gnome.g_file_icon_get_file(icon));
        if (path != null) dressItem(menu, String.from(path), copy own, in under);
      }
    } else {
      dressItems(menu, in own);
    }
    child = gnome.gtk_widget_get_next_sibling(own);
  }
}

function dressItem(menu: LinuxMenu, mark: String, image: gnome.GObject, in row: gnome.GObject): void {
  let index: usize = 0;
  while (index < menu.items.length && mark != `/${index}`) {
    index = index + 1;
  }
  if (index == menu.items.length) return;
  const item = menu.items[index];
  if (item.tip != "") gnome.gtk_widget_set_tooltip_text_or_null(row, item.tip);
  const picture = item.picture;
  const icon = copy item.icon;
  if (picture != null) gnome.gtk_image_set_from_paintable(image, picture);
  else setIcon(image, in icon);
  // Without an icon of its own, it still has room for one beside those that do.
  if (!hasIcons(menu, item.parent)) return;
  gnome.gtk_widget_set_margin_end(image, 6);
  gnome.gtk_widget_set_visible(image, 1);
}

function hasIcons(menu: LinuxMenu, parent: i32): boolean {
  for (const item of menu.items) {
    if (item.parent == parent && (item.flags & names.ZAPP_ITEM_HIDDEN) == 0 && (item.icon != "" || item.picture != null)) return true;
  }
  return false;
}

function popoverOf(number: i32, ask: boolean): gnome.GObject {
  const actions = gnome.g_simple_action_group_new();
  const model = match (menuAt(number)) {
    some(menu) => fill(number, in menu, -1, in actions, ask);
    none => gnome.g_menu_new();
  };
  const popover = gnome.gtk_popover_menu_new_from_model(model);
  gnome.gtk_widget_insert_action_group(popover, "m", actions);
  match (menuAt(number)) {
    some(menu) => gnome.gtk_widget_on_map(popover, move (self) => dressItems(menu, in self));   // GTK hides them again up to then
    none => {}
  }
  return popover;
}

// The menu of the window's title bar, or 0.
function barOf(number: i32): i32 {
  match (windowAt(number)) {
    some(window) => return window.menu == 0 ? desk().bar : window.menu < 0 ? 0 : window.menu;
    none => return 0;
  }
}

// The title bar's button, which a window has while it has a menu bar.
internal function showBar(number: i32): void {
  match (windowAt(number)) {
    some(found) => {
      let window = found;
      const wanted = barOf(number) != 0;
      const bar = copy window.bar;
      match (bar) {
        some(button) => {
          if (wanted) return;
          if (window.top == names.ZAPP_TITLED) gnome.adw_header_bar_remove(window.header, button);
          else gnome.gtk_box_remove(window.floats, button);
          window.bar = Option.none;
        }
        none => {
          if (!wanted) return;
          const button = gnome.gtk_menu_button_new();
          gnome.gtk_menu_button_set_icon_name(button, "open-menu-symbolic");
          gnome.gtk_menu_button_set_primary(button, 1);   // F10 opens it
          gnome.gtk_widget_set_tooltip_text_or_null(button, "Main Menu");
          gnome.gtk_menu_button_set_create_popup_func(button, move (self) => {
            const popover = popoverOf(barOf(number), true);
            gnome.gtk_menu_button_set_popover(self, popover);
          });
          if (window.top == names.ZAPP_TITLED) gnome.adw_header_bar_pack_end(window.header, button);
          else gnome.gtk_box_prepend(window.floats, button);
          window.bar = Option.some(button);
        }
      }
      if (window.top != names.ZAPP_TITLED) later(move () => { tell(names.ZAPP_RESIZED, number, -1, ""); });   // the buttons are over more, or less
    }
    none => {}
  }
}

export function zapp_menu_bar(window: i32, menu: i32): void {
  match (windowAt(window)) {
    some(found) => {
      let own = found;
      own.menu = menu == 0 ? -1 : menu;
      showBar(window);
      return;
    }
    none => {}
  }
  let all = desk();
  all.bar = menu;
  let number: i32 = 1;
  while (usize(number) < all.windows.length) {
    showBar(number);
    number = number + 1;
  }
}

// Whether the key ran an item of the window's menu bar. Before what has the keyboard gets
// it, only the app's own: Copy there and in the field would copy twice.
internal function menuKey(window: i32, key: i32, modifiers: i32, before: boolean): boolean {
  const bar = barOf(window);
  match (menuAt(bar)) {
    some(menu) => {
      let index: usize = 0;
      while (index < menu.items.length) {
        const item = menu.items[index];
        if (item.key == key && item.modifiers == modifiers && !(before && item.standard) && tell(names.ZAPP_KEY, bar, i32(index), "") != 0) return true;
        index = index + 1;
      }
      return false;
    }
    none => return false;
  }
}

// Opens a menu at a point of `under`, or below this much of it from there.
function popUp(popover: gnome.GObject, in under: gnome.GObject, x: f64, y: f64, width: i32 = 1, height: i32 = 1): void {
  gnome.gtk_widget_set_parent(popover, under);
  gnome.gtk_popover_set_pointing_to(popover, gnome.GdkRectangle({ x: i32(math.floor(x)), y: i32(math.floor(y)), width: width, height: height }));
  gnome.gtk_popover_set_has_arrow(popover, 0);
  gnome.gtk_widget_set_halign(popover, gnome.GTK_ALIGN_START);
  gnome.gtk_popover_on_closed(popover, move (self) => {
    let all = desk();
    all.waits = false;
    const closed = copy self;
    gnome.g_idle_add_full(gnome.G_PRIORITY_DEFAULT_IDLE, move () => {
      gnome.gtk_widget_unparent(closed);
      return 0;
    });
  });
  gnome.gtk_popover_popup(popover);
}

// A right click on a view with a menu: whether one opened.
internal function askMenu(window: i32, view: i32, x: f64, y: f64): boolean {
  const menu = tell(names.ZAPP_MENU, window, view, "");
  if (menu == 0) return false;
  match (viewAt(window, view)) {
    some(own) => popUp(popoverOf(menu, true), in own.outer, x, y);
    none => {}
  }
  return true;
}

export function zapp_menu_open(menu: i32, number: i32, view: i32, placed: i32, x: f32, y: f32): void {
  later(move () => openNow(menu, number, view, placed != 0, f64(x), f64(y)));
}

function openNow(menu: i32, number: i32, view: i32, placed: boolean, x: f64, y: f64): void {
  if (isFree(menu)) return;
  match (windowAt(number)) {
    some(window) => {
      if (!window.shown) return;
      if (view < 0) {
        const at = underPointer(in window);
        popUp(popoverOf(menu, true), in window.root, at.x, at.y);
        return;
      }
    }
    none => return;
  }
  match (viewAt(number, view)) {
    some(own) => {
      let about;
      if (placed) popUp(popoverOf(menu, true), in own.outer, x, y);
      else if (gnome.gtk_widget_compute_bounds(own.outer, own.outer, out about) != 0) popUp(popoverOf(menu, true), in own.outer, f64(about.origin.x), f64(about.origin.y), i32(math.floor(about.size.width)), i32(math.floor(about.size.height)));   // (0, 0) is inside its padding
    }
    none => {}
  }
}

struct Spot {
  x: f64;
  y: f64;
}

// Waits for the user's choice: Zapp's answer is due when this returns.
export function zapp_menu_pop(menu: i32, number: i32, placed: i32, x: f32, y: f32): i32 {
  match (windowAt(number)) {
    some(window) => {
      const at = placed != 0 ? inPage(in window, x, y) : underPointer(in window);
      let all = desk();
      all.popped = menu;
      all.picked = -1;
      all.waits = true;
      popUp(popoverOf(menu, false), in window.root, at.x, at.y);
      while (all.waits) {
        gnome.g_main_context_iteration(null, 1);
      }
      let more = 4;   // the choice comes after the close
      while (more > 0) {
        gnome.g_main_context_iteration(null, 0);
        more = more - 1;
      }
      all.popped = 0;
      return all.picked;
    }
    none => return -1;
  }
}

// (x, y) in the page with the focus, or in the window's first.
function inPage(in window: LinuxWindow, x: f32, y: f32): Spot {
  const focused = viewOf(window.number);
  let page: i32 = -1;
  let index: i32 = 0;
  while (usize(index) < window.views.length) {
    if (isPage(window.number, index) && (page < 0 || index == focused)) page = index;
    index = index + 1;
  }
  match (viewAt(window.number, page)) {
    some(own) => {
      let about;
      if (gnome.gtk_widget_compute_bounds(own.outer, window.root, out about) == 0) return Spot({ x: f64(x), y: f64(y) });
      const zoom = gnome.webkit_web_view_get_zoom_level(own.inner);
      return Spot({ x: f64(about.origin.x) + f64(x) * zoom, y: f64(about.origin.y) + f64(y) * zoom });
    }
    none => return Spot({ x: f64(x), y: f64(y) });
  }
}

internal function isPage(window: i32, view: i32): boolean {
  match (viewAt(window, view)) {
    some(own) => {
      match (own.web) {
        some(page) => return true;
        none => return false;
      }
    }
    none => return false;
  }
}

function underPointer(in window: LinuxWindow): Spot {
  let x: f64 = 0;
  let y: f64 = 0;
  const surface = gnome.gtk_native_get_surface(window.handle);
  const display = gnome.gdk_display_get_default();
  if (surface == null || display == null) return Spot({ x: x, y: y });
  const seat = gnome.gdk_display_get_default_seat(display);
  if (seat == null) return Spot({ x: x, y: y });
  const pointer = gnome.gdk_seat_get_pointer(seat);
  if (pointer == null) return Spot({ x: x, y: y });
  let state: i32;
  gnome.gdk_surface_get_device_position(surface, pointer, out x, out y, out state);
  let left: f64;
  let top: f64;
  gnome.gtk_native_get_surface_transform(window.handle, out left, out top);
  let about;
  if (gnome.gtk_widget_compute_bounds(window.root, window.handle, out about) == 0) return Spot({ x: x - left, y: y - top });
  return Spot({ x: x - left - f64(about.origin.x), y: y - top - f64(about.origin.y) });
}

export function zapp_edits(number: i32): i32 {
  match (windowAt(number)) {
    some(window) => return gnome.gtk_window_get_focus(window.handle) != null ? 1 : 0;
    none => return 0;
  }
}

export function zapp_edit(number: i32, what: i32): void {
  match (windowAt(number)) {
    some(window) => {
      const focus = gnome.gtk_window_get_focus(window.handle);
      if (focus == null) return;
      const own = what == names.ZAPP_UNDO ? "text.undo" : what == names.ZAPP_REDO ? "text.redo" : what == names.ZAPP_CUT ? "clipboard.cut" : what == names.ZAPP_COPY ? "clipboard.copy" : what == names.ZAPP_PASTE ? "clipboard.paste" : "selection.select-all";
      const page = what == names.ZAPP_UNDO ? "Undo" : what == names.ZAPP_REDO ? "Redo" : what == names.ZAPP_CUT ? "Cut" : what == names.ZAPP_COPY ? "Copy" : what == names.ZAPP_PASTE ? "Paste" : "SelectAll";
      if (isPage(number, viewOf(number))) gnome.webkit_web_view_execute_editing_command(focus, page);
      else gnome.gtk_widget_activate_action_variant(focus, own, null);
    }
    none => {}
  }
}
