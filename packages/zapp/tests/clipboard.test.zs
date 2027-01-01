import { expect } from "std/test";
import { thread } from "std/thread";
import AppKit from "AppKit/AppKit.h";
import { filesOf, imageOf, putFiles, putImage, putText, textOf } from "../src/macos/clipboard.zs";
import { writeImage } from "../src/clipboard.zs";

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

@thread(main)
test "files put on a pasteboard read back by path, whatever is in their names, and take a text's place" {
  const board = AppKit.NSPasteboard.pasteboardWithUniqueName();
  expect(filesOf(board).length).toEqual(0);
  const put = attempt putText(board, "before");
  const paths = Array<String>("/etc/hosts", "/tmp/日記 & more.txt");
  const wrote = attempt putFiles(board, in paths);
  const problem = match (wrote) {
    success => "";
    failure(error) => copy error.message;
  };
  expect(problem).toEqual("");
  const back = filesOf(board);
  expect(back.length).toEqual(2);
  expect(copy back[0]).toEqual("/etc/hosts");
  expect(copy back[1]).toEqual("/tmp/日記 & more.txt");
  const image = imageOf(board);
  expect(sizeOf(in image)).toEqual(0);
  board.releaseGlobally();
}

@thread(main)
test "an image reads back as the PNG that was put there, and as one when another app put a TIFF" {
  const board = AppKit.NSPasteboard.pasteboardWithUniqueName();
  const none = imageOf(board);
  expect(sizeOf(in none)).toEqual(0);
  const dot = Array<u8>(
    137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137,
    0, 0, 0, 13, 73, 68, 65, 84, 120, 156, 99, 248, 207, 192, 240, 31, 0, 5, 0, 1, 255, 137, 153, 61, 29, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130
  );
  const wrote = attempt putImage(board, in dot);
  const problem = match (wrote) {
    success => "";
    failure(error) => copy error.message;
  };
  expect(problem).toEqual("");
  const same = imageOf(board);
  expect(sizeOf(in same)).toEqual(i32(dot.length));
  const tiff = board.dataForType(AppKit.NSPasteboardTypeTIFF);
  expect(tiff != null).toEqual(true);
  if (tiff != null) {
    board.clearContents();
    board.setData(tiff, forType: AppKit.NSPasteboardTypeTIFF);
  }
  expect(board.dataForType(AppKit.NSPasteboardTypePNG) == null).toEqual(true);
  const made = imageOf(board);
  match (in made) {
    some(png) => expect(`${png[0]} ${png[1]} ${png[2]} ${png[3]}`).toEqual("137 80 78 71");
    none => expect("no image").toEqual("");
  }
  board.releaseGlobally();
}

@thread(main)
test "what isn't a PNG never reaches the clipboard" {
  const gif = Array<u8>(71, 73, 70, 56, 57, 97, 1, 0);
  const wrote = attempt writeImage(in gif);
  const problem = match (wrote) {
    success => "written";
    failure(error) => copy error.message;
  };
  expect(problem).toEqual("the image isn't a PNG");
}

function sizeOf(in image: Option<Array<u8>>): i32 {
  return match (in image) {
    some(png) => i32(png.length);
    none => 0;
  };
}
