// Where the user left a window that opens with savePlacement, and where it
// opens again: the displays may have changed since.

import { Frame, Position, Size } from "layout";
import { Screen } from "./host.zs";

// f64, as JSON has them. The size is the content's, as Window.size is. For a
// zoomed window both are what it goes back to.
export struct Placement {
  name: String;    // the NamedWindow's
  x: f64;
  y: f64;
  width: f64;
  height: f64;
  zoomed: boolean;
}

// The most a title bar takes above the content.
const TITLE_BAR: f32 = 32;
// How much of one must show to drag the window by.
const GRIP: f32 = 80;

internal function samePlacement(in a: Placement, in b: Placement): boolean {
  return a.x == b.x && a.y == b.y && a.width == b.width && a.height == b.height && a.zoomed == b.zoomed;
}

// `all` with `now` in place of the one by its name.
internal function withPlacement(in all: Array<Placement>, now: Placement): Array<Placement> {
  let next = Array<Placement>();
  for (const each of all) {
    if (each.name != now.name) next.push(copy each);
  }
  next.push(now);
  return next;
}

// A window's corner and its content's size, for one that was last at `at`: the
// same while its title bar shows on a display, else on the nearest one. Larger
// than its display, it gets that much, unless it reaches over several.
internal function reachable(at: Position, size: Size, in screens: Array<Screen>): Frame {
  const window = Frame({ x: at.x, y: at.y, width: size.width, height: size.height + TITLE_BAR });
  const bar = Frame({ x: at.x, y: at.y, width: size.width, height: TITLE_BAR });
  const grip = size.width < GRIP ? size.width : GRIP;
  const asked = Frame({ x: at.x, y: at.y, width: size.width, height: size.height });
  let shows = false;
  let reached: usize = 0;
  let nearest = asked;
  let distance: f32 = -1;   // to the nearest; no display yet
  for (const screen of screens) {
    const area = screen.visibleFrame;
    const held = overlap(bar, area);
    if (held.width >= grip && held.height >= TITLE_BAR / 2) shows = true;
    const over = overlap(window, area);
    if (over.width > 0 && over.height > 0) reached = reached + 1;
    // Outside it, an overlap is as negative as the gap is wide.
    const across: f32 = over.width < 0 ? -over.width : f32(0);
    const down: f32 = over.height < 0 ? -over.height : f32(0);
    if (distance < 0 || across + down < distance) {
      nearest = area;
      distance = across + down;
    }
  }
  const fits = fitted(size, nearest);
  const whole = fits.width == size.width && fits.height == size.height;
  if (distance < 0 || (shows && (whole || reached > 1))) return asked;
  return Frame({
    x: between(at.x, nearest.x, nearest.x + nearest.width - fits.width),
    y: between(at.y, nearest.y, nearest.y + nearest.height - fits.height - TITLE_BAR),
    width: fits.width,
    height: fits.height,
  });
}

// `size` no larger than a window's content can be in `area`.
internal function fitted(size: Size, area: Frame): Size {
  const tallest = area.height - TITLE_BAR;
  return Size({ width: size.width > area.width ? area.width : size.width, height: size.height > tallest ? tallest : size.height });
}

function overlap(a: Frame, b: Frame): Frame {
  const left = a.x > b.x ? a.x : b.x;
  const top = a.y > b.y ? a.y : b.y;
  const right = a.x + a.width < b.x + b.width ? a.x + a.width : b.x + b.width;
  const bottom = a.y + a.height < b.y + b.height ? a.y + a.height : b.y + b.height;
  return Frame({ x: left, y: top, width: right - left, height: bottom - top });
}

function between(value: f32, least: f32, most: f32): f32 {
  const capped = value > most ? most : value;
  return capped < least ? least : capped;
}
