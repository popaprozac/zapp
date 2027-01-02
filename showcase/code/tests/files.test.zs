import fs from "std/fs";
import { target } from "std/target";
import { expect } from "std/test";
import { Kind, endOf, folderOf, isIn, moved, nameFrom, nameOf, nameProblem, place } from "../files.zs";

test "a file's name and folder" {
  expect(nameOf("/Users/ana/code/ferry.ts")).toEqual("ferry.ts");
  expect(folderOf("/Users/ana/code/ferry.ts", "/Users/ana")).toEqual("~/code");
  expect(folderOf("/Users/anatole/ferry.ts", "/Users/ana")).toEqual("/Users/anatole");
  expect(nameOf("C:\\Users\\ana\\ferry.ts")).toEqual("ferry.ts");
}

test "a long folder keeps its end" {
  expect(endOf("~/code/harbor/web")).toEqual("…/harbor/web");
  expect(endOf("C:\\Users\\ana\\code")).toEqual("…\\ana\\code");
  expect(endOf("~/code/harbor")).toEqual("~/code/harbor");
  expect(endOf("/tmp")).toEqual("/tmp");
  expect(endOf("~")).toEqual("~");
  expect(endOf("/")).toEqual("/");
}

test "a name that can't be used" {
  expect(nameFrom("  ferry.ts ")).toEqual("ferry.ts");
  expect(nameFrom("   ")).toEqual("");
  for (const name of ["ferry.ts", "web/ferry.ts", ".env", "..ferry", "a b.ts", "café.ts"]) {
    expect(nameProblem(name, Kind.file, true)).toEqual("");
  }
  expect(nameProblem("web/ferry.ts", Kind.rename, false)).toEqual("A name can't have / in it");
  expect(nameProblem("web//ferry.ts", Kind.file, false)).toEqual("A name is missing beside /");
  expect(nameProblem("../ferry.ts", Kind.file, false)).toEqual("A name can't be ..");
  // The end may be on the way to a name that can.
  for (const name of ["web/", ".", "web/.."]) {
    expect(nameProblem(name, Kind.folder, false)).toEqual("");
    expect(nameProblem(name, Kind.folder, true) == "").toEqual(false);
  }
  expect(nameProblem("a:b", Kind.file, true)).toEqual(target.windows ? "A name can't have : in it" : "");
}

const root = "build/files-test";

// Where it is from `root` on, or why not.
function placed(kind: Kind, in before: String, in name: String): String {
  return match (attempt place(kind, root, before, name)) {
    success(done) => done.path.copyBytes(root.byteLength, done.path.byteLength);
    failure(problem) => problem;
  };
}

function textOf(in path: String): String {
  return match (attempt fs.readText(`${root}/${path}`)) {
    success(text) => text;
    failure(problem) => problem;
  };
}

function put(in path: String, in text: String): void {
  match (attempt fs.writeText(`${root}/${path}`, text)) {
    success => {}
    failure(_) => {}   // the checks after it see that
  }
}

test "making and renaming never take another file's place" {
  const cleared = attempt fs.deleteTree(root);
  const made = attempt fs.createDirectories(root);
  expect(placed(Kind.file, "", "ferry.ts")).toEqual("/ferry.ts");
  expect(textOf("ferry.ts")).toEqual("");
  put("ferry.ts", "ferry");
  expect(placed(Kind.file, "", "ferry.ts")).toEqual("“ferry.ts” is already there");
  expect(placed(Kind.folder, "", "ferry.ts")).toEqual("“ferry.ts” is already there");
  expect(textOf("ferry.ts")).toEqual("ferry");

  // The folders in a name are made too.
  expect(placed(Kind.file, "", "web/icons/arrow.ts")).toEqual("/web/icons/arrow.ts");
  expect(placed(Kind.folder, "", "empty")).toEqual("/empty");
  put("web/look.ts", "look");

  // A folder goes with what's in it, and not in the place of an empty one.
  expect(placed(Kind.rename, "web", "empty")).toEqual("“empty” is already there");
  expect(placed(Kind.rename, "ferry.ts", "web")).toEqual("“web” is already there");
  expect(placed(Kind.rename, "web", "page")).toEqual("/page");
  expect(textOf("page/look.ts")).toEqual("look");

  // Other capitals are another name, also where the disk takes them for the same.
  expect(placed(Kind.rename, "ferry.ts", "Ferry.ts")).toEqual("/Ferry.ts");
  expect(textOf("Ferry.ts")).toEqual("ferry");
  const names = match (attempt fs.list(root)) {
    success(all) => all;
    failure(_) => Array<String>();
  };
  let all = "";
  for (const name of names) {
    all = `${all}${name} `;
  }
  expect(all).toEqual("Ferry.ts empty page ");
  expect(placed(Kind.rename, "gone.ts", "here.ts").contains("/")).toEqual(false);
}

test "paths follow what they're in" {
  expect(moved("/code/web/app.ts", "/code/web", "/code/page")).toEqual("/code/page/app.ts");
  expect(moved("/code/web", "/code/web", "/code/page")).toEqual("/code/page");
  expect(moved("/code/web-2/app.ts", "/code/web", "/code/page")).toEqual("/code/web-2/app.ts");
  expect(isIn("/code/web-2", "/code/web")).toEqual(false);
}
