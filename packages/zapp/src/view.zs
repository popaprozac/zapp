// The view DSL: what an app describes each window's content with. Each kind
// implements View (mount.zs) and mounts itself through the window's tree;
// zapp.zs exports them.

import { build } from "std/build";
import { Channel, OneshotSender } from "std/channel";
import { Map } from "std/collections";
import math from "std/math";
import { thread } from "std/thread";
import { Align, Insets, Length, Measure, Node, Proposal, Size, Stack as Direction, Style } from "layout";
import { BoundaryKind, NotReady, Runtime, Signal, Status } from "signals";
import { Attributes, withAttributes } from "./attributes.zs";
import { Bridge, BridgeSession, Caller, isEmpty } from "./bridge.zs";
import console from "./console.zs";
import { Animation, Border, Box, ButtonKind, CalendarDate, Color, ControlSize, Curve, Enter, Font, FontWeight, ImageScaling, ImageSource, Interaction, KeyPress, PageAction, PageFind, PageMatches, PageSpec, drawnScript, PointerStep, PopoverEdge, PressableRole, Rgb, RowChange, RowColumn, RowMove, RowSelection, RowSpan, ScriptAnswer, Shadow, SystemFont, TextAlign, TextStyle, TreePlace, ViewId, WebStorage } from "./host.zs";
import { Cookie, CookieAnswer, CookieError, CookieStep, refusedAddress, refusedCookie } from "./cookies.zs";
import { Searches, giveUp, search } from "./find.zs";
import { Key, MenuItem } from "./menu.zs";
import { Drag } from "./drag.zs";
import { mostSpeed } from "./motion.zs";
import { NavigationPolicy, NavigationRequest } from "./navigation.zs";
import { PageRequest, PageResponse } from "./requests.zs";
import { Mounted, Presentation, PressMenu, Slide, View, WindowTree } from "./mount.zs";
import { inkOn } from "./theme.zs";
import { Icon, Symbol } from "./icon.zs";
import { answered, began, handled } from "./trace.zs";

// Children left to right.
@thread(main)
export struct Row implements View {
  style?: @thread(main) () => Style throws NotReady;   // Zapp sets style.stack
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows, times its box's
  gap?: @thread(main) () => f32 throws NotReady;   // over the one in style
  padding?: @thread(main) () => Insets throws NotReady;   // over the one in style
  alignX?: @thread(main) () => Align throws NotReady;   // over the one in style
  alignY?: @thread(main) () => Align throws NotReady;   // over the one in style
  wrap?: @thread(main) () => boolean throws NotReady;   // over the one in style
  children: Array<View> = Array<View>();
  box?: @thread(main) () => Box throws NotReady;   // paint; layout stays in style
  label?: @thread(main) () => String throws NotReady;   // what a screen reader calls the controls in it without a label of their own
  contextMenu?: @thread(main) () => Array<MenuItem>;   // built each time it opens
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // a key pressed while the keyboard is in a view inside it; true: it goes no further
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  scrollIntoView?: @thread(main) () => boolean throws NotReady;   // as it turns true, the scrolls around it move to show it

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const style = withAttributes(this.style, Attributes({ width: this.width, height: this.height, gap: this.gap, padding: this.padding, alignX: this.alignX, alignY: this.alignY, wrap: this.wrap }));
    return tree.mountStack(in this.children, style, this.box, this.contextMenu, Direction.row, parent, this.label, this.onKey, this.tooltip, this.opacity, this.scrollIntoView);
  }
}

// Children top to bottom.
@thread(main)
export struct Column implements View {
  style?: @thread(main) () => Style throws NotReady;
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows, times its box's
  gap?: @thread(main) () => f32 throws NotReady;   // over the one in style
  padding?: @thread(main) () => Insets throws NotReady;   // over the one in style
  alignX?: @thread(main) () => Align throws NotReady;   // over the one in style
  alignY?: @thread(main) () => Align throws NotReady;   // over the one in style
  children: Array<View> = Array<View>();
  box?: @thread(main) () => Box throws NotReady;
  label?: @thread(main) () => String throws NotReady;   // what a screen reader calls the controls in it without a label of their own
  contextMenu?: @thread(main) () => Array<MenuItem>;
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // as a Row's
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  scrollIntoView?: @thread(main) () => boolean throws NotReady;   // as it turns true, the scrolls around it move to show it

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const style = withAttributes(this.style, Attributes({ width: this.width, height: this.height, gap: this.gap, padding: this.padding, alignX: this.alignX, alignY: this.alignY }));
    return tree.mountStack(in this.children, style, this.box, this.contextMenu, Direction.column, parent, this.label, this.onKey, this.tooltip, this.opacity, this.scrollIntoView);
  }
}

// Children on top of one another.
@thread(main)
export struct Overlay implements View {
  style?: @thread(main) () => Style throws NotReady;
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows, times its box's
  padding?: @thread(main) () => Insets throws NotReady;   // over the one in style
  alignX?: @thread(main) () => Align throws NotReady;   // over the one in style
  alignY?: @thread(main) () => Align throws NotReady;   // over the one in style
  children: Array<View> = Array<View>();
  box?: @thread(main) () => Box throws NotReady;
  contextMenu?: @thread(main) () => Array<MenuItem>;
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // as a Row's
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  scrollIntoView?: @thread(main) () => boolean throws NotReady;   // as it turns true, the scrolls around it move to show it

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const style = withAttributes(this.style, Attributes({ width: this.width, height: this.height, padding: this.padding, alignX: this.alignX, alignY: this.alignY }));
    return tree.mountStack(in this.children, style, this.box, this.contextMenu, Direction.overlay, parent, Option.none, this.onKey, this.tooltip, this.opacity, this.scrollIntoView);
  }
}

// Grows along its parent's stack; no native view.
@thread(main)
export struct Spacer implements View {
  function mount(inout tree: WindowTree, parent: ViewId): Node {
    return Node.leaf(Style({ width: Length.grow(1), height: Length.grow(1) }), measureNothing());
  }
}

// Its content, scrolled vertically when it's taller than the scroll. The
// content is as wide as the scroll's visible area and as tall as it needs. At
// its anchor edge the scroll stays there as the content or the window
// changes; scrolled away from it, the view at the top of what's on screen
// stays put. ScrollAnchor.bottom starts at the end and keeps the newest in
// view, as a chat does, and puts content shorter than the scroll at its
// bottom. It has no size of its own: its default style grows on both axes.
//
// ScrollAxis.horizontal scrolls sideways instead, with no scroll bar. Its
// content is as tall as the scroll, and as wide as it needs with nothing in it
// squeezed: a view that grows gives way down to its minWidth. ScrollAnchor.top
// is its left end there, and ScrollAnchor.bottom its right.
@thread(main)
export struct Scroll implements View {
  content: View;
  axis: ScrollAxis = ScrollAxis.vertical;
  anchor: ScrollAnchor = ScrollAnchor.top;
  style?: @thread(main) () => Style throws NotReady;   // unset: fills both ways
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const bottom = match (this.anchor) {
      top => false;
      bottom => true;
    };
    const across = match (this.axis) {
      vertical => false;
      horizontal => true;
    };
    return tree.mountScroll(in this.content, across, bottom, withAttributes(this.style, Attributes({ width: this.width, height: this.height }), fills()), parent, this.opacity);
  }
}

export enum ScrollAxis {
  vertical,
  horizontal,
}

export enum ScrollAnchor {
  top,
  bottom,
}

// What `child` makes, while `when` is true. It sits in the parent's stack as
// the parent's own child would, with its gaps and alignment, and adds no view
// of its own. Each time `when` turns true, `child` builds it anew; when it
// turns false, its views go and their effects stop. Under `animate`, it
// grows in and shrinks out before it goes.
@thread(main)
export struct Show implements View {
  when: @thread(main) () => boolean throws NotReady;
  enter?: Enter;
  child: @thread(main) () => View;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const look = copy this.enter;
    const fragment = Node.fragment();
    const showing = new Showing({ mounted: Option.none, left: Option.none });
    const link = weak tree;
    const when = this.when;
    const build = this.child;
    const holder = fragment;
    const shows = showing;
    tree.addEffect(move (): void => {
      const wanted = try when();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(live) => {
          let window = live;
          let state = shows;
          if (wanted && !state.shown()) {
            const mounted = window.mountLater(build, parent, holder, 0);
            window.enters(in mounted, copy state.left, copy look);
            state.mounted = Option.some(mounted);
            state.left = Option.none;
          } else if (!wanted) {
            state.leave(inout window, copy look);
          }
        }
        failure(error) => {}
      }
    });
    // Never re-runs: its cleanup runs when the views around it go.
    const rt = tree.runtime();
    const hides = weak tree;
    const hidden = showing;
    tree.addEffect(move (): void => {
      rt.onCleanup(move (): void => {
        const upgraded = attempt hides.upgrade();
        match (upgraded) {
          success(live) => {
            let window = live;
            let state = hidden;
            state.hide(inout window);
          }
          failure(error) => {}
        }
      });
    });
    return fragment;
  }
}

// A Show's child, while it's shown.
@thread(main)
class Showing {
  mounted: Option<Mounted>;
  left: Option<ViewId>;    // what shrinks out since it last hid, which a new child takes the place of

  function shown(): boolean {
    match (in this.mounted) {
      some(mounted) => return true;
      none => return false;
    }
  }

  function hide(inout this, inout tree: WindowTree): void {
    match (this.mounted) {
      some(mounted) => tree.unmount(in mounted);
      none => {}
    }
    this.mounted = Option.none;
  }

  // Under an animation, what it shows shrinks out before it goes.
  function leave(inout this, inout tree: WindowTree, look: Option<Enter>): void {
    let gone: Option<ViewId> = Option.none;
    match (this.mounted) {
      some(mounted) => {
        tree.leave(in mounted, copy look);
        gone = copy mounted.view;
      }
      none => {}
    }
    match (gone) {
      some(view) => this.left = Option.some(view);
      none => {}
    }
    this.mounted = Option.none;
  }
}

// What `build` makes for what `which` says, again each time that changes, in
// the parent's stack as Show's child is. The first mounts with the views around
// it, so the Tab key reaches it in its place.
// shortcut: on Windows and Linux one made later comes last in the Tab order,
// as Show's child does; let the backends add a view at an index when it matters.
@thread(main)
function mountEither(inout tree: WindowTree, parent: ViewId, which: @thread(main) () => boolean, build: @thread(main) (which: boolean) => View): Node {
  const fragment = Node.fragment();
  const start = which();
  const make = build;
  const first = tree.mountLater(move (): View => make(start), parent, fragment, 0);
  const showing = new Showing({ mounted: Option.some(first), left: Option.none });
  const last = new Chosen({ which: start });
  const link = weak tree;
  const holder = fragment;
  const shows = showing;
  tree.addEffect(move (): void => {
    const wanted = which();
    if (wanted == last.which) return;
    const upgraded = attempt link.upgrade();
    match (upgraded) {
      success(live) => {
        let window = live;
        let state = shows;
        let now = last;
        const again = build;
        now.which = wanted;
        state.hide(inout window);
        state.mounted = Option.some(window.mountLater(move (): View => again(wanted), parent, holder, 0));
      }
      failure(error) => {}
    }
  });
  hideWithParent(inout tree, showing);
  return fragment;
}

@thread(main)
class Chosen {
  which: boolean;
}

// Takes what `showing` shows away when the views around it go: an effect that
// never re-runs, for its cleanup.
@thread(main)
function hideWithParent(inout tree: WindowTree, showing: Showing): void {
  const rt = tree.runtime();
  const link = weak tree;
  tree.addEffect(move (): void => {
    rt.onCleanup(move (): void => {
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(live) => {
          let window = live;
          let state = showing;
          state.hide(inout window);
        }
        failure(error) => {}
      }
    });
  });
}

// `anchor` in place, and what `content` makes in a popover against it while
// `open` is true. The popover opens on `edge` once the window shows. It is
// as big as its content's fit size, or `width` and `height` where given.
// Each time it opens, `content` builds it anew; when it closes, its views go
// and their effects stop. A click outside it or Esc closes it and sets
// `open` false. An anchor that shows nothing, like a hidden Show, points it
// from the anchor's parent.
@thread(main)
export struct Popover implements View {
  anchor: View;
  content: @thread(main) () => View;
  open: Signal<boolean>;
  edge: PopoverEdge = PopoverEdge.bottom;
  width?: f32;
  height?: f32;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const node = this.anchor.mount(inout tree, parent);
    const pointed = node;
    presentPopover(inout tree, move (window: WindowTree): ViewId => window.anchorOf(pointed) ?? parent, this.edge, this.width, this.height, this.content, this.open);
    return node;
  }
}

// What `build` makes, in a popover against the view `anchor` finds as it opens,
// on `edge` while `shown` is true, as Popover says.
@thread(main)
internal function presentPopover(inout tree: WindowTree, anchor: @thread(main) (window: WindowTree) => ViewId, edge: PopoverEdge, width: Option<f32>, height: Option<f32>, build: @thread(main) () => View, shown: Signal<boolean>): void {
  const wanted = shown;
  const open: @thread(main) (window: WindowTree) => Presentation = move (window: WindowTree): Presentation => {
    let live = window;
    return live.openPopover(anchor(window), edge, width, height, build, wanted);
  };
  presentWhile(inout tree, shown, open);
}

// What `content` makes, in a sheet that slides down over the window while
// `open` is true. It adds nothing where it sits. Placed inside another
// sheet, it slides down over that sheet. It is as big as its content's fit
// size, or `width` and `height` where given. Each time it opens, `content`
// builds it anew; when it closes, or the views around it go, its views go
// and their effects stop. Esc closes it and sets `open` false; a button in
// it closes it by setting `open` false.
@thread(main)
export struct Sheet implements View {
  content: @thread(main) () => View;
  open: Signal<boolean>;
  width?: f32;
  height?: f32;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const shown = this.open;
    const build = this.content;
    const width = this.width;
    const height = this.height;
    const open: @thread(main) (window: WindowTree) => Presentation = move (window: WindowTree): Presentation => {
      let live = window;
      return live.openSheet(parent, width, height, build, shown);
    };
    presentWhile(inout tree, this.open, open);
    return Node.fragment();
  }
}

// Presents what `open` opens while `shown` is true, and closes it when
// `shown` turns false or the views around it go.
@thread(main)
function presentWhile(inout tree: WindowTree, shown: Signal<boolean>, open: @thread(main) (window: WindowTree) => Presentation): void {
  const opened = new Opened({ presentation: Option.none });
  const link = weak tree;
  const state = opened;
  tree.addEffect(move (): void => {
    const wanted = shown.get();
    const upgraded = attempt link.upgrade();
    match (upgraded) {
      success(live) => {
        let window = live;
        let current = state;
        if (wanted && !current.open()) {
          current.presentation = Option.some(open(live));
        } else if (!wanted) {
          current.close(inout window);
        }
      }
      failure(error) => {}
    }
  });
  // Never re-runs: its cleanup closes what's open when the views around it go.
  const rt = tree.runtime();
  const closes = weak tree;
  const closing = opened;
  tree.addEffect(move (): void => {
    rt.onCleanup(move (): void => {
      const upgraded = attempt closes.upgrade();
      match (upgraded) {
        success(live) => {
          let window = live;
          let current = closing;
          current.close(inout window);
        }
        failure(error) => {}
      }
    });
  });
}

// A popover's or a sheet's content, while it's open.
@thread(main)
class Opened {
  presentation: Option<Presentation>;

  function open(): boolean {
    match (in this.presentation) {
      some(presentation) => return true;
      none => return false;
    }
  }

  function close(inout this, inout tree: WindowTree): void {
    match (this.presentation) {
      some(presentation) => tree.closePresented(in presentation);
      none => {}
    }
    this.presentation = Option.none;
  }
}

// One of three views for an async value's status, like a match: `loading`
// until it's ready, then `ready`, and `failed` with the reason after a
// failure. Once ready, going back to loading keeps `ready` mounted; read
// isLoading() for a refresh indicator. Adds no view, like Show.
@thread(main)
export struct Async implements View {
  status: @thread(main) () => Status;
  loading: @thread(main) () => View;
  failed: @thread(main) (reason: String) => View;
  ready: @thread(main) () => View;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const fragment = Node.fragment();
    const showing = new Branch({ status: Status.loading, view: new Showing({ mounted: Option.none, left: Option.none }) });
    const link = weak tree;
    const status = this.status;
    const loading = this.loading;
    const failed = this.failed;
    const ready = this.ready;
    const holder = fragment;
    const branch = showing;
    tree.addEffect(move (): void => {
      const next = status();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(live) => {
          let window = live;
          let state = branch;
          if (!state.changesTo(in next)) return;
          let view = state.view;
          view.hide(inout window);
          match (in next) {
            loading => view.mounted = Option.some(window.mountLater(loading, parent, holder, 0));
            ready => view.mounted = Option.some(window.mountLater(ready, parent, holder, 0));
            failed(reason) => {
              const build = failed;
              const why = copy reason;
              view.mounted = Option.some(window.mountLater(move (): View => build(copy why), parent, holder, 0));
            }
          }
          state.status = next;
        }
        failure(error) => {}
      }
    });
    // Never re-runs: its cleanup runs when the views around it go.
    const rt = tree.runtime();
    const hides = weak tree;
    const hidden = showing;
    tree.addEffect(move (): void => {
      rt.onCleanup(move (): void => {
        const upgraded = attempt hides.upgrade();
        match (upgraded) {
          success(live) => {
            let window = live;
            let view = hidden.view;
            view.hide(inout window);
          }
          failure(error) => {}
        }
      });
    });
    return fragment;
  }
}

// Its child once what the child reads has loaded, and `fallback` until then,
// like Solid's <Loading>. The child is built at once, hidden: a read in it
// that waits for a value (`try x.get()` of an AsyncValue or AsyncMemo still
// loading) holds the fallback up. A read whose load failed doesn't; put an
// Errored around the Loading for that. With `until`, the child waits for that
// to be true too, for what isn't a read, such as a page. Only the first load
// waits: after it the child stays, and `pending`, if given, is true while a
// read in it waits again. Adds no view, like Show.
@thread(main)
export struct Loading implements View {
  child: @thread(main) () => View;
  fallback: @thread(main) () => View;
  until?: @thread(main) () => boolean;
  enter?: Enter;                         // how the child comes in, under animate(), as the fallback goes the same way over it; at once when unset
  pending?: Signal<boolean>;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const fragment = Node.fragment();
    const rt = tree.runtime();
    const boundary = rt.boundary(BoundaryKind.loading);
    const layer = tree.native.addLayer(parent);
    tree.native.setLayerHidden(layer, true);
    const inner = Node.fragment();
    const child = tree.mountUnder(boundary, this.child, layer, inner, 0);
    const state = new Waiting({ fallback: new Showing({ mounted: Option.none, left: Option.none }), shown: false, quiet: false });
    const looks = rt.signal<u64>(0);
    const link = weak tree;
    const fallback = this.fallback;
    const until = this.until;
    const look = copy this.enter;
    const pending = this.pending;
    const holder = fragment;
    const waiting = state;
    tree.addEffect(move (): void => {
      const met = match (until) {
        some(says) => says();
        none => true;
      };
      const loading = boundary.isLoading() || !(met || waiting.shown);
      const looked = looks.get();
      let now = waiting;
      if (now.shown) {
        match (in pending) {
          some(flag) => {
            if (flag.peek() != loading) flag.set(loading);
          }
          none => {}
        }
        return;
      }
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(live) => {
          let window = live;
          let shows = now.fallback;
          // The child fills what the Loading does, as its fallback will.
          const filled = holder.style();
          let first = child.node;
          first.fill(filled.width, filled.height);
          if (loading) {
            now.quiet = false;
            if (shows.shown()) return;
            const stands = window.mountLater(fallback, parent, holder, 0);
            window.wait(holder, stands.node, inner);
            shows.mounted = Option.some(stands);
            return;
          }
          // Nothing waits: look once more, after the effects this look's flush
          // made, since what the child mounts as it runs may wait too.
          if (!now.quiet) {
            now.quiet = true;
            looks.update((in count: u64): u64 => count + 1);
            return;
          }
          window.endWait(inner);
          const waited = shows.shown();
          match (in look) {
            some(goes) => shows.leave(inout window, Option.some(copy goes));
            none => shows.hide(inout window);
          }
          let into = holder;
          into.append(inner);
          window.order(inner);   // others may have come beside it since
          match (in look) {
            some(comes) => if (waited) window.entersLate(in child, copy comes);
            none => {}
          }
          window.native.setLayerHidden(layer, false);
          now.shown = true;
        }
        failure(error) => {}
      }
    });
    // Never re-runs: its cleanup runs when the views around it go.
    const hides = weak tree;
    const gone = state;
    tree.addEffect(move (): void => {
      rt.onCleanup(move (): void => {
        const upgraded = attempt hides.upgrade();
        match (upgraded) {
          success(live) => {
            let window = live;
            let shows = gone.fallback;
            window.endWait(inner);
            shows.hide(inout window);
            window.unmount(in child);
            window.removeViews(layer);
          }
          failure(error) => {}
        }
      });
    });
    return fragment;
  }
}

// A Loading's fallback, and whether its child shows yet.
@thread(main)
class Waiting {
  fallback: Showing;
  shown: boolean;   // its first load is over
  quiet: boolean;   // nothing waited at its last look, which it checks once more
}

// Its child, or `fallback` once a read in it fails, like Solid's <Errored>: a
// `try x.get()` of an AsyncValue or AsyncMemo whose load failed. `fallback`
// gets the first failed read's reason, and `retry`, which builds the child
// again: a value the child makes loads again, while one made outside it
// stays failed until the app loads it again. A read that waits for a value
// doesn't count; put a Loading inside for that. Adds no view, like Show.
@thread(main)
export struct Errored implements View {
  child: @thread(main) () => View;
  fallback: @thread(main) (reason: String, retry: @thread(main) () => void) => View;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const fragment = Node.fragment();
    const rt = tree.runtime();
    const boundary = rt.boundary(BoundaryKind.failed);
    const retries = rt.signal<u64>(0);
    const first = tree.mountUnder(boundary, this.child, parent, fragment, 0);
    const state = new Failing({ view: new Showing({ mounted: Option.some(first), left: Option.none }), failed: false, tries: 0 });
    const link = weak tree;
    const child = this.child;
    const fallback = this.fallback;
    const holder = fragment;
    const failing = state;
    const retry: @thread(main) () => void = move (): void => retries.update((in count: u64): u64 => count + 1);
    tree.addEffect(move (): void => {
      const reason = boundary.failure();
      const tries = retries.get();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(live) => {
          let window = live;
          let now = failing;
          let shows = now.view;
          if (tries != now.tries) {
            now.tries = tries;
            if (!now.failed) return;
            shows.hide(inout window);
            shows.mounted = Option.some(window.mountUnder(boundary, child, parent, holder, 0));
            now.failed = false;
            return;
          }
          if (now.failed) return;
          match (reason) {
            some(why) => {
              shows.hide(inout window);
              const build = fallback;
              const again = retry;
              shows.mounted = Option.some(window.mountLater(move (): View => build(copy why, again), parent, holder, 0));
              now.failed = true;
            }
            none => {}
          }
        }
        failure(error) => {}
      }
    });
    // Never re-runs: its cleanup runs when the views around it go.
    const hides = weak tree;
    const gone = state;
    tree.addEffect(move (): void => {
      rt.onCleanup(move (): void => {
        const upgraded = attempt hides.upgrade();
        match (upgraded) {
          success(live) => {
            let window = live;
            let shows = gone.view;
            shows.hide(inout window);
          }
          failure(error) => {}
        }
      });
    });
    return fragment;
  }
}

// What an Errored shows, and the retries it has acted on.
@thread(main)
class Failing {
  view: Showing;
  failed: boolean;
  tries: u64;
}

// An Async's view, and the status it's for.
@thread(main)
class Branch {
  status: Status;
  view: Showing;

  // Whether `next` mounts a different view. Loading after ready keeps ready;
  // a new failure reason rebuilds failed.
  function changesTo(in next: Status): boolean {
    if (!this.view.shown()) return true;
    const shown = copy this.status;
    match (shown) {
      loading => match (in next) {
        loading => return false;
        ready => return true;
        failed(_) => return true;
      }
      ready => match (in next) {
        loading => return false;
        ready => return false;
        failed(_) => return true;
      }
      failed(was) => match (in next) {
        loading => return true;
        ready => return true;
        failed(now) => return was != now;
      }
    }
  }
}

// One child per item, in the items' order, each in the parent's stack as
// Show's child is. `view` builds the child for each new key; the child stays
// while its key does, and `item()` reads its item's latest value. When a key
// goes, its child's views go and their effects stop. A repeated key gets a
// child of its own. Under `animate`, a new child grows in and a gone one
// shrinks out, as Show's does; a key that comes back while its old child
// shrinks out takes that child's place.
@thread(main)
export struct Each<T> implements View {
  items: @thread(main) () => Array<T> throws NotReady;
  key: @thread(main) (in item: T) => String;
  enter?: Enter;
  view: @thread(main) (item: @thread(main) () => T) => View;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const look = copy this.enter;
    const fragment = Node.fragment();
    const listing = new Listing<T>({ entries: Array<Entry<T>>(), left: Array<Left>() });
    const link = weak tree;
    const items = this.items;
    const key = this.key;
    const build = this.view;
    const rt = tree.runtime();
    const holder = fragment;
    const lists = listing;
    tree.addEffect(move (): void => {
      const all = try items();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(live) => {
          let window = live;
          let state = lists;
          state.reconcile(inout window, rt, in all, key, build, copy look, parent, holder);
        }
        failure(error) => {}
      }
    });
    // Never re-runs: its cleanup runs when the views around it go.
    const clears = weak tree;
    const cleared = listing;
    tree.addEffect(move (): void => {
      rt.onCleanup(move (): void => {
        const upgraded = attempt clears.upgrade();
        match (upgraded) {
          success(live) => {
            let window = live;
            let state = cleared;
            state.clear(inout window);
          }
          failure(error) => {}
        }
      });
    });
    return fragment;
  }
}

// An Each's children, in order.
@thread(main)
class Listing<T> {
  entries: Array<Entry<T>>;
  left: Array<Left>;   // gone keys' views, which may still shrink out

  // Keeps each key's child that stays, moved to its item's place and given
  // its item; builds a child for each new key; takes out the rest.
  // shortcut: matching scans the old entries per item, and a kept child's item is set even when equal, so its reads re-run; key by a map and take an equals when lists run to thousands.
  function reconcile(inout this, inout tree: WindowTree, rt: Runtime, in all: Array<T>, key: @thread(main) (in item: T) => String, build: @thread(main) (item: @thread(main) () => T) => View, look: Option<Enter>, parent: ViewId, fragment: Node): void {
    const old = this.entries.length;
    let claimed = Array<boolean>();
    let index: usize = 0;
    while (index < old) {
      claimed.push(false);
      index = index + 1;
    }
    let names = Array<String>();
    let matches = Array<usize>();   // by item: its entry, or `old` for a new key
    index = 0;
    while (index < all.length) {
      const name = key(in all[index]);
      let found = old;
      let entry: usize = 0;
      while (entry < old && found == old) {
        if (!claimed[entry] && this.entries[entry].key == name) {
          claimed[entry] = true;
          found = entry;
        }
        entry = entry + 1;
      }
      names.push(name);
      matches.push(found);
      index = index + 1;
    }
    let left = Array<Left>();
    for (const gone of this.left) {
      if (tree.isLeaving(gone.view)) left.push(Left({ key: copy gone.key, view: gone.view }));
    }
    index = 0;
    while (index < old) {
      if (!claimed[index]) {
        const gone = this.entries[index].mounted;
        tree.leave(in gone, copy look);
        match (gone.view) {
          some(view) => left.push(Left({ key: copy this.entries[index].key, view: view }));
          none => {}
        }
      }
      index = index + 1;
    }
    let next = Array<Entry<T>>();
    let reached: usize = 0;   // past the last of the old entries that stayed in order
    index = 0;
    while (index < all.length) {
      if (matches[index] == old) {
        const item = rt.signal<T>(copy all[index]);
        const reads = item;
        const mounted = tree.mountLater(move (): View => build(move (): T => reads.get()), parent, fragment, index);
        // A key that comes back while its old child shrinks out takes that child's place.
        let replacing: Option<ViewId> = Option.none;
        let rest = Array<Left>();
        for (const gone of left) {
          let taken = false;
          match (in replacing) {
            some(view) => taken = true;
            none => {}
          }
          if (!taken && gone.key == names[index]) replacing = Option.some(gone.view);
          else rest.push(Left({ key: copy gone.key, view: gone.view }));
        }
        left = move rest;
        tree.enters(in mounted, replacing, copy look);
        next.push(new Entry<T>({ key: copy names[index], item: item, mounted: mounted }));
      } else {
        const entry = this.entries[matches[index]];
        entry.item.set(copy all[index]);
        let holder = fragment;
        holder.insert(entry.mounted.node, index);
        // shortcut: one that moves to the front has the platform reorder all it passes; move the fewest once long lists do that.
        if (matches[index] < reached) tree.order(entry.mounted.node);
        else reached = matches[index] + 1;
        next.push(entry);
      }
      index = index + 1;
    }
    this.entries = move next;
    this.left = move left;
  }

  function clear(inout this, inout tree: WindowTree): void {
    for (const entry of this.entries) {
      const mounted = entry.mounted;
      tree.unmount(in mounted);
    }
    this.entries = Array<Entry<T>>();
    this.left = Array<Left>();
  }
}

// A gone key and its view.
@thread(main)
struct Left {
  key: String;
  view: ViewId;
}

// One of an Each's children: its key, its item, and what it mounted.
@thread(main)
class Entry<T> {
  key: String;
  item: Signal<T>;
  mounted: Mounted;
}

// A list that scrolls, one row per item, made only while the row is on
// screen: for long lists, where an Each in a Scroll makes every row. `row`
// builds each; `item()` reads its item's latest value, and the row stays
// while its key does and it's on screen. A repeated key's items each get a
// row; selecting the key selects the first. A key leaves the selection when
// its item leaves the list.
@thread(main)
export struct List<T> implements View {
  items: @thread(main) () => Array<T> throws NotReady;
  key: @thread(main) (in item: T) => String;
  row: @thread(main) (item: @thread(main) () => T) => View;
  // The title over an item and those after it that say the same; "" for none.
  // In a tree, of the items at its top.
  section?: @thread(main) (in item: T) => String;
  // Makes it a tree: the items under this one. A row with any has an arrow that
  // opens and closes it, as Right and Left do for the selected one.
  childrenOf?: @thread(main) (in item: T) => Array<T> throws NotReady;
  // Whether an item's row has that arrow. Then childrenOf runs for the open rows
  // only; unset, it runs for every row.
  hasChildren?: @thread(main) (in item: T) => boolean throws NotReady;
  open?: Signal<Array<String>>;                 // two-way: the keys of the open rows; unset: all start closed
  rowHeight?: f32;                              // every row's; unset: each is as tall as its content
  selection?: Signal<Option<String>>;           // the key of the row the user selected; the list scrolls to another the app sets
  selections?: Signal<Array<String>>;           // in place of `selection`, for any number of rows: their keys, from the first row to the last
  onOpen?: @thread(main) (in key: String) => void;   // the user double-clicked a row, or pressed Return on it
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // a key pressed while the keyboard is in the list, before it uses the key: Delete for the selected rows; true: it goes no further
  focused?: Signal<boolean>;   // two-way, as a TextField's
  // The user dragged the row at `index` to a new place: set items so that
  // item is at `to`. Unset, rows don't drag, nor do they with section or
  // childrenOf.
  // shortcut: rows drag one at a time, not while several are selected; give it all their indexes once an app moves several.
  onMove?: @thread(main) (index: usize, to: usize) => void;
  style?: @thread(main) () => Style throws NotReady;   // unset: fills both ways
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const row = this.row;
    const rows = Rows<T>({
      items: this.items,
      key: this.key,
      cell: move (item: @thread(main) () => T, column: usize): View => row(item),
      section: this.section,
      childrenOf: this.childrenOf,
      hasChildren: this.hasChildren,
      open: this.open,
      columns: Array<RowColumn>(),
      pressed: (column: usize): void => {},
      height: this.rowHeight ?? 0,
      selection: this.selection,
      selections: this.selections,
      onOpen: this.onOpen,
      onKey: this.onKey,
      focused: this.focused,
      onMove: this.onMove,
      style: withAttributes(this.style, Attributes({ width: this.width, height: this.height }), fills()),
      opacity: this.opacity,
    });
    const { node } = rows.mount(inout tree, parent);
    return node;
  }
}

// The column a Table's rows are in the order of.
export struct TableSort {
  column: String;                // its name
  descending: boolean = false;
}

// A column of a Table: `text` is what it says about an item, or `cell` builds
// a view for it, as a List's row does.
@thread(main)
export struct TableColumn<T> {
  name: String;                  // what a TableSort calls it
  title: @thread(main) () => String throws NotReady;
  width?: f32;                   // unset: an equal share of what the others leave; the user can drag any column's edge
  sortable: boolean = false;     // a click on its title sets the Table's sort, if it has one
  text?: @thread(main) (in item: T) => String;   // on one line, cut off with an ellipsis
  cell?: @thread(main) (item: @thread(main) () => T) => View;   // in place of text
}

// Rows with columns, under a header with their titles: the platform's table,
// or on Windows, which has none, its list with a header by Zapp. Rows come and
// go as a List's do.
@thread(main)
export struct Table<T> implements View {
  items: @thread(main) () => Array<T> throws NotReady;   // in the order they show: sort them by `sort`
  key: @thread(main) (in item: T) => String;
  columns: Array<TableColumn<T>>;
  sort?: Signal<Option<TableSort>>;             // a click on a sortable column's title sets it, or turns it around
  rowHeight?: f32;                              // every row's; unset: the platform's, for a line of text
  selection?: Signal<Option<String>>;           // these five as a List's
  selections?: Signal<Array<String>>;
  onOpen?: @thread(main) (in key: String) => void;
  onKey?: @thread(main) (in press: KeyPress) => boolean;
  focused?: Signal<boolean>;
  style?: @thread(main) () => Style throws NotReady;   // unset: fills both ways
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    let specs = Array<RowColumn>();
    let names = Array<String>();
    const sorts = match (this.sort) {
      some(order) => true;
      none => false;
    };
    for (const column of this.columns) {
      specs.push(RowColumn({ width: column.width ?? 0, sortable: sorts && column.sortable }));
      names.push(copy column.name);
    }
    const columns = copy this.columns;
    const sort = this.sort;
    const settle = tree.settle;
    const pressed = copy names;
    const rows = Rows<T>({
      items: this.items,
      key: this.key,
      cell: move (item: @thread(main) () => T, column: usize): View => cellOf<T>(in columns[column], item),
      section: Option.none,
      childrenOf: Option.none,
      hasChildren: Option.none,
      open: Option.none,
      columns: specs,
      pressed: move (column: usize): void => {
        match (in sort) {
          some(order) => {
            order.set(Option.some(turned(order.peek(), in pressed[column])));
            settle();
          }
          none => {}
        }
      },
      height: this.rowHeight ?? 0,
      selection: this.selection,
      selections: this.selections,
      onOpen: this.onOpen,
      onKey: this.onKey,
      focused: this.focused,
      onMove: Option.none,
      style: withAttributes(this.style, Attributes({ width: this.width, height: this.height }), fills()),
      opacity: this.opacity,
    });
    const { node, list } = rows.mount(inout tree, parent);
    let index: usize = 0;
    for (const column of this.columns) {
      const at = index;
      const title = column.title;
      const says = weak tree;
      tree.addEffect(move (): void => {
        const now = try title();
        const upgraded = attempt says.upgrade();
        match (upgraded) {
          success(live) => live.native.setColumnTitle(list, at, in now);
          failure(error) => {}
        }
      });
      index = index + 1;
    }
    match (this.sort) {
      some(order) => {
        const marks = weak tree;
        tree.addEffect(move (): void => {
          const now = order.get();
          const upgraded = attempt marks.upgrade();
          match (upgraded) {
            success(live) => match (now) {
              some(sorted) => live.native.setSorted(list, placeOf(in names, in sorted.column), sorted.descending);
              none => live.native.setSorted(list, Option.none, false);
            }
            failure(error) => {}
          }
        });
      }
      none => {}
    }
    return node;
  }
}

// The order after a click on column `name`'s title.
function turned(order: Option<TableSort>, in name: String): TableSort {
  const again = match (in order) {
    some(now) => now.column == name && !now.descending;
    none => false;
  };
  return TableSort({ column: copy name, descending: again });
}

function placeOf(in names: Array<String>, in name: String): Option<usize> {
  let index: usize = 0;
  while (index < names.length) {
    if (names[index] == name) return Option.some(index);
    index = index + 1;
  }
  return Option.none;
}

@thread(main)
function cellOf<T>(in column: TableColumn<T>, item: @thread(main) () => T): View {
  match (column.cell) {
    some(build) => return build(item);
    none => {}
  }
  const says = column.text;
  return Text({
    value: move (): String => {
      match (in says) {
        some(text) => {
          const now = item();
          return text(in now);
        }
        none => return "";
      }
    },
    lines: (): u32 => 1,
  });
}

// What a List and a Table are made of: a native list, and the views in the rows
// it has on screen.
@thread(main)
struct Rows<T> {
  items: @thread(main) () => Array<T> throws NotReady;
  key: @thread(main) (in item: T) => String;
  cell: @thread(main) (item: @thread(main) () => T, column: usize) => View;
  section: Option<@thread(main) (in item: T) => String>;
  childrenOf: Option<@thread(main) (in item: T) => Array<T> throws NotReady>;
  hasChildren: Option<@thread(main) (in item: T) => boolean throws NotReady>;
  open: Option<Signal<Array<String>>>;
  columns: Array<RowColumn>;   // none: a list, whose `cell` is all of a row
  pressed: @thread(main) (column: usize) => void;
  height: f32;                 // 0: see NativeWindow.addList
  selection: Option<Signal<Option<String>>>;
  selections: Option<Signal<Array<String>>>;
  onOpen: Option<@thread(main) (in key: String) => void>;
  onKey: Option<@thread(main) (in press: KeyPress) => boolean>;
  focused: Option<Signal<boolean>>;
  onMove: Option<@thread(main) (index: usize, to: usize) => void>;
  style: Option<@thread(main) () => Style throws NotReady>;
  opacity: Option<@thread(main) () => f32 throws NotReady>;

  function mount(inout tree: WindowTree, parent: ViewId): MountedRows {
    const settle = tree.settle;
    const titled = match (in this.section) {
      some(says) => true;
      none => false;
    };
    const nested = match (in this.childrenOf) {
      some(under) => true;
      none => false;
    };
    let moved: Option<@thread(main) (index: usize, to: usize) => void> = Option.none;
    match (this.onMove) {
      some(run) => if (!titled && !nested) {
        const settles = settle;
        moved = Option.some(move (index: usize, to: usize): void => {
          run(index, to);
          settles();
        });
      }
      none => {}
    }
    const selected = new SelectedKeys({ one: this.selection, several: this.selections, known: Array<String>() });
    const selects = selected.kind();
    const selectable = selects != RowSelection.none;
    const height = this.height;
    const table = this.columns.length > 0;
    const rt = tree.runtime();
    const open = this.open ?? rt.signal<Array<String>>(Array<String>());
    const rows = new ListRows<T>({
      build: this.cell,
      selectable: selectable,
      fits: height == 0,
      table: table,
      titled: titled,
      nested: nested,
      open: open,
      settle: settle,
      list: ViewId({ index: 0 }),
      items: Array<T>(),
      names: Array<String>(),
      places: Array<RowPlace>(),
      keys: Array<String>(),
      at: Map<String, usize>(),
      above: Map<String, Array<String>>(),
      shown: Array<ListRow<T>>(),
      closed: false,
    });
    let opened: Option<@thread(main) (index: usize) => void> = Option.none;
    match (this.onOpen) {
      some(run) => {
        const settles = settle;
        const pressed = rows;
        opened = Option.some(move (index: usize): void => {
          if (index >= pressed.items.length || pressed.places[index].title) return;
          const name = copy pressed.names[index];
          const from = began();
          run(in name);
          handled("onOpen", from);
          settles();
        });
      }
      none => {}
    }
    const shows = weak tree;
    const shown = rows;
    const resizes = weak tree;
    const drops = weak tree;
    const dropped = rows;
    const picks = rows;
    const picked = selected;
    const marks = weak tree;
    let isTitle: Option<@thread(main) (index: usize) => boolean> = Option.none;
    if (titled) {
      const asked = rows;
      isTitle = Option.some(move (index: usize): boolean => index < asked.places.length && asked.places[index].title);
    }
    const list = tree.native.addList(parent, height, selects, move (index: usize, column: usize, container: ViewId): void => {
      const upgraded = attempt shows.upgrade();
      match (upgraded) {
        success(live) => {
          let window = live;
          let state = shown;
          state.show(inout window, index, column, container);
        }
        failure(error) => {}
      }
    }, move (container: ViewId): void => {
      const upgraded = attempt resizes.upgrade();
      match (upgraded) {
        success(live) => {
          let window = live;
          window.arrangeRoot(container);
        }
        failure(error) => {}
      }
    }, move (container: ViewId): void => {
      const upgraded = attempt drops.upgrade();
      match (upgraded) {
        success(live) => {
          let window = live;
          let state = dropped;
          state.drop(inout window, container);
        }
        failure(error) => {}
      }
    }, move (in spans: Array<RowSpan>): void => {
      const before = picked.peek();
      const pick = picks.picked(in spans, in before);
      picked.set(in pick.names);
      settle();
      if (!pick.titles) return;
      // The platform selected a title: back to what the signal says.
      const upgraded = attempt marks.upgrade();
      match (upgraded) {
        success(live) => {
          const names = picked.peek();
          const wanted = picks.spansOf(in names);
          live.native.selectRows(picks.list, in wanted);
          match (pick.row) {
            some(row) => picks.goTo(live, row, in before);
            none => {}
          }
        }
        failure(error) => {}
      }
    }, opened, moved, isTitle, in this.columns, this.pressed);
    let known = rows;
    known.list = list;
    tree.bindKeys(list, nested && selectable ? Option.some(turnsWith<T>(tree, rows, selected, this.onKey)) : this.onKey);
    tree.bindOpacity(list, this.opacity);
    tree.bindFocus(list, this.focused);
    const node = tree.leaf(list, Measure.create((proposal: Proposal): Size => Size({ width: 0, height: 0 })), this.style, fills());
    const items = this.items;
    const keys = this.key;
    const sections = this.section;
    const childrenOf = this.childrenOf;
    const hasChildren = this.hasChildren;
    const updates = weak tree;
    const updated = rows;
    const follows = selected;
    tree.addEffect(move (): void => {
      const top = try items();
      let lines = new Lines<T>({ key: keys, section: sections, childrenOf: childrenOf, hasChildren: hasChildren, open: Map<String, boolean>(), items: Array<T>(), names: Array<String>(), places: Array<RowPlace>() });
      if (nested) {
        const names = open.get();
        for (const name of names) {
          lines.open.set(copy name, true);
        }
      }
      lines.add(in top, Option.none);
      const upgraded = attempt updates.upgrade();
      match (upgraded) {
        success(live) => {
          let window = live;
          let state = updated;
          const before = follows.peek();
          state.follow(in before);
          const changes = state.update(inout window, in lines);
          if (changes.length > 0) live.native.updateRows(list, in changes);
          if (!selectable) return;
          const names = state.staying(in before);
          if (names.length < before.length) follows.set(in names);
          // The rows that stay may have moved.
          const spans = state.spansOf(in names);
          live.native.selectRows(list, in spans);
        }
        failure(error) => {}
      }
    });
    if (selectable) {
      const follow = weak tree;
      const found = rows;
      tree.addEffect(move (): void => {
        const names = selected.get();
        const upgraded = attempt follow.upgrade();
        match (upgraded) {
          success(live) => {
            const spans = found.spansOf(in names);
            live.native.selectRows(list, in spans);
            if (!follows.isNews(in names)) return;
            let window = live;
            const name = copy names[0];
            window.revealingRows.push(move (): boolean => {
              const asked = attempt follow.upgrade();
              match (asked) {
                success(tree) => return found.reveal(tree, in name, follows);
                failure(error) => return true;
              }
            });
          }
          failure(error) => {}
        }
      });
    }
    // Never re-runs: its cleanup runs when the views around it go.
    const clears = weak tree;
    const cleared = rows;
    tree.addEffect(move (): void => {
      rt.onCleanup(move (): void => {
        const upgraded = attempt clears.upgrade();
        match (upgraded) {
          success(live) => {
            let window = live;
            let state = cleared;
            state.clear(inout window);
          }
          failure(error) => {}
        }
      });
    });
    return MountedRows({ node: node, list: list });
  }
}

struct MountedRows {
  node: Node;
  list: ViewId;
}

// The keys of a List's selected rows, in the signal the app gave.
@thread(main)
class SelectedKeys {
  one: Option<Signal<Option<String>>>;
  several: Option<Signal<Array<String>>>;
  known: Array<String>;   // as the list last had them, from the user or the app

  // Whether `names`, which the signal has now, are the app's pick of another
  // row, and not what the list put there itself.
  function isNews(in names: Array<String>): boolean {
    let own = this;
    const before = copy own.known;
    own.known = copy names;
    return names.length > 0 && !sameKeys(in before, in names) && this.kind() == RowSelection.one;
  }

  function kind(): RowSelection {
    match (in this.several) {
      some(signal) => return RowSelection.several;
      none => {}
    }
    match (in this.one) {
      some(signal) => return RowSelection.one;
      none => return RowSelection.none;
    }
  }

  function get(): Array<String> {
    match (in this.several) {
      some(signal) => return signal.get();
      none => {}
    }
    match (in this.one) {
      some(signal) => return listOf(signal.get());
      none => return Array<String>();
    }
  }

  function peek(): Array<String> {
    match (in this.several) {
      some(signal) => return signal.peek();
      none => {}
    }
    match (in this.one) {
      some(signal) => return listOf(signal.peek());
      none => return Array<String>();
    }
  }

  function set(in names: Array<String>): void {
    let own = this;
    own.known = copy names;
    match (in this.several) {
      some(signal) => {
        signal.set(copy names);
        return;
      }
      none => {}
    }
    match (in this.one) {
      some(signal) => signal.set(names.length > 0 ? Option.some(copy names[0]) : Option.none);
      none => {}
    }
  }
}

function listOf(name: Option<String>): Array<String> {
  let names = Array<String>();
  match (name) {
    some(only) => names.push(only);
    none => {}
  }
  return names;
}

// A tree's keys: the app's `onKey` first, then Right opens the selected row, or
// goes on to the first one under it, and Left closes it, or goes to the one
// it's under. A control in a row keeps its own.
@thread(main)
function turnsWith<T>(tree: WindowTree, rows: ListRows<T>, selected: SelectedKeys, onKey: Option<@thread(main) (in press: KeyPress) => boolean>): @thread(main) (in press: KeyPress) => boolean {
  const window = weak tree;
  return move (in press: KeyPress): boolean => {
    match (in onKey) {
      some(own) => if (own(in press)) return true;
      none => {}
    }
    if (press.command || press.control || press.option || press.shift) return false;
    if (press.key != Key.left && press.key != Key.right) return false;
    const names = selected.peek();
    if (names.length == 0) return false;
    const upgraded = attempt window.upgrade();
    match (upgraded) {
      success(live) => {
        if (!live.native.isListFocused(rows.list)) return false;
        const to = rows.turn(in names[names.length - 1], press.key == Key.right);
        match (to) {
          some(row) => {
            const went = Array<String>(copy rows.names[row]);
            selected.set(in went);
            rows.goTo(live, row, in names);
          }
          none => {}
        }
        return true;
      }
      failure(error) => return false;
    }
  };
}

// Where a row is in its List.
struct RowPlace {
  title: boolean = false;      // a section's, and no item
  text: String = "";           // what the title says
  level: usize = 0;            // how many rows it's under
  parent: Option<usize>;       // the nearest of them
  opens: boolean = false;      // it has an arrow
  open: boolean = false;
  loading: boolean = false;    // what's under it isn't ready
}

// Whether two places look the same. A row's parent can be another number when
// rows over it came or went.
@thread(main)
function samePlace(in previous: RowPlace, in next: RowPlace): boolean {
  return previous.text == next.text && previous.level == next.level && previous.opens == next.opens && previous.open == next.open;
}

// What a title's key starts with, so that it isn't an item's.
const titleKey: String = "\n\n";

// A List's items as rows, from the top down: a title before the first item of
// each section, and under each open row what it holds.
@thread(main)
class Lines<T> {
  key: @thread(main) (in item: T) => String;
  section: Option<@thread(main) (in item: T) => String>;
  childrenOf: Option<@thread(main) (in item: T) => Array<T> throws NotReady>;
  hasChildren: Option<@thread(main) (in item: T) => boolean throws NotReady>;
  open: Map<String, boolean>;   // has the keys of the open rows
  items: Array<T>;              // a title has its first item
  names: Array<String>;         // their keys
  places: Array<RowPlace>;

  function add(inout this, in all: Array<T>, parent: Option<usize>): void {
    const level: usize = match (parent) {
      some(above) => this.places[above].level + 1;
      none => 0;
    };
    const keyOf = this.key;
    let said = "";
    let index: usize = 0;
    while (index < all.length) {
      const title = level == 0 ? this.titleOf(in all[index]) : "";
      if (title != said && title != "") {
        this.items.push(copy all[index]);
        this.names.push(`${titleKey}${title}`);
        this.places.push(RowPlace({ title: true, text: copy title, parent: Option.none }));
      }
      said = title;
      const name = keyOf(in all[index]);
      // One that's under itself, as a link to a folder around it can be, stays closed.
      const wanted = this.open.has(name) && !this.isUnder(in name, parent);
      const under = this.under(in all[index], wanted);
      const row = this.items.length;
      this.items.push(copy all[index]);
      this.names.push(name);
      this.places.push(RowPlace({ level: level, parent: parent, opens: under.opens, open: under.opens && wanted, loading: under.loading }));
      if (under.opens && wanted) this.add(in under.items, Option.some(row));
      index = index + 1;
    }
  }

  private function titleOf(in item: T): String {
    match (this.section) {
      some(says) => return says(in item);
      none => return "";
    }
  }

  // What's under an item, asked for only when it's open or nothing else says
  // whether there is any. Until that's ready there is, but no row for it.
  private function under(in item: T, open: boolean): Under<T> {
    match (this.childrenOf) {
      some(childrenOf) => {
        match (this.hasChildren) {
          some(hasChildren) => {
            const has = attempt hasChildren(in item);
            match (has) {
              success(any) => if (!any || !open) return Under<T>({ items: Array<T>(), opens: any, loading: false });
              failure(error) => return Under<T>({ items: Array<T>(), opens: true, loading: true });
            }
            const now = attempt childrenOf(in item);
            match (now) {
              success(rows) => return Under<T>({ items: rows, opens: true, loading: false });
              failure(error) => return Under<T>({ items: Array<T>(), opens: true, loading: true });
            }
          }
          none => {
            const now = attempt childrenOf(in item);
            match (now) {
              success(rows) => {
                const any = rows.length > 0;
                return Under<T>({ items: rows, opens: any, loading: false });
              }
              failure(error) => return Under<T>({ items: Array<T>(), opens: true, loading: true });
            }
          }
        }
      }
      none => return Under<T>({ items: Array<T>(), opens: false, loading: false });
    }
  }

  private function isUnder(in name: String, parent: Option<usize>): boolean {
    let above = parent;
    while (true) {
      match (above) {
        some(row) => {
          if (this.names[row] == name) return true;
          above = this.places[row].parent;
        }
        none => return false;
      }
    }
    return false;
  }
}

struct Under<T> {
  items: Array<T>;
  opens: boolean;
  loading: boolean;
}

// The most rows that a list moves one by one.
const mostMoves: usize = 20;

// A List's items and the rows it has on screen.
@thread(main)
class ListRows<T> {
  readonly build: @thread(main) (item: @thread(main) () => T, column: usize) => View;
  readonly selectable: boolean;
  readonly fits: boolean;     // each as tall as what's in it
  readonly table: boolean;
  readonly titled: boolean;   // has section titles
  readonly nested: boolean;   // rows open
  readonly open: Signal<Array<String>>;
  readonly settle: @thread(main) () => void;
  list: ViewId;
  items: Array<T>;
  names: Array<String>;       // by row: its item's key
  places: Array<RowPlace>;
  keys: Array<String>;        // by row; a repeated key's later rows numbered
  at: Map<String, usize>;     // the row by its key in `keys`
  above: Map<String, Array<String>>;   // by a selected key: the rows it was last under, the nearest first
  shown: Array<ListRow<T>>;   // the rows on screen, or a table's cells
  closed: boolean;            // its views are gone: it makes no more rows

  // The changes that turn the rows into `lines`, in order: gone rows, then
  // moves, then new rows. Keeps them, and gives each row on screen its
  // item's new value. Past `mostMoves`, as when a table is sorted, the native
  // rows stay where they are and those on screen get other items' views: a
  // list does each move on its own, which took GTK 20 ms and more. A title's
  // row can't be an item's, so then titles go and come back.
  function update(inout this, inout tree: WindowTree, in lines: Lines<T>): Array<RowChange> {
    const all = copy lines.items;
    let keys = Array<String>();
    let at = Map<String, usize>();
    let repeats = Map<String, usize>();
    let index: usize = 0;
    while (index < all.length) {
      const name = copy lines.names[index];
      let seen: usize = 0;
      match (repeats.get(name)) {
        some(count) => {
          const times: usize = count;
          seen = times;
        }
        none => {}
      }
      const unique = seen == 0 ? copy name : `${name}\n${seen}`;
      repeats.set(name, seen + 1);
      at.set(copy unique, index);
      keys.push(unique);
      index = index + 1;
    }
    let shuffled = Map<String, String>();   // by a kept row's key, the one that takes its place
    let changes = this.changesTo(in keys, in at, false, inout shuffled);
    if (this.titled && shuffled.length > 0) {
      shuffled = Map<String, String>();
      changes = this.changesTo(in keys, in at, true, inout shuffled);
    }
    const shown = copy this.shown;
    for (const row of shown) {
      let name = copy row.key;
      match (shuffled.get(row.key)) {
        some(other) => name = copy other;
        none => {}
      }
      match (at.get(name)) {
        some(found) => {
          const newRow: usize = found;
          if (name == row.key) {
            row.place.set(copy lines.places[newRow]);
            row.item.set(copy all[newRow]);
          } else this.refill(tree, row, name, copy all[newRow], copy lines.places[newRow]);
        }
        none => {}
      }
    }
    this.items = copy all;
    this.names = copy lines.names;
    this.places = copy lines.places;
    this.keys = move keys;
    this.at = move at;
    return changes;
  }

  // The changes to rows with these keys. Past `mostMoves` there are no moves,
  // and `shuffled` says which key takes the place of which. With `anew` no title
  // stays.
  private function changesTo(in keys: Array<String>, in at: Map<String, usize>, anew: boolean, inout shuffled: Map<String, String>): Array<RowChange> {
    let changes = Array<RowChange>();
    // Gone rows, the last first, so each span's indexes are still its rows'.
    let end = this.keys.length;
    while (end > 0) {
      let start = end;
      while (start > 0 && !(at.has(this.keys[start - 1]) && stays(in this.keys[start - 1], anew))) {
        start = start - 1;
      }
      if (start < end) changes.push(RowChange.removed(RowSpan({ at: start, count: end - start })));
      end = start > 0 ? start - 1 : 0;
    }
    let current = Array<String>();
    for (const name of this.keys) {
      if (at.has(name) && stays(in name, anew)) current.push(copy name);
    }
    let wanted = Array<String>();
    for (const name of keys) {
      if (this.at.has(name) && stays(in name, anew)) wanted.push(copy name);
    }
    const kept = copy current;
    let moves = Array<RowMove>();
    let place: usize = 0;
    while (place < wanted.length && moves.length <= mostMoves) {
      if (current[place] != wanted[place]) {
        let row = place + 1;
        while (current[row] != wanted[place]) {
          row = row + 1;
        }
        moves.push(RowMove({ row: row, to: place }));
        current = movedTo(in current, row, place);
      }
      place = place + 1;
    }
    if (moves.length > mostMoves) {
      place = 0;
      while (place < wanted.length) {
        shuffled.set(copy kept[place], copy wanted[place]);
        place = place + 1;
      }
    } else {
      for (const move of moves) {
        changes.push(RowChange.moved(RowMove({ row: move.row, to: move.to })));
      }
    }
    let index: usize = 0;
    while (index < keys.length) {
      if (this.at.has(keys[index]) && stays(in keys[index], anew)) {
        index = index + 1;
      } else {
        let past = index + 1;
        while (past < keys.length && !(this.at.has(keys[past]) && stays(in keys[past], anew))) {
          past = past + 1;
        }
        changes.push(RowChange.inserted(RowSpan({ at: index, count: past - index })));
        index = past;
      }
    }
    return changes;
  }

  // Another item's views in a row on screen.
  private function refill(tree: WindowTree, on: ListRow<T>, name: String, value: T, place: RowPlace): void {
    let window = tree;
    let row = on;
    const rt = window.runtime();
    const before = row.mounted;
    window.unmount(in before);
    row.key = name;
    row.item = rt.signal<T>(value);
    row.place = rt.signal<RowPlace>(place, samePlace);
    const build = this.viewOf(row.item, row.place, copy row.key, row.column);
    window.inRow = this.selectable;
    row.mounted = window.mountLater(build, row.container, before.fragment, 0);
    window.inRow = false;
  }

  // What row `name` shows: a title, or the app's view, in a tree after its arrow.
  private function viewOf(item: Signal<T>, place: Signal<RowPlace>, name: String, column: usize): @thread(main) () => View {
    const build = this.build;
    const now = place.peek();
    if (now.title) {
      const fits = this.fits;
      return move () => titleRow(place, fits);
    }
    if (!this.nested) return move () => build(move (): T => item.get(), column);
    const rows = weak this;
    return move () => {
      const owner = copy rows;
      const own = copy name;
      return TreeRow({
        place: place,
        content: move () => build(move (): T => item.get(), column),
        pressed: move (): void => {
          const upgraded = attempt owner.upgrade();
          match (upgraded) {
            success(live) => live.toggle(in own);
            failure(error) => {}
          }
        },
      });
    };
  }

  // The user pressed the arrow of the row called `name`.
  function toggle(in name: String): void {
    match (this.at.get(name)) {
      some(found) => {
        const row: usize = found;
        this.setOpen(row, !this.places[row].open);
      }
      none => {}
    }
  }

  // Right, or Left, on the row of the item called `name`: opens or closes it,
  // or the row to go to.
  function turn(in name: String, forward: boolean): Option<usize> {
    const row: usize = match (this.at.get(name)) {
      some(found) => found;
      none => return Option.none;
    };
    const { opens, open, level, parent } = copy this.places[row];
    if (!forward && !open) return parent;
    if (!forward) this.setOpen(row, false);
    else if (opens && !open) this.setOpen(row, true);
    else if (open && row + 1 < this.places.length && this.places[row + 1].level > level) return Option.some(row + 1);
    return Option.none;
  }

  // Scrolls to the row, and puts the keyboard there. Coming up to it from the
  // rows of `before`, a title over it shows too.
  function goTo(tree: WindowTree, row: usize, in before: Array<String>): void {
    let above = row;
    if (row > 0 && this.places[row - 1].title) {
      const left: usize = before.length == 0 ? 0 : this.at.get(before[before.length - 1]) ?? 0;
      if (row == 1 || left > row) above = row - 1;
    }
    tree.native.goToRow(this.list, row, above);
  }

  // Scrolls to the row the app selected, and leaves the keyboard. False while
  // its item or the list's size is on its way; over once another is selected.
  function reveal(tree: WindowTree, in name: String, selected: SelectedKeys): boolean {
    const names = selected.peek();
    if (this.closed || names.length == 0 || names[0] != name) return true;
    match (this.at.get(name)) {
      some(row) => {
        if (tree.native.size(this.list).height <= 0) return false;
        tree.native.scrollToRow(this.list, row);
        return true;
      }
      none => return false;
    }
  }

  private function setOpen(row: usize, open: boolean): void {
    let names = Array<String>();
    const before = this.open.peek();
    for (const name of before) {
      if (name != this.names[row]) names.push(copy name);
    }
    if (open) names.push(copy this.names[row]);
    this.open.set(names);
  }

  // Row `index`, or a table's cell in it, came on screen in `container`. The
  // list asks while it scrolls, outside any flush, so the row flushes to fill
  // its views before it's laid out. Within a flush, that flush fills them and
  // the settle after it lays the row out.
  function show(inout this, inout tree: WindowTree, index: usize, column: usize, container: ViewId): void {
    if (this.closed || index >= this.items.length) return;
    const rt = tree.runtime();
    const item = rt.signal<T>(copy this.items[index]);
    const place = rt.signal<RowPlace>(copy this.places[index], samePlace);
    const build = this.viewOf(item, place, copy this.keys[index], column);
    tree.inRow = this.selectable && !this.places[index].title;
    const mounted = this.table ? tree.mountCell(build, container) : tree.mountRow(build, container, this.fits);
    tree.inRow = false;
    this.shown.push(new ListRow<T>({ key: copy this.keys[index], column: column, container: container, item: item, place: place, mounted: mounted }));
    rt.flush();
    tree.arrangeRoot(container);
  }

  // The list dropped the row in `container`.
  function drop(inout this, inout tree: WindowTree, container: ViewId): void {
    let kept = Array<ListRow<T>>();
    for (const row of this.shown) {
      if (row.container.index == container.index) {
        const mounted = row.mounted;
        tree.unmountRow(in mounted, container);
      } else {
        kept.push(row);
      }
    }
    this.shown = move kept;
  }

  // The user's selection of the rows in `spans`, without titles. Where a key
  // only came onto a title, it goes on to the next row, or back down from the
  // first title.
  function picked(in spans: Array<RowSpan>, in before: Array<String>): Picked {
    let names = Array<String>();
    let titles = false;
    let edge: Option<usize> = Option.none;   // a title with a row beside it that isn't selected
    let down = true;                         // and that's the one after it
    for (const span of spans) {
      const end = span.at + span.count < this.items.length ? span.at + span.count : this.items.length;
      let row = span.at;
      while (row < end) {
        if (this.places[row].title) {
          titles = true;
          if (row + 1 == end || (row == span.at && row > 0)) {
            edge = Option.some(row);
            down = row + 1 == end;
          }
        } else names.push(copy this.names[row]);
        row = row + 1;
      }
    }
    match (edge) {
      some(at) => {
        if (names.length == 0) {
          const wasNext = before.length > 0 && before[before.length - 1] == this.names[at + 1];
          const row = wasNext && at > 0 ? at - 1 : at + 1;
          names.push(copy this.names[row]);
          return Picked({ names: names, titles: titles, row: Option.some(row) });
        }
        if (!sameKeys(in names, in before)) return Picked({ names: names, titles: titles, row: Option.some(down ? at - 1 : at + 1) });
        const row = down ? at + 1 : at - 1;
        names = Array<String>();
        for (const span of spans) {
          let next = span.at;
          if (row + 1 == next && (names.length == 0 || names[names.length - 1] != this.names[row])) names.push(copy this.names[row]);
          while (next < span.at + span.count) {
            if (!this.places[next].title) names.push(copy this.names[next]);
            next = next + 1;
          }
          if (row == next) names.push(copy this.names[row]);
        }
        return Picked({ names: names, titles: titles, row: Option.some(row) });
      }
      none => return Picked({ names: names, titles: titles, row: Option.none });
    }
  }

  // Remembers which rows the selected ones are under, before they change.
  function follow(inout this, in names: Array<String>): void {
    let above = Map<String, Array<String>>();
    for (const name of names) {
      match (this.at.get(name)) {
        some(found) => {
          const row: usize = found;
          let over = Array<String>();
          let next = this.places[row].parent;
          while (true) {
            match (next) {
              some(parent) => {
                over.push(copy this.keys[parent]);
                next = this.places[parent].parent;
              }
              none => break;
            }
          }
          above.set(copy name, over);
        }
        none => match (this.above.get(name)) {
          some(over) => above.set(copy name, copy over);
          none => {}
        }
      }
    }
    this.above = move above;
  }

  // `names` without those whose item is gone. One that never had a row stays:
  // its item may be on its way.
  function staying(in names: Array<String>): Array<String> {
    let kept = Array<String>();
    for (const name of names) {
      if (this.at.has(name) || this.isAway(in name)) kept.push(copy name);
    }
    return kept;
  }

  // Whether an item without a row had none before, or is under a closed row or
  // one still loading.
  private function isAway(in name: String): boolean {
    match (this.above.get(name)) {
      some(over) => {
        for (const parent of over) {
          match (this.at.get(parent)) {
            some(found) => {
              const row: usize = found;
              return !this.places[row].open || this.places[row].loading;
            }
            none => {}
          }
        }
        return false;
      }
      none => return true;
    }
  }

  // The first row with each of these keys, from the top down.
  function spansOf(in names: Array<String>): Array<RowSpan> {
    let spans = Array<RowSpan>();
    if (names.length == 0) return spans;
    let wanted = Array<boolean>();
    wanted.appendRepeated(false, this.items.length);
    for (const name of names) {
      match (this.at.get(name)) {
        some(row) => {
          const at: usize = row;
          wanted[at] = true;
        }
        none => {}
      }
    }
    let row: usize = 0;
    while (row < wanted.length) {
      const start = row;
      while (row < wanted.length && wanted[row]) {
        row = row + 1;
      }
      if (row > start) spans.push(RowSpan({ at: start, count: row - start }));
      row = row + 1;
    }
    return spans;
  }

  function clear(inout this, inout tree: WindowTree): void {
    this.closed = true;
    for (const row of this.shown) {
      const mounted = row.mounted;
      tree.unmountRow(in mounted, row.container);
    }
    this.shown = Array<ListRow<T>>();
  }
}

// A List's row on screen, or a Table's cell: its key, its item, its container,
// and what it mounted there.
@thread(main)
class ListRow<T> {
  key: String;
  readonly column: usize;
  readonly container: ViewId;
  item: Signal<T>;
  place: Signal<RowPlace>;
  mounted: Mounted;
}

// Whether a row can be kept as the rows change.
function stays(in key: String, anew: boolean): boolean {
  return !anew || !key.startsWith(titleKey);
}

function sameKeys(in previous: Array<String>, in next: Array<String>): boolean {
  if (previous.length != next.length) return false;
  let index: usize = 0;
  while (index < next.length) {
    if (previous[index] != next[index]) return false;
    index = index + 1;
  }
  return true;
}

// What the user selected in a List, whether the platform has a title in it, and
// the row to go to in place of one.
struct Picked {
  names: Array<String>;
  titles: boolean;
  row: Option<usize>;
}

// A section's title, as a row of its List.
@thread(main)
function titleRow(place: Signal<RowPlace>, fits: boolean): View {
  return Row({
    style: move (): Style => Style({
      width: Length.grow(1),
      height: fits ? Length.fit : Length.grow(1),
      alignY: Align.end,
      padding: Insets({ left: 8, right: 8, top: fits ? 10 : 0, bottom: 4 }),
    }),
    children: Array<View>(Text({
      value: move (): String => {
        const { text } = place.get();
        return text;
      },
      font: () => Font.text(TextStyle.caption),
      color: () => Color.secondaryLabel,
      lines: (): u32 => 1,
    })),
  });
}

// How far a tree's row goes in for each one it's under, and its arrow's room.
const levelIndent: f32 = 16;
const arrowSize: f32 = 16;

// A tree's row: its arrow, or the room for one, and what the app shows.
@thread(main)
struct TreeRow implements View {
  place: Signal<RowPlace>;
  content: @thread(main) () => View;
  pressed: @thread(main) () => void;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const place = this.place;
    const pressed = this.pressed;
    const content = this.content;
    tree.bindRowPlace(parent, move (): TreePlace => {
      const { level, opens, open } = place.get();
      return TreePlace({ level: level, opens: opens, open: open });
    });
    const row = Row({
      style: move (): Style => {
        const { level } = place.get();
        return Style({ width: Length.grow(1), alignY: Align.center, padding: Insets({ left: f32(level) * levelIndent }) });
      },
      children: Array<View>(
        Row({
          style: () => Style({ width: Length.fixed(arrowSize), height: Length.fixed(arrowSize) }),
          children: Array<View>(Show({
            when: move (): boolean => {
              const { opens } = place.get();
              return opens;
            },
            child: move (): View => TreeArrow({ place: place, pressed: pressed }),
          })),
        }),
        content(),
      ),
    });
    return row.mount(inout tree, parent);
  }
}

@thread(main)
struct TreeArrow implements View {
  place: Signal<RowPlace>;
  pressed: @thread(main) () => void;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const place = this.place;
    const isOpen: @thread(main) () => boolean = move (): boolean => {
      const { open } = place.get();
      return open;
    };
    const arrow = Pressable({
      onPress: this.pressed,
      expanded: isOpen,
      style: () => Style({ width: Length.grow(1), height: Length.grow(1), alignX: Align.center, alignY: Align.center }),
      content: move (state): View => Row({
        box: move (): Box => Box({ rotate: isOpen() ? 90 : 0 }),
        children: Array<View>(Image({
          source: () => ImageSource.symbol(Symbol({ apple: "chevron.forward", windows: 0xE76C, linux: "go-next-symbolic" })),
          style: () => Style({ width: Length.fixed(10), height: Length.fixed(10) }),
        })),
      }),
    });
    return arrow.mountAs(inout tree, parent, PressableRole.arrow);
  }
}

// `names` with the one at `row` moved to `to`, before it.
function movedTo(in names: Array<String>, row: usize, to: usize): Array<String> {
  let order = Array<String>();
  let index: usize = 0;
  while (index < names.length) {
    if (index == to) order.push(copy names[row]);
    if (index != row) order.push(copy names[index]);
    index = index + 1;
  }
  return order;
}

@thread(main)
export struct Text implements View {
  value: @thread(main) () => String throws NotReady;             // read in an effect; wraps to its width
  font?: @thread(main) () => Font throws NotReady;               // body text when unset
  color?: @thread(main) () => Color throws NotReady;             // Color.label when unset
  align?: @thread(main) () => TextAlign throws NotReady;         // the platform's natural alignment when unset
  lines?: @thread(main) () => u32 throws NotReady;               // most lines; 0 or unset: no limit
  selectable?: @thread(main) () => boolean throws NotReady;      // the user can select and copy it; unset: not
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows
  contextMenu?: @thread(main) () => Array<MenuItem>;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const label = tree.native.addText(parent);
    tree.attachMenu(label, this.contextMenu);
    tree.bindTooltip(label, this.tooltip);
    tree.bindOpacity(label, this.opacity);
    const node = tree.leaf(label, tree.native.measure(label), withAttributes(this.style, Attributes({ width: this.width, height: this.height })));
    tree.bindText(label, node, this.value);
    match (this.font) {
      some(font) => tree.bindFont(label, node, font);
      none => {}
    }
    match (this.color) {
      some(color) => tree.bindTextColor(label, color);
      none => tree.bindLabelColor(label);
    }
    match (this.align) {
      some(align) => tree.bindTextAlign(label, align);
      none => {}
    }
    match (this.lines) {
      some(lines) => tree.bindLines(label, node, lines);
      none => {}
    }
    match (this.selectable) {
      some(selectable) => tree.bindSelectable(label, selectable);
      none => {}
    }
    return node;
  }
}

// A picture from a file the app ships, or one of the system's icons. A file
// shows at its own size in points and an icon at its font's size, unless the
// style sizes it.
@thread(main)
export struct Image implements View {
  source: @thread(main) () => ImageSource throws NotReady;
  scaling: ImageScaling = ImageScaling.fit;
  font?: @thread(main) () => Font throws NotReady;      // an icon's size, and its weight on Apple's systems; body text when unset
  color?: @thread(main) () => Color throws NotReady;    // an icon's color; Color.label when unset
  label?: @thread(main) () => String throws NotReady;   // what a screen reader says; unset, it skips the image
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows
  contextMenu?: @thread(main) () => Array<MenuItem>;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const image = tree.native.addImage(parent, this.scaling);
    tree.attachMenu(image, this.contextMenu);
    tree.bindTooltip(image, this.tooltip);
    tree.bindOpacity(image, this.opacity);
    const node = tree.leaf(image, tree.native.measure(image), withAttributes(this.style, Attributes({ width: this.width, height: this.height })));
    tree.bindImage(image, node, this.scaling, this.source);
    match (this.font) {
      some(font) => tree.bindFont(image, node, font);
      none => {}
    }
    match (this.color) {
      some(color) => tree.bindTint(image, color);
      none => {}
    }
    match (this.label) {
      some(label) => tree.bindLabel(image, label);
      none => {}
    }
    return node;
  }
}

// A control that Zapp draws while the theme says so or it has a look of its
// `own`, and the platform otherwise. `build` makes either one.
@thread(main)
function mountControl(inout tree: WindowTree, parent: ViewId, own: boolean, build: @thread(main) (drawn: boolean) => View): Node {
  const look = tree.look;
  match (look.theming) {
    some(theming) => {}
    none => {
      if (!own) {
        const plain = build(false);
        return plain.mount(inout tree, parent);
      }
    }
  }
  return mountEither(inout tree, parent, move (): boolean => look.draws(own), build);
}

// The platform's button. One with a `box` or a `color`, and any button under a
// theme with Controls.themed, is drawn by Zapp instead: the same button, with
// the look they give.
@thread(main)
export struct Button implements View {
  title: @thread(main) () => String throws NotReady;
  onPress: @thread(main) () => void = () => {};   // AppKit calls handlers on main
  menu?: @thread(main) () => Array<MenuItem>;   // opens under it on a press, after onPress
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  kind?: @thread(main) () => ButtonKind throws NotReady;      // standard when unset
  size?: @thread(main) () => ControlSize throws NotReady;     // regular when unset
  tint?: @thread(main) () => Color throws NotReady;           // the platform's when unset
  box?: @thread(main) (state: PressState) => Box throws NotReady;   // as it says, whatever the pointer does; dimmed while disabled
  color?: @thread(main) () => Color throws NotReady;          // the title's
  focused?: Signal<boolean>;   // two-way, as a TextField's
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // as a TextField's
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows, times its box's
  contextMenu?: @thread(main) () => Array<MenuItem>;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    let own = false;
    match (this.box) {
      some(box) => own = true;
      none => {}
    }
    match (this.color) {
      some(color) => own = true;
      none => {}
    }
    const button = copy this;
    return mountControl(inout tree, parent, own, move (drawn: boolean): View => ButtonLook({ button: copy button, drawn: drawn }));
  }
}

@thread(main)
struct ButtonLook implements View {
  button: Button;
  drawn: boolean;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    return this.drawn ? drawnButton(inout tree, parent, in this.button) : platformButton(inout tree, parent, in this.button);
  }
}

@thread(main)
function platformButton(inout tree: WindowTree, parent: ViewId, in button: Button): Node {
  const press = button.onPress;
  const settle = tree.settle;
  const menu = new PressMenu(weak tree, button.menu);
  const opens = menu;
  const control = tree.native.addButton(parent, move (): void => {
    const from = began();
    press();
    handled("onPress", from);
    settle();
    opens.open();
  });
  menu.under(control);
  tree.attachMenu(control, button.contextMenu);
  tree.bindKeys(control, button.onKey);
  tree.bindTooltip(control, button.tooltip);
  tree.bindOpacity(control, button.opacity);
  const node = tree.leaf(control, tree.native.measure(control), withAttributes(button.style, Attributes({ width: button.width, height: button.height })));
  tree.bindText(control, node, button.title);
  tree.bindEnabled(control, button.enabled);
  match (button.kind) {
    some(kind) => tree.bindButtonKind(control, node, kind);
    none => {}
  }
  match (button.size) {
    some(size) => tree.bindControlSize(control, node, size);
    none => {}
  }
  match (button.tint) {
    some(tint) => tree.bindTint(control, tint);
    none => match (button.kind) {
      some(kind) => tree.bindAccent(control, kind);
      none => {}
    }
  }
  tree.bindFocus(control, button.focused);
  return node;
}

// A button that looks as its `box` and `color` say, and otherwise as its kind
// does in the theme: a Pressable around its title.
@thread(main)
function drawnButton(inout tree: WindowTree, parent: ViewId, in button: Button): Node {
  const look = tree.look;
  const kind = button.kind ?? (): ButtonKind => ButtonKind.standard;
  const size = button.size ?? (): ControlSize => ControlSize.regular;
  const kindOf = kind;
  const sizeOf = size;
  const title = button.title;
  const enabled = button.enabled;
  const tint = button.tint;
  const inked = button.tint;
  const color = button.color ?? move (): Color => {
    match (in inked) {
      some(read) => {
        const behind = try read();
        const shape = try kindOf();
        return titleOn(behind, shape);
      }
      none => {
        const shape = try kindOf();
        return titleOf(shape);
      }
    }
  };
  const paint = button.box;
  const given = withAttributes(button.style, Attributes({ width: button.width, height: button.height }));
  const pressable = Pressable({
    onPress: button.onPress,
    menu: button.menu,
    content: move (state: PressState): View => Text({
      value: title,
      font: move (): Font => {
        const asked = try size();
        return Font.text(textOf(asked));
      },
      color: color,
      lines: () => 1,
    }),
    box: move (state: PressState): Box => {
      let box = Box();
      match (in paint) {
        some(own) => box = try own(state);
        none => {
          let shade: Option<Color> = Option.none;
          match (in tint) {
            some(read) => {
              const fill = try read();
              shade = Option.some(fill);
            }
            none => {}
          }
          const shape = try kind();
          box = boxOf(shape, in shade, look.cornerRadius(), state);
        }
      }
      const on = try enabled();
      return on ? box : Box({ ...box, opacity: box.opacity * 0.4 });
    },
    label: button.title,
    enabled: button.enabled,
    focused: button.focused,
    style: move (): Style => {
      let own = Style();
      match (in given) {
        some(read) => own = try read();
        none => {}
      }
      const asked = try sizeOf();
      return Style({ ...own, padding: isPadded(own.padding) ? own.padding : paddingOf(asked), alignX: Align.center, alignY: Align.center });
    },
    contextMenu: button.contextMenu,
    onKey: button.onKey,
    tooltip: button.tooltip,
    opacity: button.opacity,
  });
  let node = pressable.mount(inout tree, parent);
  node.keepSize();   // so its title isn't cut in a narrow row, as the platform's isn't
  match (button.kind) {
    some(own) => match (tree.viewOf(node)) {
      some(view) => tree.bindButtonKind(view, node, own);   // Return presses a primary one
      none => {}
    }
    none => {}
  }
  return node;
}

function textOf(size: ControlSize): TextStyle {
  return match (size) {
    small => TextStyle.caption;
    _ => TextStyle.body;
  };
}

// Around the platform's own text, which makes it about as tall as the
// platform's button.
function paddingOf(size: ControlSize): Insets {
  return match (size) {
    small => Insets.axes(10, 3);
    regular => Insets.axes(14, 6);
    large => Insets.axes(20, 10);
  };
}

function titleOf(kind: ButtonKind): Color {
  return match (kind) {
    primary => Color.onAccent;
    destructive => Color.danger;
    _ => Color.label;
  };
}

@thread(main)
function titleOn(tint: Color, kind: ButtonKind): Color {
  return match (kind) {
    plain => tint;
    _ => inkOn(tint);
  };
}

// The corner of a control, beside a card's.
function partCorner(corner: f32): f32 {
  return math.floor(corner * 0.6 + 0.5);
}

// How each kind looks in a theme. Under the pointer one with a color of its
// own fades a little and the others get a fill; pressed, all fade more.
@thread(main)
function boxOf(kind: ButtonKind, in tint: Option<Color>, corner: f32, state: PressState): Box {
  const over = state.hovered();
  const down = state.pressed();
  const base = Box({ radius: partCorner(corner), opacity: down ? f32(0.75) : f32(1), transition: Animation({ duration: 0.12 }) });
  if (kind == ButtonKind.plain) return Box({ ...base, background: over ? Color.fill : Color.clear });
  const filled = Box({ ...base, opacity: down ? f32(0.75) : over ? f32(0.88) : f32(1) });
  match (in tint) {
    some(shade) => return Box({ ...filled, background: copy shade });
    none => {}
  }
  if (kind == ButtonKind.primary) return Box({ ...filled, background: Color.accent });
  return Box({ ...base, background: over ? Color.fill : Color.surface, border: Border({ width: 1 }) });
}

// A container that takes every click inside it, for a look Button doesn't
// give: a chip, an outline button, a clickable card or row. Zapp keeps its
// state and hands it to the box and the content, which follow it. Its content
// isn't interactive, like a button's title.
@thread(main)
export struct Pressable implements View {
  onPress: @thread(main) () => void = () => {};
  menu?: @thread(main) () => Array<MenuItem>;   // as a Button's
  content: @thread(main) (state: PressState) => View;   // one view, inside the padding
  onDrag?: @thread(main) (drag: DragState) => void;     // while the pointer holds it, from 4 points on: letting go then isn't a press
  box?: @thread(main) (state: PressState) => Box throws NotReady;   // its x and y move the whole pressable
  label?: @thread(main) () => String throws NotReady;          // what a screen reader says; unset: its content
  expanded?: @thread(main) () => boolean throws NotReady;      // when a press opens and closes something: whether it's open, for a screen reader
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  focused?: Signal<boolean>;   // two-way, as a TextField's
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // as a TextField's
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows, times its box's
  padding?: @thread(main) () => Insets throws NotReady;   // over the one in style
  alignX?: @thread(main) () => Align throws NotReady;   // over the one in style
  alignY?: @thread(main) () => Align throws NotReady;   // over the one in style
  contextMenu?: @thread(main) () => Array<MenuItem>;
  scrollIntoView?: @thread(main) () => boolean throws NotReady;   // as it turns true, the scrolls around it move to show it

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const role = match (in this.expanded) {
      some(open) => PressableRole.disclosure;
      none => PressableRole.button;
    };
    return this.mountAs(inout tree, parent, role);
  }

  internal function mountAs(inout tree: WindowTree, parent: ViewId, role: PressableRole): Node {
    const state = new PressState(tree.runtime());
    const reported = state;
    const press = this.onPress;
    const settle = tree.settle;
    const settles = tree.settle;
    const drag = new Drag();
    const pressing = drag;
    const menu = new PressMenu(weak tree, this.menu);
    const opens = menu;
    const pressable = tree.native.addPressable(parent, role, move (): void => {
      if (pressing.dragging()) return;
      const from = began();
      press();
      handled("onPress", from);
      settle();
      opens.open();
    }, move (interaction: Interaction): void => {
      if (reported.apply(interaction)) settles();
    });
    menu.under(pressable);
    tree.attachMenu(pressable, this.contextMenu);
    tree.bindKeys(pressable, this.onKey);
    tree.bindTooltip(pressable, this.tooltip);
    tree.bindOpacity(pressable, this.opacity);
    const surface = tree.native.addContainer(pressable);
    match (this.box) {
      some(paint) => {
        const painted = state;
        tree.bindBox(surface, move (): Box => try paint(painted), pressable);
      }
      none => {}
    }
    match (this.onDrag) {
      some(dragged) => {
        const holding = state;
        const motions = tree.clock();
        const shows = tree.settle;
        tree.native.trackPointer(pressable, move (step: PointerStep): void => {
          let own = drag;
          const going = own.dragging();
          if (!own.follow(step)) return;
          if (!going) own.ahead = motions.ahead(surface);
          const speed = own.speed();
          holding.hold(!step.ended);
          dragged(DragState({ x: own.ahead.x + step.x, y: own.ahead.y + step.y, speedX: speed.x, speedY: speed.y, ended: step.ended }));
          motions.pointed(step.time);   // what it moves leaves with the speed it gave it
          shows();
          motions.pointed(-1);
        });
      }
      none => {}
    }
    match (this.label) {
      some(label) => tree.bindLabel(pressable, label);
      none => {}
    }
    match (this.expanded) {
      some(open) => tree.bindExpanded(pressable, open);
      none => {}
    }
    tree.bindEnabled(pressable, this.enabled);
    let node = Node.container(Style({ stack: Direction.overlay }));
    tree.bindStyle(node, withAttributes(this.style, Attributes({ width: this.width, height: this.height, padding: this.padding, alignX: this.alignX, alignY: this.alignY })));
    tree.place(node, pressable);
    tree.bindIntoView(node, this.scrollIntoView);
    const build = this.content;
    const content = build(state);
    node.append(content.mount(inout tree, surface));
    tree.bindFocus(pressable, this.focused);
    return node;
  }
}

// Where the pointer that drags a Pressable is.
export struct DragState {
  x: f32;            // how far it has gone, in points, and for a pressable caught on its way, what it had left:
  y: f32;            // its box's x and y can be this from its place, and it doesn't jump
  speedX: f32;       // and how fast, a second: 0 once it has rested
  speedY: f32;
  ended: boolean;    // it let go
}

// A Pressable's state, which its view sets. Reading it in the box or the
// content subscribes them to it.
@thread(main)
export class PressState {
  private hoveredSignal: Signal<boolean>;
  private pressedSignal: Signal<boolean>;
  private draggedSignal: Signal<boolean>;
  private focusedSignal: Signal<boolean>;

  constructor(rt: Runtime) {
    this.hoveredSignal = rt.signal(false);
    this.pressedSignal = rt.signal(false);
    this.draggedSignal = rt.signal(false);
    this.focusedSignal = rt.signal(false);
  }

  function hovered(): boolean {      // the pointer is over it
    return this.hoveredSignal.get();
  }

  function pressed(): boolean {      // the mouse is down on it, and inside it
    return this.pressedSignal.get();
  }

  function dragged(): boolean {      // the pointer is dragging it, as onDrag hears
    return this.draggedSignal.get();
  }

  internal function hold(held: boolean): void {
    if (this.draggedSignal.peek() != held) this.draggedSignal.set(held);
  }

  function focused(): boolean {      // it has keyboard focus
    return this.focusedSignal.get();
  }

  // Sets each signal that differs; whether any did.
  internal function apply(state: Interaction): boolean {
    let changed = false;
    if (this.hoveredSignal.get() != state.hovered) {
      this.hoveredSignal.set(state.hovered);
      changed = true;
    }
    if (this.pressedSignal.get() != state.pressed) {
      this.pressedSignal.set(state.pressed);
      changed = true;
    }
    if (this.focusedSignal.get() != state.focused) {
      this.focusedSignal.set(state.focused);
      changed = true;
    }
    return changed;
  }
}

// A container that takes files dragged onto it from Finder or another app.
// Its box and content read its state, as a Pressable's do: `over()` while
// a drag carrying files is over it.
@thread(main)
export struct DropTarget implements View {
  onDrop: @thread(main) (paths: Array<String>) => void;   // the dropped files' paths
  content: @thread(main) (state: DropState) => View;   // one view, inside the padding
  box?: @thread(main) (state: DropState) => Box throws NotReady;
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows, times its box's
  padding?: @thread(main) () => Insets throws NotReady;   // over the one in style
  alignX?: @thread(main) () => Align throws NotReady;   // over the one in style
  alignY?: @thread(main) () => Align throws NotReady;   // over the one in style

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const state = new DropState(tree.runtime());
    const reported = state;
    const drop = this.onDrop;
    const settle = tree.settle;
    const settles = tree.settle;
    const target = tree.native.addDropTarget(parent, move (over: boolean): void => {
      if (reported.apply(over)) settles();
    }, move (paths: Array<String>): void => {
      const from = began();
      drop(paths);
      handled("onDrop", from);
      settle();
    });
    tree.bindTooltip(target, this.tooltip);
    tree.bindOpacity(target, this.opacity);
    const surface = tree.native.addContainer(target);
    match (this.box) {
      some(paint) => {
        const painted = state;
        tree.bindBox(surface, move (): Box => try paint(painted), target);
      }
      none => {}
    }
    let node = Node.container(Style({ stack: Direction.overlay }));
    tree.bindStyle(node, withAttributes(this.style, Attributes({ width: this.width, height: this.height, padding: this.padding, alignX: this.alignX, alignY: this.alignY })));
    tree.place(node, target);
    const build = this.content;
    const content = build(state);
    node.append(content.mount(inout tree, surface));
    return node;
  }
}

// A DropTarget's state, which its view sets. Reading it in the box or the
// content subscribes them to it.
@thread(main)
export class DropState {
  private overSignal: Signal<boolean>;

  constructor(rt: Runtime) {
    this.overSignal = rt.signal(false);
  }

  function over(): boolean {      // a drag carrying files is over it
    return this.overSignal.get();
  }

  // Sets the signal if it differs; whether it did.
  internal function apply(over: boolean): boolean {
    if (this.overSignal.get() == over) return false;
    this.overSignal.set(over);
    return true;
  }
}

export enum FieldKind {
  text,
  password,   // hides what's typed, and won't copy it
}

@thread(main)
export struct TextField implements View {
  value: Signal<String>;           // two-way: edits set it, sets show up
  label?: @thread(main) () => String throws NotReady;   // what a screen reader calls it; unset, its Row's or Column's label
  placeholder?: @thread(main) () => String throws NotReady;   // shown while it's empty
  kind: FieldKind = FieldKind.text;   // set once: a password's is another control on each platform
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  onSubmit?: @thread(main) () => void;   // Return in the field; unset, Return presses the window's primary button
  focused?: Signal<boolean>;   // two-way: true while it has keyboard focus; set true to take focus, false to give it back
  box?: @thread(main) (field: FieldState) => Box throws NotReady;   // as it says, in place of the platform's frame; dimmed while disabled
  color?: @thread(main) () => Color throws NotReady;   // its text's
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // a key pressed while the keyboard is in it, before it uses the key; true: it goes no further
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;   // unset: as wide as it can be
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows, times its box's

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const field = copy this;
    return mountControl(inout tree, parent, isStyled(in this.box, in this.color), move (drawn: boolean): View => FieldLook({ field: copy field, drawn: drawn }));
  }

  internal function add(inout tree: WindowTree, parent: ViewId): ViewId {
    const edits = this.value;
    const settle = tree.settle;
    let submitted: Option<@thread(main) () => void> = Option.none;
    match (this.onSubmit) {
      some(submit) => {
        const settles = tree.settle;
        submitted = Option.some(move (): void => {
          submit();
          settles();
        });
      }
      none => {}
    }
    const password = match (this.kind) {
      text => false;
      password => true;
    };
    const control = tree.native.addTextField(parent, password, move (in text: String): void => {
      edits.set(copy text);
      settle();
    }, submitted);
    tree.bindName(control, this.label);
    tree.bindKeys(control, this.onKey);
    tree.bindTooltip(control, this.tooltip);
    return control;
  }

  internal function fill(inout tree: WindowTree, control: ViewId, node: Node): void {
    match (this.placeholder) {
      some(read) => tree.bindPlaceholder(control, node, read);
      none => {}
    }
    tree.bindField(control, this.value);
    tree.bindEnabled(control, this.enabled);
  }
}

@thread(main)
struct FieldLook implements View {
  field: TextField;
  drawn: boolean;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const unset = Style({ width: Length.grow(1) });
    if (this.drawn) {
      const surface = tree.native.addContainer(parent);
      const control = this.field.add(inout tree, surface);
      const framed = frameField(inout tree, surface, control, this.field.box, this.field.color, withAttributes(this.field.style, Attributes({ width: this.field.width, height: this.field.height }), unset), unset, Insets.axes(10, 6), this.field.enabled, this.field.focused);
      tree.bindOpacity(surface, this.field.opacity);
      this.field.fill(inout tree, control, framed.text);
      tree.bindFocus(control, Option.some(framed.focused));
      return framed.node;
    }
    const control = this.field.add(inout tree, parent);
    const node = tree.leaf(control, tree.native.measure(control), withAttributes(this.field.style, Attributes({ width: this.field.width, height: this.field.height }), unset), unset);
    this.field.fill(inout tree, control, node);
    tree.bindFocus(control, this.field.focused);
    tree.bindOpacity(control, this.field.opacity);
    return node;
  }
}

// What a text field's or a text area's `box` can follow.
@thread(main)
export class FieldState {
  private focusedSignal: Signal<boolean>;

  constructor(focused: Signal<boolean>) {
    this.focusedSignal = focused;
  }

  function focused(): boolean {      // it has keyboard focus
    return this.focusedSignal.get();
  }
}

@thread(main)
function isStyled(in box: Option<@thread(main) (field: FieldState) => Box throws NotReady>, in color: Option<@thread(main) () => Color throws NotReady>): boolean {
  match (in box) {
    some(own) => return true;
    none => {}
  }
  match (in color) {
    some(own) => return true;
    none => return false;
  }
}

struct Framed {
  node: Node;
  text: Node;   // the platform's field, inside
  focused: Signal<boolean>;   // to bind once the field has its text: the focus selects that
}

// Paints `surface` around `control`, the platform's field or area in it without
// its own frame. What the user does in it stays the platform's. The style's
// padding, or `inside`, goes to the field, so a click there is in it.
@thread(main)
function frameField(inout tree: WindowTree, surface: ViewId, control: ViewId, box: Option<@thread(main) (field: FieldState) => Box throws NotReady>, color: Option<@thread(main) () => Color throws NotReady>, style: Option<@thread(main) () => Style throws NotReady>, unset: Style, inside: Insets, enabled: @thread(main) () => boolean throws NotReady, focused: Option<Signal<boolean>>): Framed {
  const look = tree.look;
  const rt = tree.runtime();
  const focus = focused ?? rt.signal(false);
  const state = new FieldState(focus);
  tree.bindBox(surface, move (): Box => {
    let paint = Box();
    match (in box) {
      some(own) => paint = try own(state);
      none => paint = fieldBox(look.cornerRadius(), state.focused());
    }
    const on = try enabled();
    return on ? paint : Box({ ...paint, opacity: paint.opacity * 0.4 });
  });
  const given = style;
  const padding = style;
  let node = Node.container(Style({ stack: Direction.overlay }));
  tree.bindStyle(node, Option.some(move (): Style => {
    let own = unset;
    match (in given) {
      some(read) => own = try read();
      none => {}
    }
    return Style({ ...own, padding: Insets() });
  }));
  tree.place(node, surface);
  tree.native.setBare(control, in inside);
  const text = tree.leaf(control, tree.native.measure(control), Option.none, Style({ width: Length.grow(1), height: Length.grow(1) }));
  match (padding) {
    some(read) => tree.bindBare(control, text, move (): Insets => {
      const own = try read();
      return isPadded(own.padding) ? own.padding : inside;
    });
    none => {}
  }
  tree.bindTextColor(control, color ?? (): Color => Color.label);
  node.append(text);
  return Framed({ node: node, text: text, focused: focus });
}

function isPadded(inside: Insets): boolean {
  return inside.top != 0 || inside.right != 0 || inside.bottom != 0 || inside.left != 0;
}

// A field in a theme: its edge takes the accent while the keyboard is in it.
@thread(main)
function fieldBox(corner: f32, focused: boolean): Box {
  return Box({
    background: Color.surface,
    radius: partCorner(corner),
    border: focused ? Border({ width: 2, color: Color.accent }) : Border({ width: 1 }),
    transition: Animation({ duration: 0.12 }),
  });
}

// A checkbox with its title. Two-way, as a text field's value is: the user's
// clicks set `value`, and setting it shows in the checkbox.
@thread(main)
export struct Checkbox implements View {
  value: Signal<boolean>;
  title: @thread(main) () => String throws NotReady;
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  size?: @thread(main) () => ControlSize throws NotReady;     // regular when unset
  tint?: @thread(main) () => Color throws NotReady;           // while it's on; Zapp draws one with a tint
  focused?: Signal<boolean>;   // two-way, as a TextField's
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // as a TextField's
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const checkbox = copy this;
    return mountControl(inout tree, parent, isTinted(in this.tint), move (drawn: boolean): View => CheckboxLook({ checkbox: copy checkbox, drawn: drawn }));
  }
}

@thread(main)
struct CheckboxLook implements View {
  checkbox: Checkbox;
  drawn: boolean;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    if (this.drawn) return drawnCheckbox(inout tree, parent, in this.checkbox);
    const value = this.checkbox.value;
    const settle = tree.settle;
    const control = tree.native.addToggle(parent, false, move (checked: boolean): void => {
      value.set(checked);
      settle();
    });
    const node = tree.leaf(control, tree.native.measure(control), withAttributes(this.checkbox.style, Attributes({ width: this.checkbox.width, height: this.checkbox.height })));
    tree.bindText(control, node, this.checkbox.title);
    tree.bindOn(control, this.checkbox.value);
    tree.bindControl(control, node, this.checkbox.enabled, this.checkbox.size);
    tree.bindFocus(control, this.checkbox.focused);
    tree.bindKeys(control, this.checkbox.onKey);
    tree.bindTooltip(control, this.checkbox.tooltip);
    tree.bindOpacity(control, this.checkbox.opacity);
    return node;
  }
}

@thread(main)
function isTinted(in tint: Option<@thread(main) () => Color throws NotReady>): boolean {
  match (in tint) {
    some(own) => return true;
    none => return false;
  }
}

// A checkbox in a theme: a square that fills with the accent, or its tint,
// and the title beside it.
@thread(main)
function drawnCheckbox(inout tree: WindowTree, parent: ViewId, in checkbox: Checkbox): Node {
  const look = tree.look;
  const value = checkbox.value;
  const filled = checkbox.value;
  const marked = checkbox.value;
  const shade = checkbox.tint ?? (): Color => Color.accent;
  const under = shade;
  const size = checkbox.size ?? (): ControlSize => ControlSize.regular;
  const sizeOf = size;
  const markSize = size;
  const title = checkbox.title;
  const enabled = checkbox.enabled;
  const given = withAttributes(checkbox.style, Attributes({ width: checkbox.width, height: checkbox.height }));
  const pressable = Pressable({
    onPress: move (): void => value.set(!value.peek()),
    content: move (state: PressState): View => Row({
      style: () => Style({ gap: 8, alignY: Align.center }),
      children: Array<View>(
        Column({
          style: move (): Style => {
            const asked = try size();
            const side = markOf(asked);
            return Style({ width: Length.fixed(side), height: Length.fixed(side), alignX: Align.center, alignY: Align.center });
          },
          box: move (): Box => {
            const corner = math.floor(look.cornerRadius() * 0.4 + 0.5);
            const base = Box({ background: Color.surface, border: Border({ width: 1, color: Color.tertiaryLabel }), radius: corner > 6 ? f32(6) : corner, transition: Animation({ duration: 0.12 }) });
            if (!filled.get()) return base;
            const fill = try shade();
            return Box({ ...base, background: copy fill, border: Border({ width: 1, color: copy fill }) });
          },
          children: Array<View>(Image({
            source: () => ImageSource.icon(Icon.check),
            font: move (): Font => {
              const asked = try markSize();
              return Font.system(SystemFont({ size: math.floor(markOf(asked) * 0.65 + 0.5), weight: FontWeight.bold }));
            },
            color: move (): Color => {
              if (!marked.get()) return Color.clear;
              const behind = try under();
              return inkOn(behind);
            },
          })),
        }),
        Text({
          value: title,
          font: move (): Font => {
            const asked = try sizeOf();
            return Font.text(textOf(asked));
          },
        })
      ),
    }),
    box: move (state: PressState): Box => {
      const on = try enabled();
      return Box({ radius: 4, opacity: on ? (state.pressed() ? f32(0.75) : f32(1)) : f32(0.4) });
    },
    label: checkbox.title,
    enabled: checkbox.enabled,
    focused: checkbox.focused,
    onKey: checkbox.onKey,
    tooltip: checkbox.tooltip,
    opacity: checkbox.opacity,
    style: given,
  });
  const node = pressable.mountAs(inout tree, parent, PressableRole.checkbox);
  match (tree.viewOf(node)) {
    some(view) => tree.bindOn(view, checkbox.value);
    none => {}
  }
  return node;
}

function markOf(size: ControlSize): f32 {
  return match (size) {
    small => 14;
    regular => 18;
    large => 22;
  };
}

// An on/off switch, two-way as a checkbox is. It shows no title: put a Text
// beside it. `label` names it to screen readers.
@thread(main)
export struct Switch implements View {
  value: Signal<boolean>;
  label: @thread(main) () => String throws NotReady;
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  size?: @thread(main) () => ControlSize throws NotReady;     // regular when unset
  tint?: @thread(main) () => Color throws NotReady;           // as a Checkbox's
  focused?: Signal<boolean>;   // two-way, as a TextField's
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // as a TextField's
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const toggle = copy this;
    return mountControl(inout tree, parent, isTinted(in this.tint), move (drawn: boolean): View => SwitchLook({ toggle: copy toggle, drawn: drawn }));
  }
}

@thread(main)
struct SwitchLook implements View {
  toggle: Switch;
  drawn: boolean;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    if (this.drawn) return drawnSwitch(inout tree, parent, in this.toggle);
    const value = this.toggle.value;
    const settle = tree.settle;
    const control = tree.native.addToggle(parent, true, move (checked: boolean): void => {
      value.set(checked);
      settle();
    });
    const node = tree.leaf(control, tree.native.measure(control), withAttributes(this.toggle.style, Attributes({ width: this.toggle.width, height: this.toggle.height })));
    tree.bindLabel(control, this.toggle.label);
    tree.bindOn(control, this.toggle.value);
    tree.bindControl(control, node, this.toggle.enabled, this.toggle.size);
    tree.bindFocus(control, this.toggle.focused);
    tree.bindKeys(control, this.toggle.onKey);
    tree.bindTooltip(control, this.toggle.tooltip);
    tree.bindOpacity(control, this.toggle.opacity);
    return node;
  }
}

// A switch in a theme: a track that fills with the accent, or its tint, and a
// knob that slides along it. The user can drag the knob too: it follows the
// pointer, and let go, it goes on to the end it was thrown towards, or the
// nearer one.
@thread(main)
function drawnSwitch(inout tree: WindowTree, parent: ViewId, in toggle: Switch): Node {
  const value = toggle.value;
  const filled = toggle.value;
  const along = toggle.value;
  const shade = toggle.tint ?? (): Color => Color.accent;
  const size = toggle.size ?? (): ControlSize => ControlSize.regular;
  const sizeOf = size;
  const fullSize = size;
  const dragSize = size;
  const enabled = toggle.enabled;
  const taken = toggle.enabled;
  const given = withAttributes(toggle.style, Attributes({ width: toggle.width, height: toggle.height }));
  const dragged = toggle.value;
  const slide = new Slide({ how: Animation({ duration: slideTime, curve: Curve.spring(slideBounce) }), held: false, speed: 0 });
  const knob = slide;
  const rt = tree.runtime();
  const held = rt.signal(f32(-1));   // how far along the knob is while it's dragged; -1 while it isn't
  const shown = held;
  const placed = held;
  const pressable = Pressable({
    onPress: move (): void => value.set(!value.peek()),
    onDrag: move (drag: DragState): void => {
      const asked = attempt dragSize();
      const side = match (asked) {   // how far the knob goes, too
        success(size) => markOf(size);
        failure(error) => markOf(ControlSize.regular);
      };
      const wanted = (dragged.peek() ? side : f32(0)) + drag.x;
      const at = wanted < 0 ? f32(0) : wanted > side ? side : wanted;
      let sliding = slide;
      sliding.held = !drag.ended;
      if (!drag.ended) {
        held.set(at);
        return;
      }
      // Where it would coast to in a moment decides, but for one disabled
      // while it was held.
      const works = attempt taken();
      const free = match (works) {
        success(yes) => yes;
        failure(error) => false;
      };
      const on = free ? at + drag.speedX * 0.15 > side / 2 : dragged.peek();
      const left = (on ? side : f32(0)) - at;
      const most = mostSpeed(left, slideTime) * math.toF32(1 - slideBounce);   // any faster, and it would leave the track
      sliding.speed = left * drag.speedX <= 0 ? f32(0) : (left > 0 ? drag.speedX > most : drag.speedX < most) ? most : drag.speedX;
      held.set(-1);
      if (dragged.peek() != on) dragged.set(on);
    },
    content: move (state: PressState): View => Knob({ size: size, slide: knob }),
    box: move (state: PressState): Box => {
      const base = Box({ background: Color.tertiaryLabel, radius: 99, transition: Animation({ duration: 0.15 }) });
      const works = try enabled();
      const at = shown.get();
      const opacity = works ? (state.pressed() || at >= 0 ? f32(0.75) : f32(1)) : f32(0.4);
      const asked = try fullSize();
      const on = at < 0 ? filled.get() : at > markOf(asked) / 2;
      if (!on) return Box({ ...base, opacity: opacity });
      const fill = try shade();
      return Box({ ...base, background: copy fill, opacity: opacity });
    },
    label: toggle.label,
    enabled: toggle.enabled,
    focused: toggle.focused,
    onKey: toggle.onKey,
    tooltip: toggle.tooltip,
    opacity: toggle.opacity,
    style: move (): Style => {
      let own = Style();
      match (in given) {
        some(read) => own = try read();
        none => {}
      }
      const asked = try sizeOf();
      const side = markOf(asked);
      const at = placed.get();
      const sides = at < 0 ? Insets.all(2) : Insets({ top: 2, right: 2, bottom: 2, left: 2 + at });
      return Style({ ...own, width: Length.fixed(side * 2 + 4), height: Length.fixed(side + 4), padding: sides, alignX: at < 0 && along.get() ? Align.end : Align.start });
    },
  });
  const node = pressable.mountAs(inout tree, parent, PressableRole.toggle);
  match (tree.viewOf(node)) {
    some(view) => tree.bindOn(view, toggle.value);
    none => {}
  }
  return node;
}

// Those of Apple's own switch, as measured on macOS 27.
const slideTime: f64 = 0.45;
const slideBounce: f64 = 0.28;

@thread(main)
struct Knob implements View {
  size: @thread(main) () => ControlSize throws NotReady;
  slide: Slide;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const size = this.size;
    const view = tree.native.addContainer(parent);
    tree.bindBox(view, (): Box => Box({ background: Color.rgb(Rgb({ red: 1, green: 1, blue: 1 })), radius: 99, shadow: Shadow.small }));
    const node = Node.container(Style());
    tree.bindStyle(node, Option.some(move (): Style => {
      const asked = try size();
      const side = markOf(asked);
      return Style({ width: Length.fixed(side), height: Length.fixed(side) });
    }));
    tree.place(node, view);
    tree.slide(this.slide);
    return node;
  }
}

// A horizontal slider from `min` to `max`. Two-way: dragging sets `value` as
// it goes, and setting it moves the knob.
@thread(main)
export struct Slider implements View {
  value: Signal<f64>;
  min: @thread(main) () => f64 throws NotReady = () => 0.0;
  max: @thread(main) () => f64 throws NotReady = () => 1.0;
  label?: @thread(main) () => String throws NotReady;   // what a screen reader calls it; unset, its Row's or Column's label
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  size?: @thread(main) () => ControlSize throws NotReady;     // regular when unset
  focused?: Signal<boolean>;   // two-way, as a TextField's
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // as a TextField's
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;   // unset: as wide as it can be
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const value = this.value;
    const settle = tree.settle;
    const control = tree.native.addSlider(parent, move (dragged: f64): void => {
      value.set(dragged);
      settle();
    });
    const unset = Style({ width: Length.grow(1) });
    const node = tree.leaf(control, tree.native.measure(control), withAttributes(this.style, Attributes({ width: this.width, height: this.height }), unset), unset);
    tree.bindRange(control, this.min, this.max, this.value);
    const shown = this.value;
    tree.bindValue(control, move (): f64 => shown.get());
    tree.bindControl(control, node, this.enabled, this.size);
    tree.bindAccent(control, (): ButtonKind => ButtonKind.primary);
    tree.bindName(control, this.label);
    tree.bindFocus(control, this.focused);
    tree.bindKeys(control, this.onKey);
    tree.bindTooltip(control, this.tooltip);
    tree.bindOpacity(control, this.opacity);
    return node;
  }
}

// A multi-line plain-text editor. Two-way, as a text field's value is: the
// user's edits set `value`, and setting it shows in the editor. It scrolls
// when the text is taller than it is.
@thread(main)
export struct TextArea implements View {
  value: Signal<String>;
  label?: @thread(main) () => String throws NotReady;   // what a screen reader calls it; unset, its Row's or Column's label
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  focused?: Signal<boolean>;   // two-way, as a TextField's
  box?: @thread(main) (field: FieldState) => Box throws NotReady;   // as a TextField's; dimmed while disabled
  color?: @thread(main) () => Color throws NotReady;   // its text's
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // as a TextField's
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;   // unset: fills both ways
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows, times its box's

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const area = copy this;
    return mountControl(inout tree, parent, isStyled(in this.box, in this.color), move (drawn: boolean): View => AreaLook({ area: copy area, drawn: drawn }));
  }

  internal function add(inout tree: WindowTree, parent: ViewId): ViewId {
    const edits = this.value;
    const settle = tree.settle;
    const control = tree.native.addTextArea(parent, move (in text: String): void => {
      edits.set(copy text);
      settle();
    });
    tree.bindName(control, this.label);
    tree.bindKeys(control, this.onKey);
    tree.bindTooltip(control, this.tooltip);
    return control;
  }
}

@thread(main)
struct AreaLook implements View {
  area: TextArea;
  drawn: boolean;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const unset = fills();
    if (this.drawn) {
      const surface = tree.native.addContainer(parent);
      const control = this.area.add(inout tree, surface);
      const framed = frameField(inout tree, surface, control, this.area.box, this.area.color, withAttributes(this.area.style, Attributes({ width: this.area.width, height: this.area.height }), unset), unset, Insets.axes(10, 8), this.area.enabled, this.area.focused);
      tree.bindOpacity(surface, this.area.opacity);
      tree.bindField(control, this.area.value);
      tree.bindEnabled(control, this.area.enabled);
      tree.bindFocus(control, Option.some(framed.focused));
      return framed.node;
    }
    const control = this.area.add(inout tree, parent);
    const node = tree.leaf(control, tree.native.measure(control), withAttributes(this.area.style, Attributes({ width: this.area.width, height: this.area.height }), unset), unset);
    tree.bindField(control, this.area.value);
    tree.bindEnabled(control, this.area.enabled);
    tree.bindFocus(control, this.area.focused);
    tree.bindOpacity(control, this.area.opacity);
    return node;
  }
}

// Up and down arrows that change `value` by `step`, from `min` to `max`.
// Two-way: the user's clicks set it, and setting it shows. It shows no
// number; put a Text beside it.
@thread(main)
export struct Stepper implements View {
  value: Signal<f64>;
  min: @thread(main) () => f64 throws NotReady = () => 0.0;
  max: @thread(main) () => f64 throws NotReady = () => 100.0;
  step: @thread(main) () => f64 throws NotReady = () => 1.0;
  label?: @thread(main) () => String throws NotReady;   // what a screen reader calls it; unset, its Row's or Column's label
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  size?: @thread(main) () => ControlSize throws NotReady;     // regular when unset
  focused?: Signal<boolean>;   // two-way, as a TextField's
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // as a TextField's
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const value = this.value;
    const settle = tree.settle;
    const control = tree.native.addStepper(parent, move (stepped: f64): void => {
      value.set(stepped);
      settle();
    });
    const node = tree.leaf(control, tree.native.measure(control), withAttributes(this.style, Attributes({ width: this.width, height: this.height })));
    tree.bindRange(control, this.min, this.max, this.value);
    tree.bindStep(control, this.step);
    const shown = this.value;
    tree.bindValue(control, move (): f64 => shown.get());
    tree.bindControl(control, node, this.enabled, this.size);
    tree.bindName(control, this.label);
    tree.bindFocus(control, this.focused);
    tree.bindKeys(control, this.onKey);
    tree.bindTooltip(control, this.tooltip);
    tree.bindOpacity(control, this.opacity);
    return node;
  }
}

// Picks a day. Two-way: the user's pick sets `value`, and setting it shows.
@thread(main)
export struct DatePicker implements View {
  value: Signal<CalendarDate>;
  kind: DatePickerKind = DatePickerKind.field;
  label?: @thread(main) () => String throws NotReady;   // what a screen reader calls it; unset, its Row's or Column's label
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  size?: @thread(main) () => ControlSize throws NotReady;     // regular when unset
  focused?: Signal<boolean>;   // two-way, as a TextField's
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // as a TextField's
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const value = this.value;
    const settle = tree.settle;
    const calendar = match (this.kind) {
      field => false;
      calendar => true;
    };
    const control = tree.native.addDatePicker(parent, calendar, move (in date: CalendarDate): void => {
      value.set(copy date);
      settle();
    });
    const node = tree.leaf(control, tree.native.measure(control), withAttributes(this.style, Attributes({ width: this.width, height: this.height })));
    tree.bindDate(control, this.value);
    tree.bindControl(control, node, this.enabled, this.size);
    tree.bindName(control, this.label);
    tree.bindFocus(control, this.focused);
    tree.bindKeys(control, this.onKey);
    tree.bindTooltip(control, this.tooltip);
    tree.bindOpacity(control, this.opacity);
    return node;
  }
}

export enum DatePickerKind {
  field,      // the day as text, with arrows beside it
  calendar,   // a month's days, with arrows to other months
}

// A pop-up button of `options`. `selection` is the index of the one chosen,
// two-way; past the options, none shows as chosen.
@thread(main)
export struct Picker implements View {
  selection: Signal<usize>;
  options: @thread(main) () => Array<String> throws NotReady;
  label?: @thread(main) () => String throws NotReady;   // what a screen reader calls it; unset, its Row's or Column's label
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  size?: @thread(main) () => ControlSize throws NotReady;     // regular when unset
  focused?: Signal<boolean>;   // two-way, as a TextField's
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // as a TextField's
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    return mountChoice(inout tree, parent, false, this.selection, this.options, this.enabled, this.size, this.focused, withAttributes(this.style, Attributes({ width: this.width, height: this.height })), this.label, this.onKey, this.tooltip, this.opacity);
  }
}

// A segmented control of `options`, one selected, as a Picker is.
@thread(main)
export struct Segmented implements View {
  selection: Signal<usize>;
  options: @thread(main) () => Array<String> throws NotReady;
  label?: @thread(main) () => String throws NotReady;   // what a screen reader calls it; unset, its Row's or Column's label
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  size?: @thread(main) () => ControlSize throws NotReady;     // regular when unset
  focused?: Signal<boolean>;   // two-way, as a TextField's
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // as a TextField's
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    return mountChoice(inout tree, parent, true, this.selection, this.options, this.enabled, this.size, this.focused, withAttributes(this.style, Attributes({ width: this.width, height: this.height })), this.label, this.onKey, this.tooltip, this.opacity);
  }
}

@thread(main)
function mountChoice(inout tree: WindowTree, parent: ViewId, segmented: boolean, selection: Signal<usize>, options: @thread(main) () => Array<String> throws NotReady, enabled: @thread(main) () => boolean throws NotReady, size: Option<@thread(main) () => ControlSize throws NotReady>, focused: Option<Signal<boolean>>, style: Option<@thread(main) () => Style throws NotReady>, label: Option<@thread(main) () => String throws NotReady>, onKey: Option<@thread(main) (in press: KeyPress) => boolean>, tooltip: Option<@thread(main) () => String throws NotReady>, opacity: Option<@thread(main) () => f32 throws NotReady>): Node {
  const chosen = selection;
  const settle = tree.settle;
  const control = tree.native.addChoice(parent, segmented, move (index: usize): void => {
    chosen.set(index);
    settle();
  });
  const node = tree.leaf(control, tree.native.measure(control), style);
  tree.bindChoice(control, node, options, selection);
  tree.bindControl(control, node, enabled, size);
  if (segmented) tree.bindAccent(control, () => ButtonKind.primary);
  tree.bindName(control, label);
  tree.bindFocus(control, focused);
  tree.bindKeys(control, onKey);
  tree.bindTooltip(control, tooltip);
  tree.bindOpacity(control, opacity);
  return node;
}

// How much of a task is done, from 0 to 1. Without a value it's
// indeterminate and animates while it's shown.
@thread(main)
export struct Progress implements View {
  value?: @thread(main) () => f64 throws NotReady;
  kind: ProgressKind = ProgressKind.bar;
  label?: @thread(main) () => String throws NotReady;   // what a screen reader calls it; unset, its Row's or Column's label
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;   // unset: a bar grows across, a spinner takes its own size
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const spinner = match (this.kind) {
      bar => false;
      spinner => true;
    };
    const value = this.value;
    // Borrowed: only the match below takes the closure.
    const indeterminate = match (in value) {
      some(read) => false;
      none => true;
    };
    const control = tree.native.addProgress(parent, spinner, indeterminate);
    const unset = spinner ? Style() : Style({ width: Length.grow(1) });
    const node = tree.leaf(control, tree.native.measure(control), withAttributes(this.style, Attributes({ width: this.width, height: this.height }), unset), unset);
    tree.bindName(control, this.label);
    tree.bindTooltip(control, this.tooltip);
    tree.bindOpacity(control, this.opacity);
    match (value) {
      some(read) => tree.bindValue(control, read);
      none => {}
    }
    return node;
  }
}

export enum ProgressKind {
  bar,
  spinner,
}

@thread(main)
export struct WebView implements View {
  entry: String = "";              // "web/index.html", one of the app's own files
  // A web site in place of the app's files: "https://example.com". Another value
  // goes there. Its `bridge` counts only on this url's own origin, over https or
  // on this computer, whatever sites the page goes to.
  url?: @thread(main) () => String throws NotReady;
  bridge: Bridge = Bridge();       // what the page may reach in native; empty installs nothing
  // Asked where the page may go, for each link, redirect, step back or forward
  // and new window, but not for the app's own pages, or as the app itself goes
  // to `url`. Without it, the app's page stays on the app and its web links open
  // in the browser; a web site goes where it leads, and its new windows open in
  // the browser.
  onNavigate?: @thread(main) (in going: NavigationRequest) => NavigationPolicy;
  // Answers what the app's own page asks for at its own address, before the
  // app's files do: none leaves it to them. A GET shouldn't change anything:
  // WebKit doesn't always say which page one is from.
  onRequest?: @thread(main) async (in request: PageRequest) => Option<PageResponse>;
  // Runs before each page's own scripts, on any site, in a block of its own:
  // what it leaves for the page goes on globalThis. Set when it's made.
  startScript?: String;
  focused?: Signal<boolean>;   // two-way, as a TextField's
  style?: @thread(main) () => Style throws NotReady;   // unset: fills both ways
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows
  inspectable: boolean = false;    // the user may open the dev tools in a released app, and ref.openDevTools() does
  zoom: @thread(main) () => f64 throws NotReady = () => 1;   // page zoom, like View > Zoom In in Safari
  pinchToZoom: boolean = false;    // a trackpad pinch magnifies the page
  // The page's sound plays on unheard. A Mac does this only through a private
  // API: until the app calls allowPageMuting() from zapp/private, it's heard.
  muted?: @thread(main) () => boolean throws NotReady;
  underPageColor?: Color;          // past the page's edges when it scrolls beyond them; else the page's background
  // What shows where the page paints nothing: Color.clear is what's behind it,
  // on Windows the window's own `background` and no other view. A Mac does this
  // only through a private API: until the app calls allowSeeThroughPages() from
  // zapp/private, its pages stay white. Set when it's made. Unset: the browser's.
  background?: Color;
  userAgent?: String;              // replaces WebKit's user agent
  userAgentSuffix?: String;        // added to the end of WebKit's: "MyApp/1.0"
  storage: WebStorage = WebStorage.shared;   // cookies, localStorage, IndexedDB and cache; set when it's made
  ref?: WebViewRef;                // reload, back, forward, scripts, find, print, cookies and dev tools, from native code
  // Runs each time the page has loaded and drawn; then Zapp settles. A page
  // that can't start or load, and never has, fails as a read in it would: an
  // Errored around it shows its fallback, whose retry() loads it again.
  onLoad?: @thread(main) () => void;
  // Runs when the page's web process ends (it crashed, or macOS reclaimed
  // it), which leaves the view blank; then Zapp settles. Without it, Zapp
  // loads the page again. With it, the app chooses: ref.reload(), or other
  // views in its place.
  onProcessEnded?: @thread(main) () => void;

  // A bridged page's session is bound to this window and its effects join
  // the tree's; the platform loads the page and delivers its messages.
  function mount(inout tree: WindowTree, parent: ViewId): Node {
    let session: Option<BridgeSession> = Option.none;
    if (!isEmpty(in this.bridge)) {
      let created = BridgeSession.create(in this.bridge);
      const rt = tree.rt;
      created.bind(Caller({ window: tree.native.number() }), tree.settle, move (): void => rt.requestFlush());   // a page stays in the window it mounted in
      const effects = created.effects();
      let index: usize = 0;
      while (index < effects.length) {
        tree.addEffect(effects[index]);
        index = index + 1;
      }
      session = Option.some(created);
    }
    const spec = pageSpecOf(in this);
    const settle = tree.settle;
    const page = tree.native.addWebView(parent, in spec, session, settle);
    const node = tree.leaf(page, measureNothing(), withAttributes(this.style, Attributes({ width: this.width, height: this.height }), fills()), fills());
    tree.bindPageZoom(page, this.zoom);
    tree.bindOpacity(page, this.opacity);
    match (this.muted) {
      some(read) => tree.bindPageMuted(page, read);
      none => {}
    }
    tree.bindFocus(page, this.focused);
    tree.paged = true;
    this.followLoads(inout tree, page);
    match (this.onProcessEnded) {
      some(ended) => {
        const run = ended;
        const settles = tree.settle;
        tree.native.setProcessEnded(page, move (): void => {
          run();
          settles();
        });
      }
      none => {}
    }
    match (this.ref) {
      some(handle) => {
        let ref = handle;
        const binding = ref.bind(tree, page, this.inspectable);
        // Never re-runs: its cleanup runs when the views around it go.
        const rt = tree.runtime();
        tree.addEffect(move (): void => {
          rt.onCleanup(move (): void => {
            let gone = ref;
            gone.unbind(binding);
          });
        });
      }
      none => {}
    }
    return node;
  }

  // Runs onLoad, and has a page that couldn't load fail as a read does.
  private function followLoads(inout tree: WindowTree, page: ViewId): void {
    const rt = tree.runtime();
    const loads = new Loads({ once: false, gone: false });
    const trouble = rt.signal("");
    const link = weak tree;
    const settle = tree.settle;
    const onLoad = this.onLoad;
    const entry = isSite(in this) ? "the web site" : copy this.entry;
    const seen = loads;
    const opened = began();
    const asked = copy entry;
    tree.native.setPageLoads(page, move (): void => {
      let now = seen;
      if (!now.once && opened != 0) answered(`load ${asked}`, opened);
      now.once = true;
      match (onLoad) {
        some(run) => {
          const script = drawnScript;
          const upgraded = attempt link.upgrade();
          match (upgraded) {
            success(window) => window.native.evaluateScript(page, in script, move (answer: ScriptAnswer): void => {
              if (now.gone) return;   // whatever it answers, the page has loaded
              const from = began();
              run();
              handled("onLoad", from);
              settle();
            });
            failure(error) => {}
          }
        }
        none => {}
      }
    }, move (in reason: String): void => {
      if (loads.once) return;   // what it showed stays
      console.error(`Couldn't load ${entry}: ${reason}`);
      trouble.set(copy reason);
      settle();
    });
    match (this.url) {
      some(address) => tree.bindSite(page, address, !isEmpty(in this.bridge), move (in reason: String): void => trouble.set(copy reason));
      none => {}
    }
    tree.addEffect(move (): void => {
      const reason = trouble.get();
      if (reason != "") throw NotReady.failed(copy reason);
    });
    // Never re-runs: its cleanup runs when the views around it go.
    const ends = loads;
    tree.addEffect(move (): void => {
      rt.onCleanup(move (): void => {
        let now = ends;
        now.gone = true;
      });
    });
  }
}

// Whether a page has loaded, and whether its view is gone.
@thread(main)
class Loads {
  once: boolean;
  gone: boolean;
}

const DEV = !build.release;

// What a page's script threw, or why it didn't run.
export struct ScriptError {
  message: String;
}

// Why a page couldn't be saved as a PDF.
export struct PrintError {
  message: String;
}

// A handle for acting on a WebView's page: make one, pass it as WebView.ref,
// and call it from callbacks. While no WebView holds it, before it shows,
// after it goes or after its window closes, its calls do nothing, a find has no
// matches, and evaluate, savePDF and the calls for cookies throw. A ref given
// to two WebViews acts on the last one shown.
@thread(main)
export class WebViewRef {
  private tree: Option<Weak<WindowTree>>;
  private page: ViewId;
  private inspectable: boolean;
  private binding: usize;   // which mount bound it, so an older one's cleanup leaves a newer one
  private searches: Searches;

  constructor() {
    this.tree = Option.none;
    this.page = ViewId({ index: 0 });
    this.inspectable = false;
    this.binding = 0;
    this.searches = new Searches(Option.none);
  }

  internal function bind(inout this, tree: WindowTree, page: ViewId, inspectable: boolean): usize {
    this.tree = Option.some(weak tree);
    this.page = page;
    this.inspectable = inspectable;
    this.binding = this.binding + 1;
    const link = weak tree;
    giveUp(this.searches);
    this.searches = new Searches(Option.some(move (in text: String, step: PageFind, done: @thread(main) (found: PageMatches) => void): void => {
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(window) => window.native.findInPage(page, in text, step, done);
        failure(error) => {}
      }
    }));
    return this.binding;
  }

  internal function unbind(inout this, binding: usize): void {
    if (binding != this.binding) return;
    this.tree = Option.none;
    giveUp(this.searches);
    this.searches = new Searches(Option.none);
  }

  function reload(): void {
    this.act(PageAction.reload);
  }

  // Back or forward through the pages it has shown; with nowhere to go, nothing.
  function goBack(): void {
    this.act(PageAction.back);
  }

  function goForward(): void {
    this.act(PageAction.forward);
  }

  // Shows the system's print dialog for the page.
  function print(): void {
    this.act(PageAction.print);
  }

  // Writes the page to the file at `path` as a PDF, in pages as on paper, over
  // what's there.
  async function savePDF(path: String): void throws PrintError {
    const { sender, receiver } = Channel<String>.oneshot();
    if (!this.save(in path, sender)) throw PrintError({ message: "No page is showing." });
    const got = await receiver.receive();
    match (got) {
      some(trouble) => if (trouble != "") throw PrintError({ message: trouble });
      none => throw PrintError({ message: "The page went before it was saved." });
    }
  }

  // Finds `text` in the page, whatever its case, marks it and scrolls to it. It
  // stays at the match it's at while that still fits, as when the user types
  // another letter, and "" ends the find. The keyboard stays where it is.
  // Windows and Linux mark every match, a Mac the one it's at.
  async function find(text: String): PageMatches {
    return await this.seek(move text, PageFind.text);
  }

  // The match after or before this one, with the last find's text. After the
  // last match comes the first.
  async function findNext(): PageMatches {
    const text = this.searches.lastText();
    return await this.seek(text, PageFind.next);
  }

  async function findPrevious(): PageMatches {
    const text = this.searches.lastText();
    return await this.seek(text, PageFind.previous);
  }

  // Ends the find, and takes its marks off the page.
  function stopFinding(): void {
    const searches = this.searches;
    let all = searches;
    all.add("", PageFind.text, (found: PageMatches): void => {});
    search(searches);
  }

  // Runs `script` in the page, with the page's own globals, as the body of an
  // async function: `return` gives the value and `await` waits for a promise.
  // Answers with the JSON text of the value, "null" for none, ready for
  // json.decode.
  async function evaluate(script: String): String throws ScriptError {
    const { sender, receiver } = Channel<ScriptAnswer>.oneshot();
    if (!this.send(in script, sender)) throw ScriptError({ message: "No page is showing." });
    const got = await receiver.receive();
    match (got) {
      some(answer) => {
        match (answer) {
          returned(json) => return json;
          failed(message) => throw ScriptError({ message: message });
        }
      }
      none => throw ScriptError({ message: "The page went before it answered." });
    }
  }

  // The cookies a request to `url` carries: "https://example.com/app". Also
  // the ones hidden from the page's scripts. Every WebView with the same
  // `storage` has the same ones.
  async function cookies(url: String): Array<Cookie> throws CookieError {
    const refused = refusedAddress(in url);
    if (refused != "") throw CookieError({ message: refused });
    const answer = try await this.ask(url, CookieStep.read);
    const { found } = move answer;
    return found;
  }

  // Sets a cookie as the server at `url` would, over one with the same name,
  // domain and path. The next request has it. A maxAge of 0 deletes it.
  async function setCookie(url: String, cookie: Cookie): void throws CookieError {
    const refused = refusedCookie(in url, in cookie);
    if (refused != "") throw CookieError({ message: refused });
    const answer = try await this.ask(url, CookieStep.set(cookie));
  }

  // Deletes the cookies called `name` that a request to `url` carries, if any.
  async function deleteCookie(url: String, name: String): void throws CookieError {
    const refused = refusedAddress(in url);
    if (refused != "") throw CookieError({ message: refused });
    const answer = try await this.ask(url, CookieStep.drop(name));
  }

  // Shows the browser's dev tools for the page: in a window of their own on a
  // Mac and Windows, and on Linux inside the page where it has the room. In a released app the WebView
  // has to be `inspectable`, and a Mac does this only through a private API:
  // call allowPageDevTools() from zapp/private before the first window.
  function openDevTools(): void {
    match (in this.tree) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(tree) => {
            if (this.inspectable || DEV) tree.native.showDevTools(this.page);
            else console.error("zapp: openDevTools() did nothing: in a released app the WebView needs `inspectable`.");
          }
          failure(error) => {}
        }
      }
      none => {}
    }
  }

  private async function ask(url: String, step: CookieStep): CookieAnswer throws CookieError {
    const { sender, receiver } = Channel<CookieAnswer>.oneshot();
    if (!this.askNative(in url, in step, sender)) throw CookieError({ message: "No page is showing." });
    const got = await receiver.receive();
    match (got) {
      some(answer) => {
        if (answer.trouble != "") throw CookieError({ message: copy answer.trouble });
        return answer;
      }
      none => throw CookieError({ message: "The page went before it answered." });
    }
  }

  private function askNative(in url: String, in step: CookieStep, sender: OneshotSender<CookieAnswer>): boolean {
    match (in this.tree) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(tree) => {
            tree.native.askCookies(this.page, in url, in step, move (answer: CookieAnswer): void => {
              const sent = attempt sender.send(copy answer);
              match (sent) {
                success => {}
                failure(_) => {}   // nobody waits: the call was cancelled
              }
            });
            return true;
          }
          failure(error) => return false;
        }
      }
      none => return false;
    }
  }

  private async function seek(text: String, step: PageFind): PageMatches {
    const { sender, receiver } = Channel<PageMatches>.oneshot();
    const searches = this.searches;
    let all = searches;
    all.add(text, step, move (found: PageMatches): void => {
      const sent = attempt sender.send(copy found);
      match (sent) {
        success => {}
        failure(_) => {}   // nobody waits: the call was cancelled
      }
    });
    search(searches);
    const got = await receiver.receive();
    return got ?? PageMatches();
  }

  private function save(in path: String, sender: OneshotSender<String>): boolean {
    match (in this.tree) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(tree) => {
            tree.native.savePage(this.page, in path, move (in trouble: String): void => {
              const sent = attempt sender.send(copy trouble);
              match (sent) {
                success => {}
                failure(_) => {}
              }
            });
            return true;
          }
          failure(error) => return false;
        }
      }
      none => return false;
    }
  }

  private function act(action: PageAction): void {
    match (in this.tree) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(tree) => tree.native.pageAction(this.page, action);
          failure(error) => {}
        }
      }
      none => {}
    }
  }

  private function send(in script: String, sender: OneshotSender<ScriptAnswer>): boolean {
    match (in this.tree) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(tree) => {
            tree.native.evaluateScript(this.page, in script, move (answer: ScriptAnswer): void => {
              const sent = attempt sender.send(copy answer);
              match (sent) {
                success => {}
                failure(_) => {}   // nobody waits: the call was cancelled
              }
            });
            return true;
          }
          failure(error) => return false;
        }
      }
      none => return false;
    }
  }
}

// A tab of Tabs: its label, and what `content` makes, built the first time
// the tab is selected.
@thread(main)
export struct Tab {
  label: @thread(main) () => String throws NotReady;
  content: @thread(main) () => View;
}

// A native tab view with a tab for each of `tabs`, showing the one at
// `selection`; selecting a tab sets `selection`. A tab's content is built
// the first time its tab is selected and kept, with its state, until the
// tabs go. The tab view fills its parent; the content fills the tab view's
// content area.
@thread(main)
export struct Tabs implements View {
  selection: Signal<usize>;
  tabs: Array<Tab> = Array<Tab>();

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const chosen = this.selection;
    const settle = tree.settle;
    const tabView = tree.native.addTabs(parent, move (index: usize): void => {
      chosen.set(index);
      settle();
    });
    const node = Node.leaf(Style({ width: Length.grow(1), height: Length.grow(1) }), measureNothing());
    tree.place(node, tabView);
    const opened = new OpenedTabs({ views: Array<ViewId>(), builds: Array<@thread(main) () => View>(), mounted: Array<Option<Mounted>>() });
    let adding = opened;
    for (const tab of this.tabs) {
      const view = tree.native.addTab(tabView);
      tree.bindTabLabel(view, tab.label);
      adding.views.push(view);
      adding.builds.push(tab.content);
      adding.mounted.push(Option.none);
    }
    const link = weak tree;
    const selection = this.selection;
    const state = opened;
    tree.addEffect(move (): void => {
      const index = selection.get();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(live) => {
          let window = live;
          window.native.setSelection(tabView, index);
          let current = state;
          current.open(inout window, index);
        }
        failure(error) => {}
      }
    });
    // Never re-runs: its cleanup stops what the tabs show when the views
    // around them go.
    const rt = tree.runtime();
    const closes = weak tree;
    const closing = opened;
    tree.addEffect(move (): void => {
      rt.onCleanup(move (): void => {
        const upgraded = attempt closes.upgrade();
        match (upgraded) {
          success(live) => {
            let window = live;
            let current = closing;
            current.close(inout window);
          }
          failure(error) => {}
        }
      });
    });
    return node;
  }
}

// A Tabs' tab views, and what each shows once its tab has been selected.
@thread(main)
class OpenedTabs {
  views: Array<ViewId>;
  builds: Array<@thread(main) () => View>;
  mounted: Array<Option<Mounted>>;

  // Builds the content of the tab at `index` the first time it's selected.
  function open(inout this, inout tree: WindowTree, index: usize): void {
    if (index >= this.views.length) return;
    match (in this.mounted[index]) {
      some(mounted) => return;
      none => {}
    }
    this.mounted[index] = Option.some(tree.mountRow(this.builds[index], this.views[index]));
  }

  function close(inout this, inout tree: WindowTree): void {
    for (const opened of this.mounted) {
      match (opened) {
        some(mounted) => tree.unmount(in mounted);
        none => {}
      }
    }
    this.mounted = Array<Option<Mounted>>();
  }
}

// Side-by-side panes with draggable dividers. The split fills its parent; the
// platform sizes the panes and drags the dividers.
@thread(main)
export struct Split implements View {
  panes: Array<View> = Array<View>();
  // The first pane starts this wide and keeps its width when the split
  // resizes. Unset, every pane shares the width.
  firstWidth?: f32;
  // No pane gets narrower than this, by a drag or as the split resizes. A
  // split too narrow for that gives its panes equal widths.
  minPaneWidth: f32 = 0;
  // A divider in this color while the pointer is on it or the user drags it.
  // Unset, it looks the same as ever.
  dividerHighlight?: @thread(main) () => Color throws NotReady;

  // Panes without a width start at 0 and share what's left.
  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const holdsFirst = match (this.firstWidth) {
      some(width) => this.panes.length > 0;
      none => false;
    };
    const splitView = tree.native.addSplit(parent, holdsFirst, this.minPaneWidth);
    const node = Node.leaf(Style({ width: Length.grow(1), height: Length.grow(1) }), measureNothing());
    tree.place(node, splitView);
    let index: usize = 0;
    while (index < this.panes.length) {
      let width: f32 = 0;
      if (index == 0) {
        match (this.firstWidth) {
          some(first) => width = first;
          none => {}
        }
      }
      tree.mountPane(in this.panes[index], splitView, width);
      index = index + 1;
    }
    match (this.dividerHighlight) {
      some(color) => tree.bindDividerHighlight(splitView, color);
      none => {}
    }
    return node;
  }
}

// What the platform makes a WebView's page with.
@thread(main)
function isSite(in web: WebView): boolean {
  match (in web.url) {
    some(address) => return true;
    none => return false;
  }
}

@thread(main)
internal function pageSpecOf(in web: WebView): PageSpec {
  return PageSpec({
    entry: isSite(in web) ? "" : copy web.entry,
    startScript: copy web.startScript,
    asks: web.onNavigate,
    answers: web.onRequest,
    inspectable: web.inspectable,
    pinchToZoom: web.pinchToZoom,
    underPageColor: web.underPageColor,
    background: web.background,
    userAgent: copy web.userAgent,
    userAgentSuffix: copy web.userAgentSuffix,
    storage: copy web.storage,
  });
}

// The layout of a view that fills both ways unless its style says otherwise.
function fills(): Style {
  return Style({ width: Length.grow(1), height: Length.grow(1) });
}

@thread(main)
function measureNothing(): Measure {
  return Measure.create((proposal: Proposal): Size => Size({ width: 0, height: 0 }));
}
