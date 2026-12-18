// The view DSL: what an app describes each window's content with. Each kind
// implements View (mount.zs) and mounts itself through the window's tree;
// zapp.zs exports them.

import { thread } from "std/thread";
import { Length, Measure, Node, Proposal, Size, Stack as Direction, Style } from "layout";
import { NotReady, Runtime, Signal, Status } from "signals";
import { Bridge, BridgeSession, Caller, isEmpty } from "./bridge.zs";
import { Box, ButtonKind, Color, ControlSize, Font, Interaction, PageSpec, TextAlign, ViewId } from "./host.zs";
import { MenuItem } from "./menu.zs";
import { Mounted, View, WindowTree } from "./mount.zs";

// Children left to right.
@thread(main)
export struct Row implements View {
  style: Style = Style();          // Zapp sets style.stack
  children: Array<View> = Array<View>();
  box?: @thread(main) () => Box throws NotReady;   // paint; layout stays in style
  contextMenu?: @thread(main) () => Array<MenuItem>;   // built each time it opens

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    return tree.mountStack(in this.children, this.style, this.box, this.contextMenu, Direction.row, parent, false);
  }
}

// Children top to bottom.
@thread(main)
export struct Column implements View {
  style: Style = Style();
  children: Array<View> = Array<View>();
  box?: @thread(main) () => Box throws NotReady;
  contextMenu?: @thread(main) () => Array<MenuItem>;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    return tree.mountStack(in this.children, this.style, this.box, this.contextMenu, Direction.column, parent, false);
  }
}

// Children on top of one another.
@thread(main)
export struct Overlay implements View {
  style: Style = Style();
  children: Array<View> = Array<View>();
  box?: @thread(main) () => Box throws NotReady;
  contextMenu?: @thread(main) () => Array<MenuItem>;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    return tree.mountStack(in this.children, this.style, this.box, this.contextMenu, Direction.overlay, parent, false);
  }
}

// A column with the sidebar material; a split's first pane.
@thread(main)
export struct Sidebar implements View {
  style: Style = Style();
  children: Array<View> = Array<View>();
  contextMenu?: @thread(main) () => Array<MenuItem>;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    return tree.mountStack(in this.children, this.style, Option.none, this.contextMenu, Direction.column, parent, true);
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
@thread(main)
export struct Scroll implements View {
  content: View;
  anchor: ScrollAnchor = ScrollAnchor.top;
  style: Style = Style({ width: Length.grow(1), height: Length.grow(1) });

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const bottom = match (this.anchor) {
      top => false;
      bottom => true;
    };
    return tree.mountScroll(in this.content, bottom, this.style, parent);
  }
}

export enum ScrollAnchor {
  top,
  bottom,
}

// What `child` makes, while `when` is true. It sits in the parent's stack as
// the parent's own child would, with its gaps and alignment, and adds no view
// of its own. Each time `when` turns true, `child` builds it anew; when it
// turns false, its views go and their effects stop.
@thread(main)
export struct Show implements View {
  when: @thread(main) () => boolean throws NotReady;
  child: @thread(main) () => View;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const fragment = Node.fragment();
    const showing = new Showing({ mounted: Option.none });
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
            state.mounted = Option.some(window.mountLater(build, parent, holder, 0));
          } else if (!wanted) {
            state.hide(inout window);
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
    const showing = new Branch({ status: Status.loading, view: new Showing({ mounted: Option.none }) });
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
// child of its own.
@thread(main)
export struct Each<T> implements View {
  items: @thread(main) () => Array<T> throws NotReady;
  key: @thread(main) (in item: T) => String;
  view: @thread(main) (item: @thread(main) () => T) => View;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const fragment = Node.fragment();
    const listing = new Listing<T>({ entries: Array<Entry<T>>() });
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
          state.reconcile(inout window, rt, in all, key, build, parent, holder);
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

  // Keeps each key's child that stays, moved to its item's place and given
  // its item; builds a child for each new key; takes out the rest.
  // shortcut: matching scans the old entries per item, and a kept child's item is set even when equal, so its reads re-run; key by a map and take an equals when lists run to thousands.
  function reconcile(inout this, inout tree: WindowTree, rt: Runtime, in all: Array<T>, key: @thread(main) (in item: T) => String, build: @thread(main) (item: @thread(main) () => T) => View, parent: ViewId, fragment: Node): void {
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
    index = 0;
    while (index < old) {
      if (!claimed[index]) {
        const gone = this.entries[index].mounted;
        tree.unmount(in gone);
      }
      index = index + 1;
    }
    let next = Array<Entry<T>>();
    index = 0;
    while (index < all.length) {
      if (matches[index] == old) {
        const item = rt.signal<T>(copy all[index]);
        const reads = item;
        const mounted = tree.mountLater(move (): View => build(move (): T => reads.get()), parent, fragment, index);
        next.push(new Entry<T>({ key: copy names[index], item: item, mounted: mounted }));
      } else {
        const entry = this.entries[matches[index]];
        entry.item.set(copy all[index]);
        let holder = fragment;
        holder.insert(entry.mounted.node, index);
        next.push(entry);
      }
      index = index + 1;
    }
    this.entries = move next;
  }

  function clear(inout this, inout tree: WindowTree): void {
    for (const entry of this.entries) {
      const mounted = entry.mounted;
      tree.unmount(in mounted);
    }
    this.entries = Array<Entry<T>>();
  }
}

// One of an Each's children: its key, its item, and what it mounted.
@thread(main)
class Entry<T> {
  key: String;
  item: Signal<T>;
  mounted: Mounted;
}

@thread(main)
export struct Text implements View {
  value: @thread(main) () => String throws NotReady;             // read in an effect; wraps to its width
  font?: @thread(main) () => Font throws NotReady;               // body text when unset
  color?: @thread(main) () => Color throws NotReady;             // Color.label when unset
  align?: @thread(main) () => TextAlign throws NotReady;         // the platform's natural alignment when unset
  lines?: @thread(main) () => u32 throws NotReady;               // most lines; 0 or unset: no limit
  selectable?: @thread(main) () => boolean throws NotReady;      // the user can select and copy it; unset: not
  style: Style = Style();
  contextMenu?: @thread(main) () => Array<MenuItem>;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const label = tree.native.addText(parent);
    tree.attachMenu(label, this.contextMenu);
    const node = Node.leaf(this.style, tree.native.measure(label));
    tree.place(node, label);
    tree.bindText(label, node, this.value);
    match (this.font) {
      some(font) => tree.bindFont(label, node, font);
      none => {}
    }
    match (this.color) {
      some(color) => tree.bindTextColor(label, color);
      none => {}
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

@thread(main)
export struct Button implements View {
  title: @thread(main) () => String throws NotReady;
  onPress: @thread(main) () => void;   // AppKit calls handlers on main
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  kind?: @thread(main) () => ButtonKind throws NotReady;      // standard when unset
  size?: @thread(main) () => ControlSize throws NotReady;     // regular when unset
  tint?: @thread(main) () => Color throws NotReady;           // the platform's when unset
  style: Style = Style();
  contextMenu?: @thread(main) () => Array<MenuItem>;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const press = this.onPress;
    const settle = tree.settle;
    const control = tree.native.addButton(parent, move (): void => {
      press();
      settle();
    });
    tree.attachMenu(control, this.contextMenu);
    const node = Node.leaf(this.style, tree.native.measure(control));
    tree.place(node, control);
    tree.bindText(control, node, this.title);
    tree.bindEnabled(control, this.enabled);
    match (this.kind) {
      some(kind) => tree.bindButtonKind(control, node, kind);
      none => {}
    }
    match (this.size) {
      some(size) => tree.bindControlSize(control, node, size);
      none => {}
    }
    match (this.tint) {
      some(tint) => tree.bindTint(control, tint);
      none => {}
    }
    return node;
  }
}

// A container that takes every click inside it, for a look Button doesn't
// give: a chip, an outline button, a clickable card or row. Zapp keeps its
// state and hands it to the box and the content, which follow it. Its content
// isn't interactive, like a button's title.
@thread(main)
export struct Pressable implements View {
  onPress: @thread(main) () => void;
  content: @thread(main) (state: PressState) => View;   // one view, inside the padding
  box?: @thread(main) (state: PressState) => Box throws NotReady;
  label?: @thread(main) () => String throws NotReady;          // what a screen reader says; unset: its content
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  style: Style = Style();
  contextMenu?: @thread(main) () => Array<MenuItem>;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const state = new PressState(tree.runtime());
    const reported = state;
    const press = this.onPress;
    const settle = tree.settle;
    const settles = tree.settle;
    const pressable = tree.native.addPressable(parent, move (): void => {
      press();
      settle();
    }, move (interaction: Interaction): void => {
      if (reported.apply(interaction)) settles();
    });
    tree.attachMenu(pressable, this.contextMenu);
    const surface = tree.native.addContainer(pressable, false);
    match (this.box) {
      some(paint) => {
        const painted = state;
        tree.bindBox(surface, move (): Box => try paint(painted));
      }
      none => {}
    }
    match (this.label) {
      some(label) => tree.bindLabel(pressable, label);
      none => {}
    }
    tree.bindEnabled(pressable, this.enabled);
    const style = this.style;
    let node = Node.container(Style({ ...style, stack: Direction.overlay }));
    tree.place(node, pressable);
    const build = this.content;
    const content = build(state);
    node.append(content.mount(inout tree, surface));
    return node;
  }
}

// A Pressable's state, which its view sets. Reading it in the box or the
// content subscribes them to it.
@thread(main)
export class PressState {
  private hoveredSignal: Signal<boolean>;
  private pressedSignal: Signal<boolean>;
  private focusedSignal: Signal<boolean>;

  constructor(rt: Runtime) {
    this.hoveredSignal = rt.signal(false);
    this.pressedSignal = rt.signal(false);
    this.focusedSignal = rt.signal(false);
  }

  function hovered(): boolean {      // the pointer is over it
    return this.hoveredSignal.get();
  }

  function pressed(): boolean {      // the mouse is down on it, and inside it
    return this.pressedSignal.get();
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

@thread(main)
export struct TextField implements View {
  value: Signal<String>;           // two-way: edits set it, sets show up
  placeholder: String = "";
  onSubmit?: @thread(main) () => void;   // Return in the field; unset, Return presses the window's primary button
  style: Style = Style({ width: Length.grow(1) });

  function mount(inout tree: WindowTree, parent: ViewId): Node {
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
    const control = tree.native.addTextField(parent, in this.placeholder, move (in text: String): void => {
      edits.set(copy text);
      settle();
    }, submitted);
    const node = Node.leaf(this.style, tree.native.measure(control));
    tree.place(node, control);
    tree.bindField(control, this.value);
    return node;
  }
}

// A checkbox with its title. Two-way, as a text field's value is: the user's
// clicks set `value`, and setting it shows in the checkbox.
@thread(main)
export struct Checkbox implements View {
  value: Signal<boolean>;
  title: @thread(main) () => String throws NotReady;
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  size?: @thread(main) () => ControlSize throws NotReady;     // regular when unset
  style: Style = Style();

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const value = this.value;
    const settle = tree.settle;
    const control = tree.native.addToggle(parent, false, move (checked: boolean): void => {
      value.set(checked);
      settle();
    });
    const node = Node.leaf(this.style, tree.native.measure(control));
    tree.place(node, control);
    tree.bindText(control, node, this.title);
    tree.bindOn(control, this.value);
    tree.bindControl(control, node, this.enabled, this.size);
    return node;
  }
}

// An on/off switch, two-way as a checkbox is. It shows no title: put a Text
// beside it. `label` names it to screen readers.
@thread(main)
export struct Switch implements View {
  value: Signal<boolean>;
  label: @thread(main) () => String throws NotReady;
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  size?: @thread(main) () => ControlSize throws NotReady;     // regular when unset
  style: Style = Style();

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const value = this.value;
    const settle = tree.settle;
    const control = tree.native.addToggle(parent, true, move (checked: boolean): void => {
      value.set(checked);
      settle();
    });
    const node = Node.leaf(this.style, tree.native.measure(control));
    tree.place(node, control);
    tree.bindLabel(control, this.label);
    tree.bindOn(control, this.value);
    tree.bindControl(control, node, this.enabled, this.size);
    return node;
  }
}

// A horizontal slider from `min` to `max`. Two-way: dragging sets `value` as
// it goes, and setting it moves the knob.
@thread(main)
export struct Slider implements View {
  value: Signal<f64>;
  min: f64 = 0.0;
  max: f64 = 1.0;
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  size?: @thread(main) () => ControlSize throws NotReady;     // regular when unset
  style: Style = Style({ width: Length.grow(1) });

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const value = this.value;
    const settle = tree.settle;
    const control = tree.native.addSlider(parent, move (dragged: f64): void => {
      value.set(dragged);
      settle();
    });
    tree.native.setRange(control, this.min, this.max);
    const node = Node.leaf(this.style, tree.native.measure(control));
    tree.place(node, control);
    const shown = this.value;
    tree.bindValue(control, move (): f64 => shown.get());
    tree.bindControl(control, node, this.enabled, this.size);
    return node;
  }
}

// A pop-up button of `options`. `selection` is the index of the one chosen,
// two-way; past the options, none shows as chosen.
@thread(main)
export struct Picker implements View {
  selection: Signal<usize>;
  options: @thread(main) () => Array<String> throws NotReady;
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  size?: @thread(main) () => ControlSize throws NotReady;     // regular when unset
  style: Style = Style();

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    return mountChoice(inout tree, parent, false, this.selection, this.options, this.enabled, this.size, this.style);
  }
}

// A segmented control of `options`, one selected, as a Picker is.
@thread(main)
export struct Segmented implements View {
  selection: Signal<usize>;
  options: @thread(main) () => Array<String> throws NotReady;
  enabled: @thread(main) () => boolean throws NotReady = () => true;
  size?: @thread(main) () => ControlSize throws NotReady;     // regular when unset
  style: Style = Style();

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    return mountChoice(inout tree, parent, true, this.selection, this.options, this.enabled, this.size, this.style);
  }
}

@thread(main)
function mountChoice(inout tree: WindowTree, parent: ViewId, segmented: boolean, selection: Signal<usize>, options: @thread(main) () => Array<String> throws NotReady, enabled: @thread(main) () => boolean throws NotReady, size: Option<@thread(main) () => ControlSize throws NotReady>, style: Style): Node {
  const chosen = selection;
  const settle = tree.settle;
  const control = tree.native.addChoice(parent, segmented, move (index: usize): void => {
    chosen.set(index);
    settle();
  });
  const node = Node.leaf(style, tree.native.measure(control));
  tree.place(node, control);
  tree.bindChoice(control, node, options, selection);
  tree.bindControl(control, node, enabled, size);
  return node;
}

// How much of a task is done, from 0 to 1. Without a value it's
// indeterminate and animates while it's shown.
@thread(main)
export struct Progress implements View {
  value?: @thread(main) () => f64 throws NotReady;
  kind: ProgressKind = ProgressKind.bar;
  style?: Style;    // unset: a bar grows across, a spinner takes its own size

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
    let style = spinner ? Style() : Style({ width: Length.grow(1) });
    const given = this.style;
    match (given) {
      some(chosen) => {
        style = chosen;
      }
      none => {}
    }
    const node = Node.leaf(style, tree.native.measure(control));
    tree.place(node, control);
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
  entry: String;                   // "web/index.html", never a URL
  bridge: Bridge = Bridge();       // what the page may reach in native; empty installs nothing
  style: Style = Style({ width: Length.grow(1), height: Length.grow(1) });
  inspectable: boolean = false;    // Safari's Web Inspector may attach (Develop menu); macOS 13.3+
  zoom: f64 = 1;                   // page zoom, like View > Zoom In in Safari
  pinchToZoom: boolean = false;    // a trackpad pinch magnifies the page
  underPageColor?: Color;          // past the page's edges when it scrolls beyond them; else the page's background
  userAgent?: String;              // replaces WebKit's user agent
  userAgentSuffix?: String;        // added to the end of WebKit's: "MyApp/1.0"

  // A bridged page's session is bound to this window and its effects join
  // the tree's; the platform loads the page and delivers its messages.
  function mount(inout tree: WindowTree, parent: ViewId): Node {
    let session: Option<BridgeSession> = Option.none;
    if (!isEmpty(in this.bridge)) {
      let created = BridgeSession.create(in this.bridge);
      created.bind(Caller({ window: tree.native.number() }), tree.settle);   // a page stays in the window it mounted in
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
    const node = Node.leaf(this.style, measureNothing());
    tree.place(node, page);
    return node;
  }
}

// Side-by-side panes with draggable dividers. The split fills its parent; the
// platform sizes the panes and drags the dividers.
@thread(main)
export struct Split implements View {
  panes: Array<View> = Array<View>();   // a sidebar, if any, comes first

  // A leading sidebar starts at its fixed width, else 200; other panes start
  // at 0 and share what's left.
  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const holdsFirst = this.panes.length > 0 && this.panes[0] instanceof Sidebar;
    const splitView = tree.native.addSplit(parent, holdsFirst);
    const node = Node.leaf(Style({ width: Length.grow(1), height: Length.grow(1) }), measureNothing());
    tree.place(node, splitView);
    let index: usize = 0;
    while (index < this.panes.length) {
      let width: f32 = 0;
      if (index == 0 && holdsFirst) {
        width = sidebarWidth(in this.panes[0]);
        if (width == 0) width = 200;
      }
      tree.mountPane(in this.panes[index], splitView, width);
      index = index + 1;
    }
    return node;
  }
}

// What the platform makes a WebView's page with.
@thread(main)
internal function pageSpecOf(in web: WebView): PageSpec {
  return PageSpec({
    entry: copy web.entry,
    inspectable: web.inspectable,
    zoom: web.zoom,
    pinchToZoom: web.pinchToZoom,
    underPageColor: web.underPageColor,
    userAgent: copy web.userAgent,
    userAgentSuffix: copy web.userAgentSuffix,
  });
}

// A sidebar's fixed width, or 0.
@thread(main)
function sidebarWidth(in pane: View): f32 {
  if (pane instanceof Sidebar) {
    match (pane.style.width) {
      fixed(points) => {
        return points;
      }
      fit => {
        return 0;
      }
      grow(weight) => {
        return 0;
      }
    }
  }
  return 0;
}

function measureNothing(): Measure {
  return Measure.create((proposal: Proposal): Size => Size({ width: 0, height: 0 }));
}
