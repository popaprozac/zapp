// The clipboard's image.
@thread(main);

import { bytesIn } from "./answers.zs";
import gnome from "./gnome.h";

// Gives the clipboard's image as a PNG, whatever kind it is there, or none.
// shortcut: GTK makes the PNG on the main thread, a moment for a picture of the
// whole screen; do it on another if that's felt.
export function readPicture(done: @thread(main) (png: Option<Array<u8>>) => void): void {
  const display = gnome.gdk_display_get_default();
  if (display == null) {
    done(Option.none);
    return;
  }
  const clipboard = gnome.gdk_display_get_clipboard(display);
  gnome.gdk_clipboard_read_texture_async_then(clipboard, null, move (source, result) => {
    const image = gnome.gdk_clipboard_read_texture_finish(source, result, null);
    if (image == null) {
      done(Option.none);
      return;
    }
    const png = gnome.gdk_texture_save_to_png_bytes(image);
    const stream = gnome.g_memory_input_stream_new_from_bytes(png);
    done(Option.some(bytesIn(stream)));
  });
}

// GTK offers it as a PNG and as the other kinds it can make.
export function writePicture(in png: Array<u8>): boolean {
  const display = gnome.gdk_display_get_default();
  if (display == null) return false;
  const bytes = gnome.g_bytes_new(png);
  const image = gnome.gdk_texture_new_from_bytes(bytes, null);
  if (image == null) return false;
  const clipboard = gnome.gdk_display_get_clipboard(display);
  gnome.gdk_clipboard_set_texture(clipboard, image);
  return true;
}
