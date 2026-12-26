// The Windows menus: the bar at the top of each window, views' context menus
// and pages' menus, from zapp/menu's values. menu.h shows them.

import math from "std/math";
import { thread } from "std/thread";
import { Menu, MenuEntry, MenuItem, MenuRole, Shortcut, Key, Submenu } from "../menu.zs";
import { MessageOptions, PageMenuItem, PagePopup } from "../platform.zs";
import { message } from "./dialog.zs";
import { keyCode, keysText, modifiersOf } from "./keys.zs";
import native from "./native.h";

// What an item native.h numbered does; neither for a submenu or a line.
@thread(main)
class Item {
  entry: Option<MenuEntry>;
  role: Option<MenuRole>;
}

@thread(main)
internal class WindowsMenu {
  number: i32;
  private items: Array<Item>;
  private settle: @thread(main) () => void;
  private quit: @thread(main) () => void;

  constructor(in items: Array<MenuItem>, settle: @thread(main) () => void, quit: @thread(main) () => void) {
    this.number = native.win_menu_new();
    this.items = Array<Item>();
    this.settle = settle;
    this.quit = quit;
    this.add(in items, -1);
  }

  internal function dispose(): void {
    native.win_menu_drop(this.number);
  }

  // What native.h tells about an item. 1 when its key ran it.
  internal function heard(kind: i32, index: i32): i32 {
    const item = this.items[usize(index)];
    match (in item.entry) {
      some(own) => {
        const flags = flagsOf(in own);
        if (kind == native.WIN_SHOWS) {
          const title = own.title();
          native.win_menu_item(title, flags);
          return 0;
        }
        if ((flags & native.WIN_ITEM_ON) == 0 || (flags & native.WIN_ITEM_HIDDEN) != 0) return 0;
        const run = own.onSelect;
        run();
        this.settle();
        return 1;
      }
      none => {}
    }
    const role = item.role;
    match (role) {
      some(standard) => {
        if (kind == native.WIN_SHOWS) native.win_menu_item(roleTitle(standard), roleReady(standard) ? native.WIN_ITEM_ON : 0);
        else this.act(standard);
      }
      none => {}
    }
    return 0;
  }

  private function act(role: MenuRole): void {
    const window = native.win_in_front();
    match (role) {
      about => {
        const about = MessageOptions({ message: appName() });
        message(in about, isize(window), (answer: Option<usize>): void => {});
      }
      quit => this.quit();
      undo => native.win_edit(window, native.WIN_UNDO);
      redo => native.win_edit(window, native.WIN_REDO);
      cut => native.win_edit(window, native.WIN_CUT);
      copy => native.win_edit(window, native.WIN_COPY);
      paste => native.win_edit(window, native.WIN_PASTE);
      selectAll => native.win_edit(window, native.WIN_SELECT_ALL);
      close => native.win_ask_close(window, 1);
      minimize => native.win_minimize(window, 1);
      zoom => native.win_zoom(window, (native.win_state(window) & native.WIN_ZOOMED) != 0 ? 0 : 1);
      _ => {}
    }
  }

  private function add(inout this, in items: Array<MenuItem>, parent: i32): void {
    let index: usize = 0;
    while (index < items.length) {
      this.addItem(in items[index], parent);
      index = index + 1;
    }
  }

  private function addItem(inout this, in item: MenuItem, parent: i32): void {
    match (in item) {
      item(entry) => {
        const title = entry.title();
        const at = this.put(parent, native.WIN_ITEM, in title, flagsOf(in entry), new Item({ entry: Option.some(copy entry), role: Option.none }));
        match (in entry.shortcut) {
          some(shortcut) => native.win_menu_keys(this.number, at, keysText(in shortcut), keyCode(shortcut.key), modifiersOf(in shortcut));
          none => {}
        }
      }
      submenu(submenu) => this.addSubmenu(in submenu.title, in submenu.items, parent);
      separator => {
        const at = this.put(parent, native.WIN_SEPARATOR, "", 0, new Item({ entry: Option.none, role: Option.none }));
      }
      role(role) => this.addRole(role, parent);
      app => {
        const name = appName();
        const items = Array<MenuItem>(MenuItem.role(MenuRole.about), MenuItem.separator, MenuItem.role(MenuRole.quit));
        this.addSubmenu(in name, in items, parent);
      }
      edit => {
        const items = Array<MenuItem>(
          MenuItem.role(MenuRole.undo),
          MenuItem.role(MenuRole.redo),
          MenuItem.separator,
          MenuItem.role(MenuRole.cut),
          MenuItem.role(MenuRole.copy),
          MenuItem.role(MenuRole.paste),
          MenuItem.role(MenuRole.selectAll)
        );
        this.addSubmenu("Edit", in items, parent);
      }
      window => {
        const items = Array<MenuItem>(MenuItem.role(MenuRole.minimize), MenuItem.role(MenuRole.zoom), MenuItem.separator, MenuItem.role(MenuRole.close));
        this.addSubmenu("Window", in items, parent);
      }
    }
  }

  private function addSubmenu(inout this, in title: String, in items: Array<MenuItem>, parent: i32): void {
    const at = this.put(parent, native.WIN_SUBMENU, in title, 0, new Item({ entry: Option.none, role: Option.none }));
    this.add(in items, at);
  }

  // The keys are only shown: the field, the page or the window has them.
  private function addRole(inout this, role: MenuRole, parent: i32): void {
    const title = roleTitle(role);
    if (title == "") return;
    const at = this.put(parent, native.WIN_ITEM, in title, native.WIN_ITEM_ON, new Item({ entry: Option.none, role: Option.some(role) }));
    const keys = roleKeys(role);
    if (keys != "") native.win_menu_keys(this.number, at, keys, 0, 0);
  }

  private function put(inout this, parent: i32, kind: i32, in title: String, flags: i32, item: Item): i32 {
    this.items.push(item);
    return native.win_menu_add(this.number, parent, kind, title, flags);
  }
}

// Whether `menu` has only standard menus. Those add no bar: Windows has what
// is in them on the title bar, on keys, and in each field's own menu.
internal function isStandard(in menu: Menu): boolean {
  let index: usize = 0;
  while (index < menu.items.length) {
    match (in menu.items[index]) {
      app => {}
      edit => {}
      window => {}
      _ => return false;
    }
    index = index + 1;
  }
  return true;
}

@thread(main)
function flagsOf(in entry: MenuEntry): i32 {
  let flags: i32 = native.WIN_ITEM_ON;
  match (in entry.enabled) {
    some(read) => {
      if (!read()) flags = 0;
    }
    none => {}
  }
  match (in entry.checked) {
    some(read) => flags = flags | native.WIN_ITEM_CHECKS | (read() ? native.WIN_ITEM_CHECKED : 0);
    none => {}
  }
  match (in entry.visible) {
    some(read) => {
      if (!read()) flags = flags | native.WIN_ITEM_HIDDEN;
    }
    none => {}
  }
  return flags;
}

// "" for one that only macOS has, which is left out.
@thread(main)
function roleTitle(role: MenuRole): String {
  return match (role) {
    about => `About ${appName()}`;
    quit => "Exit";
    undo => "Undo";
    redo => "Redo";
    cut => "Cut";
    copy => "Copy";
    paste => "Paste";
    selectAll => "Select All";
    close => "Close";
    minimize => "Minimize";
    zoom => (native.win_state(native.win_in_front()) & native.WIN_ZOOMED) != 0 ? "Restore" : "Maximize";
    _ => "";
  };
}

function roleKeys(role: MenuRole): String {
  return match (role) {
    undo => "Ctrl+Z";
    redo => "Ctrl+Y";
    cut => "Ctrl+X";
    copy => "Ctrl+C";
    paste => "Ctrl+V";
    selectAll => "Ctrl+A";
    close => "Alt+F4";
    _ => "";
  };
}

// Whether something is there for it to act on.
@thread(main)
function roleReady(role: MenuRole): boolean {
  const edits = native.win_edits(native.win_in_front()) != 0;
  return match (role) {
    undo => edits;
    redo => edits;
    cut => edits;
    copy => edits;
    paste => edits;
    selectAll => edits;
    _ => true;
  };
}

@thread(main)
function appName(): String {
  const name = native.win_app_name();
  return String.from(name);
}

// A view's context menu, made from `items` each time it opens.
@thread(main)
internal class ContextMenu {
  items: @thread(main) () => Array<MenuItem>;
  settle: @thread(main) () => void;
  quit: @thread(main) () => void;
  shown: Option<WindowsMenu>;   // the last one, which its items still name

  // The number of a new menu to show.
  internal function build(): i32 {
    let context = this;
    context.drop();
    const items = context.items();
    const menu = new WindowsMenu(in items, context.settle, context.quit);
    context.shown = Option.some(menu);
    return menu.number;
  }

  internal function drop(): void {
    let context = this;
    const shown = context.shown;
    match (shown) {
      some(menu) => menu.dispose();
      none => {}
    }
    context.shown = Option.none;
  }
}

// Shows a page's menu in window `window` until it closes; the chosen item's
// id, if any.
@thread(main)
internal function popUpPageMenu(window: isize, in popup: PagePopup): Option<i32> {
  const menu = native.win_menu_new();
  let ids = Array<i32>();
  addPageItems(menu, -1, in popup.items, inout ids);
  const at = native.win_menu_pop(menu, i32(window), popup.positioned ? 1 : 0, math.toF32(popup.x), math.toF32(popup.y));
  native.win_menu_drop(menu);
  if (at < 0 || ids[usize(at)] == 0) return Option.none;
  return Option.some(ids[usize(at)]);
}

// `ids` gets each item's id at the number native.h gave the item.
@thread(main)
function addPageItems(menu: i32, parent: i32, in items: Array<PageMenuItem>, inout ids: Array<i32>): void {
  let index: usize = 0;
  while (index < items.length) {
    addPageItem(menu, parent, in items[index], inout ids);
    index = index + 1;
  }
}

@thread(main)
function addPageItem(menu: i32, parent: i32, in item: PageMenuItem, inout ids: Array<i32>): void {
  const kind = item.separator ? native.WIN_SEPARATOR : item.items.length > 0 ? native.WIN_SUBMENU : native.WIN_ITEM;
  const flags = (item.enabled ? native.WIN_ITEM_ON : 0) | (item.checked ? native.WIN_ITEM_CHECKS | native.WIN_ITEM_CHECKED : 0);
  const at = native.win_menu_add(menu, parent, kind, item.title, flags);
  ids.push(item.id);
  addPageItems(menu, at, in item.items, inout ids);
}
