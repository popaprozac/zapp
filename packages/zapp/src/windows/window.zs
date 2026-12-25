// A Windows window and the views in it. native.h draws them; what they look
// like, where the panes go and what an event means is here. Views this
// backend doesn't draw yet are empty containers, so the rest of the window
// still lays out.

import { thread } from "std/thread";
import { Frame, Measure, Position, Proposal, Size } from "layout";
import { BridgeSession } from "../bridge.zs";
import { Animation, Box, ButtonKind, CalendarDate, Color, ControlSize, Font, ImageScaling, ImageSource, Interaction, NativeWindow, PageAction, PageSpec, PaneLimits, PopoverEdge, RowChange, ScriptAnswer, TextAlign, TextStyle, ToolbarSlot, ViewId, WindowButton, WindowPane, WindowSpec, WindowState } from "../host.zs";
import { MenuItem, Shortcut } from "../menu.zs";
import { NavigationTarget } from "../navigation.zs";
import { buttonXaml, fieldXaml, isAdaptive, textXaml } from "./look.zs";
import { ContextMenu, WindowsMenu } from "./menu.zs";
import { missing } from "./missing.zs";
import native from "./native.h";
import { WindowsPage } from "./page.zs";

// One view, by its ViewId.
@thread(main)
class View {
  kind: i32;            // native.h's; 0 once removed
  parent: i32;          // -1: the window itself
  frame: Frame;
  text: String;         // a text's, a button's title, or what a field last said
  font: Font;
  color: Color;
  button: ButtonKind;
  enabled: boolean;
  hidden: boolean;      // a layer's
  run: Option<@thread(main) () => void>;                 // a button's pressed, a field's submitted, or a pane's resized
  edited: Option<@thread(main) (in text: String) => void>;
  menu: Option<ContextMenu>;

  // Lets go of what the app gave it.
  function drop(): void {
    let gone = this;
    gone.run = Option.none;
    gone.edited = Option.none;
    const menu = gone.menu;
    match (menu) {
      some(context) => context.drop();
      none => {}
    }
    gone.menu = Option.none;
  }
}

// The sidebar or the inspector. Its view is in a layer, which hides it.
@thread(main)
class Pane {
  sidebar: boolean;
  layer: usize;
  view: usize;
  width: f32;
  shown: boolean;
}

@thread(main)
export class WindowsWindow implements NativeWindow {
  window: i32;
  private views: Array<View>;
  private pages: Array<WindowsPage>;
  private panes: Array<Pane>;
  private sidebarWidth: f32;
  private inspectorWidth: f32;
  private resized: Option<@thread(main) () => void>;     // listen's
  private closed: Option<@thread(main) () => void>;
  private changed: Option<@thread(main) () => void>;
  private closing: Option<@thread(main) () => boolean>;

  constructor(in spec: WindowSpec) {
    this.window = native.win_open(spec.width, spec.height, spec.resizable ? 1 : 0);
    this.views = Array<View>();
    this.pages = Array<WindowsPage>();
    this.panes = Array<Pane>();
    this.sidebarWidth = spec.sidebarWidth;
    this.inspectorWidth = spec.inspectorWidth;
    this.resized = Option.none;
    this.closed = Option.none;
    this.changed = Option.none;
    this.closing = Option.none;
    native.win_limit(this.window, spec.minWidth, spec.minHeight, spec.maxWidth, spec.maxHeight);
    match (in spec.position) {
      some(at) => native.win_move(this.window, at.x, at.y);
      none => {}
    }
    if (spec.hiddenTitleBar) missing("A window without its title bar");
    const content = this.add(-1, native.WIN_CONTAINER);
    this.arrange();
  }

  // What native.h tells about this window. 1 refuses it.
  internal function heard(kind: i32, view: i32): i32 {
    if (kind == native.WIN_RESIZED) {
      this.arrange();
      const panes = copy this.panes;
      for (const pane of panes) {
        run(this.views[pane.view].run);
      }
      run(this.resized);
      return 0;
    }
    if (kind == native.WIN_CHANGED) {
      run(this.changed);
      return 0;
    }
    if (kind == native.WIN_CLOSING) {
      const closing = this.closing;
      match (closing) {
        some(agrees) => return agrees() ? 0 : 1;
        none => return 0;
      }
    }
    if (kind == native.WIN_CLOSED) {
      run(this.closed);
      return 0;
    }
    if (kind == native.WIN_DEFAULT) {
      this.pressDefault();
      return 0;
    }
    const index = usize(view);
    if (kind == native.WIN_PRESSED || kind == native.WIN_SUBMITTED) {
      run(this.views[index].run);
      return 0;
    }
    if (kind == native.WIN_MENU) {
      const menu = this.views[index].menu;
      match (menu) {
        some(context) => return context.build();
        none => return 0;
      }
    }
    const told = native.win_event_text();
    const text: String = String.from(told);
    if (kind == native.WIN_EDITED) {
      this.fieldSays(index, text);
      return 0;
    }
    return this.pageTold(kind, index, in text);
  }

  // The context menu native.h knows by `number`, if one of these views has it.
  internal function menuAt(number: i32): Option<WindowsMenu> {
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

  // Colors that differ in light and dark follow the system's change. WinUI's
  // own follow it by themselves.
  internal function restyle(): void {
    let index: usize = 0;
    while (index < this.views.length) {
      const color = copy this.views[index].color;
      if (isAdaptive(in color)) this.style(index);
      index = index + 1;
    }
  }

  // WinUI says so later, also of a text the app set.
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

  private function pageTold(kind: i32, index: usize, in text: String): i32 {
    const pages = copy this.pages;
    for (const page of pages) {
      if (page.view != index) continue;
      if (kind == native.WIN_MESSAGE) page.receive(in text);
      if (kind == native.WIN_REQUEST) page.answer(in text);
      if (kind == native.WIN_NAVIGATE) return page.navigates(in text, NavigationTarget.mainFrame) ? 0 : 1;
      if (kind == native.WIN_POPUP) page.navigates(in text, NavigationTarget.newWindow);
    }
    return 0;
  }

  // Return presses the primary button, if it could be clicked.
  private function pressDefault(): void {
    let index: usize = 0;
    while (index < this.views.length) {
      const view = this.views[index];
      if (view.kind == native.WIN_BUTTON && view.enabled && isPrimary(view.button) && !this.covered(index)) {
        run(view.run);
        return;
      }
      index = index + 1;
    }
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
  private function arrange(): void {
    const width = native.win_width(this.window);
    const height = native.win_height(this.window);
    let left: f32 = 0;
    let right: f32 = 0;
    for (const pane of this.panes) {
      if (!pane.shown) continue;
      this.place(pane.view, Frame({ x: pane.sidebar ? 0 : width - pane.width, y: 0, width: pane.width, height: height }));
      if (pane.sidebar) left = pane.width;
      else right = pane.width;
    }
    const between = width - left - right;
    this.place(0, Frame({ x: left, y: 0, width: between > 0 ? between : 0, height: height }));
  }

  private function place(index: usize, frame: Frame): void {
    let view = this.views[index];
    view.frame = frame;
    native.win_frame(this.window, i32(index), frame.x, frame.y, frame.width, frame.height);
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
      enabled: true,
      hidden: false,
      run: Option.none,
      edited: Option.none,
      menu: Option.none,
    }));
    native.win_add(this.window, i32(index), parent, kind);
    if (kind != native.WIN_CONTAINER && kind != native.WIN_LAYER) this.style(index);
    return ViewId({ index: index });
  }

  // An empty container for a view this backend doesn't draw yet.
  private function stand(inout this, parent: ViewId, what: String): ViewId {
    missing(what);
    return this.add(i32(parent.index), native.WIN_CONTAINER);
  }

  // The same, where the user must not see what goes in it.
  private function hide(inout this, what: String): ViewId {
    missing(what);
    const layer = this.add(-1, native.WIN_LAYER);
    this.setLayerHidden(layer, true);
    return this.add(i32(layer.index), native.WIN_CONTAINER);
  }

  private function style(index: usize): void {
    const view = this.views[index];
    const font = copy view.font;
    const color = copy view.color;
    let xaml = "";
    if (view.kind == native.WIN_TEXT) xaml = textXaml(in font, in color, native.win_dark() != 0);
    if (view.kind == native.WIN_BUTTON) xaml = buttonXaml(view.button);
    if (view.kind == native.WIN_FIELD) xaml = fieldXaml();
    if (xaml != "") native.win_style(this.window, i32(index), xaml);
  }

  private function set(view: ViewId, what: i32, value: i32): void {
    native.win_set(this.window, i32(view.index), what, value);
  }

  function listen(inout this, resized: @thread(main) () => void, closed: @thread(main) () => void, changed: @thread(main) () => void, closing: @thread(main) () => boolean): void {
    this.resized = Option.some(resized);
    this.closed = Option.some(closed);
    this.changed = Option.some(changed);
    this.closing = Option.some(closing);
  }

  function destroy(): void {
    native.win_close(this.window);
  }

  function number(): isize {
    return isize(this.window);
  }

  function scale(): f32 {
    return native.win_scale(this.window);
  }

  function setTitle(in title: String): void {
    native.win_title(this.window, title);
  }

  function show(): void {
    native.win_show(this.window);
  }

  function state(): WindowState {
    const bits = native.win_state(this.window);
    let state = WindowState({
      fullscreen: false,
      minimized: (bits & native.WIN_MINIMIZED) != 0,
      zoomed: (bits & native.WIN_ZOOMED) != 0,
      focused: (bits & native.WIN_FOCUSED) != 0,
    });
    for (const pane of this.panes) {
      if (pane.sidebar) state.sidebarShown = pane.shown;
      else state.inspectorShown = pane.shown;
    }
    return state;
  }

  function setFullscreen(value: boolean): void {
    if (value) missing("Full screen");
  }

  function setMinimized(value: boolean): void {
    native.win_minimize(this.window, value ? 1 : 0);
  }

  function setZoomed(value: boolean): void {
    native.win_zoom(this.window, value ? 1 : 0);
  }

  function contentSize(): Size {
    return Size({ width: native.win_width(this.window), height: native.win_height(this.window) });
  }

  function setContentSize(size: Size): void {
    native.win_resize(this.window, size.width, size.height);
  }

  function position(): Position {
    return Position({ x: native.win_x(this.window), y: native.win_y(this.window) });
  }

  function setPosition(position: Position): void {
    native.win_move(this.window, position.x, position.y);
  }

  function screen(): u32 {
    return u32(native.win_screen(this.window));
  }

  function isFocused(view: ViewId): boolean {
    return native.win_focused(this.window, i32(view.index)) != 0;
  }

  function setFocus(view: ViewId, focused: boolean): void {
    native.win_focus(this.window, i32(view.index), focused ? 1 : 0);
  }

  function content(): ViewId {
    return ViewId({ index: 0 });
  }

  function windowPane(inout this, pane: WindowPane, resized: @thread(main) () => void): ViewId {
    const sidebar = isSidebar(pane);
    const layer = this.add(-1, native.WIN_LAYER);
    const view = this.add(i32(layer.index), native.WIN_CONTAINER);
    let kept = this.views[view.index];
    kept.run = Option.some(resized);
    this.panes.push(new Pane({ sidebar: sidebar, layer: layer.index, view: view.index, width: sidebar ? this.sidebarWidth : this.inspectorWidth, shown: true }));
    this.arrange();
    return view;
  }

  function setPaneShown(pane: WindowPane, shown: boolean): void {
    for (const kept of this.panes) {
      if (kept.sidebar != isSidebar(pane) || kept.shown == shown) continue;
      let changed = kept;
      changed.shown = shown;
      let layer = this.views[changed.layer];
      layer.hidden = !shown;
      this.set(ViewId({ index: changed.layer }), native.WIN_HIDDEN, shown ? 0 : 1);
      native.win_again(this.window);
    }
  }

  // The user can't drag a pane's edge here yet, so only its width follows.
  function setPaneLimits(pane: WindowPane, limits: PaneLimits): void {
    if (limits.resizable) missing("Dragging a sidebar's or an inspector's edge");
    for (const kept of this.panes) {
      if (kept.sidebar != isSidebar(pane)) continue;
      let changed = kept;
      if (limits.maxWidth > 0 && changed.width > limits.maxWidth) changed.width = limits.maxWidth;
      if (changed.width < limits.minWidth) changed.width = limits.minWidth;
      native.win_again(this.window);
    }
  }

  function setButtonEnabled(button: WindowButton, enabled: boolean): void {
    if (!enabled) missing("Turning off a title-bar button");
  }

  function setAlwaysOnTop(on: boolean): void {
    if (on) missing("A window above other apps' windows");
  }

  function setShortcuts(inout this, in shortcuts: Array<Shortcut>, pressed: @thread(main) (index: usize) => boolean): void {
    if (shortcuts.length > 0) missing("A window's shortcut");
  }

  function setToolbar(inout this, in items: Array<ToolbarSlot>, pressed: @thread(main) (index: usize) => void, edited: @thread(main) (index: usize, in text: String) => void, submitted: @thread(main) (index: usize) => void): void {
    missing("A toolbar");
  }

  function setToolbarEnabled(index: usize, enabled: boolean): void {}
  function setToolbarText(index: usize, in text: String): void {}
  function setToolbarLabel(index: usize, in label: String): void {}
  function setToolbarIcon(index: usize, in icon: ImageSource): void {}

  function openPopover(inout this, anchor: ViewId, edge: PopoverEdge, closed: @thread(main) () => void): ViewId {
    return this.hide("A popover");
  }

  function openSheet(inout this, over: ViewId, closed: @thread(main) () => void): ViewId {
    return this.hide("A sheet");
  }

  function closePresented(inout this, content: ViewId): void {}

  function setPresentedSize(content: ViewId, size: Size): void {
    this.place(content.index, Frame({ x: 0, y: 0, width: size.width, height: size.height }));
  }

  function release(inout this): void {
    for (const page of this.pages) {
      page.dispose();
    }
    this.pages = Array<WindowsPage>();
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
    while (index > view.index) {
      index = index - 1;
      let gone = this.views[index];
      if (gone.kind == 0 || !this.within(index, view.index)) continue;
      if (gone.kind == native.WIN_WEB) this.dropPage(index);
      native.win_remove(this.window, i32(index));
      removed.push(ViewId({ index: index }));
    }
    for (const id of removed) {
      let gone = this.views[id.index];
      gone.kind = 0;
      gone.drop();
    }
    return removed;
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
    let kept = Array<WindowsPage>();
    for (const page of this.pages) {
      if (page.view == index) page.dispose();
      else kept.push(page);
    }
    this.pages = kept;
  }

  function addContainer(inout this, parent: ViewId): ViewId {
    return this.add(i32(parent.index), native.WIN_CONTAINER);
  }

  function addLayer(inout this, parent: ViewId): ViewId {
    return this.add(i32(parent.index), native.WIN_LAYER);
  }

  function addText(inout this, parent: ViewId): ViewId {
    return this.add(i32(parent.index), native.WIN_TEXT);
  }

  function addButton(inout this, parent: ViewId, pressed: @thread(main) () => void): ViewId {
    const id = this.add(i32(parent.index), native.WIN_BUTTON);
    let button = this.views[id.index];
    button.run = Option.some(pressed);
    return id;
  }

  function addTextField(inout this, parent: ViewId, edited: @thread(main) (in text: String) => void, submitted: Option<@thread(main) () => void>): ViewId {
    const id = this.add(i32(parent.index), native.WIN_FIELD);
    let field = this.views[id.index];
    field.edited = Option.some(edited);
    match (in submitted) {
      some(run) => this.set(id, native.WIN_SUBMITS, 1);
      none => {}
    }
    field.run = submitted;
    return id;
  }

  function addWebView(inout this, parent: ViewId, in spec: PageSpec, session: Option<BridgeSession>, settle: @thread(main) () => void): ViewId {
    const id = this.add(i32(parent.index), native.WIN_WEB);
    const page = new WindowsPage(this.window, id.index, in spec.entry, session, settle);
    this.pages.push(page);
    page.load(in spec);
    return id;
  }

  function addToggle(inout this, parent: ViewId, isSwitch: boolean, toggled: @thread(main) (checked: boolean) => void): ViewId {
    return this.stand(parent, isSwitch ? "A Switch" : "A Checkbox");
  }

  function addSlider(inout this, parent: ViewId, slid: @thread(main) (value: f64) => void): ViewId {
    return this.stand(parent, "A Slider");
  }

  function addTextArea(inout this, parent: ViewId, edited: @thread(main) (in text: String) => void): ViewId {
    return this.stand(parent, "A TextArea");
  }

  function addStepper(inout this, parent: ViewId, stepped: @thread(main) (value: f64) => void): ViewId {
    return this.stand(parent, "A Stepper");
  }

  function addDatePicker(inout this, parent: ViewId, calendar: boolean, picked: @thread(main) (in date: CalendarDate) => void): ViewId {
    return this.stand(parent, "A DatePicker");
  }

  function addChoice(inout this, parent: ViewId, segmented: boolean, chosen: @thread(main) (index: usize) => void): ViewId {
    return this.stand(parent, "A Picker");
  }

  function addProgress(inout this, parent: ViewId, spinner: boolean, indeterminate: boolean): ViewId {
    return this.stand(parent, "A Progress");
  }

  function addImage(inout this, parent: ViewId, scaling: ImageScaling): ViewId {
    return this.stand(parent, "An Image");
  }

  function addSplit(inout this, parent: ViewId, holdsFirst: boolean, minPaneWidth: f32): ViewId {
    return this.stand(parent, "A Split");
  }

  function addPane(inout this, split: ViewId, width: f32, resized: @thread(main) () => void): ViewId {
    return this.stand(split, "A Split");
  }

  function addTabs(inout this, parent: ViewId, selected: @thread(main) (index: usize) => void): ViewId {
    return this.stand(parent, "A Tabs");
  }

  function addTab(inout this, tabs: ViewId): ViewId {
    return this.hide("A Tabs");
  }

  function addScroll(inout this, parent: ViewId): ViewId {
    return this.stand(parent, "A Scroll");
  }

  function addScrollContent(inout this, scroll: ViewId): ViewId {
    return this.addContainer(scroll);
  }

  function visibleRect(scroll: ViewId): Frame {
    const frame = this.views[scroll.index].frame;
    return Frame({ x: 0, y: 0, width: frame.width, height: frame.height });
  }

  function scrollTo(scroll: ViewId, y: f32): void {}

  function addList(inout this, parent: ViewId, rowHeight: f32, selectable: boolean, row: @thread(main) (index: usize, container: ViewId) => void, resized: @thread(main) (container: ViewId) => void, removed: @thread(main) (container: ViewId) => void, selected: @thread(main) (index: Option<usize>) => void, moved: Option<@thread(main) (index: usize, to: usize) => void>): ViewId {
    return this.stand(parent, "A List");
  }

  function updateRows(list: ViewId, in changes: Array<RowChange>): void {}

  function addPressable(inout this, parent: ViewId, pressed: @thread(main) () => void, changed: @thread(main) (state: Interaction) => void): ViewId {
    return this.stand(parent, "A Pressable");
  }

  function addDropTarget(inout this, parent: ViewId, over: @thread(main) (over: boolean) => void, dropped: @thread(main) (paths: Array<String>) => void): ViewId {
    return this.stand(parent, "A DropTarget");
  }

  function setContextMenu(inout this, view: ViewId, items: @thread(main) () => Array<MenuItem>, settle: @thread(main) () => void, quit: @thread(main) () => void): void {
    let shown = this.views[view.index];
    shown.menu = Option.some(new ContextMenu({ items: items, settle: settle, quit: quit, shown: Option.none }));
    native.win_menu_of(this.window, i32(view.index));
  }

  function setText(view: ViewId, in text: String): boolean {
    let shown = this.views[view.index];
    if (shown.text == text) return false;
    shown.text = copy text;
    native.win_text(this.window, i32(view.index), text);
    return true;
  }

  function setFieldText(view: ViewId, in text: String): void {
    this.setText(view, in text);
  }

  function setEnabled(view: ViewId, enabled: boolean): void {
    let control = this.views[view.index];
    control.enabled = enabled;
    this.set(view, native.WIN_ENABLED, enabled ? 1 : 0);
  }

  function setLayerHidden(inout this, layer: ViewId, hidden: boolean): void {
    let changed = this.views[layer.index];
    changed.hidden = hidden;
    this.set(layer, native.WIN_HIDDEN, hidden ? 1 : 0);
  }

  function setPlaceholder(view: ViewId, in placeholder: String): void {
    native.win_placeholder(this.window, i32(view.index), placeholder);
  }

  function setFont(view: ViewId, in font: Font): void {
    let shown = this.views[view.index];
    shown.font = copy font;
    this.style(view.index);
  }

  function setTextColor(view: ViewId, in color: Color): void {
    let shown = this.views[view.index];
    shown.color = copy color;
    this.style(view.index);
  }

  function setTextAlign(view: ViewId, align: TextAlign): void {
    this.set(view, native.WIN_ALIGN, match (align) {
      center => 0;
      leading => 1;
      trailing => 2;
    });
  }

  function setSelectable(view: ViewId, selectable: boolean): void {
    this.set(view, native.WIN_SELECTABLE, selectable ? 1 : 0);
  }

  function setLines(view: ViewId, lines: u32): void {
    this.set(view, native.WIN_LINES, i32(lines));
  }

  function setButtonKind(view: ViewId, kind: ButtonKind): void {
    let button = this.views[view.index];
    button.button = kind;
    this.style(view.index);
  }

  function setBox(view: ViewId, in box: Box, animation: Option<Animation>): void {
    missing("A container's background, border and shadow");
  }

  function setControlSize(view: ViewId, size: ControlSize): void {
    missing("A control's size");
  }

  function setTint(view: ViewId, in color: Color): void {
    missing("A tint");
  }

  // The views these set aren't drawn yet, and said so when they were added.
  function setAccessibilityLabel(view: ViewId, in label: String): void {}
  function setOn(view: ViewId, checked: boolean): void {}
  function setRange(view: ViewId, min: f64, max: f64): void {}
  function setStep(view: ViewId, step: f64): void {}
  function setTabLabel(tab: ViewId, in label: String): void {}
  function setValue(view: ViewId, value: f64): void {}
  function setDate(view: ViewId, in date: CalendarDate): void {}
  function setOptions(view: ViewId, in options: Array<String>): boolean {
    return false;
  }
  function setSelection(view: ViewId, index: usize): void {}
  function setImage(view: ViewId, in source: ImageSource): void {}

  function setPageZoom(view: ViewId, zoom: f64): void {
    if (zoom != 1) missing("A page's zoom");
  }

  function pageAction(view: ViewId, action: PageAction): void {
    missing("Reloading a page from Z");
  }

  function evaluateScript(view: ViewId, in script: String, done: @thread(main) (answer: ScriptAnswer) => void): void {
    done(ScriptAnswer.failed("Running a script in a page isn't on Windows yet"));
  }

  function setProcessEnded(inout this, view: ViewId, ended: @thread(main) () => void): void {
    missing("A page's onProcessEnded");
  }

  function size(view: ViewId): Size {
    const frame = this.views[view.index].frame;
    return Size({ width: frame.width, height: frame.height });
  }

  function setFrame(view: ViewId, frame: Frame): void {
    this.place(view.index, frame);
  }

  // Changes show at once until animations come.
  function startTicks(tick: @thread(main) (time: f64) => boolean): boolean {
    return false;
  }

  function setClipped(view: ViewId, clipped: boolean): void {}

  function measure(view: ViewId): Measure {
    const window = this.window;
    const index = i32(view.index);
    const kind = this.views[view.index].kind;
    return Measure.create(move (proposal: Proposal): Size => measured(window, index, kind, proposal.width));
  }

  function sendPages(): void {
    for (const page of this.pages) {
      page.send();
    }
  }
}

// How big WinUI wants the view.
function measured(window: i32, view: i32, kind: i32, offered: Option<f32>): Size {
  let available: f32 = 0;   // any width
  match (offered) {
    some(width) => {
      if (kind == native.WIN_TEXT) available = width > 1 ? width : 1;
    }
    none => {}
  }
  let width: f32;
  let height: f32;
  native.win_measure(window, view, available, out width, out height);
  if (kind == native.WIN_FIELD) return Size({ width: 0, height: height });   // as wide as its row lets it be
  if (kind != native.WIN_TEXT) return Size({ width: width, height: height });
  // A text exactly as wide as its line can wrap once it's drawn.
  const roomy = width + 1;
  return Size({ width: available > 0 && roomy > available ? available : roomy, height: height });
}

@thread(main)
function run(callback: Option<@thread(main) () => void>): void {
  match (callback) {
    some(call) => call();
    none => {}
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
