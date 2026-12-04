// Windows a page may act on. For now only its own: the page's bridge must
// grant each call (windowMinimize, windowZoom, windowClose,
// windowStartDragging from zapp/grants).
import { granted } from "./granted.ts";

export interface ZWindow {
  minimize(): Promise<void>;
  // Between the user's size and the largest that fits, like Option-clicking
  // the green button.
  zoom(): Promise<void>;
  // Like the close button. The page goes away with its window, so the
  // promise may never settle.
  close(): Promise<void>;
  // Moves the window with the mouse while the user holds the button. Call it
  // on mousedown; data-zapp-drag does this for you.
  startDragging(): Promise<void>;
}

// The calls carry no window: native acts on the window of the page that sent
// them.
export function currentWindow(): ZWindow {
  return {
    minimize: () => call("zapp.window.minimize"),
    zoom: () => call("zapp.window.zoom"),
    close: () => call("zapp.window.close"),
    startDragging: () => call("zapp.window.startDragging"),
  };
}

// Pressing inside an element marked data-zapp-drag moves the window, like a
// title bar. Controls inside it stay clickable, and a double click is left to
// the page.
const controls = "button, input, select, textarea, a, [contenteditable]";

export function dragsWindow(event: Pick<MouseEvent, "button" | "detail" | "target">): boolean {
  const target = event.target as Element | null;
  if (event.button !== 0 || event.detail > 1 || !target?.closest) return false;
  return target.closest("[data-zapp-drag]") !== null && target.closest(controls) === null;
}

if (typeof document !== "undefined") {
  document.addEventListener("mousedown", (event) => {
    if (dragsWindow(event)) currentWindow().startDragging().catch(console.error);
  });
}

async function call(name: string): Promise<void> {
  await granted(name)({});
}
