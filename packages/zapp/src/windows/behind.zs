// What's behind a window's content, for one opened with that said: Windows'
// compositor draws it, under the title bar, the native views and a page alike.
// Such a window has no picture of its own (WS_EX_NOREDIRECTIONBITMAP), so with
// nothing behind it, it's see-through wherever its content paints nothing.
@thread(main);

import { Once, OnceLifetime, OnceState } from "std/sync";
import console from "../console.zs";
import names from "../shared/names.h";
import win from "./behind.h";

// Windows' numbers.
const BACKDROP: i32 = 38;          // DWMWA_SYSTEMBACKDROP_TYPE, from Windows 11 22H2
const FRAME: i32 = 2;              // DWMWA_NCRENDERING_POLICY
const EDGE: i32 = 34;              // DWMWA_BORDER_COLOR, from Windows 11
const EXTENDED_STYLE: i32 = -20;   // GWL_EXSTYLE
const PASSES: i64 = 0x80020;       // WS_EX_LAYERED | WS_EX_TRANSPARENT: together the mouse goes to what's behind it
const BY_ALPHA: u32 = 2;           // LWA_ALPHA
const ALL: i32 = 32767;            // more than any window's height

// The compositor's number for each.
internal function backdropOf(kind: i32): i32 {
  if (kind == names.ZAPP_SEEN_THROUGH) return 1;
  if (kind == names.ZAPP_ACRYLIC) return 3;
  if (kind == names.ZAPP_TABBED) return 4;
  return 2;   // Mica, a window's own
}

export function setBehind(window: i32, kind: i32): void {
  const handle = win.win_window_handle(window);
  if (handle == null) return;
  const clear = kind == names.ZAPP_SEEN_THROUGH;
  const drawn = draw(window, kind);
  // Windows' own border and shadow would show how big a clear window is. A
  // title bar and its buttons are part of that frame, so a window with those
  // keeps it.
  const alone = clear && win.win_bare(window) != 0;
  win.win_look(handle, FRAME, alone ? 1 : 0);   // DWMNCRP_DISABLED, or as the window's style has it
  win.win_look(handle, EDGE, alone ? -2 : -1);  // DWMWA_COLOR_NONE, or the usual
  win.win_backs(window, drawn || clear || win.win_under(window) != 0 ? 0 : 1);   // an older Windows: WinUI's own
  match (attempt showCaption(window)) {
    success => {}
    failure(status) => console.error(`zapp: a window's buttons aren't shown: DirectComposition answered ${status}`);
  }
}

// Has the compositor draw it. False on an older Windows, which has none.
function draw(window: i32, kind: i32): boolean {
  const handle = win.win_window_handle(window);
  if (handle == null) return false;
  const drawn = win.win_look(handle, BACKDROP, backdropOf(kind)) >= 0;
  // It draws a material only under the frame, so all of the window is frame,
  // from its bottom up: from the top it would draw buttons of its own there. A
  // clear window with so much is white.
  const frame = win.MARGINS({ cxLeftWidth: 0, cxRightWidth: 0, cyTopHeight: 0, cyBottomHeight: drawn && kind != names.ZAPP_SEEN_THROUGH ? ALL : 0 });
  win.DwmExtendFrameIntoClientArea(handle, frame);
  return drawn;
}

// For a window whose pages are now under its native views: WinUI's own Mica,
// which a window has unless it says otherwise, would lie over them.
export function drawUnder(window: i32): void {
  if (win.win_backs(window, 0) == 0) return;   // the compositor does
  if (draw(window, names.ZAPP_USUAL)) win.win_clear(window);
  else win.win_island_plain(window);
}

export function setThrough(window: i32, on: i32): void {
  const handle = win.win_window_handle(window);
  if (handle == null) return;
  const before = win.GetWindowLongPtrW(handle, EXTENDED_STYLE);
  const passes = (before & PASSES) == PASSES;
  if (passes == (on != 0)) return;
  win.SetWindowLongPtrW(handle, EXTENDED_STYLE, before ^ PASSES);
  if (on != 0) win.SetLayeredWindowAttributes(handle, 0, 255, BY_ALPHA);
}

// The buttons caption.h draws are in a window inside this one, which Windows
// shows only as part of the outer one's picture. There's none here, so the
// compositor shows them itself, over the content. The mouse goes to that window
// wherever its picture is shown, even an empty part, and to WinUI elsewhere, and
// the picture goes from one side to the other. So only two parts of it are
// shown: the buttons, and beside them the edge that resizes.
struct Caption {
  window: i32;
  target: win.IDCompositionTarget;
  buttons: win.IDCompositionRectangleClip;
  edge: win.IDCompositionRectangleClip;
}

class Captions {
  device: win.IDCompositionDevice;
  shown: Array<Caption>;
  life: Option<OnceLifetime<Captions>>;   // as long as the process
}

const root = Once<Captions>();

function showCaption(window: i32): void throws win.HRESULT {
  const handle = win.win_window_handle(window);
  const drawn = win.win_caption_window(window);
  if (handle == null || drawn == null) return;
  if (root.state() != OnceState.initialized) {
    const device = try win.DCompositionCreateDevice<win.IDCompositionDevice>(null);
    const made = new Captions({ device, shown: Array<Caption>(), life: Option.none });
    let kept = made;
    kept.life = Option.some(root.initialize(move made));
    win.win_caption_listen(move (which, left, right, bottom, edge): void => {
      match (attempt placeCaption(which, left, right, bottom, edge)) {
        success => {}
        failure(status) => console.error(`zapp: a window's buttons stay where they were: DirectComposition answered ${status}`);
      }
    });
  }
  let all = root.get();
  // shortcut: a closed window's stays until the next one opens; a word from
  // core.h when that matters.
  let still = Array<Caption>();
  for (const each of all.shown) {
    if (each.window == window) return;
    if (win.win_window_handle(each.window) != null) still.push(copy each);
  }
  const target = try all.device.CreateTargetForHwnd(handle, true);   // over the window's own children
  const whole = try all.device.CreateVisual();
  const picture = try all.device.CreateSurfaceFromHwnd(drawn);
  const buttons = try all.device.CreateRectangleClip();
  const edge = try all.device.CreateRectangleClip();
  for (const part of [buttons, edge]) {
    const visual = try all.device.CreateVisual();
    try visual.SetContent(picture);
    try visual.SetClip(part);
    try whole.AddVisual(visual, true, null);
  }
  try target.SetRoot(whole);
  still.push(Caption({ window, target, buttons, edge }));
  all.shown = still;
  win.win_caption_again(window);
}

function placeCaption(window: i32, left: i32, right: i32, bottom: i32, edge: i32): void throws win.HRESULT {
  const all = root.get();
  for (const each of all.shown) {
    if (each.window != window) continue;
    try cut(each.buttons, left, right, bottom);
    try cut(each.edge, 0, left, edge);
    try all.device.Commit();
  }
}

function cut(in part: win.IDCompositionRectangleClip, left: i32, right: i32, bottom: i32): void throws win.HRESULT {
  try part.SetLeft(f32(left));
  try part.SetTop(0);
  try part.SetRight(f32(right));
  try part.SetBottom(f32(bottom));
}
