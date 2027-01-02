// Resizing a window whose views WinUI draws. Windows moves the edge at once and
// WinUI draws a frame later, so a row along the bottom shook as an edge was
// dragged. Here the views go first: at each frame they're laid out for where
// the mouse has the edge, and at the next, when they're drawn, the edge follows.
//
// shortcut: a page is drawn by the browser's own process, which doesn't say
// when it has, so a page's rows still shake, as Edge's do; when WebView2 tells.
@thread(main);

import { Edges, Inner, innerAt, isBehind, isNearRefresh, sameEdges, stillGoes } from "./edges.zs";
import { startGaps } from "./gaps.zs";
import win from "./resize.h";
import native from "../shared/native.h";

// Windows' numbers.
const SIZE_ONLY: u32 = 0x0014;   // SWP_NOZORDER | SWP_NOACTIVATE: it stays behind what it's behind
const ESCAPE: i32 = 0x1b;        // VK_ESCAPE

// The user drags one edge at a time.
class Drag {
  window: i32;      // whose, or 0
  wanted: Edges;    // where the mouse has it
  held: Edges;      // where the window was when the mouse last moved
  drawn: Edges;     // where its views were last laid out for
  put: Edges;       // where the window is
  leads: boolean;   // its views are laid out for `drawn`, and it isn't there yet
  left: boolean;    // the edge was let go, and the window still has to get there
}

export function startSystem(): void {
  native.zapp_start();
  startGaps();
  const none = Edges({ left: 0, top: 0, right: 0, bottom: 0 });
  const drag = new Drag({ window: 0, wanted: none, held: none, drawn: none, put: none, leads: false, left: false });
  win.win_edge_listen(move (what, window, left, top, right, bottom) => heard(drag, what, window, Edges({ left, top, right, bottom })));
}

function heard(drag: Drag, what: i32, window: i32, at: Edges): i32 {
  if (what == win.WIN_EDGE_ASKED) return asked(drag, window, at) ? 1 : 0;
  if (window != drag.window) return 0;
  if (what == win.WIN_EDGE_MOVES) return !drag.left && isBehind(at, drag.held, drag.put, escaped()) ? 1 : 0;
  if (what == win.WIN_EDGE_DRAWS) follow(drag);
  if (what == win.WIN_EDGE_GOES) passRefresh(window, at);
  if (what == win.WIN_EDGE_LEFT) letGo(drag);
  return 0;
}

// False where Windows resizes it by itself: a window without WinUI, or a user
// who has Windows drag an outline in place of the window.
function asked(drag: Drag, window: i32, to: Edges): boolean {
  let now = drag;
  if (drag.window != window) {
    if (win.win_drags_outline() != 0 || win.win_frames(window, 1) == 0) return false;
    const at = edgesOf(window);
    now.window = window;
    now.drawn = at;
    now.put = at;
    now.leads = false;
  } else if (!drag.leads) win.win_frames(window, 1);
  now.wanted = to;
  now.held = edgesOf(window);
  now.left = false;
  return true;
}

function follow(drag: Drag): void {
  let now = drag;
  if (drag.left && !sameEdges(edgesOf(drag.window), drag.put)) return end(drag);   // something else has moved it
  if (drag.leads) {
    now.leads = false;
    put(drag, drag.drawn);
  }
  if (sameEdges(drag.drawn, drag.wanted)) {
    if (drag.left) end(drag);
    return;
  }
  const inner = innerAt(drag.wanted, edgesOf(drag.window), innerOf(drag.window));
  now.drawn = drag.wanted;
  now.leads = true;
  win.win_lay_out(drag.window, inner.left, inner.top, inner.width, inner.height);
  win.win_frames(drag.window, 1);   // the next frame too, which WinUI skips when nothing changes
}

// The window may still be a step behind the mouse.
function letGo(drag: Drag): void {
  if (!stillGoes(edgesOf(drag.window), drag.put, escaped())) return end(drag);
  let now = drag;
  now.left = true;
  win.win_frames(drag.window, 1);
}

function end(drag: Drag): void {
  const window = drag.window;
  let now = drag;
  now.window = 0;
  win.win_frames(window, 0);
  win.win_lay_out(window, 0, 0, 0, 0);
}

function put(drag: Drag, to: Edges): void {
  const handle = win.win_window_handle(drag.window);
  if (handle == null) return;
  let now = drag;
  now.put = to;
  win.SetWindowPos(in handle, null, to.left, to.top, to.right - to.left, to.bottom - to.top, SIZE_ONLY);
  now.put = edgesOf(drag.window);   // where the window's limits let it
}

// Windows moves a window with all that's in it, and only then can island.h put
// WinUI's surface back where it was on the screen. A refresh in between shows
// everything out of place, so a step close to one waits until it's over. It
// waits right before Windows moves the window, as what comes before that takes
// time too, and at 240 Hz there are 4 ms in all.
function passRefresh(window: i32, to: Edges): void {
  const at = edgesOf(window);
  if (to.left == at.left && to.top == at.top) return;
  let left: f64 = 0;
  let every: f64 = 0;
  win.win_refresh(out left, out every);
  while (isNearRefresh(left, every)) { win.win_refresh(out left, out every); }
}

function escaped(): boolean {
  return win.GetKeyState(ESCAPE) < 0;
}

function edgesOf(window: i32): Edges {
  let at = win.RECT({ left: 0, top: 0, right: 0, bottom: 0 });
  const handle = win.win_window_handle(window);
  if (handle != null) win.GetWindowRect(in handle, out at);
  return Edges({ left: at.left, top: at.top, right: at.right, bottom: at.bottom });
}

function innerOf(window: i32): Inner {
  let at = win.RECT({ left: 0, top: 0, right: 0, bottom: 0 });
  const handle = win.win_window_handle(window);
  if (handle != null) win.GetClientRect(in handle, out at);
  return Inner({ left: 0, top: 0, width: at.right, height: at.bottom });
}
