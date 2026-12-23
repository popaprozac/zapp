// Windows a page may act on: its own, and the ones its bridge lists. The page's
// bridge must grant each call (windowMinimize, windowZoom, windowClose,
// windowStartDragging, windowDoubleClickTitleBar, windowOpen from
// zapp/grants).
import { granted } from "./granted.ts";

// Opens a window the app named with app.windows(), as zapp/window's
// openWindow does: with a key, the window open by that name and key comes to
// the front; without one, each call opens another, unless the app made it
// single. A name the bridge's windowOpen doesn't list, or the app didn't give,
// rejects with a CommandError whose error is { message }.
export async function openWindow(name: string, key = ""): Promise<void> {
  await granted("zapp.window.open")({ name, key });
}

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
  // Does what double-clicking the title bar does, as set in System Settings:
  // zoom, fill, minimize, or nothing. data-zapp-drag does this for you.
  doubleClickTitleBar(): Promise<void>;
}

// The calls carry no window: native acts on the window of the page that sent
// them.
export function currentWindow(): ZWindow {
  return {
    minimize: () => call("zapp.window.minimize"),
    zoom: () => call("zapp.window.zoom"),
    close: () => call("zapp.window.close"),
    startDragging: () => call("zapp.window.startDragging"),
    doubleClickTitleBar: () => call("zapp.window.doubleClickTitleBar"),
  };
}

// An element marked data-zapp-drag acts like a title bar: pressing moves the
// window, double-clicking does what System Settings says, and its text can't
// be selected. Controls inside it stay clickable, and text fields editable.
const controls = "button, input, select, textarea, a, [contenteditable]";

export function inDragRegion(event: Pick<MouseEvent, "button" | "target">): boolean {
  const target = event.target as Element | null;
  if (event.button !== 0 || !target?.closest) return false;
  return target.closest("[data-zapp-drag]") !== null && target.closest(controls) === null;
}

// Zero specificity: any rule the page writes wins.
const dragRegionStyle =
  ":where([data-zapp-drag]){-webkit-user-select:none;user-select:none}" +
  ":where([data-zapp-drag] :is(input,textarea,[contenteditable])){-webkit-user-select:text;user-select:text}";

if (typeof document !== "undefined") {
  const style = document.createElement("style");
  style.textContent = dragRegionStyle;
  (document.head ?? document.documentElement).prepend(style);

  // A double click acts on release, and not if the mouse moved, as on a
  // title bar.
  let pressedAt = { x: 0, y: 0 };
  document.addEventListener("mousedown", (event) => {
    if (!inDragRegion(event)) return;
    event.preventDefault(); // focus stays where it is, and images don't drag
    if (event.detail === 1) currentWindow().startDragging().catch(console.error);
    if (event.detail === 2) pressedAt = { x: event.clientX, y: event.clientY };
  });
  document.addEventListener("mouseup", (event) => {
    if (event.detail !== 2 || !inDragRegion(event)) return;
    if (event.clientX === pressedAt.x && event.clientY === pressedAt.y) {
      currentWindow().doubleClickTitleBar().catch(console.error);
    }
  });
}

async function call(name: string): Promise<void> {
  await granted(name)({});
}
