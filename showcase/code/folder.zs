// The open folder, whose tree the sidebar shows. A folder in it is read once
// it's opened, again when the window comes to the front, and after the app itself
// has changed what's in it.
@thread(main);

import { Map } from "std/collections";
import { thread } from "std/thread";
import { delay } from "std/time";
import { Signal } from "signals";
import { schedule, signal, watch } from "zapp";
import { Entry, Kind, isIn, moved, nameFrom, nameOf, nameProblem, parentOf, pathIn, pathOf, readFolder, takenBy } from "./files.zs";
import { Naming } from "./naming.zs";

export class Folder {
  root: Signal<String>;              // its path, or "" when none is open
  at: String;                        // the same, but at once: a signal has a new value from the next flush
  open: Signal<Array<String>>;       // the paths of those open in the tree
  picked: Signal<Option<String>>;    // the path of the tree's row
  focused: Signal<boolean>;          // the tree has the keyboard, or the field in it
  naming: Naming;
  changed: Signal<i32>;              // goes up as `inside` does
  inside: Map<String, Array<Entry>>;   // what's in each folder that shows
  tell: @thread(main) (problem: String) => void;

  // `root` and `open` may have a folder from last time.
  static function create(root: Signal<String>, open: Signal<Array<String>>, tell: @thread(main) (problem: String) => void): Folder {
    const at = root.peek();
    const folder = new Folder({
      root: root, at: at, open: open, picked: signal(Option<String>.none), focused: signal(false), naming: Naming.create(),
      changed: signal(0), inside: Map<String, Array<Entry>>(), tell: tell,
    });
    watch(move () => folder.showing(), move (before, now): void => folder.read(now, false));
    watch(move () => folder.naming.name.get(), move (before, now): void => {
      if (folder.naming.at != "") folder.naming.say(folder.problemWith(now, false));
    });
    folder.reread();
    return folder;
  }

  function name(): String {
    const root = this.root.get();
    return nameOf(root);
  }

  // What's in a folder, or nothing until it's read, with the row that waits for
  // its name.
  function entries(in path: String): Array<Entry> {
    const changes = this.changed.get();
    const all = match (this.inside.get(path)) {
      some(all) => copy all;
      none => Array<Entry>();
    };
    return this.naming.adds(path) ? this.naming.added(all) : all;
  }

  function start(path: String): void {
    if (path == this.at) return;
    let folder = this;
    this.naming.stop();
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
    this.pick(path);
  }

  // Selects a row, and gives the tree the keyboard.
  function pick(path: String): void {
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
    this.openAll(around);
    this.picked.set(Option.some(path));
  }

  private function openAll(in paths: Array<String>): void {
    const open = this.open.peek();
    let closed = Array<String>();
    for (const each of paths) {
      if (each != this.at && !contains(open, each)) closed.push(copy each);
    }
    if (closed.length == 0) return;
    this.open.update(move (in before: Array<String>): Array<String> => {
      let now = copy before;
      for (const each of closed) {
        if (!contains(now, each)) now.push(copy each);
      }
      return now;
    });
  }

  // Where a new file or folder goes: in the selected folder, or after the file.
  function place(): String {
    return this.naming.at != "" && this.naming.kind != Kind.rename ? this.naming.origin() : this.picked.peek() ?? "";
  }

  // Whether a path is in the folder, and not the folder itself.
  function holds(in path: String): boolean {
    return this.around(path).length > 0;
  }

  // Puts the name field in the tree: on a row to rename it, or for a new file or
  // folder in the folder at a path, or after the file there.
  function startNaming(kind: Kind, at: String): void {
    const naming = this.naming;
    if (this.at == "" || naming.busy) return;
    const held = this.holds(at);
    if (kind == Kind.rename) {
      if (!held) return;
      this.show(copy at);
      naming.start(kind, parentOf(at), nameOf(at), "");
    } else {
      let inside = copy this.at;
      let after = "";
      if (held && this.has(at)) {
        inside = copy at;
      } else if (held) {
        inside = parentOf(at);
        after = copy at;
      }
      if (held) this.show(copy at);
      this.openAll(Array<String>(copy inside));
      naming.start(kind, inside, "", after);
      // Selected, as macOS draws a field in any other row with a look of its own.
      this.picked.set(Option.some(copy naming.at));
      this.change();
    }
    schedule(async move (): void => await this.findRow(copy naming.at));
  }

  // A tree only has the rows that are in view, and scrolls to one as it gets
  // selected. So one that's selected but out of view is selected anew. When the
  // row still isn't there, the field goes over the tree.
  private async function findRow(row: String): void {
    const naming = this.naming;
    let turns = 0;
    while (turns < 10 && naming.at == row && !naming.seen) {
      if (turns == 3) this.picked.set(Option<String>.none);
      await delay(10);
      if (turns == 3) this.picked.set(Option.some(copy row));
      turns = turns + 1;
    }
    if (naming.at != row || naming.seen) return;
    naming.apart.set(true);
    this.change();
  }

  // The selection goes back from the row of a new one, if it's still there.
  function stopNaming(): void {
    const naming = this.naming;
    if (naming.at == "") return;
    const row = copy naming.at;
    const origin = naming.origin();
    if (naming.kind != Kind.rename) {
      this.picked.update(move (in before: Option<String>): Option<String> => (before ?? "") == row ? Option.some(copy origin) : copy before);
    }
    naming.stop();
    this.change();
  }

  // Why what's typed can't be the name, or "". The disk has the last word.
  function problemWith(in typed: String, done: boolean): String {
    const naming = this.naming;
    const name = nameFrom(typed);
    if (name == "") return done ? "Type a name first" : "";
    if (name == naming.before) return "";
    const problem = nameProblem(name, naming.kind, done);
    if (problem != "") return problem;
    const path = pathOf(naming.folder, name);
    match (this.inside.get(parentOf(path))) {
      some(all) => {
        for (const entry of all) {
          if (entry.path == path) return takenBy(name);
        }
      }
      none => {}
    }
    return "";
  }

  // What the app has just read in a folder, after a change of its own there.
  function take(path: String, all: Array<Entry>): void {
    let folder = this;
    const showing = this.showing();
    if (contains(showing, path)) folder.inside.set(path, all);
    this.change();
  }

  // What was at `from` is at `to` now, with all that's in it. What's around it
  // has to be read again.
  function move(from: String, to: String): void {
    let folder = this;
    if (isIn(this.naming.folder, from)) this.stopNaming();
    const showing = this.showing();
    for (const path of showing) {
      if (!isIn(path, from)) continue;
      match (folder.inside.remove(path)) {
        some(all) => {
          let now = Array<Entry>();
          for (const entry of all) {
            now.push(Entry({ path: moved(entry.path, from, to), name: copy entry.name, folder: entry.folder }));
          }
          folder.inside.set(moved(path, from, to), now);
        }
        none => {}
      }
    }
    const old = copy from;
    const next = copy to;
    this.open.update(move (in before: Array<String>): Array<String> => {
      let now = Array<String>();
      for (const path of before) {
        now.push(moved(path, old, next));
      }
      return now;
    });
    this.picked.update(move (in before: Option<String>): Option<String> => match (in before) {
      some(path) => Option.some(moved(path, from, to));
      none => Option<String>.none;
    });
  }

  // What was at a path is gone. The row after it is selected if it was, or the
  // one before.
  function forget(path: String): void {
    let folder = this;
    const around = parentOf(path);
    let next = Option<String>.none;
    match (folder.inside.remove(around)) {
      some(all) => {
        let left = Array<Entry>();
        let at: usize = 0;
        while (at < all.length) {
          if (all[at].path != path) left.push(copy all[at]);
          else if (at + 1 < all.length) next = Option.some(copy all[at + 1].path);
          else if (at > 0) next = Option.some(copy all[at - 1].path);
          at = at + 1;
        }
        folder.inside.set(around, left);
      }
      none => {}
    }
    const gone = copy path;
    this.open.update(move (in before: Array<String>): Array<String> => {
      let now = Array<String>();
      for (const each of before) {
        if (!isIn(each, gone)) now.push(copy each);
      }
      return now;
    });
    match (this.picked.peek()) {
      some(picked) => {
        if (isIn(picked, path)) this.picked.set(next);
      }
      none => {}
    }
    this.change();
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
