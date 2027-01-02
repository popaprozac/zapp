// macOS only, as editors.test.zs.
import AppKit from "AppKit/AppKit.h";
import fs from "std/fs";
import { expect } from "std/test";
import { App } from "zapp";
import { Unsaved, Wanted } from "../scan.zs";
import { Search } from "../search.zs";

const root = "build/search-test/harbor";

function put(in path: String, in text: String): void {
  const at = `${root}/${path}`;
  match (attempt fs.writeText(at, text)) {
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

function bytesOf(in text: String): Array<u8> {
  let all = Array<u8>();
  let at: usize = 0;
  while (at < text.byteLength) {
    all.push(text.byteAt(at));
    at = at + 1;
  }
  return all;
}

@thread(main)
function turn(in app: App): void {
  AppKit.NSRunLoop.currentRunLoop.runUntilDate(AppKit.NSDate.dateWithTimeIntervalSinceNow(0.01));
  const runtime = app.runtime();
  runtime.flush();
}

// The results: the lines of an open file's matches are in brackets after it.
@thread(main)
function seen(search: Search): String {
  let all = search.outcome();
  const files = search.files();
  for (const file of files) {
    all = `${all} ${file.path.copyBytes(root.byteLength + 1, file.path.byteLength)}`;
    if (file.folder != "") all = `${all} in ${file.folder}`;
    if (!search.isOpen(file.path)) continue;
    let found = "";
    const matches = search.matches(file);
    for (const each of matches) {
      found = `${found}${each.line}`;
    }
    all = `${all}[${found}]`;
  }
  return all;
}

@thread(main)
function becomes(in app: App, search: Search, in expected: String): String {
  let turns = 0;
  while (turns < 3 || (seen(search) != expected && turns < 200)) {
    turn(app);
    turns = turns + 1;
  }
  return seen(search);
}

@thread(main)
function look(search: Search, text: String, unsaved: Array<Unsaved>): void {
  search.run(copy root, Wanted({ text: text, matchCase: false, wholeWord: false }), unsaved);
}

// One app for the whole file: a process makes one.
@thread(main)
test "the folder's files are searched in the tree's order, but for what's ignored, linked or not text" {
  match (attempt fs.deleteTree(root)) {
    success(_) => {}
    failure(_) => {}   // it wasn't there
  }
  make(`${root}/web/icons`);
  make(`${root}/.git`);
  make(`${root}/build`);
  put(".gitignore", "build/\n");
  put("web/.gitignore", "*.map\n");
  put(".git/config", "tide");
  put("build/app.js", "tide");
  put("web/app.js.map", "tide");
  put("web/icons/wave.svg", "tide");
  put("b.ts", "tide\nebb\ntide\n");
  put("A.ts", "Tide");
  put("none.ts", "ebb");
  let binary = bytesOf("tide");
  binary.push(0);
  match (attempt fs.saveBytes(`${root}/bytes.bin`, binary)) {
    success => {}
    failure(_) => {}   // the checks after it see that
  }
  let app = App.create();
  const search = Search.create();
  expect(becomes(app, search, "")).toEqual("");

  look(search, "tide", Array<Unsaved>());
  const all = "4 matches in 3 files web/icons/wave.svg in web/icons[1] A.ts[1] b.ts[13]";
  expect(becomes(app, search, all)).toEqual(all);

  // A file closes, and stays so when the same search runs again.
  search.toggle(`${root}/b.ts`);
  const closed = "4 matches in 3 files web/icons/wave.svg in web/icons[1] A.ts[1] b.ts";
  expect(becomes(app, search, closed)).toEqual(closed);

  // What isn't saved counts, and not what the file has.
  look(search, "tide", Array<Unsaved>(Unsaved({ path: `${root}/none.ts`, bytes: bytesOf("the tide") }), Unsaved({ path: `${root}/A.ts`, bytes: bytesOf("ebb") })));
  const edited = "4 matches in 3 files web/icons/wave.svg in web/icons[1] b.ts none.ts[1]";
  expect(becomes(app, search, edited)).toEqual(edited);

  // The newest search counts, and in it every file is open.
  look(search, "tide", Array<Unsaved>());
  look(search, "ebb", Array<Unsaved>());
  const newest = "2 matches in 2 files b.ts[2] none.ts[1]";
  expect(becomes(app, search, newest)).toEqual(newest);
  // Return in the field goes to the first line, as the row from before is gone.
  search.enter();
  turn(app);
  expect(search.picked.peek() ?? "none").toEqual(`${root}/b.ts:2:0`);

  // What's left out stays out when the same search runs again, also with a line
  // more before it. The row after it is selected.
  const gulls = "gull\ngull and gull\ngull\n";
  look(search, "gull", Array<Unsaved>(Unsaved({ path: `${root}/b.ts`, bytes: bytesOf(gulls) }), Unsaved({ path: `${root}/none.ts`, bytes: bytesOf("a gull") })));
  const five = "5 matches in 2 files b.ts[1223] none.ts[1]";
  expect(becomes(app, search, five)).toEqual(five);
  search.picked.set(Option.some(`${root}/b.ts:2:9`));
  turn(app);
  search.leaveOut(`${root}/b.ts:2:9`);
  const four = "4 matches in 2 files b.ts[123] none.ts[1]";
  expect(becomes(app, search, four)).toEqual(four);
  expect(search.picked.peek() ?? "none").toEqual(`${root}/b.ts:3:0`);
  search.leaveOut(`${root}/b.ts:3:0`);
  const three = "3 matches in 2 files b.ts[12] none.ts[1]";
  expect(becomes(app, search, three)).toEqual(three);
  expect(search.picked.peek() ?? "none").toEqual(`${root}/none.ts`);
  search.leaveOut(`${root}/none.ts:1:2`);
  const two = "2 matches in 1 file b.ts[12]";
  expect(becomes(app, search, two)).toEqual(two);
  expect(search.picked.peek() ?? "none").toEqual(`${root}/b.ts:2:0`);
  look(search, "gull", Array<Unsaved>(Unsaved({ path: `${root}/b.ts`, bytes: bytesOf(`\n${gulls}`) }), Unsaved({ path: `${root}/none.ts`, bytes: bytesOf("a gull") })));
  const moved = "2 matches in 1 file b.ts[23]";
  expect(becomes(app, search, moved)).toEqual(moved);
  const { files } = search.job();
  expect(files.length).toEqual(1);
  expect(files[0].matches.length).toEqual(2);
  search.leaveOut(`${root}/b.ts`);
  expect(becomes(app, search, "Nothing found")).toEqual("Nothing found");
  expect(search.picked.peek() ?? "none").toEqual("none");

  // Another search brings it all back.
  look(search, "gul", Array<Unsaved>(Unsaved({ path: `${root}/b.ts`, bytes: bytesOf(gulls) })));
  const back = "4 matches in 1 file b.ts[1223]";
  expect(becomes(app, search, back)).toEqual(back);

  look(search, "gull", Array<Unsaved>());
  expect(becomes(app, search, "Nothing found")).toEqual("Nothing found");
  look(search, "", Array<Unsaved>());
  expect(becomes(app, search, "")).toEqual("");
}
