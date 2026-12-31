// How wide a table's columns are on Windows and Linux, where Zapp says it: a
// Mac's table does by itself.

import math from "std/math";

export const leastColumn: f32 = 40;

// Whole points for each column of a table `room` wide. `asked` is a column's
// own width, or 0 for an equal share of what the others leave.
// shortcut: columns that don't fit all get narrower, scroll the table sideways when an app has more of them
export function columnWidths(in asked: Array<f32>, room: f32): Array<f32> {
  let fixed: f32 = 0;
  let shares: f32 = 0;
  for (const width of asked) {
    if (width > 0) fixed = fixed + width;
    else shares = shares + 1;
  }
  const needed = fixed + shares * leastColumn;
  const fits = needed <= room;
  const scale = fits || needed <= 0 ? f32(1) : (room > 0 ? room / needed : f32(0));
  let left = room - fixed;
  let widths = Array<f32>();
  for (const width of asked) {
    let own = width > 0 ? width : leastColumn;
    if (fits && width <= 0) {
      own = left / shares;
      left = left - math.floor(own);
      shares = shares - 1;
    }
    widths.push(math.floor(own * scale));
  }
  return widths;
}

// What each column asks for once the user has dragged `column`'s right edge to
// make it `width` wide. The columns still fill the table, if one of them did.
export function dragColumn(in asked: Array<f32>, in widths: Array<f32>, column: usize, width: f32, room: f32): Array<f32> {
  let others: f32 = 0;
  let shares: usize = 0;
  let index: usize = 0;
  while (index < asked.length) {
    if (index != column) {
      others = others + (asked[index] > 0 ? widths[index] : leastColumn);
      if (asked[index] <= 0) shares = shares + 1;
    }
    index = index + 1;
  }
  let own = width < room - others ? width : room - others;
  if (own < leastColumn) own = leastColumn;
  // The only one that took what's left has a width now: the next one takes it.
  const heir = asked[column] > 0 || shares > 0 ? asked.length : column + 1 < asked.length ? column + 1 : column > 0 ? column - 1 : asked.length;
  let next = Array<f32>();
  index = 0;
  while (index < asked.length) {
    next.push(index == column ? own : index == heir || asked[index] <= 0 ? f32(0) : widths[index]);
    index = index + 1;
  }
  return next;
}
