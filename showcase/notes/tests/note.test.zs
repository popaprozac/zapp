import fs from "std/fs";
import { expect, fail } from "std/test";
import { describe, readNotes } from "../note.zs";

test "the first line is the title, and the next is the preview" {
  const note = describe("Kyoto.md", "Trip to Kyoto\nBook the train\nHotel");
  expect(note.title).toEqual("Trip to Kyoto");
  expect(note.preview).toEqual("Book the train");
}

test "a heading loses its marks, and empty lines don't count" {
  const note = describe("Kyoto.md", "\n  ## Trip to Kyoto \r\n\r\n\tBook the train\r\n");
  expect(note.title).toEqual("Trip to Kyoto");
  expect(note.preview).toEqual("Book the train");
}

test "a mark with no text after it isn't a title" {
  const note = describe("Kyoto.md", "#\n# \nKyoto");
  expect(note.title).toEqual("Kyoto");
  expect(note.preview).toEqual("");
}

test "a tag, and a seventh mark, aren't headings" {
  const tag = describe("a.md", "#travel");
  expect(tag.title).toEqual("#travel");
  const seven = describe("a.md", "####### Kyoto");
  expect(seven.title).toEqual("####### Kyoto");
}

test "a note with no text goes by its file's name" {
  const empty = describe("Größe.md", "");
  expect(empty.title).toEqual("Größe");
  const blank = describe("Kyoto.md", " \n\n#\n");
  expect(blank.title).toEqual("Kyoto");
  expect(blank.preview).toEqual("");
}

test "text outside ASCII stays whole" {
  const note = describe("a.md", "# 京都 🚄\n– é –");
  expect(note.title).toEqual("京都 🚄");
  expect(note.preview).toEqual("– é –");
}

function sampleFolder(in folder: String): void throws String {
  try fs.deleteTree(folder);
  try fs.createDirectories(`${folder}/Inside.md`);   // a folder, for all its name
  try fs.writeText(`${folder}/Inside.md/Deep.md`, "Deep");
  try fs.writeText(`${folder}/b.md`, "# Second");
  try fs.writeText(`${folder}/a.md`, "First");
  try fs.writeText(`${folder}/.hidden.md`, "Hidden");
  try fs.writeText(`${folder}/photo.txt`, "Not a note");
  try fs.writeBytes(`${folder}/c.md`, Array<u8>(255, 254));   // not UTF-8
}

test "a folder gives its own .md files by name, with the unreadable ones" {
  const folder = "build/test-notes";
  match (attempt sampleFolder(folder)) {
    success => {}
    failure(problem) => fail(problem);
  }
  match (attempt readNotes(folder)) {
    success(notes) => {
      expect(notes.length).toEqual(3);
      expect(notes[0].title).toEqual("First");
      expect(notes[1].title).toEqual("Second");
      expect(notes[2].title).toEqual("c");
      const says = notes[2].preview.startsWith("Can't be read");
      expect(says).toEqual(true);
    }
    failure(problem) => fail(problem);
  }
  match (attempt readNotes("build/no-such-folder")) {
    success(notes) => fail("a missing folder gave notes");
    failure(problem) => {}
  }
}
