// Only refusals are tested: success opens a browser, Finder, or the Trash.
import { expect } from "std/test";
import { thread } from "std/thread";
import { existing } from "../src/macos/shell.zs";
import { ShellError, openPath, openURL, reveal, trash } from "../src/shell.zs";

function why(in result: Result<void, ShellError>): String {
  return match (in result) {
    success => "ok";
    failure(error) => copy error.message;
  };
}

@thread(main)
test "text without a scheme is not a URL" {
  const opened = attempt openURL("not a url");
  expect(why(opened)).toEqual("not a URL: not a url");
  const relative = attempt openURL("/just/a/path");
  expect(why(relative)).toEqual("not a URL: /just/a/path");
}

@thread(main)
test "path actions refuse a missing file" {
  const missing = "/nonexistent/zapp-shell-test";
  const opened = attempt openPath(missing);
  expect(why(opened)).toEqual("no file at /nonexistent/zapp-shell-test");
  const revealed = attempt reveal(missing);
  expect(why(revealed)).toEqual("no file at /nonexistent/zapp-shell-test");
  const trashed = attempt trash(missing);
  expect(why(trashed)).toEqual("no file at /nonexistent/zapp-shell-test");
}

@thread(main)
test "an existing path becomes a file URL" {
  const found = attempt existing("/");
  let shown = "<none>";
  match (found) {
    success(url) => {
      const text = url.absoluteString;
      if (text != null) {
        const value: String = text;
        shown = value;
      }
    }
    failure(error) => shown = copy error.message;
  }
  expect(shown).toEqual("file:///");
}
