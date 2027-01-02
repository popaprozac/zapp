// The search in the folder's files: what it looks for, what it found, and what
// goes in its place. scan.zs does the looking, and replace.zs the replacing.
@thread(main);

import { Mutex } from "std/sync";
import { thread } from "std/thread";
import { delay } from "std/time";
import { Signal } from "signals";
import { schedule, signal } from "zapp";
import { contains, toggled } from "./folder.zs";
import { Done, Job, Listed, Swap, mostKept } from "./replace.zs";
import { Answer, Newest, Result, Unsaved, Wanted, scan } from "./scan.zs";

// A match that the user left out of the replacing, or a whole file. It has no
// line number: the same search runs again by itself, after a line more or less.
struct LeftOut {
  path: String;
  text: String = "";   // what its row shows; "" for a file
  before: i32 = 0;     // how many rows with the same text are before it
}

export class Search {
  shown: Signal<boolean>;            // the sidebar has it in the tree's place
  text: Signal<String>;
  matchCase: Signal<boolean>;
  wholeWord: Signal<boolean>;
  replacement: Signal<String>;
  replacing: Signal<boolean>;        // the command for it was chosen, so an empty replacement deletes
  typing: Signal<boolean>;           // the field has the keyboard
  writing: Signal<boolean>;          // the replacement's has it
  picked: Signal<Option<String>>;    // the results' row
  focused: Signal<boolean>;          // they have the keyboard
  open: Signal<Array<String>>;       // the files whose matches show
  changed: Signal<i32>;              // goes up as `answer` does
  round: Signal<i32>;                // goes up when that's for something else
  slow: Signal<String>;              // what takes long enough to say so, or ""
  busy: Signal<boolean>;             // it's replacing, or putting back
  said: Signal<String>;              // what the last replacing did, while it can be undone
  undo: Job;
  left: Array<LeftOut>;              // in the order they were
  leftBefore: Array<LeftOut>;        // of the last replacing
  answer: Answer;
  answered: Wanted;                  // what it's the answer to
  number: i32;                       // of the newest search, and of the one that's answered
  done: i32;
  newest: Newest;

  static function create(): Search {
    const first: i32 = 0;
    const nothing = Wanted({ text: "", matchCase: false, wholeWord: false });
    return new Search({
      shown: signal(false), text: signal(""), matchCase: signal(false), wholeWord: signal(false),
      replacement: signal(""), replacing: signal(false), typing: signal(false), writing: signal(false),
      picked: signal(Option<String>.none), focused: signal(false), open: signal(Array<String>()),
      changed: signal(0), round: signal(0), slow: signal(""), busy: signal(false), said: signal(""),
      undo: nothingToUndo(), left: Array<LeftOut>(), leftBefore: Array<LeftOut>(), answer: Answer(), answered: nothing,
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

  function matches(in file: Result): Array<Result> {
    const changes = this.changed.get();
    return file.place < this.answer.matches.length ? copy this.answer.matches[file.place] : Array<Result>();
  }

  // How it went, over the results.
  function outcome(): String {
    const changes = this.changed.get();
    const slow = this.slow.get();
    if (slow != "") return slow;
    const said = this.said.get();
    if (said != "") return said;
    const count = this.answer.count;
    const files = this.answer.files.length;
    if (this.answered.text == "") return "";
    if (count == 0) return "Nothing found";
    const all = this.answer.full ? "10,000+" : `${count}`;
    if (this.previews()) return `${all} in ${filesOf(files)}`;   // the button next to it needs the room
    return `${all} ${count == 1 ? "match" : "matches"} in ${filesOf(files)}`;
  }

  // Whether the results show what would be there instead.
  function previews(): boolean {
    return (this.replacement.get() != "" || this.replacing.get()) && this.said.get() == "";
  }

  function hasMatches(): boolean {
    const changes = this.changed.get();
    return this.answer.count > 0;
  }

  // Not when there are more matches than it lists, or too much to keep for an undo.
  function canReplace(): boolean {
    const few = this.hasMatches() && !this.answer.full && this.answer.size <= mostKept;
    return this.previews() && few && !this.busy.get() && this.slow.get() == "";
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
      if (search.number == number && search.done != number) search.slow.set("Searching…");
    });
  }

  private async function look(root: String, wanted: Wanted, unsaved: Array<Unsaved>, number: i32): void {
    const newest = this.newest;
    const own = copy wanted;
    const worker = thread.spawn(async move (): Answer => await scan(root, own, unsaved, number, newest));
    const answer = await worker;
    if (number == this.number) this.show(answer, wanted);
  }

  // Every file is open, but for those the user closed in the same search. What
  // the user left out of it stays out.
  private function show(found: Answer, wanted: Wanted): void {
    let search = this;
    let answer = found;
    const again = wanted.text == this.answered.text && wanted.matchCase == this.answered.matchCase && wanted.wholeWord == this.answered.wholeWord;
    const before = this.open.peek();
    let open = Array<String>();
    if (again) {
      for (const each of this.left) {
        answer = without(answer, each);
      }
    }
    for (const file of answer.files) {
      if (!again || contains(before, file.path) || !this.has(file.path)) open.push(copy file.path);
    }
    if (!again) {
      search.left = Array<LeftOut>();
      this.forget();
      this.picked.set(Option<String>.none);
      this.round.update((in count: i32): i32 => count + 1);
    }
    search.answer = answer;
    search.answered = wanted;
    search.done = this.number;
    this.slow.set("");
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

  // The result of a row: a file, or a match in one.
  function result(in key: String): Option<Result> {
    for (const file of this.answer.files) {
      if (file.key == key) return Option.some(copy file);
      if (!key.startsWith(file.path)) continue;
      for (const each of this.answer.matches[file.place]) {
        if (each.key == key) return Option.some(copy each);
      }
    }
    return Option<Result>.none;
  }

  // Opens or closes a file's matches.
  function toggle(path: String): void {
    const own = copy path;
    this.open.update(move (in before: Array<String>): Array<String> => toggled(before, own));
    this.picked.set(Option.some(path));
    this.focused.set(true);
  }

  // Goes from the field to the results: to the row from before, or else to the
  // first match.
  function enter(): void {
    if (this.answer.count == 0) return;
    const row = this.picked.peek() ?? "";
    match (this.result(row)) {
      some(_) => {}
      none => this.picked.set(Option.some(copy this.answer.matches[this.answer.files[0].place][0].key));
    }
    this.focused.set(true);
  }

  // Takes a row's file or match out of the results, so it isn't replaced. The
  // row after it is selected then, for the next press of the key.
  function leaveOut(key: String): void {
    let search = this;
    match (this.result(key)) {
      some(result) => {
        const rows = this.rows();
        let left = LeftOut({ path: copy result.path });
        if (result.count == 0) {
          left.text = rowOf(result);
          left.before = this.sameBefore(result);
        }
        search.answer = without(copy this.answer, left);
        search.left.push(left);
        this.pickBeside(rows);
        this.changed.update((in count: i32): i32 => count + 1);
      }
      none => {}
    }
  }

  private function sameBefore(in result: Result): i32 {
    let count: i32 = 0;
    const text = rowOf(result);
    for (const file of this.answer.files) {
      if (file.path != result.path) continue;
      for (const each of this.answer.matches[file.place]) {
        if (each.key == result.key) return count;
        if (rowOf(each) == text) count = count + 1;
      }
    }
    return count;
  }

  // The rows that show, by their keys.
  private function rows(): Array<String> {
    const open = this.open.peek();
    let all = Array<String>();
    for (const file of this.answer.files) {
      all.push(copy file.key);
      if (!contains(open, file.path)) continue;
      for (const each of this.answer.matches[file.place]) {
        all.push(copy each.key);
      }
    }
    return all;
  }

  // When the selected row is gone: the next of those that were there, or the last one before.
  private function pickBeside(in rows: Array<String>): void {
    const picked = this.picked.peek() ?? "";
    if (picked == "" || this.isListed(picked)) return;
    let past = false;
    let next = "";
    for (const row of rows) {
      if (row == picked) past = true;
      else if (this.isListed(row)) {
        next = copy row;
        if (past) break;
      }
    }
    this.picked.set(next == "" ? Option<String>.none : Option.some(next));
  }

  private function isListed(in key: String): boolean {
    return match (this.result(key)) {
      some(_) => true;
      none => false;
    };
  }

  // What the button replaces: all that's listed.
  function job(): Job {
    let job = Job({ swap: Swap({ wanted: copy this.answered, text: this.replacement.peek() }) });
    for (const file of this.answer.files) {
      job.files.push(Listed({ path: copy file.path, matches: copy this.answer.matches[file.place] }));
    }
    return job;
  }

  // It's replaced. What was left out is listed again, as it's all that's left.
  function replaced(done: Array<Done>, swap: Swap): void {
    if (done.length == 0) return;
    let search = this;
    let count: usize = 0;
    for (const each of done) {
      count = count + each.places.length;
    }
    this.said.set(`${swap.text == "" ? "Deleted" : "Replaced"} ${count} in ${filesOf(done.length)}`);
    search.undo = Job({ swap: swap, undo: done });
    search.leftBefore = copy this.left;
    search.left = Array<LeftOut>();
  }

  // What puts the files back. The results are as they were before, then.
  function takeUndo(): Job {
    let search = this;
    const job = copy this.undo;
    search.left = copy this.leftBefore;
    this.forget();
    return job;
  }

  // After this the last replacing can't be undone.
  function forget(): void {
    let search = this;
    this.said.set("");
    search.undo = nothingToUndo();
  }

  // Shows, with the keyboard in the field and what's selected to look for.
  function start(selected: String, replacing: boolean): void {
    if (selected != "" && !this.typing.get() && !this.writing.get()) this.text.set(selected);
    this.replacing.set(replacing);
    this.shown.set(true);
    this.typing.set(true);
  }

  // The tree shows again. What it looks for stays, for the next time.
  function leave(): void {
    this.shown.set(false);
    this.replacing.set(false);
    this.typing.set(false);
    this.writing.set(false);
    this.focused.set(false);
  }
}

function nothingToUndo(): Job {
  return Job({ swap: Swap({ wanted: Wanted({ text: "", matchCase: false, wholeWord: false }), text: "" }) });
}

function filesOf(count: usize): String {
  return count == 1 ? "1 file" : `${count} files`;
}

function rowOf(in result: Result): String {
  return `${result.before}${result.found}${result.after}`;
}

// An answer without a file or a match, and without the file too when that was its last one.
function without(answer: Answer, in left: LeftOut): Answer {
  let now = answer;
  const files = copy now.files;
  now.files = Array<Result>();
  for (const each of files) {
    let file = copy each;
    if (file.path == left.path) {
      let kept = Array<Result>();
      let same: i32 = 0;
      for (const one of now.matches[file.place]) {
        if (left.text == "") continue;
        if (rowOf(one) == left.text) {
          same = same + 1;
          if (same == left.before + 1) continue;
        }
        kept.push(copy one);
      }
      now.count = now.count - (file.count - kept.length);
      file.count = kept.length;
      now.matches[file.place] = kept;
    }
    if (file.count > 0) now.files.push(file);
  }
  return now;
}
