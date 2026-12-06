// A window's mounted views. Each View mounts itself into the tree: a native
// view through the window's NativeWindow, one layout node, and effects for
// its reactive props. After every callback Zapp dispatches, the app flushes
// the runtime, and each tree applies what its effects asked of the window and
// lays out what changed.

import { thread } from "std/thread";
import { Frame, Length, Node, Proposal, Stack as Direction, Style, layout } from "layout";
import { Owner, Runtime, Signal } from "signals";
import { NativeWindow, ViewId } from "./host.zs";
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
class Effects {
  items: Array<() => void>;
}

// What an effect asks of the window. Effects run in the signals runtime,
// which has no main-thread proof, so they queue these and the tree applies
// them on the main thread after the flush.
enum Update {
  title String,
  text TextUpdate,          // a text's value or a button's title
  enabled EnabledUpdate,
  field FieldUpdate,
  fullscreen boolean,
  minimized boolean,
  zoomed boolean,
}

struct TextUpdate {
  view: ViewId;
  text: String;
  node: Node;               // remeasured when the text changes
}

struct EnabledUpdate {
  view: ViewId;
  enabled: boolean;
}

struct FieldUpdate {
  view: ViewId;
  text: String;
}

class Updates {
  items: Array<Update>;
}

// A mounted view: its layout node, its native view, and the frame last set on
// it, so a pass sets only frames that changed.
struct Placed {
  node: Node;
  view: ViewId;
  applied: Frame;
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
  updates: Updates;
  owner: Option<Owner>;
  settle: () => void on thread.main;   // after any callback that may have written signals
  quit: () => void on thread.main;
  fullscreen: Option<Signal<boolean>>;
  minimized: Option<Signal<boolean>>;
  zoomed: Option<Signal<boolean>>;
  focused: Option<Signal<boolean>>;
  arranging: boolean;

  static function create(native: NativeWindow, settle: () => void on thread.main, quit: () => void on thread.main): WindowTree {
    return new WindowTree({
      native: native,
      roots: Array<LayoutRoot>(),
      placed: Array<Placed>(),
      effects: new Effects({ items: Array<() => void>() }),
      updates: new Updates({ items: Array<Update>() }),
      owner: Option.none,
      settle: settle,
      quit: quit,
      fullscreen: Option.none,
      minimized: Option.none,
      zoomed: Option.none,
      focused: Option.none,
      arranging: false,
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

  function bindTitle(inout this, title: () => String): void {
    const updates = this.updates;
    this.effects.items.push(move (): void => {
      let queue = updates;
      queue.items.push(Update.title(title()));
    });
  }

  // Two-way: the window writes each signal when the user changes it, and
  // setting one moves the window. focused has no effect: setting it doesn't
  // take focus.
  function bindState(inout this, fullscreen: Option<Signal<boolean>>, minimized: Option<Signal<boolean>>, zoomed: Option<Signal<boolean>>, focused: Option<Signal<boolean>>): void {
    const updates = this.updates;
    match (in fullscreen) {
      some(signal) => {
        const wanted = signal;
        const queue = updates;
        this.effects.items.push(move (): void => {
          let pending = queue;
          pending.items.push(Update.fullscreen(wanted.get()));
        });
      }
      none => {}
    }
    match (in minimized) {
      some(signal) => {
        const wanted = signal;
        const queue = updates;
        this.effects.items.push(move (): void => {
          let pending = queue;
          pending.items.push(Update.minimized(wanted.get()));
        });
      }
      none => {}
    }
    match (in zoomed) {
      some(signal) => {
        const wanted = signal;
        const queue = updates;
        this.effects.items.push(move (): void => {
          let pending = queue;
          pending.items.push(Update.zoomed(wanted.get()));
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
  function start(inout this, rt: Runtime): void {
    const effects = this.effects;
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

  // Applies what the effects asked of the window since the last call. Window
  // state moves only when it differs from what the window shows.
  function update(inout this): void {
    let index: usize = 0;
    while (index < this.updates.items.length) {
      this.apply(in this.updates.items[index]);
      index = index + 1;
    }
    let queue = this.updates;
    queue.items = Array<Update>();
  }

  function apply(in update: Update): void {
    match (in update) {
      title(text) => this.native.setTitle(in text);
      text(change) => {
        if (this.native.setText(change.view, in change.text)) {
          let node = change.node;
          node.invalidate();
        }
      }
      enabled(change) => this.native.setEnabled(change.view, change.enabled);
      field(change) => this.native.setFieldText(change.view, in change.text);
      fullscreen(want) => {
        if (want != this.native.state().fullscreen) this.native.setFullscreen(want);
      }
      minimized(want) => {
        if (want != this.native.state().minimized) this.native.setMinimized(want);
      }
      zoomed(want) => {
        if (want != this.native.state().zoomed) this.native.setZoomed(want);
      }
    }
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
      const settle = this.settle;
      settle();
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
  function mountStack(inout this, in children: Array<View>, style: Style, contextMenu: Option<() => Array<MenuItem> on thread.main>, direction: Direction, parent: ViewId, sidebar: boolean): Node {
    const container = this.native.addContainer(parent, sidebar);
    this.attachMenu(container, contextMenu);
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
  function bindText(inout this, view: ViewId, node: Node, value: () => String): void {
    const updates = this.updates;
    this.effects.items.push(move (): void => {
      let queue = updates;
      queue.items.push(Update.text(TextUpdate({ view: view, text: value(), node: node })));
    });
  }

  function bindEnabled(inout this, view: ViewId, enabled: () => boolean): void {
    const updates = this.updates;
    this.effects.items.push(move (): void => {
      let queue = updates;
      queue.items.push(Update.enabled(EnabledUpdate({ view: view, enabled: enabled() })));
    });
  }

  // Shows the signal's value in a text field.
  function bindField(inout this, view: ViewId, value: Signal<String>): void {
    const updates = this.updates;
    this.effects.items.push(move (): void => {
      let queue = updates;
      queue.items.push(Update.field(FieldUpdate({ view: view, text: value.get() })));
    });
  }

  // An effect created with the window's, under its root owner.
  function addEffect(inout this, effect: () => void): void {
    this.effects.items.push(effect);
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
