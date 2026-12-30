// The files someone last opened or saved with the app, for its Open Recent
// menu (MenuItem.recentFiles) and the system's own lists. Saved with the
// windows' places. Main thread only.

import fs from "std/fs";
import { Once, OnceLifetime } from "std/sync";
import { thread } from "std/thread";
import { Signal } from "signals";
import { MenuItem, Submenu } from "./menu.zs";

const MOST: usize = 10;

// Puts the file first in the list, whatever opened it: call it where the app
// has read or written one, as in onOpenFile and after a file dialog. The system
// gets it too: the Dock's menu on macOS, the taskbar's on Windows, for a file
// type the app opens, and the desktop's recent files on Linux.
@thread(main)
export function addRecentFile(in path: String): void {
  const shared = recents.get();
  const added = copy path;
  shared.paths.update(move (in all: Array<String>): Array<String> => withRecent(in all, copy added));
  const note = shared.note;
  note(in path);
}

// The full paths, newest first, 10 at most. Tracked, like a signal.
@thread(main)
export function recentFiles(): Array<String> {
  const shared = recents.get();
  return shared.paths.get();
}

// Empties the list, and takes its files out of the system's.
@thread(main)
export function clearRecentFiles(): void {
  const shared = recents.get();
  const all = shared.paths.peek();
  const forget = shared.forget;
  forget(in all);
  shared.paths.set(Array<String>());
}

// What App.create() made: zapp.zs imports this module, so this one can't name
// App.
@thread(main)
internal class Recents {
  paths: Signal<Array<String>>;
  open: @thread(main) (in path: String) => void;
  note: @thread(main) (in path: String) => void;
  forget: @thread(main) (in paths: Array<String>) => void;
}

const recents = Once<Recents>();

@thread(main)
internal function publishRecents(link: Recents): OnceLifetime<Recents> {
  return recents.initialize(move link);
}

function withRecent(in all: Array<String>, path: String): Array<String> {
  let next = Array<String>(copy path);
  for (const each of all) {
    if (each != path && next.length < MOST) next.push(copy each);
  }
  return next;
}

// Those still there.
// shortcut: a drive that isn't connected loses its files, and a network one
// that doesn't answer holds up the start; check as the menu opens if it matters.
internal function remaining(in all: Array<String>): Array<String> {
  let next = Array<String>();
  for (const each of all) {
    if (fs.exists(each)) next.push(copy each);
  }
  return next;
}

// MenuItem.recentFiles: a place for each file, which shows while there is one.
@thread(main)
internal function recentMenu(): Submenu {
  let items = Array<MenuItem>(MenuItem.item({ title: () => "No Recent Files", enabled: () => false, visible: () => recentFiles().length == 0, onSelect: () => {} }));
  let index: usize = 0;
  while (index < MOST) {
    const at = index;
    items.push(MenuItem.item({ title: move () => titleAt(at), visible: move () => at < recentFiles().length, onSelect: move () => openAt(at) }));
    index = index + 1;
  }
  items.push(MenuItem.separator);
  items.push(MenuItem.item({ title: () => "Clear Menu", enabled: () => recentFiles().length > 0, onSelect: () => clearRecentFiles() }));
  return Submenu({ title: "Open Recent", items: items });
}

@thread(main)
function openAt(index: usize): void {
  const all = recentFiles();
  if (index >= all.length) return;
  const open = recents.get().open;
  open(in all[index]);
}

// The file's name, and its folder's when another in the list has that name.
@thread(main)
function titleAt(index: usize): String {
  const all = recentFiles();
  if (index >= all.length) return "";
  const name = nameOf(in all[index]);
  let same: usize = 0;
  for (const each of all) {
    if (nameOf(in each) == name) same = same + 1;
  }
  return same < 2 ? name : `${name} — ${folderOf(in all[index])}`;
}

internal function nameOf(in path: String): String {
  return path.copyBytes(afterSlash(in path, path.byteLength), path.byteLength);
}

function folderOf(in path: String): String {
  const name = afterSlash(in path, path.byteLength);
  if (name == 0) return "";
  return path.copyBytes(afterSlash(in path, name - 1), name - 1);
}

// Where what follows the last / or \ before `end` starts.
function afterSlash(in path: String, end: usize): usize {
  let at = end;
  while (at > 0 && path.byteAt(at - 1) != 47 && path.byteAt(at - 1) != 92) {
    at = at - 1;
  }
  return at;
}
