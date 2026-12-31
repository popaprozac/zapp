@thread(main);

// The menu bar. Every command is a function of Editors, as the buttons' are.
import { target } from "std/target";
import { Signal } from "signals";
import { animate } from "zapp";
import { Key, Menu, MenuItem, MenuRole, Shortcut } from "zapp/menu";
import { Editors } from "./editors.zs";

export function menuBar(editors: Editors, sidebar: Signal<boolean>): Menu {
  return Menu({ items: Array<MenuItem>(
    MenuItem.app,
    MenuItem.submenu({ title: "File", items: Array<MenuItem>(
      MenuItem.item({
        title: () => "Open…",
        enabled: move () => !editors.asking.get(),
        shortcut: Shortcut({ key: Key.o }),
        onSelect: move () => editors.choose(),
      }),
      MenuItem.recentFiles,
      MenuItem.separator,
      MenuItem.item({
        title: () => "Save",
        enabled: move () => editors.ready(),
        shortcut: Shortcut({ key: Key.s }),
        onSelect: move () => editors.save(),
      }),
      MenuItem.item({
        title: move () => editors.shown.get() == 0 ? "Close Window" : "Close Tab",
        enabled: move () => !editors.asking.get(),
        shortcut: Shortcut({ key: Key.w }),
        onSelect: move () => editors.closeCurrent(),
      })
    )}),
    MenuItem.edit,
    MenuItem.submenu({ title: "View", items: Array<MenuItem>(
      MenuItem.item({
        title: move () => sidebar.get() ? "Hide Sidebar" : "Show Sidebar",
        shortcut: Shortcut({ key: Key.s, control: target.macos, option: !target.macos }),
        onSelect: move () => animate(() => sidebar.set(!sidebar.get())),
      }),
      MenuItem.separator,
      MenuItem.item({
        title: () => "Next Tab",
        enabled: move () => editors.ready(),
        shortcut: Shortcut({ key: Key.bracketRight, shift: true }),
        onSelect: move () => editors.step(1),
      }),
      MenuItem.item({
        title: () => "Previous Tab",
        enabled: move () => editors.ready(),
        shortcut: Shortcut({ key: Key.bracketLeft, shift: true }),
        onSelect: move () => editors.step(-1),
      })
    )}),
    // Not MenuItem.window: its Close has the key that closes a tab here.
    MenuItem.submenu({ title: "Window", items: Array<MenuItem>(
      MenuItem.role(MenuRole.minimize),
      MenuItem.role(MenuRole.zoom),
      MenuItem.separator,
      MenuItem.role(MenuRole.bringAllToFront)
    )})
  )});
}
