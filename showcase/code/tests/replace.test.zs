import fs from "std/fs";
import { expect } from "std/test";
import { Change, Document } from "../document.zs";
import { Done, Job, Listed, Pass, Swap, changesOf, find, part, swapped } from "../replace.zs";
import { Result, Wanted, bytesOf, matchesIn, textOf, wordOf } from "../scan.zs";

const root = "build/replace-test";

function put(in path: String, in text: String): void {
  match (attempt fs.writeText(path, text)) {
    success => {}
    failure(_) => {}   // the checks after it see that
  }
}

function read(in path: String): String {
  return match (attempt fs.readText(path)) {
    success(text) => text;
    failure(problem) => problem;
  };
}

function swapOf(word: String, text: String): Swap {
  return Swap({ wanted: Wanted({ text: word, matchCase: false, wholeWord: false }), text: text });
}

// A file's matches, without those whose place among them is in `skipped`.
function listed(in path: String, in text: String, in wanted: Wanted, in skipped: Array<usize>): Listed {
  const bytes = bytesOf(text, false);
  const word = wordOf(wanted);
  const all = matchesIn(path, bytes, word, wanted);
  let matches = Array<Result>();
  let at: usize = 0;
  while (at < all.length) {
    let skip = false;
    for (const each of skipped) {
      if (each == at) skip = true;
    }
    if (!skip) matches.push(copy all[at]);
    at = at + 1;
  }
  return Listed({ path: copy path, matches: matches });
}

// The text after a replace, in the bytes and in an open document, which have to
// agree, and the document has to have the old text after an undo.
function replaced(text: String, word: String, by: String, in skipped: Array<usize>): String {
  const swap = swapOf(word, by);
  const file = listed("a.ts", text, swap.wanted, skipped);
  const bytes = bytesOf(text, false);
  match (find(bytes, file, swap.wanted)) {
    some(done) => {
      const after = swapped(done, swap);
      let document = Document.open(bytes);
      const there = changesOf(done, swap, document.returns, false);
      const back = changesOf(done, swap, document.returns, true);
      if (!document.change(there) || !document.matches(after)) return "the document has something else";
      if (!document.change(back) || !document.matches(bytes)) return "the undo has something else";
      return textOf(after.slice(0, after.length));
    }
    none => return "a match is gone";
  }
}

// What a pass did, by the files' names.
function said(in pass: Pass): String {
  let all = `${pass.done.length} done`;
  for (const each of pass.left) {
    all = `${all}, left ${each.path.copyBytes(root.byteLength + 1, each.path.byteLength)}${each.problem == "" ? "" : ": "}${each.problem}`;
  }
  return all;
}

test "only the listed matches are replaced, in a file and in an open document alike" {
  const none = Array<usize>();
  expect(replaced("tide, Tide\r\n  the tide\r\n", "tide", "ebb", none)).toEqual("ebb, ebb\r\n  the ebb\r\n");
  expect(replaced("tide, Tide\r\n  the tide\r\n", "tide", "ebb", Array<usize>(1))).toEqual("ebb, Tide\r\n  the ebb\r\n");
  expect(replaced("🌊é tide 🌊 tide🌊", "tide", "é🌊", none)).toEqual("🌊é é🌊 🌊 é🌊🌊");   // characters that are two for CodeMirror
  expect(replaced("tidetide\ntide", "tide", "", none)).toEqual("\n");
  expect(replaced("aaaaa", "aa", "aaa", none)).toEqual("aaaaaaa");
  expect(replaced("one\rtide\r\n", "tide", "ebb", none)).toEqual("one\rebb\r\n");   // line ends of both kinds
}

test "a file that changed since isn't touched, unless what's listed is still there" {
  const swap = swapOf("tide", "ebb");
  const file = listed("a.ts", "a tide\nb tide\n", swap.wanted, Array<usize>());
  for (const text of ["a tide\n", "\na tide\nb tide\n", "a tide\nb TIDE\n", "a tide!\nb tide\n", ""]) {
    const now = bytesOf(text, false);
    const kept = match (find(now, file, swap.wanted)) {
      some(_) => false;
      none => true;
    };
    expect(kept).toEqual(true);
  }
  const more = bytesOf("a tide\nb tide\nc tide\n", false);
  match (find(more, file, swap.wanted)) {
    some(done) => {
      const after = swapped(done, swap);
      expect(textOf(after.slice(0, after.length))).toEqual("a ebb\nb ebb\nc tide\n");
    }
    none => expect("gone").toEqual("found");
  }
}

test "files are replaced and put back, but for those that can't be or have something else" {
  match (attempt fs.createDirectories(root)) {
    success => {}
    failure(_) => {}   // the checks after it see that
  }
  const swap = swapOf("tide", "ebb");
  let files = Array<Listed>();
  for (const name of ["a", "b", "c", "d", "e", "f"]) {
    const path = `${root}/${name}`;
    const text = `${name} tide\n`;
    put(path, text);
    files.push(listed(path, text, swap.wanted, Array<usize>()));
  }
  put(`${root}/b`, "b flow\n");
  files.push(listed(`${root}/gone`, "tide", swap.wanted, Array<usize>()));

  const pass = part(Job({ swap: copy swap, files: files }));
  expect(pass.done.length).toEqual(5);
  expect(pass.left.length).toEqual(2);
  expect(read(`${root}/a`)).toEqual("a ebb\n");
  expect(read(`${root}/b`)).toEqual("b flow\n");
  expect(read(`${root}/f`)).toEqual("f ebb\n");

  put(`${root}/a`, "a ebb, and flow\n");
  const back = part(Job({ swap: swap, undo: copy pass.done }));
  expect(said(back)).toEqual("4 done, left a");
  expect(read(`${root}/a`)).toEqual("a ebb, and flow\n");
  expect(read(`${root}/c`)).toEqual("c tide\n");
  expect(read(`${root}/f`)).toEqual("f tide\n");
}
