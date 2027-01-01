// macOS only, as editors.test.zs.
import AppKit from "AppKit/AppKit.h";
import fs from "std/fs";
import { expect } from "std/test";
import { Size } from "layout";
import { App, signal } from "zapp";
import { Key, MenuEntry, Shortcut } from "zapp/menu";
import { Jump, keysOf } from "../jump.zs";

const root = "build/jump-test/harbor";

function put(in path: String): void {
  match (attempt fs.writeText(`${root}/${path}`, "")) {
    success => {}
    failure(_) => {}   // the checks after it see that
  }
}

function make(in path: String): void {
  match (attempt fs.createDirectories(path)) {
    success => {}
    failure(_) => {}   // the checks after it see that
  }
}

@thread(main)
function command(title: String, can: boolean, shortcut: Option<Shortcut>): MenuEntry {
  return MenuEntry({ title: move () => copy title, enabled: move () => can, shortcut: shortcut, onSelect: () => {} });
}

// One turn of the run loop, which the listing's thread needs to come back.
@thread(main)
function turn(in app: App): void {
  AppKit.NSRunLoop.currentRunLoop.runUntilDate(AppKit.NSDate.dateWithTimeIntervalSinceNow(0.01));
  const runtime = app.runtime();
  runtime.flush();
}

// The rows, with the picked one in brackets, each heading before its first.
@thread(main)
function seen(jump: Jump): String {
  const rows = jump.rows.peek();
  const picked = jump.picked.peek();
  let all = "";
  for (const row of rows) {
    if (row.heading != "") all = `${all}${row.heading}: `;
    const where = row.folder == "" ? copy row.name : `${row.name}@${row.folder}`;
    const text = row.keys == "" ? where : `${where} ${row.keys}`;
    all = row.key == picked ? `${all}[${text}] ` : `${all}${text} `;
  }
  return jump.nothing.peek() ? `${all}nothing` : all;
}

@thread(main)
function typed(in app: App, jump: Jump, text: String): String {
  jump.look(text, false);
  const runtime = app.runtime();
  runtime.flush();
  return seen(jump);
}

// One test, as a process makes one app.
@thread(main)
test "the list has the files last open, and then the best files and commands" {
  const app = App.create();
  make(`${root}/tests`);
  make(`${root}/copy/.git`);
  for (const path of ["folder.zs", "find.zs", "files.zs", "tests/folder.test.zs", "copy/folder.zs", "tide.zs"]) {
    put(path);
  }
  let jump = Jump.create(Size({ width: 1000, height: 720 }));
  jump.commands = Array<MenuEntry>(
    command("Save", true, Option.some(Shortcut({ key: Key.s }))),
    command("Fold", true, Option.none),
    command("Open Folder…", true, Option.none),
    command("Unfold", false, Option.none)
  );

  // Nothing is open: what the app knows from before.
  jump.start("", "", Array<String>("/elsewhere/notes.md"));
  turn(app);
  expect(jump.open.get()).toEqual(true);
  expect(seen(jump)).toEqual("Last open: [notes.md@/elsewhere] ");
  expect(typed(app, jump, "notes")).toEqual("Files: [notes.md@/elsewhere] ");
  expect(typed(app, jump, "elsewhere")).toEqual("nothing");   // only the folder's files have a path to go by
  jump.leave();

  // The file before the one that shows is first.
  jump.see(`${root}/find.zs`);
  jump.see(`${root}/tests/folder.test.zs`);
  jump.see(`${root}/tide.zs`);
  jump.see(`${root}/tests/folder.test.zs`);
  jump.start(root, `${root}/tests/folder.test.zs`, Array<String>(`${root}/find.zs`, "/elsewhere/notes.md"));
  turn(app);
  expect(seen(jump)).toEqual("Last open: [tide.zs] find.zs notes.md@/elsewhere ");

  let turns = 0;
  while (jump.listing && turns < 200) {
    turn(app);
    turns = turns + 1;
  }
  // One that was open is before one that wasn't, and a repository's are last.
  expect(typed(app, jump, "fold")).toEqual("Files: [folder.test.zs@tests] folder.zs folder.zs@copy Commands: Fold Open Folder… ");
  expect(typed(app, jump, "sav")).toEqual(`Commands: [Save ${keysOf(Shortcut({ key: Key.s }))}] `);
  expect(typed(app, jump, "op fo")).toEqual("Commands: [Open Folder…] ");
  expect(typed(app, jump, "tests/fo")).toEqual("Files: [folder.test.zs@tests] ");
  expect(typed(app, jump, "tdz")).toEqual("Files: [tide.zs] ");   // only as nothing fits better
  expect(typed(app, jump, "xq")).toEqual("nothing");

  // The arrows go around the ends, and a new word starts at the top again.
  expect(typed(app, jump, "fi")).toEqual("Files: [find.zs] files.zs ");
  expect(jump.move(1)).toEqual("files.zs");
  turn(app);
  expect(jump.move(1)).toEqual("find.zs");
  turn(app);
  expect(jump.move(-1)).toEqual("files.zs");
  turn(app);
  jump.look("fi", true);   // the folder's files came in
  turn(app);
  expect(seen(jump)).toEqual("Files: find.zs [files.zs] ");
  expect(typed(app, jump, "fil")).toEqual("Files: [files.zs] ");

  // A low window has room for three rows, and one of them is a command's.
  jump.size.set(Size({ width: 1000, height: 320 }));
  turn(app);
  expect(typed(app, jump, "fold")).toEqual("Files: [folder.test.zs@tests] folder.zs Commands: Fold ");
}
