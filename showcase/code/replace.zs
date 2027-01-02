// Replaces what the search found in many files at once, and puts it back. It
// waits for the disk, so editors.zs calls `run` on a thread of its own, and that
// one starts three more. The text of an open file that isn't saved is in the app,
// so there editors.zs does the same with the functions here.
import fs from "std/fs";
import { thread } from "std/thread";
import { Change, unitsIn } from "./document.zs";
import { most, same } from "./files.zs";
import { Result, Wanted, bytesOf, matchesIn, next, textOf, wordOf } from "./scan.zs";

// What goes in the place of what.
export struct Swap {
  wanted: Wanted;
  text: String;
}

// A file, and which of its matches to replace.
export struct Listed {
  path: String;
  matches: Array<Result>;
}

// A file that has the new text: what it had before, and where the matches were in
// that. So the new text needn't be kept too, to know whether it's still there.
export struct Done {
  path: String;
  before: Array<u8>;
  places: Array<usize>;
}

// Files to replace in, or to put back.
export struct Job {
  swap: Swap;
  files: Array<Listed> = Array<Listed>();
  undo: Array<Done> = Array<Done>();
}

// A file that's as it was. It has other text by now, if there's no problem.
export struct Left {
  path: String;
  problem: String = "";
}

export struct Pass {
  done: Array<Done> = Array<Done>();
  left: Array<Left> = Array<Left>();
}

// The old text is kept for an undo, so there's an end to how much is replaced.
export const mostKept: usize = 200000000;

export async function run(job: Job): Pass {
  let rest = job;
  const first = share(inout rest, 4);
  const second = share(inout rest, 3);
  const third = share(inout rest, 2);
  const one = thread.spawn(move (): Pass => part(first));
  const two = thread.spawn(move (): Pass => part(second));
  const three = thread.spawn(move (): Pass => part(third));
  let all = part(rest);
  add(inout all, await one);
  add(inout all, await two);
  add(inout all, await three);
  return all;
}

// Takes one of so many parts out of a job.
function share(inout job: Job, parts: usize): Job {
  let own = Job({ swap: copy job.swap });
  const files = job.files.length / parts;
  const undo = job.undo.length / parts;
  moveTo(inout job.files, inout own.files, files);
  moveTo(inout job.undo, inout own.undo, undo);
  return own;
}

function add(inout all: Pass, more: Pass): void {
  let { done, left } = move more;
  const count = done.length;
  const others = left.length;
  moveTo(inout done, inout all.done, count);
  moveTo(inout left, inout all.left, others);
}

// Moves the last `count`. The old texts can be a lot, so they aren't copied.
function moveTo<T>(inout these: Array<T>, inout to: Array<T>, count: usize): void {
  let more = count;
  while (more > 0) {
    match (these.pop()) {
      some(each) => to.push(each);
      none => {}
    }
    more = more - 1;
  }
}

// What one thread does.
export function part(in job: Job): Pass {
  let pass = Pass();
  for (const file of job.files) {
    match (attempt fs.readBytes(file.path)) {
      success(before) => {
        match (find(before, file, job.swap.wanted)) {
          some(done) => {
            const now = swapped(done, job.swap);
            match (attempt write(done.path, now)) {
              success => pass.done.push(done);
              failure(problem) => pass.left.push(Left({ path: copy file.path, problem: problem }));
            }
          }
          none => pass.left.push(Left({ path: copy file.path }));
        }
      }
      failure(problem) => pass.left.push(Left({ path: copy file.path, problem: problem }));
    }
  }
  for (const done of job.undo) {
    match (attempt fs.readBytes(done.path)) {
      success(now) => {
        const after = swapped(done, job.swap);
        if (!same(now, after)) {
          pass.left.push(Left({ path: copy done.path }));
          continue;
        }
        match (attempt write(done.path, done.before)) {
          success => pass.done.push(copy done);
          failure(problem) => pass.left.push(Left({ path: copy done.path, problem: problem }));
        }
      }
      failure(problem) => pass.left.push(Left({ path: copy done.path, problem: problem }));
    }
  }
  return pass;
}

function write(in path: String, in bytes: Array<u8>): void throws String {
  if (bytes.length > most) throw "it would be over 5 MB";   // and then it couldn't be opened here
  try fs.saveBytes(path, bytes);
}

// Where the listed matches are in the file's text, or none when one of them isn't
// there any more. Others that came since stay: only what's listed is replaced.
export function find(in text: Array<u8>, in file: Listed, in wanted: Wanted): Option<Done> {
  const word = wordOf(wanted);
  const all = matchesIn(file.path, text, word, wanted);
  let places = Array<usize>();
  let at = next(text, word, wanted, 0);
  for (const each of all) {
    if (places.length < file.matches.length && isSame(each, file.matches[places.length])) places.push(at);
    at = next(text, word, wanted, at + word.length);
  }
  if (places.length < file.matches.length) return Option<Done>.none;
  return Option.some(Done({ path: copy file.path, before: copy text, places: places }));
}

function isSame(in one: Result, in other: Result): boolean {
  return one.key == other.key && one.before == other.before && one.found == other.found && one.after == other.after;
}

// The text with the matches replaced.
export function swapped(in done: Done, in swap: Swap): Array<u8> {
  const text = bytesOf(swap.text, false);
  const length = swap.wanted.text.byteLength;
  const before = done.before.length - done.places.length * length;
  let all = Array<u8>.withCapacity(before + done.places.length * text.length);
  let start: usize = 0;
  for (const place of done.places) {
    all.append(done.before.slice(start, place));
    all.append(text.slice(0, text.length));
    start = place + length;
  }
  all.append(done.before.slice(start, done.before.length));
  return all;
}

// The same for an open file, whose cursor and scrolling stay then. An undo
// starts from the new text, and puts the old one back.
export function changesOf(in done: Done, in swap: Swap, returns: boolean, undo: boolean): Array<Change> {
  const text = bytesOf(swap.text, false);
  const length = swap.wanted.text.byteLength;
  let all = Array<Change>();
  let units: usize = 0;
  let start: usize = 0;
  for (const place of done.places) {
    units = units + unitsIn(done.before.slice(start, place), returns);
    const old = textOf(done.before.slice(place, place + length));
    const gone = undo ? unitsIn(text.slice(0, text.length), false) : unitsIn(done.before.slice(place, place + length), false);
    all.push(Change({ start: i32(units), end: i32(units + gone), insert: undo ? old : copy swap.text }));
    units = units + gone;
    start = place + length;
  }
  return all;
}
