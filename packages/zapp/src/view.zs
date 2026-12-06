// The view DSL: what an app describes each window's content with. Each kind
// implements View (mount.zs) and mounts itself through the window's tree;
// zapp.zs exports them.

import { thread } from "std/thread";
import { Length, Measure, Node, Proposal, Size, Stack as Direction, Style } from "layout";
import { Signal } from "signals";
import { Bridge, BridgeSession, Caller, isEmpty } from "./bridge.zs";
import { Color, PageSpec, ViewId } from "./host.zs";
import { MenuItem } from "./menu.zs";
import { View, WindowTree } from "./mount.zs";

// Children left to right.
export struct Row on thread.main implements View {
  style: Style = Style();          // Zapp sets style.stack
  children: Array<View> = Array<View>();
  contextMenu?: () => Array<MenuItem> on thread.main;   // built each time it opens

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    return tree.mountStack(in this.children, this.style, this.contextMenu, Direction.row, parent, false);
  }
}

// Children top to bottom.
export struct Column on thread.main implements View {
  style: Style = Style();
  children: Array<View> = Array<View>();
  contextMenu?: () => Array<MenuItem> on thread.main;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    return tree.mountStack(in this.children, this.style, this.contextMenu, Direction.column, parent, false);
  }
}

// Children on top of one another.
export struct Overlay on thread.main implements View {
  style: Style = Style();
  children: Array<View> = Array<View>();
  contextMenu?: () => Array<MenuItem> on thread.main;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    return tree.mountStack(in this.children, this.style, this.contextMenu, Direction.overlay, parent, false);
  }
}

// A column with the sidebar material; a split's first pane.
export struct Sidebar on thread.main implements View {
  style: Style = Style();
  children: Array<View> = Array<View>();
  contextMenu?: () => Array<MenuItem> on thread.main;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    return tree.mountStack(in this.children, this.style, this.contextMenu, Direction.column, parent, true);
  }
}

// Grows along its parent's stack; no native view.
export struct Spacer on thread.main implements View {
  function mount(inout tree: WindowTree, parent: ViewId): Node {
    return Node.leaf(Style({ width: Length.grow(1), height: Length.grow(1) }), measureNothing());
  }
}

export struct Text on thread.main implements View {
  value: () => String;             // read in an effect; wraps to its width
  style: Style = Style();
  contextMenu?: () => Array<MenuItem> on thread.main;

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const label = tree.native.addText(parent);
    tree.attachMenu(label, this.contextMenu);
    const node = Node.leaf(this.style, tree.native.measure(label));
    tree.place(node, label);
    tree.bindText(label, node, this.value);
    return node;
  }
}

export struct Button on thread.main implements View {
  title: () => String;
  onPress: () => void on thread.main;   // AppKit calls handlers on main
  enabled: () => boolean = () => true;
  style: Style = Style();
  contextMenu?: () => Array<MenuItem> on thread.main;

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
    return node;
  }
}

export struct TextField on thread.main implements View {
  value: Signal<String>;           // two-way: edits set it, sets show up
  placeholder: String = "";
  onSubmit?: () => void on thread.main;   // Return in the field
  style: Style = Style({ width: Length.grow(1) });

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const edits = this.value;
    const settle = tree.settle;
    let submitted: Option<() => void on thread.main> = Option.none;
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

export struct WebView on thread.main implements View {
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
      created.bind(Caller({ window: tree.native.number() }));   // a page stays in the window it mounted in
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
export struct Split on thread.main implements View {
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
internal function pageSpecOf(in web: WebView): PageSpec on thread.main {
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
function sidebarWidth(in pane: View): f32 on thread.main {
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
