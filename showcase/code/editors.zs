// The state: the open files, the one that shows, and what isn't saved yet.
// The tabs, the sidebar and the page all show it.
@thread(main);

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
import { reveal } from "zapp/shell";
import { WindowRef } from "zapp/window";
import { Change, Document } from "./document.zs";
import { Opened, Saved, folderOf, gone, nameOf, readFile, readPath, same, saveFile } from "./files.zs";
import { Find } from "./find.zs";
import { Folder } from "./folder.zs";
import { Jump } from "./jump.zs";
import { spring } from "./look.zs";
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

// What the page shows. File 0 is none. The name tells which language it's in.
export struct ShownFile {
  file: i32;
  name: String;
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

// What another program changed in the file, which the page then shows.
export struct Rewrite {
  file: i32;
  turn: i32;
  change: Change;
}

export struct Closed {
  file: i32;
}

// The open files, for the next start.
export struct Kept {
  files: Array<String> = Array<String>();
  shown: String = "";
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

// How a try at saving went.
enum Step {
  saved,
  stopped,
  again,
}

export class Editors {
  tabs: Signal<Array<Tab>>;
  shown: Signal<i32>;                // 0 when nothing is open
  picked: Signal<Option<String>>;    // the sidebar's row
  drawn: Signal<i32>;                // the file the page shows by now; -1 until it has one from last time
  place: Signal<Place>;
  language: Signal<String>;          // the shown file's, as the page knows it
  scrolled: Signal<boolean>;         // there is text above what the page shows
  dragging: Signal<boolean>;         // files are held over the window
  typing: Signal<boolean>;           // the page has the keyboard
  front: Signal<boolean>;
  asking: Signal<boolean>;           // a sheet waits for the user
  window: WindowRef;
  asks: @thread(main) async (options: MessageOptions) => Option<usize>;   // shows a sheet, and gives the place of the button that was pressed
  remember: @thread(main) (path: String) => void;   // a file that was opened or saved
  page: WebViewRef;
  toasts: Toasts;
  folder: Folder;
  finder: Find;
  search: Search;
  jump: Jump;
  spot: Signal<Spot>;
  orders: Channel<Order>;
  rewrites: Channel<Rewrite>;
  closed: Channel<Closed>;
  kept: Signal<Kept>;
  files: Array<File>;   // what the signals show, in the order of the tabs
  current: i32;
  newest: i32;
  busy: boolean;        // see take()

  // `root` and `opened` are the folder's, as Folder.create has them, and
  // `kept` may have files from last time.
  static function create(window: WindowRef, asks: @thread(main) async (options: MessageOptions) => Option<usize>, remember: @thread(main) (path: String) => void, root: Signal<String>, opened: Signal<Array<String>>, kept: Signal<Kept>): Editors {
    const toasts = new Toasts();
    const folder = Folder.create(root, opened, move (problem: String): void => toasts.show(problem));
    const last = kept.peek();
    let files = Array<File>();
    const count = i32(last.files.length);
    let current = count;
    for (const path of last.files) {
      const number = i32(files.length) + 1;
      if (path == last.shown) current = number;
      files.push(new File({ number: number, path: copy path, read: false, document: Document.open(Array<u8>()), saved: Array<u8>(), unsaved: false, turn: 0 }));
    }
    const editors = new Editors({
      tabs: signal(tabsOf(files)), shown: signal(current), picked: signal(rowOf(current)), drawn: signal(current == 0 ? 0 : -1),
      place: signal(Place({ line: 1, column: 1 })), language: signal(""), scrolled: signal(false), dragging: signal(false),
      typing: signal(current != 0), front: signal(false), asking: signal(false),
      window: window, asks: asks, remember: remember, page: new WebViewRef(), toasts: toasts, folder: folder,
      finder: Find.create(), search: Search.create(), jump: Jump.create(Size({ width: 1080, height: 720 })), spot: signal(Spot({ file: 0, line: 1, column: 0, length: 0, turn: 0 })),
      orders: new Channel<Order>(), rewrites: new Channel<Rewrite>(), closed: new Channel<Closed>(),
      kept: kept, files: files, current: current, newest: count, busy: false,
    });
    if (count > 0) {
      editors.folder.picked.set(Option.some(copy last.shown));
      for (const path of last.files) {
        editors.jump.see(copy path);
      }
      editors.jump.see(copy last.shown);
      schedule(async move (): void => await editors.dropGone());
    }
    watch(move () => editors.picked.get(), move (before, now): void => editors.follow(copy now ?? ""));
    watch(move () => editors.search.wanted(), move (before, now): void => editors.look(now));
    watch(move () => editors.search.shown.get(), move (before, now): void => editors.lookAgain());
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

  function name(): String {
    return match (this.tab()) {
      some(tab) => copy tab.name;
      none => "";
    };
  }

  function sheet(): ShownFile {
    return ShownFile({ file: this.shown.get(), name: this.name() });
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
  function startSearch(): void {
    const { selected } = this.place.get();
    this.folder.focused.set(false);
    this.search.start(selected);
  }

  // The tree comes back, and the text has the keyboard.
  function stopSearch(): void {
    this.search.leave();
    this.toText();
  }

  // Puts the keyboard in the text.
  function toText(): void {
    this.typing.set(this.current != 0);
  }

  // The sidebar's buttons. The tree gets the keyboard if the search had it.
  function showFiles(): void {
    if (this.search.typing.get() || this.search.focused.get()) this.folder.focused.set(true);
    this.search.leave();
  }

  function showSearch(): void {
    this.folder.focused.set(false);
    this.search.start("");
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
    const shown = match (this.find(this.current)) {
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
    return this.asking.get() || this.typing.get() || this.finder.typing.get() || this.search.typing.get() || this.search.focused.get() || this.folder.focused.get();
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

  // A click on a row of the results, or Return: a file opens or closes there,
  // and a line shows in its file.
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
          await editors.openOne(copy path);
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

  // A click on a row of the folder's tree, or Return.
  function openRow(path: String): void {
    if (this.folder.has(path)) this.folder.toggle(path);
    else this.open(Array<String>(path));
  }

  // Files, or a folder for the sidebar.
  function open(paths: Array<String>): void {
    const editors = this;
    schedule(async move (): void => await editors.openAll(copy paths));
  }

  // The last of them shows.
  async function openAll(paths: Array<String>): void {
    for (const path of paths) {
      await this.openOne(copy path);
    }
  }

  private async function openOne(path: String): void {
    await this.take();
    const editors = this;
    const known = this.numberAt(path);
    if (known != 0) {
      this.press(known);
      editors.busy = false;
      return;
    }
    const wanted = copy path;
    const worker = thread.spawn(move (): Opened throws String => { return try readPath(wanted); });
    match (attempt await worker) {
      success(found) => {
        const { folder, bytes } = move found;
        if (folder) this.folder.start(path);
        else this.add(path, bytes);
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
    this.press(editors.newest);
    this.remember(path);
  }

  // Shows an open file, and gives its text the keyboard.
  function press(file: i32): void {
    this.show(file);
    this.folder.show(match (this.find(file)) {
      some(found) => copy found.path;
      none => "";
    });
    this.typing.set(file != 0);
  }

  // The next tab, or the one before for -1, around the ends.
  function step(by: i32): void {
    const count = i32(this.files.length);
    if (count == 0) return;
    const next = (i32(this.position(this.current)) + by + count) % count;
    this.press(this.files[usize(next)].number);
  }

  private function show(file: i32): void {
    const editors = this;
    editors.current = file;
    const tabs = tabsOf(this.files);
    let kept = Kept();
    for (const tab of tabs) {
      if (tab.file == file) kept.shown = copy tab.path;
      kept.files.push(copy tab.path);
    }
    if (file != 0) this.jump.see(copy kept.shown);
    editors.kept.set(kept);
    animate(() => {
      editors.tabs.set(copy tabs);
      editors.shown.set(file);
      editors.picked.set(rowOf(file));
    }, spring());
  }

  // Only this shows what the sidebar picked. What else shows a file sets
  // `picked` itself, so by then this has nothing to do.
  private function follow(row: String): void {
    if (row == `${this.current}` || this.current == 0) return;
    const editors = this;
    for (const file of this.files) {
      if (`${file.number}` == row) {
        editors.press(file.number);
        return;
      }
    }
    this.picked.set(Option.some(`${this.current}`));   // a click beside the rows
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

  private function position(number: i32): usize {
    let index: usize = 0;
    while (index < this.files.length) {
      if (this.files[index].number == number) return index;
      index = index + 1;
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
    const worker = thread.spawn(move (): Array<u8> throws String => { return try readFile(path); });
    const answer = attempt await worker;
    if (late.read || this.numberAt(late.path) != late.number) return;   // read or closed since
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
    this.show(this.current);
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
    const number = this.current;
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
    this.rewrites.post(Rewrite({ file: file.number, turn: file.turn, change: change }));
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
      some(file) => {
        const shown = attempt reveal(file.path);
      }
      none => {}
    }
  }

  function close(number: i32): void {
    const editors = this;
    schedule(async move (): void => await editors.closeFile(number));
  }

  function closeCurrent(): void {
    if (this.current == 0) this.window.close();
    else this.close(this.current);
  }

  async function closeFile(number: i32): void {
    await this.settle();
    if (await this.mayLose(number)) this.remove(number);
  }

  // Whether a file's changes are saved, or the user gives them up.
  private async function mayLose(number: i32): boolean {
    const name = this.unsavedName(number);
    if (name == "") return true;
    this.press(number);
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

  private function remove(number: i32): void {
    const editors = this;
    const index = this.position(number);
    let kept = Array<File>();
    for (const file of this.files) {
      if (file.number != number) kept.push(file);
    }
    editors.files = kept;
    const left = this.files.length;
    this.closed.post(Closed({ file: number }));
    if (number != this.current) this.show(this.current);
    else if (left == 0) this.press(0);
    else this.press(this.files[index < left ? index : left - 1].number);
  }

  // Whether the window may close: with every change saved, or given up.
  async function mayClose(): boolean {
    await this.settle();
    const unsaved = this.unsavedFiles();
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
