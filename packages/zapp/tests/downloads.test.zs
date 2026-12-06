// Names only: files are created in a fresh temporary folder, then removed.
import { expect } from "std/test";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { uniqueDestination } from "../src/macos/downloads.zs";

function scratchFolder(): String on thread.main {
  const base: String = WebKit.NSTemporaryDirectory();
  const id: String = WebKit.NSUUID.UUID().UUIDString;
  const folder = `${base}zapp-downloads-${id}`;
  const path: WebKit.NSString = copy folder;
  makeFolder(in path);
  return folder;
}

// NSError** methods aren't imported, so these two are Objective-C.
function makeFolder(in folder: WebKit.NSString): void on thread.main = raw objc {
  [[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
}

function touch(in path: String): void on thread.main {
  const created = WebKit.NSFileManager.defaultManager.createFileAtPath(copy path, contents: null, attributes: null);
}

function removeAll(in folder: WebKit.NSString): void on thread.main = raw objc {
  [[NSFileManager defaultManager] removeItemAtPath:folder error:nil];
}

test "a free name is used as is; a taken one gets the next number" on thread.main {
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

test "a page can't pick the folder or an empty name" on thread.main {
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
