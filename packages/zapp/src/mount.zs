// A window's mounted views. Each View mounts itself into the tree: a native
// view through the window's NativeWindow, one layout node, and effects for
// its reactive props. After every callback Zapp dispatches, the app flushes
// the runtime, whose effects set the native views, and each tree lays out
// what changed.

import { TaskScope } from "std/async";
import { Set } from "std/collections";
import { thread } from "std/thread";
import { Align, Frame, Insets, Length, Measure, Node, Position, Proposal, Size, Stack as Direction, Style, layout, leastWidth } from "layout";
import { Boundary, NotReady, Owner, Runtime, Signal } from "signals";
import math from "std/math";
import console from "./console.zs";
import { Swing, plain } from "./motion.zs";
import { bridgeOrigin, originOf } from "./navigation.zs";
import { Placement } from "./placement.zs";
import { Animation, Box, ButtonKind, CalendarDate, Color, ControlSize, Curve, Edge, Enter, Font, ImageScaling, ImageSource, KeyPress, MenuPlace, NativeWindow, PaneLimits, CanvasPicture, PopoverEdge, TextAlign, TextMetrics, ToolbarGroup, ToolbarKind, ToolbarSlot, TreePlace, ViewId, WindowBackground, WindowButton, WindowPane } from "./host.zs";
import { MenuItem } from "./menu.zs";
import { ControlLook, Theme, Theming } from "./theme.zs";
import { Covered, sameCovered } from "./titlebar.zs";
import { Toolbar, ToolbarItem } from "./toolbar.zs";
import { began, handled } from "./trace.zs";

// What an app describes a window's content with. A kind makes its native
// view in `parent` through the tree, places its layout node, binds its
// reactive props, and returns the node. view.zs has Zapp's kinds. Declared
// here because its requirement names WindowTree, and imports can't cycle.
@thread(main)
export trait View {
  function mount(inout tree: WindowTree, parent: ViewId): Node;
}

// The effects a mount collects, created under the window's root owner once
// the tree is built. A plain class, so the root's closure may hold it.
@thread(main)
class Effects {
  items: Array<@thread(main) () => void throws NotReady>;
}

// A mounted view: its layout node, its native view, and the frame last set on
// it, so a pass sets only frames that changed.
struct Placed {
  node: Node;
  view: ViewId;
  target: Frame;    // the frame layout last gave it; -1s before its first
  applied: Frame;   // the frame it shows now: short of target while it moves
  slide: Option<Slide>;   // how it moves in a settle with no animation of its own
  opacity: f32;     // its own, which a fade in or out is a part of; -1 before its first
}

// How a view moves by itself, and while the user has hold of it.
@thread(main)
internal class Slide {
  readonly how: Animation;
  held: boolean;    // it follows the pointer: it moves at once
  speed: f32;       // what it was let go with, sideways: its next move starts with that
}

// A view that grows in this settle, from `height`.
struct Entering {
  view: usize;
  height: f32;
  look: Option<Enter>;   // where it comes from instead
  parent: usize;
}

// A view on its way from one frame to another, a step at each display tick.
struct Motion {
  view: ViewId;
  origin: Frame;
  destination: Frame;
  animation: Animation;
  start: f64;         // the tick it starts from; -1 before it's known
  leaving: boolean;   // gone from layout: its views go when it arrives
  clipped: boolean;   // cut to its bounds until it arrives
  fade: Option<f32>;  // how much of it shows in the end, from the first tick on
  within: Option<usize>;   // the view it's in, whose own move it doesn't follow (see carry)
  speed: Frame;       // what it had when it left, a second, which only a spring keeps
  going: Frame;       // and what it has now
}

// A view off its place, and how far.
struct Shift {
  view: ViewId;
  x: f32;
  y: f32;
}

// How a painted container is drawn.
struct Turn {
  x: f32;
  y: f32;
  scale: f32;
  degrees: f32;
}

// A painted container on its way from one place, scale and turn to another.
struct Turning {
  view: ViewId;
  seat: ViewId;       // what x and y move: the pressable it's painted in, say
  origin: Turn;
  destination: Turn;
  animation: Animation;
  start: f64;         // the tick it starts from; -1 before it's known
  speed: Turn;        // what it had when it left, a second
  now: Turn;
  going: Turn;
}

// Where a tick puts a view that goes while the view it's in moves too.
struct Going {
  view: ViewId;
  parent: ViewId;
  frame: Frame;    // beside its parent, not in it
}

// The window's content on its way to a new size, a step at each display tick.
struct WindowMotion {
  origin: Size;
  destination: Size;
  animation: Animation;
  start: f64;         // the tick it starts from; -1 before it's known
  speed: Frame;       // as a Motion's
  going: Frame;
}

// The window moving to a position under an animation.
struct PlaceMotion {
  origin: Position;
  destination: Position;
  animation: Animation;
  start: f64;         // the tick it starts from; -1 before it's known
  speed: Frame;       // as a Motion's
  going: Frame;
}

// A scroll on its way to a place in its content, a step at each display tick.
struct ScrollMotion {
  scrolling: Scrolling;
  origin: f32;
  destination: f32;
  animation: Animation;
  start: f64;         // the tick it starts from; -1 before it's known
  speed: f32;         // as a Motion's
  going: f32;
  before: f32;        // where the last two steps put it
  now: f32;

  // Whether the steps put it at `place`, else the user did. The platform may
  // say a step late where it is, and in whole pixels.
  // shortcut: the user going back by less than a step isn't told apart, until
  // platforms report what the user scrolls.
  function put(place: f32): boolean {
    const low = this.before < this.now ? this.before : this.now;
    const high = this.before < this.now ? this.now : this.before;
    return place >= low - 1 && place <= high + 1;
  }
}

@thread(main)
internal class Motions {
  items: Array<Motion>;
  turnings: Array<Turning>;
  scrolls: Array<ScrollMotion>;
  shifts: Array<Shift>;    // the views off their place
  above: Array<ViewId>;    // what's over the views beside it for that
  restack: boolean;        // `above` may have changed
  last: f64;               // the last tick's time; -1 once nothing moves
  pointer: f64;            // that of the pointer's step being told; -1 outside one
  window: Option<WindowMotion>;
  place: Option<PlaceMotion>;
  going: boolean;          // they go on with each tick
  ticking: boolean;        // the window calls frame

  // The pointer's step at `time` is being told; -1: it has been.
  function pointed(time: f64): void {
    let own = this;
    own.pointer = time;
  }

  function isRaised(view: ViewId): boolean {
    for (const raised of this.above) {
      if (raised.index == view.index) return true;
    }
    return false;
  }

  // How far a view on its way is from where its box has it.
  function ahead(view: ViewId): Position {
    for (const turning of this.turnings) {
      if (turning.view.index == view.index) return Position({ x: turning.now.x - turning.destination.x, y: turning.now.y - turning.destination.y });
    }
    return Position({ x: 0, y: 0 });
  }

  // The speed the window's size, or its place, has now.
  function speedOfWindow(): Frame {
    match (in this.window) {
      some(going) => return going.going;
      none => return still();
    }
  }

  function speedOfPlace(): Frame {
    match (in this.place) {
      some(going) => return going.going;
      none => return still();
    }
  }
}

// What a Canvas' picture is drawn for. Its signals have that run again.
@thread(main)
class Drawing {
  view: ViewId;
  size: Signal<Size>;
  time: Signal<f64>;     // seconds since it began animating
  animating: boolean;
  since: f64;            // the first tick's time; -1 before it
}

// A view's two-way focused signal.
@thread(main)
struct FocusBinding {
  view: ViewId;
  focused: Signal<boolean>;
}

// And a toolbar's search field's, by its slot.
@thread(main)
struct SearchFocus {
  index: usize;
  focused: Signal<boolean>;
}

// A view mounted after its window opened, by Show: its node in the
// fragment that holds it, the native view at its top, if it has one, and the
// owner of its effects.
@thread(main)
export class Mounted {
  node: Node;
  fragment: Node;
  view: Option<ViewId>;
  owner: Owner;
}

// What a scrollIntoView last said.
@thread(main)
class Last {
  on: boolean;
}

// Whether a container's box has been painted yet, and how it's drawn since.
@thread(main)
class Painted {
  yet: boolean;
  turn: Turn;
  trail: Array<Stance>;   // where the pointer has had it, the last tenth of a second

  // The pointer's step at `time` puts it there.
  function follow(turn: Turn, time: f64): void {
    let recent = Array<Stance>();
    for (const past of this.trail) {
      if (time - past.time <= 0.1) recent.push(past);
    }
    recent.push(Stance({ turn: turn, time: time }));
    let own = this;
    own.trail = move recent;
  }

  // The speed it has as the pointer lets go at `time`: none once it has
  // rested a tenth of a second.
  function thrown(time: f64): Turn {
    let first: usize = 0;
    while (first < this.trail.length && time - this.trail[first].time > 0.1) {
      first = first + 1;
    }
    if (first < this.trail.length) {
      const start = this.trail[first];
      const end = this.trail[this.trail.length - 1];
      const took = math.toF32(end.time - start.time);
      if (took > 0) return Turn({
        x: (end.turn.x - start.turn.x) / took,
        y: (end.turn.y - start.turn.y) / took,
        scale: (end.turn.scale - start.turn.scale) / took,
        degrees: (end.turn.degrees - start.turn.degrees) / took,
      });
    }
    return Turn({ x: 0, y: 0, scale: 0, degrees: 0 });
  }
}

struct Stance {
  turn: Turn;
  time: f64;
}

@thread(main)
function holds(in views: Array<ViewId>, view: ViewId): boolean {
  for (const one of views) {
    if (one.index == view.index) return true;
  }
  return false;
}

// What mountLater's root makes: a class, so its closure may set it.
@thread(main)
class Built {
  node: Node;
}

// How tall a List's row is while there's nothing in it, where its content says.
const emptyRow: f32 = 24;

// A tree laid out at its view's full size: the window's content, or a split
// pane, whose size the platform sets. Or a scroll's content, laid out at the
// scroll's visible width and its own height, or the other way around. Or a
// popover's or a sheet's content, laid out at its own size, which then sizes
// what shows it. Or a list's row that `fits`: as wide as its view and as tall
// as its content.
struct LayoutRoot {
  node: Node;
  view: ViewId;
  scroll: Option<Scrolling>;
  presented: Option<Presenting> = Option.none;
  fits: boolean = false;
}

// A popover's or a sheet's content view and the size last given it.
@thread(main)
class Presenting {
  view: ViewId;
  width: f32;    // -1 before the first
  height: f32;
}

// What a popover or a sheet shows while it's open.
@thread(main)
export class Presentation {
  content: ViewId;
  mounted: Mounted;
}

// A scroll whose content is a layout root, and what arrange keeps to hold
// its anchor: at the anchor edge, the scroll stays there; scrolled away, the
// view at the top of what's on screen, or at its left, stays put.
@thread(main)
class Scrolling {
  scroll: ViewId;
  content: ViewId;
  across: boolean;   // it scrolls sideways, else down
  end: boolean;      // anchored at the bottom or the right, else the top or the left
  length: f32;       // the content's, the way it scrolls
  width: f32;        // the content's size last set, which is longer while a glide comes back from past the end
  height: f32;
  visible: f32;      // how much of its length shows, as last laid out
  laid: boolean;     // it has been laid out with room to show something
}

// How high a pane's header is where the window's buttons aren't over it, and
// nothing has said yet how high their strip is.
const headerHeight: f32 = 32;

// A window pane's header: its row, and the room last made in it.
@thread(main)
class PaneHeader {
  pane: ViewId;
  row: Node;
  room: Covered;   // its height stays when the buttons go, as in full screen
}

// What a toolbar's items run, by their index among its slots: a class, so
// the native side's callbacks may hold it.
@thread(main)
class ToolbarActions {
  presses: Array<Option<@thread(main) () => void>>;
  values: Array<Option<Signal<String>>>;
  submits: Array<Option<@thread(main) () => void>>;
  menus: Array<Option<@thread(main) () => Array<MenuItem>>>;
}

// The menu a press opens under its view, if it has one. The press's closure
// holds it, and is made before the view is.
@thread(main)
export class PressMenu {
  private window: Weak<WindowTree>;
  private items: Option<@thread(main) () => Array<MenuItem>>;
  private view: Option<ViewId>;

  constructor(window: Weak<WindowTree>, items: Option<@thread(main) () => Array<MenuItem>>) {
    this.window = window;
    this.items = items;
    this.view = Option.none;
  }

  function under(view: ViewId): void {
    let menu = this;
    menu.view = Option.some(view);
  }

  function open(): void {
    match (this.items) {
      some(build) => match (this.view) {
        some(view) => {
          const window = this.window;
          openMenuIn(in window, MenuPlace.view(view), build());
        }
        none => {}
      }
      none => {}
    }
  }
}

@thread(main)
internal function openMenuIn(in window: Weak<WindowTree>, place: MenuPlace, items: Array<MenuItem>): void {
  const upgraded = attempt window.upgrade();
  match (upgraded) {
    success(tree) => {
      let own = tree;
      own.native.openMenu(place, items, tree.settle, tree.quit);
    }
    failure(error) => {}
  }
}

// Everything Z owns for one window. Native views reach it only through
// weak links in their callbacks.
@thread(main)
export class WindowTree {
  native: NativeWindow;
  roots: Array<LayoutRoot>;        // the content first, then panes, outer first
  placed: Array<Placed>;
  effects: Effects;
  owner: Option<Owner>;
  settle: @thread(main) () => void;   // after any callback that may have written signals
  quit: @thread(main) () => void;
  fullscreen: Option<Signal<boolean>>;
  minimized: Option<Signal<boolean>>;
  zoomed: Option<Signal<boolean>>;
  focused: Option<Signal<boolean>>;
  size: Option<Signal<Size>>;
  position: Option<Signal<Position>>;
  sidebarShown: Option<Signal<boolean>>;
  inspectorShown: Option<Signal<boolean>>;
  headers: Array<PaneHeader>;
  focusBindings: Array<FocusBinding>;
  searchFocus: Array<SearchFocus>;
  arranging: boolean;
  keeping: boolean;                // what stops now stays in the window: a view on its way out holds it
  scale: f32;                      // the last layout's
  animation: Option<Animation>;    // how this settle's frame and opacity changes animate: animate()'s
  motions: Motions;                // views moving, a step each display tick
  drawings: Array<Drawing>;        // the Canvases
  resized: boolean;                // one has a size since the last flush that it isn't drawn for
  entering: Array<Entering>;       // views Show or Each added this settle, which grow in
  waits: Array<Wait>;              // Loadings whose child doesn't show yet
  revealing: Array<Node>;          // what's to come into view at the end of the next layout
  revealingRows: Array<@thread(main) () => boolean>;   // the same for a List's rows: each scrolls to its own, or is false while it can't yet
  paged: boolean;                  // it has had a WebView
  rt: Runtime;                     // the app's: views that keep state make their signals in it
  name: String;                    // the name the app opened it by, or ""
  key: String;                     // and the key, or ""
  wasFocused: boolean;             // it was the key window at the last state change
  wasOn: u32;                      // the screen it was on at the last state change
  holding: boolean;                // effects run, so what the window reports waits: letGo
  reported: boolean;               // and it did report something
  focusMoved: Option<@thread(main) () => void>;   // called as it becomes or stops being the key window, or changes screen
  placement: Option<Placement>;    // as it was last normal; none for one that doesn't save it
  placementMoved: Option<@thread(main) (tree: WindowTree) => void>;   // called as it may have moved, for one that does
  closeRequest: Option<@thread(main) async () => boolean>;   // Window.onCloseRequest
  asking: boolean;                                      // closeRequest is running
  lastClose: Option<@thread(main) (tree: WindowTree) => boolean>;   // whether the app has to agree first, as closing this quits it; it then closes it
  requests: TaskScope;                                  // runs it for the close button
  onClosed: Option<@thread(main) () => void>;          // Window.onClosed
  theming: Option<Theming>;                            // App.theme's; wear sets it before the content mounts
  look: ControlLook;                                   // what the buttons follow
  inRow: boolean;                                      // mounting a selectable List's row
  naming: Option<@thread(main) () => String throws NotReady>;   // the label of the Row or Column being mounted, or one around it

  static function create(native: NativeWindow, rt: Runtime, settle: @thread(main) () => void, quit: @thread(main) () => void): WindowTree {
    return new WindowTree({
      native: native,
      roots: Array<LayoutRoot>(),
      placed: Array<Placed>(),
      effects: new Effects({ items: Array<@thread(main) () => void throws NotReady>() }),
      owner: Option.none,
      settle: settle,
      quit: quit,
      fullscreen: Option.none,
      minimized: Option.none,
      zoomed: Option.none,
      focused: Option.none,
      size: Option.none,
      position: Option.none,
      sidebarShown: Option.none,
      inspectorShown: Option.none,
      headers: Array<PaneHeader>(),
      focusBindings: Array<FocusBinding>(),
      searchFocus: Array<SearchFocus>(),
      arranging: false,
      keeping: false,
      scale: 0,
      animation: Option.none,
      motions: new Motions({ items: Array<Motion>(), turnings: Array<Turning>(), scrolls: Array<ScrollMotion>(), shifts: Array<Shift>(), above: Array<ViewId>(), restack: false, last: -1, pointer: -1, window: Option.none, place: Option.none, going: false, ticking: false }),
      drawings: Array<Drawing>(),
      resized: false,
      entering: Array<Entering>(),
      waits: Array<Wait>(),
      revealing: Array<Node>(),
      revealingRows: Array<@thread(main) () => boolean>(),
      paged: false,
      rt: rt,
      name: "",
      key: "",
      wasFocused: false,
      wasOn: 0,
      holding: false,
      reported: false,
      focusMoved: Option.none,
      placement: Option.none,
      placementMoved: Option.none,
      closeRequest: Option.none,
      asking: false,
      lastClose: Option.none,
      requests: new TaskScope(),
      onClosed: Option.none,
      theming: Option.none,
      look: new ControlLook({ theming: Option.none, contrast: rt.signal(false), corner: 0 }),
      inRow: false,
      naming: Option.none,
    });
  }

  function wear(inout this, look: ControlLook): void {
    this.look = look;
    this.theming = look.theming;
  }

  // Before any text is made.
  function useFont(inout this): void {
    const themes = this.theming;
    match (themes) {
      some(theming) => {
        const own = theming.theme();
        match (in own.font) {
          some(family) => this.native.setFontFamily(in family);
          none => {}
        }
      }
      none => {}
    }
  }

  // The window's content fills it: its fit axes grow.
  function mountContent(inout this, in view: View): void {
    const content = this.native.content();
    this.useFont();
    const themes = this.theming;
    match (themes) {
      some(theming) => this.bindBox(content, move (): Box => Box({ background: theming.windowBackground() }));
      none => {}
    }
    const root = Node.container(Style({ stack: Direction.overlay, width: Length.grow(1), height: Length.grow(1) }));
    this.roots.push(LayoutRoot({ node: root, view: content, scroll: Option.none }));
    let top = view.mount(inout this, content);
    top.fill(Length.grow(1), Length.grow(1));
    root.append(top);
  }

  // The window's sidebar or inspector: its own layout root, which a column of
  // `children` fills, below the header's row.
  function mountWindowPane(inout this, pane: WindowPane, in header: Option<View>, in children: Array<View>, style: Option<@thread(main) () => Style throws NotReady>, contextMenu: Option<@thread(main) () => Array<MenuItem>>): void {
    const arranges = weak this;
    const id = this.native.windowPane(pane, move (): void => arrangeTree(in arranges));
    match (in header) {
      some(view) => {
        let root = Node.container(Style({ stack: Direction.column, width: Length.grow(1), height: Length.grow(1) }));
        this.roots.push(LayoutRoot({ node: root, view: id, scroll: Option.none }));
        const row = this.native.addContainer(id);
        let node = Node.container(Style({ stack: Direction.row }));
        this.place(node, row);
        let shown = view.mount(inout this, row);
        shown.fill(Length.grow(1), Length.fit);
        node.append(shown);
        root.append(node);
        let made = new PaneHeader({ pane: id, row: node, room: Covered({ height: headerHeight }) });
        made.row.setStyle(headerStyle(made.room));
        this.headers.push(made);
        this.fillColumn(root, in children, style, contextMenu, id);
      }
      none => this.mountColumn(in children, style, contextMenu, id);
    }
  }

  // Keeps each pane's header clear of the window's buttons, and as high as the
  // strip they're in. Whether any had to change.
  private function makeRoom(inout this): boolean {
    let changed = false;
    for (const header of this.headers) {
      let made = header;
      const covered = this.native.coveredPane(made.pane);
      const room = Covered({ left: covered.left, right: covered.right, height: covered.height > 0 ? covered.height : made.room.height });
      if (sameCovered(room, made.room)) continue;
      made.room = room;
      made.row.setStyle(headerStyle(room));
      changed = true;
    }
    return changed;
  }

  // `container` as a layout root, which a column of `children` fills: a
  // window pane's, or a stack's root screen.
  function mountColumn(inout this, in children: Array<View>, style: Option<@thread(main) () => Style throws NotReady>, contextMenu: Option<@thread(main) () => Array<MenuItem>>, container: ViewId): void {
    let root = Node.container(Style({ stack: Direction.overlay, width: Length.grow(1), height: Length.grow(1) }));
    this.roots.push(LayoutRoot({ node: root, view: container, scroll: Option.none }));
    this.fillColumn(root, in children, style, contextMenu, container);
  }

  private function fillColumn(inout this, around: Node, in children: Array<View>, style: Option<@thread(main) () => Style throws NotReady>, contextMenu: Option<@thread(main) () => Array<MenuItem>>, container: ViewId): void {
    let root = around;
    let top = this.mountStack(in children, style, Option.none, contextMenu, Direction.column, container);
    top.fill(Length.grow(1), Length.grow(1));
    root.append(top);
  }

  // How far the user can drag a window pane and whether they can hide it,
  // as the closures say.
  function bindPaneLimits(inout this, pane: WindowPane, minWidth: @thread(main) () => f32 throws NotReady, maxWidth: @thread(main) () => f32 throws NotReady, resizable: @thread(main) () => boolean throws NotReady, collapsible: @thread(main) () => boolean throws NotReady): void {
    this.bindProp(move () => PaneLimits({
      minWidth: try minWidth(),
      maxWidth: try maxWidth(),
      resizable: try resizable(),
      collapsible: try collapsible(),
    }), move (tree: WindowTree, limits: PaneLimits): void => tree.native.setPaneLimits(pane, limits));
  }

  function bindPaneHighlight(inout this, pane: WindowPane, highlight: Option<@thread(main) () => Color throws NotReady>): void {
    match (highlight) {
      some(color) => this.bindProp(this.themed(color, false), move (tree: WindowTree, value: Color): void => tree.native.setPaneHighlight(pane, in value));
      none => {}
    }
  }

  // Once the split has its panes.
  function bindDividerHighlight(inout this, split: ViewId, color: @thread(main) () => Color throws NotReady): void {
    this.bindProp(this.themed(color, false), move (tree: WindowTree, value: Color): void => tree.native.setDividerHighlight(split, in value));
  }

  // Gives the window its toolbar. A button presses and settles; a search
  // field's value is two-way, like a text field's.
  function mountToolbar(inout this, in toolbar: Toolbar): void {
    let slots = Array<ToolbarSlot>();
    const actions = new ToolbarActions({
      presses: Array<Option<@thread(main) () => void>>(),
      values: Array<Option<Signal<String>>>(),
      submits: Array<Option<@thread(main) () => void>>(),
      menus: Array<Option<@thread(main) () => Array<MenuItem>>>(),
    });
    this.addToolbarItems(in toolbar.sidebar, ToolbarGroup.sidebar, inout slots, actions);
    this.addToolbarItems(in toolbar.content, ToolbarGroup.content, inout slots, actions);
    this.addToolbarItems(in toolbar.inspector, ToolbarGroup.inspector, inout slots, actions);
    const presses = actions;
    const edits = actions;
    const submits = actions;
    const settlesPress = this.settle;
    const settlesEdit = this.settle;
    const settlesSubmit = this.settle;
    const opens = weak this;
    this.native.setToolbar(in slots, move (index: usize): void => {
      match (presses.presses[index]) {
        some(run) => {
          const from = began();
          run();
          handled("onPress", from);
          settlesPress();
        }
        none => {}
      }
      match (presses.menus[index]) {
        some(build) => openMenuIn(in opens, MenuPlace.tool(index), build());
        none => {}
      }
    }, move (index: usize, in text: String): void => {
      match (edits.values[index]) {
        some(value) => {
          value.set(copy text);
          settlesEdit();
        }
        none => {}
      }
    }, move (index: usize): void => {
      match (submits.submits[index]) {
        some(run) => {
          const from = began();
          run();
          handled("onSubmit", from);
          settlesSubmit();
        }
        none => {}
      }
    });
  }

  private function addToolbarItems(inout this, in items: Array<ToolbarItem>, group: ToolbarGroup, inout slots: Array<ToolbarSlot>, actions: ToolbarActions): void {
    let acts = actions;
    for (const item of items) {
      const index = slots.length;
      match (in item) {
        button(button) => {
          const opens = match (in button.menu) {
            some(build) => true;
            none => false;
          };
          slots.push(ToolbarSlot({ group: group, kind: ToolbarKind.button, menu: opens }));
          acts.presses.push(Option.some(button.onPress));
          acts.values.push(Option.none);
          acts.submits.push(Option.none);
          acts.menus.push(button.menu);
          this.bindProp(button.label, move (tree: WindowTree, label: String): void => tree.native.setToolbarLabel(index, in label));
          match (button.icon) {
            some(icon) => this.bindProp(icon, move (tree: WindowTree, shown: ImageSource): void => tree.native.setToolbarIcon(index, in shown));
            none => {}
          }
          this.bindProp(button.enabled, move (tree: WindowTree, on: boolean): void => tree.native.setToolbarEnabled(index, on));
        }
        search(search) => {
          slots.push(ToolbarSlot({ group: group, kind: ToolbarKind.search }));
          acts.presses.push(Option.none);
          acts.values.push(Option.some(search.value));
          acts.submits.push(search.onSubmit);
          acts.menus.push(Option.none);
          this.bindProp(search.placeholder, move (tree: WindowTree, label: String): void => tree.native.setToolbarLabel(index, in label));
          const value = search.value;
          this.bindProp(move () => value.get(), move (tree: WindowTree, text: String): void => tree.native.setToolbarText(index, in text));
          match (search.focused) {
            some(signal) => {   // as bindFocus does for a view
              this.searchFocus.push(SearchFocus({ index: index, focused: signal }));
              const wanted = signal;
              this.bindProp(move () => wanted.get(), move (tree: WindowTree, want: boolean): void => {
                if (want != tree.native.isToolbarFocused(index)) tree.native.setToolbarFocus(index, want);
              });
            }
            none => {}
          }
        }
        space => this.addToolbarMark(ToolbarKind.space, group, inout slots, actions);
        flexibleSpace => this.addToolbarMark(ToolbarKind.flexibleSpace, group, inout slots, actions);
        toggleSidebar => this.addToolbarMark(ToolbarKind.toggleSidebar, group, inout slots, actions);
        toggleInspector => this.addToolbarMark(ToolbarKind.toggleInspector, group, inout slots, actions);
      }
    }
  }

  // An item the platform runs itself.
  private function addToolbarMark(kind: ToolbarKind, group: ToolbarGroup, inout slots: Array<ToolbarSlot>, actions: ToolbarActions): void {
    let acts = actions;
    slots.push(ToolbarSlot({ group: group, kind: kind }));
    acts.presses.push(Option.none);
    acts.values.push(Option.none);
    acts.submits.push(Option.none);
    acts.menus.push(Option.none);
  }

  // Two-way, like bindState: the user hiding or showing a pane sets its
  // signal, and setting one shows or hides the pane.
  function bindPanes(inout this, sidebarShown: Option<Signal<boolean>>, inspectorShown: Option<Signal<boolean>>): void {
    match (in sidebarShown) {
      some(signal) => {
        const wanted = signal;
        this.bindProp(move () => wanted.get(), move (tree: WindowTree, want: boolean): void => {
          if (want != tree.native.state().sidebarShown) tree.native.setPaneShown(WindowPane.sidebar, want);
        });
      }
      none => {}
    }
    match (in inspectorShown) {
      some(signal) => {
        const wanted = signal;
        this.bindProp(move () => wanted.get(), move (tree: WindowTree, want: boolean): void => {
          if (want != tree.native.state().inspectorShown) tree.native.setPaneShown(WindowPane.inspector, want);
        });
      }
      none => {}
    }
    this.sidebarShown = sidebarShown;
    this.inspectorShown = inspectorShown;
  }

  // Effects reach the tree through a weak link, as native callbacks do.
  function bindTitle(inout this, title: @thread(main) () => String): void {
    this.bindProp(move () => title(), move (tree: WindowTree, text: String): void => tree.native.setTitle(in text));
  }

  function bindButton(inout this, button: WindowButton, enabled: @thread(main) () => boolean): void {
    this.bindProp(move () => enabled(), move (tree: WindowTree, on: boolean): void => tree.native.setButtonEnabled(button, on));
  }

  function bindAlwaysOnTop(inout this, on: @thread(main) () => boolean): void {
    this.bindProp(move () => on(), move (tree: WindowTree, value: boolean): void => tree.native.setAlwaysOnTop(value));
  }

  function bindBackground(inout this, background: @thread(main) () => WindowBackground): void {
    this.bindProp(move () => background(), move (tree: WindowTree, value: WindowBackground): void => tree.native.setBackground(in value));
  }

  function bindClickThrough(inout this, on: @thread(main) () => boolean): void {
    this.bindProp(move () => on(), move (tree: WindowTree, value: boolean): void => tree.native.setClickThrough(value));
  }

  // Two-way: the window writes each signal when the user changes it, and
  // setting one moves the window, when it differs from what the window shows.
  // focused has no effect: setting it doesn't take focus.
  function bindState(inout this, fullscreen: Option<Signal<boolean>>, minimized: Option<Signal<boolean>>, zoomed: Option<Signal<boolean>>, focused: Option<Signal<boolean>>): void {
    match (in fullscreen) {
      some(signal) => {
        const wanted = signal;
        this.bindProp(move () => wanted.get(), move (tree: WindowTree, want: boolean): void => {
          if (want != tree.native.state().fullscreen) tree.native.setFullscreen(want);
        });
      }
      none => {}
    }
    match (in minimized) {
      some(signal) => {
        const wanted = signal;
        this.bindProp(move () => wanted.get(), move (tree: WindowTree, want: boolean): void => {
          if (want != tree.native.state().minimized) tree.native.setMinimized(want);
        });
      }
      none => {}
    }
    match (in zoomed) {
      some(signal) => {
        const wanted = signal;
        this.bindProp(move () => wanted.get(), move (tree: WindowTree, want: boolean): void => {
          if (want != tree.native.state().zoomed) tree.native.setZoomed(want);
        });
      }
      none => {}
    }
    this.fullscreen = fullscreen;
    this.minimized = minimized;
    this.zoomed = zoomed;
    this.focused = focused;
  }

  // Two-way, as bindState: the window writes the signal when the user
  // resizes it, and setting it resizes the window. A size past `min` or `max`
  // (0: no limit) is clamped, and the signal takes what the window shows;
  // full screen keeps its size. Under an animation the window steps there
  // each tick, from where it shows, and the signal holds where it's going.
  function bindSize(inout this, size: Signal<Size>, min: Size, max: Size): void {
    const link = weak this;
    const wanted = size;
    this.effects.items.push(move (): void => {
      const want = wanted.get();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => {
          let live = tree;
          const fits = within(want, min, max);
          if (live.native.state().fullscreen) {
            const shown = live.native.contentSize();
            if (!sameSize(want, shown)) wanted.set(shown);
          } else if (!sameSize(want, fits)) wanted.set(fits);   // the write lands in this flush
          else live.resizeTo(fits);
        }
        failure(error) => {}
      }
    });
    this.size = Option.some(size);
  }

  function resizeTo(inout this, size: Size): void {
    let motions = this.motions;
    match (in motions.window) {
      some(going) => {
        if (sameSize(going.destination, size)) return;
      }
      none => {}
    }
    const shown = this.native.contentSize();
    const animation = copy this.animation;
    match (animation) {
      some(how) => {
        if (sameSize(shown, size)) motions.window = Option.none;
        else {
          motions.window = Option.some(WindowMotion({ origin: shown, destination: size, animation: how, start: -1, speed: motions.speedOfWindow(), going: still() }));
          this.startTicking();
        }
      }
      none => {
        motions.window = Option.none;
        if (!sameSize(shown, size)) this.native.setContentSize(size);
      }
    }
  }

  // Two-way, as bindSize: the window writes the signal when the user moves
  // it, and setting it moves the window's top-left corner there. Full screen
  // keeps its place. Under an animation the window steps there each tick.
  function bindPosition(inout this, position: Signal<Position>): void {
    const link = weak this;
    const wanted = position;
    this.effects.items.push(move (): void => {
      const want = wanted.get();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => {
          let live = tree;
          if (live.native.state().fullscreen) {
            const shown = live.native.position();
            if (!samePosition(want, shown)) wanted.set(shown);
          } else live.moveTo(want);
        }
        failure(error) => {}
      }
    });
    this.position = Option.some(position);
  }

  function moveTo(inout this, position: Position): void {
    let motions = this.motions;
    match (in motions.place) {
      some(going) => {
        if (samePosition(going.destination, position)) return;
      }
      none => {}
    }
    const shown = this.native.position();
    const animation = copy this.animation;
    match (animation) {
      some(how) => {
        if (samePosition(shown, position)) motions.place = Option.none;
        else {
          motions.place = Option.some(PlaceMotion({ origin: shown, destination: position, animation: how, start: -1, speed: motions.speedOfPlace(), going: still() }));
          this.startTicking();
        }
      }
      none => {
        motions.place = Option.none;
        if (!samePosition(shown, position)) this.native.setPosition(position);
      }
    }
  }

  // As the Mac slides a window to the middle.
  function slideTo(inout this, position: Position): void {
    const animation = copy this.animation;
    this.animation = Option.some(Animation({ duration: 0.2 }));
    this.moveTo(position);
    this.animation = animation;
  }

  // Lays the tree out when the platform resizes it, updates the state
  // signals when the window changes, asks `request` before the user's close,
  // and when it closes runs `onClosed` and then calls `closed`.
  function listen(inout this, closed: @thread(main) (tree: WindowTree) => void, request: Option<@thread(main) async () => boolean>, onClosed: Option<@thread(main) () => void>): void {
    this.closeRequest = request;
    this.onClosed = onClosed;
    const arranges = weak this;
    const closes = weak this;
    const changes = weak this;
    const asks = weak this;
    this.native.listen(
      move (): void => arrangeTree(in arranges),
      move (): void => {
        const upgraded = attempt closes.upgrade();
        match (upgraded) {
          success(tree) => {
            tree.ranClosed();
            closed(tree);
          }
          failure(error) => {}
        }
      },
      move (): void => {
        const upgraded = attempt changes.upgrade();
        match (upgraded) {
          success(tree) => {
            let live = tree;
            live.stateChanged();
          }
          failure(error) => {}
        }
      },
      move (): boolean => {
        const upgraded = attempt asks.upgrade();
        match (upgraded) {
          success(tree) => {
            let live = tree;
            return live.closeAsked();
          }
          failure(error) => return true;
        }
      }
    );
  }

  // The close button and the rest: with no onCloseRequest the window closes
  // now. Otherwise it stays open while that runs, and closes on a yes. So it
  // does while the app is asked, when closing it quits the app.
  function closeAsked(inout this): boolean {
    const last = this.lastClose;
    match (last) {
      some(waits) => {
        const tree = this;
        if (waits(tree)) return false;
      }
      none => {}
    }
    match (in this.closeRequest) {
      some(request) => {}
      none => return true;
    }
    const asks = weak this;
    const work: @thread(main) async () => void = async move (): void => {
      const upgraded = attempt asks.upgrade();
      match (upgraded) {
        success(tree) => {
          if (await agreesToClose(tree)) tree.native.destroy();
        }
        failure(error) => {}
      }
    };
    this.requests.schedule(thread.main, async move (): void => await work());
    return false;
  }

  private function ranClosed(): void {
    match (in this.onClosed) {
      some(run) => run();
      none => {}
    }
  }

  // Creates the collected effects under one root owner.
  function start(inout this): void {
    const effects = this.effects;
    const rt = this.rt;
    this.owner = Option.some(rt.root(move (): void => {
      let index: usize = 0;
      while (index < effects.items.length) {
        rt.effect(effects.items[index]);
        index = index + 1;
      }
    }));
  }

  function show(): void {
    this.native.show();
  }

  // Sets each state signal that differs from the window, then settles once.
  // The window wins: after a change, every signal holds what it shows.
  function stateChanged(inout this): void {
    if (this.holding) {
      this.reported = true;
      return;
    }
    const now = this.native.state();
    const on = this.native.screen();
    if (now.focused != this.wasFocused || on != this.wasOn) {
      this.wasFocused = now.focused;
      this.wasOn = on;
      match (in this.focusMoved) {
        some(moved) => moved();
        none => {}
      }
    }
    match (in this.placementMoved) {
      some(moved) => moved(this);
      none => {}
    }
    let changed = false;
    match (in this.fullscreen) {
      some(signal) => {
        changed = report(in signal, now.fullscreen) || changed;
      }
      none => {}
    }
    match (in this.minimized) {
      some(signal) => {
        changed = report(in signal, now.minimized) || changed;
      }
      none => {}
    }
    match (in this.zoomed) {
      some(signal) => {
        changed = report(in signal, now.zoomed) || changed;
      }
      none => {}
    }
    match (in this.focused) {
      some(signal) => {
        changed = report(in signal, now.focused) || changed;
      }
      none => {}
    }
    match (in this.size) {
      some(signal) => {
        // Moving to a size, the signal already holds it.
        if (!this.resizing()) changed = reportSize(in signal, this.native.contentSize()) || changed;
      }
      none => {}
    }
    match (in this.position) {
      some(signal) => {
        // Moving to a position, the signal already holds it.
        if (!this.moving()) changed = reportPosition(in signal, this.native.position()) || changed;
      }
      none => {}
    }
    match (in this.sidebarShown) {
      some(signal) => {
        changed = report(in signal, now.sidebarShown) || changed;
      }
      none => {}
    }
    match (in this.inspectorShown) {
      some(signal) => {
        changed = report(in signal, now.inspectorShown) || changed;
      }
      none => {}
    }
    let index: usize = 0;
    while (index < this.focusBindings.length) {
      const signal = this.focusBindings[index].focused;
      changed = report(in signal, this.native.isFocused(this.focusBindings[index].view)) || changed;
      index = index + 1;
    }
    for (const search of this.searchFocus) {
      const signal = search.focused;
      changed = report(in signal, this.native.isToolbarFocused(search.index)) || changed;
    }
    if (changed) {
      this.settle();
    } else if (this.makeRoom()) {   // full screen takes the buttons after the last resize
      this.arrange();
    }
  }

  // The effects have run: takes in what the window reported meanwhile, if it
  // did. Sooner, its signals would take what an effect still to run changes.
  function letGo(inout this): boolean {
    this.holding = false;
    if (!this.reported) return false;
    this.reported = false;
    this.stateChanged();
    return true;
  }

  // Lays out each root at its view's size and the backing scale, then sets
  // the frames that changed. Setting a split's frame makes the platform size
  // its panes, so a pane is laid out after the root holding its split.
  function arrange(inout this): void {
    if (this.arranging) return;    // a pane resized by the frames this pass sets
    this.arranging = true;
    const scale = this.native.scale();
    if (scale != this.scale) {   // a view measures whole pixels, and theirs are another size now
      this.scale = scale;
      for (const placed of this.placed) {
        let node = placed.node;
        node.invalidate();
      }
    }
    this.makeRoom();
    let index: usize = 0;
    while (index < this.roots.length) {
      const root = this.roots[index].node;
      const scroll = this.roots[index].scroll;
      const presented = this.roots[index].presented;
      match (scroll) {
        some(scrolling) => this.arrangeScroll(root, scrolling, scale);
        none => match (presented) {
          some(presenting) => this.arrangePresented(root, presenting, scale);
          none => {
            this.arrangeWaits(root, this.room(index), scale);
            this.arrangeAt(index, scale);
          }
        }
      }
      index = index + 1;
    }
    this.reveal();
    this.entering = Array<Entering>();
    this.stack();
    this.sizeDrawings();
    this.arranging = false;
  }

  // Tells each Canvas the size layout gave it: where it's going, while it
  // moves there.
  private function sizeDrawings(inout this): void {
    let resized = false;
    for (const drawing of this.drawings) {
      const frame = this.headedFor(drawing.view);
      const size = Size({ width: frame.width, height: frame.height });
      const last = drawing.size.peek();
      if (size.width == last.width && size.height == last.height) continue;
      drawing.size.set(size);
      resized = true;
    }
    if (resized) this.resized = true;
  }

  // What the root at `index` is laid out in: its view, or for a row that fits
  // its content, that wide.
  private function room(index: usize): Proposal {
    const size = this.native.size(this.roots[index].view);
    if (this.roots[index].fits) return Proposal({ width: size.width });
    return Proposal({ width: size.width, height: size.height });
  }

  private function arrangeAt(inout this, index: usize, scale: f32): void {
    const size = layout(this.roots[index].node, this.room(index), scale);
    // Rows with nothing in them yet still take room, or a list would make all
    // of its rows to fill itself.
    if (this.roots[index].fits) this.native.setRowHeight(this.roots[index].view, size.height > 0 ? size.height : emptyRow);
    this.applyFrames();
  }

  // Gives what waits in a Loading in `root` the frames it will have as it
  // shows, so a page loads at its size: lays out once with each child in its
  // fallback's place.
  // shortcut: not in a scroll, a popover or a sheet, where a page gets its size as it shows; do it there once a page waits in one.
  private function arrangeWaits(inout this, root: Node, proposal: Proposal, scale: f32): void {
    if (!this.paged) return;
    let waits = Array<Wait>();
    for (const wait of this.waits) {
      if (isWithin(wait.place, root)) waits.push(wait);
    }
    if (waits.length == 0) return;
    for (const wait of waits) {
      trade(wait.place, wait.stand, wait.child);
    }
    layout(root, proposal, scale);
    let index: usize = 0;
    while (index < this.placed.length) {
      const node = this.placed[index].node;
      let waiting = false;
      for (const wait of waits) {
        if (isWithin(node, wait.child)) waiting = true;
      }
      const frame = node.frame();
      if (waiting && !sameFrame(frame, this.placed[index].target)) {
        this.seat(this.placed[index].view, frame);
        this.placed[index].target = frame;
        this.placed[index].applied = frame;
      }
      index = index + 1;
    }
    for (const wait of waits) {
      trade(wait.place, wait.child, wait.stand);
    }
  }

  // `child` waits to show in `place`, where `stand` shows until then.
  function wait(inout this, place: Node, stand: Node, child: Node): void {
    this.waits.push(new Wait({ place: place, stand: stand, child: child }));
  }

  function endWait(inout this, child: Node): void {
    let left = Array<Wait>();
    for (const wait of this.waits) {
      if (wait.child != child) left.push(wait);
    }
    this.waits = move left;
  }

  // Lays out a popover's or a sheet's content at its own size and gives
  // what shows it that size.
  function arrangePresented(inout this, root: Node, presenting: Presenting, scale: f32): void {
    const size = layout(root, Proposal(), scale);
    if (size.width != presenting.width || size.height != presenting.height) {
      this.native.setPresentedSize(presenting.view, size);
      let state = presenting;
      state.width = size.width;
      state.height = size.height;
    }
    this.applyFrames();
  }

  // Lays out a scroll's content at its visible width and its own height, at
  // least the visible height, or the other way around for one that scrolls
  // sideways, then scrolls to hold the anchor.
  function arrangeScroll(inout this, root: Node, scrolling: Scrolling, scale: f32): void {
    const across = scrolling.across;
    const now = this.native.visibleRect(scrolling.scroll);
    const visible = this.onceThere(scrolling, now);
    const room = across ? visible.width : visible.height;
    const at = across ? visible.x : visible.y;
    // Where the end was before a resize moved it: the start stays put.
    const shown = scrolling.visible < 0 ? room : scrolling.visible;
    // A scroll that bounces is past an edge for a moment. It's laid out as if
    // at the edge, and stays as far past it, or the bounce would jump. One on
    // its way is laid out as if there.
    const start = this.restsAt(scrolling, at, shown);
    const glides = this.isGliding(scrolling);
    const past: f32 = glides ? f32(0) : at - start;
    const atEdge = scrolling.end ? start + shown >= scrolling.length - 0.5 : start <= 0.5;
    let anchor = Array<Node>();
    let beyond: f32 = 0;    // the anchor's distance past the start of what shows
    if (!atEdge) {
      anchor = anchorChain(root, start, across);
      match (chainStart(in anchor, across)) {
        some(place) => beyond = place - start;
        none => {}
      }
    }
    let state = scrolling;
    if (room != scrolling.visible) {
      let content = root;
      if (!across) content.setStyle(Style({
        stack: Direction.column,
        width: Length.grow(1),
        minHeight: room,
        alignY: scrolling.end ? Align.end : Align.start,
      }));
      state.visible = room;
    }
    const moves = match (in this.animation) {
      some(how) => scrolling.laid && past == 0;
      none => glides;
    };
    const before = across ? now.width : now.height;
    const held: f32 = moves ? at + (before > room ? before : room) : f32(0);   // all that shows on the way, as a glide starts from here
    this.sizeScroll(root, scrolling, visible, held, scale);
    const beside = this.onceThere(scrolling, this.native.visibleRect(scrolling.scroll));
    if (!across && beside.width != visible.width) this.sizeScroll(root, scrolling, beside, held, scale);   // a scroll bar came or went
    this.applyFrames();
    const most = farthest(scrolling);
    let target = start;
    if (atEdge) {
      if (scrolling.end) target = most;
    } else {
      match (chainStart(in anchor, across)) {
        some(place) => target = place - beyond;
        none => {}
      }
    }
    if (target > most) target = most;
    if (target < 0) target = 0;
    this.scrollTo(scrolling, target, past);
  }

  // What `shows` of a scroll, in the size it has once its frame has arrived.
  // Under an animation that's still the old one, and no layout comes at the
  // end: laid out for the new one, the content moves there along with it.
  private function onceThere(scrolling: Scrolling, shows: Frame): Frame {
    for (const placed of this.placed) {
      if (placed.view.index != scrolling.scroll.index || placed.target.width < 0) continue;
      return Frame({ x: shows.x, y: shows.y, width: shows.width + (placed.target.width - placed.applied.width), height: shows.height + (placed.target.height - placed.applied.height) });
    }
    return shows;
  }

  // Lays out a scroll's content in `room`. Its size is set at once: what
  // shows beside a scroll bar, and the scroll position, are read against it.
  // It's at least `held` long until a glide is over.
  private function sizeScroll(root: Node, scrolling: Scrolling, room: Frame, held: f32, scale: f32): void {
    let proposal = Proposal({ width: room.width });
    if (scrolling.across) {
      const least = leastWidth(root, Option.some(room.height)) + 0.01;   // what rounding may take off would cut a text
      proposal = Proposal({ width: least > room.width ? least : room.width, height: room.height });
    }
    const size = layout(root, proposal, scale);
    let state = scrolling;
    state.length = scrolling.across ? size.width : size.height;
    const length = held > state.length ? held : state.length;
    this.sizeContent(scrolling, scrolling.across ? Size({ width: length, height: size.height }) : Size({ width: size.width, height: length }));
  }

  private function sizeContent(scrolling: Scrolling, size: Size): void {
    if (size.width == scrolling.width && size.height == scrolling.height) return;
    this.native.setFrame(scrolling.content, Frame({ x: 0, y: 0, width: size.width, height: size.height }));
    let state = scrolling;
    state.width = size.width;
    state.height = size.height;
  }

  // Its content's own length again, after a glide.
  private function endGlide(scrolling: Scrolling): void {
    this.sizeContent(scrolling, scrolling.across ? Size({ width: scrolling.length, height: scrolling.height }) : Size({ width: scrolling.width, height: scrolling.length }));
  }

  // How far it's scrolled.
  private function offset(scrolling: Scrolling): f32 {
    const visible = this.native.visibleRect(scrolling.scroll);
    return scrolling.across ? visible.x : visible.y;
  }

  private function isGliding(scrolling: Scrolling): boolean {
    for (const motion of this.motions.scrolls) {
      if (motion.scrolling == scrolling) return true;
    }
    return false;
  }

  // Where a scroll that's at `at`, with `room` to show, is once it has glided
  // or bounced back. The user scrolling it ends a glide.
  private function restsAt(inout this, scrolling: Scrolling, at: f32, room: f32): f32 {
    let motions = this.motions;
    let left = Array<ScrollMotion>();
    let going: Option<f32> = Option.none;
    for (const motion of motions.scrolls) {
      if (motion.scrolling != scrolling) left.push(copy motion);
      else if (motion.put(at)) {
        left.push(copy motion);
        going = Option.some(motion.destination);
      }
    }
    motions.scrolls = move left;
    const end: f32 = scrolling.length > room ? scrolling.length - room : f32(0);
    return going ?? (at < 0 ? f32(0) : at > end ? end : at);
  }

  // Scrolls to `target`, and `past` it while it bounces. Under an animation it
  // goes there with what that moves, a step at each display tick.
  private function scrollTo(inout this, scrolling: Scrolling, target: f32, past: f32): void {
    let motions = this.motions;
    let scrolls = Array<ScrollMotion>();
    let speed: f32 = 0;
    for (const motion of motions.scrolls) {
      if (motion.scrolling != scrolling) scrolls.push(copy motion);
      else if (isNear(motion.destination, target)) return;
      else speed = motion.going;
    }
    const at = this.offset(scrolling);
    const animation = copy this.animation;
    match (animation) {
      some(how) => {
        if (scrolling.laid && past == 0 && !isNear(at, target)) {
          scrolls.push(ScrollMotion({ scrolling: scrolling, origin: at, destination: target, animation: how, start: -1, speed: speed, going: speed, before: at, now: at }));
          motions.scrolls = move scrolls;
          this.startTicking();
          return;
        }
      }
      none => {}
    }
    motions.scrolls = move scrolls;
    this.endGlide(scrolling);
    if (!isNear(this.offset(scrolling), target + past)) this.native.scrollTo(scrolling.scroll, target + past);
  }

  // Each scroll on its way, a step on.
  private function glide(inout this, time: f64, since: f64): void {
    let motions = this.motions;
    const scale = this.native.scale();
    let scrolls = Array<ScrollMotion>();
    for (const motion of motions.scrolls) {
      let next = copy motion;
      if (!next.put(this.offset(next.scrolling))) {
        this.endGlide(next.scrolling);
        continue;
      }
      if (next.start < 0) next.start = since;
      const swing = Swing.after(time - next.start, next.animation);
      const apart = next.origin - next.destination;
      const away = swing.away(apart, next.speed);
      next.going = swing.going(apart, next.speed);
      const done = swing.due && rests(away, next.going, 0.1);
      const end = farthest(next.scrolling);
      const most = next.origin > end ? next.origin : end;
      let place = done ? next.destination : pixel(next.destination + away, scale);
      if (place > most) place = most;   // a spring would go past the edge
      if (place < 0) place = 0;
      next.before = next.now;
      next.now = place;
      this.native.scrollTo(next.scrolling.scroll, place);
      if (done) this.endGlide(next.scrolling);
      else scrolls.push(next);
    }
    motions.scrolls = move scrolls;
  }

  // Scrolls to what's to come into view, now that everything has its place.
  private function reveal(inout this): void {
    const asked = copy this.revealing;
    let waits = Array<Node>();
    for (const node of asked) {
      if (!this.bringIntoView(node)) waits.push(node);
    }
    this.revealing = move waits;
    const rows = copy this.revealingRows;
    this.revealingRows = Array<@thread(main) () => boolean>();
    for (const show of rows) {
      if (!show()) this.revealingRows.push(show);
    }
    for (const root of this.roots) {
      match (root.scroll) {
        some(scrolling) => {
          let state = scrolling;
          if (state.visible > 0) state.laid = true;
        }
        none => {}
      }
    }
  }

  // Moves the scrolls around `node`, from the inside out, as little as it
  // takes to show all of it, or its start where it's longer than what shows.
  // False while one has no room yet.
  // shortcut: a tab, a split's pane or a row between two scrolls ends it at the inner one; go on through those when an app has one.
  private function bringIntoView(inout this, node: Node): boolean {
    let at = node;
    const own = node.frame();
    let area = Frame({ x: 0, y: 0, width: own.width, height: own.height });
    while (true) {
      const frame = at.frame();
      area = moved(area, frame.x, frame.y);
      match (at.owner()) {
        some(parent) => {
          at = parent;
          continue;
        }
        none => {}
      }
      match (this.scrollHolding(at)) {
        some(scrolling) => {
          const room = scrolling.visible;
          if (room <= 0) return false;
          const across = scrolling.across;
          const from = this.restsAt(scrolling, this.offset(scrolling), room);
          const first = across ? area.x : area.y;
          const length = across ? area.width : area.height;
          const most = farthest(scrolling);
          let to = first + length > from + room ? first + length - room : from;
          if (to > most) to = most;
          if (first < to) to = first;
          if (to < 0) to = 0;
          if (to != from) this.scrollTo(scrolling, to, 0);
          const shows = length < room ? length : room;
          area = across ? Frame({ x: first - to, y: area.y, width: shows, height: area.height }) : Frame({ x: area.x, y: first - to, width: area.width, height: shows });
          match (this.nodeOf(scrolling.scroll)) {
            some(outer) => at = outer;
            none => return true;
          }
        }
        none => return true;
      }
    }
    return true;
  }

  // The scroll whose content `root` is.
  private function scrollHolding(root: Node): Option<Scrolling> {
    for (const each of this.roots) {
      if (each.node == root) return each.scroll;
    }
    return Option.none;
  }

  private function nodeOf(view: ViewId): Option<Node> {
    for (const placed of this.placed) {
      if (placed.view.index == view.index) return Option.some(placed.node);
    }
    return Option.none;
  }

  // Frames are relative to the parent node, and every node with children has
  // a native view, so they apply directly. A new view under a root this pass
  // lays out later still reads 0,0 0x0 here, where the view starts, so it
  // waits for the frame layout gives it. Under an animation, a view that
  // moves goes there a step at each display tick, from where it shows now; a
  // view Show or Each added grows in from nothing where it goes (or from
  // what it replaces); any other new view shows where it goes at once.
  function applyFrames(inout this): void {
    let index: usize = 0;
    while (index < this.placed.length) {
      const frame = this.placed[index].node.frame();
      const target = this.placed[index].target;
      const first = target.width < 0;
      const unlaid = first && sameFrame(frame, Frame({ x: 0, y: 0, width: 0, height: 0 }));
      if (!unlaid && !sameFrame(frame, target)) {
        const view = this.placed[index].view;
        const shown = this.placed[index].applied;
        this.placed[index].target = frame;
        let thrown: f32 = 0;
        let animation = copy this.animation;
        match (this.placed[index].slide) {
          some(slide) => {
            let sliding = slide;
            thrown = slide.speed;
            sliding.speed = 0;   // only this once
            if (slide.held) animation = Option.none;
            else match (in this.animation) {
              some(running) => {}
              none => animation = Option.some(slide.how);
            }
          }
          none => {}
        }
        match (animation) {
          some(how) => {
            const opening = this.openingHeight(view);
            const comes = first && this.comesFrom(view, frame, how);
            if (!first) {
              this.move(view, shown, frame, how, false, false);
              let motions = this.motions;
              if (thrown != 0) motions.items[motions.items.length - 1].speed.x = thrown;
            }
            else if (opening >= 0 && !comes) {
              const closed = Frame({ x: frame.x, y: frame.y, width: frame.width, height: opening });
              this.seat(view, closed);
              this.placed[index].applied = closed;
              this.native.setClipped(view, true);
              this.move(view, closed, frame, how, false, true);
            } else if (!comes) {
              this.seat(view, frame);
              this.placed[index].applied = frame;
            }
          }
          none => {
            this.stop(view);
            this.seat(view, frame);
            this.placed[index].applied = frame;
          }
        }
      }
      index = index + 1;
    }
    this.steady();
    this.startTicking();
  }

  // Sends `view` from `origin` to `destination` over `how`, in place of where it was going.
  function move(inout this, view: ViewId, origin: Frame, destination: Frame, how: Animation, leaving: boolean, clipped: boolean): void {
    let motions = this.motions;
    let kept = Array<Motion>();
    let cut = clipped;
    let fade: Option<f32> = Option.none;
    let speed = still();
    let index: usize = 0;
    while (index < motions.items.length) {
      if (motions.items[index].view.index == view.index) {
        cut = cut || motions.items[index].clipped;
        speed = motions.items[index].going;
        fade = copy motions.items[index].fade;   // one that hasn't begun
      } else kept.push(copy motions.items[index]);
      index = index + 1;
    }
    kept.push(Motion({ view: view, origin: origin, destination: destination, animation: how, start: -1, leaving: leaving, clipped: cut, fade: fade, within: Option.none, speed: speed, going: still() }));
    motions.items = move kept;
  }

  // Ends `view`'s motion where it is, for a frame set at once.
  function stop(inout this, view: ViewId): void {
    let motions = this.motions;
    let kept = Array<Motion>();
    let index: usize = 0;
    while (index < motions.items.length) {
      if (motions.items[index].view.index != view.index) kept.push(copy motions.items[index]);
      else {
        if (motions.items[index].clipped) this.native.setClipped(view, false);
        this.fadeNow(in motions.items[index]);
      }
      index = index + 1;
    }
    motions.items = move kept;
  }

  function resizing(): boolean {
    match (in this.motions.window) {
      some(going) => return true;
      none => return false;
    }
  }

  function moving(): boolean {
    match (in this.motions.place) {
      some(going) => return true;
      none => return false;
    }
  }

  // Something is on its way.
  private function isGoing(): boolean {
    const motions = this.motions;
    return motions.items.length > 0 || motions.turnings.length > 0 || motions.scrolls.length > 0 || this.resizing() || this.moving();
  }

  private function isAnimating(): boolean {
    for (const drawing of this.drawings) {
      if (drawing.animating) return true;
    }
    return false;
  }

  function startTicking(inout this): void {
    let motions = this.motions;
    if (!motions.going && this.isGoing()) {
      if (this.native.canAnimate()) motions.going = true;
      else this.arriveAll();
    }
    if (motions.ticking || (!motions.going && !this.isAnimating())) return;
    motions.ticking = true;
    const link = weak this;
    this.native.startTicks(move (time: f64): boolean => {
      let going = false;
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => {
          let live = tree;
          going = live.frame(time);
        }
        failure(error) => {}
      }
      return going;
    });
  }

  // One display tick. False once nothing needs another.
  private function frame(inout this, time: f64): boolean {
    let motions = this.motions;
    if (motions.going) this.tick(time);
    let draws = false;
    for (const drawing of this.drawings) {
      if (!drawing.animating) continue;
      let own = drawing;
      if (own.since < 0) own.since = time;
      own.time.set(time - own.since);
      draws = true;
    }
    if (draws) {
      const settle = this.settle;
      settle();
    }
    motions.ticking = motions.going || this.isAnimating();
    return motions.ticking;
  }

  // The window and each moving view a step on. The window goes first: resizing
  // it lays the tree out again.
  function tick(inout this, time: f64): void {
    let motions = this.motions;
    // What starts while others move goes on from the last tick: turned back at
    // every frame, a view would stand still otherwise.
    const since = motions.last < 0 ? time : motions.last;
    motions.last = time;
    const scale = this.native.scale();
    const window = copy motions.window;
    match (window) {
      some(going) => {
        let step = going;
        if (step.start < 0) step.start = since;
        const origin = Frame({ x: 0, y: 0, width: step.origin.width, height: step.origin.height });
        const destination = Frame({ x: 0, y: 0, width: step.destination.width, height: step.destination.height });
        const now = along(step.animation, origin, destination, step.speed, time - step.start, scale);
        step.going = now.going;
        // Arrived, the window reports its size again: what it settled on.
        motions.window = now.done ? Option.none : Option.some(step);
        this.native.setContentSize(Size({ width: now.frame.width, height: now.frame.height }));
      }
      none => {}
    }
    const place = copy motions.place;
    match (place) {
      some(going) => {
        let step = going;
        if (step.start < 0) step.start = since;
        const origin = Frame({ x: step.origin.x, y: step.origin.y, width: 0, height: 0 });
        const destination = Frame({ x: step.destination.x, y: step.destination.y, width: 0, height: 0 });
        const now = along(step.animation, origin, destination, step.speed, time - step.start, scale);
        step.going = now.going;
        // Arrived, the window reports its position again: where it settled.
        motions.place = now.done ? Option.none : Option.some(step);
        this.native.setPosition(Position({ x: now.frame.x, y: now.frame.y }));
      }
      none => {}
    }
    let still = Array<Motion>();
    let gone = Array<ViewId>();
    let going = Array<Going>();
    let index: usize = 0;
    while (index < motions.items.length) {
      let motion = copy motions.items[index];
      if (motion.start < 0) motion.start = since;
      match (motion.fade) {
        some(opacity) => this.fade(motion.view, opacity, Option.some(plain(motion.animation)));
        none => {}
      }
      motion.fade = Option.none;
      const now = along(motion.animation, motion.origin, motion.destination, motion.speed, time - motion.start, scale);
      motion.going = now.going;
      // What shrinks out is gone once it's shut: a spring would open it again.
      const done = now.done || (motion.leaving && motion.clipped && now.frame.height <= 0);
      match (motion.within) {
        some(parent) => going.push(Going({ view: motion.view, parent: ViewId({ index: parent }), frame: now.frame }));
        none => {
          this.seat(motion.view, now.frame);
          this.showing(motion.view, now.frame);
        }
      }
      if (!done) still.push(motion);
      else if (motion.leaving) gone.push(motion.view);
      else if (motion.clipped) this.native.setClipped(motion.view, false);
      index = index + 1;
    }
    motions.items = move still;
    // Last, once what they're in is where this tick puts it.
    for (const left of going) {
      const holder = this.shownFrame(left.parent);
      this.seat(left.view, moved(left.frame, 0 - holder.x, 0 - holder.y));
    }
    for (const view of gone) {
      this.removeViews(view);
    }
    this.turn(time, since);
    this.glide(time, since);
    this.stack();
    if (this.isGoing()) return;
    motions.going = false;
    motions.last = -1;
  }

  // Each scale and turn, a step on.
  function turn(inout this, time: f64, since: f64): void {
    let motions = this.motions;
    let turning = Array<Turning>();
    for (const step of motions.turnings) {
      let next = step;
      if (next.start < 0) next.start = since;
      const swing = Swing.after(time - next.start, next.animation);
      const wide = next.origin.scale - next.destination.scale;
      const round = next.origin.degrees - next.destination.degrees;
      const across = next.origin.x - next.destination.x;
      const down = next.origin.y - next.destination.y;
      const left = Turn({ x: swing.away(across, next.speed.x), y: swing.away(down, next.speed.y), scale: swing.away(wide, next.speed.scale), degrees: swing.away(round, next.speed.degrees) });
      next.going = Turn({ x: swing.going(across, next.speed.x), y: swing.going(down, next.speed.y), scale: swing.going(wide, next.speed.scale), degrees: swing.going(round, next.speed.degrees) });
      const done = swing.due && rests(left.scale, next.going.scale, 0.001) && rests(left.degrees, next.going.degrees, 0.1) && rests(left.x, next.going.x, 0.1) && rests(left.y, next.going.y, 0.1);
      const before = next.now;
      next.now = done ? next.destination : Turn({ x: next.destination.x + left.x, y: next.destination.y + left.y, scale: next.destination.scale + left.scale, degrees: next.destination.degrees + left.degrees });
      this.draw(next.view, next.seat, before, next.now);
      if (!done) turning.push(next);
    }
    motions.turnings = move turning;
  }

  // Paints a container. Its scale and turn step to the box's, as frames do;
  // the rest changes the platform's way in the same time.
  function paint(inout this, view: ViewId, in box: Box, how: Option<Animation>, painted: Painted, seat: ViewId): void {
    this.native.setBox(view, in box, match (how) {
      some(animation) => Option.some(plain(animation));
      none => Option.none;
    });
    let shown = painted;
    const destination = Turn({ x: box.x, y: box.y, scale: box.scale, degrees: box.rotate });
    let origin = shown.turn;
    if (origin.x == destination.x && origin.y == destination.y && origin.scale == destination.scale && origin.degrees == destination.degrees) return;   // it's there, or on its way
    shown.turn = destination;
    let motions = this.motions;
    const pointer = motions.pointer;
    let speed = pointer < 0 ? Turn({ x: 0, y: 0, scale: 0, degrees: 0 }) : shown.thrown(pointer);
    let kept = Array<Turning>();
    for (const turning of motions.turnings) {
      if (turning.view.index != view.index) kept.push(turning);
      else {
        origin = turning.now;
        speed = turning.going;
      }
    }
    match (how) {
      some(animation) => kept.push(Turning({ view: view, seat: seat, origin: origin, destination: destination, animation: animation, start: -1, speed: speed, now: origin, going: speed }));
      none => {
        if (pointer >= 0) shown.follow(destination, pointer);
        this.draw(view, seat, origin, destination);
      }
    }
    motions.turnings = move kept;
  }

  // Shows a container at `next`, from `last`.
  private function draw(inout this, view: ViewId, seat: ViewId, last: Turn, next: Turn): void {
    if (last.scale != next.scale || last.degrees != next.degrees) this.native.setTurn(view, next.scale, next.degrees);
    if (last.x == next.x && last.y == next.y) return;
    let motions = this.motions;
    let shifts = Array<Shift>();
    for (const shift of motions.shifts) {
      if (shift.view.index != seat.index) shifts.push(shift);
    }
    const away = next.x != 0 || next.y != 0;
    if (away) shifts.push(Shift({ view: seat, x: next.x, y: next.y }));
    motions.shifts = move shifts;
    if (away != (last.x != 0 || last.y != 0)) motions.restack = true;
    const frame = this.shownFrame(seat);
    if (frame.width > 0 || frame.height > 0) this.seat(seat, frame);   // before its first, layout does
  }

  // Shows a view at `frame`, or as far from it as its box says.
  private function seat(view: ViewId, frame: Frame): void {
    for (const shift of this.motions.shifts) {
      if (shift.view.index == view.index) {
        const scale = this.native.scale();
        this.native.setFrame(view, moved(frame, pixel(shift.x, scale), pixel(shift.y, scale)));
        return;
      }
    }
    this.native.setFrame(view, frame);
  }

  // Puts each view off its place over the views beside it, and what it's in
  // over those beside that, as CSS does. An overlay keeps the order it's given.
  private function stack(inout this): void {
    let motions = this.motions;
    if (!motions.restack) return;
    motions.restack = false;
    let above = Array<ViewId>();
    for (const shift of motions.shifts) {
      for (const placed of this.placed) {
        if (placed.view.index == shift.view.index) this.rise(placed.node, placed.node.owner(), inout above);
      }
    }
    const before = copy motions.above;
    motions.above = copy above;
    for (const view of before) {
      if (holds(in above, view)) continue;
      let back: Option<Node> = Option.none;
      for (const placed of this.placed) {
        if (placed.view.index == view.index) back = Option.some(placed.node);
      }
      match (back) {
        some(node) => this.order(node);
        none => {}
      }
    }
    for (const view of above) {
      if (!holds(in before, view)) this.native.setOver(view, Option.none);
    }
  }

  // Puts the view of `node`, or those of what a fragment holds, where it's
  // written among the views beside it, which are in order: the platform draws
  // them as they were added. What's raised stays over them all.
  function order(node: Node): void {
    const motions = this.motions;
    const nodes = node.laidNodes();
    for (const laid of nodes) {
      match (this.viewOf(laid)) {
        some(view) => {
          if (motions.isRaised(view)) continue;
          match (this.viewBeside(laid, false)) {
            some(under) => this.native.setOver(view, Option.some(under));
            none => match (this.viewBeside(laid, true)) {
              some(over) => this.native.setUnder(view, over);
              none => {}
            }
          }
        }
        none => {}
      }
    }
  }

  // The nearest view written before `node`, or after it, that isn't raised.
  private function viewBeside(node: Node, after: boolean): Option<ViewId> {
    const motions = this.motions;
    let at = node.laidBeside(after);
    while (true) {
      match (at) {
        some(beside) => {
          match (this.viewOf(beside)) {
            some(view) => if (!motions.isRaised(view)) return Option.some(view);
            none => {}
          }
          at = beside.laidBeside(after);
        }
        none => return Option.none;
      }
    }
  }

  // Whether what was just added is over views it's written under, or over one
  // that's raised.
  private function isEarly(node: Node): boolean {
    const laid = node.laidNodes();
    if (laid.length == 0) return false;
    if (this.motions.above.length > 0) return true;
    return match (laid[laid.length - 1].laidBeside(true)) {
      some(next) => true;
      none => false;
    };
  }

  private function rise(node: Node, within: Option<Node>, inout above: Array<ViewId>): void {
    match (within) {
      some(parent) => {
        const beside = parent.laidChildren().length;
        if (beside > 1) {
          if (parent.style().stack == Direction.overlay) return;
          match (this.viewOf(node)) {
            some(view) => if (!holds(in above, view)) above.push(view);
            none => {}
          }
        }
        // What's in a Show or an Each, whose node has no view, is in its parent.
        this.rise(beside == 0 ? node : parent, parent.owner(), inout above);
      }
      none => {}
    }
  }

  internal function clock(): Motions {
    return this.motions;
  }

  // The window can't tick: every moving view arrives at once.
  function arriveAll(inout this): void {
    let motions = this.motions;
    let turned = Array<Turning>();
    for (const turning of motions.turnings) {
      let arriving = turning;
      arriving.start = 0;
      turned.push(arriving);
    }
    motions.turnings = move turned;
    let scrolled = Array<ScrollMotion>();
    for (const motion of motions.scrolls) {
      let arriving = copy motion;
      arriving.start = 0;
      scrolled.push(arriving);
    }
    motions.scrolls = move scrolled;
    let index: usize = 0;
    while (index < motions.items.length) {
      motions.items[index].start = 0;
      this.fadeNow(in motions.items[index]);
      motions.items[index].fade = Option.none;
      index = index + 1;
    }
    const window = copy motions.window;
    match (window) {
      some(going) => {
        let arriving = going;
        arriving.start = 0;
        motions.window = Option.some(arriving);
      }
      none => {}
    }
    const place = copy motions.place;
    match (place) {
      some(going) => {
        let arriving = going;
        arriving.start = 0;
        motions.place = Option.some(arriving);
      }
      none => {}
    }
    this.tick(1e9);
  }

  // Ends a fade that hasn't begun.
  function fadeNow(inout this, in motion: Motion): void {
    match (motion.fade) {
      some(opacity) => this.fade(motion.view, opacity, Option.none);
      none => {}
    }
  }

  // Shows `part` of the view's own opacity.
  private function fade(inout this, view: ViewId, part: f32, animation: Option<Animation>): void {
    let shows = part;
    for (const placed of this.placed) {
      if (placed.view.index == view.index && placed.opacity >= 0) shows = part * placed.opacity;
    }
    this.native.setOpacity(view, shows, animation);
  }

  function showing(inout this, view: ViewId, frame: Frame): void {
    let index: usize = 0;
    while (index < this.placed.length) {
      if (this.placed[index].view.index == view.index) this.placed[index].applied = frame;
      index = index + 1;
    }
  }

  function shownFrame(view: ViewId): Frame {
    let index: usize = 0;
    while (index < this.placed.length) {
      if (this.placed[index].view.index == view.index) return this.placed[index].applied;
      index = index + 1;
    }
    return Frame({ x: 0, y: 0, width: 0, height: 0 });
  }

  // What Show or Each adds grows in when this settle animates. In place of
  // `replacing`, if that is still shrinking out: it goes at once, and what
  // comes grows from its height now.
  function enters(inout this, in mounted: Mounted, replacing: Option<ViewId>, look: Option<Enter>): void {
    let height: f32 = 0;
    const slides = match (in look) {
      some(given) => true;
      none => false;
    };
    match (replacing) {
      some(old) => {
        if (!slides && this.isLeaving(old)) {
          height = this.shownFrame(old).height;
          this.removeViews(old);
        }
      }
      none => {}
    }
    const animation = copy this.animation;
    match (animation) {
      some(how) => match (mounted.view) {
        some(view) => this.entering.push(Entering({ view: view.index, height: height, look: copy look, parent: this.holderOf(mounted.fragment) }));
        none => {}
      }
      none => {}
    }
  }

  // A Loading's child, about to show in its fallback's place, comes in as what
  // Show adds does. It has had its frame all along, so it's seated as if new,
  // and starts as faint as it comes in before its layer shows.
  function entersLate(inout this, in mounted: Mounted, look: Enter): void {
    match (this.animation) {
      some(how) => {}
      none => return;
    }
    match (mounted.view) {
      some(view) => {
        this.fade(view, look.opacity, Option.none);
        let index: usize = 0;
        while (index < this.placed.length) {
          if (this.placed[index].view.index == view.index) this.placed[index].target = Frame({ x: -1, y: -1, width: -1, height: -1 });
          index = index + 1;
        }
      }
      none => {}
    }
    this.enters(in mounted, Option.none, Option.some(copy look));
  }

  // The height `view` grows in from, if it's entering; else -1.
  function openingHeight(view: ViewId): f32 {
    for (const entering of this.entering) {
      if (entering.view == view.index) return entering.height;
    }
    return -1;
  }

  // Whether `view` comes in from somewhere: then it's put there, on its way to `frame`.
  function comesFrom(inout this, view: ViewId, frame: Frame, how: Animation): boolean {
    let look: Option<Enter> = Option.none;
    let parent: usize = 0;
    for (const entering of this.entering) {
      if (entering.view == view.index) {
        look = copy entering.look;
        parent = entering.parent;
      }
    }
    match (look) {
      some(start) => {
        this.fade(view, start.opacity, Option.none);
        this.move(view, awayFrom(frame, in start), frame, how, false, false);
        this.carry(1, parent);
        return true;
      }
      none => return false;
    }
  }

  // The motion just added fades too, and doesn't follow the move its parent
  // makes, often because of it: a stack that grows for it, say.
  // shortcut: only its parent's move, not one further up; add those up when a view has to come in through two that fit it.
  function carry(inout this, shows: f32, parent: usize): void {
    let motions = this.motions;
    const last = motions.items.length - 1;
    motions.items[last].fade = Option.some(shows);
    motions.items[last].within = Option.some(parent);
  }

  // Takes the move this settle gives its parent off what comes in with it, so
  // it goes only where it was told. (What goes is held in place by tick: more
  // may move its parent until it's gone.)
  function steady(inout this): void {
    let motions = this.motions;
    let index: usize = 0;
    while (index < motions.items.length) {
      let motion = copy motions.items[index];
      match (motion.within) {
        some(parent) => if (!motion.leaving) {
          for (const held of motions.items) {
            if (held.view.index == parent && held.start < 0) motion.origin = moved(motion.origin, held.destination.x - held.origin.x, held.destination.y - held.origin.y);
          }
          this.seat(motion.view, motion.origin);
          this.showing(motion.view, motion.origin);
          motion.within = Option.none;
          motions.items[index] = motion;
        }
        none => {}
      }
      index = index + 1;
    }
  }

  // The view that lays out what `fragment` holds.
  function holderOf(fragment: Node): usize {
    let node = fragment;
    let searching = true;
    while (searching) {
      match (this.viewOf(node)) {
        some(view) => return view.index;
        none => {}
      }
      const owner = node.owner();
      match (owner) {
        some(parent) => node = parent;
        none => searching = false;
      }
    }
    return 0;
  }

  // Where `view` is, or is on its way to.
  function headedFor(view: ViewId): Frame {
    for (const motion of this.motions.items) {
      if (motion.view.index == view.index) return motion.destination;
    }
    return this.shownFrame(view);
  }

  function isLeaving(view: ViewId): boolean {
    for (const motion of this.motions.items) {
      if (motion.view.index == view.index && motion.leaving) return true;
    }
    return false;
  }

  // Like unmount, but under an animation what goes stays to shrink out where
  // it is while the views around it move into its place, then goes.
  function leave(inout this, in mounted: Mounted, look: Option<Enter>): void {
    const animation = copy this.animation;
    match (animation) {
      some(how) => match (mounted.view) {
        some(view) => {
          // What it holds goes with it, not ahead of it.
          this.keeping = true;
          mounted.owner.dispose();
          this.keeping = false;
          const node = mounted.node;
          let holder = mounted.fragment;
          const parent = this.holderOf(holder);
          holder.remove(node);
          const shown = this.shownFrame(view);
          match (in look) {
            some(gone) => {
              const beside = this.shownFrame(ViewId({ index: parent }));
              const settled = this.headedFor(ViewId({ index: parent }));
              const away = awayFrom(this.headedFor(view), in gone);
              this.move(view, moved(shown, beside.x, beside.y), moved(away, settled.x, settled.y), how, true, false);
              this.carry(gone.opacity, parent);
              return;
            }
            none => {}
          }
          this.native.setClipped(view, true);
          this.move(view, shown, Frame({ x: shown.x, y: shown.y, width: shown.width, height: 0 }), how, true, true);
          return;
        }
        none => {}
      }
      none => {}
    }
    this.unmount(in mounted);
  }

  function dispose(inout this): void {
    match (this.owner) {
      some(owner) => {
        owner.dispose();
      }
      none => {}
    }
    this.owner = Option.none;
    this.native.release();
  }

  // Sends each bridged page what its session queued. After a flush.
  function send(): void {
    this.native.sendPages();
  }

  function mountStack(inout this, in children: Array<View>, style: Option<@thread(main) () => Style throws NotReady>, box: Option<@thread(main) () => Box throws NotReady>, contextMenu: Option<@thread(main) () => Array<MenuItem>>, direction: Direction, parent: ViewId, label: Option<@thread(main) () => String throws NotReady> = Option.none, onKey: Option<@thread(main) (in press: KeyPress) => boolean> = Option.none, tooltip: Option<@thread(main) () => String throws NotReady> = Option.none, opacity: Option<@thread(main) () => f32 throws NotReady> = Option.none, intoView: Option<@thread(main) () => boolean throws NotReady> = Option.none): Node {
    const container = this.native.addContainer(parent);
    this.attachMenu(container, contextMenu);
    this.bindKeys(container, onKey);
    this.bindTooltip(container, tooltip);
    this.bindOpacity(container, opacity);
    match (box) {
      some(paint) => this.bindBox(container, paint);
      none => {}
    }
    let node = Node.container(Style({ stack: direction }));
    this.bindStyle(node, style);
    this.place(node, container);
    this.bindIntoView(node, intoView);
    const around = this.naming;
    match (label) {
      some(read) => this.naming = Option.some(read);
      none => {}
    }
    let index: usize = 0;
    while (index < children.length) {
      const child = children[index].mount(inout this, container);
      node.append(child);
      index = index + 1;
    }
    this.naming = around;
    return node;
  }

  // A leaf for `view`, laid out by `style`, or by `unset` without one.
  function leaf(inout this, view: ViewId, measure: Measure, style: Option<@thread(main) () => Style throws NotReady>, unset: Style = Style()): Node {
    const node = Node.leaf(unset, measure);
    this.bindStyle(node, style);
    this.place(node, view);
    return node;
  }

  // Lays the node out by each style. Until the first, when that waits on an
  // async value, by the one it was made with. A container's stack is its own.
  function bindStyle(inout this, node: Node, style: Option<@thread(main) () => Style throws NotReady>): void {
    match (style) {
      some(read) => this.bindProp(read, move (tree: WindowTree, given: Style): void => {
        let changed = node;
        const own = changed.style();
        changed.setStyle(Style({ ...given, stack: own.stack }));
      });
      none => {}
    }
  }

  // Sets the view's text to each value: a text's value or a button's title.
  // The node is remeasured when it changes.
  function bindText(inout this, view: ViewId, node: Node, value: @thread(main) () => String throws NotReady): void {
    this.bindProp(value, move (tree: WindowTree, text: String): void => {
      if (tree.native.setText(view, in text)) {
        let changed = node;
        changed.invalidate();
      }
    });
  }

  function bindEnabled(inout this, view: ViewId, enabled: @thread(main) () => boolean throws NotReady): void {
    this.bindProp(enabled, move (tree: WindowTree, on: boolean): void => tree.native.setEnabled(view, on));
  }

  // Gives the view keyboard focus while the signal is true, and takes it back
  // when it turns false. The window sets the signal when focus moves, so the
  // view with focus is the one whose signal holds true.
  function bindFocus(inout this, view: ViewId, focused: Option<Signal<boolean>>): void {
    match (focused) {
      some(signal) => {
        this.focusBindings.push(FocusBinding({ view: view, focused: signal }));
        const wanted = signal;
        this.bindProp(move () => wanted.get(), move (tree: WindowTree, want: boolean): void => {
          if (want != tree.native.isFocused(view)) tree.native.setFocus(view, want);
        });
      }
      none => {}
    }
  }

  // How wide the window draws a text.
  function measuring(): @thread(main) (in text: String, in font: Font) => TextMetrics {
    const link = weak this;
    return move (in text: String, in font: Font): TextMetrics => {
      match (attempt link.upgrade()) {
        success(tree) => return tree.native.measureText(in text, in font);
        failure(error) => return TextMetrics({ width: 0, fontBoundingBoxAscent: 0, fontBoundingBoxDescent: 0 });
      }
    };
  }

  // Shows what `draw` gives for a Canvas' size, and at every tick while
  // `animating` for the seconds since that began. Nothing for one without a
  // size. Until layout gives it one, an HTML canvas's.
  function bindPicture(inout this, view: ViewId, draw: @thread(main) (size: Size, time: f64, theme: Option<Theme>) => CanvasPicture throws NotReady, animating: Option<@thread(main) () => boolean throws NotReady>): void {
    const drawing = new Drawing({ view: view, size: this.rt.signal(Size({ width: 300, height: 150 })), time: this.rt.signal(0.0), animating: false, since: -1 });
    this.drawings.push(drawing);
    const size = drawing.size;
    const time = drawing.time;
    const themes = this.theming;
    this.bindProp(move (): Option<CanvasPicture> => {
      const room = size.get();
      const now = time.get();
      if (!(room.width > 0) || !(room.height > 0)) return Option.none;
      const theme = match (themes) {
        some(theming) => Option.some(theming.theme());
        none => Option<Theme>.none;
      };
      return Option.some(try draw(room, now, move theme));
    }, move (tree: WindowTree, drawn: Option<CanvasPicture>): void => {
      match (move drawn) {
        some(picture) => tree.native.setPicture(view, move picture);
        none => {}
      }
    });
    match (animating) {
      some(wanted) => this.bindProp(wanted, move (tree: WindowTree, on: boolean): void => {
        let own = drawing;
        if (on == own.animating) return;
        own.animating = on;
        own.since = -1;
        if (on) tree.startTicking();
        else own.time.set(0);
      });
      none => {}
    }
  }

  // Shows the signal's value in a text field.
  function bindField(inout this, view: ViewId, value: Signal<String>): void {
    this.bindProp(move () => value.get(), move (tree: WindowTree, text: String): void => tree.native.setFieldText(view, in text));
  }

  // Shows the signal's day in a date picker.
  function bindDate(inout this, view: ViewId, value: Signal<CalendarDate>): void {
    this.bindProp(move () => value.get(), move (tree: WindowTree, date: CalendarDate): void => tree.native.setDate(view, in date));
  }

  // Shows the signal's value in a toggle.
  function bindOn(inout this, view: ViewId, value: Signal<boolean>): void {
    this.bindProp(move () => value.get(), move (tree: WindowTree, checked: boolean): void => tree.native.setOn(view, checked));
  }

  // Whether what a disclosure opens is open.
  function bindExpanded(inout this, view: ViewId, expanded: @thread(main) () => boolean throws NotReady): void {
    this.bindProp(expanded, move (tree: WindowTree, open: boolean): void => tree.native.setOn(view, open));
  }

  // Shows each value in a slider or a progress.
  function bindValue(inout this, view: ViewId, value: @thread(main) () => f64 throws NotReady): void {
    this.bindProp(value, move (tree: WindowTree, shown: f64): void => tree.native.setValue(view, shown));
  }

  // A slider's or a stepper's range. A range that moves past the value clamps
  // it, so the signal holds what the control shows; the write lands in this
  // flush, and bindValue shows it.
  function bindRange(inout this, view: ViewId, min: @thread(main) () => f64 throws NotReady, max: @thread(main) () => f64 throws NotReady, value: Signal<f64>): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const low = try min();
      const high = try max();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => {
          tree.native.setRange(view, low, high);
          const held = value.peek();
          if (held > high) value.set(high);
          else if (held < low) value.set(low);
        }
        failure(error) => {}
      }
    });
  }

  function bindStep(inout this, view: ViewId, step: @thread(main) () => f64 throws NotReady): void {
    this.bindProp(step, move (tree: WindowTree, by: f64): void => tree.native.setStep(view, by));
  }

  // A text field's placeholder; it can change the field's measured size.
  function bindPlaceholder(inout this, view: ViewId, node: Node, placeholder: @thread(main) () => String throws NotReady): void {
    this.bindProp(placeholder, move (tree: WindowTree, value: String): void => {
      tree.native.setPlaceholder(view, in value);
      let changed = node;
      changed.invalidate();
    });
  }

  function bindTabLabel(inout this, tab: ViewId, label: @thread(main) () => String throws NotReady): void {
    this.bindProp(label, move (tree: WindowTree, value: String): void => tree.native.setTabLabel(tab, in value));
  }

  // A screen for `stack`, laid out at the size the platform gives it.
  function addStackScreen(inout this, stack: ViewId): ViewId {
    const arranges = weak this;
    return this.native.addStackScreen(stack, move (): void => arrangeTree(in arranges));
  }

  function bindStackTitle(inout this, screen: ViewId, title: @thread(main) () => String throws NotReady): void {
    this.bindProp(title, move (tree: WindowTree, value: String): void => tree.native.setStackTitle(screen, in value));
  }

  // The web site a page shows; `refused` with why when it isn't one.
  function bindSite(inout this, view: ViewId, url: @thread(main) () => String throws NotReady, bridged: boolean, refused: @thread(main) (in reason: String) => void): void {
    this.bindProp(url, move (tree: WindowTree, address: String): void => {
      const origin = originOf(in address);
      if (!origin.startsWith("http")) {
        console.error(`A WebView's url isn't a web address: ${address}`);
        refused("It isn't a web address.");
        return;
      }
      if (bridged && bridgeOrigin(in origin) == "") console.error(`${origin} gets no bridge: a page over http can be changed on its way here`);
      tree.native.showSite(view, in address);
    });
  }

  function bindPageZoom(inout this, view: ViewId, zoom: @thread(main) () => f64 throws NotReady): void {
    this.bindProp(zoom, move (tree: WindowTree, value: f64): void => tree.native.setPageZoom(view, value));
  }

  function bindPageMuted(inout this, view: ViewId, muted: @thread(main) () => boolean throws NotReady): void {
    this.bindProp(muted, move (tree: WindowTree, value: boolean): void => tree.native.setPageMuted(view, value));
  }

  // Shows each list of options in a choice, with the signal's selection;
  // new options remeasure it.
  function bindChoice(inout this, view: ViewId, node: Node, options: @thread(main) () => Array<String> throws NotReady, selection: Signal<usize>): void {
    this.bindProp(options, move (tree: WindowTree, list: Array<String>): void => {
      if (tree.native.setOptions(view, in list)) {
        let changed = node;
        changed.invalidate();
      }
      tree.native.setSelection(view, selection.get());
    });
  }

  // A control's enabled state and, when given, its size.
  function bindControl(inout this, view: ViewId, node: Node, enabled: @thread(main) () => boolean throws NotReady, size: Option<@thread(main) () => ControlSize throws NotReady>): void {
    this.bindEnabled(view, enabled);
    match (size) {
      some(read) => this.bindControlSize(view, node, read);
      none => {}
    }
  }

  // Paints a container with each box.
  // A container's first paint shows at once, as its first frame does.
  overload function bindBox(inout this, view: ViewId, box: @thread(main) () => Box throws NotReady): void {
    this.bindBox(view, box, view);
  }

  // `seat` is what the box's x and y move, when that isn't `view` itself.
  overload function bindBox(inout this, view: ViewId, box: @thread(main) () => Box throws NotReady, seat: ViewId): void {
    const painted = new Painted({ yet: false, turn: Turn({ x: 0, y: 0, scale: 1, degrees: 0 }), trail: Array<Stance>() });
    this.bindProp(this.themedBox(box), move (tree: WindowTree, paint: Box): void => {
      let marked = painted;
      let painting = tree;
      const animated = copy tree.animation;
      const how = match (animated) {
        some(running) => Option.some(running);
        none => copy paint.transition;
      };
      painting.paint(view, in paint, marked.yet ? how : Option.none, painted, seat);
      marked.yet = true;
    });
  }

  // Sets a text's font, or an image's symbol's, to each value; the node is
  // remeasured.
  function bindFont(inout this, view: ViewId, node: Node, font: @thread(main) () => Font throws NotReady): void {
    this.bindProp(font, move (tree: WindowTree, value: Font): void => {
      tree.native.setFont(view, in value);
      let changed = node;
      changed.invalidate();
    });
  }

  // Shows each source in an image; the node is remeasured.
  function bindImage(inout this, view: ViewId, node: Node, scaling: ImageScaling, source: @thread(main) () => ImageSource throws NotReady): void {
    this.bindProp(source, move (tree: WindowTree, value: ImageSource): void => {
      tree.native.setImage(view, in value);
      const isFile = match (in value) {
        file(path) => true;
        _ => false;
      };
      let changed = node;
      changed.keepShape(isFile && scaling != ImageScaling.none);   // an icon is as large as its font
      changed.invalidate();
    });
  }

  function bindTextColor(inout this, view: ViewId, color: @thread(main) () => Color throws NotReady): void {
    const kept = this.inRow;
    this.bindProp(this.themed(color, kept), move (tree: WindowTree, value: Color): void => tree.native.setTextColor(view, in value));
  }

  // A field without the platform's frame: how far in its text starts.
  function bindBare(inout this, view: ViewId, node: Node, padding: @thread(main) () => Insets throws NotReady): void {
    this.bindProp(padding, move (tree: WindowTree, value: Insets): void => {
      tree.native.setBare(view, in value);
      let changed = node;
      changed.invalidate();
    });
  }

  // A text without a color of its own: the platform's, or the theme's label.
  function bindLabelColor(inout this, view: ViewId): void {
    const themes = this.theming;
    match (themes) {
      some(theming) => this.bindTextColor(view, (): Color => Color.label);
      none => {}
    }
  }

  private function themedBox(box: @thread(main) () => Box throws NotReady): @thread(main) () => Box throws NotReady {
    match (this.theming) {
      some(theming) => return move (): Box => theming.box(try box());
      none => return box;
    }
  }

  // `color` as the theme has it. In a selectable List's row the label colors
  // stay the platform's: macOS turns only its own white on a selected row.
  // shortcut: a Show or Each in a row mounts its text later and takes the
  // theme's, ask each row's views where they are when that text reads badly.
  private function themed(color: @thread(main) () => Color throws NotReady, inRow: boolean): @thread(main) () => Color throws NotReady {
    match (this.theming) {
      some(theming) => return move (): Color => {
        const own = try color();
        return inRow && isLabel(in own) ? own : theming.color(in own);
      };
      none => return color;
    }
  }

  function bindTextAlign(inout this, view: ViewId, align: @thread(main) () => TextAlign throws NotReady): void {
    this.bindProp(align, move (tree: WindowTree, value: TextAlign): void => tree.native.setTextAlign(view, value));
  }

  function bindSelectable(inout this, view: ViewId, selectable: @thread(main) () => boolean throws NotReady): void {
    this.bindProp(selectable, move (tree: WindowTree, value: boolean): void => tree.native.setSelectable(view, value));
  }

  function runtime(): Runtime {
    return this.rt;
  }

  // What a screen reader calls the view.
  function bindLabel(inout this, view: ViewId, label: @thread(main) () => String throws NotReady): void {
    this.bindProp(label, move (tree: WindowTree, value: String): void => tree.native.setAccessibilityLabel(view, in value));
  }

  // The same for a control that shows no text of its own: its label, or the
  // one of the row it's in. An empty one is none.
  function bindName(inout this, view: ViewId, label: Option<@thread(main) () => String throws NotReady>): void {
    const around = this.naming;
    match (label) {
      some(read) => this.bindLabel(view, read);
      none => match (around) {
        some(read) => this.bindLabel(view, read);
        none => {}
      }
    }
  }

  function bindKeys(inout this, view: ViewId, onKey: Option<@thread(main) (in press: KeyPress) => boolean>): void {
    match (onKey) {
      some(pressed) => {
        const settle = this.settle;
        this.native.setKeyHandler(view, move (in press: KeyPress): boolean => {
          const from = began();
          const used = pressed(in press);
          handled("onKey", from);
          settle();
          return used;
        });
      }
      none => {}
    }
  }

  // Where a tree's row is, for a screen reader.
  function bindRowPlace(inout this, container: ViewId, place: @thread(main) () => TreePlace throws NotReady): void {
    this.bindProp(place, move (tree: WindowTree, now: TreePlace): void => tree.native.setRowPlace(container, in now));
  }

  function bindTooltip(inout this, view: ViewId, tooltip: Option<@thread(main) () => String throws NotReady>): void {
    match (tooltip) {
      some(read) => this.bindProp(read, move (tree: WindowTree, value: String): void => tree.native.setTooltip(view, in value));
      none => {}
    }
  }

  // How much of the view shows. The first is there at once; animate() fades in
  // those after it.
  function bindOpacity(inout this, view: ViewId, opacity: Option<@thread(main) () => f32 throws NotReady>): void {
    match (opacity) {
      some(read) => this.bindProp(read, move (tree: WindowTree, value: f32): void => {
        let fading = tree;
        let index: usize = 0;
        while (index < fading.placed.length) {
          if (fading.placed[index].view.index == view.index) {
            let how: Option<Animation> = Option.none;
            const running = copy fading.animation;
            match (running) {
              some(animation) => if (fading.placed[index].opacity >= 0) how = Option.some(plain(animation));
              none => {}
            }
            fading.placed[index].opacity = value;
            fading.native.setOpacity(view, value, how);
          }
          index = index + 1;
        }
      });
      none => {}
    }
  }

  // A line limit changes the text's measured size.
  function bindLines(inout this, view: ViewId, node: Node, lines: @thread(main) () => u32 throws NotReady): void {
    this.bindProp(lines, move (tree: WindowTree, value: u32): void => {
      tree.native.setLines(view, value);
      let changed = node;
      changed.invalidate();
    });
  }

  // A button's kind and size change its measured size.
  function bindButtonKind(inout this, view: ViewId, node: Node, kind: @thread(main) () => ButtonKind throws NotReady): void {
    this.bindProp(kind, move (tree: WindowTree, value: ButtonKind): void => {
      tree.native.setButtonKind(view, value);
      let changed = node;
      changed.invalidate();
    });
  }

  function bindControlSize(inout this, view: ViewId, node: Node, size: @thread(main) () => ControlSize throws NotReady): void {
    this.bindProp(size, move (tree: WindowTree, value: ControlSize): void => {
      tree.native.setControlSize(view, value);
      let changed = node;
      changed.invalidate();
    });
  }

  function bindTint(inout this, view: ViewId, color: @thread(main) () => Color throws NotReady): void {
    this.bindProp(this.themed(color, false), move (tree: WindowTree, value: Color): void => {
      const tint = Option.some(value);
      tree.native.setTint(view, in tint);
    });
  }

  // A slider, a segmented control or, when `kind` is primary, a button in the
  // theme's accent, on a platform whose controls don't take it by themselves.
  function bindAccent(inout this, view: ViewId, kind: @thread(main) () => ButtonKind throws NotReady): void {
    const themes = this.theming;
    match (themes) {
      some(theming) => {
        if (!theming.tints) return;
        this.bindProp(move (): Option<Color> => {
          const primary = isPrimary(try kind());
          const own = theming.theme();
          return primary ? own.accent : Option.none;
        }, move (tree: WindowTree, value: Option<Color>): void => tree.native.setTint(view, in value));
      }
      none => {}
    }
  }

  // One effect that hands each value `read` gives to `apply`, with this tree,
  // until the window goes.
  private function bindProp<T>(inout this, read: @thread(main) () => T throws NotReady, apply: @thread(main) (tree: WindowTree, value: T) => void): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = try read();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => apply(tree, value);
        failure(error) => {}
      }
    });
  }

  // An effect created with the window's, under its root owner. What it mounts
  // later has the label around it now.
  function addEffect(inout this, effect: @thread(main) () => void throws NotReady): void {
    const around = this.naming;
    match (in around) {
      none => this.effects.items.push(effect);
      some(label) => {
        const link = weak this;
        this.effects.items.push(move (): void => {
          const upgraded = attempt link.upgrade();
          match (upgraded) {
            success(live) => {
              let tree = live;
              const before = tree.naming;
              tree.naming = around;
              const ran = attempt effect();
              tree.naming = before;
              match (ran) {
                success => {}
                failure(error) => throw error;
              }
            }
            failure(error) => {}
          }
        });
      }
    }
  }

  // Mounts what `build` makes into `parent` while the window is open, at
  // `index` among `fragment`'s children. It builds and mounts untracked,
  // under an owner of its own: what it creates stops when it's unmounted, not
  // when the effect that mounts it re-runs. Its effects run at this flush.
  function mountLater(inout this, build: @thread(main) () => View, parent: ViewId, fragment: Node, index: usize): Mounted {
    return this.mountIn(Option<Boundary>.none, build, parent, fragment, index);
  }

  // Like mountLater, and an effect it makes whose read throws NotReady of
  // `boundary`'s kind reports to it (Runtime.boundaryRoot).
  function mountUnder(inout this, boundary: Boundary, build: @thread(main) () => View, parent: ViewId, fragment: Node, index: usize): Mounted {
    return this.mountIn(Option.some(boundary), build, parent, fragment, index);
  }

  private function mountIn(inout this, boundary: Option<Boundary>, build: @thread(main) () => View, parent: ViewId, fragment: Node, index: usize): Mounted {
    const outer = this.effects;
    const effects = new Effects({ items: Array<@thread(main) () => void throws NotReady>() });
    this.effects = effects;
    const built = new Built({ node: Node.fragment() });
    const self = this;
    const rt = this.rt;
    const body: @thread(main) () => void = move (): void => {
      let tree = self;
      const view = build();
      let into = built;
      into.node = view.mount(inout tree, parent);
      let next: usize = 0;
      while (next < effects.items.length) {
        rt.effect(effects.items[next]);
        next = next + 1;
      }
    };
    const owner = match (boundary) {
      some(under) => rt.boundaryRoot(under, body);
      none => rt.root(body);
    };
    this.effects = outer;
    const node = built.node;
    // A fragment that fills (a window's, a pane's or a scroll's content) is
    // never laid out itself, so what it shows takes its fill.
    const passed = fragment.style();
    let filled = node;
    filled.fill(passed.width, passed.height);
    let holder = fragment;
    holder.insert(node, index);
    if (this.isEarly(node)) this.order(node);
    return new Mounted({ node: node, fragment: fragment, view: this.viewOf(node), owner: owner });
  }

  // The native view `node` lays out; none for a node without one, like a
  // spacer's or a Show's.
  function viewOf(node: Node): Option<ViewId> {
    let top: Option<ViewId> = Option.none;
    let position: usize = 0;
    while (position < this.placed.length) {
      if (this.placed[position].node == node) top = Option.some(this.placed[position].view);
      position = position + 1;
    }
    return top;
  }

  // The view to point at for `node`: its own, or for a fragment its child's.
  function anchorOf(node: Node): Option<ViewId> {
    match (this.viewOf(node)) {
      some(view) => return Option.some(view);
      none => {}
    }
    for (const place of this.placed) {
      match (place.node.owner()) {
        some(owner) => {
          if (owner == node) return Option.some(place.view);
        }
        none => {}
      }
    }
    return Option.none;
  }

  // Stops what `mounted` runs, then takes it out of its fragment and its
  // native views out of the window.
  function unmount(inout this, in mounted: Mounted): void {
    mounted.owner.dispose();
    const node = mounted.node;
    let holder = mounted.fragment;
    holder.remove(node);
    match (mounted.view) {
      some(view) => this.removeViews(view);
      none => {}
    }
  }

  // A list's row or a tab's content: what `build` makes fills `container`, a
  // layout root of its own. Like mountLater's, its effects run at the next
  // flush.
  function mountRow(inout this, build: @thread(main) () => View, container: ViewId, fits: boolean = false): Mounted {
    const root = Node.container(Style({ stack: Direction.overlay, width: Length.grow(1), height: Length.grow(1) }));
    this.roots.push(LayoutRoot({ node: root, view: container, scroll: Option.none, fits: fits }));
    return this.mountLater(build, container, root, 0);
  }

  // The same for a table's cell, whose content fills its width and is in the
  // middle of its height.
  function mountCell(inout this, build: @thread(main) () => View, container: ViewId): Mounted {
    let root = Node.container(Style({ stack: Direction.overlay, width: Length.grow(1), height: Length.grow(1), alignY: Align.center }));
    let holder = Node.fragment();
    holder.fill(Length.grow(1), Length.fit);
    root.insert(holder, 0);
    this.roots.push(LayoutRoot({ node: root, view: container, scroll: Option.none, fits: false }));
    return this.mountLater(build, container, holder, 0);
  }

  // Stops what a row runs, then takes its container out of the window.
  function unmountRow(inout this, in mounted: Mounted, container: ViewId): void {
    mounted.owner.dispose();
    this.removeViews(container);
  }

  // Lays out the root whose view is `view`, after that view's size changed.
  function arrangeRoot(inout this, view: ViewId): void {
    let index: usize = 0;
    while (index < this.roots.length) {
      if (this.roots[index].view.index == view.index) {
        this.arrangeAt(index, this.native.scale());
        return;
      }
      index = index + 1;
    }
  }

  // Takes `view` out, unless it's in one that is on its way out.
  function removeViews(inout this, view: ViewId): void {
    if (!this.keeping) this.takeOut(view);
  }

  // Takes `view` and the views inside it out of the window, and out of what
  // arrange places and lays out.
  private function takeOut(inout this, view: ViewId): void {
    let removed = Set<usize>();
    const ids = this.native.removeView(view);
    for (const id of ids) {
      removed.add(id.index);
    }
    let placed = Array<Placed>();
    let index: usize = 0;
    while (index < this.placed.length) {
      if (!removed.has(this.placed[index].view.index)) placed.push(Placed({ node: this.placed[index].node, view: this.placed[index].view, target: this.placed[index].target, applied: this.placed[index].applied, slide: copy this.placed[index].slide, opacity: this.placed[index].opacity }));
      index = index + 1;
    }
    this.placed = move placed;
    let bindings = Array<FocusBinding>();
    index = 0;
    while (index < this.focusBindings.length) {
      if (!removed.has(this.focusBindings[index].view.index)) bindings.push(FocusBinding({ view: this.focusBindings[index].view, focused: this.focusBindings[index].focused }));
      index = index + 1;
    }
    this.focusBindings = move bindings;
    let drawings = Array<Drawing>();
    for (const drawing of this.drawings) {
      if (!removed.has(drawing.view.index)) drawings.push(drawing);
    }
    this.drawings = move drawings;
    let motions = this.motions;
    let moving = Array<Motion>();
    for (const motion of motions.items) {
      if (!removed.has(motion.view.index)) moving.push(copy motion);
    }
    motions.items = move moving;
    let turnings = Array<Turning>();
    for (const turning of motions.turnings) {
      if (!removed.has(turning.view.index)) turnings.push(turning);
    }
    motions.turnings = move turnings;
    let scrolls = Array<ScrollMotion>();
    for (const motion of motions.scrolls) {
      if (!removed.has(motion.scrolling.scroll.index)) scrolls.push(copy motion);
    }
    motions.scrolls = move scrolls;
    let shifts = Array<Shift>();
    for (const shift of motions.shifts) {
      if (!removed.has(shift.view.index)) shifts.push(shift);
    }
    motions.shifts = move shifts;
    let above = Array<ViewId>();
    for (const over of motions.above) {
      if (!removed.has(over.index)) above.push(over);
    }
    motions.above = move above;
    motions.restack = true;   // what held one may go back
    let roots = Array<LayoutRoot>();
    index = 0;
    while (index < this.roots.length) {
      if (!removed.has(this.roots[index].view.index)) roots.push(LayoutRoot({ node: this.roots[index].node, view: this.roots[index].view, scroll: this.roots[index].scroll, presented: this.roots[index].presented, fits: this.roots[index].fits }));
      index = index + 1;
    }
    this.roots = move roots;
  }

  // What `build` makes, in a popover against `anchor`, open once the window
  // shows. Its content is a layout root of its own, `width` wide and
  // `height` tall where given, else as big as the view's fit size. The user
  // closing it sets `shown` false.
  function openPopover(inout this, anchor: ViewId, edge: PopoverEdge, width: Option<f32>, height: Option<f32>, build: @thread(main) () => View, shown: Signal<boolean>): Presentation {
    const content = this.native.openPopover(anchor, edge, this.hides(shown));
    return this.present(content, width, height, build);
  }

  // What `build` makes, in a sheet over the window `over` is in, or over the
  // sheet it's in, open once that shows. Sized as a popover's content is.
  // Esc in it sets `shown` false.
  function openSheet(inout this, over: ViewId, width: Option<f32>, height: Option<f32>, build: @thread(main) () => View, shown: Signal<boolean>): Presentation {
    const content = this.native.openSheet(over, this.hides(shown));
    return this.present(content, width, height, build);
  }

  // Sets `shown` false and settles: the user closed what it shows.
  private function hides(shown: Signal<boolean>): @thread(main) () => void {
    const settle = this.settle;
    return move (): void => {
      shown.set(false);
      settle();
    };
  }

  // Mounts what `build` makes into `content`, a layout root of its own.
  private function present(inout this, content: ViewId, width: Option<f32>, height: Option<f32>, build: @thread(main) () => View): Presentation {
    const root = Node.container(Style({ stack: Direction.overlay, width: sized(width), height: sized(height) }));
    this.roots.push(LayoutRoot({ node: root, view: content, scroll: Option.none, presented: Option.some(new Presenting({ view: content, width: -1, height: -1 })) }));
    return new Presentation({ content: content, mounted: this.mountLater(build, content, root, 0) });
  }

  // Closes what `presentation` shows, stops what it runs, and takes its views
  // out of the window.
  function closePresented(inout this, in presentation: Presentation): void {
    presentation.mounted.owner.dispose();
    this.native.closePresented(presentation.content);
    this.takeOut(presentation.content);
  }

  // A pane `width` wide in `splitView`. It is its own layout root, and its
  // view fills it.
  function mountPane(inout this, in view: View, splitView: ViewId, width: f32): void {
    const arranges = weak this;
    const pane = this.native.addPane(splitView, width, move (): void => arrangeTree(in arranges));
    // Before the view mounts: a root inside it is laid out after this one.
    let root = Node.container(Style({ stack: Direction.overlay, width: Length.grow(1), height: Length.grow(1) }));
    this.roots.push(LayoutRoot({ node: root, view: pane, scroll: Option.none }));
    let top = view.mount(inout this, pane);
    top.fill(Length.grow(1), Length.grow(1), true);
    root.append(top);
  }

  // A scroll in `parent`, sized by `style`, and `content` in it. The content
  // is its own layout root: as wide as the scroll's visible area, or for one
  // that scrolls `across` as tall. A fit size that way fills it.
  function mountScroll(inout this, in content: View, across: boolean, end: boolean, style: Option<@thread(main) () => Style throws NotReady>, parent: ViewId, opacity: Option<@thread(main) () => f32 throws NotReady>): Node {
    const scroll = this.native.addScroll(parent, across);
    this.bindOpacity(scroll, opacity);
    const node = this.leaf(scroll, Measure.create((proposal: Proposal): Size => Size({ width: 0, height: 0 })), style, Style({ width: Length.grow(1), height: Length.grow(1) }));
    const document = this.native.addScrollContent(scroll);
    let root = Node.container(Style({ stack: Direction.column, width: Length.grow(1), height: across ? Length.grow(1) : Length.fit }));
    const scrolling = new Scrolling({ scroll: scroll, content: document, across: across, end: end, length: 0, width: -1, height: 0, visible: -1, laid: false });
    this.roots.push(LayoutRoot({ node: root, view: document, scroll: Option.some(scrolling) }));
    let top = content.mount(inout this, document);
    top.fill(Length.grow(1), across ? Length.grow(1) : Length.fit);
    root.append(top);
    return node;
  }

  // Brings `node` into view in the scrolls around it each time `wanted` turns
  // true, and if it is as the view mounts.
  function bindIntoView(inout this, node: Node, wanted: Option<@thread(main) () => boolean throws NotReady>): void {
    match (wanted) {
      some(read) => {
        const last = new Last({ on: false });
        this.bindProp(read, move (tree: WindowTree, on: boolean): void => {
          let was = last;
          if (on == was.on) return;   // something else it reads changed
          was.on = on;
          let asking = tree;
          let asked = Array<Node>();
          for (const other of asking.revealing) {
            if (other != node) asked.push(other);
          }
          if (on) asked.push(node);
          asking.revealing = move asked;
        });
      }
      none => {}
    }
  }

  function attachMenu(inout this, view: ViewId, items: Option<@thread(main) () => Array<MenuItem>>): void {
    match (items) {
      some(build) => {
        const settle = this.settle;
        const quit = this.quit;
        this.native.setContextMenu(view, build, settle, quit);
      }
      none => {}
    }
  }

  function place(inout this, node: Node, view: ViewId): void {
    const none = Frame({ x: -1, y: -1, width: -1, height: -1 });
    this.placed.push(Placed({ node: node, view: view, target: none, applied: none, slide: Option.none, opacity: -1 }));
  }

  // Has the view just placed go to each new frame as `how` says.
  function slide(inout this, how: Slide): void {
    this.placed[this.placed.length - 1].slide = Option.some(how);
  }

}

// A Loading whose child doesn't show yet: where it will, and the fallback that
// is there until then.
@thread(main)
class Wait {
  place: Node;
  stand: Node;
  child: Node;
}

@thread(main)
function trade(place: Node, gone: Node, child: Node): void {
  let into = place;
  into.remove(gone);
  into.append(child);
}

// Whether `node` is `root` or in it.
@thread(main)
function isWithin(node: Node, root: Node): boolean {
  let at = Option.some(node);
  while (true) {
    match (at) {
      some(here) => {
        if (here == root) return true;
        at = here.owner();
      }
      none => return false;
    }
  }
  return false;
}

// A presented root's length: the size asked for, else its content's.
function sized(length: Option<f32>): Length {
  match (length) {
    some(points) => return Length.fixed(points);
    none => return Length.fit;
  }
}

function headerStyle(room: Covered): Style {
  return Style({ stack: Direction.row, width: Length.grow(1), minHeight: room.height, padding: Insets({ left: room.left, right: room.right }), alignY: Align.center });
}

@thread(main)
function arrangeTree(in link: Weak<WindowTree>): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(tree) => {
      let live = tree;
      live.arrange();
    }
    failure(error) => {}
  }
}

// From `root` down, at each level the first child that reaches past `start`:
// the most specific view at the top of what's on screen, or at its left. Of
// views on top of one another, the last is what the user sees.
@thread(main)
function anchorChain(root: Node, start: f32, across: boolean): Array<Node> {
  let chain = Array<Node>(root);
  let node = root;
  let origin: f32 = 0;
  let deeper = true;
  while (deeper) {
    deeper = false;
    const children = node.laidChildren();
    const over = node.style().stack == Direction.overlay;
    let index: usize = 0;
    while (index < children.length && !deeper) {
      const child = children[over ? children.length - 1 - index : index];
      const frame = child.frame();
      const place = origin + (across ? frame.x : frame.y);
      if (place + (across ? frame.width : frame.height) > start) {
        node = child;
        chain.push(node);
        origin = place;
        deeper = true;
      }
      index = index + 1;
    }
  }
  return chain;
}

// Where the chain's last node starts in its root now; none once a layout has
// taken it out from under the one before it.
@thread(main)
function chainStart(in chain: Array<Node>, across: boolean): Option<f32> {
  if (chain.length < 2) return Option.none;
  let start: f32 = 0;
  let index: usize = 1;
  while (index < chain.length) {
    const children = chain[index - 1].laidChildren();
    let found = false;
    let child: usize = 0;
    while (child < children.length && !found) {
      found = children[child] == chain[index];
      child = child + 1;
    }
    if (!found) return Option.none;
    const frame = chain[index].frame();
    start = start + (across ? frame.x : frame.y);
    index = index + 1;
  }
  return Option.some(start);
}

// How far it can be scrolled.
@thread(main)
function farthest(scrolling: Scrolling): f32 {
  return scrolling.length > scrolling.visible ? scrolling.length - scrolling.visible : f32(0);
}

// The same place for a scroll, which the platform may keep on whole pixels.
function isNear(one: f32, other: f32): boolean {
  return one - other <= 0.5 && other - one <= 0.5;
}

// Untracked: a resize Zapp sets reports from inside the effect that set it.
@thread(main)
function report(in signal: Signal<boolean>, actual: boolean): boolean {
  if (signal.peek() == actual) return false;
  signal.set(actual);
  return true;
}

@thread(main)
function reportSize(in signal: Signal<Size>, actual: Size): boolean {
  if (sameSize(signal.peek(), actual)) return false;
  signal.set(actual);
  return true;
}

function sameSize(left: Size, right: Size): boolean {
  return left.width == right.width && left.height == right.height;
}

@thread(main)
function reportPosition(in signal: Signal<Position>, actual: Position): boolean {
  if (samePosition(signal.peek(), actual)) return false;
  signal.set(actual);
  return true;
}

function samePosition(left: Position, right: Position): boolean {
  return left.x == right.x && left.y == right.y;
}

// `size` no smaller than `min` and, where `max` is above 0, no larger.
internal function within(size: Size, min: Size, max: Size): Size {
  return Size({ width: limited(size.width, min.width, max.width), height: limited(size.height, min.height, max.height) });
}

function limited(value: f32, min: f32, max: f32): f32 {
  const capped = max > 0 && value > max ? max : value;
  return capped < min ? min : capped;
}

// Where a view of `frame` comes in from, or goes to, by `look`.
function awayFrom(frame: Frame, in look: Enter): Frame {
  let x = frame.x + look.x;
  let y = frame.y + look.y;
  match (look.edge) {
    some(past) => match (past) {
      top => y = y - frame.height;
      bottom => y = y + frame.height;
      leading => x = x - frame.width;
      trailing => x = x + frame.width;
    }
    none => {}
  }
  return Frame({ x: x, y: y, width: frame.width, height: frame.height });
}

function moved(frame: Frame, x: f32, y: f32): Frame {
  return Frame({ x: frame.x + x, y: frame.y + y, width: frame.width, height: frame.height });
}

// `progress` of the way from `origin` to `destination`, on whole pixels.
// As layout rounds.
function pixel(value: f32, scale: f32): f32 {
  return math.floor(value * scale + 0.5) / scale;
}

// Where something on its way is.
struct Along {
  frame: Frame;
  going: Frame;    // its speed, a second
  done: boolean;
}

// `elapsed` seconds after it left `origin` for `destination` at `speed`.
function along(how: Animation, origin: Frame, destination: Frame, speed: Frame, elapsed: f64, scale: f32): Along {
  const swing = Swing.after(elapsed, how);
  const apart = Frame({ x: origin.x - destination.x, y: origin.y - destination.y, width: origin.width - destination.width, height: origin.height - destination.height });
  const left = Frame({ x: swing.away(apart.x, speed.x), y: swing.away(apart.y, speed.y), width: swing.away(apart.width, speed.width), height: swing.away(apart.height, speed.height) });
  const going = Frame({ x: swing.going(apart.x, speed.x), y: swing.going(apart.y, speed.y), width: swing.going(apart.width, speed.width), height: swing.going(apart.height, speed.height) });
  if (swing.due && rests(left.x, going.x, 0.1) && rests(left.y, going.y, 0.1) && rests(left.width, going.width, 0.1) && rests(left.height, going.height, 0.1)) return Along({ frame: destination, going: still(), done: true });
  const width = pixel(destination.width + left.width, scale);
  const height = pixel(destination.height + left.height, scale);
  return Along({
    frame: Frame({ x: pixel(destination.x + left.x, scale), y: pixel(destination.y + left.y, scale), width: width > 0 ? width : 0, height: height > 0 ? height : 0 }),
    going: going,
    done: false,
  });
}

function still(): Frame {
  return Frame({ x: 0, y: 0, width: 0, height: 0 });
}

// Whether it's in its place, to `margin`, and too slow to leave it.
function rests(away: f32, going: f32, margin: f32): boolean {
  return away < margin && away > 0 - margin && going < margin * 10 && going > margin * -10;
}

function sameFrame(left: Frame, right: Frame): boolean {
  return left.x == right.x && left.y == right.y && left.width == right.width && left.height == right.height;
}

// What `tree`'s onCloseRequest answers, once it has: false keeps it open.
// While it runs, another ask answers false at once, so the window shows one
// sheet at a time. What it writes settles after the current event.
@thread(main)
export async function agreesToClose(tree: WindowTree): boolean {
  let live = tree;
  if (live.asking) return false;
  const request = copy live.closeRequest;
  match (request) {
    some(asks) => {
      live.asking = true;
      const agreed = await asks();
      live.asking = false;
      return agreed;
    }
    none => return true;
  }
}

function isLabel(in color: Color): boolean {
  match (in color) {
    label => return true;
    secondaryLabel => return true;
    tertiaryLabel => return true;
    _ => return false;
  }
}

function isPrimary(kind: ButtonKind): boolean {
  match (kind) {
    primary => return true;
    _ => return false;
  }
}
