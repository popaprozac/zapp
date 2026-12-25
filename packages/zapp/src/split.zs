// How wide a Split's panes are, for the backends to share.

// The width no pane goes under: `asked`, or an equal share when they don't all
// fit at that. `available` is the split's width without its dividers.
export function paneFloor(asked: f64, available: f64, count: usize): f64 {
  if (count == 0 || available <= 0) return 0;
  const equal = available / f64(count);
  return asked < equal ? asked : equal;
}

// The panes' widths in a split that has `available` for them now. A held
// first pane keeps its width and the other panes share the rest in
// proportion, or equally while they are all 0 wide; none goes under
// `minWidth` while they all fit.
export function paneWidths(in panes: Array<f64>, holdsFirst: boolean, minWidth: f64, available: f64): Array<f64> {
  const count = panes.length;
  let widths = Array<f64>();
  if (count == 0) return widths;
  const room = available < 0 ? 0.0 : available;
  const floor = paneFloor(minWidth, available, count);
  const first: usize = holdsFirst ? 1 : 0;    // of the flexible panes
  // A held first pane alone fills the split, and shrinks when the split is
  // too narrow for it beside the others' least width. A lone pane that isn't
  // held is flexible, so it gets all of it too.
  let held: f64 = 0;
  if (holdsFirst) {
    const most = room - floor * f64(count - 1);
    held = panes[0];
    if (held < floor) held = floor;
    if (count == 1 || held > most) held = most;
  }
  let flexible: f64 = 0;
  let index = first;
  while (index < count) {
    flexible = flexible + panes[index];
    index = index + 1;
  }
  const rest = room - held;
  // The flexible panes grow or shrink by one scale. A pane that would go
  // under the floor stays at it, which leaves the others less, so the scale
  // drops until no other pane goes under: at most once for each pane.
  let scale = flexible > 0 ? rest / flexible : 0.0;
  let pass: usize = 0;
  while (pass < count) {
    let left = rest;
    let sharing: f64 = 0;
    index = first;
    while (index < count) {
      if (panes[index] * scale < floor) left = left - floor;
      else sharing = sharing + panes[index];
      index = index + 1;
    }
    if (sharing > 0) scale = left / sharing;
    pass = pass + 1;
  }
  index = 0;
  while (index < count) {
    let width = held;
    if (index >= first) {
      width = flexible > 0 ? panes[index] * scale : rest / f64(count - first);
      if (width < floor) width = floor;
    }
    widths.push(width);
    index = index + 1;
  }
  return widths;
}

// The panes' widths once the user drags the divider after pane `divider` so
// that the pane is `width` wide: the next pane gives or takes the rest.
export function dragPane(in panes: Array<f64>, divider: usize, width: f64, minWidth: f64, available: f64): Array<f64> {
  let widths = copy panes;
  if (divider + 1 >= panes.length) return widths;
  const both = panes[divider] + panes[divider + 1];
  const floor = paneFloor(minWidth, available, panes.length);
  let wanted = width;
  if (wanted > both - floor) wanted = both - floor;
  if (wanted < floor) wanted = floor;
  widths[divider] = wanted;
  widths[divider + 1] = both - wanted;
  return widths;
}
