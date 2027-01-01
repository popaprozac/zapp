// A stack of screens, and the path that says which are open. zapp.zs exports
// them.

import { thread } from "std/thread";
import { Align, Insets, Length, Measure, Node, Proposal, Size, Style } from "layout";
import { NotReady, Signal } from "signals";
import { Attributes, withAttributes } from "./attributes.zs";
import { ViewId } from "./host.zs";
import { Mounted, View, WindowTree } from "./mount.zs";
import { Column } from "./view.zs";

// The places open over a NavigationStack's root, first to last. The app owns
// it: a change shows or closes screens, and going back changes it.
// navigationPath() makes one. Calls in one handler add up, each on the last
// one's result.
@thread(main)
export class NavigationPath<T> {
  internal open: Signal<Array<OpenPlace<T>>>;
  internal made: u64;

  internal constructor(open: Signal<Array<OpenPlace<T>>>) {
    this.open = open;
    this.made = 0;
  }

  function push(place: T): void {
    const added = this.opened(place);
    this.open.update(move (in open) => {
      let next = copy open;
      next.push(added);
      return next;
    });
  }

  function pop(): void {
    this.open.update((in open) => first(in open, open.length > 0 ? open.length - 1 : 0));
  }

  // Keeps the first `depth` places; 0 is the root.
  function popTo(depth: usize): void {
    this.open.update(move (in open) => first(in open, depth));
  }

  // Opens these places and closes the ones open now, as a link into the app
  // does. Each gets a new screen, even one that was open.
  function set(places: Array<T>): void {
    let next = Array<OpenPlace<T>>();
    for (const place of places) {
      next.push(this.opened(copy place));
    }
    this.open.set(next);
  }

  // How many places are open; what reads it follows it.
  function depth(): usize {
    return this.open.get().length;
  }

  private function opened(place: T): OpenPlace<T> {
    let path = this;
    path.made = path.made + 1;
    return new OpenPlace<T>({ id: path.made, place: place });
  }
}

// One open place. Its id tells two pushes of the same place apart, so places
// need no equality.
@thread(main)
internal class OpenPlace<T> {
  id: u64;
  place: T;
}

@thread(main)
function first<T>(in open: Array<OpenPlace<T>>, count: usize): Array<OpenPlace<T>> {
  let kept = Array<OpenPlace<T>>();
  for (const place of open) {
    if (kept.length < count) kept.push(place);
  }
  return kept;
}

// What a NavigationStack shows for one place: a column of `children` that
// fills it.
@thread(main)
export struct NavigationScreen {
  title: @thread(main) () => String throws NotReady;   // the window's while the screen shows
  style?: @thread(main) () => Style throws NotReady;
  gap?: @thread(main) () => f32 throws NotReady;   // over the one in style
  padding?: @thread(main) () => Insets throws NotReady;   // over the one in style
  alignX?: @thread(main) () => Align throws NotReady;   // over the one in style
  alignY?: @thread(main) () => Align throws NotReady;   // over the one in style
  children: Array<View> = Array<View>();
}

// Screens shown one at a time: `root`, and over it one per place in `path`,
// made by `screen`. A covered screen keeps its state; one that closes stops
// what it runs. The stack fills its parent. It belongs in a window's content,
// where the platform shows its Back button and its titles.
@thread(main)
export struct NavigationStack<T> implements View {
  path: NavigationPath<T>;
  root: NavigationScreen;
  screen: @thread(main) (in place: T) => NavigationScreen;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const path = this.path;
    const settle = tree.settle;
    const pops = path;
    const stack = tree.native.addStack(parent, move (depth: usize): void => {
      pops.popTo(depth);
      settle();
    });
    const node = Node.leaf(Style({ width: Length.grow(1), height: Length.grow(1) }), Measure.create((proposal: Proposal): Size => Size({ width: 0, height: 0 })));
    tree.place(node, stack);
    const root = tree.addStackScreen(stack);
    tree.bindStackTitle(root, this.root.title);
    tree.mountColumn(in this.root.children, withAttributes(this.root.style, Attributes({ gap: this.root.gap, padding: this.root.padding, alignX: this.root.alignX, alignY: this.root.alignY })), Option.none, root);
    const opened = new OpenScreens({ ids: Array<u64>(), views: Array<ViewId>(), mounted: Array<Mounted>() });
    const link = weak tree;
    const build = this.screen;
    const state = opened;
    tree.addEffect(move (): void => {
      const places = path.open.get();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(live) => {
          let window = live;
          let current = state;
          let same: usize = 0;
          while (same < places.length && same < current.ids.length && current.ids[same] == places[same].id) {
            same = same + 1;
          }
          const closed = current.cut(same);
          while (same < places.length) {
            const open = places[same];
            const id = open.id;
            current.push(inout window, stack, id, move (): NavigationScreen => {
              const place = copy open.place;
              return build(in place);
            });
            same = same + 1;
          }
          let shown = Array<ViewId>(root);
          for (const view of current.views) {
            shown.push(view);
          }
          window.native.setStackScreens(stack, in shown);
          closed.close(inout window);
        }
        failure(error) => {}
      }
    });
    // Never re-runs: its cleanup stops the screens when the views around the
    // stack go.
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
            const all = current.cut(0);
            all.close(inout window);
          }
          failure(error) => {}
        }
      });
    });
    return node;
  }
}

// The screens a NavigationStack has mounted over its root, by their places'
// ids.
@thread(main)
class OpenScreens {
  ids: Array<u64>;
  views: Array<ViewId>;
  mounted: Array<Mounted>;

  // `build` runs under the screen's own owner, so state it makes goes with
  // the screen.
  function push(inout this, inout tree: WindowTree, stack: ViewId, id: u64, build: @thread(main) () => NavigationScreen): void {
    const view = tree.addStackScreen(stack);
    const link = weak tree;
    this.ids.push(id);
    this.views.push(view);
    this.mounted.push(tree.mountRow(move (): View => {
      const { title, style, gap, padding, alignX, alignY, children } = build();
      const upgraded = attempt link.upgrade();
      match (upgraded) {
        success(live) => {
          let window = live;
          window.bindStackTitle(view, title);
        }
        failure(error) => {}
      }
      return Column({ style: style, gap: gap, padding: padding, alignX: alignX, alignY: alignY, children: move children });
    }, view));
  }

  // Keeps the first `count` screens and returns the others.
  function cut(inout this, count: usize): OpenScreens {
    let ids = Array<u64>();
    let views = Array<ViewId>();
    let mounted = Array<Mounted>();
    let rest = new OpenScreens({ ids: Array<u64>(), views: Array<ViewId>(), mounted: Array<Mounted>() });
    let index: usize = 0;
    while (index < this.ids.length) {
      if (index < count) {
        ids.push(this.ids[index]);
        views.push(this.views[index]);
        mounted.push(this.mounted[index]);
      } else {
        rest.ids.push(this.ids[index]);
        rest.views.push(this.views[index]);
        rest.mounted.push(this.mounted[index]);
      }
      index = index + 1;
    }
    this.ids = move ids;
    this.views = move views;
    this.mounted = move mounted;
    return rest;
  }

  // Stops these screens and takes them out of the window, the top one first.
  function close(inout tree: WindowTree): void {
    let index = this.mounted.length;
    while (index > 0) {
      index = index - 1;
      const mounted = this.mounted[index];
      tree.unmountRow(in mounted, this.views[index]);
    }
  }
}
