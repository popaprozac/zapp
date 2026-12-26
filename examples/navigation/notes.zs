// The app's state: the notes, and every place the stack can show.
import { Signal } from "signals";
import { NavigationPath, signal } from "zapp";

// What can open over the folders.
export enum Place {
  folder String,
  note u32,
  preview u32,
}

@thread(main)
export class Note {
  id: u32;
  folder: String;
  title: Signal<String>;
}

@thread(main)
export class Notes {
  all: Signal<Array<Note>>;
  made: u32;

  // Call it once, after App.create().
  static function create(): Notes {
    let notes = new Notes({ all: signal(Array<Note>()), made: 0 });
    notes.add("Inbox", "Buy milk");
    notes.add("Inbox", "Call Ada");
    notes.add("Drafts", "Why Zapp is native");
    return notes;
  }

  // Adds a note and returns its id.
  function add(inout this, folder: String, title: String): u32 {
    this.made = this.made + 1;
    const note = new Note({ id: this.made, folder: folder, title: signal(title) });
    this.all.update(move (in all) => {
      let next = copy all;
      next.push(note);
      return next;
    });
    return note.id;
  }

  // The folder's notes; a view that reads this follows it.
  function inFolder(in folder: String): Array<Note> {
    let found = Array<Note>();
    const all = this.all.get();
    for (const note of all) {
      if (note.folder == folder) found.push(note);
    }
    return found;
  }

  function find(id: u32): Option<Note> {
    const all = this.all.peek();
    for (const note of all) {
      if (note.id == id) return Option.some(note);
    }
    return Option.none;
  }
}

// Opens a note from anywhere, as a link or a notification would. Back then
// goes to its folder, and from there to the folders.
@thread(main)
export function openNote(id: u32, notes: Notes, path: NavigationPath<Place>): void {
  const found = notes.find(id);
  match (found) {
    some(note) => path.set(Array<Place>(Place.folder(copy note.folder), Place.note(id)));
    none => {}
  }
}
