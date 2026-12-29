// The arithmetic of a dragged edge. Plain numbers, no Windows calls.

// A rectangle on the screen, in pixels.
export struct Edges {
  left: i32;
  top: i32;
  right: i32;
  bottom: i32;
}
// A window's content: its size, and how far its top left corner is to move.
export struct Inner {
  left: i32;
  top: i32;
  width: i32;
  height: i32;
}

export function sameEdges(a: Edges, b: Edges): boolean {
  return a.left == b.left && a.top == b.top && a.right == b.right && a.bottom == b.bottom;
}

// The content a window will have at `to`, now that it's at `now` with `inner`:
// what's around the content stays as thick as it is.
export function innerAt(to: Edges, now: Edges, inner: Inner): Inner {
  return Inner({ left: to.left - now.left, top: to.top - now.top, width: inner.width + (to.right - to.left) - (now.right - now.left), height: inner.height + (to.bottom - to.top) - (now.bottom - now.top) });
}

// Whether Windows, asking for `to`, only wants the window back where it was
// `held` at the mouse's last move, as it does when the edge is let go. It's been
// `put` further on since. After Escape it does belong there.
export function isBehind(to: Edges, held: Edges, put: Edges, escaped: boolean): boolean {
  return !escaped && sameEdges(to, held) && !sameEdges(to, put);
}

// Whether a window whose edge was let go still has to go where the mouse had
// it. Not after Escape, nor when it isn't where it was `put`: by then Windows
// has snapped it, or put it back.
export function stillGoes(now: Edges, put: Edges, escaped: boolean): boolean {
  return !escaped && sameEdges(now, put);
}

// Whether the screen refreshes too soon to move a window's top left corner
// first, `left` ms from now and `every` so many. Windows takes 1 to 2 ms on a
// fast PC and up to 6 on a slow one, and just after a refresh it may still be
// drawing it. At 240 Hz that leaves 1 ms to begin in; past 500 Hz nothing, so
// there it never waits.
export function isNearRefresh(left: f64, every: f64): boolean {
  if (every < 2) return false;
  const step: f64 = every < 9.7 ? every * 0.62 : 6;
  return left < step || every - left < 0.5;
}
