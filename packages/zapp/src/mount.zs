// A window's mounted views. Each View mounts itself into the tree: a native
// view through the window's NativeWindow, one layout node, and effects for
// its reactive props. After every callback Zapp dispatches, the app flushes
// the runtime, whose effects set the native views, and each tree lays out
// what changed.

import { thread } from "std/thread";
import { Align, Frame, Length, Measure, Node, Proposal, Size, Stack as Direction, Style, layout } from "layout";
import { NotReady, Owner, Runtime, Signal } from "signals";
import { Box, ButtonKind, Color, ControlSize, Font, NativeWindow, TextAlign, ViewId } from "./host.zs";
import { MenuItem } from "./menu.zs";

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
  applied: Frame;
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

// What mountLater's root makes: a class, so its closure may set it.
@thread(main)
class Built {
  node: Node;
}

// A tree laid out at its view's full size: the window's content, or a split
// pane, whose size the platform sets. Or a scroll's content, laid out at the
// scroll's visible width and its own height.
struct LayoutRoot {
  node: Node;
  view: ViewId;
  scroll: Option<Scrolling>;
}

// A scroll whose content is a layout root, and what arrange keeps to hold
// its anchor: at the anchor edge, the scroll stays there; scrolled away, the
// view at the top of what's on screen stays put.
@thread(main)
class Scrolling {
  scroll: ViewId;
  content: ViewId;
  bottom: boolean;   // anchored at the bottom, else the top
  width: f32;        // the content's size last set
  height: f32;
  visible: f32;      // the visible height the root's style was last set for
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
  arranging: boolean;
  rt: Runtime;                     // the app's: views that keep state make their signals in it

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
      arranging: false,
      rt: rt,
    });
  }

  // The window's content fills it: its fit axes grow.
  function mountContent(inout this, in view: View): void {
    const content = this.native.content();
    const root = Node.container(Style({ stack: Direction.overlay, width: Length.grow(1), height: Length.grow(1) }));
    this.roots.push(LayoutRoot({ node: root, view: content, scroll: Option.none }));
    let top = view.mount(inout this, content);
    top.setStyle(filling(top.style()));
    root.append(top);
  }

  // Effects reach the tree through a weak link, as native callbacks do.
  function bindTitle(inout this, title: @thread(main) () => String): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const text = title();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setTitle(in text);
        failure(error) => {}
      }
    });
  }

  // Two-way: the window writes each signal when the user changes it, and
  // setting one moves the window, when it differs from what the window shows.
  // focused has no effect: setting it doesn't take focus.
  function bindState(inout this, fullscreen: Option<Signal<boolean>>, minimized: Option<Signal<boolean>>, zoomed: Option<Signal<boolean>>, focused: Option<Signal<boolean>>): void {
    match (in fullscreen) {
      some(signal) => {
        const wanted = signal;
        const link = weak this;
        this.effects.items.push(move (): void => {
          const want = wanted.get();
          const upgraded = attempt link.upgrade();
          match (upgraded) {
            success(tree) => {
              if (want != tree.native.state().fullscreen) tree.native.setFullscreen(want);
            }
            failure(error) => {}
          }
        });
      }
      none => {}
    }
    match (in minimized) {
      some(signal) => {
        const wanted = signal;
        const link = weak this;
        this.effects.items.push(move (): void => {
          const want = wanted.get();
          const upgraded = attempt link.upgrade();
          match (upgraded) {
            success(tree) => {
              if (want != tree.native.state().minimized) tree.native.setMinimized(want);
            }
            failure(error) => {}
          }
        });
      }
      none => {}
    }
    match (in zoomed) {
      some(signal) => {
        const wanted = signal;
        const link = weak this;
        this.effects.items.push(move (): void => {
          const want = wanted.get();
          const upgraded = attempt link.upgrade();
          match (upgraded) {
            success(tree) => {
              if (want != tree.native.state().zoomed) tree.native.setZoomed(want);
            }
            failure(error) => {}
          }
        });
      }
      none => {}
    }
    this.fullscreen = fullscreen;
    this.minimized = minimized;
    this.zoomed = zoomed;
    this.focused = focused;
  }

  // Lays the tree out when the platform resizes it, updates the state
  // signals when the window changes, and calls `closed` when it closes.
  function listen(inout this, closed: @thread(main) (tree: WindowTree) => void): void {
    const arranges = weak this;
    const closes = weak this;
    const changes = weak this;
    this.native.listen(
      move (): void => arrangeTree(in arranges),
      move (): void => {
        const upgraded = attempt closes.upgrade();
        match (upgraded) {
          success(tree) => closed(tree);
          failure(error) => {}
        }
      },
      move (): void => {
        const upgraded = attempt changes.upgrade();
        match (upgraded) {
          success(tree) => tree.stateChanged();
          failure(error) => {}
        }
      }
    );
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
  function stateChanged(): void {
    const now = this.native.state();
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
    if (changed) {
      this.settle();
    }
  }

  // Lays out each root at its view's size and the backing scale, then sets
  // the frames that changed. Setting a split's frame makes the platform size
  // its panes, so a pane is laid out after the root holding its split.
  function arrange(inout this): void {
    if (this.arranging) return;    // a pane resized by the frames this pass sets
    this.arranging = true;
    const scale = this.native.scale();
    let index: usize = 0;
    while (index < this.roots.length) {
      const root = this.roots[index].node;
      const scroll = this.roots[index].scroll;
      match (scroll) {
        some(scrolling) => this.arrangeScroll(root, scrolling, scale);
        none => {
          const size = this.native.size(this.roots[index].view);
          layout(root, Proposal({ width: size.width, height: size.height }), scale);
          this.applyFrames();
        }
      }
      index = index + 1;
    }
    this.arranging = false;
  }

  // Lays out a scroll's content at its visible width and its own height, at
  // least the visible height, then scrolls to hold the anchor.
  function arrangeScroll(inout this, root: Node, scrolling: Scrolling, scale: f32): void {
    const visible = this.native.visibleRect(scrolling.scroll);
    // Where the bottom was before a resize moved it: the top stays put.
    const shown = scrolling.visible < 0 ? visible.height : scrolling.visible;
    const atEdge = scrolling.bottom ? visible.y + shown >= scrolling.height - 0.5 : visible.y <= 0.5;
    let anchor = Array<Node>();
    let below: f32 = 0;    // the anchor's distance below the visible top
    if (!atEdge) {
      anchor = anchorChain(root, visible.y);
      match (chainY(in anchor)) {
        some(y) => below = y - visible.y;
        none => {}
      }
    }
    let state = scrolling;
    if (visible.height != scrolling.visible) {
      let content = root;
      content.setStyle(Style({
        stack: Direction.column,
        width: Length.grow(1),
        minHeight: visible.height,
        alignY: scrolling.bottom ? Align.end : Align.start,
      }));
      state.visible = visible.height;
    }
    const size = layout(root, Proposal({ width: visible.width }), scale);
    if (size.width != scrolling.width || size.height != scrolling.height) {
      this.native.setFrame(scrolling.content, Frame({ x: 0, y: 0, width: size.width, height: size.height }));
      state.width = size.width;
      state.height = size.height;
    }
    this.applyFrames();
    const most: f32 = size.height > visible.height ? size.height - visible.height : f32(0);
    let target = visible.y;
    if (atEdge) {
      if (scrolling.bottom) target = most;
    } else {
      match (chainY(in anchor)) {
        some(y) => target = y - below;
        none => {}
      }
    }
    if (target > most) target = most;
    if (target < 0) target = 0;
    const now = this.native.visibleRect(scrolling.scroll).y;
    if (target - now > 0.5 || now - target > 0.5) this.native.scrollTo(scrolling.scroll, target);
  }

  // Frames are relative to the parent node, and every node with children has
  // a native view, so they apply directly.
  function applyFrames(inout this): void {
    let index: usize = 0;
    while (index < this.placed.length) {
      const frame = this.placed[index].node.frame();
      if (!sameFrame(frame, this.placed[index].applied)) {
        this.native.setFrame(this.placed[index].view, frame);
        this.placed[index].applied = frame;
      }
      index = index + 1;
    }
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

  // A sidebar is a column drawn with the sidebar material.
  function mountStack(inout this, in children: Array<View>, style: Style, box: Option<@thread(main) () => Box throws NotReady>, contextMenu: Option<@thread(main) () => Array<MenuItem>>, direction: Direction, parent: ViewId, sidebar: boolean): Node {
    const container = this.native.addContainer(parent, sidebar);
    this.attachMenu(container, contextMenu);
    match (box) {
      some(paint) => this.bindBox(container, paint);
      none => {}
    }
    let node = Node.container(Style({ ...style, stack: direction }));
    this.place(node, container);
    let index: usize = 0;
    while (index < children.length) {
      const child = children[index].mount(inout this, container);
      node.append(child);
      index = index + 1;
    }
    return node;
  }

  // Sets the view's text to each value: a text's value or a button's title.
  // The node is remeasured when it changes.
  function bindText(inout this, view: ViewId, node: Node, value: @thread(main) () => String throws NotReady): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const text = try value();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => {
          if (tree.native.setText(view, in text)) {
            let changed = node;
            changed.invalidate();
          }
        }
        failure(error) => {}
      }
    });
  }

  function bindEnabled(inout this, view: ViewId, enabled: @thread(main) () => boolean throws NotReady): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = try enabled();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setEnabled(view, value);
        failure(error) => {}
      }
    });
  }

  // Shows the signal's value in a text field.
  function bindField(inout this, view: ViewId, value: Signal<String>): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const text = value.get();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setFieldText(view, in text);
        failure(error) => {}
      }
    });
  }

  // Shows the signal's value in a toggle.
  function bindOn(inout this, view: ViewId, value: Signal<boolean>): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const checked = value.get();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setOn(view, checked);
        failure(error) => {}
      }
    });
  }

  // Shows each value in a slider or a progress.
  function bindValue(inout this, view: ViewId, value: @thread(main) () => f64 throws NotReady): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const shown = try value();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setValue(view, shown);
        failure(error) => {}
      }
    });
  }

  // Shows each list of options in a choice, with the signal's selection;
  // new options remeasure it.
  function bindChoice(inout this, view: ViewId, node: Node, options: @thread(main) () => Array<String> throws NotReady, selection: Signal<usize>): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const list = try options();
      const index = selection.get();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => {
          if (tree.native.setOptions(view, in list)) {
            let changed = node;
            changed.invalidate();
          }
          tree.native.setSelection(view, index);
        }
        failure(error) => {}
      }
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
  function bindBox(inout this, view: ViewId, box: @thread(main) () => Box throws NotReady): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const paint = try box();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setBox(view, in paint);
        failure(error) => {}
      }
    });
  }

  // Sets a text's font to each value; the node is remeasured.
  function bindFont(inout this, view: ViewId, node: Node, font: @thread(main) () => Font throws NotReady): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = try font();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => {
          tree.native.setFont(view, in value);
          let changed = node;
          changed.invalidate();
        }
        failure(error) => {}
      }
    });
  }

  function bindTextColor(inout this, view: ViewId, color: @thread(main) () => Color throws NotReady): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = try color();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setTextColor(view, in value);
        failure(error) => {}
      }
    });
  }

  function bindTextAlign(inout this, view: ViewId, align: @thread(main) () => TextAlign throws NotReady): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = try align();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setTextAlign(view, value);
        failure(error) => {}
      }
    });
  }

  function bindSelectable(inout this, view: ViewId, selectable: @thread(main) () => boolean throws NotReady): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = try selectable();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setSelectable(view, value);
        failure(error) => {}
      }
    });
  }

  function runtime(): Runtime {
    return this.rt;
  }

  // What a screen reader calls the view.
  function bindLabel(inout this, view: ViewId, label: @thread(main) () => String throws NotReady): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = try label();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setAccessibilityLabel(view, in value);
        failure(error) => {}
      }
    });
  }

  // A line limit changes the text's measured size.
  function bindLines(inout this, view: ViewId, node: Node, lines: @thread(main) () => u32 throws NotReady): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = try lines();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => {
          tree.native.setLines(view, value);
          let changed = node;
          changed.invalidate();
        }
        failure(error) => {}
      }
    });
  }

  // A button's kind and size change its measured size.
  function bindButtonKind(inout this, view: ViewId, node: Node, kind: @thread(main) () => ButtonKind throws NotReady): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = try kind();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => {
          tree.native.setButtonKind(view, value);
          let changed = node;
          changed.invalidate();
        }
        failure(error) => {}
      }
    });
  }

  function bindControlSize(inout this, view: ViewId, node: Node, size: @thread(main) () => ControlSize throws NotReady): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = try size();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => {
          tree.native.setControlSize(view, value);
          let changed = node;
          changed.invalidate();
        }
        failure(error) => {}
      }
    });
  }

  function bindTint(inout this, view: ViewId, color: @thread(main) () => Color throws NotReady): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = try color();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setTint(view, in value);
        failure(error) => {}
      }
    });
  }

  // An effect created with the window's, under its root owner.
  function addEffect(inout this, effect: @thread(main) () => void throws NotReady): void {
    this.effects.items.push(effect);
  }

  // Mounts what `build` makes into `parent` while the window is open, at
  // `index` among `fragment`'s children. It builds and mounts untracked,
  // under an owner of its own: what it creates stops when it's unmounted, not
  // when the effect that mounts it re-runs. Its effects run at this flush.
  function mountLater(inout this, build: @thread(main) () => View, parent: ViewId, fragment: Node, index: usize): Mounted {
    const outer = this.effects;
    const effects = new Effects({ items: Array<@thread(main) () => void throws NotReady>() });
    this.effects = effects;
    const built = new Built({ node: Node.fragment() });
    const self = this;
    const rt = this.rt;
    const owner = rt.root(move (): void => {
      let tree = self;
      const view = build();
      let into = built;
      into.node = view.mount(inout tree, parent);
      let next: usize = 0;
      while (next < effects.items.length) {
        rt.effect(effects.items[next]);
        next = next + 1;
      }
    });
    this.effects = outer;
    const node = built.node;
    // A fragment that fills (a window's, a pane's or a scroll's content) is
    // never laid out itself, so what it shows takes its fill.
    const passed = fragment.style();
    const own = node.style();
    let styled = node;
    styled.setStyle(Style({ ...own, width: isFit(own.width) ? passed.width : own.width, height: isFit(own.height) ? passed.height : own.height }));
    let holder = fragment;
    holder.insert(node, index);
    let top: Option<ViewId> = Option.none;
    let position: usize = 0;
    while (position < this.placed.length) {
      if (this.placed[position].node == node) top = Option.some(this.placed[position].view);
      position = position + 1;
    }
    return new Mounted({ node: node, fragment: fragment, view: top, owner: owner });
  }

  // Stops what `mounted` runs, then takes it out of its fragment and its
  // native views out of the window.
  function unmount(inout this, in mounted: Mounted): void {
    mounted.owner.dispose();
    const node = mounted.node;
    let holder = mounted.fragment;
    holder.remove(node);
    match (mounted.view) {
      some(view) => {
        const removed = this.native.removeView(view);
        let placed = Array<Placed>();
        let index: usize = 0;
        while (index < this.placed.length) {
          if (!among(this.placed[index].view, in removed)) placed.push(Placed({ node: this.placed[index].node, view: this.placed[index].view, applied: this.placed[index].applied }));
          index = index + 1;
        }
        this.placed = move placed;
        let roots = Array<LayoutRoot>();
        index = 0;
        while (index < this.roots.length) {
          if (!among(this.roots[index].view, in removed)) roots.push(LayoutRoot({ node: this.roots[index].node, view: this.roots[index].view, scroll: this.roots[index].scroll }));
          index = index + 1;
        }
        this.roots = move roots;
      }
      none => {}
    }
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
    const filled = filling(top.style());
    top.setStyle(Style({ ...filled, width: Length.grow(1) }));
    root.append(top);
  }

  // A scroll in `parent`, sized by `style`, and `content` in it. The content
  // is its own layout root, as wide as the scroll's visible area; a fit width
  // fills it.
  function mountScroll(inout this, in content: View, bottom: boolean, style: Style, parent: ViewId): Node {
    const scroll = this.native.addScroll(parent);
    const node = Node.leaf(style, Measure.create((proposal: Proposal): Size => Size({ width: 0, height: 0 })));
    this.place(node, scroll);
    const document = this.native.addScrollContent(scroll);
    let root = Node.container(Style({ stack: Direction.column, width: Length.grow(1) }));
    const scrolling = new Scrolling({ scroll: scroll, content: document, bottom: bottom, width: -1, height: 0, visible: -1 });
    this.roots.push(LayoutRoot({ node: root, view: document, scroll: Option.some(scrolling) }));
    let top = content.mount(inout this, document);
    const own = top.style();
    top.setStyle(Style({ ...own, width: isFit(own.width) ? Length.grow(1) : own.width }));
    root.append(top);
    return node;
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
    this.placed.push(Placed({ node: node, view: view, applied: Frame({ x: -1, y: -1, width: -1, height: -1 }) }));
  }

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

function among(view: ViewId, in views: Array<ViewId>): boolean {
  let index: usize = 0;
  while (index < views.length) {
    if (views[index].index == view.index) return true;
    index = index + 1;
  }
  return false;
}

// From `root` down, at each level the first child that reaches below `y`:
// the most specific view at the top of what's on screen.
@thread(main)
function anchorChain(root: Node, y: f32): Array<Node> {
  let chain = Array<Node>(root);
  let node = root;
  let origin: f32 = 0;
  let deeper = true;
  while (deeper) {
    deeper = false;
    const children = node.laidChildren();
    let index: usize = 0;
    while (index < children.length && !deeper) {
      const frame = children[index].frame();
      if (origin + frame.y + frame.height > y) {
        node = children[index];
        chain.push(node);
        origin = origin + frame.y;
        deeper = true;
      }
      index = index + 1;
    }
  }
  return chain;
}

// Where the chain's last node is in its root now; none once a layout has
// taken it out from under the one before it.
@thread(main)
function chainY(in chain: Array<Node>): Option<f32> {
  if (chain.length < 2) return Option.none;
  let y: f32 = 0;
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
    y = y + chain[index].frame().y;
    index = index + 1;
  }
  return Option.some(y);
}

@thread(main)
function report(in signal: Signal<boolean>, actual: boolean): boolean {
  if (signal.get() == actual) return false;
  signal.set(actual);
  return true;
}

function filling(style: Style): Style {
  return Style({
    ...style,
    width: isFit(style.width) ? Length.grow(1) : style.width,
    height: isFit(style.height) ? Length.grow(1) : style.height,
  });
}

function isFit(length: Length): boolean {
  match (length) {
    fit => {
      return true;
    }
    fixed(points) => {
      return false;
    }
    grow(weight) => {
      return false;
    }
  }
}

function sameFrame(left: Frame, right: Frame): boolean {
  return left.x == right.x && left.y == right.y && left.width == right.width && left.height == right.height;
}
