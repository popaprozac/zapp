// A note is a .md file. This reads a folder of them, finds what the list shows
// for each, makes and renames them, and saves one without losing another
// program's changes. Nothing here touches the window, so it can run on any
// thread.
@if(target.macos)
import c from "copyfile.h";
@if(target.windows)
import windows from "./replacefile.h";
@if(target.linux)
import linux from "./copyattributes.h";
import fs from "std/fs";
import { target } from "std/target";

export struct Note {
  file: String;      // its name in the folder, such as "Kyoto.md"
  title: String;     // its first line
  preview: String;   // the next line, or why the file can't be read
  body: Body;
}

// A note's text, kept in memory so a search reads no files. It never changes,
// so copies of a Note share it, on any thread.
export class Body {
  readonly text: String;
  readonly lower: String;   // see lowerCase()
}

// The notes in `folder`, by file name. Not the ones in folders inside it.
export function readNotes(folder: String): Array<Note> throws String {
  const files = try fs.list(folder);   // sorted already
  let notes = Array<Note>();
  for (const file of files) {
    if (file.startsWith(".") || !file.endsWith(".md") || fs.isDirectory(`${folder}/${file}`)) continue;
    notes.push(noteIn(folder, file));
  }
  return notes;
}

function noteIn(in folder: String, in file: String): Note {
  match (attempt fs.readText(`${folder}/${file}`)) {
    success(text) => return describe(file, text);
    failure(problem) => return Note({ file: copy file, title: nameOf(file), preview: `Can't be read: ${problem}`, body: bodyOf("") });
  }
}

// `notes` with `changed` in place of its old self. A new one goes where
// readNotes would have it.
export function withChange(in notes: Array<Note>, in changed: Note): Array<Note> {
  let all = Array<Note>();
  let placed = false;
  for (const note of notes) {
    if (!placed && !sortsBefore(note.file, changed.file)) {
      all.push(copy changed);
      placed = true;
    }
    if (note.file != changed.file) all.push(copy note);
  }
  if (!placed) all.push(copy changed);
  return all;
}

export function withoutNote(in notes: Array<Note>, in file: String): Array<Note> {
  let rest = Array<Note>();
  for (const note of notes) {
    if (note.file != file) rest.push(copy note);
  }
  return rest;
}

// By bytes, as fs.list sorts.
function sortsBefore(in one: String, in other: String): boolean {
  let at: usize = 0;
  while (at < one.byteLength && at < other.byteLength && one.byteAt(at) == other.byteAt(at)) {
    at = at + 1;
  }
  if (at == other.byteLength) return false;
  return at == one.byteLength || one.byteAt(at) < other.byteAt(at);
}

// Makes an empty note, "Untitled.md" or the first free name after it.
export function newNote(in folder: String): Note throws String {
  const file = freeName(folder, "Untitled", "");
  try fs.writeText(`${folder}/${file}`, "");
  return describe(file, "");
}

// Gives a note's file the name the user typed, unless another file has it.
export function renameNote(in folder: String, in file: String, in typed: String): Note throws String {
  const name = trimmed(typed, 0);
  if (name == "") throw "A note needs a name.";
  if (name.startsWith(".")) throw "A name can't start with a dot.";
  // What Windows refuses, so the folder can go to any computer.
  const refused = "/\\:*?\"<>|";
  let at: usize = 0;
  while (at < refused.byteLength) {
    const mark = refused.copyBytes(at, at + 1);
    if (name.contains(mark)) throw `A name can't have ${mark} in it.`;
    at = at + 1;
  }
  const next = name.endsWith(".md") ? name : `${name}.md`;
  if (next != file && try isTaken(folder, file, next)) throw `There is already a note named ${nameOf(next)}.`;
  if (next != file) try fs.replace(`${folder}/${file}`, `${folder}/${next}`);
  return noteIn(folder, next);
}

// Whether a file other than `file` has the name `next`. Most Macs and Windows
// find a.md as A.md too, and then only the folder's list tells them apart.
function isTaken(in folder: String, in file: String, in next: String): boolean throws String {
  if (!fs.exists(`${folder}/${next}`)) return false;
  if (lowerCase(file) != lowerCase(next)) return true;
  const files = try fs.list(folder);
  for (const each of files) {
    if (each == next) return true;
  }
  return false;
}

export struct Saved {
  file: String;         // where the text is now
  notes: Array<Note>;   // what the list shows now for each file this touched
}

// Puts `text` in `file`, which had `before` when it was last read or saved. If
// another program has changed the file since, that change stays, and `text`
// goes into a new file beside it.
export function saveNote(in folder: String, in file: String, in before: String, in text: String): Saved throws String {
  const path = `${folder}/${file}`;
  if (!fs.exists(path) || holds(path, before, text)) {
    try write(path, path, text);
    return Saved({ file: copy file, notes: Array<Note>(describe(file, text)) });
  }
  const conflict = `${nameOf(file)} (conflict`;
  const beside = freeName(folder, conflict, ")");
  const ours = `${folder}/${beside}`;
  match (attempt write(ours, path, text)) {
    success => {}
    // A read-only note's copy refuses the text too, and that has to go somewhere.
    failure(_) => { try write(ours, ours, text); }
  }
  return Saved({ file: copy beside, notes: Array<Note>(noteIn(folder, file), describe(beside, text)) });
}

// Whether the file still has one of the two texts. One that can't be read
// can't be compared, so it counts as changed.
function holds(in path: String, in before: String, in text: String): boolean {
  match (attempt fs.readText(path)) {
    success(now) => return now == before || now == text;
    failure(_) => return false;
  }
}

// `name` and `ending`, or the first of these no file has: "Untitled.md",
// "Untitled 2.md", or with ")" at the end "Kyoto (conflict 2).md".
function freeName(in folder: String, in name: String, in ending: String): String {
  let free = `${name}${ending}.md`;
  let number = 2;
  while (fs.exists(`${folder}/${free}`)) {
    free = `${name} ${number}${ending}.md`;
    number = number + 1;
  }
  return free;
}

// The text goes into a file beside the note, which then takes the note's
// place, so a crash can't leave half a note. A link stays a link. The new file
// gets the permissions and tags of `like`, if there is one.
function write(in path: String, in like: String, in text: String): void throws String {
  const place = fs.exists(path) ? try fs.realPath(path) : copy path;
  const beside = `${place}.saving`;
  match (attempt swap(place, beside, like, text)) {
    success => {}
    failure(problem) => {
      const cleared = attempt fs.delete(beside);
      throw problem;
    }
  }
}

function swap(in place: String, in beside: String, in like: String, in text: String): void throws String {
  // fs.replace keeps nothing of the old file, so the new one starts with the
  // permissions and tags. A read-only note then refuses the text.
  if comptime (target.macos) {
    const keep = u32(c.COPYFILE_ACL | c.COPYFILE_STAT | c.COPYFILE_XATTR);
    if (fs.exists(like) && c.copyfile(like, beside, null, keep) != 0) throw "its permissions and tags can't be kept";
  }
  if comptime (target.linux) {
    if (fs.exists(like)) {
      try fs.writeText(beside, "");
      if (linux.copy_attributes(like, beside) == 0) throw "its permissions and tags can't be kept";
    }
  }
  try fs.writeText(beside, text);
  if comptime (target.windows) {
    if (fs.exists(place)) {
      try replaceKeeping(place, beside);
      return;
    }
  }
  try fs.replace(beside, place);
}

// Windows' own way to save: the new file takes the old one's permissions,
// attributes and creation date.
@if(target.windows)
function replaceKeeping(in place: String, in beside: String): void throws String {
  // A virus scanner can hold a new file for a moment, so it's tried for a second.
  let wait: u32 = 1;
  while (windows.ReplaceFileW(place, beside, null, 0, null, null) == 0) {
    // It can fail with the old file gone already, and the new one still beside it.
    if (!fs.exists(place)) {
      try fs.replace(beside, place);
      return;
    }
    if (wait > 512) throw "it's read-only, or another program has it open";
    windows.Sleep(wait);
    wait = wait * 2;
  }
}

// The title is the first line that says something, without a heading's marks,
// and the preview is the one after it. A note with no text goes by its file.
export function describe(in file: String, in text: String): Note {
  const lines = text.split("\n");
  let title = "";
  for (const line of lines) {
    const said = withoutMarks(line);
    if (said == "") continue;
    if (title != "") return Note({ file: copy file, title: title, preview: said, body: bodyOf(text) });
    title = said;
  }
  return Note({ file: copy file, title: title == "" ? nameOf(file) : title, preview: "", body: bodyOf(text) });
}

function bodyOf(in text: String): Body {
  return new Body({ text: copy text, lower: lowerCase(text) });
}

// `text` with A to Z in lower case. Every byte keeps its place, so what's found
// in this is at the same place in `text`.
// shortcut: É and é stay different letters; use Unicode's case folding once Z has it.
export function lowerCase(in text: String): String {
  let bytes = Array<u8>();
  let at: usize = 0;
  while (at < text.byteLength) {
    const byte = text.byteAt(at);
    bytes.push(byte >= 65 && byte <= 90 ? byte + 32 : byte);
    at = at + 1;
  }
  return match (attempt String.fromBytes(bytes)) {
    success(lower) => lower;
    failure(_) => copy text;   // never: only ASCII letters changed
  };
}

// A note's file name without ".md".
export function nameOf(in file: String): String {
  return file.copyBytes(0, file.byteLength - 3);
}

// "## Packing " is "Packing". "#packing" is a tag, not a heading, and stays.
export function withoutMarks(in line: String): String {
  const text = trimmed(line, 0);
  let marks: usize = 0;
  while (marks < text.byteLength && text.byteAt(marks) == 35) {   // "#"
    marks = marks + 1;
  }
  if (marks == 0 || marks > 6) return text;
  if (marks < text.byteLength && !isSpace(text.byteAt(marks))) return text;
  return trimmed(text, marks);
}

// `text` after its first `skip` bytes, without the spaces around it.
export function trimmed(in text: String, skip: usize): String {
  let start = skip;
  let end = text.byteLength;
  while (start < end && isSpace(text.byteAt(start))) {
    start = start + 1;
  }
  while (end > start && isSpace(text.byteAt(end - 1))) {
    end = end - 1;
  }
  return text.copyBytes(start, end);
}

function isSpace(byte: u8): boolean {
  return byte == 32 || byte == 9 || byte == 13;   // a space, a tab, or the end of a Windows line
}
