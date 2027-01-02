// The app's icons outside its windows: Tray, its icon in the menu bar (on
// Windows, in the taskbar's corner), and Dock, its icon in the Dock, as
// App.tray and App.dock take them.

import { thread } from "std/thread";
import { NotReady, Owner, Runtime, Signal } from "signals";
import console from "./console.zs";
import { Host, ImageSource, NativeTray, PopoverEdge, ViewId } from "./host.zs";
import { Menu } from "./menu.zs";
import { View, WindowTree } from "./mount.zs";
import { ControlLook } from "./theme.zs";
import { began, handled } from "./trace.zs";
import { presentPopover } from "./view.zs";

// The app's icon in the menu bar. Its closures are read again whenever a
// signal they read changes.
//
// What a click does: with only a menu, any click opens it. With a panel, a
// click opens or closes the panel, and a right-click or Control-click opens
// the menu. With onClick, a click runs it, and a right-click or
// Control-click opens the menu. A tray has a panel or onClick, not both.
export struct Tray {
  icon: @thread(main) () => ImageSource throws NotReady;   // drawn in the menu bar's color
  title?: @thread(main) () => String throws NotReady;      // text beside the icon, or in the tooltip on Windows; "" for none
  tooltip?: @thread(main) () => String throws NotReady;
  visible?: @thread(main) () => boolean throws NotReady;   // default true
  menu?: Menu;
  // What `panel` makes, in a popover under the icon. It is as big as its
  // content's fit size, built anew each time it opens, and closes on a click
  // outside it or Esc.
  panel?: @thread(main) () => View;
  panelOpen?: Signal<boolean>;   // two-way: whether the panel is open
  onClick?: @thread(main) () => void;
}

// The app's icon in the Dock, in Windows' taskbar, or in a Linux desktop's dock.
// Its closures are read again whenever a signal they read changes.
export struct Dock {
  // Whether the Dock shows the icon; unset, as zapp.json's app.dock says.
  // Hiding it also hides the app's menu bar and takes the app out of the
  // app switcher. Only macOS: elsewhere the icon is there while a window is.
  shown?: @thread(main) () => boolean throws NotReady;
  // "" for none. macOS draws it only for an app the user lets show
  // notifications with badges: zapp/notification's requestPermission asks.
  // Windows has room for two characters: a number over 99 is "99+" there, and
  // a longer text a plain dot. While the taskbar's icons are small, as when it's
  // full, Windows 11 shows a dot of its own in place of any badge. Linux shows
  // only whole numbers.
  badge?: @thread(main) () => String throws NotReady;
  // A bar on the icon: how much of something is done, from 0 to 1, or none for
  // no bar. Linux shows it where it shows a badge.
  progress?: @thread(main) () => Option<f64> throws NotReady;
  // Items above the system's own on a right-click on the icon. On Windows and
  // Linux their titles and states follow only signals, not plain fields.
  // Windows keeps the items when the app ends: one then starts the app, which
  // runs it if the item still has that title. It can't gray one, so an item
  // that isn't enabled is left out, and a submenu's items are in the list
  // itself, between two lines.
  menu?: Menu;
}

// A tray App.tray made: its icon, the effects that keep it current, and its
// panel's views, in a window tree of their own.
@thread(main)
internal class TrayState {
  native: NativeTray;
  owner: Option<Owner>;
  panel: Option<WindowTree>;
  shown: Signal<boolean>;
  onClick: Option<@thread(main) () => void>;
  hasMenu: boolean;

  // A click on the icon, as Tray says. The app settles after.
  function clicked(secondary: boolean): void {
    if (secondary && this.hasMenu) {
      this.native.openMenu();
      return;
    }
    match (this.onClick) {
      some(run) => {
        const from = began();
        run();
        handled("tray onClick", from);
        return;
      }
      none => {}
    }
    match (in this.panel) {
      some(tree) => {
        this.shown.set(!this.shown.peek());
        return;
      }
      none => {}
    }
    if (this.hasMenu) this.native.openMenu();
  }

  function setIcon(in icon: ImageSource): void {
    this.native.setIcon(in icon);
  }

  function setTitle(in title: String): void {
    this.native.setTitle(in title);
  }

  function setTooltip(in tooltip: String): void {
    this.native.setTooltip(in tooltip);
  }

  function setVisible(visible: boolean): void {
    this.native.setVisible(visible);
  }

  function remove(inout this): void {
    match (this.owner) {
      some(owner) => owner.dispose();
      none => {}
    }
    this.owner = Option.none;
    match (this.panel) {
      some(tree) => {
        let open = tree;
        open.dispose();
      }
      none => {}
    }
    this.panel = Option.none;
    this.native.remove();
  }
}

// Shows `tray` through `native` and keeps it current.
@thread(main)
internal function makeTray(native: NativeTray, rt: Runtime, tray: Tray, look: ControlLook, settle: @thread(main) () => void, quit: @thread(main) () => void): TrayState {
  let onClick = tray.onClick;
  let hasPanel = false;
  match (in tray.panel) {
    some(build) => hasPanel = true;
    none => {}
  }
  let hasClick = false;
  match (in onClick) {
    some(run) => hasClick = true;
    none => {}
  }
  if (hasPanel && hasClick) {
    console.log("A Tray has a panel and onClick: a click opens the panel, and onClick never runs");
    onClick = Option.none;
    hasClick = false;
  }
  let shown = rt.signal(false);
  match (tray.panelOpen) {
    some(given) => shown = given;
    none => {}
  }
  let hasMenu = false;
  match (in tray.menu) {
    some(menu) => hasMenu = true;
    none => {}
  }
  let state = new TrayState({ native: native, owner: Option.none, panel: Option.none, shown: shown, onClick: onClick, hasMenu: hasMenu });
  match (in tray.menu) {
    some(menu) => {
      state.native.setMenu(in menu, !hasClick && !hasPanel, settle, quit);
    }
    none => {}
  }
  let effects = new TrayEffects({ items: Array<@thread(main) () => void throws NotReady>() });
  effects.items.push(iconEffect(weak state, tray.icon));
  match (tray.title) {
    some(read) => effects.items.push(titleEffect(weak state, read));
    none => {}
  }
  match (tray.tooltip) {
    some(read) => effects.items.push(tooltipEffect(weak state, read));
    none => {}
  }
  match (tray.visible) {
    some(read) => effects.items.push(visibleEffect(weak state, read));
    none => {}
  }
  const running = effects;
  const root = rt;
  state.owner = Option.some(rt.root(move (): void => {
    for (const effect of running.items) {
      root.effect(effect);
    }
  }));
  match (tray.panel) {
    some(build) => {
      const host = state.native.panel();
      const { window, anchor } = move host;
      let tree = WindowTree.create(window, rt, settle, quit);
      tree.wear(look);
      tree.useFont();
      presentPopover(inout tree, move (window: WindowTree): ViewId => anchor, PopoverEdge.bottom, Option.none, Option.none, build, shown);
      tree.listen(move (closing: WindowTree): void => {}, Option.none, Option.none);   // its window is never shown, so never closes
      tree.start();
      state.panel = Option.some(tree);
    }
    none => {}
  }
  return state;
}

@thread(main)
class TrayEffects {
  items: Array<@thread(main) () => void throws NotReady>;
}

@thread(main)
function iconEffect(link: Weak<TrayState>, read: @thread(main) () => ImageSource throws NotReady): @thread(main) () => void throws NotReady {
  return move (): void => {
    const source = try read();
    const upgraded = attempt link.upgrade();
    match (upgraded) {
      success(live) => live.setIcon(in source);
      failure(error) => {}
    }
  };
}

@thread(main)
function titleEffect(link: Weak<TrayState>, read: @thread(main) () => String throws NotReady): @thread(main) () => void throws NotReady {
  return move (): void => {
    const text = try read();
    const upgraded = attempt link.upgrade();
    match (upgraded) {
      success(live) => live.setTitle(in text);
      failure(error) => {}
    }
  };
}

@thread(main)
function tooltipEffect(link: Weak<TrayState>, read: @thread(main) () => String throws NotReady): @thread(main) () => void throws NotReady {
  return move (): void => {
    const text = try read();
    const upgraded = attempt link.upgrade();
    match (upgraded) {
      success(live) => live.setTooltip(in text);
      failure(error) => {}
    }
  };
}

@thread(main)
function visibleEffect(link: Weak<TrayState>, read: @thread(main) () => boolean throws NotReady): @thread(main) () => void throws NotReady {
  return move (): void => {
    const value = try read();
    const upgraded = attempt link.upgrade();
    match (upgraded) {
      success(live) => live.setVisible(value);
      failure(error) => {}
    }
  };
}
