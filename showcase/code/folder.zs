// The open folder, whose tree the sidebar shows. A folder in it is read once
// it's opened, and again when the window comes to the front.
@thread(main);

import { Map } from "std/collections";
import { thread } from "std/thread";
import { Signal } from "signals";
import { schedule, signal, watch } from "zapp";
import { Entry, nameOf, parentOf, readFolder } from "./files.zs";

export class Folder {
  root: Signal<String>;              // its path, or "" when none is open
  at: String;                        // the same, but at once: a signal has a new value from the next flush
  open: Signal<Array<String>>;       // the paths of those open in the tree
  picked: Signal<Option<String>>;    // the path of the tree's row
  focused: Signal<boolean>;          // the tree has the keyboard
  changed: Signal<i32>;              // goes up as `inside` does
  inside: Map<String, Array<Entry>>;   // what's in each folder that shows
  tell: @thread(main) (problem: String) => void;

  // `root` and `open` may have a folder from last time.
  static function create(root: Signal<String>, open: Signal<Array<String>>, tell: @thread(main) (problem: String) => void): Folder {
    const at = root.peek();
    const folder = new Folder({
      root: root, at: at, open: open, picked: signal(Option<String>.none), focused: signal(false),
      changed: signal(0), inside: Map<String, Array<Entry>>(), tell: tell,
    });
    watch(move () => folder.showing(), move (before, now): void => folder.read(now, false));
    folder.reread();
    return folder;
  }

  function name(): String {
    const root = this.root.get();
    return nameOf(root);
  }

  // What's in a folder, or nothing until it's read.
  function entries(in path: String): Array<Entry> {
    const changes = this.changed.get();
    return match (this.inside.get(path)) {
      some(all) => copy all;
      none => Array<Entry>();
    };
  }

  function start(path: String): void {
    if (path == this.at) return;
    let folder = this;
    folder.at = copy path;
    folder.inside.clear();
    this.picked.set(Option<String>.none);
    this.open.set(Array<String>());
    this.root.set(path);
    this.change();
  }

  function close(): void {
    this.start("");
  }

  // A click on a folder in the tree, or Return.
  function toggle(path: String): void {
    const own = copy path;
    this.open.update(move (in before: Array<String>): Array<String> => toggled(before, own));
    this.picked.set(Option.some(path));
    this.focused.set(true);
  }

  function isOpen(in path: String): boolean {
    const open = this.open.get();
    return contains(open, path);
  }

  // Whether the tree has a folder at a path.
  function has(in path: String): boolean {
    match (this.inside.get(parentOf(path))) {
      some(all) => {
        for (const entry of all) {
          if (entry.path == path) return entry.folder;
        }
        return false;
      }
      none => return false;
    }
  }

  // Selects a file in the tree, with the folders around it open. One that
  // isn't in the folder leaves nothing selected.
  function show(path: String): void {
    const around = this.around(path);
    if (around.length == 0) {
      this.picked.set(Option<String>.none);
      return;
    }
    const open = this.open.peek();
    let closed = Array<String>();
    for (const each of around) {
      if (each != this.at && !contains(open, each)) closed.push(copy each);
    }
    if (closed.length > 0) {
      this.open.update(move (in before: Array<String>): Array<String> => {
        let now = copy before;
        for (const each of closed) {
          if (!contains(now, each)) now.push(copy each);
        }
        return now;
      });
    }
    this.picked.set(Option.some(path));
  }

  // The folders a path is in, up to the root; none when it isn't in there.
  private function around(in path: String): Array<String> {
    const root = copy this.at;
    let all = Array<String>();
    if (root == "" || !path.startsWith(root)) return all;
    let next = parentOf(path);
    while (next.byteLength > root.byteLength) {
      const up = parentOf(next);
      all.push(next);
      next = up;
    }
    if (next != root) return Array<String>();   // another folder whose name starts the same
    all.push(next);
    return all;
  }

  // The root, and the open folders that no closed one hides.
  private function showing(): Array<String> {
    const root = this.root.get();
    const open = this.open.get();
    let all = Array<String>();
    if (root == "") return all;
    all.push(copy root);
    for (const path of open) {
      const around = this.around(path);
      let shows = around.length > 0;
      for (const each of around) {
        if (each != root && !contains(open, each)) shows = false;
      }
      if (shows) all.push(copy path);
    }
    return all;
  }

  // Reads the folders that show and aren't read yet, or with `again` all that
  // show, and forgets the rest.
  private function read(in showing: Array<String>, again: boolean): void {
    let folder = this;
    let known = Map<String, Array<Entry>>();
    let wanted = Array<String>();
    for (const path of showing) {
      match (folder.inside.remove(path)) {
        some(all) => {
          known.set(copy path, all);
          if (again) wanted.push(copy path);
        }
        none => wanted.push(copy path);
      }
    }
    folder.inside = known;
    if (wanted.length == 0) return;
    schedule(async move (): void => {
      for (const path of wanted) {
        await folder.readOne(copy path);
      }
    });
  }

  function reread(): void {
    const showing = this.showing();
    this.read(showing, true);
  }

  private function change(): void {
    this.changed.update((in count: i32): i32 => count + 1);
  }

  private async function readOne(path: String): void {
    let folder = this;
    const wanted = copy path;
    const worker = thread.spawn(move (): Array<Entry> throws String => { return try readFolder(wanted); });
    const answer = attempt await worker;
    const showing = this.showing();
    if (this.at != this.root.peek() || !contains(showing, path)) return;   // closed since
    const first = !this.inside.has(path);
    match (answer) {
      success(all) => {
        const before = this.entries(path);
        if (!first && same(before, all)) return;
        folder.inside.set(path, all);
      }
      failure(problem) => {
        if (!first) return;   // one that's gone stays until what it's in is read
        const top = path == this.at;
        // One from last time may be gone without a row to miss it.
        if (top || this.has(path)) this.tell(`${nameOf(path)} can't be opened: ${problem}`);
        if (top) {
          this.close();
          return;
        }
        folder.inside.set(path, Array<Entry>());
      }
    }
    this.change();
  }
}

// The same paths without this one, or with it when it wasn't there.
export function toggled(in before: Array<String>, in path: String): Array<String> {
  let now = Array<String>();
  for (const each of before) {
    if (each != path) now.push(copy each);
  }
  if (now.length == before.length) now.push(copy path);
  return now;
}

export function contains(in all: Array<String>, in path: String): boolean {
  for (const each of all) {
    if (each == path) return true;
  }
  return false;
}

function same(in one: Array<Entry>, in other: Array<Entry>): boolean {
  if (one.length != other.length) return false;
  let index: usize = 0;
  while (index < one.length) {
    if (one[index].path != other[index].path || one[index].folder != other[index].folder) return false;
    index = index + 1;
  }
  return true;
}
