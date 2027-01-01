// The search in the folder's files: what it looks for, and what it found.
// scan.zs does the looking.
@thread(main);

import { Mutex } from "std/sync";
import { thread } from "std/thread";
import { delay } from "std/time";
import { Signal } from "signals";
import { schedule, signal } from "zapp";
import { contains, toggled } from "./folder.zs";
import { Answer, Newest, Result, Unsaved, Wanted, limit, scan } from "./scan.zs";

export class Search {
  shown: Signal<boolean>;            // the sidebar has it in the tree's place
  text: Signal<String>;
  matchCase: Signal<boolean>;
  wholeWord: Signal<boolean>;
  typing: Signal<boolean>;           // the field has the keyboard
  picked: Signal<Option<String>>;    // the results' row
  focused: Signal<boolean>;          // they have the keyboard
  open: Signal<Array<String>>;       // the files whose lines show
  changed: Signal<i32>;              // goes up as `answer` does
  round: Signal<i32>;                // goes up when that's for something else
  slow: Signal<boolean>;             // it takes long enough to say so
  answer: Answer;
  answered: Wanted;                  // what it's the answer to
  number: i32;                       // of the newest search, and of the one that's answered
  done: i32;
  newest: Newest;

  static function create(): Search {
    const first: i32 = 0;
    const nothing = Wanted({ text: "", matchCase: false, wholeWord: false });
    return new Search({
      shown: signal(false), text: signal(""), matchCase: signal(false), wholeWord: signal(false), typing: signal(false),
      picked: signal(Option<String>.none), focused: signal(false), open: signal(Array<String>()),
      changed: signal(0), round: signal(0), slow: signal(false), answer: Answer(), answered: nothing,
      number: first, done: first, newest: new Newest({ number: Mutex(first) }),
    });
  }

  function wanted(): Wanted {
    return Wanted({ text: this.text.get(), matchCase: this.matchCase.get(), wholeWord: this.wholeWord.get() });
  }

  function files(): Array<Result> {
    const changes = this.changed.get();
    return copy this.answer.files;
  }

  function lines(in file: Result): Array<Result> {
    const changes = this.changed.get();
    return file.place < this.answer.lines.length ? copy this.answer.lines[file.place] : Array<Result>();
  }

  // How it went, over the results.
  function outcome(): String {
    const changes = this.changed.get();
    if (this.slow.get()) return "Searching…";
    const count = this.answer.count;
    const files = this.answer.files.length;
    if (this.answered.text == "") return "";
    if (count == 0) return "Nothing found";
    const lines = count == limit ? "10,000+ lines" : count == 1 ? "1 line" : `${count} lines`;
    return `${lines} in ${files == 1 ? "1 file" : `${files} files`}`;
  }

  // Looks again. The answer to an older search is dropped, and it stops early.
  function run(root: String, wanted: Wanted, unsaved: Array<Unsaved>): void {
    let search = this;
    const number = this.number + 1;
    search.number = number;
    this.newest.number.withLock((inout now): void => { now = number; });
    if (root == "" || wanted.text == "") {
      this.focused.set(false);   // the results go, and the next ones don't take the keyboard
      this.show(Answer(), wanted);
      return;
    }
    schedule(async move (): void => await search.look(copy root, copy wanted, copy unsaved, number));
    schedule(async move (): void => {
      await delay(200);
      if (search.number == number && search.done != number) search.slow.set(true);
    });
  }

  private async function look(root: String, wanted: Wanted, unsaved: Array<Unsaved>, number: i32): void {
    const newest = this.newest;
    const own = copy wanted;
    const worker = thread.spawn(async move (): Answer => await scan(root, own, unsaved, number, newest));
    const answer = await worker;
    if (number == this.number) this.show(answer, wanted);
  }

  // Every file is open, but for those the user closed in the same search.
  private function show(answer: Answer, wanted: Wanted): void {
    let search = this;
    const again = wanted.text == this.answered.text && wanted.matchCase == this.answered.matchCase && wanted.wholeWord == this.answered.wholeWord;
    const before = this.open.peek();
    let open = Array<String>();
    for (const file of answer.files) {
      if (!again || contains(before, file.path) || !this.has(file.path)) open.push(copy file.path);
    }
    if (!again) {
      this.picked.set(Option<String>.none);
      this.round.update((in count: i32): i32 => count + 1);
    }
    search.answer = answer;
    search.answered = wanted;
    search.done = this.number;
    this.slow.set(false);
    this.open.set(open);
    this.changed.update((in count: i32): i32 => count + 1);
  }

  private function has(in path: String): boolean {
    for (const file of this.answer.files) {
      if (file.path == path) return true;
    }
    return false;
  }

  function isOpen(in path: String): boolean {
    const open = this.open.get();
    return contains(open, path);
  }

  // The result of a row: a file, or a line in one.
  function result(in key: String): Option<Result> {
    for (const file of this.answer.files) {
      if (file.key == key) return Option.some(copy file);
      if (!key.startsWith(file.path)) continue;
      for (const line of this.answer.lines[file.place]) {
        if (line.key == key) return Option.some(copy line);
      }
    }
    return Option<Result>.none;
  }

  // Opens or closes a file's lines.
  function toggle(path: String): void {
    const own = copy path;
    this.open.update(move (in before: Array<String>): Array<String> => toggled(before, own));
    this.picked.set(Option.some(path));
    this.focused.set(true);
  }

  // Goes from the field to the results: to the row from before, or else to the
  // first line.
  function enter(): void {
    if (this.answer.count == 0) return;
    const row = this.picked.peek() ?? "";
    match (this.result(row)) {
      some(_) => {}
      none => this.picked.set(Option.some(copy this.answer.lines[0][0].key));
    }
    this.focused.set(true);
  }

  // Shows, with the keyboard in the field and what's selected to look for.
  function start(selected: String): void {
    if (selected != "" && !this.typing.get()) this.text.set(selected);
    this.shown.set(true);
    this.typing.set(true);
  }

  // The tree shows again. What it looks for stays, for the next time.
  function leave(): void {
    this.shown.set(false);
    this.typing.set(false);
    this.focused.set(false);
  }
}
