// macOS only, as editors.test.zs.
import AppKit from "AppKit/AppKit.h";
import fs from "std/fs";
import { expect } from "std/test";
import { App, signal } from "zapp";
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

// The tree's rows: an open folder's are in brackets after it.
@thread(main)
function rows(folder: Folder, in path: String): String {
  const open = folder.open.peek();
  let all = "";
  const entries = folder.entries(path);
  for (const entry of entries) {
    let row = entry.folder ? `${entry.name}/` : copy entry.name;
    for (const each of open) {
      if (each == entry.path) row = `${row}[${rows(folder, entry.path)}]`;
    }
    all = all == "" ? row : `${all} ${row}`;
  }
  return all;
}

@thread(main)
function seen(folder: Folder): String {
  const top = folder.root.peek();
  const picked = folder.picked.peek() ?? "none";
  if (top == "") return `closed | ${picked}`;
  return `${rows(folder, top)} | ${picked.startsWith(root) ? picked.copyBytes(root.byteLength, picked.byteLength) : picked}`;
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
