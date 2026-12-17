// File panels and message alerts. Each call is app-modal and returns when the
// user answers. Main thread only.

import { thread } from "std/thread";
import { MessageOptions, OpenDialogOptions, SaveDialogOptions } from "./platform.zs";
import { platform } from "./target.zs";

export { FileFilter, MessageOptions, OpenDialogOptions, SaveDialogOptions } from "./platform.zs";

// A file's path, or none when the user cancels.
@thread(main)
export function openFile(in options: OpenDialogOptions): Option<String> {
  return platform().openFile(in options);
}

@thread(main)
export function openFiles(in options: OpenDialogOptions): Option<Array<String>> {
  return platform().openFiles(in options);
}

@thread(main)
export function openDirectory(in options: OpenDialogOptions): Option<String> {
  return platform().openDirectory(in options);
}

// Where to save, or none when the user cancels. Nothing is written.
@thread(main)
export function saveFile(in options: SaveDialogOptions): Option<String> {
  return platform().saveFile(in options);
}

// The index of the button pressed, or none when the app closed the alert.
@thread(main)
export function message(in options: MessageOptions): Option<usize> {
  return platform().message(in options);
}
