// How well what's typed fits a name or a path, for the list of files and
// commands. Only A to Z have no case, as in scan.zs.
import { small } from "./files.zs";

// What's typed, to look for: its letters are small, and the spaces around it
// are gone.
export function wordOf(in typed: String): Array<u8> {
  let all = Array<u8>();
  let at: usize = 0;
  while (at < typed.byteLength) {
    const byte = small(typed.byteAt(at));
    if (byte != space || all.length > 0) all.push(byte);
    at = at + 1;
  }
  while (all.length > 0 && all[all.length - 1] == space) {
    const dropped = all.pop();
  }
  return all;
}

// From 1, the best, to 4, or 0 when it doesn't fit: the text from `start` on
// begins with the word, a word in it does, the word's letters begin words in it
// or go on from there, or it's somewhere in it.
export function fit(in text: String, start: usize, in word: Array<u8>): i32 {
  if (word.length == 0) return 0;
  let inside = false;
  let at = start;
  while (at + word.length <= text.byteLength) {
    if (isAt(text, at, word)) {
      if (at == start) return 1;
      if (begins(text, at, start)) return 2;
      inside = true;
    }
    at = at + 1;
  }
  if (initials(text, start, word)) return 3;
  return inside ? 4 : 0;
}

// Whether the word's letters are in the text in their order, wherever.
export function scattered(in text: String, start: usize, in word: Array<u8>): boolean {
  let next: usize = 0;
  let at = start;
  while (at < text.byteLength && next < word.length) {
    if (word[next] == space) next = next + 1;
    if (small(text.byteAt(at)) == word[next]) next = next + 1;
    at = at + 1;
  }
  return next == word.length;
}

function isAt(in text: String, at: usize, in word: Array<u8>): boolean {
  let same: usize = 0;
  while (same < word.length && small(text.byteAt(at + same)) == word[same]) {
    same = same + 1;
  }
  return same == word.length;
}

// "edte" is in editors.test.zs, and "code main" in code/main.zx.
// shortcut: it takes the first letter that fits and never goes back, so it
// misses a few; try the others if that shows.
function initials(in text: String, start: usize, in word: Array<u8>): boolean {
  let next: usize = 0;
  let going = false;   // the letter before fits too
  let at = start;
  while (at < text.byteLength && next < word.length) {
    if (word[next] == space) {
      next = next + 1;
      going = false;
    }
    going = small(text.byteAt(at)) == word[next] && (going || begins(text, at, start));
    if (going) next = next + 1;
    at = at + 1;
  }
  return next == word.length;
}

// A word begins after a mark, or with a capital after another letter.
function begins(in text: String, at: usize, start: usize): boolean {
  if (at == start) return true;
  const before = text.byteAt(at - 1);
  return !isLetter(before) || (isCapital(text.byteAt(at)) && !isCapital(before));
}

function isCapital(byte: u8): boolean {
  return byte >= 65 && byte <= 90;
}

// Or a digit, or part of a letter that isn't A to Z.
function isLetter(byte: u8): boolean {
  const low = small(byte);
  return (low >= 97 && low <= 122) || (byte >= 48 && byte <= 57) || byte >= 128;
}

const space: u8 = 32;
