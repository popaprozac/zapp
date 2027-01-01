// The menu bar: a `Menu` value, set with app.menu(...). Items are written
// inline like views; shortcuts are typed. See docs/architecture.md.

import { thread } from "std/thread";
import { Signal } from "signals";
import { ImageSource } from "./icon.zs";

export struct Menu {
  // Submenus; on macOS the first is the app menu. On Windows each window has
  // the bar, or none when only app, edit and window are here.
  items: Array<MenuItem> = Array<MenuItem>();
}

// One type for every entry, so a submenu's items fit in one Array.
export enum MenuItem {
  item MenuEntry,
  submenu Submenu,
  picker MenuPicker,
  separator,
  role MenuRole,
  app,      // the app menu: About, Services, Hide, Hide Others, Show All, Quit
  edit,     // Edit: Undo, Redo, Cut, Copy, Paste, Select All
  window,   // Window: Close, Minimize, Zoom, Bring All to Front, and the window list
  recentFiles,   // Open Recent: zapp/files' list, whose files go to app.onOpenFile, and Clear Menu
}

export struct MenuEntry {
  // All but the shortcut are read each time the menu opens, and title, enabled,
  // checked and visible before the shortcut runs, so they follow any state: a
  // signal or a plain field. The shortcut is set once, when the menu is built.
  title: @thread(main) () => String;
  icon?: @thread(main) () => ImageSource;  // before the title
  enabled?: @thread(main) () => boolean;   // default true
  checked?: @thread(main) () => boolean;   // a checkmark; default false
  visible?: @thread(main) () => boolean;   // default true; a hidden item's shortcut does nothing
  tooltip?: @thread(main) () => String;    // shows while the pointer rests on it, where the system's menus have them
  shortcut?: Shortcut;
  onSelect: @thread(main) () => void;   // then Zapp settles, like Button.onPress
}

export struct Submenu {
  title: String;
  icon?: @thread(main) () => ImageSource;   // read once, as the menu is built
  items: Array<MenuItem> = Array<MenuItem>();
}

// One of several, as a Picker has them: an item for each option, with a mark at
// the chosen one. The mark is the platform's: a checkmark on macOS, a dot on
// Windows, a radio button on Linux.
export struct MenuPicker {
  selection: Signal<usize>;   // the chosen option's index, two-way; past the options, none has the mark
  // Read each time the menu opens, as titles are. The menu bar, a tray's menu
  // and the dock's have room for as many as there were when the menu was set.
  options: @thread(main) () => Array<String>;
}

// Standard items. Each but quit sends AppKit's action down the responder
// chain, so it acts on whatever has focus (a page or a text field) and AppKit
// disables it when nothing there handles it. The keys are macOS's; Windows
// shows its own, as Ctrl+Z and Alt+F4, and leaves out services, hide,
// hideOthers, showAll and bringAllToFront.
export enum MenuRole {
  about,            // "About <app>"
  services,         // the Services submenu
  hide,             // "Hide <app>", Cmd-H
  hideOthers,       // Option-Cmd-H
  showAll,
  quit,             // "Quit <app>", Cmd-Q, through app.quit(0) so run() returns
  undo,             // Cmd-Z
  redo,             // Shift-Cmd-Z
  cut,              // Cmd-X
  copy,             // Cmd-C
  paste,            // Cmd-V
  selectAll,        // Cmd-A
  close,            // Cmd-W, the key window
  minimize,         // Cmd-M
  zoom,
  bringAllToFront,
}

// A key and its modifiers. command means the platform's primary modifier.
export struct Shortcut {
  key: Key;
  command: boolean = true;
  shift: boolean = false;
  option: boolean = false;
  control: boolean = false;
}

export enum Key {
  a, b, c, d, e, f, g, h, i, j, k, l, m,
  n, o, p, q, r, s, t, u, v, w, x, y, z,
  digit0, digit1, digit2, digit3, digit4, digit5, digit6, digit7, digit8, digit9,
  minus, equal, bracketLeft, bracketRight, backslash, semicolon, quote,
  comma, period, slash, backquote,
  enter,            // Return
  tab, space, escape,
  delete,           // Delete (backspace)
  forwardDelete,
  up, down, left, right,
  home, end, pageUp, pageDown,
  f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12,
  other,            // a KeyPress of a key without a name here; no shortcut has it
}

// The key with the platform's `code`, by the platform's own table.
export function keyOf(code: i32, in codeOf: (key: Key) => i32): Key {
  for (const key of [
    Key.a, Key.b, Key.c, Key.d, Key.e, Key.f, Key.g, Key.h, Key.i, Key.j, Key.k, Key.l, Key.m,
    Key.n, Key.o, Key.p, Key.q, Key.r, Key.s, Key.t, Key.u, Key.v, Key.w, Key.x, Key.y, Key.z,
    Key.digit0, Key.digit1, Key.digit2, Key.digit3, Key.digit4, Key.digit5, Key.digit6, Key.digit7, Key.digit8, Key.digit9,
    Key.minus, Key.equal, Key.bracketLeft, Key.bracketRight, Key.backslash, Key.semicolon, Key.quote,
    Key.comma, Key.period, Key.slash, Key.backquote,
    Key.enter, Key.tab, Key.space, Key.escape, Key.delete, Key.forwardDelete,
    Key.up, Key.down, Key.left, Key.right, Key.home, Key.end, Key.pageUp, Key.pageDown,
    Key.f1, Key.f2, Key.f3, Key.f4, Key.f5, Key.f6, Key.f7, Key.f8, Key.f9, Key.f10, Key.f11, Key.f12,
  ]) {
    if (codeOf(key) == code) return key;
  }
  return Key.other;
}

// A shortcut as error messages name it: its modifiers in the menu bar's
// order, then its key, as in "⌃⌥⌘ Key.j".
internal function shortcutText(in shortcut: Shortcut): String {
  return `${shortcut.control ? "⌃" : ""}${shortcut.option ? "⌥" : ""}${shortcut.shift ? "⇧" : ""}${shortcut.command ? "⌘" : ""} ${shortcut.key}`;
}

// A picker's options as items.
@thread(main)
internal function optionsOf(in picker: MenuPicker): Array<MenuEntry> {
  const options = picker.options;
  const count = options().length;
  let entries = Array<MenuEntry>();
  let index: usize = 0;
  while (index < count) {
    const at = index;
    const shown = picker.selection;
    const chosen = picker.selection;
    entries.push(MenuEntry({
      title: move (): String => {
        const all = options();
        return at < all.length ? copy all[at] : "";
      },
      checked: move () => shown.get() == at,
      visible: move () => at < options().length,
      onSelect: move () => chosen.set(at),
    }));
    index = index + 1;
  }
  return entries;
}

// What an app gets when it sets no menu.
@thread(main)
internal function defaultMenu(): Menu {
  return Menu({ items: Array<MenuItem>(MenuItem.app, MenuItem.edit, MenuItem.window) });
}
