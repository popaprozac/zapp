@thread(main);

// The menu bar, and the menu a right click on a note in the list opens. Every
// command is a function of Notes, as the buttons' are.
import { target } from "std/target";
import { thread } from "std/thread";
import { Key, Menu, MenuItem, Shortcut } from "zapp/menu";
import { WindowRef } from "zapp/window";
import { Notes } from "./notes.zs";

export function menuBar(notes: Notes, window: WindowRef): Menu {
  return Menu({ items: Array<MenuItem>(
    MenuItem.app,
    MenuItem.submenu({ title: "File", items: Array<MenuItem>(
      MenuItem.item({
        title: () => "New Note",
        enabled: move () => notes.ready(),
        shortcut: Shortcut({ key: Key.n }),
        onSelect: move () => notes.add(),
      }),
      MenuItem.item({
        title: () => "Choose Folder…",
        enabled: move () => !notes.rename.open.get() && !notes.choosing.get(),
        shortcut: Shortcut({ key: Key.o }),
        onSelect: move () => notes.choose(window),
      }),
      MenuItem.separator,
      MenuItem.item({
        title: () => "Rename…",
        enabled: move () => notes.ready() && notes.file() != "",
        shortcut: Shortcut({ key: Key.r, shift: true }),
        onSelect: move () => notes.askName(notes.file()),
      }),
      // Not Cmd-Delete: in the text that deletes to the start of the line. On
      // Linux so does Ctrl-Shift-Backspace, and the text gets its keys first.
      MenuItem.item({
        title: () => target.windows ? "Move to Recycle Bin" : "Move to Trash",
        enabled: move () => notes.ready() && notes.file() != "",
        shortcut: Shortcut({ key: target.linux ? Key.d : Key.delete, shift: true }),
        onSelect: move () => notes.discard(notes.file()),
      })
    )}),
    MenuItem.edit,
    MenuItem.window
  )});
}

export function noteMenu(notes: Notes, file: String): Array<MenuItem> {
  const other = copy file;
  return Array<MenuItem>(
    MenuItem.item({ title: () => "Rename…", onSelect: move () => notes.askName(copy file) }),
    MenuItem.item({ title: () => target.windows ? "Move to Recycle Bin" : "Move to Trash", onSelect: move () => notes.discard(copy other) })
  );
}
