import { expect } from "std/test";
import { Change, Document } from "../document.zs";

function bytes(in text: String): Array<u8> {
  let all = Array<u8>();
  let index: usize = 0;
  while (index < text.byteLength) {
    all.push(text.byteAt(index));
    index = index + 1;
  }
  return all;
}

function text(in document: Document): String {
  const contents = document.contents();
  match (attempt String.fromBytes(contents)) {
    success(all) => return all;
    failure(_) => return "not UTF-8";
  }
}

function opened(in all: String): Document {
  const file = bytes(all);
  return Document.open(file);
}

function change(inout document: Document, start: i32, end: i32, insert: String): boolean {
  const one = Array<Change>(Change({ start: start, end: end, insert: insert }));
  return document.change(one);
}

test "changes go where CodeMirror counts them" {
  let document = opened("å 🚄 b\n");   // 🚄 is two units
  expect(document.length).toEqual(usize(7));
  expect(change(inout document, 5, 6, "京都")).toEqual(true);
  expect(text(document)).toEqual("å 🚄 京都\n");
  expect(change(inout document, 0, 4, "")).toEqual(true);
  expect(text(document)).toEqual(" 京都\n");
  expect(document.length).toEqual(usize(4));
}

test "several changes at once have places from before any of them" {
  let document = opened("one two three");
  const all = Array<Change>(
    Change({ start: 0, end: 3, insert: "1" }),
    Change({ start: 4, end: 7, insert: "22" }),
    Change({ start: 13, end: 13, insert: "!" }),
  );
  expect(document.change(all)).toEqual(true);
  expect(text(document)).toEqual("1 22 three!");
}

test "a place outside the text, or inside a character, changes nothing" {
  let document = opened("a🚄b");
  expect(change(inout document, 0, 9, "")).toEqual(false);
  expect(change(inout document, 2, 2, "x")).toEqual(false);
  expect(change(inout document, 1, 2, "x")).toEqual(false);
  expect(change(inout document, -1, 0, "x")).toEqual(false);
  const all = Array<Change>(Change({ start: 0, end: 1, insert: "x" }), Change({ start: 2, end: 3, insert: "y" }));
  expect(document.change(all)).toEqual(false);
  expect(text(document)).toEqual("a🚄b");
}

test "a line break is one unit, also when it's two bytes" {
  let document = opened("a\r\nb\r\n");
  expect(document.returns).toEqual(true);
  expect(document.length).toEqual(usize(4));
  expect(change(inout document, 2, 3, "c\nd")).toEqual(true);
  expect(text(document)).toEqual("a\r\nc\r\nd\r\n");
  expect(document.length).toEqual(usize(6));
  expect(change(inout document, 1, 2, "")).toEqual(true);
  expect(text(document)).toEqual("ac\r\nd\r\n");
}

test "a file with both kinds of line break keeps each" {
  let document = opened("a\r\nb\nc");
  expect(document.returns).toEqual(false);
  expect(document.length).toEqual(usize(6));
  expect(change(inout document, 3, 4, "B")).toEqual(true);
  expect(text(document)).toEqual("a\r\nB\nc");
}

test "text that's back to what the file has matches it" {
  const file = bytes("let a = 1;\n");
  let document = Document.open(file);
  expect(document.matches(file)).toEqual(true);
  const typed = change(inout document, 4, 5, "b");
  expect(document.matches(file)).toEqual(false);
  const undone = change(inout document, 4, 5, "a");
  expect(document.matches(file)).toEqual(true);
}

function becomes(in before: String, in after: String): String {
  const now = opened(before);
  const next = opened(after);
  const one = now.changeTo(next);
  const kept = now.text();
  let page = opened(kept);   // the page's line breaks are all \n
  const done = change(inout page, one.start, one.end, copy one.insert);
  return page.text() == next.text() ? `${one.start}-${one.end} ${one.insert}` : "another text";
}

test "a file another program wrote is one change away" {
  expect(becomes("one two three", "one 2 three")).toEqual("4-7 2");
  expect(becomes("aa", "aaa")).toEqual("2-2 a");
  expect(becomes("é", "è")).toEqual("0-1 è");       // they share their first byte
  expect(becomes("🚄", "🚅")).toEqual("0-2 🚅");
  expect(becomes("a\r\nb\r\n", "a\r\nb\r\nc\r\n")).toEqual("4-4 c\n");
  expect(becomes("a\nb\n", "a\r\nb\r\n")).toEqual("4-4 ");   // the page sees no difference
  expect(becomes("", "new")).toEqual("0-0 new");
  expect(becomes("gone", "")).toEqual("0-4 ");
}

// Thousands of changes, against the same ones made by cutting and joining.
test "a long run of changes leaves the same text as a plain copy" {
  let plain = Array<String>("a", "é", "京", "🚄", "\r\n", "b", "\r\n");   // one entry for each thing counted
  let document = opened("aé京🚄\r\nb\r\n");
  const pieces = Array<String>("x", "ß", "都", "🚅", "\r\n");
  let seed: u32 = 7;
  let step = 0;
  while (step < 4000) {
    seed = (seed * 1103 + 12289) % 65521;
    const start = usize(seed) % (plain.length + 1);
    seed = (seed * 1103 + 12289) % 65521;
    const wanted = start + usize(seed) % 4;
    const end = wanted > plain.length ? plain.length : wanted;
    seed = (seed * 1103 + 12289) % 65521;
    const piece = copy pieces[usize(seed) % pieces.length];
    let next = Array<String>();
    let index: usize = 0;
    let begin = 0;
    let finish = 0;
    while (index < plain.length) {
      const units = plain[index].byteLength == 4 ? 2 : 1;
      if (index < start) begin = begin + units;
      if (index < end) finish = finish + units;
      if (index == start) next.push(copy piece);
      if (index < start || index >= end) next.push(copy plain[index]);
      index = index + 1;
    }
    if (start == plain.length) next.push(copy piece);
    plain = next;
    expect(change(inout document, begin, finish, piece == "\r\n" ? "\n" : copy piece)).toEqual(true);
    if (plain.length > 60) {
      plain = Array<String>("b");
      expect(change(inout document, 0, i32(document.length), "b")).toEqual(true);
    }
    let whole = "";
    for (const each of plain) {
      whole = `${whole}${each}`;
    }
    expect(text(document)).toEqual(whole);
    step = step + 1;
  }
}
