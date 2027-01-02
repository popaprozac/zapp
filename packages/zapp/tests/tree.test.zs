// A List with section titles, and one that is a tree: what core code asks of
// the platform, with no AppKit.
import { expect } from "std/test";
import { Runtime, RuntimeOptions, Signal } from "signals";
import { KeyPress, RowSpan } from "../src/host.zs";
import { Key } from "../src/menu.zs";
import { View, WindowTree } from "../src/mount.zs";
import { List, Text } from "../src/view.zs";
import { Log, RecordingWindow } from "./recording.zs";

@thread(main)
function flushing(rt: Runtime): @thread(main) () => void {
  return move (): void => rt.flush();
}

// Mounts `content` as App.open does, without showing it, and lays it out.
@thread(main)
function mount(window: RecordingWindow, rt: Runtime, in content: View): WindowTree {
  let tree = WindowTree.create(window, rt, flushing(rt), (): void => {});
  tree.mountContent(in content);
  tree.listen((closing: WindowTree): void => {}, Option.none, Option.none);
  tree.start();
  rt.flush();
  tree.arrange();
  return tree;
}

@thread(main)
function joined(keys: Signal<Array<String>>): String {
  let all = "";
  const names = keys.peek();
  for (const name of names) {
    all = all == "" ? copy name : `${all} ${name}`;
  }
  return all;
}

function pressing(key: Key): KeyPress {
  return KeyPress({ key: key, text: "", command: false, shift: false, option: false, control: false, repeated: false });
}

// The platform selects these rows, and no others.
@thread(main)
function pick(window: RecordingWindow, row: usize, count: usize = 1): void {
  window.pickRows(1, Array<RowSpan>(RowSpan({ at: row, count: count })));
}

// Of names such as "b2", whose section is "b".
function letterOf(in name: String): String {
  return name.copyBytes(0, 1);
}

@thread(main)
function named(name: @thread(main) () => String): View {
  return Text({ value: move () => name() });
}

// What's in the folder at `path`, one level down, of paths such as "src/ui/a".
function inside(in all: Array<String>, in path: String): Array<String> {
  let found = Array<String>();
  const start = path == "" ? "" : `${path}/`;
  for (const one of all) {
    if (!one.startsWith(start) || one.byteLength == start.byteLength) continue;
    const rest = one.copyBytes(start.byteLength, one.byteLength);
    if (!rest.contains("/")) found.push(copy one);
  }
  return found;
}

// What the rows at the top say, by showing them.
@thread(main)
function texts(window: RecordingWindow, log: Log, count: usize): String {
  let kept = log;
  const before = kept.take();
  let all = "";
  let row: usize = 0;
  while (row < count) {
    const container = window.showRow(1, row);
    const said = kept.take();
    const at = said.byteIndexOf(" = ");
    match (at) {
      some(start) => {
        const rest = said.copyBytes(start + 3, said.byteLength);
        const end = rest.byteIndexOf("\n") ?? rest.byteLength;
        const text = rest.copyBytes(0, end);
        all = `${all}${all == "" ? "" : " "}${text}`;
      }
      none => {}
    }
    window.dropRow(1, container);
    row = row + 1;
  }
  const after = kept.take();
  return all;
}

@thread(main)
test "each section of a list has its title over its rows, and items that say none have none" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const names = rt.signal(Array<String>("a1", "a2", "b1"));
  const content: View = List<String>({
    items: move () => names.get(),
    key: (in name: String): String => copy name,
    section: (in name: String): String => name.startsWith("-") ? "" : letterOf(in name),
    row: (name: @thread(main) () => String): View => named(name),
    onMove: (row: usize, to: usize): void => {},
  });
  let tree = mount(window, rt, in content);
  expect(log.takeStarting(Array<String>("list", "rows"))).toEqual("list 1 in 0, rows as tall as their content, titles\nrows 1: insert 0+5");
  expect(texts(window, log, 5)).toEqual("a a1 a2 b b1");
  // A title stays while it has an item, and goes with its last one.
  names.set(Array<String>("-", "a2", "c1"));
  rt.flush();
  expect(log.takeStarting(Array<String>("rows"))).toEqual("rows 1: remove 3+2, remove 1+1, insert 0+1, insert 3+2");
  expect(texts(window, log, 5)).toEqual("- a a2 c c1");
  tree.dispose();
}

@thread(main)
test "a list's titles can't be selected: what the user selects has only items, and the platform is told so" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const selected = rt.signal(Array<String>());
  const content: View = List<String>({
    items: () => Array<String>("a1", "a2", "b1"),
    key: (in name: String): String => copy name,
    section: (in name: String): String => letterOf(in name),
    row: (name: @thread(main) () => String): View => named(name),
    selections: selected,
  });
  let tree = mount(window, rt, in content);
  const started = log.take();
  // Select All, twice: the second changes nothing but the platform's own.
  pick(window, 0, 5);
  rt.flush();
  expect(joined(selected)).toEqual("a1 a2 b1");
  expect(log.takeStarting(Array<String>("selection", "go"))).toEqual("selection 1 = 1+2, 4\nselection 1 = 1+2, 4");
  pick(window, 0, 5);
  rt.flush();
  expect(joined(selected)).toEqual("a1 a2 b1");
  expect(log.takeStarting(Array<String>("selection", "go"))).toEqual("selection 1 = 1+2, 4\nselection 1 = 1+2, 4");
  // Down from a2 comes to b's title, and goes on to b1; Up from b1 to a2.
  selected.set(Array<String>("a2"));
  rt.flush();
  pick(window, 3);
  rt.flush();
  expect(joined(selected)).toEqual("b1");
  expect(log.takeStarting(Array<String>("go"))).toEqual("go to 4 in 1");
  pick(window, 3);
  rt.flush();
  expect(joined(selected)).toEqual("a2");
  expect(log.takeStarting(Array<String>("go"))).toEqual("go to 2 in 1");
  // Home comes to the first title, which shows with the row under it.
  pick(window, 0);
  rt.flush();
  expect(joined(selected)).toEqual("a1");
  expect(log.takeStarting(Array<String>("go"))).toEqual("go to 1 in 1, with 0");
  // Shift and Down from a2, and Shift and Up from b1, over the title.
  selected.set(Array<String>("a2"));
  rt.flush();
  pick(window, 2, 2);
  rt.flush();
  expect(joined(selected)).toEqual("a2 b1");
  selected.set(Array<String>("b1"));
  rt.flush();
  pick(window, 3, 2);
  rt.flush();
  expect(joined(selected)).toEqual("a2 b1");
  // Back up to the title with Shift leaves a2, and the keyboard goes to it.
  const shown = log.take();
  pick(window, 2, 2);
  rt.flush();
  expect(joined(selected)).toEqual("a2");
  expect(log.takeStarting(Array<String>("go"))).toEqual("go to 2 in 1");
  tree.dispose();
}

@thread(main)
test "a list whose rows are shuffled keeps its titles apart from its items" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  let up = Array<String>();
  let down = Array<String>();
  let index: usize = 0;
  while (index < 30) {
    up.push(`${index < 15 ? "a" : "b"}${index}`);
    down.push(`${index < 15 ? "b" : "a"}${29 - index}`);
    index = index + 1;
  }
  const names = rt.signal(up);
  const content: View = List<String>({
    items: move () => names.get(),
    key: (in name: String): String => copy name,
    section: (in name: String): String => letterOf(in name),
    row: (name: @thread(main) () => String): View => named(name),
  });
  let tree = mount(window, rt, in content);
  const item = window.showRow(1, 1);
  const before = log.take();
  names.set(down);
  rt.flush();
  // No item's row turns into a title's, which looks different.
  expect(log.takeStarting(Array<String>("rows", "text"))).toEqual(`text ${item + 2} in ${item}\nrows 1: remove 16+1, remove 0+1, insert 0+1, insert 16+1\ntext ${item + 2} = b29`);
  expect(texts(window, log, 2)).toEqual("b b29");
  tree.dispose();
}

// A tree of these paths, and which of its folders were read.
@thread(main)
class Files {
  paths: Signal<Array<String>>;
  read: Signal<String>;
  open: Signal<Array<String>>;
  selected: Signal<Option<String>>;
}

@thread(main)
function filesOf(rt: Runtime): Files {
  return new Files({
    paths: rt.signal(Array<String>("src", "src/ui", "src/ui/a", "src/b", "empty", "readme")),
    read: rt.signal(""),
    open: rt.signal(Array<String>()),
    selected: rt.signal<Option<String>>(Option.none),
  });
}

@thread(main)
function fileList(files: Files): View {
  const { paths, read, open, selected } = files;
  return List<String>({
    items: move () => {
      const all = paths.get();
      return inside(in all, "");
    },
    key: (in path: String): String => copy path,
    hasChildren: (in path: String): boolean => path != "readme" && !path.contains("/a") && !path.contains("/b"),
    childrenOf: move (in path: String): Array<String> => {
      const before = read.peek();
      read.set(`${before}${path};`);
      const all = paths.get();
      return inside(in all, in path);
    },
    open: open,
    selection: selected,
    row: (path: @thread(main) () => String): View => named(path),
  });
}

@thread(main)
function selectedIn(files: Files): String {
  return files.selected.peek() ?? "none";
}

@thread(main)
test "a tree reads what's in a folder once it's open, and shows it under its row" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const files = filesOf(rt);
  const content = fileList(files);
  let tree = mount(window, rt, in content);
  expect(log.takeStarting(Array<String>("rows"))).toEqual("rows 1: insert 0+3");
  expect(files.read.peek()).toEqual("");
  const folder = window.showRow(1, 0);
  expect(log.takeStarting(Array<String>("row", "pressable"))).toEqual(`row ${folder} in 1 for 0\nrow ${folder} is 0 deep, closed\npressable arrow ${folder + 4} in ${folder + 2}\nrow ${folder} is 20 tall`);
  const file = window.showRow(1, 2);
  expect(log.takeStarting(Array<String>("row", "pressable"))).toEqual(`row ${file} in 1 for 2\nrow ${file} is 0 deep\nrow ${file} is 20 tall`);
  // Its arrow opens it, and selects nothing.
  window.press(folder + 4);
  rt.flush();
  expect(joined(files.open)).toEqual("src");
  expect(files.read.peek()).toEqual("src;");
  expect(selectedIn(files)).toEqual("none");
  expect(log.takeStarting(Array<String>("row"))).toEqual(`rows 1: insert 1+2\nrow ${folder} is 0 deep, open`);
  expect(texts(window, log, 5)).toEqual("src src/ui src/b empty readme");
  // So does the app, for a folder in it too; a key without a row does nothing.
  files.open.set(Array<String>("src", "src/ui", "gone"));
  rt.flush();
  expect(log.takeStarting(Array<String>("rows"))).toEqual("rows 1: insert 2+1");
  window.press(folder + 4);
  rt.flush();
  expect(joined(files.open)).toEqual("src/ui gone");
  expect(log.takeStarting(Array<String>("rows"))).toEqual("rows 1: remove 1+3");
  tree.dispose();
}

@thread(main)
test "Right opens a tree's selected row and then goes into it; Left goes out of it and then closes it" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const files = filesOf(rt);
  const content = fileList(files);
  let tree = mount(window, rt, in content);
  files.selected.set(Option.some("src"));
  window.moveFocus(Option.some(1));
  rt.flush();
  const started = log.take();
  expect(window.key(1, pressing(Key.right))).toEqual(true);
  rt.flush();
  expect(joined(files.open)).toEqual("src");
  expect(selectedIn(files)).toEqual("src");
  expect(window.key(1, pressing(Key.right))).toEqual(true);
  rt.flush();
  expect(selectedIn(files)).toEqual("src/ui");
  expect(log.takeStarting(Array<String>("go"))).toEqual("go to 1 in 1");
  expect(window.key(1, pressing(Key.left))).toEqual(true);
  rt.flush();
  expect(selectedIn(files)).toEqual("src");
  expect(window.key(1, pressing(Key.left))).toEqual(true);
  rt.flush();
  expect(joined(files.open)).toEqual("");
  // Nothing is over src, or in a file. The keys are still the list's.
  expect(window.key(1, pressing(Key.left))).toEqual(true);
  files.selected.set(Option.some("readme"));
  rt.flush();
  expect(window.key(1, pressing(Key.right))).toEqual(true);
  rt.flush();
  expect(selectedIn(files)).toEqual("readme");
  expect(window.key(1, pressing(Key.a))).toEqual(false);
  // A field in a row keeps its own arrow keys.
  const row = window.showRow(1, 0);
  window.moveFocus(Option.some(row));
  expect(window.key(row, pressing(Key.left))).toEqual(false);
  tree.dispose();
}

@thread(main)
test "a row stays selected under a closed one, and no longer than its item" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const files = filesOf(rt);
  const content = fileList(files);
  let tree = mount(window, rt, in content);
  files.open.set(Array<String>("src", "src/ui"));
  rt.flush();
  files.selected.set(Option.some("src/ui/a"));
  rt.flush();
  expect(log.takeStarting(Array<String>("selection 1 = 2"))).toEqual("selection 1 = 2");
  files.open.set(Array<String>("src/ui"));
  rt.flush();
  expect(selectedIn(files)).toEqual("src/ui/a");
  files.open.set(Array<String>("src", "src/ui"));
  rt.flush();
  expect(log.takeStarting(Array<String>("selection 1 = 2"))).toEqual("selection 1 = 2");
  // Gone from an open folder.
  files.paths.set(Array<String>("src", "src/ui", "src/b"));
  rt.flush();
  expect(selectedIn(files)).toEqual("none");
  // Gone with the closed folder it's in.
  files.selected.set(Option.some("src/b"));
  files.open.set(Array<String>());
  rt.flush();
  expect(selectedIn(files)).toEqual("src/b");
  files.paths.set(Array<String>("empty"));
  rt.flush();
  expect(selectedIn(files)).toEqual("none");
  tree.dispose();
}

@thread(main)
test "a list with titles, or a tree, scrolls to the row the app selects, once the rows over it are open" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const files = filesOf(rt);
  const content = fileList(files);
  let tree = mount(window, rt, in content);
  const shows = Array<String>("show", "go");
  files.selected.set(Option.some("src/ui/a"));
  rt.flush();
  tree.arrange();
  files.open.set(Array<String>("src"));
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in shows)).toEqual("");
  files.open.set(Array<String>("src", "src/ui"));
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in shows)).toEqual("show 2 in 1");
  // Not as it comes back.
  files.open.set(Array<String>("src"));
  rt.flush();
  tree.arrange();
  files.open.set(Array<String>("src", "src/ui"));
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in shows)).toEqual("");
  // Left goes to the folder on its own.
  window.moveFocus(Option.some(1));
  expect(window.key(1, pressing(Key.left))).toEqual(true);
  rt.flush();
  tree.arrange();
  expect(selectedIn(files)).toEqual("src/ui");
  expect(log.takeStarting(in shows)).toEqual("go to 1 in 1");
  tree.dispose();

  const selected = rt.signal<Option<String>>(Option.none);
  const titled: View = List<String>({
    items: () => Array<String>("a1", "a2", "b1"),
    key: (in name: String): String => copy name,
    section: (in name: String): String => letterOf(in name),
    row: (name: @thread(main) () => String): View => named(name),
    selection: selected,
  });
  const other = new RecordingWindow(log, 400, 300);
  let sections = mount(other, rt, in titled);
  selected.set(Option.some("b1"));
  rt.flush();
  sections.arrange();
  expect(log.takeStarting(in shows)).toEqual("show 4 in 1");
  // Up from b1 comes to its title, and goes on to a2 as it always has.
  pick(other, 3);
  rt.flush();
  sections.arrange();
  expect(log.takeStarting(in shows)).toEqual("go to 2 in 1");
  sections.dispose();
}

@thread(main)
test "without hasChildren a tree's rows have an arrow if anything is under them, and a row under itself stays closed" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const open = rt.signal(Array<String>("a", "b"));
  const content: View = List<String>({
    items: () => Array<String>("a", "c"),
    key: (in name: String): String => copy name,
    childrenOf: (in name: String): Array<String> => name == "a" ? Array<String>("b") : name == "b" ? Array<String>("a") : Array<String>(),
    section: (in name: String): String => `at ${name}`,
    open: open,
    row: (name: @thread(main) () => String): View => named(name),
  });
  let tree = mount(window, rt, in content);
  // Titles are over the items at the top only.
  expect(texts(window, log, 6)).toEqual("at a a b a at c c");
  const row = window.showRow(1, 5);
  expect(log.takeStarting(Array<String>("row", "pressable"))).toEqual(`row ${row} in 1 for 5\nrow ${row} is 0 deep\nrow ${row} is 20 tall`);
  tree.dispose();
}

@thread(main)
test "children still loading show none until they're in, in a list that waits for nothing" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const files = rt.asyncValue<Array<String>>();
  const open = rt.signal(Array<String>("src"));
  const content: View = List<String>({
    items: () => Array<String>("src", "readme"),
    key: (in path: String): String => copy path,
    hasChildren: (in path: String): boolean => path == "src",
    childrenOf: move (in path: String): Array<String> => try files.get(),
    open: open,
    row: (path: @thread(main) () => String): View => named(path),
  });
  let tree = mount(window, rt, in content);
  const item = window.showRow(1, 0);
  expect(texts(window, log, 2)).toEqual("src readme");
  files.resolve(Array<String>("src/a", "src/b"));
  rt.flush();
  expect(texts(window, log, 4)).toEqual("src src/a src/b readme");
  tree.dispose();
}
