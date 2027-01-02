// The list to go to a file or run a command: what's typed, and what fits it
// best. scan.zs lists the files, and fit.zs says how well a name fits.
@thread(main);

import math from "std/math";
import { Mutex } from "std/sync";
import { target } from "std/target";
import { thread } from "std/thread";
import { Size } from "layout";
import { Signal } from "signals";
import { animate, Animation, Curve, schedule, signal } from "zapp";
import { homeFolder } from "zapp/files";
import { Key, MenuEntry, Shortcut } from "zapp/menu";
import { endOf, folderOf, isIn, moved, nameOf, parentOf, pathIn } from "./files.zs";
import { fit, scattered, wordOf } from "./fit.zs";
import { contains } from "./folder.zs";
import { Listed, Newest, filesIn } from "./scan.zs";

// A row: a file, or a command.
export struct Choice {
  key: String;
  name: String;
  heading: String = "";   // over the first of the files, and of the commands
  path: String = "";      // a file's
  folder: String = "";
  command: usize = 0;     // a command's place in `commands`
  keys: String = "";      // its shortcut
}

// The list has no more rows than this, and doesn't scroll: more letters
// narrow it.
const most: usize = 10;

// Shorter than what else moves: it opens often, and typing starts at once.
function quick(): Animation {
  return Animation({ duration: 0.16, curve: Curve.easeOut });
}

export class Jump {
  open: Signal<boolean>;
  typing: Signal<boolean>;        // the field has the keyboard
  text: Signal<String>;
  rows: Signal<Array<Choice>>;
  picked: Signal<String>;         // the key of the row that Return takes
  nothing: Signal<boolean>;       // nothing fits what's typed
  size: Signal<Size>;             // the window's; a low one has room for fewer rows
  commands: Array<MenuEntry>;
  seen: Array<String>;            // the files that showed, newest first
  left: Array<String>;            // where something was until the app moved it: the recent ones still have that
  last: Array<String>;            // those and the recent ones, the one that shows at the end
  shown: String;                  // that one, or ""
  root: String;                   // the folder that's open, or ""
  listed: Listed;
  listing: boolean;
  number: i32;                    // of the newest listing
  newest: Newest;

  static function create(size: Size): Jump {
    const first: i32 = 0;
    return new Jump({
      open: signal(false), typing: signal(false), text: signal(""), rows: signal(Array<Choice>()), picked: signal(""),
      nothing: signal(false), size: signal(size), commands: Array<MenuEntry>(), seen: Array<String>(), left: Array<String>(), last: Array<String>(),
      shown: "", root: "", listed: Listed(), listing: false, number: first, newest: new Newest({ number: Mutex(first) }),
    });
  }

  // A file shows now.
  function see(path: String): void {
    let jump = this;
    if (this.seen.length > 0 && this.seen[0] == path) return;
    let seen = Array<String>(copy path);
    for (const each of this.seen) {
      if (each != path && seen.length < 50) seen.push(copy each);
    }
    jump.seen = seen;
  }

  // What was at `from` is at `to` now, or gone if that's "".
  function follow(from: String, in to: String): void {
    let jump = this;
    let seen = Array<String>();
    for (const path of this.seen) {
      if (!isIn(path, from)) seen.push(copy path);
      else if (to != "") seen.push(moved(path, from, to));
    }
    jump.seen = seen;
    jump.left.push(from);
  }

  private function hasLeft(in path: String): boolean {
    for (const from of this.left) {
      if (isIn(path, from)) return true;
    }
    return false;
  }

  // Opens with nothing typed. The files from the time before are there at
  // once, until the folder's are listed again.
  function start(root: String, shown: String, recent: Array<String>): void {
    let jump = this;
    if (root != this.root) jump.listed = Listed();
    jump.root = copy root;
    jump.shown = copy shown;
    let last = Array<String>();
    for (const path of this.seen) {
      if (path != shown) last.push(copy path);
    }
    for (const path of recent) {
      if (path != shown && !contains(last, path) && !this.hasLeft(path)) last.push(copy path);
    }
    if (shown != "") last.push(shown);
    jump.last = last;
    const number = this.number + 1;
    jump.number = number;
    this.newest.number.withLock((inout now): void => { now = number; });
    jump.listing = root != "";
    if (jump.listing) schedule(async move (): void => await jump.list(copy root, number));
    this.text.set("");
    this.look("", false);
    animate(() => jump.open.set(true), quick());
    this.typing.set(true);
  }

  function leave(): void {
    const jump = this;
    animate(() => jump.open.set(false), quick());
    this.typing.set(false);
  }

  private async function list(root: String, number: i32): void {
    let jump = this;
    const newest = this.newest;
    const worker = thread.spawn(move (): Listed => filesIn(root, number, newest));
    const listed = await worker;
    if (number != this.number) return;
    jump.listed = listed;
    jump.listing = false;
    if (this.open.peek()) this.look(this.text.peek(), true);
  }

  // Puts what fits in the rows. The first is picked, or still the same one.
  function look(typed: String, again: boolean): void {
    const word = wordOf(typed);
    const rows = word.length == 0 ? this.lastOpen() : this.best(word);
    const before = this.picked.peek();
    let picked = rows.length == 0 ? "" : copy rows[0].key;
    for (const row of rows) {
      if (again && row.key == before) picked = copy before;
    }
    this.nothing.set(rows.length == 0 && word.length > 0 && !this.listing);
    this.picked.set(picked);
    this.rows.set(rows);
  }

  private function lastOpen(): Array<Choice> {
    const room = this.room();
    let rows = Array<Choice>();
    for (const path of this.last) {
      if (rows.length < room && path != this.shown) rows.push(this.fileRow(path, rows.length == 0 ? "Last open" : ""));
    }
    return rows;
  }

  // The group with the better first row is on top, and leaves the other some
  // room.
  private function best(in word: Array<u8>): Array<Choice> {
    const room = this.room();
    let files = this.filesFor(word, false, room);
    let commands = this.commandsFor(word, false, room);
    if (files.length == 0 && commands.length == 0) {
      files = this.filesFor(word, true, room);
      commands = this.commandsFor(word, true, room);
    }
    const filesFirst = commands.length == 0 || (files.length > 0 && files[0].score / step <= commands[0].score / step);
    const kept = room * 2 / 5;
    const fileCount = filesFirst ? least(files.length, room - least(commands.length, kept)) : least(files.length, kept);
    const commandCount = least(commands.length, room - fileCount);
    let rows = Array<Choice>();
    if (filesFirst) this.add(files, fileCount, "Files", inout rows);
    this.add(commands, commandCount, "Commands", inout rows);
    if (!filesFirst) this.add(files, fileCount, "Files", inout rows);
    return rows;
  }

  private function add(in hits: Array<Hit>, count: usize, heading: String, inout rows: Array<Choice>): void {
    let at: usize = 0;
    while (at < count) {
      const over = at == 0 ? copy heading : "";
      rows.push(hits[at].path == "" ? this.commandRow(hits[at].command, over) : this.fileRow(hits[at].path, over));
      at = at + 1;
    }
  }

  // A better fit is first, then a file that was open later, then a shorter
  // name. The files of a repository in the folder are after all others.
  private function filesFor(in word: Array<u8>, loose: boolean, room: usize): Array<Hit> {
    let top = Array<Hit>();
    const inside = this.root == "" ? "" : pathIn(this.root, "");
    let at: usize = 0;
    while (at < this.last.length) {
      const path = copy this.last[at];
      const name = path.byteLength - nameOf(path).byteLength;
      const level = levelOf(path, name, inside != "" && path.startsWith(inside) ? inside.byteLength : name, word, loose);
      if (level > 0) keep(inout top, room, path, 0, level * step + i32(at));
      at = at + 1;
    }
    at = 0;
    while (at < this.listed.paths.length) {
      const name = this.listed.names[at];
      const level = levelOf(this.listed.paths[at], name, inside.byteLength, word, loose);
      if (level > 0) {
        const size = this.listed.paths[at].byteLength - name;
        const apart = at < this.listed.own ? 0 : 10;
        keep(inout top, room, this.listed.paths[at], 0, (level + apart) * step + 100 + i32(least(size, 800)));
      }
      at = at + 1;
    }
    return top;
  }

  private function commandsFor(in word: Array<u8>, loose: boolean, room: usize): Array<Hit> {
    let top = Array<Hit>();
    let at: usize = 0;
    while (at < this.commands.length) {
      const title = this.titleOf(at);
      const level = this.canRun(at) ? levelOf(title, 0, 0, word, loose) : 0;
      if (level > 0) keep(inout top, room, "", at, level * step + i32(at));
      at = at + 1;
    }
    return top;
  }

  private function titleOf(command: usize): String {
    const title = this.commands[command].title;
    return title();
  }

  private function canRun(command: usize): boolean {
    return match (this.commands[command].enabled) {
      some(enabled) => enabled();
      none => true;
    };
  }

  private function fileRow(in path: String, heading: String): Choice {
    const inside = this.root == "" ? "" : pathIn(this.root, "");
    const around = parentOf(path);
    const home = homeFolder();
    const folder = inside == "" || !path.startsWith(inside) ? folderOf(path, home)
      : around.byteLength > inside.byteLength ? around.copyBytes(inside.byteLength, around.byteLength) : "";
    return Choice({ key: copy path, name: nameOf(path), heading: heading, path: copy path, folder: endOf(folder) });
  }

  private function commandRow(command: usize, heading: String): Choice {
    const keys = match (this.commands[command].shortcut) {
      some(shortcut) => keysOf(shortcut);
      none => "";
    };
    return Choice({ key: `command ${command}`, name: this.titleOf(command), heading: heading, command: command, keys: keys });
  }

  // How many rows the window has room for, between the field and its end.
  private function room(): usize {
    const { height } = this.size.peek();
    const rows = math.floor((height - 190) / rowHeight);
    return rows < 3 ? 3 : least(usize(rows), most);
  }

  // The row with the key, or none.
  function choice(in key: String): Option<Choice> {
    const rows = this.rows.peek();
    for (const row of rows) {
      if (row.key == key) return Option.some(copy row);
    }
    return Option<Choice>.none;
  }

  // Picks the next row, or the one before for -1, around the ends. Gives its
  // name.
  function move(by: i32): String {
    const rows = this.rows.peek();
    const count = i32(rows.length);
    if (count == 0) return "";
    const key = this.picked.peek();
    let at: i32 = 0;
    while (at < count - 1 && rows[usize(at)].key != key) {
      at = at + 1;
    }
    const next = usize((at + by + count) % count);
    this.picked.set(copy rows[next].key);
    return copy rows[next].name;
  }
}

export const rowHeight: f32 = 34;

// Between two levels of fitting, in a score.
const step: i32 = 1000;

struct Hit {
  path: String;
  command: usize;
  score: i32;   // lower is better
}

// How well a name fits, or else the path from `inside` on. 0 is not at all.
function levelOf(in text: String, name: usize, inside: usize, in word: Array<u8>, loose: boolean): i32 {
  if (loose) return scattered(text, name, word) ? 1 : 0;
  const level = fit(text, name, word);
  if (level > 0 || inside >= name) return level;
  const whole = fit(text, inside, word);
  return whole == 0 ? 0 : whole + 4;
}

// Puts a hit in its place among the best, unless there are enough or its file
// is there already: a recent one is in the folder's list too, with a worse
// score.
function keep(inout top: Array<Hit>, room: usize, in path: String, command: usize, score: i32): void {
  if (top.length == room && top[room - 1].score <= score) return;
  for (const hit of top) {
    if (path != "" && hit.path == path) return;
  }
  let next = Array<Hit>();
  let placed = false;
  for (const hit of top) {
    if (!placed && hit.score > score) {
      next.push(Hit({ path: copy path, command: command, score: score }));
      placed = true;
    }
    if (next.length < room) next.push(copy hit);
  }
  if (!placed) next.push(Hit({ path: copy path, command: command, score: score }));
  top = next;
}

function least(one: usize, other: usize): usize {
  return one < other ? one : other;
}

// A shortcut as the menus show it.
export function keysOf(in shortcut: Shortcut): String {
  const key = keyName(shortcut.key);
  if (target.macos) return `${shortcut.control ? "⌃" : ""}${shortcut.option ? "⌥" : ""}${shortcut.shift ? "⇧" : ""}${shortcut.command ? "⌘" : ""}${key}`;
  return `${shortcut.command || shortcut.control ? "Ctrl+" : ""}${shortcut.option ? "Alt+" : ""}${shortcut.shift ? "Shift+" : ""}${key}`;
}

// shortcut: only the keys that the menus here use; add others as they do.
function keyName(key: Key): String {
  if (key == Key.bracketLeft) return "[";
  if (key == Key.bracketRight) return "]";
  if (key == Key.up) return "↑";
  if (key == Key.down) return "↓";
  const name = `${key}`;   // as "Key.f"
  const letter = usize(name.byteAt(name.byteLength - 1)) - 97;
  return "ABCDEFGHIJKLMNOPQRSTUVWXYZ".copyBytes(letter, letter + 1);
}
