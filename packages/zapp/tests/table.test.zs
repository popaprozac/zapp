// A Table: what the core asks a window for, and the macOS window's own table.
// Windows are built but never ordered front.
import { expect } from "std/test";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { Runtime, RuntimeOptions, Signal } from "signals";
import { MacWindow } from "../src/macos/views.zs";
import { View, WindowTree } from "../src/mount.zs";
import { Column, List, Spacer, Table, TableColumn, TableSort, Text } from "../src/view.zs";
import { Window } from "../src/window.zs";
import { specOf } from "../src/zapp.zs";
import { Log, RecordingWindow } from "./recording.zs";

struct Track { id: String; title: String; plays: i32; }

@thread(main)
function tracks(in rows: Signal<Array<Track>>, sort: Signal<Option<TableSort>>, title: Signal<String>): View {
  const shown = rows;
  return Table<Track>({
    items: move () => shown.get(),
    key: (in track: Track): String => copy track.id,
    columns: Array<TableColumn<Track>>(
      TableColumn<Track>({ name: "title", title: move () => title.get(), text: (in track: Track): String => copy track.title, width: 200, sortable: true }),
      TableColumn<Track>({ name: "plays", title: () => "Plays", width: 80, sortable: true, cell: (track: @thread(main) () => Track): View => Text({ value: move (): String => {
        const { plays } = track();
        return `${plays} times`;
      } }) }),
      TableColumn<Track>({ name: "id", title: () => "", text: (in track: Track): String => copy track.id }),
    ),
    sort: sort,
  });
}

@thread(main)
function orderOf(sort: Signal<Option<TableSort>>): String {
  const order = sort.peek();
  match (order) {
    some(now) => return `${now.column}${now.descending ? " down" : ""}`;
    none => return "none";
  }
}

@thread(main)
test "a table fills a row's cells column by column, and a click on a title sets the sort or turns it around" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const rows = rt.signal(Array<Track>(Track({ id: "a", title: "A", plays: 3 }), Track({ id: "b", title: "B", plays: 5 })));
  const sort = rt.signal<Option<TableSort>>(Option.none);
  const title = rt.signal("Title");
  const content = tracks(in rows, sort, title);
  let tree = WindowTree.create(window, rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  tree.start();
  rt.flush();
  tree.arrange();
  expect(log.take()).toEqual("list 1 in 0, rows as tall as usual, columns 200 sortable and 80 sortable and 0\nrows 1: insert 0+2\ncolumn 0 of 1 is Title\ncolumn 1 of 1 is Plays\ncolumn 2 of 1 is \ntable 1 not sorted\nframe 1 = 0,0 400x300");
  title.set("Song");
  rt.flush();
  expect(log.take()).toEqual("column 0 of 1 is Song");
  window.showRow(1, 1, 0);
  window.showRow(1, 1, 1);
  expect(log.takeStarting(Array<String>("cell", "text"))).toEqual("cell 2 in 1 for 1, 0\ntext 3 in 2\ntext 3 = B\ncell 4 in 1 for 1, 1\ntext 5 in 4\ntext 5 = 5 times");
  // Both cells follow their row's item.
  rows.set(Array<Track>(Track({ id: "b", title: "B2", plays: 6 }), Track({ id: "a", title: "A", plays: 3 })));
  rt.flush();
  expect(log.takeStarting(Array<String>("rows", "text"))).toEqual("rows 1: move 1 to 0\ntext 3 = B2\ntext 5 = 6 times");
  window.pressColumn(1, 1);
  rt.flush();
  expect(orderOf(sort)).toEqual("plays");
  window.pressColumn(1, 1);
  rt.flush();
  expect(orderOf(sort)).toEqual("plays down");
  window.pressColumn(1, 1);
  rt.flush();
  expect(orderOf(sort)).toEqual("plays");
  window.pressColumn(1, 0);
  rt.flush();
  expect(orderOf(sort)).toEqual("title");
  expect(log.takeStarting(Array<String>("table"))).toEqual("table 1 sorted by 1\ntable 1 sorted by 1 down\ntable 1 sorted by 1\ntable 1 sorted by 0");
  // The app's own order, and one no column has.
  sort.set(Option.some(TableSort({ column: "title", descending: true })));
  rt.flush();
  sort.set(Option.some(TableSort({ column: "length" })));
  rt.flush();
  expect(log.takeStarting(Array<String>("table"))).toEqual("table 1 sorted by 0 down\ntable 1 not sorted");
  tree.dispose();
}

// `count` tracks from `first` up, or the last first.
function numbered(first: i32, count: i32, down: boolean): Array<Track> {
  let all = Array<Track>();
  let at: i32 = 0;
  while (at < count) {
    const id = down ? first + count - 1 - at : first + at;
    all.push(Track({ id: `${id}`, title: `T${id}`, plays: id }));
    at = at + 1;
  }
  return all;
}

@thread(main)
test "a list and a table take the keyboard while their focused signal is true, and the user's moves set it" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const inList = rt.signal(false);
  const inTable = rt.signal(true);
  const content: View = Column({
    children: Array<View>(
      List<String>({ items: () => Array<String>("a"), key: (in name: String): String => copy name, row: (name: @thread(main) () => String): View => Text({ value: move (): String => name() }), focused: inList }),
      Table<String>({ items: () => Array<String>("a"), key: (in name: String): String => copy name, columns: Array<TableColumn<String>>(TableColumn<String>({ name: "name", title: () => "Name", text: (in name: String): String => copy name })), focused: inTable }),
    ),
  });
  let tree = WindowTree.create(window, rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  tree.listen((closing: WindowTree): void => {}, Option.none, Option.none);
  tree.start();
  rt.flush();
  expect(log.takeStarting(Array<String>("focus"))).toEqual("focus 3 true");
  inList.set(true);
  rt.flush();
  expect(log.takeStarting(Array<String>("focus"))).toEqual("focus 2 true");
  window.moveFocus(Option.some(2));
  rt.flush();
  expect(inList.get()).toEqual(true);
  expect(inTable.get()).toEqual(false);
}

@thread(main)
test "a big shuffle leaves a table's own rows where they are, and gives those on screen what belongs there" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const rows = rt.signal(numbered(1, 100, false));
  const sort = rt.signal<Option<TableSort>>(Option.none);
  const title = rt.signal("Title");
  const content = tracks(in rows, sort, title);
  let tree = WindowTree.create(window, rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  tree.start();
  rt.flush();
  tree.arrange();
  window.showRow(1, 0, 0);
  window.showRow(1, 4, 0);
  const before = log.take();
  expect(before == "").toEqual(false);
  const wanted = Array<String>("rows", "text", "remove");
  rows.set(numbered(1, 100, true));
  rt.flush();
  expect(log.takeStarting(wanted)).toEqual("remove 3\ntext 6 in 2\nremove 5\ntext 7 in 4\ntext 6 = T100\ntext 7 = T96");
  // Their new items are the rows' own from here on.
  let next = numbered(1, 100, true);
  next[4] = Track({ id: "96", title: "Same row", plays: 0 });
  rows.set(next);
  rt.flush();
  expect(log.takeStarting(wanted)).toEqual("text 6 = T100\ntext 7 = Same row");
  // Without its first two rows (100 and 99), upward again, and with two new
  // ones at the end: the row that was 96 is third, so it's 3 now.
  next = numbered(1, 98, false);
  next.push(Track({ id: "new", title: "New", plays: 0 }));
  next.push(Track({ id: "newer", title: "Newer", plays: 0 }));
  rows.set(next);
  rt.flush();
  expect(log.takeStarting(wanted)).toEqual("remove 7\ntext 8 in 4\nrows 1: remove 0+2, insert 98+2\ntext 8 = T3");
  tree.dispose();
}

@thread(main)
function tableIn(in view: WebKit.NSView): WebKit.NSTableView | null {
  if (view instanceof WebKit.NSTableView) return view;
  let index: usize = 0;
  while (index < view.subviews.count) {
    const inner = view.subviews.objectAtIndex(index);
    if (inner instanceof WebKit.NSView) {
      const found = tableIn(inner);
      if (found != null) return found;
    }
    index = index + 1;
  }
  return null;
}

// The text of the cell at `row` and `column`, or "" for none on screen.
@thread(main)
function cellText(in table: WebKit.NSTableView, row: isize, column: isize): String {
  const cell = table.viewAtColumn(column, row: row, makeIfNecessary: true);
  if (cell == null || cell.subviews.count == 0) return "";
  const label = cell.subviews.objectAtIndex(0);
  if (label instanceof WebKit.NSTextField) {
    const text: String = label.stringValue;
    return text;
  }
  return "";
}

@thread(main)
test "a macOS table has a header, shares its width, and its titles' clicks sort" {
  const options = Window({ title: () => "", width: 400, height: 400, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const rt = new Runtime(RuntimeOptions());
  const rows = rt.signal(Array<Track>(Track({ id: "a", title: "A", plays: 3 }), Track({ id: "b", title: "B", plays: 5 })));
  const sort = rt.signal<Option<TableSort>>(Option.none);
  const title = rt.signal("Title");
  const content = tracks(in rows, sort, title);
  let tree = WindowTree.create(window, rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  tree.start();
  rt.flush();
  tree.arrange();
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  if (native == null) { expect("no window").toEqual(""); return; }
  const view = native.contentView;
  if (view == null) { expect("no content").toEqual(""); return; }
  view.layoutSubtreeIfNeeded();
  const table = tableIn(view);
  if (table == null) { expect("no table").toEqual(""); return; }
  expect(table.headerView != null).toEqual(true);
  expect(table.numberOfColumns).toEqual(3);
  const first = table.tableColumnWithIdentifier("0");
  const last = table.tableColumnWithIdentifier("2");
  if (first == null || last == null) { expect("no columns").toEqual(""); return; }
  const says: String = first.title;
  expect(says).toEqual("Title");
  expect(first.width).toEqual(200);
  // The last has what the others leave, less than AppKit gives a new column.
  expect(last.width < 100).toEqual(true);
  expect(table.frame.size.width).toEqual(400);
  native.setContentSize(WebKit.NSMakeSize(500, 400));
  tree.arrange();
  expect(last.width > 100).toEqual(true);
  expect(table.frame.size.width).toEqual(500);
  expect(cellText(table, 1, 0)).toEqual("B");
  const cell = table.viewAtColumn(0, row: 1, makeIfNecessary: true);
  if (cell != null) {
    const label = cell.subviews.objectAtIndex(0);
    if (label instanceof WebKit.NSView) {
      expect(label.frame.size.width).toEqual(cell.frame.size.width);
      expect(label.frame.origin.y > 0).toEqual(true);   // in the middle of its row
    }
  }
  expect(cellText(table, 1, 1)).toEqual("5 times");
  // What a click on a title does.
  const prototype = first.sortDescriptorPrototype;
  if (prototype == null) { expect("not sortable").toEqual(""); return; }
  expect(last.sortDescriptorPrototype == null).toEqual(true);
  table.sortDescriptors = WebKit.NSArray.arrayWithObject(prototype);
  rt.flush();
  expect(orderOf(sort)).toEqual("title");
  // The app's own order marks its column, and isn't heard as a click.
  sort.set(Option.some(TableSort({ column: "plays", descending: true })));
  rt.flush();
  const marked = table.sortDescriptors.objectAtIndex(0);
  if (marked instanceof WebKit.NSSortDescriptor) {
    const key = marked.key;
    if (key != null) expect(key.integerValue).toEqual(1);
    expect(marked.ascending).toEqual(false);
  }
  expect(orderOf(sort)).toEqual("plays down");
  // Columns the user reordered keep their own cells.
  table.moveColumn(0, toColumn: 1);
  expect(cellText(table, 0, 1)).toEqual("A");
  tree.dispose();
}
