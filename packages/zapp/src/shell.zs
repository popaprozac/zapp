// Hands URLs and files to the system: the default browser or app, the file
// manager, the trash. Main thread only.

import { thread } from "std/thread";
import { ShellError } from "./platform.zs";
import { platform } from "./target.zs";

export { ShellError } from "./platform.zs";

// Opens `address` in its default app: web URLs in the browser, mailto in mail.
@thread(main)
export function openURL(in address: String): void throws ShellError {
  try platform().openURL(in address);
}

// Opens a file or folder in its default app.
@thread(main)
export function openPath(in path: String): void throws ShellError {
  try platform().openPath(in path);
}

// Shows the file or folder selected in the file manager.
@thread(main)
export function reveal(in path: String): void throws ShellError {
  try platform().reveal(in path);
}

// Moves the file or folder to the trash.
@thread(main)
export function trash(in path: String): void throws ShellError {
  try platform().trash(in path);
}
