// Names only: files are created in a fresh temporary folder, then removed.
import fs from "std/fs";
import { expect } from "std/test";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { uniqueDestination } from "../src/macos/downloads.zs";

@thread(main)
function scratchFolder(): String {
  const base: String = WebKit.NSTemporaryDirectory();
  const id: String = WebKit.NSUUID.UUID().UUIDString;
  const folder = `${base}zapp-downloads-${id}`;
  const made = attempt fs.createDirectories(folder);
  return folder;
}

// NSError** methods aren't imported, so this one is Objective-C.
@thread(main)
function touch(in path: String): void {
  const created = WebKit.NSFileManager.defaultManager.createFileAtPath(copy path, contents: null, attributes: null);
}

@thread(main)
@raw(objc)
function removeAll(in folder: WebKit.NSString): void {
  [[NSFileManager defaultManager] removeItemAtPath:folder error:nil];
}

@thread(main)
test "a free name is used as is; a taken one gets the next number" {
  const folder = scratchFolder();
  const first = uniqueDestination(in folder, "report.csv");
  expect(first).toEqual(`${folder}/report.csv`);
  touch(in first);
  const second = uniqueDestination(in folder, "report.csv");
  expect(second).toEqual(`${folder}/report 2.csv`);
  touch(in second);
  const third = uniqueDestination(in folder, "report.csv");
  expect(third).toEqual(`${folder}/report 3.csv`);
  touch(`${folder}/README`);
  const plain = uniqueDestination(in folder, "README");
  expect(plain).toEqual(`${folder}/README 2`);
  const made: WebKit.NSString = copy folder;
  removeAll(in made);
}

@thread(main)
test "a page can't pick the folder or an empty name" {
  const folder = scratchFolder();
  const climbed = uniqueDestination(in folder, "../../etc/passwd");
  expect(climbed).toEqual(`${folder}/passwd`);
  const empty = uniqueDestination(in folder, "");
  expect(empty).toEqual(`${folder}/download`);
  const dots = uniqueDestination(in folder, "..");
  expect(dots).toEqual(`${folder}/download`);
  const made: WebKit.NSString = copy folder;
  removeAll(in made);
}
