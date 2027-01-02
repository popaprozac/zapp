// The windows, their keys and the loop, on GTK 4 and libadwaita.
@thread(main);

import { build } from "std/build";
import fs from "std/fs";
import math from "std/math";
import { TextBuffer } from "std/text";
import console from "../console.zs";
import names from "../shared/names.h";
import { appId, executable, zapp_app_name } from "./app.zs";
import { Key, LinuxView, LinuxWindow, VIEW, desk, forgetInks, isScroll, later, loadRules, openDesk, presenterOf, say, tell, tellNumber, viewAt, viewIn, viewOf, windowAt } from "./desk.zs";
import gnome from "./gnome.h";
import { menuKey, modifiersFrom, showBar } from "./menus.zs";
import { givenLeave, onlyCopy } from "./opened.zs";
import { joinSession } from "./session.zs";
import { isCommand, keyNamed } from "./words.zs";

export function zapp_start(): void {
  const first = onlyCopy(opened, zapp_come_forward);
  const id = appId();   // how the desktop knows whose windows these are, by the .desktop file with that name
  gnome.g_set_prgname(id == "" ? zapp_app_name() : id);
  endOldHelpers();
  gnome.adw_init();
  openDesk();
  let all = desk();
  if (first != null) all.bus = Option.some(copy first);
  all.begun = givenLeave() != "";
  const display = gnome.gdk_display_get_default();
  if (display == null) return;
  gnome.gtk_style_context_add_provider_for_display(display, all.sheet, u32(gnome.GTK_STYLE_PROVIDER_PRIORITY_APPLICATION));
  const style = gnome.adw_style_manager_get_default();
  gnome.adw_style_manager_on_notify_dark(style, move (self, what) => systemChanged());
  gnome.adw_style_manager_on_notify_accent_color(style, move (self, what) => systemChanged());   // for canvases: the rest follows by itself
  gnome.adw_style_manager_on_notify_high_contrast(style, move (self, what) => systemChanged());
  const monitors = gnome.gdk_display_get_monitors(display);
  gnome.g_list_model_on_items_changed(monitors, move (self, at, gone, come) => systemChanged());
}

// With a link or a file's path, or "" when the user only opened the app again.
function opened(link: String): void {
  const all = desk();
  let shows: i32 = 0;
  for (const each of all.windows) {
    match (each) {
      some(window) => {
        if (window.shown) shows = 1;
      }
      none => {}
    }
  }
  zapp_come_forward();
  tell(names.ZAPP_OPENED, 0, shows, link);
}

function systemChanged(): void {
  forgetInks();
  tell(names.ZAPP_SYSTEM, 0, 0, "");
}

export function zapp_listen(listener: @thread(main) (kind: i32, window: i32, view: i32) => i32): void {
  let all = desk();
  all.listener = Option.some(listener);
}

export function zapp_event_text(): String {
  return copy desk().told;
}

export function zapp_event_number(): f64 {
  return desk().number;
}

export function zapp_event_place(): f64 {
  return desk().place;
}

export function zapp_event_time(): f64 {
  return desk().time;
}

export function zapp_run(): void {
  joinSession();
  gnome.g_main_loop_run(desk().loop);
}

export function zapp_stop(): void {
  gnome.g_main_loop_quit(desk().loop);
}

// In this process, whose name on D-Bus goes with its connection. A new one
// would end with this one: the desktop runs an app as a service, and ends all
// that it started.
export function zapp_start_again(): void {
  const own = executable();
  const gone = " (deleted)";   // a newer version is installed there
  const path = own.endsWith(gone) ? own.copyBytes(0, own.byteLength - gone.byteLength) : copy own;
  gnome.g_exec(path);
  console.log(`${path} couldn't be started again`);
}

// A web page's helper processes from the run before are still this process's own,
// and each stays listed after it ends until its end is asked for.
function endOldHelpers(): void {
  match (attempt fs.readText("/proc/thread-self/children")) {
    success(old) => {
      let id: i32 = 0;
      let at: usize = 0;
      while (at < old.byteLength) {   // "2572 2573 ", with a space after each
        const byte = old.byteAt(at);
        at = at + 1;
        if (byte != 32) {
          id = id * 10 + i32(byte) - 48;
          continue;
        }
        gnome.g_child_watch_add_full(0, id, (process, status) => {});
        id = 0;
      }
    }
    failure(error) => {}   // a kernel without the list
  }
}

export function zapp_wake(): void {
  later(move () => { tell(names.ZAPP_LATER, 0, 0, ""); });
}

export function zapp_watch(descriptor: i32): void {
  gnome.g_unix_fd_add_full(0, descriptor, gnome.G_IO_IN, move (source, condition) => {
    tell(names.ZAPP_AWAKE, 0, 0, "");
    return 1;
  });
}

// A canvas puts each view exactly where Zapp's layout says. `view` is the view
// it belongs to, -1 for a window's own, or a row's that has none.
internal function canvas(window: i32, view: i32, role: gnome.GtkAccessibleRole): gnome.GObject {
  const made = gnome.gtk_fixed_new_with_role(role);
  gnome.gtk_widget_set_layout(made, move (self, across) => canvasSize(window, view, across == gnome.GTK_ORIENTATION_HORIZONTAL), move (self, width, height) => place(copy self, window, view, width, height));
  gnome.gtk_widget_set_overflow(made, gnome.GTK_OVERFLOW_VISIBLE);   // GtkFixed clips
  return made;
}

// What a canvas asks for: nothing, but in what sizes itself by its content.
function canvasSize(window: i32, view: i32, across: boolean): i32 {
  match (viewAt(window, view)) {
    some(own) => {
      match (viewAt(window, own.parent)) {
        some(around) => {
          const scrolls = isScroll(around.kind);
          if (!scrolls && around.kind != names.ZAPP_POPOVER && around.kind != names.ZAPP_SHEET) return 0;
          if (scrolls && across != (around.kind == names.ZAPP_SCROLL_ACROSS)) return 0;
          const length = across ? own.width : own.height;
          if (scrolls && length <= (across ? around.width : around.height)) return whole(length);   // or half a pixel would show a scroll bar
          return whole(-math.floor(-length));
        }
        none => return 0;
      }
    }
    none => return 0;
  }
}

function place(self: gnome.GObject, window: i32, view: i32, width: i32, height: i32): void {
  if (view < 0 && resized(window, f32(width), f32(height))) {
    tell(names.ZAPP_RESIZED, window, -1, "");
    later(move () => { if (isOpen(window)) changed(window); });   // GTK is in the middle of placing
  }
  let edge: f32 = 0;   // a border takes no room from what is in it
  match (viewAt(window, view)) {
    some(own) => edge = own.edge;
    none => {}
  }
  let next = gnome.gtk_widget_get_first_child(self);
  while (true) {
    const child = next;
    if (child == null) return;
    const number = gnome.g_object_get_data(child, VIEW);
    match (viewAt(window, i32(number) - 1)) {
      some(found) => {
        if (gnome.gtk_widget_should_layout(child) != 0) placeOne(child, in found, edge);
      }
      none => {}
    }
    next = gnome.gtk_widget_get_next_sibling(child);
  }
}

function placeOne(in child: gnome.GObject, in view: LinuxView, edge: f32): void {
  // GTK wants a widget measured before it's placed.
  measure(child, gnome.GTK_ORIENTATION_HORIZONTAL, -1);
  measure(child, gnome.GTK_ORIENTATION_VERTICAL, -1);
  // A layer is a point: GTK draws nothing in one with no size, and a larger one would take the clicks on what is under it.
  const layer = view.kind == names.ZAPP_LAYER;
  const left = nearest(view.x);
  const top = nearest(view.y);
  const wide = layer ? 1 : whole(nearest(view.x + view.width) - left);
  const tall = layer ? 1 : whole(nearest(view.y + view.height) - top);
  const at = gnome.graphene_point_t({ x: left - edge, y: top - edge });
  let moved = gnome.gsk_transform_translate(null, at);
  if (view.scale != 1 || view.degrees != 0) {
    const middle = gnome.graphene_point_t({ x: f32(wide) / 2, y: f32(tall) / 2 });
    const back = gnome.graphene_point_t({ x: 0 - middle.x, y: 0 - middle.y });
    const centered = gnome.gsk_transform_translate(move moved, middle);
    const turned = gnome.gsk_transform_rotate(move centered, view.degrees);
    const sized = gnome.gsk_transform_scale(move turned, view.scale, view.scale);
    moved = gnome.gsk_transform_translate(move sized, back);
  }
  gnome.gtk_widget_allocate(child, wide > 0 ? wide : 0, tall > 0 ? tall : 0, -1, move moved);
}

// A widget's smallest size and the one it wants.
internal struct Wanted {
  least: i32;
  size: i32;
}

internal function measure(in widget: gnome.GObject, across: gnome.GtkOrientation, other: i32): Wanted {
  let least: i32;
  let size: i32;
  let leastBase: i32;
  let base: i32;
  gnome.gtk_widget_measure(widget, across, other, out least, out size, out leastBase, out base);
  return Wanted({ least: least, size: size });
}

function resized(number: i32, width: f32, height: f32): boolean {
  match (windowAt(number)) {
    some(found) => {
      if (found.placed && found.width == width && found.height == height) return false;
      let window = found;
      window.width = width;
      window.height = height;
      window.placed = true;
      return true;
    }
    none => return false;
  }
}

internal function nearest(value: f32): f32 {
  return math.floor(value + 0.5);
}

internal function whole(value: f32): i32 {
  return i32(math.floor(value));
}

// The key as Zapp names it: without Shift, and the keypad's as the others.
function keyAt(value: u32, code: u32): i32 {
  const key = i32(value);
  if (key == gnome.GDK_KEY_KP_Enter) return gnome.GDK_KEY_Return;
  if (key == gnome.GDK_KEY_KP_Delete) return gnome.GDK_KEY_Delete;
  if (key >= gnome.GDK_KEY_KP_0 && key <= gnome.GDK_KEY_KP_9) return key - gnome.GDK_KEY_KP_0 + gnome.GDK_KEY_0;
  if (key >= gnome.GDK_KEY_KP_Home && key <= gnome.GDK_KEY_KP_End) return key - gnome.GDK_KEY_KP_Home + gnome.GDK_KEY_Home;
  const display = gnome.gdk_display_get_default();
  if (display == null) return key;
  let plain: u32;
  let group: i32;
  let level: i32;
  let used: i32;
  const known = gnome.gdk_display_translate_key(display, code, 0, 0, out plain, out group, out level, out used);
  return keyNamed(i32(gnome.gdk_keyval_to_lower(known != 0 ? plain : value)), code);
}

// What a key types: nothing for one such as Return, or a dead key.
function textOf(value: u32): String {
  const point = gnome.gdk_keyval_to_unicode(value);
  if (point < 32 || point == 127 || (value >= u32(gnome.GDK_KEY_dead_grave) && value <= u32(gnome.GDK_KEY_dead_greek))) return "";
  let text = TextBuffer();
  text.appendCodePoint(point);
  return text.finish();
}

// Tells of the keys on their way to what has the focus in the window, or in a
// popover or sheet of its own, which GTK keeps from the window: `presenter`.
internal function hearKeys(number: i32, presenter: i32, in widget: gnome.GObject): void {
  const keys = gnome.gtk_event_controller_key_new();
  gnome.gtk_event_controller_set_propagation_phase(keys, gnome.GTK_PHASE_CAPTURE);
  gnome.gtk_event_controller_key_on_key_pressed(keys, move (self, value, code, state) => keyTyped(number, presenter, value, code, state));
  gnome.gtk_event_controller_key_on_key_released(keys, move (self, value, code, state) => keyLeft(number, code));
  gnome.gtk_widget_add_controller(widget, move keys);
}

// The window's shortcuts, the views' handlers, then the menu bar's commands: all
// before what has the keyboard, since a page or a field may have a use for one.
function keyTyped(number: i32, presenter: i32, value: u32, code: u32, state: i32): i32 {
  const key = i32(value);
  if (key >= gnome.GDK_KEY_Shift_L && key <= gnome.GDK_KEY_Hyper_R) return 0;   // those keys, and Caps Lock, on their own
  if (key == gnome.GDK_KEY_ISO_Level3_Shift || key == gnome.GDK_KEY_Num_Lock || (state & gnome.GDK_SUPER_MASK) != 0) return 0;
  const view = viewOf(number);
  match (windowAt(number)) {
    some(found) => {
      let window = found;
      const repeated = window.down == code;
      window.down = code;
      if (presenterOf(in found, view) != presenter) return 0;
      const named = keyAt(value, code);
      const modifiers = modifiersFrom(state);
      const command = isCommand(named, modifiers);
      match (viewIn(in found, view)) {
        some(own) => {
          if (own.composes) return 0;
          if (presenter < 0 && shortcutRan(in found, named, modifiers)) return 1;
          if (own.kind != names.ZAPP_WEB && viewTook(number, view, named, modifiers | (repeated ? names.ZAPP_HELD : 0), value)) return 1;
        }
        none => if (command && shortcutRan(in found, named, modifiers)) return 1;   // a toolbar's search has the keyboard, or nothing
      }
      return presenter < 0 && command && isOpen(number) && menuKey(number, named, modifiers, true) ? 1 : 0;
    }
    none => return 0;
  }
}

// Whether the view with the keyboard, or one around it, took the key.
function viewTook(number: i32, view: i32, key: i32, held: i32, value: u32): boolean {
  let all = desk();
  const before = all.place;
  const beside = all.number;
  all.place = f64(held);
  all.number = f64(key);
  const took = tell(names.ZAPP_TYPED, number, view, (held & (names.ZAPP_CONTROL | names.ZAPP_ALT)) == 0 ? textOf(value) : "");
  all.place = before;
  all.number = beside;
  return took != 0;
}

function shortcutRan(in window: LinuxWindow, key: i32, modifiers: i32): boolean {
  let index: usize = 0;
  while (index < window.keys.length) {
    const own = window.keys[index];
    if (own.key == key && own.modifiers == modifiers && tell(names.ZAPP_SHORTCUT, window.number, i32(index), "") != 0) return true;
    index = index + 1;
  }
  return false;
}

function keyPressed(number: i32, value: u32, code: u32, state: i32): i32 {
  const key = keyAt(value, code);
  const modifiers = modifiersFrom(state);
  match (windowAt(number)) {
    some(window) => {
      if (viewOf(number) < 0 && shortcutRan(in window, key, modifiers)) return 1;   // else keyTyped asked
      if (menuKey(number, key, modifiers, false)) return 1;
      if (key == gnome.GDK_KEY_Return && modifiers == 0) {
        tell(names.ZAPP_DEFAULT, number, presenterOf(in window, viewOf(number)), "");
        return 1;
      }
      if (key == gnome.GDK_KEY_Escape && modifiers == 0 && leavePanel(number)) return 1;
      if (key == gnome.GDK_KEY_Left && modifiers == names.ZAPP_ALT) return tell(names.ZAPP_SCREEN_BACK, number, -1, "");
      return 0;
    }
    none => return 0;
  }
}

function keyLeft(number: i32, code: u32): void {
  match (windowAt(number)) {
    some(found) => {
      let window = found;
      if (window.down == code) window.down = 0;
    }
    none => {}
  }
}

function changed(number: i32): void {
  tell(names.ZAPP_CHANGED, number, -1, "");
}

export function zapp_open(width: f32, height: f32, resizable: i32, tray: i32, behind: i32): i32 {   // a GTK window can change what's behind it anyway
  let all = desk();
  const number = i32(all.windows.length);
  const handle = gnome.adw_window_new();
  const header = gnome.adw_header_bar_new();
  const starts = gnome.gtk_box_new(gnome.GTK_ORIENTATION_HORIZONTAL, 6);
  const ends = gnome.gtk_box_new(gnome.GTK_ORIENTATION_HORIZONTAL, 6);
  const box = gnome.adw_toolbar_view_new();
  const controls = gnome.gtk_window_controls_new(gnome.GTK_PACK_END);
  const floats = gnome.gtk_box_new(gnome.GTK_ORIENTATION_HORIZONTAL, FLOATS);
  gnome.gtk_box_append(floats, controls);
  const window = new LinuxWindow({ number: number, handle: handle, frame: box, header: header, floats: floats, controls: controls, top: names.ZAPP_TITLED, pulled: false, pulledX: 0, pulledY: 0, root: canvas(number, -1, gnome.GTK_ACCESSIBLE_ROLE_GENERIC), starts: starts, ends: ends, bar: Option.none, menu: 0, views: Array<Option<LinuxView>>(), keys: Array<Key>(), down: 0, width: width, height: height, placed: false, shown: false, ticking: 0, closes: true, minimizes: true, zooms: true, panel: -1, looked: false, through: false, passes: false });
  all.windows.push(Option.some(window));
  gnome.adw_header_bar_pack_start(header, starts);
  showBar(number);
  gnome.adw_header_bar_pack_end(header, ends);
  if (tray == 0) gnome.adw_toolbar_view_add_top_bar(box, header);
  else gnome.gtk_widget_set_size_request(handle, -1, -1);   // libadwaita's is 360 by 200
  gnome.adw_toolbar_view_set_content(box, window.root);
  gnome.adw_window_set_content(handle, box);
  gnome.gtk_window_set_resizable(handle, resizable);
  zapp_resize(number, width, height);
  const back = gnome.gtk_gesture_click_new();
  gnome.gtk_gesture_single_set_button(back, 8);   // the mouse's
  gnome.gtk_gesture_click_on_pressed(back, move (self, times, x, y) => { tell(names.ZAPP_SCREEN_BACK, number, -1, ""); });
  gnome.gtk_widget_add_controller(handle, move back);
  const keys = gnome.gtk_event_controller_key_new();
  gnome.gtk_event_controller_key_on_key_pressed(keys, move (self, value, code, state) => keyPressed(number, value, code, state));
  gnome.gtk_widget_add_controller(handle, move keys);
  hearKeys(number, -1, in handle);
  gnome.gtk_window_on_close_request(handle, move (self) => {
    if (!leavePanel(number) && tell(names.ZAPP_CLOSING, number, -1, "") == 0) zapp_close(number);
    return 1;   // Z closes it
  });
  gnome.gtk_window_on_notify_maximized(handle, move (self, what) => changed(number));
  gnome.gtk_window_on_notify_fullscreened(handle, move (self, what) => changed(number));
  gnome.gtk_window_on_notify_focus_widget(handle, move (self, what) => later(move () => { if (isOpen(number)) changed(number); }));   // once the focus has moved
  gnome.gtk_window_on_notify_is_active(handle, move (self, what) => {
    changed(number);
    systemChanged();
    match (windowAt(number)) {
      some(found) => {
        let window = found;
        window.down = 0;
        if (gnome.gtk_window_is_active(self) != 0) {
          window.looked = true;
          cameUp(window.number);
        }
        else if (window.looked) leavePanel(number);   // a click elsewhere
      }
      none => {}
    }
  });
  return number;
}

// How far the buttons over the content are from its edges, and from each other.
const FLOATS: i32 = 6;
// How far the mouse goes before it moves the window, as in GTK's title bars.
const PULLS: f64 = 8;

export function zapp_title_bar(number: i32, kind: i32): void {
  match (windowAt(number)) {
    some(found) => {
      let window = found;
      if (window.top == kind) return;
      const before = window.top;
      const bar = copy window.bar;
      match (bar) {
        some(button) => {
          if (before == names.ZAPP_TITLED) gnome.adw_header_bar_remove(window.header, button);
          else gnome.gtk_box_remove(window.floats, button);
          window.bar = Option.none;
        }
        none => {}
      }
      window.top = kind;
      if (before == names.ZAPP_TITLED) {
        gnome.adw_toolbar_view_remove(window.frame, window.header);
        const over = gnome.gtk_overlay_new();
        gnome.adw_toolbar_view_set_content(window.frame, null);
        gnome.gtk_overlay_set_child(over, window.root);
        gnome.gtk_widget_set_halign(window.floats, gnome.GTK_ALIGN_END);
        gnome.gtk_widget_set_valign(window.floats, gnome.GTK_ALIGN_START);
        gnome.gtk_widget_set_margin_top(window.floats, FLOATS);
        gnome.gtk_widget_set_margin_end(window.floats, FLOATS);
        gnome.gtk_overlay_add_overlay(over, window.floats);
        gnome.adw_toolbar_view_set_content(window.frame, over);
        moves(number, in window.root);
        const motion = gnome.gtk_event_controller_motion_new();   // sees a page's too, on the way there
        gnome.gtk_event_controller_set_propagation_phase(motion, gnome.GTK_PHASE_CAPTURE);
        gnome.gtk_event_controller_motion_on_motion(motion, move (self, x, y) => pull(number, false));
        gnome.gtk_widget_add_controller(window.handle, move motion);
      } else if (kind == names.ZAPP_TITLED) {
        gnome.adw_toolbar_view_add_top_bar(window.frame, window.header);
      }
      gnome.gtk_widget_set_visible(window.floats, kind == names.ZAPP_FLOATING ? 1 : 0);
      showBar(number);
      zapp_resize(number, window.width, window.height);
    }
    none => {}
  }
}

// Without a title bar the content's background is one, where no view takes the
// press: all of it when there are no buttons, else as far down as they go.
function moves(number: i32, in root: gnome.GObject): void {
  const click = gnome.gtk_gesture_click_new();
  gnome.gtk_gesture_click_on_pressed(click, move (self, times, x, y) => {
    if (!holds(number, y) || holdsView(number)) return;
    if (times == 2) zapp_title_press(number);
    else zapp_drag(number);
  });
  gnome.gtk_widget_add_controller(root, move click);
}

// Whether the mouse holds a pressable, which heard of the press before this.
function holdsView(number: i32): boolean {
  match (windowAt(number)) {
    some(window) => {
      const views = copy window.views;
      for (const view of views) {
        match (view) {
          some(own) => { if ((own.side & names.ZAPP_DOWN) != 0) return true; }
          none => {}
        }
      }
      return false;
    }
    none => return false;
  }
}

function holds(number: i32, y: f64): boolean {
  match (windowAt(number)) {
    some(window) => return window.top == names.ZAPP_BARE || window.top == names.ZAPP_FLOATING && y < f64(zapp_buttons_height(number));
    none => return false;
  }
}

export function zapp_buttons_width(number: i32): f32 {
  match (windowAt(number)) {
    some(window) => return window.top == names.ZAPP_FLOATING ? f32(measure(window.floats, gnome.GTK_ORIENTATION_HORIZONTAL, -1).size + FLOATS) : 0;   // GTK counts the margins
    none => return 0;
  }
}

export function zapp_buttons_height(number: i32): f32 {
  match (windowAt(number)) {
    some(window) => return window.top == names.ZAPP_FLOATING ? f32(measure(window.floats, gnome.GTK_ORIENTATION_VERTICAL, -1).size + FLOATS) : 0;
    none => return 0;
  }
}

// The move starts once the mouse has gone a little way, as a title bar's does:
// from then on GTK hears nothing of the button, so there would be no double
// click.
export function zapp_drag(number: i32): void {
  pull(number, true);
}

function pull(number: i32, begins: boolean): void {
  match (windowAt(number)) {
    some(found) => {
      let window = found;
      if (!begins && !window.pulled) return;
      window.pulled = false;
      const surface = gnome.gtk_native_get_surface(window.handle);
      const display = gnome.gdk_display_get_default();
      if (surface == null || display == null) return;
      const seat = gnome.gdk_display_get_default_seat(display);
      if (seat == null) return;
      const pointer = gnome.gdk_seat_get_pointer(seat);
      if (pointer == null) return;
      let x: f64;
      let y: f64;
      let held: gnome.GdkModifierType;
      if (gnome.gdk_surface_get_device_position(surface, pointer, out x, out y, out held) == 0) return;
      if ((held & gnome.GDK_BUTTON1_MASK) == 0) return;
      if (begins) {
        window.pulledX = x;
        window.pulledY = y;
      }
      const across = x - window.pulledX;
      const down = y - window.pulledY;
      window.pulled = across * across + down * down < PULLS * PULLS;
      if (!window.pulled) gnome.gdk_toplevel_begin_move(surface, pointer, 1, x, y, 0);
    }
    none => {}
  }
}

// As the desktop's settings say; a window the user can't minimize or zoom
// stays.
export function zapp_title_press(number: i32): void {
  match (windowAt(number)) {
    some(window) => {
      const settings = gnome.gtk_settings_get_default();
      if (settings == null) return;
      const set = gnome.g_object_get_text(settings, "gtk-titlebar-double-click");
      if (set == null) return;
      const action = String.from(set);
      if (action == "minimize" && window.minimizes) gnome.gtk_window_minimize(window.handle);
      if (action.startsWith("toggle-maximize") && window.zooms) zapp_zoom(number, 1 - gnome.gtk_window_is_maximized(window.handle));
    }
    none => {}
  }
}

// The user closes the tray's panel: whether that window is one that shows.
function leavePanel(number: i32): boolean {
  match (windowAt(number)) {
    some(window) => {
      const panel = window.panel;
      if (panel < 0) return false;
      later(move () => { tell(names.ZAPP_DISMISSED, number, panel, ""); });
      return true;
    }
    none => return false;
  }
}

// Shows a window in front. The desktop lets an app do that for a click it told
// the app of; else it says that the window is ready.
internal function present(window: LinuxWindow): void {
  let all = desk();
  if (gnome.gtk_widget_get_mapped(window.handle) == 0) {
    for (const each of all.coming) {
      if (each == window.number) return;
    }
    all.coming.push(window.number);
    if (all.coming.length > 1) return;
    const number = window.number;
    gnome.g_timeout_add_full(0, 500, move () => {   // the desktop may not let it be the active one
      cameUp(number);
      return 0;
    });
  }
  if (all.token != "") gnome.gtk_window_set_startup_id(window.handle, all.token);
  all.token = "";
  gnome.gtk_window_present(window.handle);
  if (window.through) passMouse(window);
}

// The new window `number` is up, or took too long: the next one's turn. GNOME
// gives the focus to windows that come in one moment last to first, which would
// put the first of them in front.
function cameUp(number: i32): void {
  let all = desk();
  if (all.coming.length == 0 || all.coming[0] != number) return;
  const waiting = copy all.coming;
  all.coming = Array<i32>();
  for (const each of waiting) {
    match (windowAt(each)) {
      some(window) => {
        if (each != number && window.shown) present(window);
      }
      none => {}
    }
  }
}

export function zapp_close(number: i32): void {
  later(move () => {
    match (windowAt(number)) {
      some(window) => {
        tell(names.ZAPP_CLOSED, number, -1, "");
        let all = desk();
        all.windows[usize(number)] = Option.none;
        gnome.gtk_window_destroy(window.handle);
        systemChanged();
      }
      none => {}
    }
  });
}

export function zapp_ask_close(number: i32, user: i32): void {
  match (windowAt(number)) {
    some(window) => gnome.gtk_window_close(window.handle);
    none => {}
  }
}

export function zapp_again(number: i32): void {
  later(move () => {
    if (isOpen(number)) tell(names.ZAPP_RESIZED, number, -1, "");
    if (isOpen(number)) changed(number);
  });
}

function isOpen(number: i32): boolean {
  match (windowAt(number)) {
    some(window) => return true;
    none => return false;
  }
}

export function zapp_limit(number: i32, minWidth: f32, minHeight: f32, maxWidth: f32, maxHeight: f32): void {
  if (maxWidth > 0 || maxHeight > 0) cannot("A window's largest size does nothing on Linux: GTK has none");
  match (windowAt(number)) {
    some(window) => {
      if (gnome.gtk_window_get_resizable(window.handle) != 0) gnome.gtk_widget_set_size_request(window.root, whole(minWidth), whole(minHeight));
    }
    none => {}
  }
}

// A window's size is its content's in Zapp, and in GTK has the title bar too.
export function zapp_resize(number: i32, width: f32, height: f32): void {
  match (windowAt(number)) {
    some(window) => {
      const bar = gnome.gtk_widget_get_parent(window.header) == null ? 0 : measure(window.header, gnome.GTK_ORIENTATION_VERTICAL, -1).size;   // the tray's panel has none
      gnome.gtk_window_set_default_size(window.handle, whole(width), whole(height) + bar);
      // GTK makes a fixed one only as large as it must.
      if (gnome.gtk_window_get_resizable(window.handle) == 0) gnome.gtk_widget_set_size_request(window.root, whole(width), whole(height));
    }
    none => {}
  }
}

export function zapp_title(number: i32, in title: String): void {
  match (windowAt(number)) {
    some(window) => gnome.gtk_window_set_title(window.handle, title);
    none => {}
  }
}

export function zapp_show(number: i32): void {
  match (windowAt(number)) {
    some(found) => {
      let window = found;
      window.shown = true;
      present(window);
    }
    none => {}
  }
}

export function zapp_front(number: i32): void {
  match (windowAt(number)) {
    some(window) => present(window);
    none => {}
  }
}

export function zapp_state(number: i32): i32 {
  match (windowAt(number)) {
    some(window) => {
      let state: i32 = 0;
      if (gnome.gtk_window_is_maximized(window.handle) != 0) state = state | names.ZAPP_ZOOMED;
      if (gnome.gtk_window_is_active(window.handle) != 0) state = state | names.ZAPP_FOCUSED;
      if (gnome.gtk_window_is_fullscreen(window.handle) != 0) state = state | names.ZAPP_FULL;
      return state;
    }
    none => return 0;
  }
}

export function zapp_minimize(number: i32, on: i32): void {
  match (windowAt(number)) {
    some(window) => {
      if (on != 0) gnome.gtk_window_minimize(window.handle);
      else gnome.gtk_window_present(window.handle);
    }
    none => {}
  }
}

export function zapp_zoom(number: i32, on: i32): void {
  match (windowAt(number)) {
    some(window) => {
      if (on != 0) gnome.gtk_window_maximize(window.handle);
      else gnome.gtk_window_unmaximize(window.handle);
    }
    none => {}
  }
}

export function zapp_fill(number: i32, on: i32): void {
  match (windowAt(number)) {
    some(window) => {
      if (on != 0) gnome.gtk_window_fullscreen(window.handle);
      else gnome.gtk_window_unfullscreen(window.handle);
    }
    none => {}
  }
}

// Wayland lets no app keep a window above every other. As the child of
// another, a window stays above that one.
export function zapp_above(number: i32, on: i32): void {
  match (windowAt(number)) {
    some(window) => {
      const under = on != 0 ? frontOf(number) : 0;
      match (windowAt(under)) {
        some(other) => gnome.gtk_window_set_transient_for(window.handle, other.handle);
        none => gnome.gtk_window_set_transient_for(window.handle, null);
      }
    }
    none => {}
  }
}

// GNOME gives an app no blur of what's behind a window, so it's clear or as the
// theme has it.
export function zapp_behind(number: i32, kind: i32): void {
  match (windowAt(number)) {
    some(window) => {
      if (kind == names.ZAPP_SEEN_THROUGH) gnome.gtk_widget_add_css_class(window.handle, "zapp-clear");
      else gnome.gtk_widget_remove_css_class(window.handle, "zapp-clear");
    }
    none => {}
  }
}

export function zapp_through(number: i32, on: i32): void {
  match (windowAt(number)) {
    some(found) => {
      let window = found;
      if (window.through == (on != 0)) return;
      window.through = on != 0;
      if (window.through) gnome.gtk_widget_add_css_class(window.handle, "zapp-through");
      else gnome.gtk_widget_remove_css_class(window.handle, "zapp-through");
      passMouse(window);
      gnome.gtk_widget_queue_allocate(window.handle);   // GTK gives it its own region back
    }
    none => {}
  }
}

// The mouse goes through a surface with an empty input region. GTK sets its
// own at each layout, so this one goes back after it.
function passMouse(window: LinuxWindow): void {
  const surface = gnome.gtk_native_get_surface(window.handle);
  if (surface == null) return;   // not shown yet: present() asks again
  if (window.through) gnome.gdk_surface_take_no_input(surface);
  if (window.passes) return;
  let own = window;
  own.passes = true;
  const number = window.number;
  gnome.gdk_surface_on_layout(surface, move (self, width, height) => {
    match (windowAt(number)) {
      some(window) => {
        if (window.through) passMouse(window);
      }
      none => {}
    }
  });
}

// The window in front, or the last one shown. `but` isn't one.
function frontOf(but: i32): i32 {
  const all = desk();
  let last: i32 = 0;
  for (const each of all.windows) {
    match (each) {
      some(window) => {
        if (window.number != but) {
          if (gnome.gtk_window_is_active(window.handle) != 0) return window.number;
          if (window.shown) last = window.number;
        }
      }
      none => {}
    }
  }
  return last;
}

export function zapp_in_front(): i32 {
  return frontOf(0);
}

export function zapp_active(): i32 {
  match (windowAt(frontOf(0))) {
    some(window) => return gnome.gtk_window_is_active(window.handle);
    none => return 0;
  }
}

export function zapp_announce(in message: String): void {
  match (windowAt(frontOf(0))) {
    some(window) => gnome.gtk_accessible_announce(window.handle, message, gnome.GTK_ACCESSIBLE_ANNOUNCEMENT_PRIORITY_MEDIUM);
    none => {}
  }
}

export function zapp_come_forward(): void {
  zapp_front(frontOf(0));
}

export function zapp_button(number: i32, button: i32, on: i32): void {
  match (windowAt(number)) {
    some(found) => {
      let window = found;
      if (button == names.ZAPP_CLOSES) window.closes = on != 0;
      if (button == names.ZAPP_MINIMIZES) window.minimizes = on != 0;
      if (button == names.ZAPP_ZOOMS) window.zooms = on != 0;
      const layout = `:${window.minimizes ? "minimize," : ""}${window.zooms ? "maximize," : ""}${window.closes ? "close" : ""}`;
      gnome.adw_header_bar_set_decoration_layout(window.header, layout);
      gnome.gtk_window_controls_set_decoration_layout(window.controls, layout);
    }
    none => {}
  }
}

export function zapp_tools(number: i32, height: f32): void {}   // zapp_tool has them in the title bar

export function zapp_shortcut(number: i32, key: i32, modifiers: i32): void {
  match (windowAt(number)) {
    some(found) => {
      let window = found;
      window.keys.push(Key({ key: key, modifiers: modifiers }));
    }
    none => {}
  }
}

export function zapp_moves(number: i32): i32 {
  match (windowAt(number)) {
    some(window) => return gnome.gtk_widget_get_mapped(window.root) != 0 && gnome.adw_get_enable_animations(window.root) != 0 ? 1 : 0;   // the user's setting, or no GPU to draw with
    none => return 0;
  }
}

export function zapp_tick(number: i32, on: i32): void {   // GTK has no frames for one that doesn't show
  match (windowAt(number)) {
    some(found) => {
      let window = found;
      if (on != 0 && window.ticking == 0) {
        window.ticking = gnome.gtk_widget_add_tick_callback(window.root, move (self, clock) => {
          tellNumber(names.ZAPP_TICK, number, -1, f64(gnome.gdk_frame_clock_get_frame_time(clock)) / 1000000);
          return 1;
        });
      }
      if (on == 0 && window.ticking != 0) {
        gnome.gtk_widget_remove_tick_callback(window.root, window.ticking);
        window.ticking = 0;
      }
    }
    none => {}
  }
}

function unplaced(): void {
  cannot("Placing a window does nothing on Linux: the desktop places them");
}

// For whoever writes the app, so a release build doesn't say it.
function cannot(line: String): void {
  if comptime (!build.release) say(line);
}

export function zapp_center(number: i32): void {
  unplaced();
}

export function zapp_middle(number: i32, out x: f32, out y: f32): i32 {
  x = 0;
  y = 0;
  return 0;
}

export function zapp_move(number: i32, x: f32, y: f32): void {
  unplaced();
}

export function zapp_x(number: i32): f32 {
  return 0;
}

export function zapp_y(number: i32): f32 {
  return 0;
}

export function zapp_screen(number: i32): i32 {
  return 1;
}

export function zapp_width(number: i32): f32 {
  match (windowAt(number)) {
    some(window) => return window.width;
    none => return 0;
  }
}

export function zapp_height(number: i32): f32 {
  match (windowAt(number)) {
    some(window) => return window.height;
    none => return 0;
  }
}

export function zapp_scale(number: i32): f32 {
  match (windowAt(number)) {
    some(window) => return f32(gnome.gtk_widget_get_scale_factor(window.handle));
    none => return 1;
  }
}

export function zapp_dark(): i32 {
  return gnome.adw_style_manager_get_dark(gnome.adw_style_manager_get_default());
}

export function zapp_contrast(): i32 {
  return gnome.adw_style_manager_get_high_contrast(gnome.adw_style_manager_get_default());
}

export function zapp_accent(in look: String): void {
  let all = desk();
  if (all.accent == look) return;
  all.accent = copy look;
  loadRules();
  forgetInks();
}
