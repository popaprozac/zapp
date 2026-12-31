// The app's state: the folder, the notes in it, the open one, and what isn't
// saved yet. The list and the page both show it.
import fs from "std/fs";
import { thread } from "std/thread";
import { delay } from "std/time";
import { AsyncMemo, NotReady, Signal } from "signals";
import { WebViewRef, effect, memo, schedule, setting, signal, watch } from "zapp";
import { OpenDialogOptions } from "zapp/dialog";
import { documentsFolder } from "zapp/files";
import { WindowRef } from "zapp/window";
import { Note, Saved, readNotes, saveNote, withChange } from "./note.zs";
import { Found, find } from "./search.zs";

// What's open beside the list.
export struct Open {
  file: String;      // "" when nothing is
  note: i32;         // the page's number for it, which is all the page hears of the file; 0 for no page
  problem: String;   // why the file can't be shown, or ""
}

// A note the page has. It's kept until the page asks for a later one, so a
// change on its way still finds its file.
@thread(main)
class Draft {
  note: i32;
  folder: String;
  file: String;    // a new one after a conflict
  saved: String;   // the file's text when it was last read or saved
  text: String;    // the page's
}

@thread(main)
export class Notes {
  folder: Signal<String>;           // remembered between runs; "" until the user chooses one
  loaded: AsyncMemo<Array<Note>>;   // the notes in the folder, once they're read
  list: Signal<Array<Note>>;        // the same, and what saves have changed since
  query: Signal<String>;            // the search field's text
  found: Signal<Found>;             // what the list shows: every note, or the last search's
  picked: Signal<Option<String>>;   // the list's selection; `open` follows once the last note is saved
  open: Signal<Open>;
  problem: Signal<String>;          // why the last choice or save didn't work, or ""
  conflict: Signal<String>;         // where a note's text went when its file had changed, or ""
  page: WebViewRef;
  drafts: Array<Draft>;
  newest: i32;                      // the last number given to a note
  changes: usize;                   // counted, to tell when typing stops
  opening: boolean;
  saving: boolean;

  // Call it once, after App.create().
  static function create(): Notes {
    const folder = setting("folder", "");
    const loaded = memo(move () => folder.get(), load);
    const list = signal(Array<Note>());
    const query = signal("");
    const search = memo(move (): Search => Search({ notes: list.get(), query: query.get() }), run);
    const found = signal(Found({ query: "", notes: Array<Note>() }));
    const picked = signal(Option<String>.none);
    const open = signal(nothing("", ""));
    const notes = new Notes({
      folder: folder, loaded: loaded, list: list, query: query, found: found, picked: picked,
      open: open, problem: signal(""), conflict: signal(""), page: new WebViewRef(),
      drafts: Array<Draft>(), newest: 0, changes: 0, opening: false, saving: false,
    });
    effect(move (): void throws NotReady => list.set(try loaded.get()));
    // While a search runs, the list keeps what the one before it found.
    effect(move (): void throws NotReady => found.set(try search.get()));
    // A search without the open note takes away its row, and the selection
    // with it. The note stays open, and is picked again once its row is back.
    effect(move (): void => {
      const { file } = open.get();
      const shown = found.get();
      if ((picked.get() ?? "") == "" && has(shown.notes, file)) picked.set(Option.some(file));
    });
    watch(move () => picked.get(), move (before, now): void => schedule(async move (): void => await notes.follow()));
    return notes;
  }

  // The open note's title, or "" when none is open.
  function title(): String {
    const open = this.open.get();
    const notes = this.list.get();
    for (const note of notes) {
      if (note.file == open.file) return copy note.title;
    }
    return "";
  }

  function listed(): Array<Note> {
    const found = this.found.get();
    return copy found.notes;
  }

  // What the user searched for, when no note has it, or "".
  function missing(): String {
    const found = this.found.get();
    return found.notes.length == 0 ? copy found.query : "";
  }

  // Why the open note can't be shown, or "".
  function unreadable(): String {
    const open = this.open.get();
    return open.problem == "" ? "" : `${open.file}: ${open.problem}`;
  }

  // The page's number for the open note, or 0 when there is no page.
  function shown(): i32 {
    const open = this.open.get();
    return open.note;
  }

  // Asks for a folder, and opens the one the user picks.
  function choose(window: WindowRef): void {
    const notes = this;
    schedule(async move (): void => {
      const options = OpenDialogOptions({ title: "Choose a folder for your notes" });
      match (await window.openDirectory(in options)) {
        some(path) => await notes.openFolder(copy path);
        none => {}
      }
    });
  }

  // Opens the Notes folder in the user's Documents, and makes it if it's missing.
  function useDocuments(): void {
    const path = `${documentsFolder()}/Notes`;
    const notes = this;
    match (attempt fs.createDirectories(path)) {
      success => schedule(async move (): void => await notes.openFolder(copy path));
      failure(problem) => this.problem.set(`${path} can't be made: ${problem}`);
    }
  }

  private async function openFolder(path: String): void {
    if ((await this.settle()) != "") return;
    this.picked.set(Option<String>.none);
    this.open.set(nothing("", ""));
    this.list.set(Array<Note>());
    this.query.set("");
    this.folder.set(path);
  }

  // Opens the picked note once the one before it is saved. One that can't be
  // saved stays open and picked. With none picked, the open one stays too.
  private async function follow(): void {
    const notes = this;
    if (notes.opening) return;   // the run under way sees the new pick
    notes.opening = true;
    let done = false;
    while (!done) {
      const file = this.picked.get() ?? "";
      const open = this.open.get();
      if (file == "" || file == open.file) {
        done = true;
      } else if ((await this.settle()) != "") {
        const stays = this.open.get();
        this.picked.set(stays.file == "" ? Option<String>.none : Option.some(copy stays.file));
        done = true;
      } else {
        const folder = this.folder.get();
        const text = attempt await read(`${folder}/${file}`);
        const now = this.picked.get() ?? "";
        if (now == file) {
          this.show(folder, file, text);
          done = true;
        }
      }
    }
    notes.opening = false;
  }

  private function show(folder: String, file: String, text: Result<String, String>): void {
    match (text) {
      failure(problem) => this.open.set(nothing(file, problem));
      success(found) => {
        let notes = this;
        notes.newest = notes.newest + 1;
        notes.drafts.push(new Draft({ note: notes.newest, folder: folder, file: copy file, saved: copy found, text: found }));
        notes.open.set(Open({ file: file, note: notes.newest, problem: "" }));
      }
    }
  }

  // A note's text, for the page. Asking for it means the page is done with the
  // notes before it.
  function give(note: i32): String {
    let kept = Array<Draft>();
    let text = "";
    for (const draft of this.drafts) {
      if (draft.note == note) text = copy draft.text;
      if (draft.note >= note || draft.text != draft.saved) kept.push(draft);
    }
    const notes = this;
    notes.drafts = kept;
    return text;
  }

  // The page's text for a note, after each change. It's saved half a second
  // after the last one.
  function change(note: i32, text: String): void {
    const notes = this;
    for (const draft of notes.drafts) {
      const changed = draft;
      if (changed.note == note) changed.text = copy text;
    }
    notes.changes = notes.changes + 1;
    const seen = notes.changes;
    schedule(async move (): void => {
      await delay(500);
      if (notes.changes == seen) {
        const problem = await notes.save();
      }
    });
  }

  function retry(): void {
    const notes = this;
    schedule(async move (): void => {
      const problem = await notes.save();
    });
  }

  // Saves what the page has now. Gives why it can't be saved, or "".
  async function settle(): String {
    // The page's changes come in order, so they're all here once it answers.
    // It fails when no page is showing, and then there's nothing to wait for.
    const answer = attempt await this.page.evaluate("return 0");
    return await this.save();
  }

  // One at a time, or two saves of a note would take each other for another
  // program. Not in a memo's load: a newer load would stop it halfway.
  private async function save(): String {
    const notes = this;
    while (notes.saving) {
      await delay(10);
    }
    notes.saving = true;
    let problem = "";
    let more = true;
    while (more) {
      match (this.unsaved()) {
        some(draft) => {
          problem = await this.write(draft);
          more = problem == "";
        }
        none => more = false;
      }
    }
    notes.saving = false;
    this.problem.set(copy problem);
    return problem;
  }

  private function unsaved(): Option<Draft> {
    for (const draft of this.drafts) {
      if (draft.text != draft.saved) return Option.some(draft);
    }
    return Option<Draft>.none;
  }

  private async function write(draft: Draft): String {
    const folder = copy draft.folder;
    const file = copy draft.file;
    const before = copy draft.saved;
    const text = copy draft.text;
    const written = copy text;
    const worker = thread.spawn(move (): Saved throws String => { return try saveNote(folder, file, before, text); });
    match (attempt await worker) {
      success(done) => {
        draft.saved = written;
        this.took(draft, done);
        return "";
      }
      failure(problem) => return `${draft.file} can't be saved: ${problem}`;
    }
  }

  // Shows what a save did. After a conflict the note goes on in its new file.
  private function took(draft: Draft, saved: Saved): void {
    const before = copy draft.file;
    draft.file = copy saved.file;
    const moved = saved.file != before;
    if (moved) this.conflict.set(`Another program changed ${before}, so your text is now in ${saved.file}.`);
    if (draft.folder != this.folder.get()) return;   // the list is another folder's by now
    let list = this.list.get();
    for (const note of saved.notes) {
      list = withChange(list, note);
    }
    this.list.set(list);
    const open = this.open.get();
    const picked = this.picked.get() ?? "";
    if (moved && open.note == draft.note) this.open.set(Open({ file: copy saved.file, note: draft.note, problem: "" }));
    if (moved && picked == before) this.picked.set(Option.some(copy saved.file));
  }
}

function has(in notes: Array<Note>, in file: String): boolean {
  for (const note of notes) {
    if (note.file == file) return true;
  }
  return false;
}

function nothing(file: String, problem: String): Open {
  return Open({ file: file, note: 0, problem: problem });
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
async function read(path: String): String throws String {
  const worker = thread.spawn(move (): String throws String => { return try fs.readText(path); });
  return try await worker;
}

struct Search {
  notes: Array<Note>;
  query: String;
}

// Typing never waits for a search, and a newer one drops this one's answer.
@thread(main)
async function run(search: Search): Found throws NotReady {
  const worker = thread.spawn(move (): Found => find(search.notes, search.query));
  return await worker;
}
