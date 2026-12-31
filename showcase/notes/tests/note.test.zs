import fs from "std/fs";
import process from "std/process";
import { target } from "std/target";
import { expect, fail } from "std/test";
import { Note, Saved, describe, newNote, readNotes, renameNote, saveNote, withChange, withoutNote } from "../note.zs";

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

// A folder with one note in it, a.md, that says "before".
function oneNote(): String {
  const folder = "build/test-saving";
  match (attempt startOver(folder)) {
    success => return folder;
    failure(problem) => return problem;   // no such folder, so the test fails with it
  }
}

function startOver(in folder: String): void throws String {
  try fs.deleteTree(folder);
  try fs.createDirectories(folder);
  try fs.writeText(`${folder}/a.md`, "before");
}

function textOf(in path: String): String {
  match (attempt fs.readText(path)) {
    success(text) => return text;
    failure(problem) => return `can't read ${path}: ${problem}`;
  }
}

function filesIn(in folder: String): String {
  match (attempt fs.list(folder)) {
    success(files) => {
      let names = "";
      for (const file of files) {
        names = names == "" ? copy file : `${names}, ${file}`;
      }
      return names;
    }
    failure(problem) => return problem;
  }
}

function saved(in folder: String, in file: String, in before: String, in text: String): Saved {
  match (attempt saveNote(folder, file, before, text)) {
    success(done) => return done;
    failure(problem) => return Saved({ file: problem, notes: Array<Note>() });
  }
}

test "a save replaces the text and leaves nothing else behind" {
  const folder = oneNote();
  const done = saved(folder, "a.md", "before", "# After\r\nMore\n");
  expect(done.file).toEqual("a.md");
  expect(done.notes.length).toEqual(1);
  expect(done.notes[0].title).toEqual("After");
  expect(textOf(`${folder}/a.md`)).toEqual("# After\r\nMore\n");
  expect(filesIn(folder)).toEqual("a.md");
}

test "another program's change stays, and the text goes beside it" {
  const folder = oneNote();
  const theirs = attempt fs.writeText(`${folder}/a.md`, "theirs");
  const done = saved(folder, "a.md", "before", "ours");
  expect(done.file).toEqual("a (conflict).md");
  expect(done.notes[0].title).toEqual("theirs");
  expect(done.notes[1].title).toEqual("ours");
  expect(textOf(`${folder}/a.md`)).toEqual("theirs");
  expect(textOf(`${folder}/a (conflict).md`)).toEqual("ours");

  const again = saved(folder, "a.md", "before", "ours too");
  expect(again.file).toEqual("a (conflict 2).md");
  expect(filesIn(folder)).toEqual("a (conflict 2).md, a (conflict).md, a.md");
}

test "a file that became unreadable counts as changed" {
  const folder = oneNote();
  const theirs = attempt fs.writeBytes(`${folder}/a.md`, Array<u8>(255, 254));
  const done = saved(folder, "a.md", "before", "ours");
  expect(done.file).toEqual("a (conflict).md");
  expect(textOf(`${folder}/a (conflict).md`)).toEqual("ours");
}

test "the same change made twice is no conflict, and a deleted note comes back" {
  const folder = oneNote();
  const theirs = attempt fs.writeText(`${folder}/a.md`, "after");
  const same = saved(folder, "a.md", "before", "after");
  expect(same.file).toEqual("a.md");
  const deleted = attempt fs.delete(`${folder}/a.md`);
  const back = saved(folder, "a.md", "after", "after all");
  expect(back.file).toEqual("a.md");
  expect(textOf(`${folder}/a.md`)).toEqual("after all");
}

test "a save that can't be written says why" {
  match (attempt saveNote("build/no-such-folder", "a.md", "before", "after")) {
    success(_) => fail("a missing folder took a note");
    failure(problem) => expect(problem).toEqual("No such file or directory");
  }
}

test "on a Mac a note keeps its permissions and tags, and a read-only one its text" {
  if comptime (target.macos) {
    const folder = oneNote();
    const tag = ["-w", "com.example.tag", "red", `${folder}/a.md`];
    const tagged = attempt process.run("xattr", tag);
    const lock = ["600", `${folder}/a.md`];
    const locked = attempt process.run("chmod", lock);
    const done = saved(folder, "a.md", "before", "after");
    expect(textOf(`${folder}/a.md`)).toEqual("after");
    const look = ["-c", `[ "$(stat -f %Lp ${folder}/a.md) $(xattr -p com.example.tag ${folder}/a.md)" = "600 red" ]`];
    match (attempt process.run("sh", look)) {
      success(code) => expect(code).toEqual(0);
      failure(problem) => fail(problem);
    }

    const freeze = ["444", `${folder}/a.md`];
    const frozen = attempt process.run("chmod", freeze);
    match (attempt saveNote(folder, "a.md", "after", "more")) {
      success(_) => fail("a read-only note was changed");
      failure(problem) => expect(problem).toEqual("Permission denied");
    }
    expect(textOf(`${folder}/a.md`)).toEqual("after");
    expect(filesIn(folder)).toEqual("a.md");
  }
}

test "on a Mac a private note's conflict is private, and a read-only one's is written" {
  if comptime (target.macos) {
    const folder = oneNote();
    const lock = ["600", `${folder}/a.md`];
    const locked = attempt process.run("chmod", lock);
    const ours = saved(folder, "a.md", "changed since", "ours");
    expect(ours.file).toEqual("a (conflict).md");
    const look = ["-c", `[ "$(stat -f %Lp "${folder}/a (conflict).md")" = 600 ]`];
    match (attempt process.run("sh", look)) {
      success(code) => expect(code).toEqual(0);
      failure(problem) => fail(problem);
    }

    const freeze = ["444", `${folder}/a.md`];
    const frozen = attempt process.run("chmod", freeze);
    const kept = saved(folder, "a.md", "changed since", "ours too");
    expect(textOf(`${folder}/${kept.file}`)).toEqual("ours too");
    expect(filesIn(folder)).toEqual("a (conflict 2).md, a (conflict).md, a.md");
  }
}

test "a note that's a link to a file stays one" {
  if comptime (!target.windows) {
    const folder = oneNote();
    const link = ["-s", "a.md", `${folder}/link.md`];
    const linked = attempt process.run("ln", link);
    const done = saved(folder, "link.md", "before", "after");
    expect(textOf(`${folder}/a.md`)).toEqual("after");
    const look = ["-L", `${folder}/link.md`];
    match (attempt process.run("test", look)) {
      success(code) => expect(code).toEqual(0);
      failure(problem) => fail(problem);
    }
  }
}

test "a changed note takes its old place, and a new one goes in by file name" {
  const notes = Array<Note>(describe("a.md", "A"), describe("c.md", "C"));
  const newC = describe("c.md", "New");
  const changed = withChange(notes, newC);
  expect(changed.length).toEqual(2);
  expect(changed[1].title).toEqual("New");
  const b = describe("b.md", "B");
  const between = withChange(notes, b);
  expect(between.length).toEqual(3);
  expect(between[1].title).toEqual("B");
  const conflict = describe("a (conflict).md", "First");   // a space sorts before a dot
  const first = withChange(notes, conflict);
  expect(first[0].title).toEqual("First");
  const d = describe("d.md", "D");
  const last = withChange(notes, d);
  expect(last[2].title).toEqual("D");
}

test "a note taken out leaves the others in their order" {
  const notes = Array<Note>(describe("a.md", "A"), describe("b.md", "B"), describe("c.md", "C"));
  const rest = withoutNote(notes, "b.md");
  expect(rest.length).toEqual(2);
  expect(rest[0].file).toEqual("a.md");
  expect(rest[1].file).toEqual("c.md");
}

function made(in folder: String): String {
  match (attempt newNote(folder)) {
    success(note) => return copy note.file;
    failure(problem) => return problem;
  }
}

test "a new note is empty, and never takes another's name" {
  const folder = oneNote();
  expect(made(folder)).toEqual("Untitled.md");
  expect(made(folder)).toEqual("Untitled 2.md");
  expect(textOf(`${folder}/Untitled.md`)).toEqual("");
  expect(filesIn(folder)).toEqual("Untitled 2.md, Untitled.md, a.md");
}

// The note's new file, or why it kept its old one.
function renamed(in folder: String, in file: String, in name: String): String {
  match (attempt renameNote(folder, file, name)) {
    success(note) => return copy note.file;
    failure(problem) => return problem;
  }
}

test "a note takes a new name with its text, typed with .md or without" {
  const folder = oneNote();
  expect(renamed(folder, "a.md", "  Trip to Kyoto ")).toEqual("Trip to Kyoto.md");
  expect(renamed(folder, "Trip to Kyoto.md", "京都.md")).toEqual("京都.md");
  expect(filesIn(folder)).toEqual("京都.md");
  expect(textOf(`${folder}/京都.md`)).toEqual("before");
}

test "a name can change only its capitals, or not at all" {
  const folder = oneNote();
  expect(renamed(folder, "a.md", "A")).toEqual("A.md");
  expect(renamed(folder, "A.md", "A")).toEqual("A.md");
  expect(filesIn(folder)).toEqual("A.md");
}

test "a rename never takes another file's place" {
  const folder = oneNote();
  match (attempt fs.writeText(`${folder}/b.md`, "other")) {
    success => {}
    failure(problem) => fail(problem);
  }
  expect(renamed(folder, "a.md", "b")).toEqual("There is already a note named b.");
  expect(textOf(`${folder}/a.md`)).toEqual("before");
  expect(textOf(`${folder}/b.md`)).toEqual("other");
}

test "a name that can't be a file's is refused" {
  const folder = oneNote();
  expect(renamed(folder, "a.md", " ")).toEqual("A note needs a name.");
  expect(renamed(folder, "a.md", ".a")).toEqual("A name can't start with a dot.");
  expect(renamed(folder, "a.md", "../a")).toEqual("A name can't start with a dot.");
  expect(renamed(folder, "a.md", "b/a")).toEqual("A name can't have / in it.");
  expect(renamed(folder, "a.md", "b\\a")).toEqual("A name can't have \\ in it.");
  expect(filesIn(folder)).toEqual("a.md");
}
