// File panels and message alerts. Each call is app-modal and returns when the
// user answers. Main thread only.

import { thread } from "std/thread";
import {
  FileFilter as PlatformFileFilter,
  MessageOptions as PlatformMessageOptions,
  OpenDialogOptions as PlatformOpenDialogOptions,
  SaveDialogOptions as PlatformSaveDialogOptions,
} from "./platform.zs";
import { platform } from "./target.zs";

export type FileFilter = PlatformFileFilter;
export type OpenDialogOptions = PlatformOpenDialogOptions;
export type SaveDialogOptions = PlatformSaveDialogOptions;
export type MessageOptions = PlatformMessageOptions;

// A file's path, or none when the user cancels.
export function openFile(in options: OpenDialogOptions): Option<String> on thread.main {
  return platform().openFile(in options);
}

export function openFiles(in options: OpenDialogOptions): Option<Array<String>> on thread.main {
  return platform().openFiles(in options);
}

export function openDirectory(in options: OpenDialogOptions): Option<String> on thread.main {
  return platform().openDirectory(in options);
}

// Where to save, or none when the user cancels. Nothing is written.
export function saveFile(in options: SaveDialogOptions): Option<String> on thread.main {
  return platform().saveFile(in options);
}

// The index of the button pressed, or none when the app closed the alert.
export function message(in options: MessageOptions): Option<usize> on thread.main {
  return platform().message(in options);
}
