import { expect } from "std/test";
import { thread } from "std/thread";
import AppKit from "AppKit/AppKit.h";
import { putText, textOf } from "../src/macos/clipboard.zs";
// shortcut: builds the dialog module, which declares the callback types the
// Platform trait names; Z leaves them out of a build that uses none. Drop once
// Z declares a trait's closure types itself.
import { openFile } from "../src/dialog.zs";

function shown(in text: Option<String>): String {
  return match (in text) {
    some(value) => copy value;
    none => "<none>";
  };
}

@thread(main)
test "text written to a pasteboard reads back; an empty one reads as none" {
  // A private pasteboard: tests never touch the user's clipboard.
  const board = AppKit.NSPasteboard.pasteboardWithUniqueName();
  const before = textOf(board);
  expect(shown(before)).toEqual("<none>");
  const wrote = attempt putText(board, "zapp ✓ 1");
  const problem = match (wrote) {
    success => "";
    failure(error) => copy error.message;
  };
  expect(problem).toEqual("");
  const after = textOf(board);
  expect(shown(after)).toEqual("zapp ✓ 1");
  board.clearContents();
  const cleared = textOf(board);
  expect(shown(cleared)).toEqual("<none>");
  board.releaseGlobally();
}
