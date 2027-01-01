import { expect } from "std/test";
import { fit, scattered, wordOf } from "../fit.zs";

function fits(in typed: String, in text: String, start: usize = 0): i32 {
  const word = wordOf(typed);
  return fit(text, start, word);
}

function has(in text: String, in typed: String): boolean {
  const word = wordOf(typed);
  return scattered(text, 0, word);
}

test "the start of a name fits best, then a word in it, its words' starts, and anywhere" {
  expect(fits("fo", "folder.zs")).toEqual(1);
  expect(fits("FOLD", "folder.zs")).toEqual(1);
  expect(fits("test", "folder.test.zs")).toEqual(2);
  expect(fits("bar", "findBar.zx")).toEqual(2);
  expect(fits("edte", "editors.test.zs")).toEqual(3);
  expect(fits("old", "folder.zs")).toEqual(4);
  expect(fits("test", "latest.test.zs")).toEqual(2);   // the better of two places
  expect(fits("zxq", "folder.zs")).toEqual(0);
  expect(fits("folder.zs.", "folder.zs")).toEqual(0);
  expect(fits("", "folder.zs")).toEqual(0);
}

test "a space goes to the next word" {
  expect(fits("find folder", "Find in Folder…")).toEqual(3);
  expect(fits(" open fo ", "Open Folder…")).toEqual(1);
  expect(fits("code main", "code/main.zx")).toEqual(3);
  expect(fits("  ", "a b")).toEqual(0);
}

test "a path fits from where it starts" {
  const path = "/harbor/code/main.zx";
  expect(fits("code/main", path, 8)).toEqual(1);
  expect(fits("harbor", path, 8)).toEqual(0);
}

test "scattered letters keep their order" {
  expect(has("folder.zs", "fdz")).toEqual(true);
  expect(has("folder.zs", "zdf")).toEqual(false);
  expect(has("Find in Folder…", "fn fr")).toEqual(true);
}
