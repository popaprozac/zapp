// macOS only: AppKit's run loop is what lets the work on other threads come
// back to a test.
import AppKit from "AppKit/AppKit.h";
import fs from "std/fs";
import { expect } from "std/test";
import { Signal } from "signals";
import { App, schedule, signal } from "zapp";
import { MessageOptions } from "zapp/dialog";
import { MenuEntry } from "zapp/menu";
import { ShellError } from "zapp/shell";
import { WindowRef } from "zapp/window";
import { Change } from "../document.zs";
import { Edit, Editors, Kept, Rewrite } from "../editors.zs";
import { Kind, nameOf } from "../files.zs";

// Stands in for the user, who presses `press` in each sheet.
class User {
  press: usize;
  asked: String;
  remembered: i32;
  rewritten: String;
}

// The tests' own Trash.
function trashed(in path: String): String {
  return made(`trash-${nameOf(path)}`);
}

@thread(main)
function start(user: User, kept: Signal<Kept>): Editors {
  return Editors.create(
    new WindowRef(),
    async move (options: MessageOptions): Option<usize> => {
      let to = user;
      to.asked = copy options.message;
      return Option.some(to.press);
    },
    move (path: String): void => {
      let to = user;
      to.remembered = to.remembered + 1;
    },
    (path: String): void throws ShellError => {
      const to = trashed(path);
      const emptied = attempt fs.deleteTree(to);   // from the last run
      match (attempt fs.replace(path, to)) {
        success => {}
        failure(problem) => throw ShellError({ message: problem });
      }
    },
    signal(""),
    signal(Array<String>()),
    kept,
    signal(0.5)
  );
}

function made(name: String): String {
  const folder = "build/editors-test";
  match (attempt fs.createDirectories(folder)) {
    success => {}
    failure(_) => {}   // the checks after it see that
  }
  return `${folder}/${name}`;
}

function put(in path: String, in text: String): void {
  match (attempt fs.writeText(path, text)) {
    success => {}
    failure(_) => {}   // the checks after it see that
  }
}

function textOf(in path: String): String {
  return match (attempt fs.readText(path)) {
    success(text) => text;
    failure(problem) => problem;
  };
}

// The tabs, with the one that shows in brackets and a * for unsaved, then the
// sidebar's row.
@thread(main)
function seen(editors: Editors): String {
  const tabs = editors.tabs.peek();
  const shown = editors.shown.peek();
  const picked = editors.picked.peek();
  let all = "";
  for (const tab of tabs) {
    const name = tab.unsaved ? `${tab.name}*` : copy tab.name;
    all = tab.file == shown ? `${all}[${name}] ` : `${all}${name} `;
  }
  return `${all}| ${picked ?? "none"}`;
}

// The tabs of each side, with a > before those of the active one.
@thread(main)
function seenOnSides(editors: Editors): String {
  const sides = editors.sides.peek();
  const active = editors.active.peek();
  let all = "";
  for (const side of sides) {
    const tabs = side.tabs.peek();
    const shown = side.shown.peek();
    if (all != "") all = `${all}|| `;
    if (side.number == active) all = `${all}> `;
    for (const tab of tabs) {
      const name = tab.unsaved ? `${tab.name}*` : copy tab.name;
      all = tab.file == shown ? `${all}[${name}] ` : `${all}${name} `;
    }
  }
  return all;
}

@thread(main)
function sidesBecome(in app: App, editors: Editors, in expected: String): String {
  let turns = 0;
  turn(app);
  while ((seenOnSides(editors) != expected || editors.busy) && turns < 200) {
    turn(app);
    turns = turns + 1;
  }
  return seenOnSides(editors);
}

@thread(main)
function turn(in app: App): void {
  AppKit.NSRunLoop.currentRunLoop.runUntilDate(AppKit.NSDate.dateWithTimeIntervalSinceNow(0.01));
  const runtime = app.runtime();
  runtime.flush();
}

// Waits until the tabs are as expected and no work on a file is left. Gives
// the tabs, which aren't as expected if that took too long.
@thread(main)
function becomes(in app: App, editors: Editors, in expected: String): String {
  let turns = 0;
  turn(app);
  while ((seen(editors) != expected || editors.busy) && turns < 200) {
    turn(app);
    turns = turns + 1;
  }
  return seen(editors);
}

// Waits for the search in the folder, and gives what it says if that takes too long.
@thread(main)
function finds(in app: App, editors: Editors, in expected: String): String {
  let turns = 0;
  turn(app);
  while (editors.search.outcome() != expected && turns < 200) {
    turn(app);
    turns = turns + 1;
  }
  return editors.search.outcome();
}

// The user goes to another app and comes back.
@thread(main)
function leaveAndReturn(in app: App, editors: Editors): void {
  editors.front.set(false);
  turn(app);
  editors.front.set(true);
  turn(app);
}

@thread(main)
function type(editors: Editors, file: i32, start: i32, end: i32, insert: String): boolean {
  const { turn } = editors.text(file);
  return editors.edit(Edit({ file: file, turn: turn, changes: Array<Change>(Change({ start: start, end: end, insert: insert })) }));
}

@thread(main)
function pageText(editors: Editors, file: i32): String {
  const { text } = editors.text(file);
  return text;
}

// What the next start would have.
@thread(main)
function keptNames(kept: Signal<Kept>): String {
  const { files, shown } = kept.peek();
  let all = "";
  for (const path of files) {
    all = `${all}${nameOf(path)} `;
  }
  return `${all}| ${nameOf(shown)}`;
}

// The page gets a file's text.
@thread(main)
function load(editors: Editors, file: i32): void {
  schedule(async move (): void => await editors.load(file));
}

// Waits for a file's text, and gives what there is if it takes too long.
@thread(main)
function textBecomes(in app: App, editors: Editors, file: i32, in expected: String): String {
  let turns = 0;
  while (pageText(editors, file) != expected && turns < 200) {
    turn(app);
    turns = turns + 1;
  }
  return pageText(editors, file);
}

// One app for the whole file: a process makes one.
@thread(main)
test "files open, save, meet other programs' changes, and close" {
  let app = App.create();
  let user = new User({ press: 2, asked: "", remembered: 0, rewritten: "" });
  const kept = signal(Kept());
  const editors = start(user, kept);
  const hears = user;
  const subscription = editors.rewrites.listen(move (in rewrite: Rewrite): void => {
    let to = hears;
    to.rewritten = `${rewrite.file}`;
    for (const change of rewrite.changes) {
      to.rewritten = `${to.rewritten} ${change.start}-${change.end} "${change.insert}"`;
    }
  });
  const one = made("one.ts");
  const two = made("two.ts");
  const three = made("three.ts");
  put(one, "one\n");
  put(two, "two\r\n");
  put(three, "three\n");
  expect(becomes(app, editors, "| none")).toEqual("| none");

  // The last one shows, and one that's open already isn't opened twice.
  editors.open(Array<String>(copy one, copy two, copy three));
  expect(becomes(app, editors, "one.ts two.ts [three.ts] | 3")).toEqual("one.ts two.ts [three.ts] | 3");
  editors.open(Array<String>(copy one));
  expect(becomes(app, editors, "[one.ts] two.ts three.ts | 1")).toEqual("[one.ts] two.ts three.ts | 1");
  expect(user.remembered).toEqual(3);

  // A folder goes to the sidebar, where the file that shows is selected.
  editors.open(Array<String>("build/editors-test"));
  expect(becomes(app, editors, "[one.ts] two.ts three.ts | 1")).toEqual("[one.ts] two.ts three.ts | 1");
  expect(editors.folder.root.peek()).toEqual("build/editors-test");
  editors.press(2);
  expect(becomes(app, editors, "one.ts [two.ts] three.ts | 2")).toEqual("one.ts [two.ts] three.ts | 2");
  expect(editors.folder.picked.peek() ?? "none").toEqual(two);
  editors.openRow(copy one);
  expect(becomes(app, editors, "[one.ts] two.ts three.ts | 1")).toEqual("[one.ts] two.ts three.ts | 1");

  // Asked for again, its tab comes back into view, as the user may have scrolled away.
  const seeks = editors.at.seeks;
  expect(seeks.peek()).toEqual(true);
  editors.press(1);
  const runtime = app.runtime();
  runtime.flush();
  expect(seeks.peek()).toEqual(false);
  let turns = 0;
  while (!seeks.peek() && turns < 200) {
    turn(app);
    turns = turns + 1;
  }
  expect(seeks.peek()).toEqual(true);

  // A search looks in the folder's files, and in the text here for one that
  // isn't saved. A line of its results shows in its file.
  expect(type(editors, 1, 0, 0, "a three, ")).toEqual(true);
  editors.showSearch();
  editors.search.text.set("Three");
  expect(finds(app, editors, "2 matches in 2 files")).toEqual("2 matches in 2 files");
  expect(editors.search.typing.peek()).toEqual(true);
  editors.openResult(`${one}:1:2`);
  editors.openResult(`${three}:1:0`);
  expect(becomes(app, editors, "one.ts* two.ts [three.ts] | 3")).toEqual("one.ts* two.ts [three.ts] | 3");
  const spot = editors.spot.peek();
  expect(`${spot.file}: ${spot.line}:${spot.column}+${spot.length}, ${spot.turn}`).toEqual("3: 1:0+5, 2");
  expect(type(editors, 1, 0, 9, "")).toEqual(true);
  expect(becomes(app, editors, "one.ts two.ts [three.ts] | 3")).toEqual("one.ts two.ts [three.ts] | 3");
  leaveAndReturn(app, editors);
  expect(finds(app, editors, "1 match in 1 file")).toEqual("1 match in 1 file");

  // Replacing: an open file gets it in its text, each match by itself. One that
  // isn't saved gets it there only, and the others on the disk too.
  const closed = made("closed.ts");
  put(closed, "three\n");
  put(two, "three, two, three\r\n");
  expect(type(editors, 1, 0, 0, "a three, ")).toEqual(true);
  leaveAndReturn(app, editors);
  const search = editors.search;
  expect(finds(app, editors, "5 matches in 4 files")).toEqual("5 matches in 4 files");
  expect(search.canReplace()).toEqual(false);   // it's just a search
  search.replacement.set("3");
  search.leaveOut(copy three);
  turn(app);
  expect(search.canReplace()).toEqual(true);
  editors.replaceAll();
  const replaced = "Replaced 4 in 3 files";
  expect(finds(app, editors, replaced)).toEqual(replaced);
  expect(pageText(editors, 1)).toEqual("a 3, one\n");
  expect(textOf(one)).toEqual("one\n");
  expect(textOf(two)).toEqual("3, two, 3\r\n");
  expect(textOf(closed)).toEqual("3\n");
  expect(textOf(three)).toEqual("three\n");
  expect(user.rewritten).toEqual("2 0-5 \"3\" 12-17 \"3\"");
  expect(becomes(app, editors, "one.ts* two.ts [three.ts] | 3")).toEqual("one.ts* two.ts [three.ts] | 3");
  expect(search.previews()).toEqual(false);

  // The undo leaves a file that has something else by now, and says so.
  put(closed, "3 and more\n");
  editors.undoReplace();
  expect(finds(app, editors, "3 in 2 files")).toEqual("3 in 2 files");
  expect(pageText(editors, 1)).toEqual("a three, one\n");
  expect(textOf(two)).toEqual("three, two, three\r\n");
  expect(textOf(closed)).toEqual("3 and more\n");
  expect(user.rewritten).toEqual("2 0-1 \"three\" 8-9 \"three\"");

  // A replacement that's typed later can't undo it, and an empty one deletes
  // only after the command for it.
  editors.replaceAll();
  expect(finds(app, editors, "Replaced 3 in 2 files")).toEqual("Replaced 3 in 2 files");
  search.replacement.set("");
  turn(app);
  expect(search.previews()).toEqual(false);
  editors.undoReplace();
  turn(app);
  expect(textOf(two)).toEqual("3, two, 3\r\n");
  search.text.set("3, ");
  expect(finds(app, editors, "2 matches in 2 files")).toEqual("2 matches in 2 files");
  expect(search.canReplace()).toEqual(false);
  editors.startSearch(true);
  turn(app);
  expect(search.canReplace()).toEqual(true);
  editors.replaceAll();
  expect(finds(app, editors, "Deleted 2 in 2 files")).toEqual("Deleted 2 in 2 files");
  expect(textOf(two)).toEqual("two, 3\r\n");
  expect(pageText(editors, 1)).toEqual("a one\n");

  // The results follow what's typed in the text, once the user pauses.
  search.text.set("Three");
  expect(finds(app, editors, "1 in 1 file")).toEqual("1 in 1 file");
  expect(type(editors, 1, 0, 0, "three ")).toEqual(true);
  expect(finds(app, editors, "2 in 2 files")).toEqual("2 in 2 files");
  expect(type(editors, 1, 0, 8, "")).toEqual(true);
  expect(becomes(app, editors, "one.ts two.ts [three.ts] | 3")).toEqual("one.ts two.ts [three.ts] | 3");
  put(two, "two\r\n");
  put(closed, "");
  leaveAndReturn(app, editors);
  expect(finds(app, editors, "1 in 1 file")).toEqual("1 in 1 file");

  // The tree has its turn, and the search is as it was, but for what changed.
  editors.showFiles();
  put(two, "two\r\nthree\r\n");
  leaveAndReturn(app, editors);
  expect(editors.search.shown.peek()).toEqual(false);
  expect(editors.search.outcome()).toEqual("1 match in 1 file");
  editors.showSearch();
  expect(editors.search.text.peek()).toEqual("Three");
  expect(finds(app, editors, "2 matches in 2 files")).toEqual("2 matches in 2 files");
  put(two, "two\r\n");
  leaveAndReturn(app, editors);
  expect(finds(app, editors, "1 match in 1 file")).toEqual("1 match in 1 file");
  editors.folder.close();
  expect(finds(app, editors, "")).toEqual("");
  expect(editors.search.text.peek()).toEqual("");
  expect(editors.search.shown.peek()).toEqual(false);

  // The sidebar and the keys pick files too, and a click beside the rows doesn't.
  editors.picked.set(Option.some("2"));
  expect(becomes(app, editors, "one.ts [two.ts] three.ts | 2")).toEqual("one.ts [two.ts] three.ts | 2");
  editors.step(1);
  expect(becomes(app, editors, "one.ts two.ts [three.ts] | 3")).toEqual("one.ts two.ts [three.ts] | 3");
  editors.step(1);
  expect(becomes(app, editors, "[one.ts] two.ts three.ts | 1")).toEqual("[one.ts] two.ts three.ts | 1");
  editors.step(-1);
  expect(becomes(app, editors, "one.ts two.ts [three.ts] | 3")).toEqual("one.ts two.ts [three.ts] | 3");
  editors.picked.set(Option.none);
  expect(becomes(app, editors, "one.ts two.ts [three.ts] | 3")).toEqual("one.ts two.ts [three.ts] | 3");

  // The list to go to a file starts with the one from before, and runs commands
  // too. It closes as the text gets the keyboard.
  const ran = signal(0);
  editors.takeCommands(Array<MenuEntry>(MenuEntry({ title: () => "Count", onSelect: move () => ran.set(ran.peek() + 1) })));
  editors.startJump();
  turn(app);
  expect(editors.jump.open.peek()).toEqual(true);
  expect(editors.jump.picked.peek()).toEqual(one);
  editors.takeJump(copy one);
  expect(becomes(app, editors, "[one.ts] two.ts three.ts | 1")).toEqual("[one.ts] two.ts three.ts | 1");
  expect(editors.jump.open.peek()).toEqual(false);
  expect(editors.typing.peek()).toEqual(true);
  editors.startJump();
  turn(app);
  expect(editors.jump.picked.peek()).toEqual(three);
  editors.jump.text.set("cou");
  turn(app);
  editors.takeJump(editors.jump.picked.peek());
  turn(app);
  turn(app);
  expect(ran.peek()).toEqual(1);
  editors.typing.set(false);   // as the field does when it gets the keyboard
  editors.startJump();
  turn(app);
  editors.press(3);
  expect(becomes(app, editors, "one.ts two.ts [three.ts] | 3")).toEqual("one.ts two.ts [three.ts] | 3");
  expect(editors.jump.open.peek()).toEqual(false);
  editors.startJump();
  turn(app);
  editors.startJump();
  turn(app);
  expect(editors.jump.open.peek()).toEqual(false);

  // Typing marks a file, and undoing it takes the mark away.
  expect(type(editors, 1, 3, 3, "!")).toEqual(true);
  expect(becomes(app, editors, "one.ts* two.ts [three.ts] | 3")).toEqual("one.ts* two.ts [three.ts] | 3");
  expect(type(editors, 1, 3, 4, "")).toEqual(true);
  expect(becomes(app, editors, "one.ts two.ts [three.ts] | 3")).toEqual("one.ts two.ts [three.ts] | 3");

  // A save keeps the file's own line ends.
  expect(pageText(editors, 2)).toEqual("two\n");
  expect(type(editors, 2, 4, 4, "more\n")).toEqual(true);
  editors.press(2);
  expect(becomes(app, editors, "one.ts [two.ts*] three.ts | 2")).toEqual("one.ts [two.ts*] three.ts | 2");
  editors.save();
  expect(becomes(app, editors, "one.ts [two.ts] three.ts | 2")).toEqual("one.ts [two.ts] three.ts | 2");
  expect(textOf(two)).toEqual("two\r\nmore\r\n");
  expect(user.asked).toEqual("");

  // Another program's change loads by itself, and an edit from before it doesn't fit.
  put(one, "one and a half\n");
  leaveAndReturn(app, editors);
  expect(becomes(app, editors, "one.ts [two.ts] three.ts | 2")).toEqual("one.ts [two.ts] three.ts | 2");
  expect(user.rewritten).toEqual("1 3-3 \" and a half\"");
  expect(pageText(editors, 1)).toEqual("one and a half\n");
  expect(editors.edit(Edit({ file: 1, turn: 0, changes: Array<Change>(Change({ start: 0, end: 0, insert: "x" })) }))).toEqual(false);
  expect(becomes(app, editors, "one.ts [two.ts] three.ts | 2")).toEqual("one.ts [two.ts] three.ts | 2");

  // With changes on both sides nothing is lost: Cancel leaves both as they are.
  expect(type(editors, 1, 0, 0, "my ")).toEqual(true);
  put(one, "theirs\n");
  leaveAndReturn(app, editors);
  editors.press(1);
  editors.save();
  expect(becomes(app, editors, "[one.ts*] two.ts three.ts | 1")).toEqual("[one.ts*] two.ts three.ts | 1");
  expect(user.asked).toEqual("Another program changed “one.ts”");
  expect(textOf(one)).toEqual("theirs\n");
  expect(pageText(editors, 1)).toEqual("my one and a half\n");

  // Keep Mine.
  user.press = 0;
  editors.save();
  expect(becomes(app, editors, "[one.ts] two.ts three.ts | 1")).toEqual("[one.ts] two.ts three.ts | 1");
  expect(textOf(one)).toEqual("my one and a half\n");

  // Load Theirs.
  user.press = 1;
  expect(type(editors, 1, 0, 3, "")).toEqual(true);
  put(one, "theirs again\n");
  expect(becomes(app, editors, "[one.ts*] two.ts three.ts | 1")).toEqual("[one.ts*] two.ts three.ts | 1");
  editors.save();
  expect(becomes(app, editors, "[one.ts] two.ts three.ts | 1")).toEqual("[one.ts] two.ts three.ts | 1");
  expect(pageText(editors, 1)).toEqual("theirs again\n");
  expect(textOf(one)).toEqual("theirs again\n");

  // A changed file asks before it closes. Cancel keeps it.
  user.press = 2;
  expect(type(editors, 1, 0, 0, "x")).toEqual(true);
  editors.press(3);
  editors.close(1);
  expect(becomes(app, editors, "[one.ts*] two.ts three.ts | 1")).toEqual("[one.ts*] two.ts three.ts | 1");
  expect(user.asked).toEqual("Save the changes to “one.ts”?");
  // Don't Save closes it, with its neighbor next.
  user.press = 1;
  editors.close(1);
  expect(becomes(app, editors, "[two.ts] three.ts | 2")).toEqual("[two.ts] three.ts | 2");
  expect(textOf(one)).toEqual("theirs again\n");
  // Save writes it first.
  user.press = 0;
  expect(type(editors, 2, 0, 3, "2")).toEqual(true);
  editors.close(2);
  expect(becomes(app, editors, "[three.ts] | 3")).toEqual("[three.ts] | 3");
  expect(textOf(two)).toEqual("2\r\nmore\r\n");

  // A file that's gone keeps its text here, and saving makes it again.
  remove(three);
  leaveAndReturn(app, editors);
  expect(type(editors, 3, 0, 0, "x")).toEqual(true);
  expect(becomes(app, editors, "[three.ts*] | 3")).toEqual("[three.ts*] | 3");
  editors.save();
  expect(becomes(app, editors, "[three.ts] | 3")).toEqual("[three.ts] | 3");
  expect(textOf(three)).toEqual("xthree\n");

  editors.close(3);
  expect(becomes(app, editors, "| none")).toEqual("| none");
  editors.step(1);
  expect(becomes(app, editors, "| none")).toEqual("| none");
  expect(keptNames(kept)).toEqual("| ");

  // The next start has the same files, in the same order, before any is read.
  put(one, "one\n");
  put(two, "two\n");
  put(three, "three\n");
  editors.open(Array<String>(copy one, copy two, copy three));
  expect(becomes(app, editors, "one.ts two.ts [three.ts] | 6")).toEqual("one.ts two.ts [three.ts] | 6");
  editors.press(5);
  expect(becomes(app, editors, "one.ts [two.ts] three.ts | 5")).toEqual("one.ts [two.ts] three.ts | 5");
  expect(keptNames(kept)).toEqual("one.ts two.ts three.ts | two.ts");
  user.remembered = 0;
  user.asked = "";
  const next = start(user, kept);
  expect(seen(next)).toEqual("one.ts [two.ts] three.ts | 2");
  expect(pageText(next, 2)).toEqual("");
  next.startJump();   // the other tabs count as last open
  turn(app);
  expect(next.jump.picked.peek()).toEqual(three);
  next.stopJump();
  turn(app);

  // A save before it's read leaves the file as it is.
  next.save();
  leaveAndReturn(app, next);
  expect(becomes(app, next, "one.ts [two.ts] three.ts | 2")).toEqual("one.ts [two.ts] three.ts | 2");
  expect(textOf(two)).toEqual("two\n");
  expect(user.asked).toEqual("");

  // It's read when the page wants it, and the others aren't.
  load(next, 2);
  expect(textBecomes(app, next, 2, "two\n")).toEqual("two\n");
  expect(pageText(next, 1)).toEqual("");
  expect(type(next, 2, 0, 0, "x")).toEqual(true);
  load(next, 2);   // as after a page that went away: what was typed stays
  expect(becomes(app, next, "one.ts [two.ts*] three.ts | 2")).toEqual("one.ts [two.ts*] three.ts | 2");
  expect(textBecomes(app, next, 2, "xtwo\n")).toEqual("xtwo\n");
  next.save();
  expect(becomes(app, next, "one.ts [two.ts] three.ts | 2")).toEqual("one.ts [two.ts] three.ts | 2");
  expect(textOf(two)).toEqual("xtwo\n");
  expect(user.remembered).toEqual(1);   // by the save

  // One that can't be read any more closes when it shows.
  put(three, "");
  match (attempt fs.saveBytes(three, Array<u8>(0))) {
    success => {}
    failure(_) => {}   // the checks after it see that
  }
  next.press(3);
  load(next, 3);
  expect(becomes(app, next, "one.ts [two.ts] | 2")).toEqual("one.ts [two.ts] | 2");
  expect(textOf(three).byteLength).toEqual(1);

  // Those gone by the next start aren't there, and the one beside shows.
  remove(two);
  const last = start(user, kept);
  expect(becomes(app, last, "[one.ts] | 1")).toEqual("[one.ts] | 1");
  expect(keptNames(kept)).toEqual("one.ts | one.ts");

  // Side by side. What's before a || is the left side, and > is before the active one's.
  const keptBoth = signal(Kept());
  const both = start(user, keptBoth);
  user.press = 2;
  user.asked = "";
  put(one, "one\n");
  remove(two);
  put(two, "two\n");
  remove(three);
  put(three, "three\n");
  both.toggleSides();   // nothing to show there yet
  both.open(Array<String>(copy one, copy two, copy three));
  expect(sidesBecome(app, both, "> one.ts two.ts [three.ts] ")).toEqual("> one.ts two.ts [three.ts] ");
  both.press(2);

  // The second side starts with the file that shows, and files open on the
  // side that has the keyboard.
  both.toggleSides();
  expect(sidesBecome(app, both, "one.ts [two.ts] three.ts || > [two.ts] ")).toEqual("one.ts [two.ts] three.ts || > [two.ts] ");
  both.open(Array<String>(copy one));
  expect(sidesBecome(app, both, "one.ts [two.ts] three.ts || > two.ts [one.ts] ")).toEqual("one.ts [two.ts] three.ts || > two.ts [one.ts] ");
  expect(seen(both)).toEqual("[one.ts] two.ts three.ts | 1");

  // One text, so both tabs have the mark, and closing one of them doesn't ask.
  expect(type(both, 2, 0, 0, "x")).toEqual(true);
  expect(sidesBecome(app, both, "one.ts [two.ts*] three.ts || > two.ts* [one.ts] ")).toEqual("one.ts [two.ts*] three.ts || > two.ts* [one.ts] ");
  const right = both.at;
  both.closeTab(right, 2);
  expect(sidesBecome(app, both, "one.ts [two.ts*] three.ts || > [one.ts] ")).toEqual("one.ts [two.ts*] three.ts || > [one.ts] ");
  expect(user.asked).toEqual("");

  // The commands are for the side the user went to.
  both.goToSide(1);
  both.step(1);
  expect(sidesBecome(app, both, "> one.ts two.ts* [three.ts] || [one.ts] ")).toEqual("> one.ts two.ts* [three.ts] || [one.ts] ");
  const left = both.at;
  both.move(left, 3);
  expect(sidesBecome(app, both, "one.ts [two.ts*] || > one.ts [three.ts] ")).toEqual("one.ts [two.ts*] || > one.ts [three.ts] ");
  const { sides, active } = both.pageSides();
  expect(`${sides.length} ${sides[1].name} ${sides[1].file} ${sides[1].files.length} ${active}`).toEqual("2 three.ts 3 2 3");

  // The next start has both.
  const again = start(user, keptBoth);
  expect(sidesBecome(app, again, "one.ts [two.ts] || > one.ts [three.ts] ")).toEqual("one.ts [two.ts] || > one.ts [three.ts] ");
  expect(again.files.length).toEqual(3);

  // A changed file shows where it's open as it asks.
  both.close(2);
  expect(sidesBecome(app, both, "> one.ts [two.ts*] || one.ts [three.ts] ")).toEqual("> one.ts [two.ts*] || one.ts [three.ts] ");
  expect(user.asked).toEqual("Save the changes to “two.ts”?");
  user.press = 1;
  both.close(2);
  expect(sidesBecome(app, both, "> [one.ts] || one.ts [three.ts] ")).toEqual("> [one.ts] || one.ts [three.ts] ");

  // A side goes with its last tab, and its file stays open on the other.
  both.closeCurrent();
  expect(sidesBecome(app, both, "> one.ts [three.ts] ")).toEqual("> one.ts [three.ts] ");

  // Back to one side, no tab is lost.
  both.move(both.at, 1);
  expect(sidesBecome(app, both, "[three.ts] || > [one.ts] ")).toEqual("[three.ts] || > [one.ts] ");
  both.otherSide();
  expect(sidesBecome(app, both, "> [three.ts] || [one.ts] ")).toEqual("> [three.ts] || [one.ts] ");
  both.otherSide();
  both.toggleSides();
  expect(sidesBecome(app, both, "> three.ts [one.ts] ")).toEqual("> three.ts [one.ts] ");
  const { right: keptRight } = keptBoth.peek();
  expect(keptRight.length).toEqual(0);

  // Closing the files one by one leaves one empty side.
  both.toggleSides();
  both.close(1);
  expect(sidesBecome(app, both, "> [three.ts] ")).toEqual("> [three.ts] ");
  both.close(3);
  expect(sidesBecome(app, both, "> ")).toEqual("> ");
  expect(both.shown.peek()).toEqual(0);

  // A file made in the tree opens, also in a folder that's made for it.
  const top = made("tree");
  const emptied = attempt fs.deleteTree(top);
  const filled = attempt fs.createDirectories(`${top}/web`);
  put(`${top}/a.ts`, "a\n");
  put(`${top}/web/c.ts`, "c\n");
  const tree = start(user, signal(Kept()));
  tree.folder.start(copy top);
  tree.open(Array<String>(`${top}/a.ts`, `${top}/web/c.ts`));
  expect(becomes(app, tree, "a.ts [c.ts] | 2")).toEqual("a.ts [c.ts] | 2");
  named(app, tree, Kind.file, top, "icons/new.ts");
  tree.takeName(false);
  expect(becomes(app, tree, "a.ts c.ts [new.ts] | 3")).toEqual("a.ts c.ts [new.ts] | 3");
  expect(textOf(`${top}/icons/new.ts`)).toEqual("");
  expect(tree.folder.naming.at).toEqual("");

  // A name that's taken keeps the field. It's dropped when the keyboard leaves.
  named(app, tree, Kind.rename, `${top}/a.ts`, "web");
  tree.takeName(false);
  expect(becomes(app, tree, "a.ts c.ts [new.ts] | 3")).toEqual("a.ts c.ts [new.ts] | 3");
  expect(tree.folder.naming.problem.peek()).toEqual("“web” is already there");
  tree.takeName(true);
  expect(tree.folder.naming.at).toEqual("");
  named(app, tree, Kind.file, top, " ");
  tree.takeName(false);
  turn(app);
  expect(tree.folder.naming.problem.peek()).toEqual("Type a name first");
  tree.takeName(true);
  expect(tree.folder.naming.at).toEqual("");
  // One that isn't in the tree, as the disk knows, too.
  named(app, tree, Kind.file, top, ".DS_Store");
  put(`${top}/.DS_Store`, "");
  tree.takeName(false);
  expect(becomes(app, tree, "a.ts c.ts [new.ts] | 3")).toEqual("a.ts c.ts [new.ts] | 3");
  expect(tree.folder.naming.problem.peek()).toEqual("“.DS_Store” is already there");
  tree.dropName();

  // A file that's renamed keeps its tab and what isn't saved, and is saved
  // under its new name.
  expect(type(tree, 1, 0, 0, "b")).toEqual(true);
  named(app, tree, Kind.rename, `${top}/a.ts`, "b.ts");
  tree.takeName(true);
  expect(becomes(app, tree, "b.ts* c.ts [new.ts] | 3")).toEqual("b.ts* c.ts [new.ts] | 3");
  expect(fs.exists(`${top}/a.ts`)).toEqual(false);
  expect(textOf(`${top}/b.ts`)).toEqual("a\n");
  // So do those in a folder.
  named(app, tree, Kind.rename, `${top}/web`, "page");
  tree.takeName(false);
  expect(becomes(app, tree, "b.ts* c.ts [new.ts] | 3")).toEqual("b.ts* c.ts [new.ts] | 3");
  expect(tree.folder.picked.peek() ?? "none").toEqual(`${top}/page`);
  tree.press(2);
  expect(becomes(app, tree, "b.ts* [c.ts] new.ts | 2")).toEqual("b.ts* [c.ts] new.ts | 2");
  expect(type(tree, 2, 0, 0, "d")).toEqual(true);
  tree.save();
  expect(becomes(app, tree, "b.ts* [c.ts] new.ts | 2")).toEqual("b.ts* [c.ts] new.ts | 2");
  expect(textOf(`${top}/page/c.ts`)).toEqual("dc\n");

  // A click in a folder takes the name that's typed for it, and opens the file
  // where it is then.
  put(`${top}/page/e.ts`, "e\n");
  named(app, tree, Kind.rename, `${top}/page`, "part");
  tree.openRow(`${top}/page/e.ts`);
  expect(becomes(app, tree, "b.ts* c.ts new.ts [e.ts] | 4")).toEqual("b.ts* c.ts new.ts [e.ts] | 4");
  // That was Return. A click leaves the keyboard in the tree, for F2 and the
  // Trash, and a second one goes to the text.
  expect(tree.typing.peek()).toEqual(true);
  tree.typing.set(false);   // as the page does when it loses the keyboard
  tree.clickRow(`${top}/part/c.ts`);
  expect(becomes(app, tree, "b.ts* [c.ts] new.ts e.ts | 2")).toEqual("b.ts* [c.ts] new.ts e.ts | 2");
  expect(tree.typing.peek()).toEqual(false);
  expect(tree.folder.focused.peek()).toEqual(true);
  expect(tree.chosen()).toEqual(`${top}/part/c.ts`);
  tree.clickRow(`${top}/part/c.ts`);
  expect(becomes(app, tree, "b.ts* [c.ts] new.ts e.ts | 2")).toEqual("b.ts* [c.ts] new.ts e.ts | 2");
  expect(tree.typing.peek()).toEqual(true);
  // Not when it comes much later: then it's a click of its own.
  let waits = 0;
  while (tree.clicked != "" && waits < 1000) {
    turn(app);
    waits = waits + 1;
  }
  expect(tree.clicked).toEqual("");
  tree.typing.set(false);
  tree.clickRow(`${top}/part/c.ts`);
  expect(becomes(app, tree, "b.ts* [c.ts] new.ts e.ts | 2")).toEqual("b.ts* [c.ts] new.ts e.ts | 2");
  expect(tree.typing.peek()).toEqual(false);
  tree.folder.focused.set(false);
  tree.close(4);
  named(app, tree, Kind.rename, `${top}/part`, "page");
  tree.takeName(true);
  tree.press(2);
  expect(becomes(app, tree, "b.ts* [c.ts] new.ts | 2")).toEqual("b.ts* [c.ts] new.ts | 2");

  // The Trash asks about what isn't saved, and closes the tabs.
  user.press = 2;
  tree.discardAt(`${top}/b.ts`);
  expect(becomes(app, tree, "[b.ts*] c.ts new.ts | 1")).toEqual("[b.ts*] c.ts new.ts | 1");
  expect(user.asked).toEqual("Save the changes to “b.ts”?");
  expect(fs.exists(`${top}/b.ts`)).toEqual(true);
  user.press = 0;
  tree.discardAt(`${top}/b.ts`);
  expect(becomes(app, tree, "[c.ts] new.ts | 2")).toEqual("[c.ts] new.ts | 2");
  expect(fs.exists(`${top}/b.ts`)).toEqual(false);
  const inTrash = trashed("b.ts");
  expect(textOf(inTrash)).toEqual("ba\n");
  // With the keyboard in the tree it stays there, on the next row.
  tree.folder.picked.set(Option.some(`${top}/icons`));
  tree.folder.focused.set(true);
  turn(app);
  tree.discardAt(`${top}/icons`);
  expect(becomes(app, tree, "[c.ts] | 2")).toEqual("[c.ts] | 2");
  expect(tree.folder.picked.peek() ?? "none").toEqual(`${top}/page`);
  expect(tree.folder.focused.peek()).toEqual(true);
  expect(tree.typing.peek()).toEqual(false);
  // What can't go there stays, with its tab.
  const taken = attempt fs.deleteTree(`${top}/page`);
  tree.discardAt(`${top}/page`);
  expect(becomes(app, tree, "[c.ts] | 2")).toEqual("[c.ts] | 2");
}

// Types a name in the tree's field.
@thread(main)
function named(in app: App, editors: Editors, kind: Kind, in at: String, name: String): void {
  editors.startNaming(kind, copy at);
  let naming = editors.folder.naming;
  naming.seen = true;
  turn(app);
  naming.name.set(name);
  turn(app);
}

function remove(in path: String): void {
  match (attempt fs.delete(path)) {
    success(_) => {}
    failure(_) => {}   // the checks after it see that
  }
}
