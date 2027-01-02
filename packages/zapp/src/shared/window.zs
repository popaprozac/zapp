// A window and the views in it. native.h draws them; what they look
// like, where the panes go and what an event means is here. Views this
// backend doesn't draw yet are empty containers, so the rest of the window
// still lays out.

import math from "std/math";
import { target } from "std/target";
import { thread } from "std/thread";
import { Frame, Insets, Measure, Position, Proposal, Size } from "layout";
import { BridgeSession } from "../bridge.zs";
import console from "../console.zs";
import { CookieAnswer, CookieStep } from "../cookies.zs";
import { Animation, Box, ButtonKind, CalendarDate, CanvasPicture, Color, ControlSize, CustomFont, Font, ImageScaling, ImageSource, Interaction, KeyPress, MenuPlace, NativeWindow, PageAction, PageFind, PageMatches, PageSpec, PaneLimits, PointerEvent, PointerMove, PointerStep, PopoverEdge, PressableRole, RowChange, RowColumn, RowSelection, RowSpan, ScriptAnswer, TextAlign, TextMetrics, TextStyle, ToolbarGroup, ToolbarKind, ToolbarSlot, TreePlace, ViewId, WindowBackground, WindowButton, WindowPane, WindowSpec, WindowState } from "../host.zs";
import { Menu, MenuItem, Shortcut, keyOf } from "../menu.zs";
import { MoveTarget } from "../navigation.zs";
import { columnWidths, dragColumn } from "../columns.zs";
import { dragPane, paneWidths } from "../split.zs";
import { Covered, coveredPart } from "../titlebar.zs";
import { isAdaptive } from "./color.zs";
import { imagePlace, linesOf } from "./files.zs";
import { modifiersOf } from "./keys.zs";
import { ContextMenu, SharedMenu, isStandard } from "./menu.zs";
import names from "./names.h";
@if(!target.linux)
import native from "./native.h";
@if(target.linux)
import native from "../linux/native.zs";
import { SharedPage, writeToFile } from "./page.zs";
import { CanvasView, askJar, backIcon, bareLook, bareTint, boxLook, buttonLook, buttonTint, checkboxLook, choiceLook, dividerLook, eventText, fieldLook, fontFamily, headerHeight, iconButtonLook, iconLook, iconText, inspectorIcon, keyCode, lookInPage, measureLine, mutePage, plainTint, resourceFolder, rowLook, setBehind, setThrough, shadowRise, sidebarIcon, showTools, textLook, zoomPage } from "./system.zs";

function isPressable(kind: i32): boolean {
  return kind == names.ZAPP_PRESSABLE || kind == names.ZAPP_PRESS_CHECK || kind == names.ZAPP_PRESS_SWITCH || kind == names.ZAPP_PRESS_OPENS || kind == names.ZAPP_PRESS_ARROW;
}

// One view, by its ViewId.
@thread(main)
class View {
  kind: i32;            // native.h's; 0 once removed
  parent: i32;          // -1: the window itself
  frame: Frame;
  text: String;         // a text's, a button's or a stack's screen's title, or what a field last said
  font: Font;
  color: Color;
  button: ButtonKind;
  tint: Option<Color>;  // a button's, or a divider's while it's lit
  icon: boolean;        // a button shows an icon or an image, not a title
  label: String;        // a toolbar button's or an image's, which a screen reader says
  scaling: Option<ImageScaling>;   // an image's
  own: f32;             // an icon's side at its font's size
  side: f32;            // an icon's side when its frame sets it, or 0
  size: ControlSize;
  bare: Option<Insets>; // a field's without a frame: how far in its text starts
  value: f64;           // a control's, as native.h gives it
  least: f64;           // a stepper's limits, and how far an arrow takes it
  most: f64;
  step: f64;
  options: Array<String>;   // a choice's, or a Tabs' labels
  box: Box;             // a container's paint
  part: f32;            // setOpacity's: how much of that shows
  filled: i32;          // the view that fills a pressable, a drop target or an image; -1: none yet
  enabled: boolean;
  hidden: boolean;      // a layer's
  run: Option<@thread(main) () => void>;                 // a button's pressed, a field's submitted, or a pane's resized
  edited: Option<@thread(main) (in text: String) => void>;
  picked: Option<@thread(main) (value: f64) => void>;    // what the user set a control's value to
  dropped: Option<@thread(main) (paths: Array<String>) => void>;
  moved: Option<@thread(main) (step: PointerStep) => void>;   // where the pointer is while it holds a pressable
  canvas: Option<CanvasView>;
  hovered: Option<@thread(main) (how: PointerMove, event: PointerEvent) => void>;
  menu: Option<ContextMenu>;
  keys: Option<@thread(main) (in press: KeyPress) => boolean>;   // hears those pressed in it
  split: Option<SplitPanes>;
  tabs: Option<TabPages>;
  stack: Option<ScreenStack>;
  list: Option<ListRows>;

  // Lets go of what the app gave it.
  function drop(): void {
    let gone = this;
    gone.run = Option.none;
    gone.edited = Option.none;
    gone.picked = Option.none;
    gone.dropped = Option.none;
    gone.moved = Option.none;
    gone.hovered = Option.none;
    const canvas = gone.canvas;
    match (canvas) {
      some(drawn) => drawn.drop();
      none => {}
    }
    gone.canvas = Option.none;
    gone.keys = Option.none;
    gone.stack = Option.none;
    gone.list = Option.none;
    const menu = gone.menu;
    match (menu) {
      some(context) => context.drop();
      none => {}
    }
    gone.menu = Option.none;
  }
}

// What ZAPP_HOVERED says, in an app's words.
@thread(main)
function tellPointer(tell: @thread(main) (how: PointerMove, event: PointerEvent) => void): void {
  const what = i32(native.zapp_event_time());
  const step = what % 4;
  const held = what / 32;
  const control = (held & names.ZAPP_CONTROL) != 0;
  const event = PointerEvent({
    x: math.toF32(native.zapp_event_number()),
    y: math.toF32(native.zapp_event_place()),
    button: u32(what / 4 % 4),
    pressed: (what & 16) != 0,
    shift: (held & names.ZAPP_SHIFT) != 0,
    command: control,
    option: (held & names.ZAPP_ALT) != 0,
    control: control,
  });
  const how = step == names.ZAPP_POINTER_DOWN ? PointerMove.down : step == names.ZAPP_POINTER_UP ? PointerMove.up : step == names.ZAPP_POINTER_LEAVE ? PointerMove.leave : PointerMove.move;
  tell(how, event);
}

// The window's toolbar: a row above its content, each group over its pane. A
// stack's Back button is first over the content.
@thread(main)
class Toolbar {
  bar: usize;
  back: i32;            // -1: none
  slots: Array<ToolbarSlot>;
  views: Array<i32>;    // by slot; -1: a space
}

// What the window's tree animates with, while it does.
@thread(main)
class Ticks {
  run: Option<@thread(main) (time: f64) => boolean>;
}

// The sidebar or the inspector. Its view is in a layer, which hides it, with
// the divider at its edge.
@thread(main)
class Pane {
  sidebar: boolean;
  layer: usize;
  view: usize;
  divider: usize;
  width: f32;
  least: f32;
  most: f32;    // 0: no limit
  shown: boolean;
  hides: boolean;   // the user can hide it
  headed: boolean;  // it has a header, which goes up beside the window's buttons
}

// A split's panes, and the dividers between them.
@thread(main)
class SplitPanes {
  holdsFirst: boolean;
  least: f64;
  panes: Array<usize>;
  dividers: Array<usize>;
  widths: Array<f64>;    // not rounded to pixels, as the panes are
}

// A Tabs: the row of tabs, and under it a layer for each, one of them shown.
@thread(main)
class TabPages {
  bar: usize;
  layers: Array<usize>;
  views: Array<usize>;
}

// A stack's screens, each in a layer: the shown one's is the only one not
// hidden.
@thread(main)
class ScreenStack {
  shown: usize;    // its view; 0 before the first
  depth: usize;    // how many screens are over the first
  popped: @thread(main) (depth: usize) => void;
}

// A list's rows on screen, or a table's.
@thread(main)
class ListRows {
  view: usize;     // the native list: inside a table's own view where Zapp makes the header
  height: f32;     // each one's; 0: setRowHeight says
  several: boolean;   // can be selected at once
  count: usize;    // all of them
  shown: Array<ShownRow>;
  columns: Array<RowColumn>;   // a table's, as wide as the app or the user said
  widths: Array<f32>;          // and as they show
  header: Array<HeaderTitle>;  // none where the system's table has its own
  sorted: Option<usize>;       // whose title says so
  descending: boolean;
  row: @thread(main) (index: usize, column: usize, container: ViewId) => void;
  resized: @thread(main) (container: ViewId) => void;
  removed: @thread(main) (container: ViewId) => void;
  opened: Option<@thread(main) (index: usize) => void>;
  moved: Option<@thread(main) (index: usize, to: usize) => void>;
  isTitle: Option<@thread(main) (index: usize) => boolean>;
  pressed: @thread(main) (column: usize) => void;
}

// What a row's content goes in: its container. A table by the system has one
// for each cell, and one with Zapp's header has them in the row's, added right
// after it.
struct ShownRow {
  view: usize;
  column: usize;
}

struct HeaderTitle {
  view: usize;     // a button if its column sorts, or a text
  divider: usize;  // at its right edge
  text: String;
}

// How tall a row is until setRowHeight says, and a table's that says nothing.
const newRowHeight: f32 = 24;
const tableRowHeight: f32 = 32;
// Between the content of two cells, and how far in a button's title starts.
const cellGap: f32 = 12;
const titleInset: f32 = 9;
const rowStart: f32 = 16;    // where WinUI puts a row's content

// The rows of a list that are selected.
@thread(main)
function pickedRows(window: i32, list: i32): Array<RowSpan> {
  let rows = Array<RowSpan>();
  let next: i32 = 0;
  while (true) {
    let at: i32;
    const count = native.zapp_rows_picked(window, list, next, out at);
    if (count <= 0) return rows;
    rows.push(RowSpan({ at: usize(at), count: usize(count) }));
    next = at + count;
  }
  return rows;
}

function holdsRows(kind: i32): boolean {
  return kind == names.ZAPP_LIST || kind == names.ZAPP_TABLE;
}

// The rows that are in `all` and not in `others`, each from its first row to
// its last.
function without(in all: Array<RowSpan>, in others: Array<RowSpan>): Array<RowSpan> {
  let left = Array<RowSpan>();
  let next: usize = 0;
  for (const span of all) {
    let at = span.at;
    const end = span.at + span.count;
    while (at < end) {
      while (next < others.length && others[next].at + others[next].count <= at) {
        next = next + 1;
      }
      const until = next < others.length && others[next].at < end ? others[next].at : end;
      if (until > at) left.push(RowSpan({ at: at, count: until - at }));
      at = until < end ? others[next].at + others[next].count : end;
    }
  }
  return left;
}

// What a split leaves between two panes: a line, with room for the mouse. A
// page is a window over the rest, so the room can't lie over the panes.
const dividerWidth: f32 = 5;
// The same at a sidebar's edge, inside it.
const edgeWidth: f32 = 5;
// The least width of a sidebar or an inspector that asks for none.
const leastPane: f32 = 144;
// WinUI's row of tabs, and the room around a list row's content.
const tabsHeight: f32 = 48;
const rowPadding: f32 = 28;
// The toolbar, and what's in it: controls WinUI's height, with a gap between
// two and at each end of a group.
const toolbarHeight: f32 = 48;
const toolHeight: f32 = 32;
const toolGap: f32 = 8;
const iconWidth: f32 = 40;
const searchWidth: f32 = 220;
const leastSearch: f32 = 80;

// What native.h calls it.
function behindOf(in background: WindowBackground): i32 {
  match (in background) {
    standard => return names.ZAPP_USUAL;
    clear => return names.ZAPP_SEEN_THROUGH;
    blurred => return names.ZAPP_ACRYLIC;
    material(own) => match (own.windows) {
      some(kind) => match (kind) {
        mica => return names.ZAPP_MICA;
        tabbed => return names.ZAPP_TABBED;
        acrylic => return names.ZAPP_ACRYLIC;
      }
      none => return names.ZAPP_USUAL;
    }
  }
}

@thread(main)
function dispose(menu: Option<SharedMenu>): void {
  match (menu) {
    some(old) => old.dispose();
    none => {}
  }
}

@thread(main)
export class SharedWindow implements NativeWindow {
  window: i32;
  private tray: boolean;    // it's the tray panel's: what opens at its content is the panel, and fills it
  private views: Array<View>;
  private pages: Array<SharedPage>;
  private panes: Array<Pane>;
  private sidebarWidth: f32;
  private inspectorWidth: f32;
  private sidebarHeader: boolean;
  private inspectorHeader: boolean;
  private toolbar: Option<Toolbar>;
  private floats: boolean;         // it has no title bar: the content is up to its top edge
  private stacks: Array<usize>;    // the last added has the window's Back and titles
  private family: String;          // text's without one of its own, or ""
  private title: String;           // setTitle's, shown while no stack's is
  private ticks: Ticks;
  private shortcuts: Array<Shortcut>;
  private shortcut: Option<@thread(main) (index: usize) => boolean>;   // runs one, by its place there
  private bar: Option<SharedMenu>;      // its own, when it has one
  private opened: Option<SharedMenu>;   // the last that openMenu opened
  private resized: Option<@thread(main) () => void>;     // listen's
  private closed: Option<@thread(main) () => void>;
  private changed: Option<@thread(main) () => void>;
  private closing: Option<@thread(main) () => boolean>;

  constructor(in spec: WindowSpec, tray: boolean) {
    this.window = native.zapp_open(spec.width, spec.height, spec.resizable ? 1 : 0, tray ? 1 : 0, spec.hasBackground ? 1 : 0);
    this.tray = tray;
    this.views = Array<View>();
    this.pages = Array<SharedPage>();
    this.panes = Array<Pane>();
    this.sidebarWidth = spec.sidebarWidth;
    this.inspectorWidth = spec.inspectorWidth;
    this.sidebarHeader = spec.sidebarHeader;
    this.inspectorHeader = spec.inspectorHeader;
    this.toolbar = Option.none;
    this.stacks = Array<usize>();
    this.family = "";
    this.title = "";
    this.ticks = new Ticks({ run: Option.none });
    this.shortcuts = Array<Shortcut>();
    this.shortcut = Option.none;
    this.bar = Option.none;
    this.opened = Option.none;
    this.resized = Option.none;
    this.closed = Option.none;
    this.changed = Option.none;
    this.closing = Option.none;
    native.zapp_limit(this.window, spec.minWidth, spec.minHeight, spec.maxWidth, spec.maxHeight);
    match (in spec.position) {
      some(at) => native.zapp_move(this.window, at.x, at.y);
      none => {}
    }
    this.floats = spec.hiddenTitleBar;
    if (spec.hiddenTitleBar) native.zapp_title_bar(this.window, spec.noTitleBar ? names.ZAPP_BARE : names.ZAPP_FLOATING);
    const content = this.add(-1, names.ZAPP_CONTAINER);
    this.arrange();
  }

  // What native.h tells about this window. 1 refuses it.
  internal function heard(inout this, kind: i32, view: i32): i32 {
    if (kind == names.ZAPP_RESIZED) {
      this.drawAgain();   // it may be on a display with another scale
      this.arrange();
      const panes = copy this.panes;
      for (const pane of panes) {
        run(this.views[pane.view].run);
      }
      run(this.resized);
      return 0;
    }
    if (kind == names.ZAPP_CHANGED) {
      run(this.changed);
      return 0;
    }
    if (kind == names.ZAPP_CLOSING) {
      const closing = this.closing;
      match (closing) {
        some(agrees) => return agrees() ? 0 : 1;
        none => return 0;
      }
    }
    if (kind == names.ZAPP_CLOSED) {
      run(this.closed);
      return 0;
    }
    if (kind == names.ZAPP_DEFAULT) {
      this.pressDefault(view);
      return 0;
    }
    if (kind == names.ZAPP_SHORTCUT) {
      const shortcut = this.shortcut;
      match (shortcut) {
        some(pressed) => return pressed(usize(view)) ? 1 : 0;
        none => return 0;
      }
    }
    if (kind == names.ZAPP_SCREEN_BACK) return this.goBack() ? 1 : 0;
    if (kind == names.ZAPP_TICK) {
      this.tick(native.zapp_event_number());
      return 0;
    }
    const index = usize(view);
    if (kind == names.ZAPP_PRESSED || kind == names.ZAPP_SUBMITTED || kind == names.ZAPP_DISMISSED) {
      run(this.views[index].run);
      return 0;
    }
    if (kind == names.ZAPP_ROW) {
      this.showRow(index, usize(native.zapp_event_number()), usize(native.zapp_event_place()));
      return 0;
    }
    if (kind == names.ZAPP_ROW_GONE) {
      this.dropRow(index);
      return 0;
    }
    if (kind == names.ZAPP_SORTED || kind == names.ZAPP_WIDENED) {
      const list = this.views[index].list;
      const column = usize(native.zapp_event_number());
      match (list) {
        some(rows) => {
          const pressed = rows.pressed;
          if (kind == names.ZAPP_SORTED) pressed(column);
          else this.widen(rows, column, math.toF32(native.zapp_event_place()));
        }
        none => {}
      }
      return 0;
    }
    if (kind == names.ZAPP_ROW_MOVED) {
      const list = this.views[index].list;
      match (list) {
        some(rows) => {
          const moved = rows.moved;
          match (moved) {
            some(tell) => tell(usize(native.zapp_event_number()), usize(native.zapp_event_place()));
            none => {}
          }
        }
        none => {}
      }
      return 0;
    }
    if (kind == names.ZAPP_ROW_OPENED) {
      const list = this.views[index].list;
      match (list) {
        some(rows) => {
          const opened = rows.opened;
          match (opened) {
            some(tell) => {
              tell(usize(native.zapp_event_number()));
              return 1;
            }
            none => {}
          }
        }
        none => {}
      }
      return 0;
    }
    if (kind == names.ZAPP_POINTED || kind == names.ZAPP_LET_GO) {
      const step = PointerStep({ x: math.toF32(native.zapp_event_number()), y: math.toF32(native.zapp_event_place()), time: native.zapp_event_time(), ended: kind == names.ZAPP_LET_GO });
      const moved = this.views[index].moved;
      match (moved) {
        some(tell) => tell(step);
        none => {}
      }
      return 0;
    }
    if (kind == names.ZAPP_HOVERED) {
      const hovered = this.views[index].hovered;
      match (hovered) {
        some(tell) => tellPointer(tell);
        none => {}
      }
      return 0;
    }
    if (kind == names.ZAPP_PICKED) {
      this.picks(index, native.zapp_event_number());
      return 0;
    }
    if (kind == names.ZAPP_MENU) {
      const menu = this.views[index].menu;
      match (menu) {
        some(context) => return context.build();
        none => return 0;
      }
    }
    const text = eventText();
    if (kind == names.ZAPP_TYPED) {
      const code = i32(native.zapp_event_number());
      const held = i32(native.zapp_event_place());
      const control = (held & names.ZAPP_CONTROL) != 0;
      const press = KeyPress({ key: keyOf(code, keyCode), text: text, command: control, shift: (held & names.ZAPP_SHIFT) != 0, option: (held & names.ZAPP_ALT) != 0, control: control, repeated: (held & names.ZAPP_HELD) != 0 });
      return this.typed(view, code, held & (names.ZAPP_HELD - 1), in press) ? 1 : 0;
    }
    if (kind == names.ZAPP_EDITED) {
      this.fieldSays(index, text);
      return 0;
    }
    if (kind == names.ZAPP_FILES) {
      const dropped = this.views[index].dropped;
      const paths = linesOf(in text);
      match (dropped) {
        some(take) => match (paths) {
          some(files) => take(files);
          none => {}
        }
        none => {}
      }
      return 0;
    }
    return this.pageTold(kind, index, in text);
  }

  // A key pressed with the keyboard in `view`: whether one of the window's
  // shortcuts, which come first but not in a sheet, or a handler took it. The
  // handlers go from the inside out, up to the popover or the sheet it's in.
  private function typed(view: i32, code: i32, modifiers: i32, in press: KeyPress): boolean {
    let handlers = Array<@thread(main) (in press: KeyPress) => boolean>();
    let sheet = false;
    let at = view;
    while (at >= 0) {
      const around = this.views[usize(at)];
      const keys = around.keys;
      match (keys) {
        some(hears) => handlers.push(hears);
        none => {}
      }
      sheet = around.kind == names.ZAPP_SHEET;
      at = sheet || around.kind == names.ZAPP_POPOVER ? -1 : around.parent;
    }
    if (handlers.length == 0) return false;
    const shortcut = this.shortcut;
    match (shortcut) {
      some(pressed) => {
        const shortcuts = sheet ? Array<Shortcut>() : copy this.shortcuts;
        let index: usize = 0;
        while (index < shortcuts.length) {
          if (keyCode(shortcuts[index].key) == code && modifiersOf(in shortcuts[index]) == modifiers && pressed(index)) return true;
          index = index + 1;
        }
      }
      none => {}
    }
    for (const hears of handlers) {
      if (hears(in press)) return true;
    }
    return false;
  }

  // The menu native.h knows by `number`, if it's the window's or one of these
  // views has it.
  internal function menuAt(number: i32): Option<SharedMenu> {
    for (const own of [copy this.bar, copy this.opened]) {
      match (own) {
        some(menu) => {
          if (menu.number == number) return Option.some(menu);
        }
        none => {}
      }
    }
    const views = copy this.views;
    for (const view of views) {
      const context = view.menu;
      match (context) {
        some(made) => {
          const shown = made.shown;
          match (shown) {
            some(menu) => {
              if (menu.number == number) return Option.some(menu);
            }
            none => {}
          }
        }
        none => {}
      }
    }
    return Option.none;
  }

  // Tints, and colors that differ in light and dark, follow the system's
  // change. The platform's own colors follow it by themselves.
  internal function restyle(): void {
    this.drawAgain();
    let index: usize = 0;
    while (index < this.views.length) {
      const view = this.views[index];
      if (view.kind == 0) {   // removed: there's nothing left to paint
        index = index + 1;
        continue;
      }
      const color = copy view.color;
      const tint = copy view.tint;
      const tinted = match (tint) {
        some(shade) => true;
        none => false;
      };
      const bare = copy view.bare;
      const boxed = match (bare) {   // a field's text, which Windows keeps a color of its own for
        some(inside) => true;
        none => false;
      };
      if (isAdaptive(in color) || tinted || boxed) this.style(index);
      const box = copy view.box;
      if (isAdaptive(in box.background) || isAdaptive(in box.border.color)) this.paint(index, 0);
      index = index + 1;
    }
  }

  private function drawAgain(): void {
    for (const view of this.views) {
      const canvas = view.canvas;
      match (canvas) {
        some(drawn) => drawn.again(native.zapp_dark() != 0);
        none => {}
      }
    }
  }

  // The control says so later, also of a text the app set.
  private function fieldSays(index: usize, text: String): void {
    let field = this.views[index];
    if (field.text == text) return;
    field.text = copy text;
    const edited = field.edited;
    match (edited) {
      some(tell) => tell(in text);
      none => {}
    }
  }

  // The user changed a control. Some tell again what Z set, later.
  private function picks(index: usize, number: f64): void {
    let control = this.views[index];
    let value = number;
    if (control.kind == names.ZAPP_DIVIDER) {
      this.slide(index, math.toF32(number));
      return;
    }
    if (control.kind == names.ZAPP_STEPPER) {
      value = control.value + number * control.step;
      if (value > control.most) value = control.most;
      if (value < control.least) value = control.least;
    }
    if (value == control.value && !holdsRows(control.kind)) return;
    // A day the user picked again is no day to WinUI: it stays.
    if (value < 0 && (control.kind == names.ZAPP_DATE || control.kind == names.ZAPP_CALENDAR)) {
      native.zapp_number(this.window, i32(index), names.ZAPP_VALUE, control.value);
      return;
    }
    control.value = value;
    if (control.kind == names.ZAPP_TABS) this.showTab(usize(control.parent));
    const picked = control.picked;
    match (picked) {
      some(tell) => tell(value);
      none => {}
    }
  }

  private function pageTold(kind: i32, index: usize, in text: String): i32 {
    const pages = copy this.pages;
    for (const page of pages) {
      if (page.view != index) continue;
      if (kind == names.ZAPP_MESSAGE) page.receive(in text);
      if (kind == names.ZAPP_REQUEST) page.answer(in text);
      if (kind == names.ZAPP_ENDED) {
        let ended = page;
        ended.endedItself();
      }
      if (kind == names.ZAPP_LOADED) {
        let loaded = page;
        loaded.loadedItself();
      }
      if (kind == names.ZAPP_UNLOADED) page.fail(in text);
      if (kind == names.ZAPP_RETURNED) {
        let asker = page;
        asker.answered(i32(math.floor(native.zapp_event_number())), in text);
      }
      if (kind == names.ZAPP_NAVIGATE || kind == names.ZAPP_POPUP) {
        let going = page;
        return going.navigates(in text, kind == names.ZAPP_POPUP ? MoveTarget.newWindow : MoveTarget.mainFrame) ? 0 : 1;
      }
    }
    return 0;
  }

  // Return presses the primary button, if it could be clicked, of the popover
  // or sheet around, or of the window's own when that's -1.
  private function pressDefault(around: i32): void {
    let index: usize = 0;
    while (index < this.views.length) {
      const view = this.views[index];
      const presses = view.kind == names.ZAPP_BUTTON || isPressable(view.kind);
      if (presses && view.enabled && isPrimary(view.button) && !this.covered(index) && this.presenter(index) == around) {
        run(view.run);
        return;
      }
      index = index + 1;
    }
  }

  // The popover or the sheet the view is in, or -1.
  private function presenter(index: usize): i32 {
    let at = this.views[index].parent;
    while (at >= 0) {
      const around = this.views[usize(at)];
      if (around.kind == names.ZAPP_POPOVER || around.kind == names.ZAPP_SHEET) return at;
      at = around.parent;
    }
    return -1;
  }

  // Whether a layer around the view is hidden.
  private function covered(index: usize): boolean {
    let at = this.views[index].parent;
    while (at >= 0) {
      const around = this.views[usize(at)];
      if (around.hidden) return true;
      at = around.parent;
    }
    return false;
  }

  // The sidebar on the left, the inspector on the right, the content between.
  // Only the content, and a pane with a header, go up beside the buttons of a
  // window with no title bar.
  private function arrange(): void {
    const width = native.zapp_width(this.window);
    const height = native.zapp_height(this.window);
    let left: f32 = 0;
    let right: f32 = 0;
    const strip: f32 = this.floats ? native.zapp_buttons_height(this.window) : 0;
    for (const pane of this.panes) {
      if (!pane.shown) continue;
      const top: f32 = pane.headed ? f32(0) : strip;
      this.place(pane.view, Frame({ x: pane.sidebar ? 0 : width - pane.width, y: top, width: pane.width, height: height > top ? height - top : 0 }));
      this.place(pane.divider, Frame({ x: pane.sidebar ? pane.width - edgeWidth : width - pane.width, y: 0, width: edgeWidth, height: height }));
      if (pane.sidebar) left = pane.width;
      else right = pane.width;
    }
    const between = width - left - right;
    this.place(0, Frame({ x: left, y: 0, width: between > 0 ? between : 0, height: height }));
    this.arrangeToolbar(width, left, right);
  }

  // Each group over its pane, as wide as it needs; a hidden pane's group
  // stays, beside the content's.
  private function arrangeToolbar(width: f32, left: f32, right: f32): void {
    const toolbar = this.toolbar;
    match (toolbar) {
      some(shown) => {
        this.place(shown.bar, Frame({ x: 0, y: -toolbarHeight, width: width, height: toolbarHeight }));
        const first = this.groupWidth(shown, ToolbarGroup.sidebar);
        const last = this.groupWidth(shown, ToolbarGroup.inspector);
        const start = left > first ? left : first;
        const end = width - (right > last ? right : last);
        this.placeGroup(shown, ToolbarGroup.sidebar, 0, start);
        let tools = start;
        if (shown.back >= 0) {
          this.place(usize(shown.back), Frame({ x: start + toolGap, y: (toolbarHeight - toolHeight) / 2, width: iconWidth, height: toolHeight }));
          tools = start + toolGap + iconWidth;
        }
        this.placeGroup(shown, ToolbarGroup.content, tools, end);
        this.placeGroup(shown, ToolbarGroup.inspector, end, width);
      }
      none => {}
    }
  }

  // Without its flexible spaces, and 0 when it has nothing.
  private function groupWidth(toolbar: Toolbar, group: ToolbarGroup): f32 {
    let width: f32 = 0;
    let index: usize = 0;
    while (index < toolbar.slots.length) {
      if (toolbar.slots[index].group == group) width = width + this.toolWidth(toolbar, index) + toolGap;
      index = index + 1;
    }
    return width > 0 ? width + toolGap : 0;
  }

  private function toolWidth(toolbar: Toolbar, index: usize): f32 {
    match (toolbar.slots[index].kind) {
      button => return measured(this.window, toolbar.views[index], names.ZAPP_BUTTON, Option.none).width;
      search => return searchWidth;
      space => return iconWidth - toolGap;
      flexibleSpace => return 0;
      toggleSidebar => return iconWidth;
      toggleInspector => return iconWidth;
    }
  }

  private function placeGroup(toolbar: Toolbar, group: ToolbarGroup, left: f32, right: f32): void {
    let flexible: f32 = 0;
    let searches: f32 = 0;
    let index: usize = 0;
    while (index < toolbar.slots.length) {
      if (toolbar.slots[index].group == group && isFlexible(toolbar.slots[index].kind)) flexible = flexible + 1;
      if (toolbar.slots[index].group == group && isSearch(toolbar.slots[index].kind)) searches = searches + 1;
      index = index + 1;
    }
    const room = right - left - this.groupWidth(toolbar, group);
    let extra: f32 = 0;
    if (flexible > 0 && room > 0) extra = room / flexible;
    // A search field gives way first.
    let search = searchWidth;
    if (searches > 0 && room < 0) search = search + room / searches;
    if (search < leastSearch) search = leastSearch;
    let x = left + toolGap;
    index = 0;
    while (index < toolbar.slots.length) {
      if (toolbar.slots[index].group == group) {
        let width = this.toolWidth(toolbar, index);
        if (isFlexible(toolbar.slots[index].kind)) width = extra;
        if (isSearch(toolbar.slots[index].kind)) width = search;
        if (toolbar.views[index] >= 0) this.place(usize(toolbar.views[index]), Frame({ x: x, y: (toolbarHeight - toolHeight) / 2, width: width, height: toolHeight }));
        x = x + width + toolGap;
      }
      index = index + 1;
    }
  }

  private function place(index: usize, frame: Frame): void {
    let view = this.views[index];
    view.frame = frame;
    if (view.kind == names.ZAPP_GLYPH) {
      this.placeIcon(index, frame);
      return;
    }
    native.zapp_frame(this.window, i32(index), frame.x, frame.y, frame.width, frame.height);
    if (view.filled >= 0) this.place(usize(view.filled), Frame({ x: 0, y: 0, width: frame.width, height: frame.height }));
    const split = view.split;
    match (split) {
      some(panes) => this.placePanes(panes, frame);
      none => {}
    }
    const tabs = view.tabs;
    match (tabs) {
      some(pages) => {
        this.place(pages.bar, Frame({ x: 0, y: 0, width: frame.width, height: tabsHeight }));
        const room = frame.height - tabsHeight;
        for (const page of pages.views) {
          this.place(page, Frame({ x: 0, y: tabsHeight, width: frame.width, height: room > 0 ? room : 0 }));
        }
      }
      none => {}
    }
    const stack = view.stack;
    match (stack) {
      some(screens) => this.placeScreen(screens, frame);
      none => {}
    }
    const list = view.list;
    match (list) {
      some(rows) => {
        if (rows.view == index) this.placeRows(rows, true);
        else this.place(rows.view, Frame({ x: 0, y: headerHeight, width: frame.width, height: frame.height > headerHeight ? frame.height - headerHeight : 0 }));
      }
      none => {}
    }
  }

  // Everything a list shows, in its width now. `tells` says so for each row
  // that changed.
  private function placeRows(list: ListRows, tells: boolean): void {
    let rows = list;
    if (rows.columns.length > 0) {
      const columns = copy rows.columns;
      const asked = askedWidths(in columns);
      rows.widths = columnWidths(in asked, this.rowWidth(rows));
      this.placeHeader(rows);
    }
    const shown = copy rows.shown;
    for (const row of shown) {
      this.placeRow(rows, row, tells);
    }
  }

  private function placeHeader(rows: ListRows): void {
    let x = rowStart;
    let column: usize = 0;
    while (column < rows.widths.length) {
      const width = rows.widths[column];
      if (rows.header.length == 0) {
        native.zapp_column_width(this.window, i32(rows.view), i32(column), width);
      } else {
        const title = copy rows.header[column];
        if (rows.columns[column].sortable) {
          this.place(title.view, Frame({ x: x - titleInset, y: 0, width: width, height: headerHeight }));
        } else {
          const tall = measured(this.window, i32(title.view), names.ZAPP_TEXT, Option.none).height;
          this.place(title.view, Frame({ x: x, y: this.pixel((headerHeight - tall) / 2), width: width > cellGap ? width - cellGap : 0, height: tall }));
        }
        this.place(title.divider, Frame({ x: x + width - titleInset - dividerWidth / 2, y: 0, width: dividerWidth, height: headerHeight }));
      }
      x = x + width;
      column = column + 1;
    }
  }

  // The user dragged a column's right edge.
  private function widen(list: ListRows, column: usize, width: f32): void {
    let rows = list;
    const before = copy rows.columns;
    const asked = askedWidths(in before);
    const shown = copy rows.widths;
    const next = dragColumn(in asked, in shown, column, this.pixel(width), this.rowWidth(rows));
    let columns = Array<RowColumn>();
    let index: usize = 0;
    while (index < next.length) {
      columns.push(RowColumn({ width: next[index], sortable: before[index].sortable }));
      index = index + 1;
    }
    rows.columns = move columns;
    this.placeRows(rows, true);
  }

  private function showTitle(rows: ListRows, column: usize): void {
    const title = copy rows.header[column];
    const sorted = match (rows.sorted) {
      some(by) => by == column;
      none => false;
    };
    const text = sorted ? `${title.text} ${rows.descending ? "↓" : "↑"}` : copy title.text;
    this.setText(ViewId({ index: title.view }), in text);
  }

  // An icon in the middle of its image's frame, as big as the image's scaling
  // makes it. It's never drawn out of shape.
  private function placeIcon(index: usize, frame: Frame): void {
    let icon = this.views[index];
    const least = frame.width < frame.height ? frame.width : frame.height;
    const most = frame.width < frame.height ? frame.height : frame.width;
    const scaling = copy icon.scaling;
    let side = icon.own;
    match (scaling) {
      some(how) => side = match (how) {
        none => icon.own;
        fill => most;
        _ => least;
      };
      none => {}
    }
    if (side > icon.own - 1 && side < icon.own + 1) side = icon.own;   // layout's rounding
    const sized: f32 = side == icon.own ? 0 : side;
    if (icon.side != sized) {
      icon.side = sized;
      this.style(index);
    }
    native.zapp_frame(this.window, i32(index), (frame.width - side) / 2, (frame.height - side) / 2, side, side);
  }

  // The panes beside each other, on whole pixels, and those whose size
  // changed told.
  private function placePanes(split: SplitPanes, frame: Frame): void {
    if (frame.width <= 0 || split.panes.length == 0) return;
    let panes = split;
    const before = copy panes.widths;
    panes.widths = paneWidths(in before, panes.holdsFirst, panes.least, paneRoom(panes, frame.width));
    let index: usize = 0;
    let x: f32 = 0;
    while (index < panes.panes.length) {
      const pane = panes.panes[index];
      const left = this.pixel(x);
      const width = this.pixel(x + math.toF32(panes.widths[index])) - left;
      const was = this.views[pane].frame;
      this.place(pane, Frame({ x: left, y: 0, width: width, height: frame.height }));
      if (was.width != width || was.height != frame.height) run(this.views[pane].run);
      x = left + width;
      if (index < panes.dividers.length) this.place(panes.dividers[index], Frame({ x: x, y: 0, width: dividerWidth, height: frame.height }));
      x = x + dividerWidth;
      index = index + 1;
    }
  }

  // The shown screen over the whole stack, and told when that's a new size. A
  // covered one gets its size once it's back.
  private function placeScreen(stack: ScreenStack, frame: Frame): void {
    if (stack.shown == 0) return;
    const was = this.views[stack.shown].frame;
    this.place(stack.shown, Frame({ x: 0, y: 0, width: frame.width, height: frame.height }));
    if (was.width != frame.width || was.height != frame.height) run(this.views[stack.shown].run);
  }

  private function pixel(at: f32): f32 {
    const scale = this.scale();
    return math.floor(at * scale + 0.5) / scale;
  }

  // The user drags divider `index` to `x`.
  private function slide(index: usize, x: f32): void {
    const holder = this.views[index].parent;
    let table: Option<ListRows> = Option.none;
    if (holder >= 0) table = this.views[usize(holder)].list;
    match (table) {
      some(rows) => {
        let column: usize = 0;
        while (rows.header[column].divider != index) {
          column = column + 1;
        }
        this.widen(rows, column, x - this.views[index].frame.x + rows.widths[column]);
        return;
      }
      none => {}
    }
    const all = native.zapp_width(this.window);
    for (const kept of this.panes) {
      if (kept.divider != index) continue;
      let pane = kept;
      pane.width = this.pixel(paneWidth(pane, pane.sidebar ? x + edgeWidth : all - x));
      this.arrange();
      run(this.views[pane.view].run);
      run(this.resized);
      return;
    }
    const around = usize(this.views[index].parent);
    const split = this.views[around].split;
    match (split) {
      some(found) => {
        let panes = found;
        const frame = this.views[around].frame;
        let divider: usize = 0;
        while (panes.dividers[divider] != index) {
          divider = divider + 1;
        }
        const before = copy panes.widths;
        panes.widths = dragPane(in before, divider, f64(x - this.views[panes.panes[divider]].frame.x), panes.least, paneRoom(panes, frame.width));
        this.placePanes(panes, frame);
      }
      none => {}
    }
  }

  private function placeRow(rows: ListRows, row: ShownRow, tells: boolean): void {
    const own = this.views[row.view].frame.height;
    const height = rows.height > 0 ? rows.height : own > 0 ? own : newRowHeight;
    if (rows.columns.length == 0) {
      this.fitRow(rows, row.view, 0, this.rowWidth(rows), height, tells);
      return;
    }
    if (rows.header.length == 0) {
      this.fitRow(rows, row.view, 0, rows.widths[row.column] - cellGap, height, tells);
      return;
    }
    this.place(row.view, Frame({ x: 0, y: 0, width: this.rowWidth(rows), height: height }));
    let x: f32 = 0;
    let cell = row.view + 1;
    for (const width of rows.widths) {
      this.fitRow(rows, cell, x, width - cellGap, height, tells);
      x = x + width;
      cell = cell + 1;
    }
  }

  private function fitRow(rows: ListRows, container: usize, x: f32, width: f32, height: f32, tells: boolean): void {
    const before = this.views[container].frame.width;
    this.place(container, Frame({ x: x, y: 0, width: width > 0 ? width : 0, height: height }));
    const resized = rows.resized;
    if (tells && this.views[container].frame.width != before) resized(ViewId({ index: container }));
  }

  // GTK's table has no room around its rows.
  private function rowWidth(rows: ListRows): f32 {
    const inside = this.widthIn(rows.view) - (rows.columns.length > 0 && rows.header.length == 0 ? f32(0) : rowPadding);
    return inside > 0 ? inside : 0;
  }

  // How wide what a scroll or a list holds is: all of it, but for a scroll bar
  // that isn't over the content.
  private function widthIn(scrolls: usize): f32 {
    return this.views[scrolls].frame.width - native.zapp_scroll_bar(this.window, i32(scrolls));
  }

  // Row `index` of the list came on screen, or its cell in `column`.
  private function showRow(inout this, list: usize, index: usize, column: usize): void {
    const found = this.views[list].list;
    match (found) {
      some(shown) => {
        let rows = shown;
        const container = this.add(i32(list), names.ZAPP_CONTAINER);
        const shows = ShownRow({ view: container.index, column: column });
        rows.shown.push(shows);
        const row = rows.row;
        if (rows.header.length == 0) {
          this.placeRow(rows, shows, false);
          const isTitle = rows.isTitle;
          match (isTitle) {
            some(asks) => this.set(container, names.ZAPP_TITLE, asks(index) ? 1 : 0);
            none => {}
          }
          row(index, column, container);
          return;
        }
        for (const title of rows.header) {
          this.add(i32(container.index), names.ZAPP_CONTAINER);
        }
        this.placeRow(rows, shows, false);
        let cell: usize = 0;
        while (cell < rows.header.length) {
          row(index, cell, ViewId({ index: container.index + 1 + cell }));
          cell = cell + 1;
        }
      }
      none => {}
    }
  }

  private function dropRow(inout this, container: usize): void {
    const found = this.views[usize(this.views[container].parent)].list;
    match (found) {
      some(shown) => {
        let rows = shown;
        let kept = Array<ShownRow>();
        for (const row of rows.shown) {
          if (row.view != container) kept.push(row);
        }
        rows.shown = move kept;
        const removed = rows.removed;
        if (rows.header.length == 0) {
          removed(ViewId({ index: container }));
          return;
        }
        let cell: usize = 0;
        while (cell < rows.header.length) {
          cell = cell + 1;
          removed(ViewId({ index: container + cell }));
        }
        this.removeView(ViewId({ index: container }));
      }
      none => {}
    }
  }

  // Shows the page of the tab that's selected, and hides the others'.
  private function showTab(index: usize): void {
    const tabs = this.views[index].tabs;
    match (tabs) {
      some(pages) => {
        const selected = this.views[pages.bar].value;
        let at: usize = 0;
        while (at < pages.layers.length) {
          this.hideLayer(pages.layers[at], f64(at) != selected);
          at = at + 1;
        }
      }
      none => {}
    }
  }

  private function hideLayer(index: usize, hidden: boolean): void {
    let layer = this.views[index];
    if (layer.hidden == hidden) return;
    layer.hidden = hidden;
    this.set(ViewId({ index: index }), names.ZAPP_HIDDEN, hidden ? 1 : 0);
  }

  private function add(inout this, parent: i32, kind: i32): ViewId {
    const index = this.views.length;
    this.views.push(new View({
      kind: kind,
      parent: parent,
      frame: Frame({ x: 0, y: 0, width: 0, height: 0 }),
      text: "",
      font: Font.text(TextStyle.body),
      color: Color.label,
      button: ButtonKind.standard,
      tint: Option.none,
      icon: false,
      label: "",
      scaling: Option.none,
      own: 0,
      side: 0,
      size: ControlSize.regular,
      bare: Option.none,
      value: -1,
      least: 0,
      most: 1,
      step: 1,
      options: Array<String>(),
      box: Box(),
      part: 1,
      filled: -1,
      enabled: true,
      hidden: false,
      run: Option.none,
      edited: Option.none,
      picked: Option.none,
      dropped: Option.none,
      moved: Option.none,
      canvas: Option.none,
      hovered: Option.none,
      menu: Option.none,
      keys: Option.none,
      split: Option.none,
      tabs: Option.none,
      stack: Option.none,
      list: Option.none,
    }));
    native.zapp_add(this.window, i32(index), parent, kind);
    if (kind != names.ZAPP_CONTAINER && kind != names.ZAPP_LAYER) this.style(index);
    return ViewId({ index: index });
  }

  private function style(index: usize): void {
    const view = this.views[index];
    const font = copy view.font;
    const color = copy view.color;
    let look = "";
    if (view.kind == names.ZAPP_TEXT) {
      const family = copy this.family;
      const shipped = withFiles(in font);
      look = textLook(in shipped, in color, native.zapp_dark() != 0, in family);
    }
    if (view.kind == names.ZAPP_GLYPH) look = iconLook(in font, in color, native.zapp_dark() != 0, view.side);
    if (view.kind == names.ZAPP_BUTTON) look = view.icon ? iconButtonLook() : buttonLook(view.button, view.size);
    const tint = copy view.tint;
    match (tint) {
      some(shade) => {
        if (view.kind == names.ZAPP_DIVIDER) look = dividerLook(in shade, native.zapp_dark() != 0);
        else {
          const colors = buttonTint(view.button, in shade, native.zapp_dark() != 0);
          native.zapp_tint(this.window, i32(index), colors);
        }
      }
      none => {
        if (view.kind == names.ZAPP_BUTTON && isPlain(view.button)) {
          const colors = plainTint();
          native.zapp_tint(this.window, i32(index), colors);
        }
      }
    }
    if (view.kind == names.ZAPP_FIELD || view.kind == names.ZAPP_PASSWORD || view.kind == names.ZAPP_AREA) {
      const bare = copy view.bare;
      const password = view.kind == names.ZAPP_PASSWORD;
      match (bare) {
        some(inside) => {
          const family = copy this.family;
          const colors = bareTint(in color, native.zapp_dark() != 0);
          native.zapp_tint(this.window, i32(index), colors);
          look = bareLook(in inside, in color, native.zapp_dark() != 0, in family, password);
        }
        none => look = fieldLook(view.size, password);
      }
    }
    if (view.kind == names.ZAPP_COMBO) look = choiceLook(view.size);
    if (view.kind == names.ZAPP_CHECKBOX) look = checkboxLook(view.size);
    if (look != "") native.zapp_style(this.window, i32(index), look);
  }

  private function paint(index: usize, seconds: f64): void {
    const box = copy this.views[index].box;
    const look = boxLook(in box, native.zapp_dark() != 0);
    native.zapp_box(this.window, i32(index), look, shadowRise(box.shadow), box.radius, box.border.width, box.clip ? 1 : 0, seconds);
  }

  private function set(view: ViewId, what: i32, value: i32): void {
    native.zapp_set(this.window, i32(view.index), what, value);
  }

  function listen(inout this, resized: @thread(main) () => void, closed: @thread(main) () => void, changed: @thread(main) () => void, closing: @thread(main) () => boolean): void {
    this.resized = Option.some(resized);
    this.closed = Option.some(closed);
    this.changed = Option.some(changed);
    this.closing = Option.some(closing);
  }

  function destroy(): void {
    native.zapp_close(this.window);
  }

  function number(): isize {
    return isize(this.window);
  }

  function scale(): f32 {
    return native.zapp_scale(this.window);
  }

  function setTitle(in title: String): void {
    let window = this;
    window.title = copy title;
    this.followStack();
  }

  function show(): void {
    native.zapp_show(this.window);
  }

  function state(): WindowState {
    const bits = native.zapp_state(this.window);
    let state = WindowState({
      fullscreen: (bits & names.ZAPP_FULL) != 0,
      minimized: (bits & names.ZAPP_MINIMIZED) != 0,
      zoomed: (bits & names.ZAPP_ZOOMED) != 0,
      focused: (bits & names.ZAPP_FOCUSED) != 0,
    });
    for (const pane of this.panes) {
      if (pane.sidebar) state.sidebarShown = pane.shown;
      else state.inspectorShown = pane.shown;
    }
    return state;
  }

  function setFullscreen(value: boolean): void {
    native.zapp_fill(this.window, value ? 1 : 0);
  }

  function setMinimized(value: boolean): void {
    native.zapp_minimize(this.window, value ? 1 : 0);
  }

  function setZoomed(value: boolean): void {
    native.zapp_zoom(this.window, value ? 1 : 0);
  }

  function contentSize(): Size {
    return Size({ width: native.zapp_width(this.window), height: native.zapp_height(this.window) });
  }

  function setContentSize(size: Size): void {
    native.zapp_resize(this.window, size.width, size.height);
  }

  function position(): Position {
    return Position({ x: native.zapp_x(this.window), y: native.zapp_y(this.window) });
  }

  function setPosition(position: Position): void {
    native.zapp_move(this.window, position.x, position.y);
  }

  function screen(): u32 {
    return u32(native.zapp_screen(this.window));
  }

  function isFocused(view: ViewId): boolean {
    return native.zapp_focused(this.window, i32(view.index)) != 0;
  }

  function setFocus(view: ViewId, focused: boolean): void {
    native.zapp_focus(this.window, i32(view.index), focused ? 1 : 0);
  }

  function content(): ViewId {
    return ViewId({ index: 0 });
  }

  function windowPane(inout this, pane: WindowPane, resized: @thread(main) () => void): ViewId {
    const sidebar = isSidebar(pane);
    const layer = this.add(-1, names.ZAPP_LAYER);
    const view = this.add(i32(layer.index), names.ZAPP_CONTAINER);
    let kept = this.views[view.index];
    kept.run = Option.some(resized);
    const divider = this.add(i32(layer.index), names.ZAPP_DIVIDER);
    this.panes.push(new Pane({ sidebar: sidebar, layer: layer.index, view: view.index, divider: divider.index, headed: sidebar ? this.sidebarHeader : this.inspectorHeader, width: sidebar ? this.sidebarWidth : this.inspectorWidth, least: leastPane, most: 0, shown: true, hides: true }));
    this.arrange();
    return view;
  }

  function coveredPane(view: ViewId): Covered {
    return this.floats ? this.coveredOf(view.index) : Covered();
  }

  function setPaneShown(pane: WindowPane, shown: boolean): void {
    for (const kept of this.panes) {
      if (kept.sidebar != isSidebar(pane) || kept.shown == shown) continue;
      let changed = kept;
      changed.shown = shown;
      this.hideLayer(changed.layer, !shown);
      native.zapp_again(this.window);
    }
  }

  function setPaneLimits(pane: WindowPane, limits: PaneLimits): void {
    for (const kept of this.panes) {
      if (kept.sidebar != isSidebar(pane)) continue;
      let changed = kept;
      changed.least = limits.minWidth > 0 ? limits.minWidth : leastPane;
      changed.most = limits.maxWidth;
      changed.hides = limits.collapsible;
      changed.width = paneWidth(changed, changed.width);
      this.set(ViewId({ index: changed.divider }), names.ZAPP_ENABLED, limits.resizable ? 1 : 0);
      this.enableToggles();
      native.zapp_again(this.window);
    }
  }

  function setPaneHighlight(pane: WindowPane, in color: Color): void {
    for (const kept of this.panes) {
      if (kept.sidebar == isSidebar(pane)) this.lightDivider(kept.divider, in color);
    }
  }

  function setDividerHighlight(split: ViewId, in color: Color): void {
    const around = this.views[split.index].split;
    match (around) {
      some(panes) => {
        for (const divider of panes.dividers) {
          this.lightDivider(divider, in color);
        }
      }
      none => {}
    }
  }

  private function lightDivider(index: usize, in color: Color): void {
    let divider = this.views[index];
    divider.tint = Option.some(copy color);
    this.style(index);
  }

  function setButtonEnabled(button: WindowButton, enabled: boolean): void {
    const which = match (button) {
      close => names.ZAPP_CLOSES;
      minimize => names.ZAPP_MINIMIZES;
      zoom => names.ZAPP_ZOOMS;
    };
    native.zapp_button(this.window, which, enabled ? 1 : 0);
  }

  function setAlwaysOnTop(on: boolean): void {
    native.zapp_above(this.window, on ? 1 : 0);
  }

  function setBackground(in background: WindowBackground): void {
    setBehind(this.window, behindOf(in background));
  }

  function setClickThrough(on: boolean): void {
    setThrough(this.window, on ? 1 : 0);
  }

  function setShortcuts(inout this, in shortcuts: Array<Shortcut>, pressed: @thread(main) (index: usize) => Option<@thread(main) () => void>): void {
    this.shortcuts = copy shortcuts;
    this.shortcut = Option.some(move (index: usize): boolean => {
      match (pressed(index)) {
        some(run) => {
          run();
          return true;
        }
        none => return false;
      }
    });
    for (const shortcut of shortcuts) {
      native.zapp_shortcut(this.window, keyCode(shortcut.key), modifiersOf(in shortcut));
    }
  }

  function setToolbar(inout this, in items: Array<ToolbarSlot>, pressed: @thread(main) (index: usize) => void, edited: @thread(main) (index: usize, in text: String) => void, submitted: @thread(main) (index: usize) => void): void {
    const before = this.toolbar;
    match (before) {
      some(old) => this.removeView(ViewId({ index: old.bar }));
      none => {}
    }
    const bar = this.add(-1, names.ZAPP_CONTAINER);
    let views = Array<i32>();
    let index: usize = 0;
    while (index < items.length) {
      const at = index;
      const view = match (items[at].kind) {
        button => this.addTool(bar, move (): void => pressed(at));
        search => i32(this.addTextField(bar, false, move (in text: String): void => edited(at, in text), Option.some(move (): void => submitted(at))).index);
        toggleSidebar => this.addPaneToggle(bar, WindowPane.sidebar);
        toggleInspector => this.addPaneToggle(bar, WindowPane.inspector);
        _ => -1;
      };
      views.push(view);
      index = index + 1;
    }
    // In a title bar: the sidebar's and the content's items at its start, up to
    // a space that grows, and the rest at its end.
    let ends = false;
    index = 0;
    while (index < items.length) {
      if (items[index].group == ToolbarGroup.inspector || isFlexible(items[index].kind) && items[index].group == ToolbarGroup.content) ends = true;
      if (views[index] >= 0) native.zapp_tool(this.window, views[index], ends ? names.ZAPP_ENDS : names.ZAPP_STARTS);
      index = index + 1;
    }
    // A toolbar goes in or under a title bar.
    if (this.floats) native.zapp_title_bar(this.window, names.ZAPP_TITLED);
    this.floats = false;
    const back = this.stacks.length > 0 ? this.addBack(bar) : -1;
    this.toolbar = Option.some(new Toolbar({ bar: bar.index, back: back, slots: copy items, views: views }));
    native.zapp_tools(this.window, items.length > 0 || back >= 0 ? toolbarHeight : 0);
    this.enableToggles();
    this.followStack();
    this.arrange();
  }

  private function addTool(inout this, bar: ViewId, pressed: @thread(main) () => void): i32 {
    const button = this.addButton(bar, pressed);
    this.setButtonKind(button, ButtonKind.plain);
    return i32(button.index);
  }

  // `shown` is one of system.zs's icons.
  private function addIcon(inout this, bar: ViewId, in shown: String, in name: String, pressed: @thread(main) (window: SharedWindow) => void): i32 {
    const link = weak this;
    const button = this.addButton(bar, move (): void => {
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(window) => pressed(window);
        failure(error) => {}
      }
    });
    let icon = this.views[button.index];
    icon.icon = true;
    icon.button = ButtonKind.plain;   // no box while it's off
    this.style(button.index);
    this.setText(button, in shown);
    this.setAccessibilityLabel(button, in name);
    return i32(button.index);
  }

  private function addPaneToggle(inout this, bar: ViewId, pane: WindowPane): i32 {
    const shown = isSidebar(pane) ? sidebarIcon : inspectorIcon;
    const name = isSidebar(pane) ? "Sidebar" : "Inspector";
    return this.addIcon(bar, in shown, in name, move (window: SharedWindow): void => window.togglePane(pane));
  }

  private function addBack(inout this, bar: ViewId): i32 {
    const back = this.addIcon(bar, backIcon, "Back", (window: SharedWindow): void => {
      window.goBack();
    });
    native.zapp_tool(this.window, back, names.ZAPP_LEADS);
    return back;
  }

  // Turns off the toggle of a pane the user can't hide.
  private function enableToggles(): void {
    const toolbar = this.toolbar;
    match (toolbar) {
      some(shown) => {
        for (const pane of this.panes) {
          const toggle = pane.sidebar ? ToolbarKind.toggleSidebar : ToolbarKind.toggleInspector;
          let index: usize = 0;
          while (index < shown.slots.length) {
            if (shown.slots[index].kind == toggle) this.setToolbarEnabled(index, pane.hides);
            index = index + 1;
          }
        }
      }
      none => {}
    }
  }

  private function togglePane(pane: WindowPane): void {
    const panes = copy this.panes;
    for (const kept of panes) {
      if (kept.sidebar == isSidebar(pane) && kept.hides) this.setPaneShown(pane, !kept.shown);
    }
  }

  // The view of the toolbar's item, if it has one.
  private function tool(index: usize): Option<ViewId> {
    const toolbar = this.toolbar;
    match (toolbar) {
      some(shown) => {
        if (index < shown.views.length && shown.views[index] >= 0) return Option.some(ViewId({ index: usize(shown.views[index]) }));
        return Option.none;
      }
      none => return Option.none;
    }
  }

  function setToolbarEnabled(index: usize, enabled: boolean): void {
    match (this.tool(index)) {
      some(view) => this.setEnabled(view, enabled);
      none => {}
    }
  }
  function setToolbarText(index: usize, in text: String): void {
    match (this.tool(index)) {
      some(view) => this.setFieldText(view, in text);
      none => {}
    }
  }
  function setToolbarLabel(index: usize, in label: String): void {
    match (this.tool(index)) {
      some(view) => {
        const item = this.views[view.index];
        if (item.kind == names.ZAPP_FIELD) {
          this.setPlaceholder(view, in label);
        } else {
          if (!item.icon) this.setText(view, in label);
          this.arrange();
        }
        this.setAccessibilityLabel(view, in label);
      }
      none => {}
    }
  }

  function isToolbarFocused(index: usize): boolean {
    match (this.toolbar) {
      some(toolbar) => return native.zapp_focused(this.window, toolbar.views[index]) != 0;
      none => return false;
    }
  }

  function setToolbarFocus(index: usize, focused: boolean): void {
    match (this.toolbar) {
      some(toolbar) => native.zapp_focus(this.window, toolbar.views[index], focused ? 1 : 0);
      none => {}
    }
  }

  // A button without an icon it can show has its label in its place.
  function setToolbarIcon(index: usize, in icon: ImageSource): void {
    match (this.tool(index)) {
      some(view) => {
        let button = this.views[view.index];
        const label = copy button.label;
        const found = iconText(in icon);
        const shown = found == "" ? copy label : copy found;
        const pictured = this.readImage(view, in icon);
        button.icon = pictured || found != "";
        this.style(view.index);
        if (!pictured) this.setText(view, in shown);
        this.setAccessibilityLabel(view, in label);
        this.arrange();
      }
      none => {}
    }
  }

  // Shows the source's file, if it is one, in an image or a button.
  private function readImage(view: ViewId, in source: ImageSource): boolean {
    match (in source) {
      file(path) => {
        let shown = this.views[view.index];
        shown.text = "";   // a button's title, which the image replaces
        if (native.zapp_image(this.window, i32(view.index), path) != 0) return true;
        const folder = resourceFolder();
        console.log(`No image Zapp can read at ${imagePlace(in path, in folder)}, so it shows nothing`);
        return false;
      }
      _ => return false;
    }
  }

  function openPopover(inout this, anchor: ViewId, edge: PopoverEdge, closed: @thread(main) () => void): ViewId {
    if (this.tray && anchor.index == 0) {
      const panel = this.add(0, names.ZAPP_CONTAINER);
      let shown = this.views[panel.index];
      shown.run = Option.some(closed);
      return panel;
    }
    const popover = this.add(i32(anchor.index), names.ZAPP_POPOVER);
    const side = match (edge) {
      top => 0;
      bottom => 1;
      leading => 2;
      trailing => 3;
    };
    this.set(popover, names.ZAPP_EDGE, side);
    return this.presented(popover, closed);
  }

  function openSheet(inout this, over: ViewId, closed: @thread(main) () => void): ViewId {
    const sheet = this.add(i32(over.index), names.ZAPP_SHEET);
    return this.presented(sheet, closed);
  }

  private function presented(inout this, view: ViewId, closed: @thread(main) () => void): ViewId {
    let shown = this.views[view.index];
    shown.run = Option.some(closed);
    return this.add(i32(view.index), names.ZAPP_CONTAINER);
  }

  // removeView then takes its views, and it, out.
  function closePresented(inout this, content: ViewId): void {
    if (this.isPanel(content)) {
      native.zapp_panel_close(this.window);
      return;
    }
    this.set(ViewId({ index: usize(this.views[content.index].parent) }), names.ZAPP_HIDDEN, 1);
  }

  function setPresentedSize(content: ViewId, size: Size): void {
    const frame = Frame({ x: 0, y: 0, width: size.width, height: size.height });
    this.place(content.index, frame);
    if (this.isPanel(content)) {
      native.zapp_panel(this.window, i32(content.index));
      return;
    }
    this.place(usize(this.views[content.index].parent), frame);   // which opens it
  }

  private function isPanel(content: ViewId): boolean {
    return this.tray && this.views[content.index].parent == 0;
  }

  function release(inout this): void {
    for (const page of this.pages) {
      let open = page;
      open.dispose();
    }
    this.pages = Array<SharedPage>();
    this.ticks.run = Option.none;
    this.shortcut = Option.none;
    dispose(this.bar);
    dispose(this.opened);
    this.bar = Option.none;
    this.opened = Option.none;
    this.resized = Option.none;
    this.closed = Option.none;
    this.changed = Option.none;
    this.closing = Option.none;
    for (const view of this.views) {
      view.drop();
    }
  }

  // A view's number is always more than its parent's, so going down from the
  // last takes the inner ones first.
  function removeView(inout this, view: ViewId): Array<ViewId> {
    let removed = Array<ViewId>();
    let index = this.views.length;
    // A popover's or a sheet's content goes with it.
    const around = this.presenter(view.index);
    let outer = around >= 0 && around == this.views[view.index].parent ? usize(around) : view.index;
    if (this.isScreen(view.index)) outer = usize(this.views[view.index].parent);
    while (index > outer) {
      index = index - 1;
      let gone = this.views[index];
      if (gone.kind == 0 || !this.within(index, outer)) continue;
      if (gone.kind == names.ZAPP_WEB) this.dropPage(index);
      native.zapp_remove(this.window, i32(index));
      removed.push(ViewId({ index: index }));
    }
    for (const id of removed) {
      let gone = this.views[id.index];
      gone.kind = 0;
      gone.drop();
    }
    this.nameRow(outer);
    let stacks = Array<usize>();
    for (const stack of this.stacks) {
      if (this.views[stack].kind != 0) stacks.push(stack);
    }
    const lost = stacks.length < this.stacks.length;
    this.stacks = stacks;
    if (lost) this.followStack();
    return removed;
  }

  // Whether the view is a stack's screen, whose layer goes with it.
  private function isScreen(index: usize): boolean {
    const layer = this.views[index].parent;
    if (layer < 0 || this.views[usize(layer)].kind != names.ZAPP_LAYER || this.views[usize(layer)].parent < 0) return false;
    const stack = this.views[usize(this.views[usize(layer)].parent)].stack;
    return match (stack) {
      some(screens) => true;
      none => false;
    };
  }

  private function within(index: usize, around: usize): boolean {
    let at = i32(index);
    while (at >= 0) {
      if (usize(at) == around) return true;
      at = this.views[usize(at)].parent;
    }
    return false;
  }

  private function dropPage(inout this, index: usize): void {
    let kept = Array<SharedPage>();
    for (const page of this.pages) {
      if (page.view == index) {
        let gone = page;
        gone.dispose();
      } else {
        kept.push(page);
      }
    }
    this.pages = kept;
  }

  function addContainer(inout this, parent: ViewId): ViewId {
    const id = this.add(i32(parent.index), names.ZAPP_CONTAINER);
    let around = this.views[parent.index];
    if (isPressable(around.kind) || around.kind == names.ZAPP_DROP) around.filled = i32(id.index);
    return id;
  }

  function addLayer(inout this, parent: ViewId): ViewId {
    return this.add(i32(parent.index), names.ZAPP_LAYER);
  }

  function addText(inout this, parent: ViewId): ViewId {
    return this.add(i32(parent.index), names.ZAPP_TEXT);
  }

  function addButton(inout this, parent: ViewId, pressed: @thread(main) () => void): ViewId {
    const id = this.add(i32(parent.index), names.ZAPP_BUTTON);
    let button = this.views[id.index];
    button.run = Option.some(pressed);
    return id;
  }

  function addTextField(inout this, parent: ViewId, password: boolean, edited: @thread(main) (in text: String) => void, submitted: Option<@thread(main) () => void>): ViewId {
    const id = this.add(i32(parent.index), password ? names.ZAPP_PASSWORD : names.ZAPP_FIELD);
    let field = this.views[id.index];
    field.edited = Option.some(edited);
    match (in submitted) {
      some(run) => this.set(id, names.ZAPP_SUBMITS, 1);
      none => {}
    }
    field.run = submitted;
    return id;
  }

  function addWebView(inout this, parent: ViewId, in spec: PageSpec, session: Option<BridgeSession>, settle: @thread(main) () => void): ViewId {
    const id = this.add(i32(parent.index), names.ZAPP_WEB);
    const page = new SharedPage(this.window, id.index, in spec, session, settle);
    this.pages.push(page);
    page.load(in spec);
    return id;
  }

  function addToggle(inout this, parent: ViewId, isSwitch: boolean, toggled: @thread(main) (checked: boolean) => void): ViewId {
    const id = this.control(parent, isSwitch ? names.ZAPP_SWITCH : names.ZAPP_CHECKBOX, move (value: f64): void => toggled(value != 0));
    let toggle = this.views[id.index];
    toggle.value = 0;
    return id;
  }

  // A control with a value: `picked` with each one the user sets.
  private function control(inout this, parent: ViewId, kind: i32, picked: @thread(main) (value: f64) => void): ViewId {
    const id = this.add(i32(parent.index), kind);
    let made = this.views[id.index];
    made.picked = Option.some(picked);
    return id;
  }

  function addSlider(inout this, parent: ViewId, slid: @thread(main) (value: f64) => void): ViewId {
    const id = this.control(parent, names.ZAPP_SLIDER, slid);
    this.setRange(id, 0, 1);
    return id;
  }

  function addTextArea(inout this, parent: ViewId, edited: @thread(main) (in text: String) => void): ViewId {
    const id = this.add(i32(parent.index), names.ZAPP_AREA);
    let area = this.views[id.index];
    area.edited = Option.some(edited);
    return id;
  }

  function addStepper(inout this, parent: ViewId, stepped: @thread(main) (value: f64) => void): ViewId {
    const id = this.control(parent, names.ZAPP_STEPPER, stepped);
    let stepper = this.views[id.index];
    stepper.value = 0;
    return id;
  }

  function addDatePicker(inout this, parent: ViewId, calendar: boolean, picked: @thread(main) (in date: CalendarDate) => void): ViewId {
    return this.control(parent, calendar ? names.ZAPP_CALENDAR : names.ZAPP_DATE, move (value: f64): void => {
      const day = i32(value);
      const date = CalendarDate({ year: day / 10000, month: day / 100 % 100, day: day % 100 });
      picked(in date);
    });
  }

  function addChoice(inout this, parent: ViewId, segmented: boolean, chosen: @thread(main) (index: usize) => void): ViewId {
    return this.control(parent, segmented ? names.ZAPP_SEGMENTS : names.ZAPP_COMBO, move (value: f64): void => {
      if (value >= 0) chosen(usize(value));
    });
  }

  function addProgress(inout this, parent: ViewId, spinner: boolean, indeterminate: boolean): ViewId {
    const bar = indeterminate ? names.ZAPP_BUSY_BAR : names.ZAPP_BAR;
    const ring = indeterminate ? names.ZAPP_BUSY_RING : names.ZAPP_RING;
    return this.add(i32(parent.index), spinner ? ring : bar);
  }

  function addImage(inout this, parent: ViewId, scaling: ImageScaling): ViewId {
    const id = this.add(i32(parent.index), names.ZAPP_CONTAINER);
    let image = this.views[id.index];
    image.scaling = Option.some(scaling);
    this.setClipped(id, match (scaling) {   // an icon can be larger than its frame
      none => true;
      fill => true;
      _ => false;
    });
    return id;
  }

  function addCanvas(inout this, parent: ViewId, focuses: boolean): ViewId {
    const id = this.add(i32(parent.index), focuses ? names.ZAPP_CANVAS_KEYS : names.ZAPP_CANVAS);
    const family = copy this.family;
    let made = this.views[id.index];
    made.canvas = Option.some(CanvasView.create(this.window, i32(id.index), in family));
    return id;
  }

  function setPicture(view: ViewId, picture: CanvasPicture): void {
    const canvas = this.views[view.index].canvas;
    match (canvas) {
      some(drawn) => drawn.show(move picture, native.zapp_dark() != 0);
      none => {}
    }
  }

  function hearPointer(inout this, view: ViewId, presses: boolean, heard: @thread(main) (how: PointerMove, event: PointerEvent) => void): void {
    let own = this.views[view.index];
    own.hovered = Option.some(heard);
    this.set(view, names.ZAPP_HEARS, presses ? 2 : 1);
  }

  function measureText(in text: String, in font: Font): TextMetrics {
    const family = copy this.family;
    return measureLine(in text, in font, in family);
  }

  function addSplit(inout this, parent: ViewId, holdsFirst: boolean, minPaneWidth: f32): ViewId {
    const id = this.add(i32(parent.index), names.ZAPP_CONTAINER);
    let split = this.views[id.index];
    split.split = Option.some(new SplitPanes({ holdsFirst: holdsFirst, least: f64(minPaneWidth), panes: Array<usize>(), dividers: Array<usize>(), widths: Array<f64>() }));
    return id;
  }

  function addPane(inout this, split: ViewId, width: f32, resized: @thread(main) () => void): ViewId {
    const around = this.views[split.index].split;
    match (around) {
      some(found) => {
        let panes = found;
        if (panes.panes.length > 0) panes.dividers.push(this.add(i32(split.index), names.ZAPP_DIVIDER).index);
        const id = this.add(i32(split.index), names.ZAPP_CONTAINER);
        let pane = this.views[id.index];
        pane.run = Option.some(resized);
        panes.panes.push(id.index);
        panes.widths.push(f64(width));
        return id;
      }
      none => return this.add(i32(split.index), names.ZAPP_CONTAINER);
    }
  }

  function addStack(inout this, parent: ViewId, popped: @thread(main) (depth: usize) => void): ViewId {
    const id = this.addContainer(parent);
    let around = this.views[id.index];
    around.stack = Option.some(new ScreenStack({ shown: 0, depth: 0, popped: popped }));
    this.stacks.push(id.index);
    const toolbar = this.toolbar;
    match (toolbar) {
      some(shown) => {
        let tools = shown;
        if (tools.back < 0) tools.back = this.addBack(ViewId({ index: tools.bar }));
        native.zapp_tools(this.window, toolbarHeight);
        this.followStack();
        this.arrange();
      }
      none => {   // the app's own replaces it, if it has one
        const items = Array<ToolbarSlot>();
        this.setToolbar(in items, (index: usize): void => {}, (index: usize, in text: String): void => {}, (index: usize): void => {});
      }
    }
    return id;
  }

  function addStackScreen(inout this, stack: ViewId, resized: @thread(main) () => void): ViewId {
    const layer = this.add(i32(stack.index), names.ZAPP_LAYER);
    this.hideLayer(layer.index, true);
    const id = this.add(i32(layer.index), names.ZAPP_CONTAINER);
    let screen = this.views[id.index];
    screen.run = Option.some(resized);
    return id;
  }

  function setStackScreens(inout this, stack: ViewId, in screens: Array<ViewId>): void {
    const top = screens[screens.length - 1].index;
    const found = this.views[stack.index].stack;
    match (found) {
      some(known) => {
        let changed = known;
        changed.depth = screens.length - 1;
        if (changed.shown != top) {
          if (changed.shown != 0) this.hideLayer(usize(this.views[changed.shown].parent), true);
          changed.shown = top;
          this.placeScreen(changed, this.views[stack.index].frame);
          this.hideLayer(usize(this.views[top].parent), false);
        }
      }
      none => {}
    }
    this.followStack();
  }

  function setStackTitle(screen: ViewId, in title: String): void {
    let titled = this.views[screen.index];
    titled.text = copy title;
    this.followStack();
  }

  // One screen back in the window's stack; false at its first.
  private function goBack(): boolean {
    if (this.stacks.length == 0) return false;
    const stack = this.views[this.stacks[this.stacks.length - 1]].stack;
    match (stack) {
      some(screens) => {
        if (screens.depth == 0) return false;
        const popped = screens.popped;
        popped(screens.depth - 1);
        return true;
      }
      none => return false;
    }
  }

  // The window's title and its Back button follow the stack added last.
  private function followStack(): void {
    let title = copy this.title;
    let deep = false;
    if (this.stacks.length > 0) {
      const stack = this.views[this.stacks[this.stacks.length - 1]].stack;
      match (stack) {
        some(screens) => {
          deep = screens.depth > 0;
          if (screens.shown != 0) title = copy this.views[screens.shown].text;
        }
        none => {}
      }
    }
    native.zapp_title(this.window, title);
    const toolbar = this.toolbar;
    match (toolbar) {
      some(shown) => {
        if (shown.back >= 0) this.setEnabled(ViewId({ index: usize(shown.back) }), deep);
      }
      none => {}
    }
  }

  function addTabs(inout this, parent: ViewId, selected: @thread(main) (index: usize) => void): ViewId {
    const id = this.add(i32(parent.index), names.ZAPP_CONTAINER);
    const bar = this.control(id, names.ZAPP_TABS, move (value: f64): void => selected(usize(value)));
    let tabs = this.views[id.index];
    tabs.tabs = Option.some(new TabPages({ bar: bar.index, layers: Array<usize>(), views: Array<usize>() }));
    return id;
  }

  // The first one is selected.
  function addTab(inout this, tabs: ViewId): ViewId {
    const layer = this.add(i32(tabs.index), names.ZAPP_LAYER);
    const id = this.add(i32(layer.index), names.ZAPP_CONTAINER);
    const around = this.views[tabs.index].tabs;
    match (around) {
      some(found) => {
        let pages = found;
        const bar = ViewId({ index: pages.bar });
        native.zapp_option(this.window, i32(pages.bar), i32(pages.layers.length), "");
        pages.layers.push(layer.index);
        pages.views.push(id.index);
        if (pages.layers.length == 1) this.setValue(bar, 0);
        this.showTab(tabs.index);
      }
      none => {}
    }
    return id;
  }

  function addScroll(inout this, parent: ViewId, across: boolean): ViewId {
    return this.add(i32(parent.index), across ? names.ZAPP_SCROLL_ACROSS : names.ZAPP_SCROLL);
  }

  function addScrollContent(inout this, scroll: ViewId): ViewId {
    return this.addContainer(scroll);
  }

  function visibleRect(scroll: ViewId): Frame {
    const place = native.zapp_scroll(this.window, i32(scroll.index));
    const frame = this.views[scroll.index].frame;
    if (this.views[scroll.index].kind == names.ZAPP_SCROLL_ACROSS) return Frame({ x: place, y: 0, width: frame.width, height: frame.height });
    return Frame({ x: 0, y: place, width: this.widthIn(scroll.index), height: frame.height });
  }

  function scrollTo(scroll: ViewId, place: f32): void {
    native.zapp_scroll_to(this.window, i32(scroll.index), place);
  }

  function addList(inout this, parent: ViewId, rowHeight: f32, selection: RowSelection, row: @thread(main) (index: usize, column: usize, container: ViewId) => void, resized: @thread(main) (container: ViewId) => void, removed: @thread(main) (container: ViewId) => void, selected: @thread(main) (in rows: Array<RowSpan>) => void, opened: Option<@thread(main) (index: usize) => void>, moved: Option<@thread(main) (index: usize, to: usize) => void>, isTitle: Option<@thread(main) (index: usize) => boolean>, in columns: Array<RowColumn>, pressed: @thread(main) (column: usize) => void): ViewId {
    const table = columns.length > 0;
    const around = table && headerHeight > 0 ? this.add(i32(parent.index), names.ZAPP_CONTAINER) : parent;
    const id = this.add(i32(around.index), table && headerHeight == 0 ? names.ZAPP_TABLE : names.ZAPP_LIST);
    let list = this.views[id.index];
    const window = this.window;
    const number = i32(id.index);
    const several = selection == RowSelection.several;
    list.picked = Option.some(move (value: f64): void => {
      let rows = Array<RowSpan>();
      if (several) rows = pickedRows(window, number);
      else if (value >= 0) rows.push(RowSpan({ at: usize(value), count: 1 }));
      selected(in rows);
    });
    const height = table && rowHeight <= 0 ? tableRowHeight : rowHeight;
    const rows = new ListRows({ view: id.index, height: height, several: several, count: 0, shown: Array<ShownRow>(), columns: copy columns, widths: Array<f32>(), header: Array<HeaderTitle>(), sorted: Option.none, descending: false, row: row, resized: resized, removed: removed, opened: opened, moved: moved, isTitle: isTitle, pressed: pressed });
    list.list = Option.some(rows);
    const look = rowLook(height);
    native.zapp_style(this.window, i32(id.index), look);
    if (selection != RowSelection.none) this.set(id, names.ZAPP_SELECTABLE, several ? 2 : 1);
    match (in moved) {
      some(tell) => this.set(id, names.ZAPP_DRAGS, 1);
      none => {}
    }
    if (!table) return id;
    if (headerHeight > 0) {
      this.addHeader(around, rows);
      let outer = this.views[around.index];
      outer.list = Option.some(rows);
      return around;
    }
    let column: usize = 0;
    while (column < columns.length) {
      native.zapp_column(this.window, i32(id.index), i32(column), "", columns[column].sortable ? 1 : 0);
      column = column + 1;
    }
    return id;
  }

  // The row of titles over a table's rows, each with a line to drag at its end.
  private function addHeader(inout this, table: ViewId, list: ListRows): void {
    let rows = list;
    let column: usize = 0;
    while (column < rows.columns.length) {
      const press = rows.pressed;
      const number = column;
      const sortable = rows.columns[column].sortable;
      const title = this.add(i32(table.index), sortable ? names.ZAPP_BUTTON : names.ZAPP_TEXT);
      let view = this.views[title.index];
      view.button = ButtonKind.plain;
      view.size = ControlSize.small;
      view.font = Font.text(TextStyle.caption);
      this.style(title.index);
      if (sortable) view.run = Option.some(move (): void => press(number));
      this.set(title, sortable ? names.ZAPP_ALIGN : names.ZAPP_LINES, 1);
      const divider = this.add(i32(table.index), names.ZAPP_DIVIDER);
      rows.header.push(HeaderTitle({ view: title.index, divider: divider.index, text: "" }));
      column = column + 1;
    }
  }

  function setColumnTitle(table: ViewId, column: usize, in title: String): void {
    const found = this.views[table.index].list;
    match (found) {
      some(all) => {
        let rows = all;
        if (rows.header.length == 0) {
          native.zapp_column(this.window, i32(rows.view), i32(column), title, rows.columns[column].sortable ? 1 : 0);
          return;
        }
        rows.header[column].text = copy title;
        this.showTitle(rows, column);
      }
      none => {}
    }
  }

  function setSorted(table: ViewId, column: Option<usize>, descending: boolean): void {
    const found = this.views[table.index].list;
    match (found) {
      some(all) => {
        let rows = all;
        rows.sorted = column;
        rows.descending = descending;
        let index: usize = 0;
        while (index < rows.header.length) {
          this.showTitle(rows, index);
          index = index + 1;
        }
        if (rows.header.length > 0) return;
        const by = match (column) {
          some(place) => i32(place);
          none => i32(-1);
        };
        native.zapp_sorted(this.window, i32(rows.view), by, descending ? 1 : 0);
      }
      none => {}
    }
  }

  function goToRow(list: ViewId, index: usize, above: usize): void {
    const found = this.views[list.index].list;
    match (found) {
      some(all) => native.zapp_row_go(this.window, i32(all.view), i32(index), i32(above));
      none => {}
    }
  }

  function scrollToRow(list: ViewId, index: usize): void {
    const found = this.views[list.index].list;
    match (found) {
      some(all) => native.zapp_row_show(this.window, i32(all.view), i32(index));
      none => {}
    }
  }

  function isListFocused(list: ViewId): boolean {
    const found = this.views[list.index].list;
    match (found) {
      some(all) => return native.zapp_keyboard(this.window) == i32(all.view);
      none => return false;
    }
  }

  function setRowPlace(container: ViewId, in place: TreePlace): void {
    this.set(container, names.ZAPP_LEVEL, i32(place.level) + 1);
  }

  function setRowHeight(container: ViewId, height: f32): void {
    if (this.views[container.index].frame.height == height) return;
    this.place(container.index, Frame({ x: 0, y: 0, width: this.views[container.index].frame.width, height: height }));
  }

  function selectRows(list: ViewId, in rows: Array<RowSpan>): void {
    const found = this.views[list.index].list;
    match (found) {
      some(all) => {
        const view = i32(all.view);
        if (!all.several) {
          // Rows that came or went moved the selected one: always said again.
          const row = rows.length > 0 ? f64(rows[0].at) : -1.0;
          let shown = this.views[all.view];
          shown.value = row;
          native.zapp_number(this.window, view, names.ZAPP_VALUE, row);
          return;
        }
        // Only those that change, or Shift would forget where it starts.
        const picked = pickedRows(this.window, view);
        const gone = without(in picked, in rows);
        const come = without(in rows, in picked);
        for (const span of gone) {
          native.zapp_rows_mark(this.window, view, i32(span.at), i32(span.count), 0);
        }
        for (const span of come) {
          native.zapp_rows_mark(this.window, view, i32(span.at), i32(span.count), 1);
        }
      }
      none => {}
    }
  }

  function updateRows(list: ViewId, in changes: Array<RowChange>): void {
    const found = this.views[list.index].list;
    match (found) {
      some(all) => {
        let rows = all;
        const view = i32(rows.view);
        for (const change of changes) {
          match (in change) {
            inserted(span) => {
              native.zapp_rows_add(this.window, view, i32(span.at), i32(span.count));
              rows.count = rows.count + span.count;
            }
            removed(span) => {
              native.zapp_rows_drop(this.window, view, i32(span.at), i32(span.count));
              rows.count = rows.count - span.count;
            }
            moved(step) => native.zapp_rows_move(this.window, view, i32(step.row), i32(step.to));
          }
        }
        this.placeRows(rows, false);   // a scroll bar may have come or gone
      }
      none => {}
    }
  }

  function addPressable(inout this, parent: ViewId, role: PressableRole, pressed: @thread(main) () => void, changed: @thread(main) (state: Interaction) => void): ViewId {
    const kind = match (role) {
      button => names.ZAPP_PRESSABLE;
      checkbox => names.ZAPP_PRESS_CHECK;
      toggle => names.ZAPP_PRESS_SWITCH;
      disclosure => names.ZAPP_PRESS_OPENS;
      arrow => names.ZAPP_PRESS_ARROW;
    };
    const id = this.control(parent, kind, move (value: f64): void => {
      const bits = i32(value);
      changed(Interaction({
        hovered: (bits & names.ZAPP_OVER) != 0,
        pressed: (bits & names.ZAPP_DOWN) != 0,
        focused: (bits & names.ZAPP_FOCUS) != 0,
      }));
    });
    let made = this.views[id.index];
    made.run = Option.some(pressed);
    made.value = 0;
    if (role == PressableRole.arrow) this.nameRow(id.index);
    return id;
  }

  function trackPointer(inout this, view: ViewId, moved: @thread(main) (step: PointerStep) => void): void {
    let own = this.views[view.index];
    own.moved = Option.some(moved);
  }

  function addDropTarget(inout this, parent: ViewId, over: @thread(main) (over: boolean) => void, dropped: @thread(main) (paths: Array<String>) => void): ViewId {
    const id = this.control(parent, names.ZAPP_DROP, move (value: f64): void => over(value != 0));
    let target = this.views[id.index];
    target.dropped = Option.some(dropped);
    target.value = 0;
    return id;
  }

  function setContextMenu(inout this, view: ViewId, items: @thread(main) () => Array<MenuItem>, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    let shown = this.views[view.index];
    shown.menu = Option.some(new ContextMenu({ items: items, settle: settle, quit: quit, shown: Option.none }));
    native.zapp_menu_of(this.window, i32(view.index));
  }

  function setMenuBar(inout this, in menu: Menu, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    if (isStandard(in menu)) {
      native.zapp_menu_bar(this.window, 0);
      return;
    }
    const bar = new SharedMenu(in menu.items, settle, quit);
    this.bar = Option.some(bar);
    native.zapp_menu_bar(this.window, bar.number);
  }

  function openMenu(inout this, place: MenuPlace, items: Array<MenuItem>, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    dispose(this.opened);
    this.opened = Option.none;
    if (items.length == 0) return;
    let view: i32 = -1;
    let corner: Option<Position> = Option.none;
    match (place) {
      view(id) => view = i32(id.index);
      tool(index) => {
        match (in this.toolbar) {
          some(toolbar) => view = toolbar.views[index];
          none => return;
        }
      }
      pointer => {}
      point(at) => {
        view = 0;
        corner = Option.some(at);
      }
    }
    const menu = new SharedMenu(in items, settle, quit);
    this.opened = Option.some(menu);
    match (corner) {
      some(at) => native.zapp_menu_open(menu.number, this.window, view, 1, at.x, at.y);
      none => native.zapp_menu_open(menu.number, this.window, view, 0, 0, 0);
    }
  }

  function setKeyHandler(inout this, view: ViewId, pressed: @thread(main) (in press: KeyPress) => boolean): void {
    let heard = this.views[view.index];
    heard.keys = Option.some(pressed);
  }

  function setTooltip(view: ViewId, in text: String): void {
    native.zapp_tip(this.window, i32(view.index), text);
  }

  function setText(view: ViewId, in text: String): boolean {
    let shown = this.views[view.index];
    if (shown.text == text) return false;
    shown.text = copy text;
    native.zapp_text(this.window, i32(view.index), text);
    if (shown.kind == names.ZAPP_TEXT) this.nameRow(view.index);
    return true;
  }

  // A list's row is called by its texts, and by its images' labels; so is a
  // tree's arrow in it. Does nothing outside of one.
  private function nameRow(changed: usize): void {
    let row = changed;
    while (!this.isRow(row)) {
      const around = this.views[row].parent;
      if (around < 0) return;
      row = usize(around);
    }
    let name = "";
    let arrow: Option<usize> = Option.none;
    let index = row + 1;   // what's in it was added after it
    while (index < this.views.length) {
      const view = this.views[index];
      const says = view.kind == names.ZAPP_TEXT ? copy view.text : this.isImage(index) ? copy view.label : "";
      if (says != "" && this.within(index, row)) name = name == "" ? says : `${name}, ${says}`;
      if (view.kind == names.ZAPP_PRESS_ARROW && this.within(index, row)) arrow = Option.some(index);
      index = index + 1;
    }
    native.zapp_label(this.window, i32(row), name);
    match (arrow) {
      some(found) => native.zapp_label(this.window, i32(found), name);
      none => {}
    }
  }

  private function isRow(index: usize): boolean {
    const around = this.views[index].parent;
    if (this.views[index].kind == 0 || around < 0) return false;
    return holdsRows(this.views[usize(around)].kind);
  }

  function setFieldText(view: ViewId, in text: String): void {
    this.setText(view, in text);
  }

  function setEnabled(view: ViewId, enabled: boolean): void {
    let control = this.views[view.index];
    control.enabled = enabled;
    this.set(view, names.ZAPP_ENABLED, enabled ? 1 : 0);
  }

  function setLayerHidden(inout this, layer: ViewId, hidden: boolean): void {
    let changed = this.views[layer.index];
    changed.hidden = hidden;
    this.set(layer, names.ZAPP_HIDDEN, hidden ? names.ZAPP_UNSEEN : 0);
  }

  function setPlaceholder(view: ViewId, in placeholder: String): void {
    native.zapp_placeholder(this.window, i32(view.index), placeholder);
  }

  function setFont(view: ViewId, in font: Font): void {
    let shown = this.views[view.index];
    shown.font = copy font;
    if (!this.isImage(view.index)) {
      this.style(view.index);
    } else if (shown.filled >= 0) {
      const inside = ViewId({ index: usize(shown.filled) });
      this.setFont(inside, in font);
      if (this.views[inside.index].kind == names.ZAPP_GLYPH) this.sizeIcon(inside.index);
    }
  }

  function setBare(view: ViewId, in padding: Insets): void {
    let field = this.views[view.index];
    field.bare = Option.some(copy padding);
    this.style(view.index);
  }

  function setTextColor(view: ViewId, in color: Color): void {
    let shown = this.views[view.index];
    shown.color = copy color;
    if (!this.isImage(view.index)) this.style(view.index);
    else if (shown.filled >= 0) this.setTextColor(ViewId({ index: usize(shown.filled) }), in color);
  }

  function setTextAlign(view: ViewId, align: TextAlign): void {
    this.set(view, names.ZAPP_ALIGN, match (align) {
      center => 0;
      leading => 1;
      trailing => 2;
    });
  }

  function setSelectable(view: ViewId, selectable: boolean): void {
    this.set(view, names.ZAPP_SELECTABLE, selectable ? 1 : 0);
  }

  function setLines(view: ViewId, lines: u32): void {
    this.set(view, names.ZAPP_LINES, i32(lines));
  }

  function setButtonKind(view: ViewId, kind: ButtonKind): void {
    let button = this.views[view.index];
    button.button = kind;
    this.style(view.index);
  }

  function setBox(view: ViewId, in box: Box, animation: Option<Animation>): void {
    let container = this.views[view.index];
    const last = copy container.box;
    container.box = copy box;
    const how = animation ?? Animation({ duration: 0 });
    // Painting what it already shows could cut a color still fading in short.
    const dark = native.zapp_dark() != 0;
    const same = last.radius == box.radius && last.clip == box.clip && last.border.width == box.border.width && shadowRise(last.shadow) == shadowRise(box.shadow);
    if (!same || boxLook(in last, dark) != boxLook(in box, dark)) this.paint(view.index, how.duration);
    this.fade(view, how);
  }

  function setOpacity(inout this, view: ViewId, opacity: f32, animation: Option<Animation>): void {
    let faded = this.views[view.index];
    faded.part = opacity;
    this.fade(view, animation ?? Animation({ duration: 0 }));
  }

  function setTurn(view: ViewId, scale: f32, degrees: f32): void {
    native.zapp_turn(this.window, i32(view.index), f64(scale), f64(degrees));
  }

  // Shows as much of a view as its box and setOpacity say.
  private function fade(view: ViewId, how: Animation): void {
    const own = this.views[view.index];
    native.zapp_fade(this.window, i32(view.index), f64(own.box.opacity * own.part), how.duration, match (how.curve) {
      linear => names.ZAPP_LINEAR;
      easeIn => names.ZAPP_EASE_IN;
      easeOut => names.ZAPP_EASE_OUT;
      _ => names.ZAPP_EASE_IN_OUT;
    });
  }

  function setControlSize(view: ViewId, size: ControlSize): void {
    let control = this.views[view.index];
    control.size = size;
    this.style(view.index);
  }

  function setTint(view: ViewId, in color: Option<Color>): void {
    match (in color) {
      some(shade) => {
        let tinted = this.views[view.index];
        if (tinted.kind != names.ZAPP_BUTTON) {
          this.setTextColor(view, in shade);   // an icon's
          return;
        }
        tinted.tint = Option.some(copy shade);
        this.style(view.index);
      }
      none => {}   // only where setAccent answers false
    }
  }

  function setFontFamily(inout this, in family: String): void {
    this.family = fontFamily(in family);
  }

  function setAccessibilityLabel(view: ViewId, in label: String): void {
    let named = this.views[view.index];
    named.label = copy label;
    if (!this.isImage(view.index)) native.zapp_label(this.window, i32(view.index), label);
    else {
      if (named.filled >= 0) native.zapp_label(this.window, named.filled, label);
      this.nameRow(view.index);
    }
  }

  function setOn(view: ViewId, checked: boolean): void {
    if (isPressable(this.views[view.index].kind)) this.set(view, names.ZAPP_CHECKED, checked ? 1 : 0);   // its value is what the pointer does
    else this.setValue(view, checked ? 1 : 0);
  }

  function setRange(view: ViewId, min: f64, max: f64): void {
    let control = this.views[view.index];
    control.least = min;
    control.most = max;
    native.zapp_number(this.window, i32(view.index), names.ZAPP_LEAST, min);
    native.zapp_number(this.window, i32(view.index), names.ZAPP_MOST, max);
  }

  function setStep(view: ViewId, step: f64): void {
    let stepper = this.views[view.index];
    stepper.step = step;
  }

  function setValue(view: ViewId, value: f64): void {
    let control = this.views[view.index];
    if (control.value == value) return;
    control.value = value;
    native.zapp_number(this.window, i32(view.index), names.ZAPP_VALUE, value);
  }

  function setDate(view: ViewId, in date: CalendarDate): void {
    this.setValue(view, f64(date.year * 10000 + date.month * 100 + date.day));
  }

  function setOptions(view: ViewId, in options: Array<String>): boolean {
    let choice = this.views[view.index];
    const shown = copy choice.options;
    if (sameTexts(in shown, in options)) return false;
    choice.options = copy options;
    choice.value = -1;
    native.zapp_options_drop(this.window, i32(view.index));
    let index: usize = 0;
    while (index < options.length) {
      const option = copy options[index];
      native.zapp_option(this.window, i32(view.index), i32(index), option);
      index = index + 1;
    }
    return true;
  }

  function setSelection(view: ViewId, index: usize): void {
    const tabs = this.views[view.index].tabs;
    match (tabs) {
      some(pages) => {
        if (index >= pages.layers.length) return;
        this.setValue(ViewId({ index: pages.bar }), f64(index));
        this.showTab(view.index);
        return;
      }
      none => {}
    }
    const options = copy this.views[view.index].options;
    this.setValue(view, index < options.length ? f64(index) : -1);
  }

  function setTabLabel(tab: ViewId, in label: String): void {
    const tabs = this.views[usize(this.views[usize(this.views[tab.index].parent)].parent)].tabs;
    match (tabs) {
      some(pages) => {
        let index: usize = 0;
        while (index < pages.views.length) {
          if (pages.views[index] == tab.index) native.zapp_option(this.window, i32(pages.bar), i32(index), label);
          index = index + 1;
        }
      }
      none => {}
    }
  }

  // An image is a container of what draws its source: a picture or an icon.
  function setImage(view: ViewId, in source: ImageSource): void {
    match (in source) {
      file(path) => {
        const read = this.readImage(this.drawing(view, names.ZAPP_IMAGE), in source);
      }
      _ => {
        const icon = this.drawing(view, names.ZAPP_GLYPH);
        const shown = iconText(in source);
        this.setText(icon, in shown);
        this.sizeIcon(icon.index);
      }
    }
  }

  // The view of that kind that fills the image, made when it has another.
  private function drawing(view: ViewId, kind: i32): ViewId {
    let window = this;
    let image = this.views[view.index];
    if (image.filled >= 0) {
      const last = ViewId({ index: usize(image.filled) });
      if (this.views[last.index].kind == kind) return last;
      const gone = window.removeView(last);
    }
    const id = window.add(i32(view.index), kind);
    image.filled = i32(id.index);
    let made = this.views[id.index];
    made.scaling = copy image.scaling;
    made.font = copy image.font;
    made.color = copy image.color;
    const scaling = copy image.scaling;
    match (scaling) {
      some(how) => {
        if (kind == names.ZAPP_IMAGE) this.set(id, names.ZAPP_FILLS, match (how) {
          none => 0;
          stretch => 1;
          fit => 2;
          fill => 3;
        });
      }
      none => {}
    }
    this.place(id.index, Frame({ x: 0, y: 0, width: image.frame.width, height: image.frame.height }));
    const label = copy image.label;
    if (label != "") native.zapp_label(this.window, i32(id.index), label);
    return id;
  }

  // Measures an icon at its font's size, then puts it back in its frame.
  private function sizeIcon(index: usize): void {
    let icon = this.views[index];
    icon.side = 0;
    this.style(index);
    icon.own = icon.text == "" ? 0 : measured(this.window, i32(index), names.ZAPP_GLYPH, Option.none).width;
    const around = copy this.views[usize(icon.parent)].frame;
    this.placeIcon(index, Frame({ x: 0, y: 0, width: around.width, height: around.height }));
  }

  private function isImage(index: usize): boolean {
    const view = this.views[index];
    const scaling = copy view.scaling;
    return match (scaling) {
      some(how) => view.kind == names.ZAPP_CONTAINER;
      none => false;
    };
  }

  function setPageZoom(view: ViewId, zoom: f64): void {
    zoomPage(this.window, i32(view.index), zoom);
  }

  function pageAction(view: ViewId, action: PageAction): void {
    for (const page of this.pages) {
      if (page.view == view.index) page.act(action);
    }
  }

  function evaluateScript(view: ViewId, in script: String, done: @thread(main) (answer: ScriptAnswer) => void): void {
    for (const page of this.pages) {
      if (page.view != view.index) continue;
      let asked = page;
      asked.run(in script, done);
      return;
    }
    done(ScriptAnswer.failed("The page closed."));
  }

  function findInPage(view: ViewId, in text: String, step: PageFind, done: @thread(main) (found: PageMatches) => void): void {
    lookInPage(this.window, i32(view.index), in text, step, done);
  }

  function savePage(view: ViewId, in path: String, done: @thread(main) (in trouble: String) => void): void {
    for (const page of this.pages) {
      if (page.view != view.index) continue;
      let asked = page;
      const number = asked.saves(done);
      writeToFile(page, in path, number);
    }
  }

  function askCookies(view: ViewId, in url: String, in step: CookieStep, done: @thread(main) (answer: CookieAnswer) => void): void {
    askJar(this.window, i32(view.index), in url, in step, done);
  }

  function showDevTools(view: ViewId): void {
    showTools(this.window, i32(view.index));
  }

  function setPageMuted(view: ViewId, muted: boolean): void {
    mutePage(this.window, i32(view.index), muted);
  }

  function setProcessEnded(inout this, view: ViewId, ended: @thread(main) () => void): void {
    for (const page of this.pages) {
      let kept = page;
      if (kept.view == view.index) kept.ended = Option.some(ended);
    }
  }

  function showSite(view: ViewId, in url: String): void {
    for (const page of this.pages) {
      if (page.view == view.index) page.showSite(in url);
    }
  }

  function setPageLoads(inout this, view: ViewId, loaded: @thread(main) () => void, failed: @thread(main) (in reason: String) => void): void {
    for (const page of this.pages) {
      let kept = page;
      if (kept.view == view.index) {
        kept.loaded = Option.some(loaded);
        kept.failed = Option.some(failed);
      }
    }
  }

  function size(view: ViewId): Size {
    const frame = this.views[view.index].frame;
    return Size({ width: frame.width, height: frame.height });
  }

  function setFrame(view: ViewId, frame: Frame): void {
    this.place(view.index, frame);
  }

  function canAnimate(): boolean {
    return native.zapp_moves(this.window) != 0;
  }

  function startTicks(tick: @thread(main) (time: f64) => boolean): void {
    let ticks = this.ticks;
    ticks.run = Option.some(tick);
    native.zapp_tick(this.window, 1);
  }

  private function tick(time: f64): void {
    let ticks = this.ticks;
    const going = ticks.run;
    match (going) {
      some(step) => {
        if (step(time)) return;
        ticks.run = Option.none;
      }
      none => {}
    }
    native.zapp_tick(this.window, 0);
  }

  function setOver(view: ViewId, under: Option<ViewId>): void {
    this.set(view, names.ZAPP_JUST_OVER, match (under) {
      some(beside) => i32(beside.index);
      none => -1;
    });
  }

  function setUnder(view: ViewId, over: ViewId): void {
    this.set(view, names.ZAPP_JUST_UNDER, i32(over.index));
  }

  function setClipped(view: ViewId, clipped: boolean): void {
    this.set(view, names.ZAPP_CLIPPED, clipped ? 1 : 0);
  }

  function measure(view: ViewId): Measure {
    const window = this.window;
    const index = i32(view.index);
    if (this.isImage(view.index)) {
      const link = weak this;
      return Measure.create(move (proposal: Proposal): Size => {
        const upgraded = attempt link.upgrade();
        return match (upgraded) {
          success(shown) => shown.imageSize(view.index);
          failure(error) => Size({ width: 0, height: 0 });
        };
      });
    }
    const kind = this.views[view.index].kind;
    return Measure.create(move (proposal: Proposal): Size => measured(window, index, kind, proposal.width));
  }

  // An image's own size: its file's in points, or its icon's.
  private function imageSize(index: usize): Size {
    const inside = this.views[index].filled;
    if (inside < 0) return Size({ width: 0, height: 0 });
    const drawn = this.views[usize(inside)];
    if (drawn.kind == names.ZAPP_GLYPH) return Size({ width: drawn.own, height: drawn.own });
    return measured(this.window, inside, drawn.kind, Option.none);
  }

  function sendPages(): void {
    const pages = copy this.pages;
    for (const each of pages) {
      let page = each;
      if (this.floats) page.cover(this.coveredOf(page.view));
      page.send();
    }
  }

  // What the strip with the window's buttons is over of the view.
  private function coveredOf(view: usize): Covered {
    const shown = this.views[view].frame;
    let x = shown.x;
    let y = shown.y;
    let at = this.views[view].parent;
    while (at >= 0) {
      const around = this.views[usize(at)];
      x = x + around.frame.x;
      y = y + around.frame.y;
      at = around.parent;
    }
    const width = native.zapp_buttons_width(this.window);
    const buttons = Frame({ x: native.zapp_width(this.window) - width, y: 0, width: width, height: native.zapp_buttons_height(this.window) });
    return coveredPart(Frame({ x: x, y: y, width: shown.width, height: shown.height }), buttons);
  }
}

function isPlain(kind: ButtonKind): boolean {
  return match (kind) {
    plain => true;
    _ => false;
  };
}

function isSearch(kind: ToolbarKind): boolean {
  return match (kind) {
    search => true;
    _ => false;
  };
}

function isFlexible(kind: ToolbarKind): boolean {
  return match (kind) {
    flexibleSpace => true;
    _ => false;
  };
}

// What a split has for its panes, without its dividers.
@thread(main)
function paneRoom(split: SplitPanes, width: f32): f64 {
  return f64(width) - f64(dividerWidth) * f64(split.dividers.length);
}

// `width`, within the sidebar's or the inspector's limits.
@thread(main)
function paneWidth(pane: Pane, width: f32): f32 {
  if (width < pane.least) return pane.least;
  return pane.most > 0 && width > pane.most ? pane.most : width;
}

// How big the platform wants the view.
function askedWidths(in columns: Array<RowColumn>): Array<f32> {
  let asked = Array<f32>();
  for (const column of columns) {
    asked.push(column.width);
  }
  return asked;
}

@thread(main)
function measured(window: i32, view: i32, kind: i32, offered: Option<f32>): Size {
  let available: f32 = 0;   // any width
  match (offered) {
    some(width) => {
      if (kind == names.ZAPP_TEXT) available = width > 1 ? width : 1;
    }
    none => {}
  }
  let width: f32;
  let height: f32;
  native.zapp_measure(window, view, available, out width, out height);
  if (kind == names.ZAPP_AREA) return Size({ width: 0, height: 0 });   // it scrolls
  if (kind == names.ZAPP_FIELD || kind == names.ZAPP_PASSWORD) return Size({ width: 0, height: height });   // as wide as its row lets it be
  if (kind != names.ZAPP_TEXT) return Size({ width: width, height: height });
  // A text exactly as wide as its line can wrap once it's drawn.
  const roomy = width + 1;
  return Size({ width: available > 0 && roomy > available ? available : roomy, height: height });
}

function sameTexts(in one: Array<String>, in other: Array<String>): boolean {
  if (one.length != other.length) return false;
  let index: usize = 0;
  while (index < one.length) {
    if (one[index] != other[index]) return false;
    index = index + 1;
  }
  return true;
}

@thread(main)
function run(callback: Option<@thread(main) () => void>): void {
  match (callback) {
    some(call) => call();
    none => {}
  }
}

// The font, with a family's name that also finds it in the app's own files.
@thread(main)
function withFiles(in font: Font): Font {
  match (in font) {
    custom(face) => {
      return Font.custom(CustomFont({ family: fontFamily(in face.family), size: face.size }));
    }
    _ => return copy font;
  }
}

function isPrimary(kind: ButtonKind): boolean {
  match (kind) {
    primary => return true;
    _ => return false;
  }
}

function isSidebar(pane: WindowPane): boolean {
  match (pane) {
    sidebar => return true;
    inspector => return false;
  }
}
