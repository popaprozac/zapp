import { expect } from "std/test";
import { thread } from "std/thread";
import AppKit from "AppKit/AppKit.h";
import { putText, textOf } from "../src/macos/clipboard.zs";

@thread(main)
test "text written to a pasteboard reads back; an empty one reads as none" {
  // A private pasteboard: tests never touch the user's clipboard.
  const board = AppKit.NSPasteboard.pasteboardWithUniqueName();
  const before = textOf(board);
  expect(move before ?? "<none>").toEqual("<none>");
  const wrote = attempt putText(board, "zapp ✓ 1");
  const problem = match (wrote) {
    success => "";
    failure(error) => copy error.message;
  };
  expect(problem).toEqual("");
  const after = textOf(board);
  expect(move after ?? "<none>").toEqual("zapp ✓ 1");
  board.clearContents();
  const cleared = textOf(board);
  expect(move cleared ?? "<none>").toEqual("<none>");
  board.releaseGlobally();
}
