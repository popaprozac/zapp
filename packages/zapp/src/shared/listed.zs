// A menu as one list of texts, for a system that keeps the list itself and
// tells the app which line was chosen, maybe later: Windows' taskbar. Plain
// values, no platform calls.

import names from "./names.h";

export class ListedItem {
  readonly title: String;   // "" for a line or a submenu
  readonly parent: i32;     // the place of the submenu it's in, or -1
  readonly flags: i32;      // names.h's
}

// A line for each item that can be chosen, and an empty one between two groups:
// where the menu has a line, and around a submenu. A title of two lines can't
// be in it.
export function listOf(in items: Array<ListedItem>): String {
  let list = "";
  let apart = false;
  let parent: i32 = -1;
  let index: usize = 0;
  while (index < items.length) {
    const item = items[index];
    if (item.title == "") {
      apart = true;
    } else if ((item.flags & names.ZAPP_ITEM_ON) != 0 && (item.flags & names.ZAPP_ITEM_HIDDEN) == 0 && isOneLine(in item.title)) {
      const between = list == "" ? "" : apart || item.parent != parent ? "\n\n" : "\n";
      list = `${list}${between}${lineOf(index, in item.title, (item.flags & names.ZAPP_ITEM_CHECKED) != 0)}`;
      apart = false;
      parent = item.parent;
    }
    index = index + 1;
  }
  return list;
}

// Whether `line` is that item's. Its checkmark may have changed since.
export function isLineOf(in line: String, index: usize, in title: String): boolean {
  return title != "" && (line == lineOf(index, in title, false) || line == lineOf(index, in title, true));
}

function isOneLine(in title: String): boolean {
  let index: usize = 0;
  while (index < title.byteLength) {
    if (title.byteAt(index) == 10) return false;
    index = index + 1;
  }
  return true;
}

function lineOf(index: usize, in title: String, checked: boolean): String {
  return `${index} ${checked ? "✓ " : ""}${title}`;
}
