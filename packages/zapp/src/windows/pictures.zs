// The clipboard's image.
@thread(main);

import win from "./pictures.h";

// Gives the clipboard's image as a PNG, whatever kind it is there, or none.
// shortcut: Windows makes the PNG on the main thread, a moment for a picture of
// the whole screen; do it on another if that's felt.
export function readPicture(done: @thread(main) (png: Option<Array<u8>>) => void): void {
  const size = win.win_picture_read();
  if (size == 0) {
    done(Option.none);
    return;
  }
  let png = Array<u8>();
  png.appendRepeated(0, usize(size));
  win.win_picture_take(inout png);
  done(Option.some(move png));
}

export function writePicture(in png: Array<u8>): boolean {
  return win.win_picture_write(png) != 0;
}
