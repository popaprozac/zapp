import fs from "std/fs";
import { expect } from "std/test";
import { thread } from "std/thread";
import unistd from "unistd.h";
import console from "../src/console.zs";
import { lastLines, reportCrash } from "../src/crash.zs";
import { logFile, logFolder } from "../src/files.zs";
import native from "../src/watch.h";
import { zapp_others, zapp_wait } from "./child.h";

const FOLDER: String = "/tmp/zapp-crash-test";

function emptied(): void throws String {
  if (fs.exists(FOLDER)) try fs.deleteTree(FOLDER);
  try fs.createDirectories(FOLDER);
}

function read(path: String): String {
  return match (attempt fs.readText(path)) {
    success(text) => text;
    failure(_) => "";
  };
}

function pick(in from: Array<i32>, at: usize): i32 {
  return from[at];
}

// Runs in a child, whose end the test waits for.
function crashing(): void {
  native.zapp_watch_crashes("", "", `${FOLDER}/App.crash`, "1.2.3");
  const some = Array<i32>(1, 2);
  console.log(`${pick(in some, some.length + 3)}`);
}

function logging(): void {
  unistd.close(1);   // as an app the system opened: nothing takes what it prints
  native.zapp_watch_crashes(`${FOLDER}/App.log`, `${FOLDER}/App.old.log`, `${FOLDER}/App.crash`, "1.2.3");
  console.log("plain");
  console.warn("odd");
  console.error("bad");
}

@thread(main)
test "a failed check leaves a note, which the next start makes a report once" {
  try emptied();
  const child = unistd.fork();
  if (child == 0) {
    crashing();
    unistd._exit(0);
  }
  const status = zapp_wait(child);
  expect(status & 127).toEqual(6);   // the system still ends it as it would have
  const note = `${FOLDER}/App.crash`;
  const report = `${FOLDER}/App.crash.txt`;
  const log = `${FOLDER}/App.log`;
  try fs.writeText(log, "first\nlast\n");
  const name = "App";
  match (reportCrash(in name, in note, in log, in report)) {
    some(crash) => {
      expect(crash.reason).toEqual("It stopped itself, as it does after a failed check");
      expect(crash.version).toEqual("1.2.3");
      expect(crash.file).toEqual(report);
      let found = false;
      for (const step of crash.stack) {
        if (step == "crashing" || step == "pick") found = true;
      }
      expect(found).toEqual(true);
      const text = read(copy report);
      expect(text.startsWith("App stopped unexpectedly.\n\nversion: 1.2.3\nsystem: macOS ")).toEqual(true);
      expect(text.endsWith("\nThe last lines of its log:\nfirst\nlast\n")).toEqual(true);
    }
    none => expect("no crash").toEqual("a crash");
  }
  expect(fs.exists(note)).toEqual(false);
  expect(zapp_others(report)).toEqual(0);   // the log's lines are in it, and only the user may read those
  match (reportCrash(in name, in note, in log, in report)) {
    some(again) => expect(again.reason).toEqual("nothing");
    none => {}
  }
  expect(fs.exists(report)).toEqual(true);
}

@thread(main)
test "an app that nothing listens to writes its lines to its log with the time" {
  try emptied();
  const child = unistd.fork();
  if (child == 0) {
    logging();
    unistd._exit(0);
  }
  const status = zapp_wait(child);
  expect(status).toEqual(0);
  const text = read(`${FOLDER}/App.log`);
  const lines = text.split("\n");
  expect(lines.length).toEqual(4);
  expect(lines[0].byteLength).toEqual(29);   // "2027-01-01 19:36:49.120 plain"
  expect(lines[0].endsWith(" plain")).toEqual(true);
  expect(lines[1].endsWith(" warning: odd")).toEqual(true);
  expect(lines[2].endsWith(" error: bad")).toEqual(true);
}

test "a report ends with the log's last lines" {
  const text = "one\ntwo\nthree\n";
  expect(lastLines(in text, 2)).toEqual("two\nthree\n");
  expect(lastLines(in text, 9)).toEqual(text);
  const open = "one\ntwo";
  expect(lastLines(in open, 1)).toEqual("two");
  const none = "";
  expect(lastLines(in none, 3)).toEqual("");
}

@thread(main)
test "the log is in the app's log folder, under its name" {
  const path = logFile();
  expect(path.startsWith(logFolder())).toEqual(true);
  expect(path.endsWith(".log")).toEqual(true);
}
