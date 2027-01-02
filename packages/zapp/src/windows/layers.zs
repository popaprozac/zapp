// Which views lie over a page, and so take the mouse there. Plain numbers, no
// Windows calls.

import { Edges } from "./edges.zs";

// A view of a window.
export struct Layer {
  page: boolean;
  shows: boolean;   // it paints or takes the mouse itself
  around: i32;      // the view it's in, or -1: the window
  place: i32;       // its place in there: a later one is drawn over it
  part: Edges;      // the part that nothing around it cuts off
  room: i32;        // how far past that it draws, as a shadow does
}

// Each part of the page that a view over it is in.
export function partsOver(in layers: Array<Layer>, page: usize): Array<Edges> {
  let parts = Array<Edges>();
  const seen = layers[page].part;
  let view: usize = 0;
  while (view < layers.length) {
    const layer = layers[view];
    // One beside the page isn't over it, though its shadow may reach there.
    if (layer.shows && !isEmpty(shared(layer.part, seen)) && isOver(in layers, view, page)) {
      const room = layer.room;
      parts.push(shared(Edges({ left: layer.part.left - room, top: layer.part.top - room, right: layer.part.right + room, bottom: layer.part.bottom + room }), seen));
    }
    view = view + 1;
  }
  return parts;
}

// Whether the view is drawn after the page: where the two are in one, by their
// places there. What the page is in is under it.
function isOver(in layers: Array<Layer>, view: usize, page: usize): boolean {
  let under = i32(page);
  while (under >= 0) {
    const below = layers[usize(under)];
    let at = i32(view);
    while (at >= 0) {
      if (at == under) return false;
      const above = layers[usize(at)];
      if (above.around == below.around) return above.place > below.place;
      at = above.around;
    }
    under = below.around;
  }
  return false;
}

function shared(a: Edges, b: Edges): Edges {
  return Edges({ left: a.left > b.left ? a.left : b.left, top: a.top > b.top ? a.top : b.top, right: a.right < b.right ? a.right : b.right, bottom: a.bottom < b.bottom ? a.bottom : b.bottom });
}

function isEmpty(a: Edges): boolean {
  return a.left >= a.right || a.top >= a.bottom;
}
