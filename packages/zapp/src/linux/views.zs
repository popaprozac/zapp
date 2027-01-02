// The views: each kind is GTK's or libadwaita's own control.
@thread(main);

import math from "std/math";
import names from "../shared/names.h";
import { appImage } from "./app.zs";
import { canvasArea, hearPointer } from "./canvas.zs";
import { VIEW, LinuxView, LinuxWindow, desk, dress, hush, isScroll, picked, presenterOf, tell, tellNumber, viewAt, viewIn, viewOf, windowAt } from "./desk.zs";
import gnome from "./gnome.h";
import { setIcon } from "./icons.zs";
import { askMenu, modifiersFrom } from "./menus.zs";
import { dropPage, hideLayer } from "./pages.zs";
import { changeRows, fillRow, isList, leaveRow, makeList, makeTable, modelOf, nameRow, selectRows, setLevel, setTall, setTitle } from "./rows.zs";
import { filesIn } from "./system.zs";
import { canvas, hearKeys, measure, whole } from "./windows.zs";

function pressed(window: i32, view: i32): void {
  tell(names.ZAPP_PRESSED, window, view, "");
}

function edited(window: i32, view: i32, text: String): void {
  if (desk().quiet == 0) tell(names.ZAPP_EDITED, window, view, text);
}

// Return in a field.
function done(window: i32, view: i32): void {
  match (windowAt(window)) {
    some(found) => {
      match (viewIn(in found, view)) {
        some(field) => {
          if (field.submits) tell(names.ZAPP_SUBMITTED, window, view, "");
          else tell(names.ZAPP_DEFAULT, window, presenterOf(in found, view), "");
        }
        none => {}
      }
    }
    none => {}
  }
}

function chosen(window: i32, view: i32, at: u32): void {
  picked(window, view, at == gnome.GTK_INVALID_LIST_POSITION() ? -1 : f64(at));
}

function button(window: i32, view: i32): gnome.GObject {
  const made = gnome.gtk_button_new();
  gnome.gtk_button_on_clicked(made, move (self) => pressed(window, view));
  return made;
}

function label(): gnome.GObject {
  const made = gnome.gtk_label_new("");
  gnome.gtk_label_set_wrap(made, 1);
  gnome.gtk_label_set_wrap_mode(made, gnome.PANGO_WRAP_WORD_CHAR);
  gnome.gtk_label_set_xalign(made, 0);
  gnome.gtk_label_set_yalign(made, 0);
  layAnew(made);
  return made;
}

// Has GTK lay a label's text out again, from its style as it is now. No hyphen
// shows where a word is cut.
function layAnew(in label: gnome.GObject): void {
  const plain = gnome.pango_attr_list_from_string("0 -1 insert-hyphens false");
  gnome.gtk_label_set_attributes(label, plain);
}

function field(window: i32, view: i32): gnome.GObject {
  const made = gnome.gtk_entry_new();
  gnome.gtk_editable_on_changed(made, move (self) => {
    const text = gnome.gtk_editable_get_text(self);
    edited(window, view, String.from(text));
  });
  gnome.gtk_entry_on_activate(made, move (self) => done(window, view));
  hearsComposing(window, view, in made);
  return made;
}

// With a button that shows the password.
function password(window: i32, view: i32): gnome.GObject {
  const made = gnome.gtk_password_entry_new();
  gnome.gtk_password_entry_set_show_peek_icon(made, 1);
  gnome.gtk_editable_on_changed(made, move (self) => {
    const text = gnome.gtk_editable_get_text(self);
    edited(window, view, String.from(text));
  });
  gnome.gtk_password_entry_on_activate(made, move (self) => done(window, view));
  hearsComposing(window, view, in made);
  return made;
}

function area(window: i32, view: i32): gnome.GObject {
  const made = gnome.gtk_text_view_new();
  gnome.gtk_text_view_set_wrap_mode(made, gnome.GTK_WRAP_WORD_CHAR);
  gnome.gtk_widget_add_css_class(made, "zapp-area");
  const buffer = gnome.gtk_text_view_get_buffer(made);
  gnome.gtk_text_buffer_on_changed(buffer, move (self) => {
    const text = gnome.gtk_text_buffer_get_all_text(self);
    edited(window, view, String.from(text));
  });
  gnome.gtk_text_view_on_preedit_changed(made, move (self, preedit) => composes(window, view, String.from(preedit) != ""));
  return made;
}

function stepper(window: i32, view: i32): gnome.GObject {
  const made = gnome.gtk_box_new_with_role(gnome.GTK_ACCESSIBLE_ROLE_GROUP);
  gnome.gtk_widget_add_css_class(made, "linked");
  const less = gnome.gtk_button_new_from_icon_name("value-decrease-symbolic");
  const more = gnome.gtk_button_new_from_icon_name("value-increase-symbolic");
  gnome.gtk_accessible_update_text(less, gnome.GTK_ACCESSIBLE_PROPERTY_LABEL, "Decrease");
  gnome.gtk_accessible_update_text(more, gnome.GTK_ACCESSIBLE_PROPERTY_LABEL, "Increase");
  gnome.gtk_button_on_clicked(less, move (self) => picked(window, view, -1));
  gnome.gtk_button_on_clicked(more, move (self) => picked(window, view, 1));
  gnome.gtk_box_append(made, less);
  gnome.gtk_box_append(made, more);
  return made;
}

function calendar(window: i32, view: i32): gnome.GObject {
  const made = gnome.gtk_calendar_new();
  gnome.gtk_calendar_on_day_selected(made, move (self) => {
    const date = gnome.gtk_calendar_get_date(self);
    showDay(window, view, date);
    const year = gnome.g_date_time_get_year(date);
    const month = gnome.g_date_time_get_month(date);
    picked(window, view, f64(year * 10000 + month * 100 + gnome.g_date_time_get_day_of_month(date)));
  });
  return made;
}

// The day on a field that opens a calendar.
function showDay(window: i32, view: i32, date: gnome.GDateTime): void {
  match (viewAt(window, view)) {
    some(own) => {
      if (own.kind != names.ZAPP_DATE) return;
      const text = gnome.g_date_time_format(date, "%x");
      if (text == null) return;
      const day = String.from(text);
      gnome.gtk_menu_button_set_label(own.outer, day);
      if (own.label != "") nameShown(in own);
    }
    none => {}
  }
}

function busyBar(window: i32, view: i32): gnome.GObject {
  const made = gnome.gtk_progress_bar_new();
  gnome.g_timeout_add_full(0, 100, move () => {
    match (viewAt(window, view)) {
      some(own) => {
        if (gnome.gtk_widget_get_mapped(own.outer) != 0) gnome.gtk_progress_bar_pulse(own.outer);
        return 1;
      }
      none => return 0;
    }
  });
  return made;
}

function ring(window: i32, view: i32): gnome.GObject {
  const made = gnome.gtk_drawing_area_new();
  gnome.gtk_widget_set_size_request(made, 24, 24);
  gnome.gtk_widget_add_css_class(made, "zapp-ring");
  gnome.gtk_drawing_area_set_draw_func(made, move (self, cairo, width, height) => {
    match (viewAt(window, view)) {
      some(own) => {
        let accent;
        gnome.gtk_widget_get_color(self, out accent);
        const x = f64(width) / 2;
        const y = f64(height) / 2;
        const radius = (x < y ? x : y) - 2;
        const turn = 6.283185307179586;
        const part = own.most > own.least ? (own.value - own.least) / (own.most - own.least) : f64(0);
        gnome.cairo_set_line_width(cairo, 3);
        gnome.cairo_set_source_rgba(cairo, 0.5, 0.5, 0.5, 0.3);
        gnome.cairo_arc(cairo, x, y, radius, 0, turn);
        gnome.cairo_stroke(cairo);
        gnome.gdk_cairo_set_source_rgba(cairo, accent);
        gnome.cairo_arc(cairo, x, y, radius, -turn / 4, turn * part - turn / 4);
        gnome.cairo_stroke(cairo);
      }
      none => {}
    }
  });
  return made;
}

// The icon of a side pane's button, which not every icon theme has. `right` is
// the side the pane is on.
function paneIcon(right: boolean): gnome.GObject {
  const icon = gnome.gtk_drawing_area_new();
  gnome.gtk_widget_set_size_request(icon, 16, 16);
  gnome.gtk_drawing_area_set_draw_func(icon, move (self, cairo, width, height) => {
    const x = f64(width) / 2 - 7;
    const y = f64(height) / 2 - 6;
    let color;
    gnome.gtk_widget_get_color(self, out color);
    gnome.gdk_cairo_set_source_rgba(cairo, color);
    gnome.cairo_set_line_width(cairo, 2);
    gnome.cairo_rectangle(cairo, x + 1, y + 1, 12, 10);
    gnome.cairo_stroke(cairo);
    gnome.cairo_rectangle(cairo, right ? x + 9 : x + 1, y + 1, 4, 10);
    gnome.cairo_fill(cairo);
  });
  return icon;
}

// A pressable: a container the user can click, focus and press by key.
function pressable(window: i32, view: i32, role: gnome.GtkAccessibleRole): gnome.GObject {
  const made = canvas(window, view, role);
  gnome.gtk_widget_set_focusable(made, 1);
  gnome.gtk_widget_add_css_class(made, "zapp-press");
  const over = gnome.gtk_event_controller_motion_new();
  gnome.gtk_event_controller_motion_on_enter(over, move (self, x, y) => mark(window, view, names.ZAPP_OVER, true));
  gnome.gtk_event_controller_motion_on_leave(over, move (self) => mark(window, view, names.ZAPP_OVER, false));
  gnome.gtk_widget_add_controller(made, move over);
  // GTK asks the last one added first, and this tells of the end after the click.
  const drag = gnome.gtk_gesture_drag_new();
  // The click is the pressable's alone, as on GTK's buttons: a list's row
  // around it isn't selected by one, or opened by two.
  const click = gnome.gtk_gesture_click_new();
  gnome.gtk_gesture_group(drag, click);
  gnome.gtk_gesture_drag_on_drag_begin(drag, move (self, x, y) => {
    match (viewAt(window, view)) {
      some(found) => {
        let own = found;
        own.fromX = 0;
        own.fromY = 0;
        own.goneX = 0;
        own.goneY = 0;
        const at = pointer(self, found);
        own.fromX = at.x;
        own.fromY = at.y;
      }
      none => {}
    }
    pointed(window, view, self, false);
  });
  gnome.gtk_gesture_drag_on_drag_update(drag, move (self, x, y) => pointed(window, view, self, false));
  gnome.gtk_gesture_drag_on_drag_end(drag, move (self, x, y) => pointed(window, view, self, true));
  gnome.gtk_widget_add_controller(made, move drag);
  gnome.gtk_gesture_click_on_pressed(click, move (self, times, x, y) => {
    if (times > 1) gnome.gtk_gesture_set_state(self, gnome.GTK_EVENT_SEQUENCE_CLAIMED);
    match (viewAt(window, view)) {
      some(own) => { const took = gnome.gtk_widget_grab_focus(own.outer); }   // as a click on GTK's own buttons does
      none => {}
    }
    mark(window, view, names.ZAPP_DOWN, true);
  });
  gnome.gtk_gesture_click_on_released(click, move (self, times, x, y) => {
    match (viewAt(window, view)) {
      some(own) => {
        const inside = gnome.gtk_widget_contains(own.outer, x, y) != 0;
        if (inside) gnome.gtk_gesture_set_state(self, gnome.GTK_EVENT_SEQUENCE_CLAIMED);
        mark(window, view, names.ZAPP_DOWN, false);
        if (inside) pressed(window, view);
      }
      none => {}
    }
  });
  gnome.gtk_gesture_click_on_stopped(click, move (self) => mark(window, view, names.ZAPP_DOWN, false));
  gnome.gtk_widget_add_controller(made, move click);
  const focus = gnome.gtk_event_controller_focus_new();
  gnome.gtk_event_controller_focus_on_enter(focus, move (self) => mark(window, view, names.ZAPP_FOCUS, true));
  gnome.gtk_event_controller_focus_on_leave(focus, move (self) => mark(window, view, names.ZAPP_FOCUS, false));
  gnome.gtk_widget_add_controller(made, move focus);
  const keys = gnome.gtk_event_controller_key_new();
  gnome.gtk_event_controller_key_on_key_pressed(keys, move (self, value, code, state) => {
    const key = i32(value);
    if (modifiersFrom(state) != 0 || (key != gnome.GDK_KEY_Return && key != gnome.GDK_KEY_KP_Enter && key != gnome.GDK_KEY_space)) return 0;
    pressed(window, view);
    return 1;
  });
  gnome.gtk_widget_add_controller(made, move keys);
  return made;
}

// Tells how far the pointer that holds a pressable has gone. In the window: the
// gesture's own numbers are from the pressable, which may move with it.
function pointed(window: i32, view: i32, in gesture: gnome.GObject, ended: boolean): void {
  match (viewAt(window, view)) {
    some(found) => {
      let own = found;
      const at = pointer(gesture, own);
      own.goneX = at.x;
      own.goneY = at.y;
      let all = desk();
      all.place = at.y;
      all.time = f64(gnome.gtk_event_controller_get_current_event_time(gesture)) / 1000;
      tellNumber(ended ? names.ZAPP_LET_GO : names.ZAPP_POINTED, window, view, at.x);
    }
    none => {}
  }
}

struct Place {
  x: f64;
  y: f64;
}

// How far the pointer is from where it took a pressable: where it last was, for
// a gesture that ends without an event.
function pointer(in gesture: gnome.GObject, in view: LinuxView): Place {
  const event = gnome.gtk_event_controller_get_current_event(gesture);
  if (event == null) return Place({ x: view.goneX, y: view.goneY });
  let x: f64 = 0;
  let y: f64 = 0;
  if (gnome.gdk_event_get_position(event, out x, out y) == 0) return Place({ x: view.goneX, y: view.goneY });
  return Place({ x: x - view.fromX, y: y - view.fromY });
}

function mark(window: i32, view: i32, bit: i32, on: boolean): void {
  match (viewAt(window, view)) {
    some(found) => {
      let own = found;
      const before = own.side;
      const marked = (before & bit) != 0;
      if (marked == on) return;
      own.side = on ? before + bit : before - bit;
      tellNumber(names.ZAPP_PICKED, window, view, f64(own.side));
    }
    none => {}
  }
}

// A container that takes files.
function drop(window: i32, view: i32): gnome.GObject {
  const made = canvas(window, view, gnome.GTK_ACCESSIBLE_ROLE_GENERIC);
  const target = gnome.gtk_drop_target_new(gnome.gdk_file_list_get_type(), gnome.GDK_ACTION_COPY);
  gnome.gtk_drop_target_on_enter(target, move (self, x, y) => {
    picked(window, view, 1);
    return gnome.GDK_ACTION_COPY;
  });
  gnome.gtk_drop_target_on_leave(target, move (self) => picked(window, view, 0));
  gnome.gtk_drop_target_on_drop(target, move (self, value, x, y) => {
    picked(window, view, 0);
    const lines = filesIn(value);
    if (lines != "") tell(names.ZAPP_FILES, window, view, lines);
    return 1;
  });
  gnome.gtk_widget_add_controller(made, move target);
  return made;
}

// A line the user drags sideways.
function divider(window: i32, view: i32): gnome.GObject {
  const made = canvas(window, view, gnome.GTK_ACCESSIBLE_ROLE_GENERIC);
  gnome.gtk_widget_add_css_class(made, "zapp-line");
  gnome.gtk_widget_set_cursor_from_name_or_null(made, "col-resize");
  const drag = gnome.gtk_gesture_drag_new();
  gnome.gtk_gesture_drag_on_drag_begin(drag, move (self, x, y) => {
    match (viewAt(window, view)) {
      some(found) => {
        let own = found;
        own.grabbed = math.toF32(x);
      }
      none => {}
    }
  });
  gnome.gtk_gesture_drag_on_drag_update(drag, move (self, dx, dy) => {
    let x: f64;
    let y: f64;
    gnome.gtk_gesture_drag_get_start_point(self, out x, out y);
    match (viewAt(window, view)) {
      some(own) => tellNumber(names.ZAPP_PICKED, window, view, f64(own.x) + x + dx - f64(own.grabbed));
      none => {}
    }
  });
  gnome.gtk_widget_add_controller(made, move drag);
  return made;
}

function popover(window: i32, view: i32): gnome.GObject {
  const made = gnome.gtk_popover_new();
  hearKeys(window, view, in made);
  gnome.gtk_popover_on_closed(made, move (self) => {
    match (viewAt(window, view)) {
      some(found) => {
        if (!found.open) return;
        let own = found;
        own.open = false;
        tell(names.ZAPP_DISMISSED, window, view, "");
      }
      none => {}
    }
  });
  return made;
}

function sheet(window: i32, view: i32): gnome.GObject {
  const made = gnome.adw_dialog_new();
  hearKeys(window, view, in made);
  gnome.adw_dialog_set_can_close(made, 0);   // Z closes it
  gnome.adw_dialog_on_close_attempt(made, move (self) => { tell(names.ZAPP_DISMISSED, window, view, ""); });
  return made;
}

function scroller(inner: gnome.GObject): gnome.GObject {
  const made = gnome.gtk_scrolled_window_new();
  gnome.gtk_scrolled_window_set_child(made, inner);
  return made;
}

function newView(kind: i32, parent: i32, outer: gnome.GObject, inner: gnome.GObject): LinuxView {
  return new LinuxView({ kind: kind, parent: parent, outer: outer, inner: inner, model: Option.none, columns: Array<gnome.GObject>(), web: Option.none, row: -1, label: "", submits: false, menu: false, composes: false, open: false, drags: false, tool: false, selects: false, x: 0, y: 0, width: 0, height: 0, edge: 0, scale: 1, degrees: 0, style: Array<String>(), tint: Array<String>(), box: Array<String>(), fade: Array<String>(), value: -1, least: 0, most: 1, side: 0, shows: 0, grabbed: 0, unseen: false, fromX: 0, fromY: 0, goneX: 0, goneY: 0 });
}

function makeView(window: i32, view: i32, parent: i32, kind: i32): LinuxView {
  if (kind == names.ZAPP_AREA) {
    const inner = area(window, view);
    const outer = scroller(inner);
    gnome.gtk_widget_add_css_class(outer, "card");
    return newView(kind, parent, outer, inner);
  }
  if (kind == names.ZAPP_DATE) {
    const inner = calendar(window, view);
    const opens = gnome.gtk_popover_new();
    gnome.gtk_popover_set_child(opens, inner);
    const outer = gnome.gtk_menu_button_new();
    gnome.gtk_menu_button_set_popover(outer, opens);
    return newView(kind, parent, outer, inner);
  }
  if (kind == names.ZAPP_COMBO) {
    const model = gnome.gtk_string_list_new(null);
    const outer = gnome.gtk_drop_down_new(copy model, null);
    gnome.gtk_drop_down_on_notify_selected(outer, move (self, what) => {
      match (viewAt(window, view)) {
        some(own) => if (own.label != "") nameShown(in own);
        none => {}
      }
      chosen(window, view, gnome.gtk_drop_down_get_selected(self));
    });
    let made = newView(kind, parent, outer, outer);
    made.model = Option.some(model);
    return made;
  }
  if (kind == names.ZAPP_LIST) {
    const model = gnome.gtk_string_list_new(null);
    const inner = makeList(window, view, model);
    let made = newView(kind, parent, scroller(inner), inner);
    made.model = Option.some(model);
    return made;
  }
  if (kind == names.ZAPP_TABLE) {
    const model = gnome.gtk_string_list_new(null);
    const inner = makeTable(window, view, model);
    const outer = scroller(inner);
    gnome.gtk_scrolled_window_set_policy(outer, gnome.GTK_POLICY_EXTERNAL, gnome.GTK_POLICY_AUTOMATIC);   // no wider than its frame
    let made = newView(kind, parent, outer, inner);
    made.model = Option.some(model);
    return made;
  }
  const outer = control(window, view, kind);
  return newView(kind, parent, outer, outer);
}

function control(window: i32, view: i32, kind: i32): gnome.GObject {
  if (kind == names.ZAPP_TEXT) return label();
  if (kind == names.ZAPP_BUTTON) return button(window, view);
  if (kind == names.ZAPP_FIELD) return field(window, view);
  if (kind == names.ZAPP_PASSWORD) return password(window, view);
  if (kind == names.ZAPP_CHECKBOX) {
    const made = gnome.gtk_check_button_new();
    gnome.gtk_check_button_on_toggled(made, move (self) => picked(window, view, f64(gnome.gtk_check_button_get_active(self))));
    return made;
  }
  if (kind == names.ZAPP_SWITCH) {
    const made = gnome.gtk_switch_new();
    gnome.gtk_switch_on_notify_active(made, move (self, what) => picked(window, view, f64(gnome.gtk_switch_get_active(self))));
    return made;
  }
  if (kind == names.ZAPP_SLIDER) {
    const made = gnome.gtk_scale_new_with_range(gnome.GTK_ORIENTATION_HORIZONTAL, 0, 1, 0.01);
    gnome.gtk_range_on_value_changed(made, move (self) => picked(window, view, gnome.gtk_range_get_value(self)));
    return made;
  }
  if (kind == names.ZAPP_STEPPER) return stepper(window, view);
  if (kind == names.ZAPP_CALENDAR) return calendar(window, view);
  if (kind == names.ZAPP_SEGMENTS || kind == names.ZAPP_TABS) {
    const made = gnome.adw_toggle_group_new();
    gnome.adw_toggle_group_on_notify_active(made, move (self, what) => chosen(window, view, gnome.adw_toggle_group_get_active(self)));
    return made;
  }
  if (kind == names.ZAPP_BAR) return gnome.gtk_progress_bar_new();
  if (kind == names.ZAPP_BUSY_BAR) return busyBar(window, view);
  if (kind == names.ZAPP_BUSY_RING) return gnome.adw_spinner_new();
  if (kind == names.ZAPP_RING) return ring(window, view);
  if (kind == names.ZAPP_IMAGE) return gnome.gtk_picture_new();
  if (kind == names.ZAPP_GLYPH) return gnome.gtk_image_new();
  if (kind == names.ZAPP_SCROLL) {
    const made = gnome.gtk_scrolled_window_new();
    gnome.gtk_scrolled_window_set_policy(made, gnome.GTK_POLICY_NEVER, gnome.GTK_POLICY_AUTOMATIC);
    return made;
  }
  if (kind == names.ZAPP_SCROLL_ACROSS) return sideScroll(window, view);
  if (kind == names.ZAPP_WEB) return gnome.adw_bin_new();   // zapp_page fills it
  if (kind == names.ZAPP_POPOVER) return popover(window, view);
  if (kind == names.ZAPP_SHEET) return sheet(window, view);
  if (kind == names.ZAPP_PRESSABLE || kind == names.ZAPP_PRESS_OPENS) return pressable(window, view, gnome.GTK_ACCESSIBLE_ROLE_BUTTON);
  if (kind == names.ZAPP_PRESS_ARROW) {
    const arrow = pressable(window, view, gnome.GTK_ACCESSIBLE_ROLE_BUTTON);
    gnome.gtk_widget_set_focusable(arrow, 0);
    return arrow;
  }
  if (kind == names.ZAPP_PRESS_CHECK) return pressable(window, view, gnome.GTK_ACCESSIBLE_ROLE_CHECKBOX);
  if (kind == names.ZAPP_PRESS_SWITCH) return pressable(window, view, gnome.GTK_ACCESSIBLE_ROLE_SWITCH);
  if (kind == names.ZAPP_DROP) return drop(window, view);
  if (kind == names.ZAPP_DIVIDER) return divider(window, view);
  if (kind == names.ZAPP_CANVAS || kind == names.ZAPP_CANVAS_KEYS) return canvasArea(kind == names.ZAPP_CANVAS_KEYS);
  return canvas(window, view, gnome.GTK_ACCESSIBLE_ROLE_GENERIC);
}

export function zapp_add(number: i32, view: i32, parent: i32, kind: i32): void {
  match (windowAt(number)) {
    some(found) => {
      let window = found;
      while (window.views.length <= usize(view)) {
        window.views.push(Option.none);
      }
      const made = makeView(number, view, parent, kind);
      window.views[usize(view)] = Option.some(made);
      gnome.g_object_set_data(made.outer, VIEW, isize(view) + 1);
      put(in window, made, view);
    }
    none => {}
  }
}

function put(in window: LinuxWindow, view: LinuxView, number: i32): void {
  if (view.kind == names.ZAPP_SHEET) return;   // zapp_frame shows it over the window
  if (view.kind == names.ZAPP_POPOVER) {
    gnome.gtk_widget_set_parent(view.outer, window.root);
    return;
  }
  match (viewIn(in window, view.parent)) {
    some(around) => {
      if (isList(around.kind)) fillRow(view, number);
      else if (isScroll(around.kind)) gnome.gtk_scrolled_window_set_child(around.outer, view.outer);
      else if (around.kind == names.ZAPP_POPOVER) gnome.gtk_popover_set_child(around.outer, view.outer);
      else if (around.kind == names.ZAPP_SHEET) gnome.adw_dialog_set_child(around.outer, view.outer);
      else gnome.gtk_widget_set_parent(view.outer, around.inner);
    }
    none => gnome.gtk_widget_set_parent(view.outer, window.root);
  }
}

export function zapp_remove(number: i32, view: i32): void {
  match (windowAt(number)) {
    some(found) => {
      match (viewIn(in found, view)) {
        some(own) => {
          takeOut(in found, own, view);
          dropPage(own);
          let window = found;
          window.views[usize(view)] = Option.none;
        }
        none => {}
      }
    }
    none => {}
  }
}

function takeOut(in window: LinuxWindow, view: LinuxView, number: i32): void {
  if (view.row >= 0) leaveRow(view, number);
  if (view.kind == names.ZAPP_SHEET) {
    closeSheet(view);
    return;
  }
  if (view.tool) {
    const box = gnome.gtk_widget_get_parent(view.outer);
    if (box != null) gnome.gtk_box_remove(box, view.outer);
    return;
  }
  match (viewIn(in window, view.parent)) {
    some(around) => {
      if (isScroll(around.kind)) gnome.gtk_scrolled_window_set_child(around.outer, null);
      else if (around.kind == names.ZAPP_POPOVER) gnome.gtk_popover_set_child(around.outer, null);
      else if (around.kind == names.ZAPP_SHEET) gnome.adw_dialog_set_child(around.outer, null);
      else gnome.gtk_widget_unparent(view.outer);
    }
    none => gnome.gtk_widget_unparent(view.outer);
  }
}

function closeSheet(view: LinuxView): void {
  if (!view.open) return;
  let sheet = view;
  sheet.open = false;
  gnome.adw_dialog_force_close(sheet.outer);
}

// Moves an item of the toolbar into the title bar, where GNOME's apps have
// theirs. It keeps its own size there.
export function zapp_tool(number: i32, view: i32, place: i32): void {
  match (windowAt(number)) {
    some(window) => {
      match (viewIn(in window, view)) {
        some(own) => {
          if (own.tool) return;
          let item = own;
          item.tool = true;
          gnome.gtk_widget_unparent(item.outer);
          gnome.gtk_widget_set_valign(item.outer, gnome.GTK_ALIGN_CENTER);
          if (item.kind == names.ZAPP_FIELD) {
            gnome.gtk_editable_set_width_chars(item.outer, 8);
            gnome.gtk_editable_set_max_width_chars(item.outer, 24);
          }
          if (place == names.ZAPP_LEADS) gnome.gtk_box_prepend(window.starts, item.outer);
          else if (place == names.ZAPP_ENDS) gnome.gtk_box_append(window.ends, item.outer);
          else gnome.gtk_box_append(window.starts, item.outer);
        }
        none => {}
      }
    }
    none => {}
  }
}

export function zapp_text(window: i32, view: i32, in text: String): void {
  match (viewAt(window, view)) {
    some(own) => {
      hush(1);
      setText(in own, in text);
      hush(-1);
    }
    none => {}
  }
}

function setText(in view: LinuxView, in text: String): void {
  if (view.kind == names.ZAPP_TEXT) gnome.gtk_label_set_text(view.outer, text);
  if (view.kind == names.ZAPP_GLYPH) setIcon(view.outer, in text);
  if (view.kind == names.ZAPP_BUTTON) {
    if (text == "sidebar" || text == "inspector") gnome.gtk_button_set_child(view.outer, paneIcon(text == "inspector"));   // look.zs's
    else if (isIcon(in view)) {
      const image = gnome.gtk_image_new();
      setIcon(image, in text);
      gnome.gtk_button_set_child(view.outer, image);
    }
    else gnome.gtk_button_set_label(view.outer, text);
  }
  if (view.kind == names.ZAPP_CHECKBOX) gnome.gtk_check_button_set_label_or_null(view.outer, text);
  if (view.kind == names.ZAPP_FIELD || view.kind == names.ZAPP_PASSWORD) {
    gnome.gtk_editable_set_text(view.outer, text);
    gnome.gtk_editable_set_position(view.outer, -1);
  }
  if (view.kind == names.ZAPP_AREA) {
    const buffer = gnome.gtk_text_view_get_buffer(view.inner);
    gnome.gtk_text_buffer_set_text(buffer, text, -1);
  }
}

function isIcon(in view: LinuxView): boolean {
  return gnome.gtk_widget_has_css_class(view.outer, "image-button") != 0;
}

export function zapp_placeholder(window: i32, view: i32, in text: String): void {
  match (viewAt(window, view)) {
    some(own) => {
      if (own.kind == names.ZAPP_FIELD) gnome.gtk_entry_set_placeholder_text_or_null(own.outer, text);
      if (own.kind == names.ZAPP_PASSWORD) gnome.g_object_set_text(own.outer, "placeholder-text", text);
    }
    none => {}
  }
}

export function zapp_style(window: i32, view: i32, in look: String): void {
  match (viewAt(window, view)) {
    some(own) => {
      let styled = own;
      if (isList(own.kind)) {
        const height = gnome.g_ascii_strtod(look, null);   // its rows'
        styled.grabbed = math.toF32(height);
      } else {
        const text = own.kind == names.ZAPP_AREA ? copy own.inner : copy own.outer;
        styled.style = dress(text, copy own.style, in look);
        restyled(own.outer);
        if (own.kind == names.ZAPP_TEXT) layAnew(own.outer);   // its line height is in its layout
      }
    }
    none => {}
  }
}

// GTK gives a widget its new style's font, and forgets its size, as it draws the
// next frame. Zapp measures before that.
function restyled(in widget: gnome.GObject): void {
  const now = gnome.gtk_widget_create_pango_context(widget);
  const kept = gnome.gtk_widget_get_pango_context(widget);
  gnome.pango_context_set_font_description(kept, gnome.pango_context_get_font_description(now));
  gnome.gtk_widget_queue_resize(widget);
  let next = gnome.gtk_widget_get_first_child(widget);
  while (true) {
    const child = next;
    if (child == null) return;
    restyled(child);
    next = gnome.gtk_widget_get_next_sibling(child);
  }
}

export function zapp_tint(window: i32, view: i32, in look: String): void {
  match (viewAt(window, view)) {
    some(own) => {
      let tinted = own;
      tinted.tint = dress(own.outer, copy own.tint, in look);
    }
    none => {}
  }
}

export function zapp_box(window: i32, view: i32, in look: String, rise: f32, radius: f32, edge: f32, cuts: i32, seconds: f64): void {
  match (viewAt(window, view)) {
    some(own) => {
      let boxed = own;
      boxed.box = dress(own.outer, copy own.box, in look);
      boxed.edge = edge;
      clip(in own, cuts);
    }
    none => {}
  }
}

function clip(in view: LinuxView, on: i32): void {
  gnome.gtk_widget_set_overflow(view.outer, on != 0 ? gnome.GTK_OVERFLOW_HIDDEN : gnome.GTK_OVERFLOW_VISIBLE);
}

export function zapp_fade(window: i32, view: i32, opacity: f64, seconds: f64, curve: i32): void {
  match (viewAt(window, view)) {
    some(own) => {
      let faded = own;
      const eased = curve == names.ZAPP_LINEAR ? "linear" : curve == names.ZAPP_EASE_IN ? "ease-in" : curve == names.ZAPP_EASE_OUT ? "ease-out" : "ease-in-out";
      const moves = seconds > 0 ? `transition:all ${seconds}s ${eased};` : "";
      const look = seconds > 0 || opacity < 1 ? `opacity:${opacity};${moves}` : "";
      faded.fade = dress(own.outer, copy own.fade, in look);
      if (seconds <= 0 && opacity < 1) {
        // GTK fades from the last look it worked out, so one that comes in at
        // once, for a fade to start from, is worked out now.
        let color = gnome.GdkRGBA({ red: 0, green: 0, blue: 0, alpha: 0 });
        gnome.gtk_widget_get_color(own.outer, out color);
      }
    }
    none => {}
  }
}

export function zapp_turn(window: i32, view: i32, scale: f64, degrees: f64): void {
  match (viewAt(window, view)) {
    some(own) => {
      let turned = own;
      turned.scale = math.toF32(scale);
      turned.degrees = math.toF32(degrees);
      const canvas = gnome.gtk_widget_get_parent(own.outer);
      if (canvas != null) gnome.gtk_widget_queue_allocate(canvas);
    }
    none => {}
  }
}

export function zapp_set(window: i32, view: i32, what: i32, value: i32): void {
  match (viewAt(window, view)) {
    some(own) => setPart(window, view, own, what, value);
    none => {}
  }
}

function setPart(window: i32, number: i32, view: LinuxView, what: i32, value: i32): void {
  let own = view;
  const outer = own.outer;
  if (what == names.ZAPP_ENABLED) gnome.gtk_widget_set_sensitive(outer, value);
  if (what == names.ZAPP_HIDDEN) {
    if (own.kind == names.ZAPP_POPOVER) {
      own.open = false;
      gnome.gtk_popover_popdown(outer);
    } else if (own.kind == names.ZAPP_SHEET) {
      closeSheet(own);
    } else if (own.kind == names.ZAPP_LAYER) {
      own.unseen = value == names.ZAPP_UNSEEN;
      hideLayer(window, number, own, value != 0);
    } else {
      gnome.gtk_widget_set_visible(outer, value != 0 ? 0 : 1);
    }
  }
  if (what == names.ZAPP_ALIGN) {
    const at: f32 = value == 0 ? 0.5 : value == 1 ? 0 : 1;
    if (own.kind == names.ZAPP_TEXT) {
      gnome.gtk_label_set_xalign(outer, at);
      gnome.gtk_label_set_justify(outer, value == 0 ? gnome.GTK_JUSTIFY_CENTER : value == 1 ? gnome.GTK_JUSTIFY_LEFT : gnome.GTK_JUSTIFY_RIGHT);
    }
    if (own.kind == names.ZAPP_FIELD) gnome.gtk_editable_set_alignment(outer, at);
  }
  if (what == names.ZAPP_LINES) {
    gnome.gtk_label_set_wrap(outer, value != 1 ? 1 : 0);
    gnome.gtk_label_set_lines(outer, value > 0 ? value : -1);
    gnome.gtk_label_set_ellipsize(outer, value > 0 ? gnome.PANGO_ELLIPSIZE_END : gnome.PANGO_ELLIPSIZE_NONE);
  }
  if (what == names.ZAPP_SELECTABLE) {
    if (own.kind == names.ZAPP_TEXT) gnome.gtk_label_set_selectable(outer, value);
    if (isList(own.kind) && value != 0) selectRows(window, number, own, value == 2);
  }
  if (what == names.ZAPP_CHECKED) gnome.gtk_accessible_update_flag(outer, own.kind == names.ZAPP_PRESS_OPENS || own.kind == names.ZAPP_PRESS_ARROW ? gnome.GTK_ACCESSIBLE_STATE_EXPANDED : gnome.GTK_ACCESSIBLE_STATE_CHECKED, value);
  if (what == names.ZAPP_TITLE) setTitle(own.row, value != 0);
  if (what == names.ZAPP_LEVEL) setLevel(own.row, value);
  if (what == names.ZAPP_SUBMITS) own.submits = value != 0;
  if (what == names.ZAPP_DRAGS) own.drags = value != 0;
  if (what == names.ZAPP_CLIPPED) clip(in own, value);
  if (what == names.ZAPP_JUST_OVER) stack(window, own, value, true);
  if (what == names.ZAPP_JUST_UNDER) stack(window, own, value, false);
  if (what == names.ZAPP_EDGE) own.side = value;
  if (what == names.ZAPP_HEARS) hearPointer(window, number, outer, value == 2);
  if (what == names.ZAPP_FILLS) gnome.gtk_picture_set_content_fit(outer, value == 1 ? gnome.GTK_CONTENT_FIT_FILL : value == 2 ? gnome.GTK_CONTENT_FIT_CONTAIN : value == 3 ? gnome.GTK_CONTENT_FIT_COVER : gnome.GTK_CONTENT_FIT_SCALE_DOWN);
}

// GTK draws a widget's children in order, and asks the last one first where a
// click goes. A Loading's layer is a widget too, so a view in one and the one
// beside it may be in two: then the layer moves.
function stack(window: i32, view: LinuxView, beside: i32, over: boolean): void {
  let own = view.outer;
  const around = gnome.gtk_widget_get_parent(own);
  if (around == null) return;
  if (beside < 0) {
    gnome.gtk_widget_insert_before(own, around, null);
    return;
  }
  match (viewAt(window, beside)) {
    some(other) => {
      while (true) {
        const holder = gnome.gtk_widget_get_parent(own);
        if (holder == null) return;
        let next = other.outer;
        while (true) {
          const within = gnome.gtk_widget_get_parent(next);
          if (within == null) break;
          if (within == holder) {
            if (over) gnome.gtk_widget_insert_after(own, holder, next);
            else gnome.gtk_widget_insert_before(own, holder, next);
            return;
          }
          next = within;
        }
        // That one is outside this layer, so it's the layer's first, or last.
        if (over) gnome.gtk_widget_insert_after(own, holder, null);
        else gnome.gtk_widget_insert_before(own, holder, null);
        own = holder;
      }
    }
    none => {}
  }
}

export function zapp_number(window: i32, view: i32, what: i32, value: f64): void {
  match (viewAt(window, view)) {
    some(found) => {
      let own = found;
      if (what == names.ZAPP_VALUE) own.value = value;
      if (what == names.ZAPP_LEAST) own.least = value;
      if (what == names.ZAPP_MOST) own.most = value;
      hush(1);
      showNumber(window, view, in own, what);
      hush(-1);
    }
    none => {}
  }
}

function showNumber(window: i32, number: i32, in view: LinuxView, what: i32): void {
  const outer = view.outer;
  const kind = view.kind;
  const range = view.most - view.least;
  const known = range > 0 && view.value >= view.least;
  const at = view.value < 0 ? gnome.GTK_INVALID_LIST_POSITION() : u32(math.floor(view.value));
  if (kind == names.ZAPP_CHECKBOX) gnome.gtk_check_button_set_active(outer, view.value != 0 ? 1 : 0);
  if (kind == names.ZAPP_SWITCH) gnome.gtk_switch_set_active(outer, view.value != 0 ? 1 : 0);
  if (kind == names.ZAPP_SLIDER) {
    if (what != names.ZAPP_VALUE && range > 0) {
      gnome.gtk_range_set_range(outer, view.least, view.most);
      gnome.gtk_range_set_increments(outer, range / 100, range / 10);
    }
    if (view.value >= view.least) gnome.gtk_range_set_value(outer, view.value);
  }
  if (kind == names.ZAPP_COMBO) gnome.gtk_drop_down_set_selected(outer, at);
  if (kind == names.ZAPP_BAR && known) gnome.gtk_progress_bar_set_fraction(outer, (view.value - view.least) / range);
  if (kind == names.ZAPP_RING) gnome.gtk_widget_queue_draw(outer);
  if (what != names.ZAPP_VALUE) return;
  if (kind == names.ZAPP_SEGMENTS || kind == names.ZAPP_TABS) gnome.adw_toggle_group_set_active(outer, at);
  if (isList(kind) && view.selects) {
    const selection = modelOf(in view);
    if (selection != null) gnome.gtk_single_selection_set_selected(selection, at);
  }
  if ((kind == names.ZAPP_DATE || kind == names.ZAPP_CALENDAR) && view.value > 0) {
    const day = whole(math.toF32(view.value));
    const date = gnome.g_date_time_new_local(day / 10000, day / 100 % 100, day % 100, 0, 0, 0);
    if (date == null) return;
    gnome.gtk_calendar_select_day(view.inner, date);
    showDay(window, number, date);
  }
}

export function zapp_option(window: i32, view: i32, index: i32, in text: String): void {
  match (viewAt(window, view)) {
    some(own) => {
      hush(1);
      const at = u32(index);
      const model = copy own.model;
      match (model) {
        some(rows) => gnome.gtk_string_list_splice_same(rows, at, at < gnome.g_list_model_get_n_items(rows) ? 1 : 0, text, 1);
        none => setToggle(own.outer, at, in text);
      }
      hush(-1);
    }
    none => {}
  }
}

function setToggle(in group: gnome.GObject, at: u32, in text: String): void {
  if (at < gnome.adw_toggle_group_get_n_toggles(group)) {
    const toggle = gnome.adw_toggle_group_get_toggle(group, at);
    if (toggle != null) gnome.adw_toggle_set_label_or_null(toggle, text);
    return;
  }
  const toggle = gnome.adw_toggle_new();
  gnome.adw_toggle_set_label_or_null(toggle, text);
  gnome.adw_toggle_group_add(group, move toggle);
}

export function zapp_options_drop(window: i32, view: i32): void {
  match (viewAt(window, view)) {
    some(own) => {
      hush(1);
      const model = copy own.model;
      match (model) {
        some(rows) => gnome.gtk_string_list_splice_same(rows, 0, gnome.g_list_model_get_n_items(rows), "", 0);
        none => gnome.adw_toggle_group_remove_all(own.outer);
      }
      hush(-1);
    }
    none => {}
  }
}

// GTK calls these by the day or the choice they show, so theirs goes before it.
function nameShown(in own: LinuxView): void {
  let shown = "";
  if (own.kind == names.ZAPP_DATE) {
    const day = gnome.gtk_menu_button_get_label(own.outer);
    if (day != null) shown = String.from(day);
  }
  match (in own.model) {
    some(options) => {
      const choice = gnome.gtk_string_list_get_string(options, gnome.gtk_drop_down_get_selected(own.outer));
      if (choice != null) shown = String.from(choice);
    }
    none => {}
  }
  const name = own.label == "" ? copy shown : shown == "" ? copy own.label : `${own.label}, ${shown}`;
  nameOver(own.outer, in name);
  const button = gnome.gtk_widget_get_first_child(own.outer);   // which has the keyboard's focus
  if (button != null) nameOver(button, in name);
}

function nameOver(widget: gnome.GObject, in name: String): void {
  gnome.gtk_accessible_reset_relation(widget, gnome.GTK_ACCESSIBLE_RELATION_LABELLED_BY);
  gnome.gtk_accessible_update_text(widget, gnome.GTK_ACCESSIBLE_PROPERTY_LABEL, name);
}

export function zapp_label(window: i32, view: i32, in text: String): void {
  match (viewAt(window, view)) {
    some(own) => {
      if (own.row >= 0) {
        nameRow(own.row, text);
        return;
      }
      if (own.kind == names.ZAPP_DATE || own.kind == names.ZAPP_COMBO) {
        let named = own;
        named.label = copy text;
        nameShown(in named);
        return;
      }
      if (text == "") gnome.gtk_accessible_reset_property(own.inner, gnome.GTK_ACCESSIBLE_PROPERTY_LABEL);
      else gnome.gtk_accessible_update_text(own.inner, gnome.GTK_ACCESSIBLE_PROPERTY_LABEL, text);
      if (own.kind != names.ZAPP_BUTTON) return;
      const tip = isIcon(in own) ? copy text : "";
      gnome.gtk_widget_set_tooltip_text_or_null(own.outer, tip);
    }
    none => {}
  }
}

export function zapp_tip(window: i32, view: i32, in text: String): void {
  match (viewAt(window, view)) {
    some(own) => gnome.gtk_widget_set_tooltip_text_or_null(own.outer, text);
    none => {}
  }
}

// An input method started on a text, or is done: until then its keys are its own.
function composes(window: i32, view: i32, on: boolean): void {
  match (viewAt(window, view)) {
    some(own) => {
      let field = own;
      field.composes = on;
    }
    none => {}
  }
}
function hearsComposing(window: i32, view: i32, in field: gnome.GObject): void {
  const text = gnome.gtk_editable_get_delegate(field);   // which has the text, and the focus
  if (text != null) gnome.gtk_text_on_preedit_changed(text, move (self, preedit) => composes(window, view, String.from(preedit) != ""));
}

export function zapp_image(window: i32, view: i32, in path: String): i32 {
  match (viewAt(window, view)) {
    some(own) => {
      const image = appImage(in path);
      if (own.kind != names.ZAPP_BUTTON) {
        gnome.gtk_picture_set_paintable(own.outer, image);
        return image != null ? 1 : 0;
      }
      if (image == null) return 0;
      const picture = gnome.gtk_image_new_from_paintable(image);
      gnome.gtk_button_set_child(own.outer, picture);   // in place of its title
      return 1;
    }
    none => return 0;
  }
}

// A scroll that goes sideways, without a bar. GTK turns it by a trackpad, and by
// a wheel with Shift held; a plain wheel turns it unless that scrolls what's
// around it.
function sideScroll(window: i32, view: i32): gnome.GObject {
  const made = gnome.gtk_scrolled_window_new();
  gnome.gtk_scrolled_window_set_policy(made, gnome.GTK_POLICY_EXTERNAL, gnome.GTK_POLICY_NEVER);
  gnome.gtk_widget_add_css_class(made, "zapp-across");
  const wheel = gnome.gtk_event_controller_scroll_new(gnome.GTK_EVENT_CONTROLLER_SCROLL_VERTICAL);
  gnome.gtk_event_controller_scroll_on_scroll(wheel, move (self, across, down) => {
    if (down == 0 || gnome.gtk_event_controller_scroll_get_unit(self) != gnome.GDK_SCROLL_UNIT_WHEEL || isScrolled(window, view)) return 0;
    match (viewAt(window, view)) {
      some(own) => {
        const place = scrollOf(in own);
        gnome.gtk_adjustment_set_value(place, gnome.gtk_adjustment_get_value(place) + down * gnome.gtk_adjustment_get_step_increment(place));
        return 1;
      }
      none => return 0;
    }
  });
  gnome.gtk_widget_add_controller(made, move wheel);
  return made;
}

// Whether it's in something that scrolls.
function isScrolled(window: i32, view: i32): boolean {
  let at = view;
  while (true) {
    match (viewAt(window, at)) {
      some(own) => {
        if (own.kind == names.ZAPP_POPOVER || own.kind == names.ZAPP_SHEET) return false;
        if (at != view && (isScroll(own.kind) || isList(own.kind))) return true;
        at = own.parent;
      }
      none => return false;
    }
  }
}

function scrollOf(in view: LinuxView): gnome.GObject {
  if (view.kind == names.ZAPP_SCROLL_ACROSS) {
    const across = gnome.gtk_scrolled_window_get_hadjustment(view.outer);
    return across;
  }
  const adjustment = gnome.gtk_scrolled_window_get_vadjustment(view.outer);
  return adjustment;
}

export function zapp_scroll(window: i32, view: i32): f32 {
  match (viewAt(window, view)) {
    some(own) => {
      const place = gnome.gtk_adjustment_get_value(scrollOf(in own));
      return math.toF32(place);
    }
    none => return 0;
  }
}

// None on a desktop whose bars are over the content, as GNOME's are, or where
// everything fits.
// shortcut: turning that setting on or off shows at the next layout, listen for it when someone asks
export function zapp_scroll_bar(window: i32, view: i32): f32 {
  const settings = gnome.gtk_settings_get_default();
  if (settings == null || gnome.g_object_get_flag(settings, "gtk-overlay-scrolling") != 0) return 0;
  match (viewAt(window, view)) {
    some(own) => {
      let tall = gnome.gtk_adjustment_get_upper(scrollOf(in own));
      const rows = copy own.model;
      match (rows) {
        some(model) => {   // GTK finds out later
          if (own.grabbed > 0 || tall == 0) tall = f64(gnome.g_list_model_get_n_items(model)) * f64(own.grabbed > 0 ? whole(own.grabbed) : 24);
        }
        none => {}
      }
      if (tall < f64(own.height) + 1) return 0;
      const bar = gnome.gtk_scrolled_window_get_vscrollbar(own.outer);
      return f32(measure(bar, gnome.GTK_ORIENTATION_HORIZONTAL, -1).least);
    }
    none => return 0;
  }
}

export function zapp_scroll_to(window: i32, view: i32, place: f32): void {
  match (viewAt(window, view)) {
    some(own) => gnome.gtk_adjustment_set_value(scrollOf(in own), f64(place));
    none => {}
  }
}

export function zapp_rows_add(window: i32, view: i32, at: i32, count: i32): void {
  changeRows(window, view, at, 0, count);
}

export function zapp_rows_drop(window: i32, view: i32, at: i32, count: i32): void {
  changeRows(window, view, at, count, 0);
}

export function zapp_rows_move(window: i32, view: i32, row: i32, to: i32): void {
  const first = row < to ? row : to;
  const count = (row < to ? to : row) - first + 1;
  changeRows(window, view, first, count, count);   // in one step, or GTK scrolls after the row
}

// Opens a popover or a sheet, or gives an open one its new size and place.
function present(in window: LinuxWindow, view: LinuxView): void {
  let own = view;
  const outer = own.outer;
  if (own.kind == names.ZAPP_SHEET) {
    gnome.adw_dialog_set_content_width(outer, whole(own.width));
    gnome.adw_dialog_set_content_height(outer, whole(own.height));
    if (!own.open) gnome.adw_dialog_present(outer, window.handle);
  } else {
    match (viewIn(in window, own.parent)) {
      some(anchor) => {
        let at;
        if (gnome.gtk_widget_compute_bounds(anchor.outer, window.root, out at) != 0) {
          gnome.gtk_popover_set_pointing_to(outer, gnome.GdkRectangle({ x: whole(at.origin.x), y: whole(at.origin.y), width: whole(at.size.width), height: whole(at.size.height) }));
        }
      }
      none => {}
    }
    gnome.gtk_popover_set_position(outer, own.side == 0 ? gnome.GTK_POS_TOP : own.side == 1 ? gnome.GTK_POS_BOTTOM : own.side == 2 ? gnome.GTK_POS_LEFT : gnome.GTK_POS_RIGHT);
    if (!own.open) gnome.gtk_popover_popup(outer);
  }
  own.open = true;
}

export function zapp_frame(number: i32, view: i32, x: f32, y: f32, width: f32, height: f32): void {
  match (windowAt(number)) {
    some(window) => {
      match (viewIn(in window, view)) {
        some(found) => {
          let own = found;
          const sized = own.width != width || own.height != height;
          const presents = own.kind == names.ZAPP_POPOVER || own.kind == names.ZAPP_SHEET;
          if (!sized && own.x == x && own.y == y && !presents) return;
          own.x = x;
          own.y = y;
          own.width = width;
          own.height = height;
          if (presents) {
            present(in window, own);
            return;
          }
          if (sized) resizeAround(in window, in own);
          if (sized && own.row >= 0) setTall(own.row, height);
          const canvas = gnome.gtk_widget_get_parent(own.outer);
          if (canvas != null) gnome.gtk_widget_queue_allocate(canvas);
        }
        none => {}
      }
    }
    none => {}
  }
}

// What sizes itself by its content has to hear of the content's new size.
function resizeAround(in window: LinuxWindow, in view: LinuxView): void {
  match (viewIn(in window, view.parent)) {
    some(around) => {
      const scrolls = isScroll(around.kind);
      if (scrolls || around.kind == names.ZAPP_POPOVER || around.kind == names.ZAPP_SHEET) gnome.gtk_widget_queue_resize(view.outer);
      // GTK learns this at its next layout, and until then keeps a scroll within the old length.
      const length = around.kind == names.ZAPP_SCROLL_ACROSS ? view.width : view.height;
      if (scrolls) gnome.gtk_adjustment_set_upper(scrollOf(in around), f64(-math.floor(-length)));
    }
    none => {}
  }
}

export function zapp_measure(window: i32, view: i32, available: f32, out width: f32, out height: f32): void {
  width = 0;
  height = 0;
  match (viewAt(window, view)) {
    some(own) => {
      const across = measure(own.outer, gnome.GTK_ORIENTATION_HORIZONTAL, -1);
      const isText = own.kind == names.ZAPP_TEXT;
      let wide = across.size;
      if (isText && available > 0 && f32(wide) > available) wide = whole(available) > across.least ? whole(available) : across.least;
      const down = measure(own.outer, gnome.GTK_ORIENTATION_VERTICAL, isText ? wide : -1);
      width = f32(wide);
      height = f32(down.size);
    }
    none => {}
  }
}

export function zapp_focus(number: i32, view: i32, on: i32): void {
  match (windowAt(number)) {
    some(window) => {
      match (viewIn(in window, view)) {
        some(own) => {
          if (on != 0) {
            const took = gnome.gtk_widget_grab_focus(own.inner) != 0;
            match (own.web) {
              some(web) => {
                let page = web;
                page.wants = !took;   // one that waits takes it as it shows
              }
              none => {}
            }
          } else if (viewOf(number) == view) gnome.gtk_window_set_focus(window.handle, null);
        }
        none => {}
      }
    }
    none => {}
  }
}

export function zapp_focused(window: i32, view: i32): i32 {
  return viewOf(window) == view ? 1 : 0;
}

export function zapp_keyboard(window: i32): i32 {
  return viewOf(window);
}

export function zapp_menu_of(window: i32, view: i32): void {
  match (viewAt(window, view)) {
    some(found) => {
      if (found.menu) return;
      let own = found;
      own.menu = true;
      const click = gnome.gtk_gesture_click_new();
      gnome.gtk_gesture_single_set_button(click, 3);
      gnome.gtk_gesture_click_on_pressed(click, move (self, times, x, y) => {
        if (askMenu(window, view, x, y)) gnome.gtk_gesture_set_state(self, gnome.GTK_EVENT_SEQUENCE_CLAIMED);
      });
      gnome.gtk_widget_add_controller(own.outer, move click);
    }
    none => {}
  }
}
