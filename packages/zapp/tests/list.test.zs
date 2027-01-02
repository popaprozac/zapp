// A List in the macOS window. Windows are built but never ordered front.
import { expect } from "std/test";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { Runtime, RuntimeOptions } from "signals";
import { MacWindow } from "../src/macos/views.zs";
import { MenuItem } from "../src/menu.zs";
import { View, WindowTree } from "../src/mount.zs";
import { Column, List, Pressable, Row, Spacer, Text, TextField } from "../src/view.zs";
import { Window } from "../src/window.zs";
import { specOf } from "../src/zapp.zs";
import { Log } from "./recording.zs";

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

@thread(main)
function labelsIn(in view: WebKit.NSView, inout found: Array<WebKit.NSView>): void {
  if (view instanceof WebKit.NSTextField) found.push(view);
  let index: usize = 0;
  while (index < view.subviews.count) {
    const inner = view.subviews.objectAtIndex(index);
    if (inner instanceof WebKit.NSView) labelsIn(inner, inout found);
    index = index + 1;
  }
}

@thread(main)
function press(in table: WebKit.NSTableView, in characters: String, code: u16): void {
  const event = WebKit.NSEvent.keyEventWithType(WebKit.NSEventTypeKeyDown, location: WebKit.NSMakePoint(0, 0),
    modifierFlags: WebKit.NSEventModifierFlagCapsLock ^ WebKit.NSEventModifierFlagCapsLock,
    timestamp: 0, windowNumber: 0, context: null, characters: characters, charactersIgnoringModifiers: characters,
    isARepeat: false, keyCode: code);
  if (event != null) table.keyDown(event);
}

// Whether the table leaves such a click to `view`, which is in one of its rows.
@thread(main)
function leaves(in table: WebKit.NSTableView, in view: WebKit.NSView, kind: WebKit.NSEventType, held: WebKit.NSEventModifierFlags): boolean {
  const event = WebKit.NSEvent.mouseEventWithType(kind, location: WebKit.NSMakePoint(0, 0), modifierFlags: held,
    timestamp: 0, windowNumber: 0, context: null, eventNumber: 0, clickCount: 1, pressure: 1);
  return event != null && table.validateProposedFirstResponder(view, forEvent: event);
}

function joined(in keys: Array<String>): String {
  let all = "";
  for (const key of keys) {
    all = all == "" ? copy key : `${all} ${key}`;
  }
  return all;
}

@thread(main)
test "a macOS list's rows are as tall as their content, any number are selected, and Return opens one" {
  const options = Window({ title: () => "", width: 300, height: 400, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const rt = new Runtime(RuntimeOptions());
  let log = new Log({ lines: Array<String>() });
  const items = rt.signal(Array<String>("a", "b\nb", "c", "d\nd\nd"));
  const picked = rt.signal(Array<String>("c"));
  const content: View = List<String>({
    items: move () => items.get(),
    key: (in item: String): String => copy item,
    row: (item: @thread(main) () => String): View => Text({ value: move (): String => item() }),
    selections: picked,
    onOpen: move (in key: String): void => log.add(copy key),
  });
  let tree = WindowTree.create(window, rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  tree.start();
  rt.flush();
  tree.arrange();
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  const root = native.contentView;
  if (root == null) return;
  const table = tableIn(root);
  expect(table != null).toEqual(true);
  if (table == null) return;
  table.layoutSubtreeIfNeeded();

  const one = table.rectOfRow(0).size.height;
  const two = table.rectOfRow(1).size.height;
  const three = table.rectOfRow(3).size.height;
  expect(two - one > 10).toEqual(true);
  expect(three - two == two - one).toEqual(true);
  // The key the signal starts with has its row selected.
  expect(table.selectedRowIndexes.count).toEqual(usize(1));
  expect(table.selectedRow).toEqual(2);

  // The user's own selection lands in the signal, in the rows' order.
  let rows = WebKit.NSMutableIndexSet.new();
  rows.addIndex(3);
  rows.addIndex(0);
  table.selectRowIndexes(rows, byExtendingSelection: false);
  rt.flush();
  let keys = picked.peek();
  expect(joined(in keys)).toEqual("a d\nd\nd");

  // The app's own lands in the table, and Return opens it.
  picked.set(Array<String>("b\nb"));
  rt.flush();
  expect(table.selectedRow).toEqual(1);
  press(in table, "\r", 36);
  const opened = log.take();
  expect(opened).toEqual("b\nb");
}

@thread(main)
test "a click on a Pressable in a macOS list's row is the Pressable's; beside it, the row's" {
  const options = Window({ title: () => "", width: 300, height: 400, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const rt = new Runtime(RuntimeOptions());
  const content: View = List<String>({
    items: () => Array<String>("a"),
    key: (in item: String): String => copy item,
    row: (item: @thread(main) () => String): View => Row({
      children: Array<View>(Pressable({ onPress: (): void => {}, content: (state) => Text({ value: () => "press" }) }), Text({ value: () => "beside" })),
    }),
  });
  let tree = WindowTree.create(window, rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  tree.start();
  rt.flush();
  tree.arrange();
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  if (native == null) return;
  const root = native.contentView;
  if (root == null) return;
  const table = tableIn(root);
  if (table == null) return;
  table.layoutSubtreeIfNeeded();
  let found = Array<WebKit.NSView>();
  labelsIn(table, inout found);
  expect(found.length).toEqual(usize(2));
  expect(table.validateProposedFirstResponder(found[0], forEvent: null)).toEqual(true);
  expect(table.validateProposedFirstResponder(found[1], forEvent: null)).toEqual(false);
}

@thread(main)
test "a right-click or a Control-click on a macOS list's row is its content's, whose menu it opens" {
  const options = Window({ title: () => "", width: 300, height: 400, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const rt = new Runtime(RuntimeOptions());
  const content: View = List<String>({
    items: () => Array<String>("a"),
    key: (in item: String): String => copy item,
    row: (item: @thread(main) () => String): View => Row({
      contextMenu: () => Array<MenuItem>(MenuItem.item({ title: () => "One", onSelect: () => {} })),
      children: Array<View>(Text({ value: () => "text" })),
    }),
  });
  let tree = WindowTree.create(window, rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  tree.start();
  rt.flush();
  tree.arrange();
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  if (native == null) return;
  const root = native.contentView;
  if (root == null) return;
  const table = tableIn(root);
  if (table == null) return;
  table.layoutSubtreeIfNeeded();
  let found = Array<WebKit.NSView>();
  labelsIn(table, inout found);
  expect(found.length).toEqual(usize(1));
  const none = WebKit.NSEventModifierFlagControl ^ WebKit.NSEventModifierFlagControl;
  expect(leaves(table, found[0], WebKit.NSEventTypeRightMouseDown, none)).toEqual(true);
  expect(leaves(table, found[0], WebKit.NSEventTypeLeftMouseDown, WebKit.NSEventModifierFlagControl)).toEqual(true);
  expect(leaves(table, found[0], WebKit.NSEventTypeLeftMouseDown, none)).toEqual(false);
  expect(leaves(table, found[0], WebKit.NSEventTypeLeftMouseDown, WebKit.NSEventModifierFlagCommand)).toEqual(false);
}

@thread(main)
test "a fast scroll upward through rows of different heights moves them by what was scrolled" {
  const options = Window({ title: () => "", width: 300, height: 400, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const rt = new Runtime(RuntimeOptions());
  let all = Array<String>();
  let at: usize = 0;
  while (at < 1000) {
    let text = `${at}`;
    let line: usize = 0;
    while (line < at * 37 % 5) {
      text = `${text}\nline`;
      line = line + 1;
    }
    all.push(text);
    at = at + 1;
  }
  const items = rt.signal(all);
  const content: View = List<String>({
    items: move () => items.get(),
    key: (in item: String): String => copy item,
    row: (item: @thread(main) () => String): View => Text({ value: move (): String => item() }),
  });
  let tree = WindowTree.create(window, rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  tree.start();
  rt.flush();
  tree.arrange();
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  if (native == null) return;
  const root = native.contentView;
  if (root == null) return;
  const table = tableIn(root);
  if (table == null) return;
  const scroll = table.enclosingScrollView;
  if (scroll == null) return;
  const clip = scroll.contentView;
  table.scrollRowToVisible(900);
  native.layoutIfNeeded();
  native.layoutIfNeeded();
  let jumps: i32 = 0;
  let steps: i32 = 0;
  while (steps < 150) {
    const shown = table.rowsInRect(clip.bounds);
    const row = isize(shown.location + shown.length / 2);
    const before = table.rectOfRow(row).origin.y - clip.bounds.origin.y;
    clip.scrollToPoint(WebKit.NSMakePoint(0, clip.bounds.origin.y - 120));
    scroll.reflectScrolledClipView(clip);
    native.layoutIfNeeded();
    const after = table.rectOfRow(row).origin.y - clip.bounds.origin.y;
    if (after < 400 && (after - before < 119.5 || after - before > 120.5)) jumps = jumps + 1;
    steps = steps + 1;
  }
  expect(jumps).toEqual(0);
}

// How much of the table's row is out of sight, over the top or under the bottom.
@thread(main)
function hidden(in table: WebKit.NSTableView, row: isize): f64 {
  const shown = table.visibleRect;
  const own = table.rectOfRow(row);
  const over = shown.origin.y - own.origin.y;
  const under = own.origin.y + own.size.height - shown.origin.y - shown.size.height;
  const most = over > under ? over : under;
  return most > 0 ? most : 0;
}

// A list of `count` rows, of one height or as tall as the 1 to 5 lines in them,
// under a field with the keyboard: the app selects rows, and the user scrolls.
// What went wrong, or "".
@thread(main)
function selectsFar(tall: f32, titles: boolean, count: usize): String {
  const options = Window({ title: () => "", width: 300, height: 400, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const rt = new Runtime(RuntimeOptions());
  let all = Array<String>();
  while (all.length < count) {
    let text = `${all.length}`;
    let line = all.length * 37 % 5;
    while (line > 0) {
      text = `${text}\nline`;
      line = line - 1;
    }
    all.push(text);
  }
  const names = copy all;
  const items = rt.signal(all);
  const picked = rt.signal<Option<String>>(Option.some(copy names[count / 2]));
  const content: View = Column({ children: Array<View>(TextField({ value: rt.signal("") }), List<String>({
    items: move () => items.get(),
    key: (in item: String): String => copy item,
    row: (item: @thread(main) () => String): View => Text({ value: move (): String => item() }),
    rowHeight: tall,
    section: move (in item: String): String => titles ? item.copyBytes(0, 1) : "",
    selection: picked,
  })) });
  let tree = WindowTree.create(window, rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  tree.start();
  rt.flush();
  tree.arrange();
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  if (native == null) return "no list";
  const root = native.contentView;
  if (root == null) return "no list";
  const table = tableIn(root);
  if (table == null) return "no list";
  const scroll = table.enclosingScrollView;
  if (scroll == null) return "no list";
  const clip = scroll.contentView;
  // The one it starts with, and still once AppKit has laid its rows out.
  native.layoutIfNeeded();
  if (table.selectedRow < isize(count / 2) || hidden(table, table.selectedRow) >= 1) return "the first one is out of sight";

  let fields = Array<WebKit.NSView>();
  labelsIn(root, inout fields);
  native.makeFirstResponder(fields[0]);
  const keyboard = native.firstResponder;
  if (keyboard == null || keyboard == table || keyboard == native) return "the field has no keyboard";
  const places = Array<usize>(count - 1, 3, count / 3, count / 3 + 2, count / 3 - 30, count / 3 + 40, 0);
  for (const place of places) {
    const before = clip.bounds.origin.y;
    picked.set(Option.some(copy names[place]));
    rt.flush();
    tree.arrange();
    native.layoutIfNeeded();
    const row = table.selectedRow;
    if (hidden(table, row) >= 1) return `row ${row} is out of sight`;
    // As little as it takes: the row is at the edge it came in at.
    const own = table.rectOfRow(row);
    const top = own.origin.y - clip.bounds.origin.y;
    const under = clip.bounds.size.height - top - own.size.height;
    const moved = clip.bounds.origin.y - before;
    if (moved != 0 && top >= 24 && under >= 24) return `row ${row} came too far`;
  }
  if (native.firstResponder != keyboard) return "the keyboard went elsewhere";

  // The user scrolls away, and stays there as items come and change.
  clip.scrollToPoint(WebKit.NSMakePoint(0, 2000));
  scroll.reflectScrolledClipView(clip);
  native.layoutIfNeeded();
  const away = clip.bounds.origin.y;
  let more = copy names;
  more.push("new");
  items.set(more);
  rt.flush();
  tree.arrange();
  native.layoutIfNeeded();
  if (clip.bounds.origin.y != away) return "a new item pulled the list back";
  // The user picks the row that's half in sight at the top.
  const half = table.rowAtPoint(WebKit.NSMakePoint(10, away));
  clip.scrollToPoint(WebKit.NSMakePoint(0, table.rectOfRow(half).origin.y + 10));
  scroll.reflectScrolledClipView(clip);
  native.layoutIfNeeded();
  const there = clip.bounds.origin.y;
  table.selectRowIndexes(WebKit.NSIndexSet.indexSetWithIndex(usize(half)), byExtendingSelection: false);
  rt.flush();
  tree.arrange();
  native.layoutIfNeeded();
  if (table.selectedRow != half || hidden(table, half) < 5 || clip.bounds.origin.y != there) return "the user's pick moved the list";
  return "";
}

@thread(main)
test "a macOS list scrolls to the row the app selects, as little as it takes, and leaves the keyboard and the user's scroll" {
  expect(selectsFar(24, false, 10000)).toEqual("");
  expect(selectsFar(24, true, 1000)).toEqual("");
  expect(selectsFar(0, false, 10000)).toEqual("");
  expect(selectsFar(0, true, 1000)).toEqual("");
}

// What a window does once the user has done something: the signals settle.
@thread(main)
function flushing(rt: Runtime): @thread(main) () => void {
  return move (): void => rt.flush();
}

// The right arrow key, as the app gets it: a view's onKey hears it first.
@thread(main)
function pressRight(native: WebKit.NSWindow): void {
  const event = WebKit.NSEvent.keyEventWithType(WebKit.NSEventTypeKeyDown, location: WebKit.NSMakePoint(0, 0),
    modifierFlags: 0, timestamp: 0, windowNumber: native.windowNumber, context: null,
    characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 124);
  if (event != null) WebKit.NSApplication.sharedApplication.sendEvent(event);
}

@thread(main)
test "a macOS tree opens and closes with its arrow keys, selects no titles, and tells each row's level" {
  const options = Window({ title: () => "", width: 300, height: 400, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const rt = new Runtime(RuntimeOptions());
  const picked = rt.signal(Array<String>("src"));
  const open = rt.signal(Array<String>());
  const content: View = List<String>({
    items: () => Array<String>("src", "notes"),
    key: (in item: String): String => copy item,
    section: (in item: String): String => item == "src" ? "Project" : "Recent",
    hasChildren: (in item: String): boolean => item == "src",
    childrenOf: (in item: String): Array<String> => Array<String>("src/a", "src/b"),
    open: open,
    row: (item: @thread(main) () => String): View => Text({ value: move (): String => item() }),
    selections: picked,
  });
  let tree = WindowTree.create(window, rt, flushing(rt), (): void => {});
  tree.mountContent(in content);
  tree.start();
  rt.flush();
  tree.arrange();
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  const root = native.contentView;
  if (root == null) return;
  const table = tableIn(root);
  expect(table != null).toEqual(true);
  if (table == null) return;
  native.makeFirstResponder(table);
  // Project, src, Recent, notes.
  expect(table.numberOfRows).toEqual(4);

  pressRight(native);
  rt.flush();
  tree.arrange();
  let keys = open.peek();
  expect(joined(in keys)).toEqual("src");
  expect(table.numberOfRows).toEqual(6);
  const folder = table.rowViewAtRow(1, makeIfNecessary: true);
  const file = table.rowViewAtRow(2, makeIfNecessary: true);
  expect(folder != null && file != null).toEqual(true);
  if (folder == null || file == null) return;
  expect(folder.accessibilityDisclosureLevel()).toEqual(0);
  expect(folder.isAccessibilityDisclosed()).toEqual(true);
  expect(file.accessibilityDisclosureLevel()).toEqual(1);

  pressRight(native);
  rt.flush();
  keys = picked.peek();
  expect(joined(in keys)).toEqual("src/a");
  expect(table.selectedRow).toEqual(2);
  table.selectAll(null);
  rt.flush();
  keys = picked.peek();
  expect(joined(in keys)).toEqual("src src/a src/b notes");
}
