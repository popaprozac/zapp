// The state: the open files, the one that shows, and what isn't saved yet.
// The tabs, the sidebar and the page all show it.
@thread(main);

import { target } from "std/target";
import { thread } from "std/thread";
import { delay } from "std/time";
import { Size } from "layout";
import { Signal } from "signals";
import { WebViewRef, animate, schedule, signal, watch } from "zapp";
import { Channel } from "zapp/bridge";
import { Toasts } from "zapp/components";
import { MessageOptions, OpenDialogOptions } from "zapp/dialog";
import { homeFolder, recentFiles } from "zapp/files";
import { MenuEntry } from "zapp/menu";
import { ShellError, reveal } from "zapp/shell";
import { WindowRef } from "zapp/window";
import { Change, Document } from "./document.zs";
import { Kind, Opened, Placed, Saved, folderOf, gone, isIn, moved, nameFrom, nameOf, pathIn, place, readFile, readPath, same, saveFile } from "./files.zs";
import { Find } from "./find.zs";
import { Folder } from "./folder.zs";
import { Jump } from "./jump.zs";
import { spring } from "./look.zs";
import { Done, Job, Left, Listed, Pass, Swap, changesOf, find, run, swapped } from "./replace.zs";
import { Unsaved, Wanted } from "./scan.zs";
import { Search } from "./search.zs";

// An open file, as the tabs and the sidebar show it.
export struct Tab {
  file: i32;         // its number, which is all the page knows it by
  path: String;
  name: String;
  folder: String;
  unsaved: boolean;
}

export struct Place {
  line: i32;
  column: i32;
  selected: String = "";   // the selected text, when it's short and in one line
}

// A file or a folder that got a new name.
export struct Move {
  from: String;
  to: String;
}

// What the page shows on one of its sides. File 0 is none. The name tells which
// language it's in, and `files` has all that are open there.
export struct PageSide {
  side: i32;
  file: i32;
  name: String;
  files: Array<PageFile>;
}

export struct PageFile {
  file: i32;
}

// The sides, and which one of them the commands are for.
export struct PageSides {
  sides: Array<PageSide>;
  active: i32;
}

// A command for the page, which has the text: see `orders` in web/app.ts.
export struct Order {
  name: String;
}

// Where the page goes in a file, once it shows that one: to a result of the
// search. `turn` tells two goes to the same place apart.
export struct Spot {
  file: i32;
  line: i32;        // from 1
  column: i32;      // from 0
  length: i32;      // of what to select there
  turn: i32;
}

// A file's text for the page, and how often Z has changed it by itself.
export struct FileText {
  text: String;
  turn: i32;
}

// What the user changed in the page. An edit from before Z's own last change
// has places in another text, so `turn` tells which text it was.
export struct Edit {
  file: i32;
  turn: i32;
  changes: Array<Change>;
}

// What another program changed in the file, or the replacing in the whole folder.
// The page then shows it.
export struct Rewrite {
  file: i32;
  turn: i32;
  changes: Array<Change>;
}

// The open files, for the next start. The last three are the second side's.
export struct Kept {
  files: Array<String> = Array<String>();
  shown: String = "";
  right: Array<String> = Array<String>();
  rightShown: String = "";
  onRight: boolean = false;   // the keyboard was there
}

class File {
  number: i32;
  path: String;
  read: boolean;      // one from last time is read once it shows; until then the next two are empty
  document: Document;
  saved: Array<u8>;   // what the file had when it was last read or saved
  unsaved: boolean;   // the document has something else
  turn: i32;
}

// An editor with its tabs. There are one or two, side by side, and a file can
// be on both.
export class Side {
  number: i32;                 // all the page knows it by
  tabs: Signal<Array<Tab>>;
  shown: Signal<i32>;
  seeks: Signal<boolean>;      // the tab that shows comes into view as this turns true
  files: Array<i32>;           // what the signals show, in the order of the tabs
  current: i32;

  static function create(number: i32, files: Array<i32>, current: i32): Side {
    return new Side({ number: number, tabs: signal(Array<Tab>()), shown: signal(current), seeks: signal(true), files: files, current: current });
  }

  // How many tabs are before the one that shows, and after it.
  function before(): usize {
    const shown = this.shown.get();
    const tabs = this.tabs.get();
    let index: usize = 0;
    while (index < tabs.length && tabs[index].file != shown) {
      index = index + 1;
    }
    return index;
  }

  function after(): usize {
    const tabs = this.tabs.get();
    const before = this.before();
    return before < tabs.length ? tabs.length - before - 1 : 0;
  }

  // A file's place, or how many there are if it isn't here.
  private function position(file: i32): usize {
    let index: usize = 0;
    while (index < this.files.length && this.files[index] != file) {
      index = index + 1;
    }
    return index;
  }

  function has(file: i32): boolean {
    return this.position(file) < this.files.length;
  }

  function add(file: i32): void {
    let side = this;
    if (!this.has(file)) side.files.push(file);
  }

  // The one beside it shows, if it did.
  function drop(file: i32): void {
    let side = this;
    const index = this.position(file);
    let kept = Array<i32>();
    for (const one of this.files) {
      if (one != file) kept.push(one);
    }
    side.files = kept;
    const left = this.files.length;
    if (file == this.current) side.current = left == 0 ? 0 : this.files[index < left ? index : left - 1];
  }

  // The tab so many places on, around the ends.
  function beside(by: i32): i32 {
    const count = i32(this.files.length);
    if (count == 0) return 0;
    return this.files[usize((i32(this.position(this.current)) + by + count) % count)];
  }

  // Its signals show what the fields have. `all` are the open files' tabs.
  function tell(in all: Array<Tab>): void {
    let tabs = Array<Tab>();
    for (const file of this.files) {
      for (const tab of all) {
        if (tab.file == file) tabs.push(copy tab);
      }
    }
    this.tabs.set(tabs);
    this.shown.set(this.current);
  }
}

// How a try at saving went.
enum Step {
  saved,
  stopped,
  again,
}

export class Editors {
  tabs: Signal<Array<Tab>>;          // of every open file, for the sidebar
  sides: Signal<Array<Side>>;        // from the left
  active: Signal<i32>;               // the side that has the keyboard, or had it last. What follows is about that one
  shown: Signal<i32>;                // 0 when nothing is open
  picked: Signal<Option<String>>;    // the sidebar's row
  drawn: Signal<i32>;                // the file the page shows by now; -1 until it has one from last time
  place: Signal<Place>;
  language: Signal<String>;          // the shown file's, as the page knows it
  divider: Signal<f64>;              // how much of the width the left side has, from 0 to 1
  dragging: Signal<boolean>;         // files are held over the window
  typing: Signal<boolean>;           // the page has the keyboard
  front: Signal<boolean>;
  asking: Signal<boolean>;           // a sheet waits for the user
  window: WindowRef;
  asks: @thread(main) async (options: MessageOptions) => Option<usize>;   // shows a sheet, and gives the place of the button that was pressed
  remember: @thread(main) (path: String) => void;   // a file that was opened or saved
  discard: @thread(main) (path: String) => void throws ShellError;   // moves a file or a folder to the Trash
  page: WebViewRef;
  toasts: Toasts;
  folder: Folder;
  finder: Find;
  search: Search;
  jump: Jump;
  moves: Array<Move>;            // what got a new name, in turn
  clicked: String;               // the file in the tree that was clicked just now, or ""
  spot: Signal<Spot>;
  orders: Channel<Order>;
  rewrites: Channel<Rewrite>;
  kept: Signal<Kept>;
  files: Array<File>;   // what the signals show, in the order they were opened
  row: Array<Side>;
  at: Side;             // the active one
  newest: i32;
  made: i32;            // how many sides there have been
  busy: boolean;        // see take()
  edits: i32;           // how many there have been: see lookSoon()

  // `root` and `opened` are the folder's, as Folder.create has them. `kept` may
  // have files from last time, and `divider` is where it was.
  static function create(window: WindowRef, asks: @thread(main) async (options: MessageOptions) => Option<usize>, remember: @thread(main) (path: String) => void, discard: @thread(main) (path: String) => void throws ShellError, root: Signal<String>, opened: Signal<Array<String>>, kept: Signal<Kept>, divider: Signal<f64>): Editors {
    const toasts = new Toasts();
    const folder = Folder.create(root, opened, move (problem: String): void => toasts.show(problem));
    const last = kept.peek();
    let files = Array<File>();
    const left = sideOf(1, last.files, last.shown, inout files);
    const right = sideOf(2, last.right, last.rightShown, inout files);
    const two = right.files.length > 0;
    const row = two ? Array<Side>(left, right) : Array<Side>(left);
    const at = two && last.onRight ? right : left;
    const current = at.current;
    const count = i32(files.length);
    const tabs = tabsOf(files);
    for (const side of row) {
      side.tell(tabs);
    }
    const editors = new Editors({
      tabs: signal(tabs), sides: signal(copy row, sameSides), active: signal(at.number), shown: signal(current), picked: signal(rowOf(current)), drawn: signal(current == 0 ? 0 : -1),
      place: signal(Place({ line: 1, column: 1 })), language: signal(""), divider: divider, dragging: signal(false),
      typing: signal(current != 0), front: signal(false), asking: signal(false),
      window: window, asks: asks, remember: remember, discard: discard, moves: Array<Move>(), clicked: "", page: new WebViewRef(), toasts: toasts, folder: folder,
      finder: Find.create(), search: Search.create(), jump: Jump.create(Size({ width: 1080, height: 720 })), spot: signal(Spot({ file: 0, line: 1, column: 0, length: 0, turn: 0 })),
      orders: new Channel<Order>(), rewrites: new Channel<Rewrite>(),
      kept: kept, files: files, row: row, at: at, newest: count, made: 2, busy: false, edits: 0,
    });
    if (count > 0) {
      const shown = two && last.onRight ? copy last.rightShown : copy last.shown;
      editors.folder.picked.set(Option.some(copy shown));
      for (const file of editors.files) {
        editors.jump.see(copy file.path);
      }
      editors.jump.see(copy shown);
      schedule(async move (): void => await editors.dropGone());
    }
    watch(move () => editors.picked.get(), move (before, now): void => editors.follow(copy now ?? ""));
    watch(move () => editors.folder.naming.typing.get(), move (before, now): void => {
      if (before && !now) editors.takeName(true);
    });
    watch(move () => editors.search.wanted(), move (before, now): void => editors.look(now));
    watch(move () => editors.search.shown.get(), move (before, now): void => editors.lookAgain());
    watch(move () => editors.search.replacement.get(), move (before, now): void => editors.search.forget());
    watch(move () => editors.jump.text.get(), move (before, now): void => editors.jump.look(now, false));
    // It closes when something else gets the keyboard, as by a click on a tab.
    watch(move () => editors.elsewhere(), move (before, now): void => {
      if (now && !before) editors.jump.leave();
    });
    watch(move () => editors.folder.root.get(), move (before, now): void => {
      editors.search.text.set("");
      editors.search.leave();
    });
    // Another program may have written a file while its window was in front.
    watch(move () => editors.front.get(), move (before, now): void => {
      if (!now || before) return;
      editors.folder.reread();
      editors.lookAgain();
      schedule(async move (): void => await editors.reread());
    });
    return editors;
  }

  // The tab that shows, or none.
  function tab(): Option<Tab> {
    const shown = this.shown.get();
    const tabs = this.tabs.get();
    for (const tab of tabs) {
      if (tab.file == shown) return Option.some(copy tab);
    }
    return Option<Tab>.none;
  }

  function isUnsaved(in path: String): boolean {
    const tabs = this.tabs.get();
    for (const tab of tabs) {
      if (tab.path == path) return tab.unsaved;
    }
    return false;
  }

  function name(): String {
    return match (this.tab()) {
      some(tab) => copy tab.name;
      none => "";
    };
  }

  function pageSides(): PageSides {
    let all = Array<PageSide>();
    const sides = this.sides.get();
    for (const side of sides) {
      const shown = side.shown.get();
      const tabs = side.tabs.get();
      let page = PageSide({ side: side.number, file: shown, name: "", files: Array<PageFile>() });
      for (const tab of tabs) {
        if (tab.file == shown) page.name = copy tab.name;
        page.files.push(PageFile({ file: tab.file }));
      }
      all.push(page);
    }
    return PageSides({ sides: all, active: this.active.get() });
  }

  // Whether a menu's command can run on a file: one is open, and no sheet
  // waits for an answer.
  function ready(): boolean {
    return this.shown.get() != 0 && !this.asking.get();
  }

  function canFind(): boolean {
    return this.ready() && this.finder.text.get() != "";
  }

  function order(name: String): void {
    this.orders.post(Order({ name: name }));
  }

  // Opens the find bar, with what's selected to look for.
  function startFind(replacing: boolean): void {
    const { selected } = this.place.get();
    this.finder.start(selected, replacing);
  }

  function stopFind(): void {
    this.finder.close();
    this.typing.set(true);
  }

  // Shows the sidebar's search, with what's selected to look for.
  function startSearch(replacing: boolean): void {
    const { selected } = this.place.get();
    this.folder.focused.set(false);
    this.search.start(selected, replacing);
  }

  // The tree comes back, and the text has the keyboard.
  function stopSearch(): void {
    this.search.leave();
    this.toText();
  }

  // Puts the keyboard in the text.
  function toText(): void {
    this.typing.set(this.at.current != 0);
  }

  // The sidebar's buttons. The tree gets the keyboard if the search had it.
  function showFiles(): void {
    if (this.search.typing.get() || this.search.writing.get() || this.search.focused.get()) this.folder.focused.set(true);
    this.search.leave();
  }

  function showSearch(): void {
    this.folder.focused.set(false);
    this.search.start("", false);
  }

  // What the list can run.
  function takeCommands(commands: Array<MenuEntry>): void {
    let jump = this.jump;
    jump.commands = commands;
  }

  // Opens the list to go to a file or run a command, or closes it.
  function startJump(): void {
    if (this.jump.open.get()) {
      this.stopJump();
      return;
    }
    const shown = match (this.find(this.at.current)) {
      some(file) => copy file.path;
      none => "";
    };
    this.jump.start(copy this.folder.at, shown, recentFiles());
  }

  function stopJump(): void {
    this.jump.leave();
    this.toText();
  }

  // Opens a row's file, or runs its command.
  function takeJump(key: String): void {
    match (this.jump.choice(key)) {
      some(choice) => {
        this.stopJump();
        if (choice.path != "") {
          this.open(Array<String>(copy choice.path));
          return;
        }
        const run = this.jump.commands[choice.command].onSelect;
        // Once the text has the keyboard, or it would take it from the find bar.
        schedule(async move (): void => {
          await delay(1);
          run();
        });
      }
      none => {}
    }
  }

  // Whether the keyboard is in one of the window's other parts, or a sheet.
  private function elsewhere(): boolean {
    return this.asking.get() || this.typing.get() || this.finder.typing.get() || this.search.typing.get() || this.search.writing.get() || this.search.focused.get() || this.folder.focused.get() || this.folder.naming.typing.get();
  }

  // Looks in the folder's files, and in place of those that aren't saved in
  // the text they have here.
  private function look(wanted: Wanted): void {
    let unsaved = Array<Unsaved>();
    for (const file of this.files) {
      if (file.unsaved) unsaved.push(Unsaved({ path: copy file.path, bytes: file.document.contents() }));
    }
    this.search.run(copy this.folder.at, wanted, unsaved);
  }

  // While the search doesn't show, it waits until it does.
  private function lookAgain(): void {
    const wanted = this.search.wanted();
    if (this.search.shown.get() && wanted.text != "") this.look(wanted);
  }

  // Once the user pauses: the results' places are in the text from before.
  private function lookSoon(): void {
    if (!this.search.shown.peek() || this.search.text.peek() == "") return;
    let editors = this;
    editors.edits = editors.edits + 1;
    const edit = editors.edits;
    schedule(async move (): void => {
      await delay(300);
      if (editors.edits == edit) editors.lookAgain();
    });
  }

  // Replaces all that's listed in the results.
  function replaceAll(): void {
    if (!this.search.canReplace()) return;
    const editors = this;
    const job = this.search.job();
    this.search.busy.set(true);
    schedule(async move (): void => await editors.rework(copy job, false));
  }

  function undoReplace(): void {
    if (this.search.said.peek() == "" || this.search.busy.peek()) return;
    const editors = this;
    const job = this.search.takeUndo();
    this.search.busy.set(true);
    schedule(async move (): void => await editors.rework(copy job, true));
  }

  // Replaces in files, or puts them back. One with unsaved changes gets it in its
  // text here and stays unsaved, and all others get it on the disk.
  private async function rework(job: Job, undo: boolean): void {
    const editors = this;
    const search = this.search;
    const swap = copy job.swap;
    schedule(async move (): void => {
      await delay(200);
      if (search.busy.peek()) search.slow.set(undo ? "Putting back…" : "Replacing…");
    });
    await this.settle();
    await this.take();
    let pass = Pass();
    let onDisk = Job({ swap: copy swap });
    for (const listed of job.files) {
      match (this.unsavedAt(listed.path)) {
        some(file) => this.replaceHere(file, listed, swap, inout pass);
        none => onDisk.files.push(copy listed);
      }
    }
    for (const done of job.undo) {
      match (this.unsavedAt(done.path)) {
        some(file) => this.putBackHere(file, done, swap, inout pass);
        none => onDisk.undo.push(copy done);
      }
    }
    const worker = thread.spawn(async move (): Pass => await run(onDisk));
    const { done, left } = await worker;
    for (const each of done) {
      pass.done.push(copy each);
      match (this.find(this.numberAt(each.path))) {
        some(file) => await this.follows(file, each, swap, undo);
        none => {}
      }
    }
    for (const each of left) {
      pass.left.push(copy each);
    }
    editors.busy = false;
    search.busy.set(false);
    search.slow.set("");
    this.sayLeft(pass.left);
    if (!undo) search.replaced(copy pass.done, swap);
    this.lookAgain();
  }

  private function unsavedAt(in path: String): Option<File> {
    return match (this.find(this.numberAt(path))) {
      some(file) => file.unsaved ? Option.some(file) : Option<File>.none;
      none => Option<File>.none;
    };
  }

  private function replaceHere(file: File, in listed: Listed, in swap: Swap, inout pass: Pass): void {
    const now = file.document.contents();
    match (find(now, listed, swap.wanted)) {
      some(done) => {
        this.rewriteAt(file, done, swap, false);
        this.mark(file);
        pass.done.push(done);
      }
      none => pass.left.push(Left({ path: copy listed.path }));
    }
  }

  private function putBackHere(file: File, in done: Done, in swap: Swap, inout pass: Pass): void {
    const after = swapped(done, swap);
    if (!file.document.matches(after)) {
      pass.left.push(Left({ path: copy done.path }));
      return;
    }
    this.rewriteAt(file, done, swap, true);
    this.mark(file);
    pass.done.push(copy done);
  }

  // An open file has on the disk what the replacing or its undo wrote.
  private async function follows(file: File, in done: Done, in swap: Swap, undo: boolean): void {
    if (!file.read) return;
    const before = undo ? swapped(done, swap) : copy done.before;
    if (file.unsaved || !file.document.matches(before)) {
      await this.rereadFile(file);
      return;
    }
    this.rewriteAt(file, done, swap, undo);
    file.saved = file.document.contents();
    this.mark(file);
  }

  // Each match is a change of its own, so the cursor between two of them stays.
  private function rewriteAt(file: File, in done: Done, in swap: Swap, undo: boolean): void {
    let open = file;
    const changes = changesOf(done, swap, open.document.returns, undo);
    if (!open.document.change(changes)) return;
    open.turn = open.turn + 1;
    this.rewrites.post(Rewrite({ file: open.number, turn: open.turn, changes: changes }));
  }

  private function sayLeft(in left: Array<Left>): void {
    let changed = Array<String>();
    let failed = Array<String>();
    let problem = "";
    for (const each of left) {
      if (each.problem == "") {
        changed.push(nameOf(each.path));
        continue;
      }
      failed.push(nameOf(each.path));
      problem = copy each.problem;
    }
    if (changed.length > 0) this.toasts.show(`${namesOf(changed)} changed since and stayed as ${changed.length == 1 ? "it is" : "they are"}`);
    if (failed.length > 0) this.toasts.show(`${namesOf(failed)} can't be changed: ${problem}`);
  }

  // A click on a row of the results, or Return: a file opens or closes there,
  // and a match shows in its file.
  function openResult(key: String): void {
    match (this.search.result(key)) {
      some(result) => {
        if (result.count > 0) {
          this.search.toggle(key);
          return;
        }
        this.search.picked.set(Option.some(key));
        const editors = this;
        const { path, line, column, length } = move result;
        schedule(async move (): void => {
          await editors.openOne(copy path, false);
          editors.goTo(copy path, line, column, length);
        });
      }
      none => {}
    }
  }

  private function goTo(path: String, line: i32, column: i32, length: i32): void {
    const file = this.numberAt(path);
    if (file == 0) return;   // it couldn't be opened
    this.spot.update(move (in before: Spot): Spot => Spot({ file: file, line: line, column: column, length: length, turn: before.turn + 1 }));
  }

  function choose(): void {
    const editors = this;
    schedule(async move (): void => {
      editors.asking.set(true);
      const options = OpenDialogOptions({ title: "Open files" });
      const answer = await editors.window.openFiles(in options);
      editors.asking.set(false);
      match (answer) {
        some(paths) => await editors.openAll(paths);
        none => {}
      }
    });
  }

  function chooseFolder(): void {
    const editors = this;
    schedule(async move (): void => {
      editors.asking.set(true);
      const options = OpenDialogOptions({ title: "Open a folder" });
      const answer = await editors.window.openDirectory(in options);
      editors.asking.set(false);
      match (answer) {
        some(path) => editors.folder.start(path);
        none => {}
      }
    });
  }

  // A click on a row of the folder's tree. A file shows, and the keyboard is in
  // the tree, as F2 and the Trash are for the row. A double click is as Return.
  // shortcut: half a second, not the system's own setting; that once a Pressable hears double clicks.
  function clickRow(path: String): void {
    if (this.folder.has(path) || path == this.clicked) {
      this.openRow(path);
      return;
    }
    this.takeName(true);
    this.folder.pick(copy path);
    let editors = this;
    editors.clicked = copy path;
    const own = copy path;
    schedule(async move (): void => await editors.openOne(copy path, true));
    schedule(async move (): void => {
      await delay(500);
      let late = editors;
      if (late.clicked == own) late.clicked = "";
    });
  }

  // Return on a row of the tree: a folder opens or closes, and a file shows with
  // the keyboard in its text.
  function openRow(path: String): void {
    this.takeName(true);   // the click leaves the keyboard in the name field
    if (this.folder.has(path)) this.folder.toggle(path);
    else this.open(Array<String>(path));
  }

  // What the menus' Rename and Move to Trash are for: the tree's row while the
  // tree has the keyboard, or else the file that shows. "" when that isn't in
  // the folder.
  function chosen(): String {
    const root = this.folder.root.get();
    const path = this.folder.focused.get() ? this.folder.picked.get() ?? "" : match (this.tab()) {
      some(tab) => copy tab.path;
      none => "";
    };
    return this.folder.holds(path) && !path.endsWith("/") ? path : "";   // not a row that waits for its name
  }

  function canName(): boolean {
    return this.folder.root.get() != "" && !this.asking.get();
  }

  // Puts the name field in the tree: see Folder.startNaming.
  function startNaming(kind: Kind, at: String): void {
    this.takeName(true);
    this.showFiles();
    this.folder.startNaming(kind, at);
  }

  // Escape in the name field.
  function dropName(): void {
    this.folder.stopNaming();
    this.folder.focused.set(true);
  }

  // Return in the name field. Or the keyboard `left` it, and then a name that
  // can't be used is dropped, and the keyboard stays where it went.
  function takeName(left: boolean): void {
    const folder = this.folder;
    let naming = folder.naming;
    if (naming.at == "" || naming.busy) return;
    const typed = naming.name.peek();
    const name = nameFrom(typed);
    const problem = folder.problemWith(typed, true);
    if (!left && problem != "") {
      naming.say(problem);
      return;
    }
    const kind = naming.kind;
    const around = copy naming.folder;
    const before = copy naming.before;
    const dropped = name == before || problem != "";
    if (left) folder.stopNaming();
    else if (dropped) this.dropName();
    if (dropped) return;
    naming.busy = !left;
    const editors = this;
    schedule(async move (): void => await editors.useName(kind, copy around, copy before, copy name, left));
  }

  private async function useName(kind: Kind, around: String, before: String, name: String, left: boolean): void {
    await this.take();
    const editors = this;
    const folder = this.folder;
    const where = copy around;
    const old = copy before;
    const wanted = copy name;
    const worker = thread.spawn(move (): Placed throws String => { return try place(kind, where, old, wanted); });
    let made = "";
    match (attempt await worker) {
      success(placed) => {
        const { path, inside } = move placed;
        if (kind == Kind.rename) this.moveFiles(pathIn(around, before), copy path);
        folder.take(around, inside);
        if (!left) folder.stopNaming();
        made = path;
      }
      failure(problem) => {
        if (left) {
          this.toasts.show(`“${kind == Kind.rename ? before : name}” can't be ${kind == Kind.rename ? "renamed" : "made"}: ${problem}`);
        } else {
          let naming = folder.naming;
          naming.busy = false;
          naming.say(problem);
        }
      }
    }
    editors.busy = false;
    if (made == "" || left) return;
    if (kind == Kind.file) {
      await this.openOne(made, false);
      return;
    }
    folder.show(copy made);
    if (kind == Kind.folder) folder.toggle(made);
    folder.focused.set(true);
  }

  // Where a path is after the moves since there were so many. What's clicked in a
  // folder whose name is being typed has another path by the time it's its turn.
  private function followed(in path: String, moves: usize): String {
    let now = copy path;
    let at = moves;
    while (at < this.moves.length) {
      now = moved(now, this.moves[at].from, this.moves[at].to);
      at = at + 1;
    }
    return now;
  }

  // What was at `from` is at `to`. Its open files stay open, with their text.
  private function moveFiles(from: String, to: String): void {
    let editors = this;
    editors.moves.push(Move({ from: copy from, to: copy to }));
    for (const file of this.files) {
      if (!isIn(file.path, from)) continue;
      let open = file;
      open.path = moved(file.path, from, to);
      if (file.path == to) this.remember(copy to);
    }
    this.jump.follow(copy from, to);
    this.folder.move(from, to);
    this.tell();
    this.lookAgain();
  }

  function discardAt(path: String): void {
    const editors = this;
    const inTree = this.folder.focused.peek();
    this.takeName(true);
    schedule(async move (): void => await editors.discardOne(copy path, inTree));
  }

  // Moves it to the Trash, and closes the files in it. The keyboard stays in
  // the tree if it was there.
  private async function discardOne(asked: String, inTree: boolean): void {
    const moves = this.moves.length;
    await this.settle();
    const path = this.followed(asked, moves);
    let unsaved = Array<i32>();
    for (const file of this.files) {
      if (file.unsaved && isIn(file.path, path)) unsaved.push(file.number);
    }
    if (!await this.mayLoseAll(unsaved)) return;
    await this.take();
    const editors = this;
    const discard = this.discard;
    match (attempt discard(copy path)) {
      success => {
        let open = Array<i32>();
        for (const file of this.files) {
          if (isIn(file.path, path)) open.push(file.number);
        }
        for (const number of open) {
          this.remove(number);
        }
        this.jump.follow(copy path, "");
        this.folder.forget(copy path);
        if (inTree) {
          this.typing.set(false);
          this.folder.focused.set(true);
        } else {
          this.folder.show(this.pathOf(this.at.current));
        }
        this.toasts.show(`“${nameOf(path)}” is in the ${trashName()}`);
        this.lookAgain();
      }
      failure(problem) => {
        this.toasts.show(copy problem.message);
        this.folder.reread();
      }
    }
    editors.busy = false;
  }

  // Files, or a folder for the sidebar.
  function open(paths: Array<String>): void {
    const editors = this;
    schedule(async move (): void => await editors.openAll(copy paths));
  }

  // The last of them shows.
  async function openAll(paths: Array<String>): void {
    for (const path of paths) {
      await this.openOne(copy path, false);
    }
  }

  // `stays` leaves the keyboard where it is.
  private async function openOne(asked: String, stays: boolean): void {
    const moves = this.moves.length;
    await this.take();
    const path = this.followed(asked, moves);
    const editors = this;
    const known = this.numberAt(path);
    if (known != 0) {
      this.show(known);
      if (!stays) this.toText();
      editors.busy = false;
      return;
    }
    const wanted = copy path;
    const worker = thread.spawn(move (): Opened throws String => { return try readPath(wanted); });
    match (attempt await worker) {
      success(found) => {
        const { folder, bytes } = move found;
        if (folder) {
          this.folder.start(path);
        } else {
          this.add(path, bytes);
          if (!stays) this.toText();
        }
      }
      failure(problem) => this.toasts.show(`${nameOf(path)} can't be opened: ${problem}`);
    }
    editors.busy = false;
  }

  private function add(path: String, bytes: Array<u8>): void {
    let editors = this;
    editors.newest = editors.newest + 1;
    const document = Document.open(bytes);
    editors.files.push(new File({ number: editors.newest, path: copy path, read: true, document: document, saved: bytes, unsaved: false, turn: 0 }));
    this.show(editors.newest);
    this.remember(path);
  }

  // Shows an open file on the active side, and gives its text the keyboard.
  function press(file: i32): void {
    this.show(file);
    this.toText();
  }

  private function show(file: i32): void {
    let side = this.at;
    if (file != 0) side.add(file);
    if (file == side.current) this.seek(side);
    side.current = file;
    this.tell();
    this.folder.show(match (this.find(file)) {
      some(found) => copy found.path;
      none => "";
    });
  }

  // Brings the tab that already shows back, where the user scrolled away from it.
  private function seek(side: Side): void {
    side.seeks.set(false);
    schedule(async move (): void => {
      await delay(10);   // it only comes into view as this turns true
      animate(() => side.seeks.set(true), spring());
    });
  }

  // The same on a side, which is the active one then.
  function pressOn(side: Side, file: i32): void {
    const editors = this;
    editors.at = side;
    this.press(file);
  }

  // The user went to the page's other editor.
  function goToSide(number: i32): void {
    for (const side of this.row) {
      if (side.number == number && number != this.at.number) {
        this.pressOn(side, side.current);
        return;
      }
    }
  }

  function otherSide(): void {
    for (const side of this.row) {
      if (side.number != this.at.number) {
        this.pressOn(side, side.current);
        return;
      }
    }
  }

  // The next tab, or the one before for -1, around the ends.
  function step(by: i32): void {
    const next = this.at.beside(by);
    if (next != 0) this.press(next);
  }

  // A second side with the file that shows, or back to one that has all the tabs.
  function toggleSides(): void {
    const editors = this;
    const file = this.at.current;
    if (this.row.length == 1) {
      if (file != 0) this.pressOn(this.beside(this.at), file);
      return;
    }
    const left = this.row[0];
    for (const other of this.row[1].files) {
      left.add(other);
    }
    editors.row = Array<Side>(left);
    this.pressOn(left, file);
  }

  // The side beside this one, which opens on its right if there's none.
  private function beside(side: Side): Side {
    for (const other of this.row) {
      if (other.number != side.number) return other;
    }
    let editors = this;
    editors.made = editors.made + 1;
    const made = Side.create(editors.made, Array<i32>(), 0);
    editors.row.push(made);
    return made;
  }

  // Whether a tab can go to the other side. A side's last one can't make a second side.
  function canMove(side: Side): boolean {
    const sides = this.sides.get();
    const tabs = side.tabs.get();
    return sides.length > 1 || tabs.length > 1;
  }

  function move(side: Side, file: i32): void {
    const next = this.beside(side);
    side.drop(file);
    next.add(file);
    this.tidy();
    this.pressOn(next, file);
  }

  // A side without tabs goes, but for the only one.
  private function tidy(): void {
    const editors = this;
    if (this.row.length < 2) return;
    const left = this.row[0];
    const right = this.row[1];
    if (left.files.length > 0 && right.files.length > 0) return;
    const stays = left.files.length == 0 && right.files.length > 0 ? right : left;
    editors.row = Array<Side>(stays);
    editors.at = stays;
  }

  // The signals show what the fields have.
  private function tell(): void {
    const editors = this;
    const tabs = tabsOf(this.files);
    const at = this.at;
    const row = copy this.row;
    if (at.current != 0) this.jump.see(this.pathOf(at.current));
    editors.kept.set(this.toKeep());
    animate(() => {
      editors.tabs.set(copy tabs);
      for (const side of row) {
        side.tell(tabs);
      }
      editors.sides.set(copy row);
      editors.active.set(at.number);
      editors.shown.set(at.current);
      editors.picked.set(rowOf(at.current));
    }, spring());
  }

  private function toKeep(): Kept {
    const left = this.row[0];
    let kept = Kept({ files: this.pathsOf(left), shown: this.pathOf(left.current) });
    if (this.row.length < 2) return kept;
    const right = this.row[1];
    kept.right = this.pathsOf(right);
    kept.rightShown = this.pathOf(right.current);
    kept.onRight = right.number == this.at.number;
    return kept;
  }

  private function pathsOf(side: Side): Array<String> {
    let paths = Array<String>();
    for (const file of side.files) {
      paths.push(this.pathOf(file));
    }
    return paths;
  }

  private function pathOf(number: i32): String {
    return match (this.find(number)) {
      some(file) => copy file.path;
      none => "";
    };
  }

  // Only this shows what the sidebar picked. What else shows a file sets
  // `picked` itself, so by then this has nothing to do.
  private function follow(row: String): void {
    const current = this.at.current;
    if (row == `${current}` || current == 0) return;
    const editors = this;
    for (const file of this.files) {
      if (`${file.number}` == row) {
        editors.press(file.number);
        return;
      }
    }
    this.picked.set(Option.some(`${current}`));   // a click beside the rows
  }

  private function find(number: i32): Option<File> {
    for (const file of this.files) {
      if (file.number == number) return Option.some(file);
    }
    return Option<File>.none;
  }

  private function numberAt(in path: String): i32 {
    for (const file of this.files) {
      if (file.path == path) return file.number;
    }
    return 0;
  }

  // Closes the files from last time that are gone.
  private async function dropGone(): void {
    let paths = Array<String>();
    for (const file of this.files) {
      paths.push(copy file.path);
    }
    const worker = thread.spawn(move (): Array<String> => gone(paths));
    const all = await worker;
    for (const path of all) {
      match (this.find(this.numberAt(path))) {
        some(file) => {
          if (!file.read) this.remove(file.number);
        }
        none => {}
      }
    }
  }

  // Reads a file from last time, before the page gets its text. It doesn't
  // take(), as a page that goes away would stop it and never give up its turn.
  async function load(number: i32): void {
    match (this.find(number)) {
      some(file) => {
        if (!file.read) await this.loadFile(file);
      }
      none => {}
    }
  }

  private async function loadFile(file: File): void {
    let late = file;
    const path = copy file.path;
    const wanted = copy path;
    const worker = thread.spawn(move (): Array<u8> throws String => { return try readFile(path); });
    const answer = attempt await worker;
    if (late.read || this.numberAt(late.path) != late.number) return;   // read or closed since
    if (late.path != wanted) {   // renamed since
      await this.loadFile(late);
      return;
    }
    match (answer) {
      success(bytes) => {
        late.document = Document.open(bytes);
        late.saved = bytes;
        late.read = true;
      }
      failure(problem) => {
        this.toasts.show(`${nameOf(late.path)} can't be opened: ${problem}`);
        this.remove(late.number);
      }
    }
  }

  // For the page.
  function text(number: i32): FileText {
    return match (this.find(number)) {
      some(file) => FileText({ text: file.document.text(), turn: file.turn });
      none => FileText({ text: "", turn: 0 });
    };
  }

  // Whether it fits the text here. If not, the page asks for all of it again.
  function edit(in edit: Edit): boolean {
    match (this.find(edit.file)) {
      some(found) => {
        let file = found;
        if (edit.turn != file.turn) return false;
        if (!file.document.change(edit.changes)) {
          file.turn = file.turn + 1;   // so those already on their way are refused too
          return false;
        }
        this.mark(file);
        this.lookSoon();
        return true;
      }
      none => return true;   // it's closed
    }
  }

  // Back to what's saved, as by an undo, is saved too.
  private function mark(file: File): void {
    const unsaved = !file.document.matches(file.saved);
    if (unsaved == file.unsaved) return;
    file.unsaved = unsaved;
    this.tell();
  }

  // Waits for its turn with the files; `busy = false` gives it up. Without
  // turns, two saves of a file would take each other for another program.
  private async function take(): void {
    const editors = this;
    while (editors.busy) {
      await delay(10);
    }
    editors.busy = true;
  }

  // The page's edits come in order, so they're all here once it answers. It
  // fails when the page is gone, and then there's nothing to wait for.
  private async function settle(): void {
    const answer = attempt await this.page.evaluate("return 0");
  }

  function save(): void {
    const editors = this;
    const number = this.at.current;
    schedule(async move (): void => {
      const saved = await editors.saveFile(number);
    });
  }

  // Whether the file has the text now.
  async function saveFile(number: i32): boolean {
    await this.settle();
    await this.take();
    const editors = this;
    let saved = false;
    match (this.find(number)) {
      some(file) => saved = !file.read || await this.write(file);   // one that isn't read has nothing to save
      none => {}
    }
    editors.busy = false;
    return saved;
  }

  private async function write(file: File): boolean {
    let step = Step.again;
    while (step == Step.again) {
      step = await this.tryWrite(file);
    }
    return step == Step.saved;
  }

  private async function tryWrite(file: File): Step {
    const path = copy file.path;
    const before = copy file.saved;
    const text = file.document.contents();
    const written = copy text;
    const worker = thread.spawn(move (): Saved throws String => { return try saveFile(path, before, text); });
    match (attempt await worker) {
      success(saved) => return await this.took(file, written, saved);
      failure(problem) => {
        const pressed = await this.ask(MessageOptions({ message: `“${nameOf(file.path)}” can't be saved`, detail: problem, critical: true }));
        return Step.stopped;
      }
    }
  }

  private async function took(file: File, written: Array<u8>, saved: Saved): Step {
    const { done, now } = move saved;
    if (!done) return await this.settleWith(file, now);
    file.saved = written;
    this.mark(file);
    this.lookAgain();
    this.remember(copy file.path);
    return Step.saved;
  }

  // The file has something the user hasn't seen.
  private async function settleWith(file: File, now: Array<u8>): Step {
    const pressed = await this.ask(MessageOptions({
      message: `Another program changed “${nameOf(file.path)}”`,
      detail: "Keep yours to save over its changes, or load theirs and lose the ones you haven't saved.",
      buttons: Array<String>("Keep Mine", "Load Theirs", "Cancel"),
    }));
    if (pressed > 1) return Step.stopped;
    if (pressed == 1) {
      this.rewrite(file, now);
      return Step.saved;
    }
    file.saved = now;   // so the next try saves over it
    return Step.again;
  }

  // The button's place, or 9 when the sheet ended another way.
  private async function ask(options: MessageOptions): usize {
    this.asking.set(true);
    const pressed = await this.asks(options);
    this.asking.set(false);
    return pressed ?? 9;
  }

  private function rewrite(file: File, now: Array<u8>): void {
    const next = Document.open(now);
    const change = file.document.changeTo(next);
    file.document = next;
    file.saved = now;
    file.turn = file.turn + 1;
    this.rewrites.post(Rewrite({ file: file.number, turn: file.turn, changes: Array<Change>(change) }));
    this.mark(file);
  }

  // Loads what other programs wrote. A file with unsaved changes waits for
  // its save, which asks; one that's gone or can't be read stays as it is.
  private async function reread(): void {
    await this.settle();
    await this.take();
    const editors = this;
    const files = copy this.files;
    for (const file of files) {
      if (file.read) await this.rereadFile(file);
    }
    editors.busy = false;
  }

  private async function rereadFile(file: File): void {
    const path = copy file.path;
    const worker = thread.spawn(move (): Array<u8> throws String => { return try readFile(path); });
    match (attempt await worker) {
      success(now) => {
        if (!file.unsaved && !same(now, file.saved)) this.rewrite(file, now);
      }
      failure(_) => {}
    }
  }

  function reveal(number: i32): void {
    match (this.find(number)) {
      some(file) => this.revealAt(file.path);
      none => {}
    }
  }

  function revealAt(in path: String): void {
    const shown = attempt reveal(path);
  }

  function close(number: i32): void {
    const editors = this;
    schedule(async move (): void => await editors.closeFile(number));
  }

  // A tab's Close. A file that's on the other side too stays open there.
  function closeTab(side: Side, file: i32): void {
    for (const other of this.row) {
      if (other.number != side.number && other.has(file)) {
        this.drop(Array<Side>(side), file);
        return;
      }
    }
    this.close(file);
  }

  function closeCurrent(): void {
    if (this.at.current == 0) this.window.close();
    else this.closeTab(this.at, this.at.current);
  }

  async function closeFile(number: i32): void {
    await this.settle();
    if (await this.mayLose(number)) this.remove(number);
  }

  // Whether a file's changes are saved, or the user gives them up.
  private async function mayLose(number: i32): boolean {
    const name = this.unsavedName(number);
    if (name == "") return true;
    this.bring(number);
    const pressed = await this.askToSave(`Save the changes to “${name}”?`, "Save");
    if (pressed != 0) return pressed == 1;
    return await this.saveFile(number);
  }

  // Save, Don't Save or Cancel.
  private async function askToSave(message: String, save: String): usize {
    return await this.ask(MessageOptions({
      message: message, detail: "They're lost if you don't.", buttons: Array<String>(save, "Don't Save", "Cancel"),
    }));
  }

  // Its name, or "" when it has nothing to save.
  private function unsavedName(number: i32): String {
    return match (this.find(number)) {
      some(file) => file.unsaved ? nameOf(file.path) : "";
      none => "";
    };
  }

  // Shows a file where it's open.
  private function bring(number: i32): void {
    let side = this.at;
    for (const other of this.row) {
      if (!side.has(number)) side = other;
    }
    this.pressOn(side, number);
  }

  private function remove(number: i32): void {
    const editors = this;
    let kept = Array<File>();
    for (const file of this.files) {
      if (file.number != number) kept.push(file);
    }
    editors.files = kept;
    this.drop(copy this.row, number);
  }

  // Takes a file's tab from sides. The keyboard only moves if what it was in goes.
  private function drop(sides: Array<Side>, file: i32): void {
    const before = this.at;
    const shown = before.current;
    for (const side of sides) {
      side.drop(file);
    }
    this.tidy();
    const { number, current } = this.at;
    if (number == before.number && current == shown) this.tell();
    else this.press(current);
  }

  // Whether the window may close: with every change saved, or given up.
  async function mayClose(): boolean {
    await this.settle();
    return await this.mayLoseAll(this.unsavedFiles());
  }

  private async function mayLoseAll(unsaved: Array<i32>): boolean {
    if (unsaved.length == 0) return true;
    if (unsaved.length == 1) return await this.mayLose(unsaved[0]);
    const pressed = await this.askToSave(`Save the changes to ${unsaved.length} files?`, "Save All");
    if (pressed != 0) return pressed == 1;
    let saved = true;
    for (const number of unsaved) {
      if (saved) saved = await this.saveFile(number);
    }
    return saved;
  }

  private function unsavedFiles(): Array<i32> {
    let all = Array<i32>();
    for (const file of this.files) {
      if (file.unsaved) all.push(file.number);
    }
    return all;
  }
}

export function trashName(): String {
  return target.windows ? "Recycle Bin" : "Trash";
}

// Two of the names, and how many more there are.
function namesOf(in names: Array<String>): String {
  if (names.length == 1) return `“${names[0]}”`;
  if (names.length == 2) return `“${names[0]}” and “${names[1]}”`;
  return `“${names[0]}”, “${names[1]}” and ${names.length - 2} more`;
}

// A side as it was last time. Its files that aren't open yet join them.
@thread(main)
function sideOf(number: i32, in paths: Array<String>, in shown: String, inout files: Array<File>): Side {
  let numbers = Array<i32>();
  let current: i32 = 0;
  for (const path of paths) {
    let file: i32 = 0;
    for (const known of files) {
      if (known.path == path) file = known.number;
    }
    if (file == 0) {
      file = i32(files.length) + 1;
      files.push(new File({ number: file, path: copy path, read: false, document: Document.open(Array<u8>()), saved: Array<u8>(), unsaved: false, turn: 0 }));
    }
    numbers.push(file);
    if (current == 0 || path == shown) current = file;
  }
  return Side.create(number, numbers, current);
}

// Whether there are as many, and the same ones.
@thread(main)
function sameSides(in before: Array<Side>, in now: Array<Side>): boolean {
  if (before.length != now.length) return false;
  let index: usize = 0;
  while (index < now.length) {
    if (before[index].number != now[index].number) return false;
    index = index + 1;
  }
  return true;
}

@thread(main)
function tabsOf(in files: Array<File>): Array<Tab> {
  const home = homeFolder();
  let tabs = Array<Tab>();
  for (const file of files) {
    tabs.push(Tab({ file: file.number, path: copy file.path, name: nameOf(file.path), folder: folderOf(file.path, home), unsaved: file.unsaved }));
  }
  return tabs;
}

// The sidebar's row of a file.
function rowOf(file: i32): Option<String> {
  return file == 0 ? Option<String>.none : Option.some(`${file}`);
}
