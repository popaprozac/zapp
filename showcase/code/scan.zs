// Looks through every file of a folder. It waits for the disk, so search.zs
// calls `scan` on a thread of its own, and that one starts four more.
import fs from "std/fs";
import { Mutex } from "std/sync";
import { thread } from "std/thread";
import { follows, unitsIn } from "./document.zs";
import { checkText, endOf, most, nameOf, parentOf, pathIn, readFolder, small } from "./files.zs";
import { Rule, addRules, isIgnored, rulesAround } from "./ignore.zs";

// The search bar looks for plain text, and A is a unless `matchCase` is on.
// shortcut: only A to Z have no case; Z needs Unicode's tables for the rest.
export struct Wanted {
  text: String;
  matchCase: boolean;
  wholeWord: boolean;
}

// A file as the user has it now, in place of what's on the disk.
export struct Unsaved {
  path: String;
  bytes: Array<u8>;
}

// A row of the results: a file, or a line in one with the first match in it.
export struct Result {
  key: String;
  path: String;
  place: usize;          // a file's: where its lines are in Answer
  count: usize = 0;      // a file's: how many lines. 0 for a line
  folder: String = "";   // a file's, in the folder that's open
  line: i32 = 0;         // a line's, from 1
  column: i32 = 0;       // where the match starts, from 0, as CodeMirror counts
  length: i32 = 0;
  before: String = "";   // a line's text, without what there's no room for
  found: String = "";
  after: String = "";
}

export struct Answer {
  files: Array<Result> = Array<Result>();
  lines: Array<Array<Result>> = Array<Array<Result>>();
  count: usize = 0;   // of all the lines
}

// The number of the newest search. Older ones see it, and stop.
export class Newest {
  readonly number: Mutex<i32>;
}

// The results stop at so many lines.
export const limit: usize = 10000;

const threads: usize = 4;
const room: usize = 12;    // the bytes of a line to show before the match
const rest: usize = 200;   // and after it

// The files with the text, in the order of the folder's tree.
export async function scan(root: String, wanted: Wanted, unsaved: Array<Unsaved>, number: i32, newest: Newest): Answer {
  let paths = Array<String>();
  let apart = Array<String>();
  let rules = rulesAround(root);
  match (attempt fs.realPath(root)) {
    success(real) => walk(root, real, number, newest, inout rules, inout paths, inout apart);
    failure(_) => {}   // it's gone, and the tree says so
  }
  const job = Job({ paths: paths, wanted: wanted, unsaved: unsaved, number: number });
  const second = copy job;
  const third = copy job;
  const fourth = copy job;
  const two = thread.spawn(move (): Array<Hit> => part(second, 1, newest));
  const three = thread.spawn(move (): Array<Hit> => part(third, 2, newest));
  const four = thread.spawn(move (): Array<Hit> => part(fourth, 3, newest));
  let parts = Array<Array<Hit>>(part(job, 0, newest));
  parts.push(await two);
  parts.push(await three);
  parts.push(await four);
  return joined(root, parts, job.paths.length);
}

// A folder's files, as the list to go to one has them.
export struct Listed {
  paths: Array<String> = Array<String>();
  names: Array<usize> = Array<usize>();   // where the name starts in each
  own: usize = 0;   // so many are the folder's own; the rest are in repositories of their own in it, as Git's worktrees are
}

export function filesIn(in root: String, number: i32, newest: Newest): Listed {
  let paths = Array<String>();
  let apart = Array<String>();
  let rules = rulesAround(root);
  match (attempt fs.realPath(root)) {
    success(real) => walk(root, real, number, newest, inout rules, inout paths, inout apart);
    failure(_) => {}   // it's gone, and the tree says so
  }
  let listed = Listed();
  let last = Array<String>();
  for (const path of paths) {
    if (isIn(path, apart)) last.push(copy path);
    else listed.paths.push(copy path);
  }
  listed.own = listed.paths.length;
  for (const path of last) {
    listed.paths.push(copy path);
  }
  let names = Array<usize>();
  for (const path of listed.paths) {
    names.push(path.byteLength - nameOf(path).byteLength);
  }
  listed.names = names;
  return listed;
}

function isIn(in path: String, in folders: Array<String>): boolean {
  for (const folder of folders) {
    if (path.startsWith(folder)) return true;
  }
  return false;
}

struct Job {
  paths: Array<String>;
  wanted: Wanted;
  unsaved: Array<Unsaved>;
  number: i32;
}

struct Hit {
  at: usize;   // the file's place in the job's paths
  path: String;
  lines: Array<Result>;
}

function isOld(number: i32, newest: Newest): boolean {
  return newest.number.withLock((in now): i32 => now) != number;
}

// Every file under a folder that no .gitignore leaves out. `real` is the
// folder's path without links: one in it that has another is a link, which
// could lead back here. `apart` gets the folders in it that are a repository
// of their own, each with the slash after it.
function walk(in folder: String, in real: String, number: i32, newest: Newest, inout rules: Array<Rule>, inout paths: Array<String>, inout apart: Array<String>): void {
  if (isOld(number, newest)) return;
  match (attempt readFolder(folder)) {
    success(entries) => {
      const before = rules.length;
      addRules(folder, inout rules);
      for (const entry of entries) {
        if (isIgnored(rules, entry.path, entry.folder)) continue;
        if (!entry.folder) {
          paths.push(copy entry.path);
          continue;
        }
        const own = pathIn(real, entry.name);
        match (attempt fs.realPath(entry.path)) {
          success(now) => {
            if (now != own) continue;
            const git = pathIn(entry.path, ".git");
            if (fs.exists(git)) apart.push(pathIn(entry.path, ""));
            walk(entry.path, own, number, newest, inout rules, inout paths, inout apart);
          }
          failure(_) => {}
        }
      }
      while (rules.length > before) {
        const dropped = rules.pop();
      }
    }
    failure(_) => {}   // one that can't be read has nothing to show
  }
}

// Every fourth file, from `first` on.
function part(in job: Job, first: usize, newest: Newest): Array<Hit> {
  const word = bytesOf(job.wanted.text, !job.wanted.matchCase);
  let all = Array<Hit>();
  let lines: usize = 0;
  let at = first;
  while (at < job.paths.length && lines < limit && !isOld(job.number, newest)) {
    const found = linesIn(job.paths[at], job.unsaved, word, job.wanted);
    lines = lines + found.length;
    if (found.length > 0) all.push(Hit({ at: at, path: copy job.paths[at], lines: found }));
    at = at + threads;
  }
  return all;
}

// The parts' files in one order again, up to the limit.
function joined(in root: String, in parts: Array<Array<Hit>>, count: usize): Answer {
  let answer = Answer();
  let next = Array<usize>(0, 0, 0, 0);
  const start = pathIn(root, "").byteLength;
  let at: usize = 0;
  while (at < count && answer.count < limit) {
    const from = at % threads;
    const place = next[from];
    if (place < parts[from].length && parts[from][place].at == at) {
      next[from] = place + 1;
      let lines = copy parts[from][place].lines;
      while (answer.count + lines.length > limit) {
        const dropped = lines.pop();
      }
      const path = copy parts[from][place].path;
      const around = parentOf(path);
      const folder = around.byteLength > start ? around.copyBytes(start, around.byteLength) : "";
      answer.count = answer.count + lines.length;
      answer.files.push(Result({
        key: copy path, path: path, place: answer.lines.length, count: lines.length,
        folder: endOf(folder),
      }));
      answer.lines.push(lines);
    }
    at = at + 1;
  }
  return answer;
}

function linesIn(in path: String, in unsaved: Array<Unsaved>, in word: Array<u8>, in wanted: Wanted): Array<Result> {
  for (const each of unsaved) {
    if (each.path == path) return linesWith(path, each.bytes, word, wanted);
  }
  match (attempt fs.readBytes(path)) {
    success(bytes) => {
      if (bytes.length > most) return Array<Result>();
      const all = linesWith(path, bytes, word, wanted);
      if (all.length == 0) return all;
      // After the search, as most files have nothing and this takes longer.
      match (attempt checkText(bytes)) {
        success => return all;
        failure(_) => return Array<Result>();
      }
    }
    failure(_) => return Array<Result>();
  }
}

// The lines with the word. Lines are only counted up to one that has it.
export function linesWith(in path: String, in bytes: Array<u8>, in word: Array<u8>, in wanted: Wanted): Array<Result> {
  let all = Array<Result>();
  let line: i32 = 1;
  let start: usize = 0;   // of the line
  let counted: usize = 0;
  let at = next(bytes, word, wanted, 0);
  while (at < bytes.length && all.length < limit) {
    while (counted < at) {
      if (bytes[counted] == newline) {
        line = line + 1;
        start = counted + 1;
      }
      counted = counted + 1;
    }
    let end = at + word.length;
    while (end < bytes.length && bytes[end] != newline) {
      end = end + 1;
    }
    all.push(resultOf(path, bytes, line, start, at, at + word.length, end));
    at = next(bytes, word, wanted, end);
  }
  return all;
}

function resultOf(in path: String, in bytes: Array<u8>, line: i32, start: usize, at: usize, after: usize, end: usize): Result {
  let first = start;
  while (first < at && (bytes[first] == space || bytes[first] == tab)) {
    first = first + 1;
  }
  let shown = first;
  if (at - first > room + 2) {
    shown = at - room;
    while (follows(bytes[shown])) {
      shown = shown + 1;
    }
    let word = shown;
    while (word < at && (bytes[word - 1] != space || bytes[word] == space)) {
      word = word + 1;
    }
    if (word < at) shown = word;
  }
  let last = end > after && bytes[end - 1] == carriage ? end - 1 : end;
  if (last - after > rest) {
    last = after + rest;
    while (follows(bytes[last])) {
      last = last - 1;
    }
  }
  const before = textOf(bytes.slice(shown, at));
  return Result({
    key: `${path}:${line}`, path: copy path, place: 0, line: line,
    column: i32(unitsIn(bytes.slice(start, at), false)), length: i32(unitsIn(bytes.slice(at, after), false)),
    before: shown > first ? `…${before}` : before, found: textOf(bytes.slice(at, after)), after: textOf(bytes.slice(after, last)),
  });
}

// Where the word is next, or the end of the bytes.
function next(in bytes: Array<u8>, in word: Array<u8>, in wanted: Wanted, from: usize): usize {
  if (word.length == 0) return bytes.length;
  const first = word[0];
  const other = !wanted.matchCase && first >= 97 && first <= 122 ? first - 32 : first;   // its capital
  let at = from;
  while (at + word.length <= bytes.length) {
    const byte = bytes[at];
    if (byte == first || byte == other) {
      let same: usize = 1;
      while (same < word.length && (wanted.matchCase ? bytes[at + same] : small(bytes[at + same])) == word[same]) {
        same = same + 1;
      }
      if (same == word.length && (!wanted.wholeWord || isWhole(bytes, at, at + same))) return at;
    }
    at = at + 1;
  }
  return bytes.length;
}

function isWhole(in bytes: Array<u8>, start: usize, end: usize): boolean {
  return (start == 0 || !isLetter(bytes[start - 1])) && (end == bytes.length || !isLetter(bytes[end]));
}

// A letter, a digit or _, and anything past ASCII.
function isLetter(byte: u8): boolean {
  const low = small(byte);
  return (low >= 97 && low <= 122) || (byte >= 48 && byte <= 57) || byte == 95 || byte >= 128;
}

function bytesOf(in text: String, lower: boolean): Array<u8> {
  let all = Array<u8>.withCapacity(text.byteLength);
  let at: usize = 0;
  while (at < text.byteLength) {
    all.push(lower ? small(text.byteAt(at)) : text.byteAt(at));
    at = at + 1;
  }
  return all;
}

function textOf(bytes: Slice<u8>): String {
  return match (attempt String.fromBytes(bytes)) {
    success(text) => text;
    failure(_) => "";   // the file isn't text, and then it's left out
  };
}

const newline: u8 = 10;
const carriage: u8 = 13;
const tab: u8 = 9;
const space: u8 = 32;
