// The updates, which aren't on Linux yet: no copy of an app takes any, so the
// app calls nothing here but the first.

import { UpdateError, UpdateFile, UpdateSource } from "../platform.zs";

@thread(main)
export function updateSource(): Option<UpdateSource> {
  return Option.none;
}

@thread(main)
export function updateFolder(): String throws UpdateError {
  throw notYet();
}

@thread(main)
export function deleteUpdateFolder(path: String): void {}

@thread(main)
export async function download(address: String, path: String, progress: @thread(main) (got: u64) => void): void throws UpdateError {
  throw notYet();
}

@thread(main)
export function readListing(path: String): String throws UpdateError {
  throw notYet();
}

@thread(main)
export async function prepareUpdate(update: UpdateFile): void throws UpdateError {
  throw notYet();
}

@thread(main)
export async function replaceApp(app: String, version: String, exe: String): void throws UpdateError {
  throw notYet();
}

function notYet(): UpdateError {
  return UpdateError({ message: "App updates aren't on Linux yet" });
}
