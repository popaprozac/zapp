// A list's rows. GTK makes and drops them while it lays out, or while Z
// changes them, so Z is told once that's over.
@thread(main);

import math from "std/math";
import names from "../shared/names.h";
import { LinuxRow, LinuxView, desk, hush, picked, tell, tellNumber, viewAt, viewOf } from "./desk.zs";
import gnome from "./gnome.h";
import { canvas, whole } from "./windows.zs";

const ROW: String = "zapp-row";   // on a row's canvas: its number and 1
const NO_VIEW: i32 = 1073741824;  // what a row's canvas has as its view

function rowAt(number: i32): Option<LinuxRow> {
  const all = desk();
  if (number < 0 || usize(number) >= all.rows.length) return Option.none;
  return all.rows[usize(number)];
}

function rowOf(item: gnome.GObject): i32 {
  const holder = gnome.gtk_list_item_get_child(item);
  if (holder == null) return -1;
  return i32(gnome.g_object_get_data(holder, ROW)) - 1;
}

internal function isList(kind: i32): boolean {
  return kind == names.ZAPP_LIST || kind == names.ZAPP_TABLE;
}

// Makes a list's rows, or the cells of a table's column.
function rowMaker(window: i32, list: i32, column: i32): gnome.GObject {
  const factory = gnome.gtk_signal_list_item_factory_new();
  gnome.gtk_signal_list_item_factory_on_setup(factory, move (self, item) => setUp(window, list, column, copy item));
  gnome.gtk_signal_list_item_factory_on_bind(factory, move (self, item) => show(rowOf(copy item), Option.some(copy item)));
  gnome.gtk_signal_list_item_factory_on_unbind(factory, move (self, item) => show(rowOf(copy item), Option.none));
  gnome.gtk_signal_list_item_factory_on_teardown(factory, move (self, item) => tearDown(rowOf(copy item)));
  return factory;
}

internal function makeList(window: i32, list: i32, model: gnome.GObject): gnome.GObject {
  const made = gnome.gtk_list_view_new(gnome.gtk_no_selection_new(move model), rowMaker(window, list, 0));
  gnome.gtk_widget_add_css_class(made, "zapp-list");
  gnome.gtk_list_view_on_activate(made, move (self, place) => { tellNumber(names.ZAPP_ROW_OPENED, window, list, f64(place)); });
  return made;
}

internal function makeTable(window: i32, list: i32, model: gnome.GObject): gnome.GObject {
  const made = gnome.gtk_column_view_new(gnome.gtk_no_selection_new(move model));
  gnome.gtk_widget_add_css_class(made, "zapp-table");
  gnome.gtk_column_view_on_activate(made, move (self, place) => { tellNumber(names.ZAPP_ROW_OPENED, window, list, f64(place)); });
  const sorter = gnome.gtk_column_view_get_sorter(made);
  if (sorter != null) gnome.gtk_sorter_on_changed(sorter, move (self, change) => {
    if (desk().quiet > 0) return;
    const by = gnome.gtk_column_view_sorter_get_primary_sort_column(self);
    if (by != null) tellNumber(names.ZAPP_SORTED, window, list, f64(gnome.g_object_get_data(by, ROW)));
  });
  return made;
}

export function zapp_column(window: i32, view: i32, column: i32, in title: String, sorts: i32): void {
  match (viewAt(window, view)) {
    some(found) => {
      let table = found;
      if (usize(column) < table.columns.length) {
        gnome.gtk_column_view_column_set_title(table.columns[usize(column)], title);
        return;
      }
      const made = gnome.gtk_column_view_column_new(title, rowMaker(window, view, column));
      gnome.g_object_set_data(made, ROW, isize(column));
      gnome.gtk_column_view_column_set_resizable(made, 1);
      // GTK marks a title and takes clicks on it for a column with a sorter.
      // Z sorts the rows, so this one has nothing to compare.
      if (sorts != 0) gnome.gtk_column_view_column_set_sorter(made, gnome.gtk_string_sorter_new(null));
      gnome.gtk_column_view_column_on_notify_fixed_width(made, move (self, what) => {
        if (desk().quiet > 0) return;
        let all = desk();
        all.place = f64(gnome.gtk_column_view_column_get_fixed_width(self));
        tellNumber(names.ZAPP_WIDENED, window, view, f64(column));
      });
      gnome.gtk_column_view_append_column(table.inner, made);
      table.columns.push(made);
    }
    none => {}
  }
}

export function zapp_column_width(window: i32, view: i32, column: i32, width: f32): void {
  match (viewAt(window, view)) {
    some(table) => {
      hush(1);
      gnome.gtk_column_view_column_set_fixed_width(table.columns[usize(column)], whole(width));
      hush(-1);
    }
    none => {}
  }
}

export function zapp_sorted(window: i32, view: i32, column: i32, down: i32): void {
  match (viewAt(window, view)) {
    some(table) => {
      const order = down != 0 ? gnome.GTK_SORT_DESCENDING : gnome.GTK_SORT_ASCENDING;
      hush(1);
      if (column < 0) gnome.gtk_column_view_sort_by_column(table.inner, null, order);
      else gnome.gtk_column_view_sort_by_column(table.inner, table.columns[usize(column)], order);
      hush(-1);
    }
    none => {}
  }
}

internal function modelOf(in list: LinuxView): gnome.GObject | null {
  if (list.kind == names.ZAPP_TABLE) return gnome.gtk_column_view_get_model(list.inner);
  return gnome.gtk_list_view_get_model(list.inner);
}

function setModel(in list: LinuxView, in model: gnome.GObject): void {
  if (list.kind == names.ZAPP_TABLE) gnome.gtk_column_view_set_model(list.inner, model);
  else gnome.gtk_list_view_set_model(list.inner, model);
}

// What a screen reader calls the row, or the cell.
internal function nameRow(number: i32, in text: String): void {
  match (rowAt(number)) {
    some(row) => {
      match (viewAt(row.window, row.list)) {
        some(list) => {
          const cell = gnome.gtk_widget_get_parent(row.holder);
          if (list.kind == names.ZAPP_TABLE) {
            if (cell != null) gnome.gtk_accessible_update_text(cell, gnome.GTK_ACCESSIBLE_PROPERTY_LABEL, text);
            return;
          }
        }
        none => {}
      }
      const item = copy row.item;
      match (item) {
        some(shown) => gnome.gtk_list_item_set_accessible_label(shown, text);
        none => {}
      }
    }
    none => {}
  }
}

// A section's title, which the mouse passes through. The keys still select it,
// as GTK would otherwise stop at it without a word; Z then goes on to the next
// row.
internal function setTitle(number: i32, title: boolean): void {
  match (rowAt(number)) {
    some(row) => {
      const around = gnome.gtk_widget_get_parent(row.holder);
      if (around != null) gnome.gtk_widget_set_can_target(around, title ? 0 : 1);
    }
    none => {}
  }
}

internal function setLevel(number: i32, level: i32): void {
  match (rowAt(number)) {
    some(row) => {
      const around = gnome.gtk_widget_get_parent(row.holder);
      if (around != null) gnome.gtk_accessible_update_number(around, gnome.GTK_ACCESSIBLE_PROPERTY_LEVEL, level);
    }
    none => {}
  }
}

export function zapp_row_go(window: i32, view: i32, row: i32, above: i32): void {
  match (viewAt(window, view)) {
    some(list) => {
      gnome.gtk_list_view_scroll_to(list.inner, u32(row), gnome.GTK_LIST_SCROLL_FOCUS, null);
      const took = gnome.gtk_widget_grab_focus(list.inner);
      // GTK only keeps the last place it's told.
      if (above != row) gnome.gtk_list_view_scroll_to(list.inner, u32(above), gnome.GTK_LIST_SCROLL_NONE, null);
    }
    none => {}
  }
}

// GTK shows next to nothing of a list told to scroll before it has a size, so
// this waits for one. It also guesses the height of a row it hasn't shown: the
// row is made in the first frame, has its height in the second, and is where it
// belongs after the third.
export function zapp_row_show(window: i32, view: i32, row: i32): void {
  match (viewAt(window, view)) {
    some(list) => {
      let own = list;
      const shows = own.shows > 0;
      own.shows = 3;
      if (!shows) const ticking = gnome.gtk_widget_add_tick_callback(own.inner, move (self, clock) => showSelected(window, view) ? 1 : 0);
    }
    none => {}
  }
}

// Whether it has more to do at the next frame.
function showSelected(window: i32, view: i32): boolean {
  match (viewAt(window, view)) {
    some(list) => {
      let own = list;
      let about: gnome.graphene_rect_t;
      if (gnome.gtk_widget_compute_bounds(own.inner, own.inner, out about) == 0 || about.size.height <= 0) return true;
      own.shows = own.shows - 1;
      const rows = modelOf(in own);
      if (rows == null) return false;
      const at = gnome.gtk_single_selection_get_selected(rows);
      // In a list that has the keyboard, the arrow keys go on from the row. A control in a row keeps it.
      if (at != gnome.GTK_INVALID_LIST_POSITION()) scrollTo(in own, at, viewOf(window) == view ? gnome.GTK_LIST_SCROLL_FOCUS : gnome.GTK_LIST_SCROLL_NONE);
      return own.shows > 0;
    }
    none => return false;
  }
}

// As little as it takes.
function scrollTo(in list: LinuxView, row: u32, how: gnome.GtkListScrollFlags): void {
  if (list.kind == names.ZAPP_TABLE) gnome.gtk_column_view_scroll_to(list.inner, row, null, how, null);
  else gnome.gtk_list_view_scroll_to(list.inner, row, how, null);
}

function setUp(window: i32, list: i32, column: i32, item: gnome.GObject): void {
  let all = desk();
  let number: usize = 0;
  while (number < all.rows.length && isUsed(i32(number))) {
    number = number + 1;
  }
  const holder = canvas(window, NO_VIEW, gnome.GTK_ACCESSIBLE_ROLE_GENERIC);
  const row = new LinuxRow({ window: window, list: list, column: column, holder: holder, item: Option.none, view: -1, waits: false });
  if (number == all.rows.length) all.rows.push(Option.some(row));
  else all.rows[number] = Option.some(row);
  gnome.g_object_set_data(holder, ROW, isize(number) + 1);
  gnome.gtk_list_item_set_child(item, holder);
  match (viewAt(window, list)) {
    some(own) => {
      gnome.gtk_widget_set_size_request(holder, -1, own.grabbed > 0 ? whole(own.grabbed) : 24);
      if (own.drags) makeDraggable(holder, i32(number));
    }
    none => {}
  }
}

function isUsed(number: i32): boolean {
  match (rowAt(number)) {
    some(row) => return true;
    none => return false;
  }
}

function tearDown(number: i32): void {
  let all = desk();
  if (isUsed(number)) all.rows[usize(number)] = Option.none;
}

function show(number: i32, item: Option<gnome.GObject>): void {
  match (rowAt(number)) {
    some(found) => {
      let row = found;
      row.item = item;
      if (row.waits) return;
      row.waits = true;
      let all = desk();
      all.waiting.push(number);
      if (all.waiting.length == 1) gnome.g_idle_add_full(gnome.G_PRIORITY_HIGH, move () => {   // before the next frame
        tellRows();
        return 0;
      });
    }
    none => {}
  }
}

function tellRows(): void {
  let all = desk();
  const waiting = copy all.waiting;
  all.waiting = Array<i32>();
  for (const number of waiting) {
    match (rowAt(number)) {
      some(row) => tellRow(number, row);
      none => {}
    }
  }
}

function tellRow(number: i32, found: LinuxRow): void {
  let row = found;
  row.waits = false;
  match (viewAt(row.window, row.list)) {
    some(list) => {
      const before = row.view;
      row.view = -1;
      if (before >= 0) tell(names.ZAPP_ROW_GONE, row.window, before, "");
      const place = placeOf(in row);
      if (place < 0) return;
      let all = desk();
      all.filling = number;
      all.place = f64(row.column);
      tellNumber(names.ZAPP_ROW, row.window, row.list, f64(place));
      all.filling = -1;
    }
    none => {}
  }
}

// Which of the list's rows it shows, or -1.
function placeOf(in row: LinuxRow): i32 {
  match (row.item) {
    some(item) => {
      const place = gnome.gtk_list_item_get_position(item);
      return place == gnome.GTK_INVALID_LIST_POSITION() ? -1 : i32(place);
    }
    none => return -1;
  }
}

// How tall what a row shows is, in a list whose rows have no height.
internal function setTall(number: i32, height: f32): void {
  match (rowAt(number)) {
    some(row) => gnome.gtk_widget_set_size_request(row.holder, -1, whole(height));
    none => {}
  }
}

// Puts a view Z made for a row in it, and takes it out.
internal function fillRow(view: LinuxView, number: i32): void {
  const filling = desk().filling;
  match (rowAt(filling)) {
    some(found) => {
      let row = found;
      let own = view;
      own.row = filling;
      row.view = number;
      gnome.gtk_widget_set_parent(own.outer, row.holder);
    }
    none => {}
  }
}

internal function leaveRow(in view: LinuxView, number: i32): void {
  match (rowAt(view.row)) {
    some(found) => {
      let row = found;
      if (row.view == number) row.view = -1;
    }
    none => {}
  }
  gnome.gtk_widget_unparent(view.outer);
}

// The user moves a row by dragging it over another of the same list.
function makeDraggable(in holder: gnome.GObject, number: i32): void {
  const source = gnome.gtk_drag_source_new();
  gnome.gtk_drag_source_set_actions(source, gnome.GDK_ACTION_MOVE);
  const content = gnome.gdk_content_provider_new_int(number);
  gnome.gtk_drag_source_set_content(source, content);
  gnome.gtk_drag_source_on_drag_begin(source, move (self, drag) => {
    let all = desk();
    all.dragged = number;
    const widget = gnome.gtk_event_controller_get_widget(self);
    const shown = gnome.gtk_widget_paintable_new(widget);
    let x: f64;
    let y: f64;
    if (gnome.gtk_gesture_get_point(self, null, out x, out y) == 0) return;
    gnome.gtk_drag_source_set_icon(self, shown, whole(math.toF32(x)), whole(math.toF32(y)));
  });
  gnome.gtk_widget_add_controller(holder, move source);
  const target = gnome.gtk_drop_target_new(gnome.G_TYPE_INT(), gnome.GDK_ACTION_MOVE);
  gnome.gtk_drop_target_on_drop(target, move (self, value, x, y) => dropOn(number) ? 1 : 0);
  gnome.gtk_widget_add_controller(holder, move target);
}

function dropOn(number: i32): boolean {
  let all = desk();
  match (rowAt(all.dragged)) {
    some(dragged) => {
      match (rowAt(number)) {
        some(under) => {
          const row = placeOf(in dragged);
          const to = placeOf(in under);
          if (under.window != dragged.window || under.list != dragged.list || row < 0 || to < 0 || row == to) return false;
          all.place = f64(to);
          tellNumber(names.ZAPP_ROW_MOVED, under.window, under.list, f64(row));
          return true;
        }
        none => return false;
      }
    }
    none => return false;
  }
}

internal function selectRows(window: i32, number: i32, view: LinuxView, several: boolean): void {
  let list = view;
  const rows = copy list.model;
  match (rows) {
    some(model) => {
      if (several) {
        const all = gnome.gtk_multi_selection_new(copy model);
        gnome.gtk_selection_model_on_selection_changed(all, move (self, place, count) => picked(window, number, 0));
        setModel(in list, all);
        return;
      }
      const selection = gnome.gtk_single_selection_new(copy model);
      gnome.gtk_single_selection_set_autoselect(selection, 0);
      gnome.gtk_single_selection_set_can_unselect(selection, 1);
      gnome.gtk_single_selection_set_selected(selection, gnome.GTK_INVALID_LIST_POSITION());
      gnome.gtk_single_selection_on_notify_selected(selection, move (self, what) => {
        const at = gnome.gtk_single_selection_get_selected(self);
        picked(window, number, at == gnome.GTK_INVALID_LIST_POSITION() ? -1 : f64(at));
      });
      setModel(in list, selection);
      list.selects = true;
    }
    none => {}
  }
}

// In a list any number of whose rows can be selected.
export function zapp_rows_mark(window: i32, view: i32, at: i32, count: i32, on: i32): void {
  match (viewAt(window, view)) {
    some(list) => {
      const rows = modelOf(in list);
      if (rows == null || count <= 0) return;
      hush(1);
      if (on != 0) gnome.gtk_selection_model_select_range(rows, u32(at), u32(count), 0);
      else gnome.gtk_selection_model_unselect_range(rows, u32(at), u32(count));
      hush(-1);
    }
    none => {}
  }
}

export function zapp_rows_picked(window: i32, view: i32, next: i32, out at: i32): i32 {
  at = next;
  match (viewAt(window, view)) {
    some(list) => {
      const rows = modelOf(in list);
      if (rows == null) return 0;
      const all = i32(gnome.g_list_model_get_n_items(rows));
      let first = next;
      while (first < all && gnome.gtk_selection_model_is_selected(rows, u32(first)) == 0) {
        first = first + 1;
      }
      let end = first;
      while (end < all && gnome.gtk_selection_model_is_selected(rows, u32(end)) != 0) {
        end = end + 1;
      }
      at = first;
      return end - first;
    }
    none => return 0;
  }
}

function isAtTop(in list: LinuxView): boolean {
  const adjustment = gnome.gtk_scrolled_window_get_vadjustment(list.outer);
  return gnome.gtk_adjustment_get_value(adjustment) <= 0;
}

// `added` new rows in place of `removed`. GTK keeps the first row it shows
// where it is, which hides a new one above it.
internal function changeRows(window: i32, view: i32, at: i32, removed: i32, added: i32): void {
  match (viewAt(window, view)) {
    some(list) => {
      const rows = copy list.model;
      match (rows) {
        some(model) => {
          hush(1);
          gnome.gtk_string_list_splice_same(model, u32(at), u32(removed), "", u32(added));
          if (at == 0 && added > 0 && isAtTop(in list)) scrollTo(in list, 0, gnome.GTK_LIST_SCROLL_NONE);
          hush(-1);
        }
        none => {}
      }
    }
    none => {}
  }
}
