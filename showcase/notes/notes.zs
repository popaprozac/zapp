// The app's state: the folder, the notes in it, and the open one. The list and
// the page both show it, and neither keeps a copy.
import fs from "std/fs";
import { thread } from "std/thread";
import { AsyncMemo, Memo, NotReady, Signal } from "signals";
import { memo, schedule, setting, signal } from "zapp";
import { OpenDialogOptions } from "zapp/dialog";
import { documentsFolder } from "zapp/files";
import { WindowRef } from "zapp/window";
import { Note, readNotes } from "./note.zs";

@thread(main)
export class Notes {
  folder: Signal<String>;           // remembered between runs; "" until the user chooses one
  problem: Signal<String>;          // why the last choice didn't work, or ""
  loaded: AsyncMemo<Array<Note>>;   // the notes in the folder, once they're read
  list: Memo<Array<Note>>;          // the same, and empty until then
  picked: Signal<Option<String>>;   // the open note's file: the list's selection
  text: AsyncMemo<String>;          // the open note's text, which is all the page gets

  // Call it once, after App.create().
  static function create(): Notes {
    const folder = setting("folder", "");
    const picked = signal(Option<String>.none);
    const loaded = memo(move () => folder.get(), load);
    const list = memo(move (): Array<Note> => match (attempt loaded.get()) {
      success(notes) => copy notes;
      failure(_) => Array<Note>();
    });
    const text = memo(move (): String => {
      const file = picked.get() ?? "";
      return file == "" ? "" : `${folder.get()}/${file}`;
    }, read);
    return new Notes({ folder: folder, problem: signal(""), loaded: loaded, list: list, picked: picked, text: text });
  }

  // The open note's title, or "" when none is open.
  function title(): String {
    const file = this.picked.get() ?? "";
    const notes = this.list.get();
    for (const note of notes) {
      if (note.file == file) return copy note.title;
    }
    return "";
  }

  // Asks for a folder, and opens the one the user picks.
  function choose(window: WindowRef): void {
    const notes = this;
    schedule(async move (): void => {
      const options = OpenDialogOptions({ title: "Choose a folder for your notes" });
      match (await window.openDirectory(in options)) {
        some(path) => notes.open(copy path);
        none => {}
      }
    });
  }

  // Opens the Notes folder in the user's Documents, and makes it if it's missing.
  function useDocuments(): void {
    const path = `${documentsFolder()}/Notes`;
    match (attempt fs.createDirectories(path)) {
      success => this.open(path);
      failure(problem) => this.problem.set(`${path} can't be made: ${problem}`);
    }
  }

  private function open(path: String): void {
    this.problem.set("");
    this.picked.set(Option<String>.none);
    this.folder.set(path);
  }
}

// Files are read on a thread of their own, so a slow disk never holds up the window.
@thread(main)
async function load(folder: String): Array<Note> throws NotReady {
  if (folder == "") return Array<Note>();
  const worker = thread.spawn(move (): Array<Note> throws String => { return try readNotes(folder); });
  match (attempt await worker) {
    success(notes) => return notes;
    failure(problem) => throw NotReady.failed(problem);
  }
}

@thread(main)
async function read(path: String): String throws NotReady {
  if (path == "") return "";
  const worker = thread.spawn(move (): String throws String => { return try fs.readText(path); });
  match (attempt await worker) {
    success(text) => return text;
    failure(problem) => throw NotReady.failed(problem);
  }
}
