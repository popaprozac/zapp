import { expect } from "std/test";
import { Note, describe } from "../note.zs";
import { Found, find } from "../search.zs";

function sample(): Array<Note> {
  return Array<Note>(
    describe("a.md", "# Trip to Kyoto\nBook the train\r\n- [ ] Hotel near the Station"),
    describe("b.md", "Standup\nShip the setup"),
    describe("Shopping.md", ""),
  );
}

function searched(in query: String): Found {
  const notes = sample();
  return find(notes, query);
}

function count(in query: String): usize {
  const found = searched(query);
  return found.notes.length;
}

function previewFor(in text: String, in query: String): String {
  const notes = Array<Note>(describe("a.md", text));
  const found = find(notes, query);
  return found.notes.length == 1 ? copy found.notes[0].preview : "not found";
}

test "a search gives the notes with the text, each with its line" {
  const found = searched("hotel");
  expect(found.query).toEqual("hotel");
  expect(found.notes.length).toEqual(1);
  expect(found.notes[0].file).toEqual("a.md");
  expect(found.notes[0].title).toEqual("Trip to Kyoto");
  expect(found.notes[0].preview).toEqual("- [ ] Hotel near the Station");
}

test "upper and lower case are the same, from A to Z" {
  expect(count("KYOTO")).toEqual(1);
  expect(count("station")).toEqual(1);
  expect(previewFor("Title\nCafé Zürich", "CAFé z")).toEqual("Café Zürich");
  expect(previewFor("Title\nCafé", "CAFÉ")).toEqual("not found");
}

test "the notes stay in order, and more than one can have the text" {
  const found = searched("the");
  expect(found.notes.length).toEqual(2);
  expect(found.notes[0].preview).toEqual("Book the train");
  expect(found.notes[1].preview).toEqual("Ship the setup");
}

test "no text, or only spaces, gives every note as it is" {
  const found = searched("  ");
  expect(found.query).toEqual("");
  expect(found.notes.length).toEqual(3);
  expect(found.notes[0].preview).toEqual("Book the train");
}

test "spaces around the text don't count, and those inside do" {
  expect(count(" the train ")).toEqual(1);
  expect(count("thetrain")).toEqual(0);
}

test "text found in the title leaves the preview" {
  expect(previewFor("# Trip to Kyoto\nBook the train", "kyoto")).toEqual("Book the train");
}

test "a note with no text is found by its file's name" {
  const found = searched("shop");
  expect(found.notes.length).toEqual(1);
  expect(found.notes[0].title).toEqual("Shopping");
}

test "a long line starts near what was found, at a word" {
  expect(previewFor("Title\nBook the early train to Kyoto before March", "march")).toEqual("…to Kyoto before March");
  expect(previewFor("Title\nAveryveryverylongwordwithnospaces", "spaces")).toEqual("…spaces");
}

test "a long line outside ASCII is cut between letters" {
  expect(previewFor("Title\n東京都京都府大阪府北海道札幌市", "札幌")).toEqual("…札幌市");
  expect(previewFor("Title\n🚄🚄🚄🚄🚄🚄 été à Paris", "paris")).toEqual("…été à Paris");
}
