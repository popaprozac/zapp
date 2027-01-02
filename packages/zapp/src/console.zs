// What the app says as it runs, for who develops it and who helps its users.
// The same words as in Z and in a page:
//   import console from "zapp/console";
//   console.warn("The server is slow");
// It prints where the app was started: `zapp dev`, a terminal, or the file or
// program its output goes to. A built app opened any other way has no such
// place, so there the lines go to its log, logFile() from zapp/files, each with
// its time. What the system's libraries and std/console print goes there too, as
// it is. At 5 MB the log becomes "<name>.old.log", in place of the one before.
// Any thread may print.

import native from "./watch.h";

export function log(in text: String): void {
  native.zapp_print(0, text);
}

export function warn(in text: String): void {
  native.zapp_print(1, text);
}

export function error(in text: String): void {
  native.zapp_print(2, text);
}
