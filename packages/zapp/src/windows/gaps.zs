// A page's window is under WinUI's, whose views leave a gap there (win_gap_make
// in page.h), so what an app lays over a page is drawn over it. But the mouse
// goes to the upper window, gap or not. So WinUI's has a hole for it wherever no
// view lies over the page.
@thread(main);

import { drawUnder } from "./behind.zs";
import { Edges } from "./edges.zs";
import win from "./gaps.h";
import { Layer, partsOver } from "./layers.zs";

// Windows' numbers.
const EXTENDED_STYLE: i32 = -20;   // GWL_EXSTYLE
const LAYERED: i64 = 0x80000;      // WS_EX_LAYERED
const BY_ALPHA: u32 = 2;           // LWA_ALPHA
const SIZE_ONLY: u32 = 0x16;       // SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE
const FAR: i32 = 16384;            // well past any screen's edge
const WITH: i32 = 2;               // RGN_OR
const WITHOUT: i32 = 4;            // RGN_DIFF
const ALL: i32 = 32767;            // more than any window's side

export function startGaps(): void {
  win.win_gaps_listen(move (what, window) => {
    if (what == win.WIN_GAPS_FIRST) putOver(window);
    else cut(window, what == win.WIN_GAPS_STILL);
  });
}

// Windows leaves out what's under a window, unless that one may be see-through:
// this one says so, and isn't. One that fits in its window as it says so stays
// black where it draws nothing, at any size after.
function putOver(window: i32): void {
  const island = win.win_gaps_window(window);
  if (island == null) return;
  let at = win.RECT({ left: 0, top: 0, right: 0, bottom: 0 });
  win.GetWindowRect(island, out at);
  win.SetWindowPos(island, null, 0, 0, FAR, FAR, SIZE_ONLY);
  win.SetWindowLongPtrW(island, EXTENDED_STYLE, win.GetWindowLongPtrW(island, EXTENDED_STYLE) | LAYERED);
  win.SetLayeredWindowAttributes(island, 0, 255, BY_ALPHA);
  win.SetWindowPos(island, null, 0, 0, at.right - at.left, at.bottom - at.top, SIZE_ONLY);
  drawUnder(window);
}

// WinUI draws a view that moved some frames after this, and the hole cuts off
// what it draws. So a hole only shrinks until the views are `still`. Nothing
// shows of one that's too small, as the gap is see-through anyway.
function cut(window: i32, still: boolean): void {
  const island = win.win_gaps_window(window);
  const shape = win.win_gaps_region(0, 0, ALL, ALL);
  const before = win.win_gaps_region(0, 0, ALL, ALL);
  if (island == null || shape == null || before == null) return;
  if (win.win_gaps_whole(window) == 0) {
    const layers = layersOf(window);
    let page: usize = 0;
    while (page < layers.length) {
      if (layers[page].page) {
        const hole = regionOf(layers[page].part);
        if (hole == null) return;
        const parts = partsOver(in layers, page);
        for (const part of parts) {
          const over = regionOf(part);
          if (over != null) win.CombineRgn(hole, hole, over, WITHOUT);
        }
        win.CombineRgn(shape, shape, hole, WITHOUT);
      }
      page = page + 1;
    }
  }
  win.GetWindowRgn(island, before);
  if (win.EqualRgn(shape, before) != 0) return;
  if (!still) {
    win.CombineRgn(shape, shape, before, WITH);
    const grew = win.EqualRgn(shape, before) == 0;
    win.win_gaps_wait(window, grew ? 1 : 0);
    if (!grew) return;
  }
  win.SetWindowRgn(island, shape, 1);
}

function layersOf(window: i32): Array<Layer> {
  let layers = Array<Layer>();
  const count = win.win_gaps_count(window);
  let view: i32 = 0;
  while (view < count) {
    const layer = win.win_gaps_layer(window, view);
    layers.push(Layer({ page: layer.page != 0, shows: layer.shows != 0, around: layer.around, place: layer.place, part: Edges({ left: layer.left, top: layer.top, right: layer.right, bottom: layer.bottom }), room: layer.room }));
    view = view + 1;
  }
  return layers;
}

function regionOf(part: Edges): win.HRGN | null {
  return win.win_gaps_region(part.left, part.top, part.right, part.bottom);
}
