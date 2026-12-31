import fs from "std/fs";
import { expect } from "std/test";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { App } from "../src/zapp.zs";
import { downloadsFolder, logFolder, resourceFolder } from "../src/files.zs";
import { addRecentFile, nameOf, recentFiles } from "../src/recent.zs";
import { buildMenu } from "../src/macos/menu.zs";
import { Menu, MenuItem } from "../src/menu.zs";
import { Log, RecordingHost } from "./recording.zs";

const FOLDER: String = "/tmp/zapp-files-test";

// What Open Recent shows, as it's about to open.
@thread(main)
function shown(in bar: WebKit.NSMenu): String {
  const holder = bar.itemAtIndex(0);
  if (holder == null) return "no menu";
  const menu = holder.submenu;
  if (menu == null) return "no submenu";
  menu.update();
  let lines = "";
  let index: isize = 0;
  while (index < menu.numberOfItems) {
    const item = menu.itemAtIndex(index);
    if (item != null && !item.hidden) {
      const title: String = item.title;
      lines = `${lines}${item.separatorItem ? "-" : title}${item.enabled || item.separatorItem ? "" : " (off)"}|`;
    }
    index = index + 1;
  }
  return lines;
}

@thread(main)
function pick(in bar: WebKit.NSMenu, title: String): void {
  const holder = bar.itemAtIndex(0);
  if (holder == null) return;
  const menu = holder.submenu;
  if (menu == null) return;
  const index = menu.indexOfItemWithTitle(title);
  if (index >= 0) menu.performActionForItemAtIndex(index);
}

@thread(main)
test "Open Recent lists the files the app adds, newest first, opens one, and is the same when the app runs again" {
  const application = WebKit.NSApplication.sharedApplication;   // the items are read again through it
  if (fs.exists(FOLDER)) try fs.deleteTree(FOLDER);
  try fs.createDirectories(`${FOLDER}/one`);
  try fs.createDirectories(`${FOLDER}/two`);
  const first = `${FOLDER}/one/Plan & notes.txt`;
  const second = `${FOLDER}/two/List.txt`;
  const same = `${FOLDER}/one/List.txt`;
  try fs.writeText(first, "");
  try fs.writeText(second, "");
  try fs.writeText(same, "");
  // From another run: one is gone since.
  try fs.writeText(`${FOLDER}/windows.json`, `{"recentFiles":["${FOLDER}/gone.txt","${first}"]}`);
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let system = host.system;
  system.folder = copy FOLDER;
  let app = App.publishing(host);
  const rt = app.runtime();
  const opened = rt.signal("");
  const last = opened;
  app.onOpenFile(move (path: String): void => opened.set(path));
  const items = Menu({ items: Array<MenuItem>(MenuItem.recentFiles) });
  const settles = app;
  const menu = buildMenu(in items, move () => settles.settle(), () => {});
  const bar = menu.native;
  app.settle();
  expect(shown(in bar)).toEqual("Plan & notes.txt|-|Clear Menu|");
  addRecentFile(second);
  addRecentFile(first);
  addRecentFile(same);
  app.settle();
  expect(recentFiles().length).toEqual(3);
  expect(shown(in bar)).toEqual("List.txt — one|Plan & notes.txt|List.txt — two|-|Clear Menu|");
  // A pick goes where a file from the system does, and the system hears of each.
  pick(in bar, "Plan & notes.txt");
  expect(last.get()).toEqual(first);
  expect(log.takeStarting(Array<String>("recent", "forget"))).toEqual(`recent ${second}\nrecent ${first}\nrecent ${same}`);
  app.save();
  const saved = try fs.readText(`${FOLDER}/windows.json`);
  expect(saved).toEqual(`{\n  "recentFiles": ["${same}","${first}","${second}"]\n}\n`);
  pick(in bar, "Clear Menu");
  expect(log.takeStarting(Array<String>("recent", "forget"))).toEqual("forget 3 recent");
  expect(shown(in bar)).toEqual("No Recent Files (off)|-|Clear Menu (off)|");
  let count: i32 = 0;
  while (count < 12) {
    addRecentFile(`/tmp/${count}.txt`);
    count = count + 1;
  }
  app.settle();
  const all = recentFiles();
  expect(all.length).toEqual(10);
  expect(all[0]).toEqual("/tmp/11.txt");
  try fs.deleteTree(FOLDER);
}

test "a file's name is what follows its last slash, Windows' too" {
  expect(nameOf("/Users/me/A note.txt")).toEqual("A note.txt");
  expect(nameOf("C:\\Users\\me\\A note.txt")).toEqual("A note.txt");
  expect(nameOf("alone.txt")).toEqual("alone.txt");
}

@thread(main)
test "the app's folders are full paths, and its own are there once asked for" {
  const logs = logFolder();
  expect(logs.startsWith("/") && logs.contains("/Library/Logs/")).toEqual(true);
  expect(fs.isDirectory(logs)).toEqual(true);
  expect(logFolder()).toEqual(logs);
  try fs.delete(logs);   // fails unless it's empty
  expect(downloadsFolder().endsWith("/Downloads")).toEqual(true);
  const shipped = resourceFolder();
  expect(fs.isDirectory(shipped)).toEqual(true);   // no bundle: the working folder
}
