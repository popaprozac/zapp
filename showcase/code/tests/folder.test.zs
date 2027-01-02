// macOS only, as editors.test.zs.
import AppKit from "AppKit/AppKit.h";
import fs from "std/fs";
import { expect } from "std/test";
import { App, signal } from "zapp";
import { Kind, readFolder } from "../files.zs";
import { Folder } from "../folder.zs";

const root = "build/folder-test/harbor";

class Told {
  all: String;
}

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

function clear(in path: String): void {
  match (attempt fs.deleteTree(path)) {
    success(_) => {}
    failure(_) => {}   // it wasn't there
  }
}

// The tree's rows: an open folder's are in brackets after it, and the one that
// waits for its name is ….
@thread(main)
function rows(folder: Folder, in path: String): String {
  const open = folder.open.peek();
  let all = "";
  const entries = folder.entries(path);
  for (const entry of entries) {
    let row = entry.folder ? `${entry.name}/` : entry.name == "" ? "…" : copy entry.name;
    for (const each of open) {
      if (each == entry.path) row = `${row}[${rows(folder, entry.path)}]`;
    }
    all = all == "" ? row : `${all} ${row}`;
  }
  return all;
}

// Puts the name field in the tree, as if a list showed its row.
@thread(main)
function name(folder: Folder, kind: Kind, at: String): void {
  folder.startNaming(kind, at);
  let naming = folder.naming;
  naming.seen = true;
}

@thread(main)
function seen(folder: Folder): String {
  const top = folder.root.peek();
  const picked = folder.picked.peek() ?? "none";
  if (top == "") return `closed | ${picked}`;
  return `${rows(folder, top)} | ${picked.startsWith(root) ? picked.copyBytes(root.byteLength, picked.byteLength) : picked}`;
}

// Signals have their new values after it.
@thread(main)
function settle(in app: App): void {
  const runtime = app.runtime();
  runtime.flush();
}

@thread(main)
function becomes(in app: App, folder: Folder, in expected: String): String {
  let turns = 0;
  const runtime = app.runtime();
  while (turns < 5 || (seen(folder) != expected && turns < 200)) {
    AppKit.NSRunLoop.currentRunLoop.runUntilDate(AppKit.NSDate.dateWithTimeIntervalSinceNow(0.01));
    runtime.flush();
    turns = turns + 1;
  }
  return seen(folder);
}

// One app for the whole file: a process makes one.
@thread(main)
test "a folder's tree is read as it opens, follows the disk, and finds the file that shows" {
  clear(root);
  make(`${root}/web/icons`);
  make(`${root}/Boats`);
  make(`${root}/.git`);
  const files = Array<String>("zebra.ts", "Apple.ts", "banana.ts", ".env", ".DS_Store", "web/look.ts", "web/icons/a.svg", "Boats/one.ts");
  for (const name of files) {
    put(name);
  }
  let app = App.create();
  const told = new Told({ all: "" });
  const folder = Folder.create(signal(""), signal(Array<String>()), move (problem: String): void => {
    let to = told;
    to.all = `${to.all}${problem}\n`;
  });
  expect(becomes(app, folder, "closed | none")).toEqual("closed | none");

  // Folders first, and A and a are the same letter. What's in a closed one
  // isn't read.
  folder.start(root);
  const top = "Boats/ web/ .env Apple.ts banana.ts zebra.ts | none";
  expect(becomes(app, folder, top)).toEqual(top);
  expect(folder.name()).toEqual("harbor");
  expect(folder.inside.has(`${root}/web`)).toEqual(false);

  // A click opens a folder, and another closes it.
  folder.toggle(`${root}/Boats`);
  expect(becomes(app, folder, "Boats/[one.ts] web/ .env Apple.ts banana.ts zebra.ts | /Boats")).toEqual("Boats/[one.ts] web/ .env Apple.ts banana.ts zebra.ts | /Boats");
  expect(folder.has(`${root}/Boats`)).toEqual(true);
  expect(folder.has(`${root}/Boats/one.ts`)).toEqual(false);
  folder.toggle(`${root}/Boats`);
  expect(becomes(app, folder, "Boats/ web/ .env Apple.ts banana.ts zebra.ts | /Boats")).toEqual("Boats/ web/ .env Apple.ts banana.ts zebra.ts | /Boats");

  // The file that shows is selected, with the folders around it open.
  folder.show(`${root}/web/icons/a.svg`);
  const deep = "Boats/ web/[icons/[a.svg] look.ts] .env Apple.ts banana.ts zebra.ts | /web/icons/a.svg";
  expect(becomes(app, folder, deep)).toEqual(deep);
  // One inside a closed folder isn't read, and comes back as it was.
  folder.toggle(`${root}/web`);
  expect(becomes(app, folder, "Boats/ web/ .env Apple.ts banana.ts zebra.ts | /web")).toEqual("Boats/ web/ .env Apple.ts banana.ts zebra.ts | /web");
  expect(folder.inside.has(`${root}/web/icons`)).toEqual(false);
  folder.toggle(`${root}/web`);
  const again = "Boats/ web/[icons/[a.svg] look.ts] .env Apple.ts banana.ts zebra.ts | /web";
  expect(becomes(app, folder, again)).toEqual(again);
  folder.show("build/folder-test/harbor-2/a.ts");
  const none = "Boats/ web/[icons/[a.svg] look.ts] .env Apple.ts banana.ts zebra.ts | none";
  expect(becomes(app, folder, none)).toEqual(none);

  // A new file's row is first in a folder, or after a file. It has no name yet.
  name(folder, Kind.file, `${root}/web`);
  const first = "Boats/ web/[… icons/[a.svg] look.ts] .env Apple.ts banana.ts zebra.ts | /web/";
  expect(becomes(app, folder, first)).toEqual(first);
  folder.reread();
  expect(becomes(app, folder, first)).toEqual(first);
  folder.stopNaming();
  name(folder, Kind.folder, `${root}/banana.ts`);
  const after = "Boats/ web/[icons/[a.svg] look.ts] .env Apple.ts banana.ts … zebra.ts | /";
  expect(becomes(app, folder, after)).toEqual(after);
  // Its row is selected until then, and after it the one that was.
  folder.stopNaming();
  const dropped = "Boats/ web/[icons/[a.svg] look.ts] .env Apple.ts banana.ts zebra.ts | /banana.ts";
  expect(becomes(app, folder, dropped)).toEqual(dropped);
  // A closed folder opens for it.
  name(folder, Kind.file, `${root}/Boats`);
  const inBoats = "Boats/[… one.ts] web/[icons/[a.svg] look.ts] .env Apple.ts banana.ts zebra.ts | /Boats/";
  expect(becomes(app, folder, inBoats)).toEqual(inBoats);
  folder.stopNaming();
  folder.toggle(`${root}/Boats`);
  // A file that isn't in the folder says nothing about where.
  name(folder, Kind.file, "/elsewhere/a.ts");
  const onTop = "… Boats/ web/[icons/[a.svg] look.ts] .env Apple.ts banana.ts zebra.ts | /";
  expect(becomes(app, folder, onTop)).toEqual(onTop);

  // What's wrong with a name shows as it's typed.
  folder.naming.name.set("new.ts");
  expect(becomes(app, folder, onTop)).toEqual(onTop);
  expect(folder.naming.problem.peek()).toEqual("");
  folder.naming.name.set("web/look.ts");
  expect(becomes(app, folder, onTop)).toEqual(onTop);
  expect(folder.naming.problem.peek()).toEqual("“web/look.ts” is already there");
  folder.stopNaming();
  const still = "Boats/ web/[icons/[a.svg] look.ts] .env Apple.ts banana.ts zebra.ts | ";
  expect(becomes(app, folder, still)).toEqual(still);

  // When no list shows the row, the field goes over the tree.
  folder.startNaming(Kind.file, root);
  let waits = 0;
  while (!folder.naming.apart.peek() && waits < 50) {
    const shown = becomes(app, folder, still);
    waits = waits + 1;
  }
  expect(folder.naming.apart.peek()).toEqual(true);
  const over = `${still}/`;
  expect(becomes(app, folder, over)).toEqual(over);
  folder.stopNaming();

  // A folder with a new name stays open, with what's in it, before that's read again.
  folder.show(`${root}/web/look.ts`);
  put("page.ts");
  folder.move(`${root}/web`, `${root}/page`);
  match (attempt fs.replace(`${root}/web`, `${root}/page`)) {
    success => {}
    failure(_) => {}   // the checks after it see that
  }
  match (attempt readFolder(root)) {
    success(all) => folder.take(copy root, all);
    failure(_) => {}   // the checks after it see that
  }
  const page = "Boats/ page/[icons/[a.svg] look.ts] .env Apple.ts banana.ts page.ts zebra.ts | /page/look.ts";
  expect(becomes(app, folder, page)).toEqual(page);

  // When something goes, the row after it is selected, or the one before.
  folder.picked.set(Option.some(`${root}/page.ts`));
  clear(`${root}/page.ts`);
  settle(app);
  folder.forget(`${root}/page.ts`);
  const next = "Boats/ page/[icons/[a.svg] look.ts] .env Apple.ts banana.ts zebra.ts | /zebra.ts";
  expect(becomes(app, folder, next)).toEqual(next);
  put("zoo.ts");
  folder.reread();
  const zoo = "Boats/ page/[icons/[a.svg] look.ts] .env Apple.ts banana.ts zebra.ts zoo.ts | /zebra.ts";
  expect(becomes(app, folder, zoo)).toEqual(zoo);
  folder.picked.set(Option.some(`${root}/zoo.ts`));
  settle(app);
  clear(`${root}/zoo.ts`);
  folder.forget(`${root}/zoo.ts`);
  expect(becomes(app, folder, next)).toEqual(next);

  folder.move(`${root}/page`, `${root}/web`);
  match (attempt fs.replace(`${root}/page`, `${root}/web`)) {
    success => {}
    failure(_) => {}   // the checks after it see that
  }
  folder.picked.set(Option<String>.none);
  folder.reread();
  expect(becomes(app, folder, none)).toEqual(none);

  // Another program's changes show once it's read again.
  put("web/new.ts");
  clear(`${root}/web/icons`);
  folder.reread();
  const changed = "Boats/ web/[look.ts new.ts] .env Apple.ts banana.ts zebra.ts | none";
  expect(becomes(app, folder, changed)).toEqual(changed);
  expect(told.all).toEqual("");

  // A folder that's gone closes, and says so.
  folder.start("build/folder-test/gone");
  expect(becomes(app, folder, "closed | none")).toEqual("closed | none");
  const once = "gone can't be opened: No such file or directory\n";
  expect(told.all).toEqual(once);

  // Last time's folder comes back, with what was open in it. A folder in it
  // that's gone since says nothing.
  told.all = "";
  const last = Folder.create(signal(copy root), signal(Array<String>(`${root}/web/icons`, `${root}/web`)), move (problem: String): void => {
    let to = told;
    to.all = `${to.all}${problem}\n`;
  });
  const back = "Boats/ web/[look.ts new.ts] .env Apple.ts banana.ts zebra.ts | none";
  expect(becomes(app, last, back)).toEqual(back);
  expect(told.all).toEqual("");
  // Two clicks before the tree is drawn again both count.
  last.toggle(`${root}/web`);
  last.toggle(`${root}/Boats`);
  const both = "Boats/[one.ts] web/ .env Apple.ts banana.ts zebra.ts | /Boats";
  expect(becomes(app, last, both)).toEqual(both);
  last.close();
  expect(becomes(app, last, "closed | none")).toEqual("closed | none");

  // One that's gone since says so once, though the window comes to the front
  // while it's read.
  const lost = Folder.create(signal("build/folder-test/gone"), signal(Array<String>("build/folder-test/gone/web")), move (problem: String): void => {
    let to = told;
    to.all = `${to.all}${problem}\n`;
  });
  lost.reread();
  expect(becomes(app, lost, "closed | none")).toEqual("closed | none");
  expect(told.all).toEqual(once);
}
