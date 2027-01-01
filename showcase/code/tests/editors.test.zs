// macOS only: AppKit's run loop is what lets the work on other threads come
// back to a test.
import AppKit from "AppKit/AppKit.h";
import fs from "std/fs";
import { expect } from "std/test";
import { App, signal } from "zapp";
import { MessageOptions } from "zapp/dialog";
import { WindowRef } from "zapp/window";
import { Change } from "../document.zs";
import { Edit, Editors, Rewrite } from "../editors.zs";

// Stands in for the user, who presses `press` in each sheet.
class User {
  press: usize;
  asked: String;
  remembered: i32;
  rewritten: String;
}

@thread(main)
function start(user: User): Editors {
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
    signal(""),
    signal(Array<String>())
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

// One app for the whole file: a process makes one.
@thread(main)
test "files open, save, meet other programs' changes, and close" {
  let app = App.create();
  let user = new User({ press: 2, asked: "", remembered: 0, rewritten: "" });
  const editors = start(user);
  const hears = user;
  const subscription = editors.rewrites.listen(move (in rewrite: Rewrite): void => {
    let to = hears;
    to.rewritten = `${rewrite.file} ${rewrite.change.start}-${rewrite.change.end} "${rewrite.change.insert}"`;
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
  editors.folder.close();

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
  match (attempt fs.delete(three)) {
    success(_) => {}
    failure(_) => {}   // the checks after it see that
  }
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
}
