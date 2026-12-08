// A window's mounted views. Each View mounts itself into the tree: a native
// view through the window's NativeWindow, one layout node, and effects for
// its reactive props. After every callback Zapp dispatches, the app flushes
// the runtime, whose effects set the native views, and each tree lays out
// what changed.

import { thread } from "std/thread";
import { Frame, Length, Node, Proposal, Stack as Direction, Style, layout } from "layout";
import { Owner, Runtime, Signal } from "signals";
import { Box, ButtonKind, Color, ControlSize, Font, NativeWindow, TextAlign, ViewId } from "./host.zs";
import { MenuItem } from "./menu.zs";

// What an app describes a window's content with. A kind makes its native
// view in `parent` through the tree, places its layout node, binds its
// reactive props, and returns the node. view.zs has Zapp's kinds. Declared
// here because its requirement names WindowTree, and imports can't cycle.
export trait View on thread.main {
  function mount(inout tree: WindowTree, parent: ViewId): Node;
}

// The effects a mount collects, created under the window's root owner once
// the tree is built. A plain class, so the root's closure may hold it.
class Effects on thread.main {
  items: Array<() => void on thread.main>;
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
export class Mounted on thread.main {
  node: Node;
  fragment: Node;
  view: Option<ViewId>;
  owner: Owner;
}

// What mountLater's root makes: a class, so its closure may set it.
class Built on thread.main {
  node: Node;
}

// A tree laid out at its view's full size: the window's content, or a split
// pane, whose size the platform sets.
struct LayoutRoot {
  node: Node;
  view: ViewId;
}

// Everything Z owns for one window. Native views reach it only through
// weak links in their callbacks.
export class WindowTree on thread.main {
  native: NativeWindow;
  roots: Array<LayoutRoot>;        // the content first, then panes, outer first
  placed: Array<Placed>;
  effects: Effects;
  owner: Option<Owner>;
  settle: () => void on thread.main;   // after any callback that may have written signals
  quit: () => void on thread.main;
  fullscreen: Option<Signal<boolean>>;
  minimized: Option<Signal<boolean>>;
  zoomed: Option<Signal<boolean>>;
  focused: Option<Signal<boolean>>;
  arranging: boolean;
  rt: Runtime;                     // the app's: views that keep state make their signals in it

  static function create(native: NativeWindow, rt: Runtime, settle: () => void on thread.main, quit: () => void on thread.main): WindowTree {
    return new WindowTree({
      native: native,
      roots: Array<LayoutRoot>(),
      placed: Array<Placed>(),
      effects: new Effects({ items: Array<() => void on thread.main>() }),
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
    this.roots.push(LayoutRoot({ node: root, view: content }));
    let top = view.mount(inout this, content);
    top.setStyle(filling(top.style()));
    root.append(top);
  }

  // Effects reach the tree through a weak link, as native callbacks do.
  function bindTitle(inout this, title: () => String on thread.main): void {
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
  function listen(inout this, closed: (tree: WindowTree) => void on thread.main): void {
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
      const size = this.native.size(this.roots[index].view);
      layout(this.roots[index].node, Proposal({ width: size.width, height: size.height }), scale);
      this.applyFrames();
      index = index + 1;
    }
    this.arranging = false;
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
  function mountStack(inout this, in children: Array<View>, style: Style, box: Option<() => Box on thread.main>, contextMenu: Option<() => Array<MenuItem> on thread.main>, direction: Direction, parent: ViewId, sidebar: boolean): Node {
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
  function bindText(inout this, view: ViewId, node: Node, value: () => String on thread.main): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const text = value();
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

  function bindEnabled(inout this, view: ViewId, enabled: () => boolean on thread.main): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = enabled();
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

  // Paints a container with each box.
  function bindBox(inout this, view: ViewId, box: () => Box on thread.main): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const paint = box();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setBox(view, in paint);
        failure(error) => {}
      }
    });
  }

  // Sets a text's font to each value; the node is remeasured.
  function bindFont(inout this, view: ViewId, node: Node, font: () => Font on thread.main): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = font();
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

  function bindTextColor(inout this, view: ViewId, color: () => Color on thread.main): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = color();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setTextColor(view, in value);
        failure(error) => {}
      }
    });
  }

  function bindTextAlign(inout this, view: ViewId, align: () => TextAlign on thread.main): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = align();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setTextAlign(view, value);
        failure(error) => {}
      }
    });
  }

  function bindSelectable(inout this, view: ViewId, selectable: () => boolean on thread.main): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = selectable();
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
  function bindLabel(inout this, view: ViewId, label: () => String on thread.main): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = label();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setAccessibilityLabel(view, in value);
        failure(error) => {}
      }
    });
  }

  // A line limit changes the text's measured size.
  function bindLines(inout this, view: ViewId, node: Node, lines: () => u32 on thread.main): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = lines();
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
  function bindButtonKind(inout this, view: ViewId, node: Node, kind: () => ButtonKind on thread.main): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = kind();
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

  function bindControlSize(inout this, view: ViewId, node: Node, size: () => ControlSize on thread.main): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = size();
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

  function bindTint(inout this, view: ViewId, color: () => Color on thread.main): void {
    const link = weak this;
    this.effects.items.push(move (): void => {
      const value = color();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(tree) => tree.native.setTint(view, in value);
        failure(error) => {}
      }
    });
  }

  // An effect created with the window's, under its root owner.
  function addEffect(inout this, effect: () => void on thread.main): void {
    this.effects.items.push(effect);
  }

  // Mounts what `build` makes into `parent` while the window is open, at
  // `index` among `fragment`'s children. It builds and mounts untracked,
  // under an owner of its own: what it creates stops when it's unmounted, not
  // when the effect that mounts it re-runs. Its effects run at this flush.
  function mountLater(inout this, build: () => View on thread.main, parent: ViewId, fragment: Node, index: usize): Mounted {
    const outer = this.effects;
    const effects = new Effects({ items: Array<() => void on thread.main>() });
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
          if (!among(this.roots[index].view, in removed)) roots.push(LayoutRoot({ node: this.roots[index].node, view: this.roots[index].view }));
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
    let top = view.mount(inout this, pane);
    const filled = filling(top.style());
    top.setStyle(Style({ ...filled, width: Length.grow(1) }));
    let root = Node.container(Style({ stack: Direction.overlay, width: Length.grow(1), height: Length.grow(1) }));
    root.append(top);
    this.roots.push(LayoutRoot({ node: root, view: pane }));
  }

  function attachMenu(inout this, view: ViewId, items: Option<() => Array<MenuItem> on thread.main>): void {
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

function arrangeTree(in link: Weak<WindowTree>): void on thread.main {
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

function report(in signal: Signal<boolean>, actual: boolean): boolean on thread.main {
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
