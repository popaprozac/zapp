// The field in the tree where a new file or folder, or one that's there, gets
// its name. folder.zs puts it in a row, and editors.zs uses what's typed.
@thread(main);

import { Signal } from "signals";
import { delay } from "std/time";
import { announce, schedule, signal } from "zapp";
import { Entry, Kind, pathIn } from "./files.zs";

export class Naming {
  row: Signal<String>;       // the path of the row that has the field, or ""
  name: Signal<String>;
  typing: Signal<boolean>;   // the field has the keyboard
  problem: Signal<String>;   // why the name can't be used
  apart: Signal<boolean>;    // the field is over the tree, as its row isn't in view
  at: String;                // as `row`, but at once: a signal has a new value from the next flush, and its row may not be there yet
  kind: Kind;
  folder: String;            // where the file is, or will be
  before: String;            // its name so far, or ""
  after: String;             // the row a new one comes after, or "" for its folder's first
  seen: boolean;             // the tree has made the field
  busy: boolean;             // the disk has the name

  static function create(): Naming {
    return new Naming({
      row: signal(""), name: signal(""), typing: signal(false), problem: signal(""), apart: signal(false),
      at: "", kind: Kind.file, folder: "", before: "", after: "", seen: false, busy: false,
    });
  }

  // A new one has a row whose path ends in a slash, which no other has.
  function start(kind: Kind, folder: String, before: String, after: String): void {
    let naming = this;
    naming.at = pathIn(folder, before);
    naming.kind = kind;
    naming.folder = folder;
    naming.before = copy before;
    naming.after = after;
    naming.seen = false;
    naming.busy = false;
    this.row.set(copy naming.at);
    this.name.set(before);
    this.problem.set("");
    this.apart.set(false);
    this.typing.set(true);
  }

  // Its row was only just made. A field can't take the keyboard until its row is
  // in the window, so it comes right after.
  function wait(): void {
    const naming = this;
    const own = copy this.at;
    this.row.set("");
    schedule(async move (): void => {
      await delay(1);
      if (naming.at == own) naming.row.set(copy own);
    });
  }

  function stop(): void {
    let naming = this;
    naming.at = "";
    naming.busy = false;
    this.row.set("");
    this.problem.set("");
    this.apart.set(false);
    this.typing.set(false);
  }

  function say(problem: String): void {
    if (problem == this.problem.peek()) return;
    if (problem != "") announce(copy problem);
    this.problem.set(problem);
  }

  // What the field is for, to a screen reader, and while it's empty.
  function label(): String {
    return this.kind == Kind.rename ? `New name for ${this.before}` : this.kind == Kind.folder ? "New folder" : "New file";
  }

  // Where a new one was started: the row before it, or the folder it's in.
  function origin(): String {
    return this.after == "" ? copy this.folder : copy this.after;
  }

  // Whether a new row goes in this folder.
  function adds(in folder: String): boolean {
    return this.at != "" && this.kind != Kind.rename && this.folder == folder && !this.apart.peek();
  }

  // The folder's rows with the new one among them.
  function added(in all: Array<Entry>): Array<Entry> {
    const own = Entry({ path: copy this.at, name: "", folder: false });
    let rows = Array<Entry>();
    if (this.after == "") rows.push(copy own);
    for (const entry of all) {
      rows.push(copy entry);
      if (entry.path == this.after) rows.push(copy own);
    }
    return rows;
  }
}
