import { expect } from "std/test";
import { endOf, folderOf, nameOf } from "../files.zs";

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
