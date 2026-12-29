// The menu bar: a `Menu` value, set with app.menu(...). Items are written
// inline like views; shortcuts are typed. See docs/architecture.md.

import { thread } from "std/thread";

export struct Menu {
  // Submenus; on macOS the first is the app menu. On Windows each window has
  // the bar, or none when only app, edit and window are here.
  items: Array<MenuItem> = Array<MenuItem>();
}

// One type for every entry, so a submenu's items fit in one Array.
export enum MenuItem {
  item MenuEntry,
  submenu Submenu,
  separator,
  role MenuRole,
  app,      // the app menu: About, Services, Hide, Hide Others, Show All, Quit
  edit,     // Edit: Undo, Redo, Cut, Copy, Paste, Select All
  window,   // Window: Close, Minimize, Zoom, Bring All to Front, and the window list
  recentFiles,   // Open Recent: zapp/files' list, whose files go to app.onOpenFile, and Clear Menu
}

export struct MenuEntry {
  // title, enabled, checked, and visible are read each time the menu opens
  // and before the shortcut runs, so they follow any state: a signal or a
  // plain field. The shortcut is set once, when the menu is built.
  title: @thread(main) () => String;
  enabled?: @thread(main) () => boolean;   // default true
  checked?: @thread(main) () => boolean;   // a checkmark; default false
  visible?: @thread(main) () => boolean;   // default true; a hidden item's shortcut does nothing
  shortcut?: Shortcut;
  onSelect: @thread(main) () => void;   // then Zapp settles, like Button.onPress
}

export struct Submenu {
  title: String;
  items: Array<MenuItem> = Array<MenuItem>();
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
}

// A shortcut as error messages name it: its modifiers in the menu bar's
// order, then its key, as in "⌃⌥⌘ Key.j".
internal function shortcutText(in shortcut: Shortcut): String {
  return `${shortcut.control ? "⌃" : ""}${shortcut.option ? "⌥" : ""}${shortcut.shift ? "⇧" : ""}${shortcut.command ? "⌘" : ""} ${shortcut.key}`;
}

// What an app gets when it sets no menu.
@thread(main)
internal function defaultMenu(): Menu {
  return Menu({ items: Array<MenuItem>(MenuItem.app, MenuItem.edit, MenuItem.window) });
}
