// Windows a page may act on. For now only its own: the page's bridge must
// grant each call (windowMinimize, windowZoom, windowClose from zapp/grants).
import { granted } from "./granted.ts";

export interface ZWindow {
  minimize(): Promise<void>;
  // Between the user's size and the largest that fits, like Option-clicking
  // the green button.
  zoom(): Promise<void>;
  // Like the close button. The page goes away with its window, so the
  // promise may never settle.
  close(): Promise<void>;
}

// The calls carry no window: native acts on the window of the page that sent
// them.
export function currentWindow(): ZWindow {
  return {
    minimize: () => call("zapp.window.minimize"),
    zoom: () => call("zapp.window.zoom"),
    close: () => call("zapp.window.close"),
  };
}

async function call(name: string): Promise<void> {
  await granted(name)({});
}
