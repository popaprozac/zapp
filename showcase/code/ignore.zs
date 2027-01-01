// What .gitignore files leave out, by Git's own rules for them.
import fs from "std/fs";
import { target } from "std/target";
import { parentOf, pathIn } from "./files.zs";

export struct Rule {
  pattern: String;
  within: usize;      // the length of the path its file is in, up to and with the slash
  anywhere: boolean;  // it's for a name at any depth, not for a path
  folders: boolean;   // only for folders
  keeps: boolean;     // takes back what a rule before it left out
}

// Those that count for what's in a folder but are in the ones around it, up to
// the top of its repository. None when it isn't in one.
export function rulesAround(in folder: String): Array<Rule> {
  let around = Array<String>();
  let next = copy folder;
  let repository = pathIn(next, ".git");
  while (!fs.exists(repository)) {
    const up = parentOf(next);
    if (up == next || up == "") return Array<Rule>();
    around.push(copy up);
    next = up;
    repository = pathIn(next, ".git");
  }
  let rules = Array<Rule>();
  let index = around.length;
  while (index > 0) {
    index = index - 1;
    addRules(around[index], inout rules);
  }
  return rules;
}

// Adds a folder's own.
export function addRules(in folder: String, inout rules: Array<Rule>): void {
  const file = pathIn(folder, ".gitignore");
  match (attempt fs.readText(file)) {
    success(text) => {
      const within = pathIn(folder, "").byteLength;
      const lines = text.split("\n");
      for (const line of lines) {
        match (ruleOf(line, within)) {
          some(rule) => rules.push(rule);
          none => {}
        }
      }
    }
    failure(_) => {}   // most have none
  }
}

// The last rule that fits decides.
export function isIgnored(in rules: Array<Rule>, in path: String, folder: boolean): boolean {
  const name = parentOf(path).byteLength;
  let start = name;
  while (start < path.byteLength && isSlash(path.byteAt(start))) {
    start = start + 1;
  }
  let index = rules.length;
  while (index > 0) {
    index = index - 1;
    if (rules[index].folders && !folder) continue;
    if (fits(rules[index].pattern, path, rules[index].anywhere ? start : rules[index].within)) return !rules[index].keeps;
  }
  return false;
}

function ruleOf(in line: String, within: usize): Option<Rule> {
  let end = line.byteLength;
  if (end > 0 && line.byteAt(end - 1) == carriage) end = end - 1;
  while (end > 0 && line.byteAt(end - 1) == space && !(end > 1 && line.byteAt(end - 2) == backslash)) {
    end = end - 1;
  }
  if (end == 0 || line.byteAt(0) == hash) return Option<Rule>.none;
  let start: usize = 0;
  const keeps = line.byteAt(0) == bang;
  if (keeps) start = 1;
  const folders = end > start && line.byteAt(end - 1) == slash;
  if (folders) end = end - 1;
  let anywhere = true;
  let index = start;
  while (index < end) {
    if (line.byteAt(index) == slash) anywhere = false;
    index = index + 1;
  }
  if (start < end && line.byteAt(start) == slash) start = start + 1;
  if (start >= end) return Option<Rule>.none;
  return Option.some(Rule({ pattern: line.copyBytes(start, end), within: within, anywhere: anywhere, folders: folders, keeps: keeps }));
}

// Whether a pattern fits all of a path from a place on. A mismatch goes back
// to the last star only, so a long pattern can't take forever.
function fits(in pattern: String, in path: String, start: usize): boolean {
  let at: usize = 0;
  let place = start;
  let star = Option<usize>.none;    // after the last *, and how much of the path it has
  let starred: usize = 0;
  let deep = Option<usize>.none;    // the same for **/, which takes whole folders
  let deepened: usize = 0;
  while (at < pattern.byteLength || place < path.byteLength) {
    if (at < pattern.byteLength) {
      const byte = pattern.byteAt(at);
      if (byte == asterisk) {
        let next = at;
        while (next < pattern.byteLength && pattern.byteAt(next) == asterisk) {
          next = next + 1;
        }
        const whole = next - at == 2 && (at == 0 || pattern.byteAt(at - 1) == slash);
        if (whole && next == pattern.byteLength) return place < path.byteLength;
        if (whole && pattern.byteAt(next) == slash) {
          at = next + 1;
          deep = Option.some(at);
          deepened = place;
          star = Option<usize>.none;
        } else {
          at = next;
          star = Option.some(at);
          starred = place;
        }
        continue;
      }
      if (place < path.byteLength) {
        const after = one(pattern, at, path.byteAt(place));
        if (after > at) {
          at = after;
          place = place + 1;
          continue;
        }
      }
    }
    const back = star ?? usize(0);
    if (back > 0 && starred < path.byteLength && !isSlash(path.byteAt(starred))) {
      starred = starred + 1;
      place = starred;
      at = back;
      continue;
    }
    const further = deep ?? usize(0);
    if (further == 0) return false;
    while (deepened < path.byteLength && !isSlash(path.byteAt(deepened))) {
      deepened = deepened + 1;
    }
    if (deepened >= path.byteLength) return false;
    deepened = deepened + 1;
    place = deepened;
    at = further;
    star = Option<usize>.none;
  }
  return true;
}

// The place after what fits one byte, or the same place if it doesn't.
function one(in pattern: String, at: usize, byte: u8): usize {
  const wanted = pattern.byteAt(at);
  if (isSlash(byte)) return wanted == slash ? at + 1 : at;
  if (wanted == question) return at + 1;
  if (wanted == backslash && at + 1 < pattern.byteLength) return pattern.byteAt(at + 1) == byte ? at + 2 : at;
  if (wanted == bracket) {
    match (oneOf(pattern, at + 1, byte)) {
      some(after) => return after;
      none => return at;
    }
  }
  return wanted == byte ? at + 1 : at;
}

// The place after a [a-z] or [!a-z] that has the byte.
function oneOf(in pattern: String, start: usize, byte: u8): Option<usize> {
  let at = start;
  const not = at < pattern.byteLength && (pattern.byteAt(at) == bang || pattern.byteAt(at) == caret);
  if (not) at = at + 1;
  const first = at;
  let found = false;
  while (at < pattern.byteLength && (at == first || pattern.byteAt(at) != closing)) {
    if (pattern.byteAt(at) == backslash && at + 1 < pattern.byteLength) at = at + 1;
    const low = pattern.byteAt(at);
    let high = low;
    if (at + 2 < pattern.byteLength && pattern.byteAt(at + 1) == hyphen && pattern.byteAt(at + 2) != closing) {
      at = at + 2;
      high = pattern.byteAt(at);
    }
    if (byte >= low && byte <= high) found = true;
    at = at + 1;
  }
  return at < pattern.byteLength && found != not ? Option.some(at + 1) : Option<usize>.none;
}

function isSlash(byte: u8): boolean {
  return byte == slash || (target.windows && byte == backslash);
}

const space: u8 = 32;
const bang: u8 = 33;
const hash: u8 = 35;
const asterisk: u8 = 42;
const hyphen: u8 = 45;
const slash: u8 = 47;
const question: u8 = 63;
const bracket: u8 = 91;
const backslash: u8 = 92;
const closing: u8 = 93;
const caret: u8 = 94;
const carriage: u8 = 13;
