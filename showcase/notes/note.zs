// A note is a .md file. This reads a folder of them, and what the list shows
// for each. Nothing here touches the window, so it can run on any thread.
import fs from "std/fs";

export struct Note {
  file: String;      // its name in the folder, such as "Kyoto.md"
  title: String;     // its first line
  preview: String;   // the next line, or why the file can't be read
}

// The notes in `folder`, by file name. Not the ones in folders inside it.
export function readNotes(folder: String): Array<Note> throws String {
  const files = try fs.list(folder);   // sorted already
  let notes = Array<Note>();
  for (const file of files) {
    const path = `${folder}/${file}`;
    if (file.startsWith(".") || !file.endsWith(".md") || fs.isDirectory(path)) continue;
    match (attempt fs.readText(path)) {
      success(text) => notes.push(describe(file, text));
      failure(problem) => notes.push(Note({ file: copy file, title: nameOf(file), preview: `Can't be read: ${problem}` }));
    }
  }
  return notes;
}

// The title is the first line that says something, without a heading's marks,
// and the preview is the one after it. A note with no text goes by its file.
export function describe(in file: String, in text: String): Note {
  const lines = text.split("\n");
  let title = "";
  for (const line of lines) {
    const said = withoutMarks(line);
    if (said == "") continue;
    if (title != "") return Note({ file: copy file, title: title, preview: said });
    title = said;
  }
  return Note({ file: copy file, title: title == "" ? nameOf(file) : title, preview: "" });
}

function nameOf(in file: String): String {
  return file.copyBytes(0, file.byteLength - 3);   // without ".md"
}

// "## Packing " is "Packing". "#packing" is a tag, not a heading, and stays.
function withoutMarks(in line: String): String {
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
function trimmed(in text: String, skip: usize): String {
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
