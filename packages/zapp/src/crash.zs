// Why the app stopped the last time, when it crashed. watch.h notes it as it
// happens; the next start makes a report of that.

import fs from "std/fs";
import { Once, OnceLifetime } from "std/sync";
import { thread } from "std/thread";
import console from "./console.zs";
import { fileIn, logFile, logFolder } from "./files.zs";
import { platform } from "./target.zs";
import native from "./watch.h";

// The app's last crash. Zapp sends it nowhere: the app asks the user, and sends
// `file` or what it likes of it.
export struct Crash {
  reason: String;          // "It used memory that isn't its own, at 0x10"
  version: String;         // the app's then, zapp.json's app.version, or ""
  stack: Array<String>;    // the functions it was in, the innermost first
  file: String;            // a text with all of this, the system and the log's last lines; the next crash replaces it
}

// The crash that ended the app's last run, or none when that one ended by
// itself. Some things leave no report: the user forcing the app to quit, the
// system ending it for want of memory, and on Windows an error that it handles
// itself, as a broken heap. A page's own process is another:
// WebView's onProcessEnded tells of that.
@thread(main)
export function lastCrash(): Option<Crash> {
  const state = crashes.get();
  return copy state.last;
}

@thread(main)
internal class Crashes {
  last: Option<Crash>;
}

const crashes = Once<Crashes>();

const LINES: usize = 100;   // of the log, in a report

// Before the app's first window: reads what the last run left, then watches
// this one.
@thread(main)
internal function watchApp(): OnceLifetime<Crashes> {
  const system = platform();
  const folder = logFolder();
  const name = system.appName();
  const note = fileIn(copy folder, `${name}.crash`);
  const report = fileIn(copy folder, `${name}.crash.txt`);
  const path = logFile();
  const last = reportCrash(in name, in note, in path, in report);
  const old = fileIn(copy folder, `${name}.old.log`);
  native.zapp_watch_crashes(path, old, note, system.appVersion());
  match (in last) {
    some(crash) => console.error(`The last run crashed. ${crash.reason}. The report is ${crash.file}`);
    none => {}
  }
  return crashes.initialize(new Crashes({ last: last }));
}

// Makes the note of a crash into a report with the log's last lines, and takes
// the note away, so the next start doesn't tell of it again.
internal function reportCrash(in name: String, in note: String, in log: String, in report: String): Option<Crash> {
  if (!fs.exists(note)) return Option.none;
  const read = attempt fs.readText(note);
  // The note's own file becomes the report: like the log, only the user may read it.
  match (attempt fs.replace(note, report)) {
    success => {}
    failure(_) => { const gone = attempt fs.delete(note); }
  }
  const text = match (read) {
    success(found) => found;
    failure(_) => "";
  };
  let crash = Crash({ reason: "", version: "", stack: Array<String>(), file: copy report });
  let inStack = false;
  const lines = text.split("\n");
  for (const line of lines) {
    if (inStack) {
      if (line.startsWith("  ")) crash.stack.push(line.copyBytes(2, line.byteLength));
    } else if (line.startsWith("reason: ")) {
      crash.reason = line.copyBytes(8, line.byteLength);
    } else if (line.startsWith("version: ")) {
      crash.version = line.copyBytes(9, line.byteLength);
    } else if (line == "stack:") {
      inStack = true;
    }
  }
  if (crash.reason == "") return Option.none;   // it couldn't even be noted
  const printed = match (attempt fs.readText(log)) {
    success(found) => lastLines(in found, LINES);
    failure(_) => "";
  };
  match (attempt fs.writeText(report, `${name} stopped unexpectedly.\n\n${text}\nThe last lines of its log:\n${printed}`)) {
    success => {}
    failure(problem) => console.error(`The crash report ${report} couldn't be written: ${problem}`);
  }
  return Option.some(crash);
}

internal function lastLines(in text: String, count: usize): String {
  let start = text.byteLength;
  let found: usize = 0;
  while (start > 0) {
    if (text.byteAt(start - 1) == 10 && start < text.byteLength) {
      found = found + 1;
      if (found == count) break;
    }
    start = start - 1;
  }
  return text.copyBytes(start, text.byteLength);
}
