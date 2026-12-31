// Finds the notes with some text in them. It looks through every text each
// time, with no index: 5,000 notes take a few milliseconds.
import { Note, lowerCase, trimmed, withoutMarks } from "./note.zs";

// What a search gave.
export struct Found {
  query: String;        // "" when every note is here
  notes: Array<Note>;   // in the order they were in
}

// The notes with `query` in their text or title, in upper or lower case. Each
// one's preview is the line it's in, unless that's the title.
export function find(in notes: Array<Note>, in query: String): Found {
  const wanted = trimmed(query, 0);
  if (wanted == "") return Found({ query: "", notes: copy notes });
  const lower = lowerCase(wanted);
  let found = Array<Note>();
  for (const note of notes) {
    match (note.body.lower.byteIndexOf(lower)) {
      some(at) => found.push(Note({ ...copy note, preview: previewAt(note, at) }));
      none => {
        // A note with no text has its file's name for a title.
        if (lowerCase(note.title).contains(lower)) found.push(copy note);
      }
    }
  }
  return Found({ query: wanted, notes: found });
}

const newline: u8 = 10;
const space: u8 = 32;
// How much of a long line comes before what was found, in bytes. The list
// shows about 30 letters.
const lead: usize = 16;

function previewAt(in note: Note, at: usize): String {
  const body = note.body;
  const length = body.text.byteLength;
  let start = at;
  while (start > 0 && body.text.byteAt(start - 1) != newline) {
    start = start - 1;
  }
  let end = at;
  while (end < length && body.text.byteAt(end) != newline) {
    end = end + 1;
  }
  const whole = body.text.copyBytes(start, end);
  const line = withoutMarks(whole);
  if (line == note.title) return copy note.preview;
  if (at - start <= lead) return line;
  // From the start of a word, or of what was found.
  let cut = at - lead;
  while (cut < at && body.text.byteAt(cut - 1) != space) {
    cut = cut + 1;
  }
  const rest = body.text.copyBytes(cut, end);
  return `…${trimmed(rest, 0)}`;
}
