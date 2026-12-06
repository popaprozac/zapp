// Hands URLs and files to the system: the default browser or app, the file
// manager, the trash. Main thread only.

import { thread } from "std/thread";
import { ShellError as PlatformShellError } from "./platform.zs";
import { platform } from "./target.zs";

export type ShellError = PlatformShellError;

// Opens `address` in its default app: web URLs in the browser, mailto in mail.
export function openURL(in address: String): void throws ShellError on thread.main {
  try platform().openURL(in address);
}

// Opens a file or folder in its default app.
export function openPath(in path: String): void throws ShellError on thread.main {
  try platform().openPath(in path);
}

// Shows the file or folder selected in the file manager.
export function reveal(in path: String): void throws ShellError on thread.main {
  try platform().reveal(in path);
}

// Moves the file or folder to the trash.
export function trash(in path: String): void throws ShellError on thread.main {
  try platform().trash(in path);
}
