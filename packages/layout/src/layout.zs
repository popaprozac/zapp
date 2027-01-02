// Stack layout for retained views: rows, columns, and overlays. A node's size
// comes from its style and, for a leaf, from a measure callback; `layout`
// leaves every node a frame relative to its parent. Nodes cache their sizes
// and placements until they or a descendant change, so a pass recomputes
// only the changed path and what it moves.

import math from "std/math";

export enum Stack {
  row,      // children left to right
  column,   // children top to bottom
  overlay,  // children on top of one another, each aligned in the box
}

// The size of one axis of a node.
export enum Length {
  fit,        // content size, or the measured size for a leaf
  fixed f32,  // points
  grow f32,   // weight of the parent's free space along its stack; across
              // the stack, and in an overlay, it fills the parent
}

export enum Align {
  start,
  center,
  end,
}

export struct Insets {
  top: f32 = 0;
  right: f32 = 0;
  bottom: f32 = 0;
  left: f32 = 0;

  static function all(value: f32): Insets {
    return Insets({ top: value, right: value, bottom: value, left: value });
  }

  static function axes(horizontal: f32, vertical: f32): Insets {
    return Insets({ top: vertical, right: horizontal, bottom: vertical, left: horizontal });
  }
}

export struct Style {
  stack: Stack = Stack.column;
  width: Length = Length.fit;
  height: Length = Length.fit;
  minWidth: f32 = 0;
  minHeight: f32 = 0;
  maxWidth?: f32;
  maxHeight?: f32;
  padding: Insets = Insets();
  gap: f32 = 0;                 // between children of a row or column, and between a row's lines
  wrap: boolean = false;        // a row's children that don't fit start a new line; only rows wrap
  alignX: Align = Align.start;  // where children sit horizontally
  alignY: Align = Align.start;  // where children sit vertically
}

// What a parent offers a child; none on an axis asks for the ideal size.
export struct Proposal {
  width?: f32;
  height?: f32;
}

export struct Size {
  width: f32;
  height: f32;
}

export struct Position {
  x: f32;
  y: f32;
}

// Relative to the parent's top-left corner, in points.
export struct Frame {
  x: f32;
  y: f32;
  width: f32;
  height: f32;
}

// Answers a leaf's size for a proposal: a native control's fitting size, or
// text wrapped to the proposed width. It must not change the tree. It runs on
// the main thread, as native controls do, so nodes are laid out there.
@thread(main)
export class Measure {
  private size: @thread(main) (proposal: Proposal) => Size;

  private constructor(size: @thread(main) (proposal: Proposal) => Size) {
    this.size = size;
  }

  static function create(size: @thread(main) (proposal: Proposal) => Size): Measure {
    return new Measure(size);
  }

  internal function run(proposal: Proposal): Size {
    return this.size(proposal);
  }
}

struct Remembered {
  proposal: Proposal;
  size: Size;
}

// A leastWidth, and the height it's for.
struct Least {
  width: f32;
  height: Option<f32>;
}

// shortcut: a node remembers its last four sizes, enough for the sizing and
// placement proposals of one pass; raise it if profiling shows misses.
const rememberedLimit: usize = 4;

// Where a node sits on the pixel grid while it is placed.
struct Placement {
  x: f32;          // absolute, before snapping
  y: f32;
  snappedX: f32;   // absolute, snapped
  snappedY: f32;
  scale: f32;
}

export class Node {
  internal styled: Style;       // what layout reads: `given`, filled
  internal given: Style;
  internal fillWidth: Length;   // fill's
  internal fillHeight: Length;
  internal wholeWidth: boolean;
  internal keeps: boolean;      // keepSize's
  internal shaped: boolean;     // keepShape's
  internal measure: Option<Measure>;
  internal children: Array<Node>;
  // What layout places: the children, with each fragment's children in its
  // place. Kept current by insert and remove.
  internal laid: Array<Node>;
  internal isFragment: boolean;
  internal parent: Option<Weak<Node>>;
  internal placed: Frame;
  // Set when the node or a descendant changed since it was last placed; its
  // ancestors are then dirty too, so marking stops at the first dirty one.
  internal dirty: boolean;
  internal remembered: Array<Remembered>;
  internal rememberedNext: usize;
  internal least: Option<Least>;
  // The placement whose child frames are current: size and pixel phase.
  internal arranged: boolean;
  internal arrangedSize: Size;
  internal arrangedPhaseX: f32;
  internal arrangedPhaseY: f32;
  internal arrangedScale: f32;
  // Times this container sized its content or placed its children; tests
  // read it to check what a pass skipped.
  internal recomputed: i32;

  private constructor(style: Style, measure: Option<Measure>) {
    this.styled = style;
    this.given = style;
    this.fillWidth = Length.fit;
    this.fillHeight = Length.fit;
    this.wholeWidth = false;
    this.keeps = false;
    this.shaped = false;
    this.measure = measure;
    this.children = Array<Node>();
    this.laid = Array<Node>();
    this.isFragment = false;
    this.parent = Option.none;
    this.placed = Frame({ x: 0, y: 0, width: 0, height: 0 });
    this.dirty = true;
    this.remembered = Array<Remembered>();
    this.rememberedNext = 0;
    this.least = Option.none;
    this.arranged = false;
    this.arrangedSize = Size({ width: 0, height: 0 });
    this.arrangedPhaseX = 0;
    this.arrangedPhaseY = 0;
    this.arrangedScale = 0;
    this.recomputed = 0;
  }

  static function container(style: Style): Node {
    return new Node(style, Option.none);
  }

  // A node without a box of its own: its children lay out as children of its
  // nearest ancestor that isn't a fragment, like CSS display: contents. Its
  // style and frame are unused.
  static function fragment(): Node {
    let node = new Node(Style(), Option.none);
    node.isFragment = true;
    return node;
  }

  // A leaf's children are not laid out; its measure decides its size.
  static function leaf(style: Style, measure: Measure): Node {
    return new Node(style, Option.some(measure));
  }

  // As layout reads it: setStyle's, with what `fill` gave its fit axes.
  function style(): Style {
    return this.styled;
  }

  // Applies at the next layout. What `fill` gave stays.
  function setStyle(inout this, style: Style): void {
    this.given = style;
    this.restyle();
  }

  // What the node's fit axes take instead, now and after each setStyle, for a
  // parent that its child fills. `wholeWidth` gives `width` over any width.
  function fill(inout this, width: Length, height: Length, wholeWidth: boolean = false): void {
    this.fillWidth = width;
    this.fillHeight = height;
    this.wholeWidth = wholeWidth;
    this.restyle();
  }

  // Keeps the node's content size on its fit axes in a parent too small for it,
  // as a leaf does whose content can't shrink, such as a platform's button.
  function keepSize(inout this): void {
    this.keeps = true;
    this.markDirty();
  }

  // Keeps a leaf's own shape, as a picture's: a side it's given sets the other,
  // and one too large for its parent gives way on both.
  function keepShape(inout this, keeps: boolean): void {
    this.shaped = keeps;
    this.markDirty();
  }

  private function restyle(inout this): void {
    const given = this.given;
    this.styled = Style({
      ...given,
      width: this.wholeWidth || isFit(given.width) ? this.fillWidth : given.width,
      height: isFit(given.height) ? this.fillHeight : given.height,
    });
    this.markDirty();
  }

  function append(inout this, child: Node): void {
    this.insert(child, this.children.length);
  }

  // Moves the child here from any previous parent. An index past the end
  // appends.
  function insert(inout this, child: Node, index: usize): void {
    let kept = Array<Node>();
    let position: usize = 0;
    while (position < this.children.length) {
      const current = this.children[position];
      if (current != child) kept.push(current);
      position = position + 1;
    }
    const previous = child.owner();
    match (previous) {
      some(owner) => {
        if (owner != this) owner.remove(child);
      }
      none => {}
    }
    let next = Array<Node>();
    position = 0;
    while (position < kept.length) {
      if (position == index) next.push(child);
      next.push(kept[position]);
      position = position + 1;
    }
    if (index >= kept.length) next.push(child);
    this.children = move next;
    child.adopt(weak this);
    this.relay();
    this.markDirty();
  }

  // Does nothing when the child is not here.
  function remove(inout this, child: Node): void {
    let kept = Array<Node>();
    let found = false;
    let position: usize = 0;
    while (position < this.children.length) {
      const current = this.children[position];
      if (current == child) found = true;
      else kept.push(current);
      position = position + 1;
    }
    if (!found) return;
    this.children = move kept;
    child.orphan();
    this.relay();
    this.markDirty();
  }

  // The leaf's content changed: measure it again at the next layout.
  function invalidate(inout this): void {
    this.markDirty();
  }

  // From the last layout pass.
  function frame(): Frame {
    return this.placed;
  }

  // The children layout places, in order: a fragment's children in its place
  // and not the fragment. Their frames are relative to this node.
  function laidChildren(): Array<Node> {
    let all = Array<Node>();
    let index: usize = 0;
    while (index < this.laid.length) {
      all.push(this.laid[index]);
      index = index + 1;
    }
    return all;
  }

  // What layout places for this node: the node, or for a fragment what's in it.
  function laidNodes(): Array<Node> {
    if (!this.isFragment) return Array<Node>(this);
    let all = Array<Node>();
    collectLaid(this, inout all);
    return all;
  }

  // The node laid out right before this one in the same container, or right
  // after it; none for the first or the last. This one is no fragment.
  function laidBeside(after: boolean): Option<Node> {
    let around = this.owner();
    while (true) {
      match (around) {
        some(parent) => {
          if (!parent.isFragment) return parent.nextTo(this, after);
          around = parent.owner();
        }
        none => return Option.none;
      }
    }
  }

  // From the last: a new node is most often there.
  internal function nextTo(child: Node, after: boolean): Option<Node> {
    let index = this.laid.length;
    while (index > 0) {
      index = index - 1;
      if (this.laid[index] != child) continue;
      if (after) return index + 1 < this.laid.length ? Option.some(this.laid[index + 1]) : Option.none;
      return index > 0 ? Option.some(this.laid[index - 1]) : Option.none;
    }
    return Option.none;
  }

  internal function markDirty(inout this): void {
    this.remembered.clear();
    this.rememberedNext = 0;
    this.least = Option.none;
    this.arranged = false;
    // A fragment is never placed, so never clean: it always passes it on.
    if (this.dirty && !this.isFragment) return;
    this.dirty = true;
    const owner = this.owner();
    match (owner) {
      some(parent) => {
        parent.markDirty();
      }
      none => {}
    }
  }

  // The node it was inserted or appended to; none for a root.
  function owner(): Option<Node> {
    let found: Option<Node> = Option.none;
    match (in this.parent) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(parent) => {
            found = Option.some(parent);
          }
          failure(error) => {}
        }
      }
      none => {}
    }
    return found;
  }

  // Rebuilds the laid children of the node that places this one's: itself,
  // or for a fragment its nearest ancestor that isn't one.
  internal function relay(inout this): void {
    if (this.isFragment) {
      const owner = this.owner();
      match (owner) {
        some(parent) => {
          parent.relay();
        }
        none => {}
      }
      return;
    }
    let laid = Array<Node>();
    collectLaid(this, inout laid);
    this.laid = move laid;
  }

  internal function adopt(inout this, parent: Weak<Node>): void {
    this.parent = Option.some(parent);
  }

  internal function orphan(inout this): void {
    this.parent = Option.none;
  }

  internal function recall(proposal: Proposal): Option<Size> {
    let position: usize = 0;
    while (position < this.remembered.length) {
      const entry = this.remembered[position];
      if (sameProposal(entry.proposal, proposal)) return Option.some(entry.size);
      position = position + 1;
    }
    return Option.none;
  }

  internal function remember(inout this, proposal: Proposal, size: Size): void {
    const entry = Remembered({ proposal: proposal, size: size });
    if (this.remembered.length < rememberedLimit) {
      this.remembered.push(entry);
      return;
    }
    this.remembered[this.rememberedNext] = entry;
    this.rememberedNext = (this.rememberedNext + 1) % rememberedLimit;
  }

  internal function setLeast(inout this, least: Least): void {
    this.least = Option.some(least);
  }

  internal function setPlaced(inout this, frame: Frame): void {
    this.placed = frame;
  }

  internal function isArranged(size: Size, at: Placement): boolean {
    return this.arranged
      && this.arrangedSize.width == size.width
      && this.arrangedSize.height == size.height
      && this.arrangedPhaseX == phase(at.x, at.scale)
      && this.arrangedPhaseY == phase(at.y, at.scale)
      && this.arrangedScale == at.scale;
  }

  internal function setArranged(inout this, size: Size, at: Placement): void {
    this.arranged = true;
    this.arrangedSize = size;
    this.arrangedPhaseX = phase(at.x, at.scale);
    this.arrangedPhaseY = phase(at.y, at.scale);
    this.arrangedScale = at.scale;
    this.countRecompute();
  }

  internal function countRecompute(inout this): void {
    this.recomputed = this.recomputed + 1;
  }

  internal function setClean(inout this): void {
    this.dirty = false;
  }

  internal function takeRecomputed(inout this): i32 {
    const count = this.recomputed;
    this.recomputed = 0;
    return count;
  }
}

// Lays out the tree in the available space; none on an axis means "as large
// as the content". Returns the root's size. Edges snap to 1/scale points, so
// frames land on device pixels.
@thread(main)
export function layout(root: Node, available: Proposal, scale: f32): Size {
  const style = root.styled;
  const proposal = Proposal({
    width: proposed(style.width, available.width),
    height: proposed(style.height, available.height),
  });
  const size = sizeOf(root, proposal);
  const origin = Placement({ x: 0, y: 0, snappedX: 0, snappedY: 0, scale: scale });
  place(root, origin, 0, 0, size);
  const frame = root.placed;
  return Size({ width: frame.width, height: frame.height });
}

// The least width, in `height`, where nothing in the node is squeezed: what
// fits its content keeps its size, and what grows gives way to its minWidth, or
// without one to what's in it, as CSS's min-width: auto.
@thread(main)
export function leastWidth(node: Node, height: Option<f32>): f32 {
  match (in node.least) {
    some(known) => {
      if (sameAxis(known.height, height)) return known.width;
    }
    none => {}
  }
  const style = node.styled;
  const width = match (style.width) {
    fixed(value) => value;
    grow(weight) => style.minWidth > 0 ? style.minWidth : leastContent(node, height);
    fit => leastContent(node, height);
  };
  const least = clamp(width, style.minWidth, style.maxWidth);
  let known = node;
  known.setLeast(Least({ width: least, height: height }));
  return least;
}

@thread(main)
function leastContent(node: Node, height: Option<f32>): f32 {
  const style = node.styled;
  if (isLeaf(node)) return sizeWithin(node, Proposal({ height: proposed(style.height, height) }), Proposal({ height: height })).width;
  const padding = style.padding;
  const inner = shrink(clampSet(own(style.height, height), style.minHeight, style.maxHeight), padding.top + padding.bottom);
  let widths = Array<f32>();
  let share: f32 = 0;   // a weight's, where each that grows has room for what's in it
  for (const child of node.laid) {
    const width = leastWidth(child, inner);
    widths.push(width);
    const weight = growOf(child.styled.width);
    if (weight > 0 && child.styled.minWidth <= 0 && width > share * weight) share = width / weight;
  }
  if (style.stack != Stack.row || style.wrap) return largest(widths) + padding.left + padding.right;
  let sum = gapTotal(style.gap, widths.length);
  let index: usize = 0;
  while (index < widths.length) {
    const child = node.laid[index].styled;
    sum = sum + (isGrow(child.width) ? clamp(share * growOf(child.width), child.minWidth, child.maxWidth) : widths[index]);
    index = index + 1;
  }
  return sum + padding.left + padding.right;
}

// The node's size when its parent assigns the proposed axes; unproposed axes
// take the content or measured size, and a fit axis proposed less than its
// content takes the content. Min and max clamp both, and a width other than
// the one measured is measured again, so text wraps to it.
@thread(main)
function sizeOf(node: Node, proposal: Proposal): Size {
  const recalled = node.recall(proposal);
  match (recalled) {
    some(size) => {
      return size;
    }
    none => {}
  }
  const style = node.styled;
  const assigned = Proposal({
    width: clampSet(own(style.width, proposal.width), style.minWidth, style.maxWidth),
    height: clampSet(own(style.height, proposal.height), style.minHeight, style.maxHeight),
  });
  let content = contentOf(node, assigned);
  const measuredAt = assigned.width ?? content.width;
  const width = clamp(atLeast(style.width, measuredAt, content.width), style.minWidth, style.maxWidth);
  if (width != measuredAt) {
    content = contentOf(node, Proposal({ width: width, height: assigned.height }));
  }
  const height = clamp(atLeast(style.height, assigned.height ?? content.height, content.height), style.minHeight, style.maxHeight);
  const size = Size({ width: width, height: height });
  node.remember(proposal, size);
  return size;
}

// Content size including padding, for a node of the given size.
@thread(main)
function contentOf(node: Node, size: Proposal): Size {
  let measured: Option<Size> = Option.none;
  match (in node.measure) {
    some(measure) => {
      measured = Option.some(node.shaped ? scaledTo(measure.run(Proposal()), size) : measure.run(size));
    }
    none => {}
  }
  match (measured) {
    some(result) => {
      return result;
    }
    none => {}
  }
  node.countRecompute();
  const style = node.styled;
  const padding = style.padding;
  const horizontal = padding.left + padding.right;
  const vertical = padding.top + padding.bottom;
  const innerWidth = shrink(size.width, horizontal);
  const innerHeight = shrink(size.height, vertical);
  let widths = Array<f32>();
  let heights = Array<f32>();
  if (style.stack == Stack.overlay) {
    sizeOverlay(node, innerWidth, innerHeight, inout widths, inout heights);
    return Size({ width: largest(widths) + horizontal, height: largest(heights) + vertical });
  }
  const row = style.stack == Stack.row;
  const lines = linesOf(node, innerWidth);
  if (lines.length > 1) return Size({ width: widest(lines, style.gap) + horizontal, height: stacked(lines, style.gap) + vertical });
  sizeStack(node.laid, style.gap, row, row ? innerWidth : innerHeight, row ? innerHeight : innerWidth, inout widths, inout heights);
  const along = total(widths) + gapTotal(style.gap, node.laid.length);
  const across = largest(heights);
  if (row) return Size({ width: along + horizontal, height: across + vertical });
  return Size({ width: across + horizontal, height: along + vertical });
}

// `own` at the side that's proposed, in its shape; the largest in both of two.
function scaledTo(own: Size, within: Proposal): Size {
  if (own.width <= 0 || own.height <= 0) return own;
  match (within.height) {
    some(height) => {
      const width = height * own.width / own.height;
      if (width <= (within.width ?? width)) return Size({ width: width, height: height });
    }
    none => {}
  }
  return match (within.width) {
    some(width) => Size({ width: width, height: width * own.height / own.width });
    none => own;
  };
}

// One line of a row that wrapped, each child sized for its place in it.
struct Line {
  children: Array<Node>;
  widths: Array<f32>;
  heights: Array<f32>;
  height: f32;   // its tallest child's
}

// A wrapping row's lines in the space, or none when it needs only one: that
// one is sized and placed as any row. A line takes the children that fit,
// and at least one; a growing child counts as its minimum.
@thread(main)
function linesOf(node: Node, space: Option<f32>): Array<Line> {
  let lines = Array<Line>();
  const style = node.styled;
  if (!style.wrap || style.stack != Stack.row || !isSet(space)) return lines;
  // (The tolerance absorbs rounding from taking the padding off.)
  const limit = (space ?? 0) + 0.001;
  let current = Array<Node>();
  let used: f32 = 0;
  let index: usize = 0;
  while (index < node.laid.length) {
    const child = node.laid[index];
    const width = isGrow(child.styled.width) ? child.styled.minWidth : sizeChild(child, true, Option.none, Option.none).width;
    if (current.length > 0 && used + style.gap + width > limit) {
      lines.push(sizeLine(move current, style.gap, space));
      current = Array<Node>();
      used = 0;
    }
    if (current.length > 0) used = used + style.gap;
    used = used + width;
    current.push(child);
    index = index + 1;
  }
  if (lines.length > 0) lines.push(sizeLine(move current, style.gap, space));
  return lines;
}

// Sizes a line's children as a row's of their own. One that grows downward
// fills the line.
@thread(main)
function sizeLine(children: Array<Node>, gap: f32, space: Option<f32>): Line {
  let widths = Array<f32>();
  let heights = Array<f32>();
  sizeStack(children, gap, true, space, Option.none, inout widths, inout heights);
  const height = largest(heights);
  let index: usize = 0;
  while (index < children.length) {
    const child = children[index];
    if (isGrow(child.styled.height)) {
      heights[index] = sizeChild(child, true, Option.some(widths[index]), Option.some(height)).height;
    }
    index = index + 1;
  }
  return Line({ children: move children, widths: move widths, heights: move heights, height: height });
}

function widest(in lines: Array<Line>, gap: f32): f32 {
  let result: f32 = 0;
  let index: usize = 0;
  while (index < lines.length) {
    const width = total(lines[index].widths) + gapTotal(gap, lines[index].widths.length);
    if (width > result) result = width;
    index = index + 1;
  }
  return result;
}

// The lines' height, one over the other.
function stacked(in lines: Array<Line>, gap: f32): f32 {
  let sum = gapTotal(gap, lines.length);
  let index: usize = 0;
  while (index < lines.length) {
    sum = sum + lines[index].height;
    index = index + 1;
  }
  return sum;
}

// Sizes the children of a row or column: mains along the stack, crosses
// across it.
@thread(main)
function sizeStack(
  in children: Array<Node>,
  gap: f32,
  row: boolean,
  innerMain: Option<f32>,
  innerCross: Option<f32>,
  inout mains: Array<f32>,
  inout crosses: Array<f32>
): void {
  const count = children.length;
  let growing = Array<boolean>();
  let reserved: f32 = 0;   // the growing children's minimums
  let index: usize = 0;
  while (index < count) {
    const child = children[index];
    const childStyle = child.styled;
    // Without a proposed main size there is no free space, so growing
    // children take their content size.
    const grows = isGrow(row ? childStyle.width : childStyle.height) && isSet(innerMain);
    let main: f32 = 0;
    let cross: f32 = 0;
    if (grows) {
      reserved = reserved + (row ? childStyle.minWidth : childStyle.minHeight);
    } else {
      const size = sizeChild(child, row, Option.none, innerCross);
      main = row ? size.width : size.height;
      cross = row ? size.height : size.width;
    }
    mains.push(main);
    crosses.push(cross);
    growing.push(grows);
    index = index + 1;
  }
  match (innerMain) {
    some(space) => {
      const free = space - gapTotal(gap, count);
      shrinkFits(children, row, growing, free - reserved, innerCross, inout mains, inout crosses);
      distribute(children, row, inout mains, growing, free - total(mains));
    }
    none => {}
  }
  index = 0;
  while (index < count) {
    if (growing[index]) {
      const size = sizeChild(children[index], row, Option.some(mains[index]), innerCross);
      mains[index] = row ? size.width : size.height;
      crosses[index] = row ? size.height : size.width;
    }
    index = index + 1;
  }
}

// Sizes a child of a row or column at `main` along the stack; a fit cross
// larger than the stack's is sized again at the stack's.
@thread(main)
function sizeChild(child: Node, row: boolean, main: Option<f32>, innerCross: Option<f32>): Size {
  const crossLength = row ? child.styled.height : child.styled.width;
  return sizeWithin(child, oriented(row, main, proposed(crossLength, innerCross)), oriented(row, Option.none, innerCross));
}

// Sizes a child at `proposal`. A fit axis larger than the parent's `space` is
// sized again at the space: text wraps to it, and a view whose content can't
// fit keeps its content size.
@thread(main)
function sizeWithin(child: Node, proposal: Proposal, space: Proposal): Size {
  const size = sizeOf(child, proposal);
  if (child.keeps) return size;
  const style = child.styled;
  const width = overflowed(style.width, size.width, space.width);
  const height = overflowed(style.height, size.height, space.height);
  if (!isSet(width) && !isSet(height)) return size;
  return sizeOf(child, Proposal({ width: either(width, proposal.width), height: either(height, proposal.height) }));
}

// Shrinks the fit children when the children overflow `space` along the
// stack. Each is offered a share of what the others leave, by its ideal
// size; one whose content needs more keeps what it needs, and the rest share
// again. Growing children are sized after, and fixed ones never shrink.
@thread(main)
function shrinkFits(
  in children: Array<Node>,
  row: boolean,
  in growing: Array<boolean>,
  space: f32,
  innerCross: Option<f32>,
  inout mains: Array<f32>,
  inout crosses: Array<f32>
): void {
  const count = children.length;
  let frozen = Array<boolean>();
  let index: usize = 0;
  while (index < count) {
    const childStyle = children[index].styled;
    frozen.push(growing[index] || children[index].keeps || !isFit(row ? childStyle.width : childStyle.height));
    index = index + 1;
  }
  let available: f32 = 0;
  let basis: f32 = 0;
  let settled = false;
  while (!settled) {
    let held: f32 = 0;
    basis = 0;
    index = 0;
    while (index < count) {
      if (frozen[index]) held = held + mains[index];
      else basis = basis + mains[index];
      index = index + 1;
    }
    available = space - held;
    if (basis <= available) return;
    settled = true;
    index = 0;
    while (index < count && settled) {
      if (!frozen[index]) {
        const share = scaled(mains[index], available, basis);
        const size = sizeChild(children[index], row, Option.some(share), innerCross);
        const got = row ? size.width : size.height;
        if (got > share) {
          mains[index] = got;
          crosses[index] = row ? size.height : size.width;
          frozen[index] = true;
          settled = false;
        }
      }
      index = index + 1;
    }
  }
  index = 0;
  while (index < count) {
    if (!frozen[index]) {
      const size = sizeChild(children[index], row, Option.some(scaled(mains[index], available, basis)), innerCross);
      mains[index] = row ? size.width : size.height;
      crosses[index] = row ? size.height : size.width;
    }
    index = index + 1;
  }
}

// An ideal size scaled down by available over basis, the ideal sizes' sum.
function scaled(ideal: f32, available: f32, basis: f32): f32 {
  if (available <= 0) return 0;
  return ideal * available / basis;
}

// Shares free main space among growing children by weight. A child its min
// or max clamps keeps that size and the rest is shared again. Without free
// space, growing children get their minimum.
function distribute(in children: Array<Node>, row: boolean, inout mains: Array<f32>, in growing: Array<boolean>, free: f32): void {
  const count = children.length;
  let frozen = Array<boolean>();
  let index: usize = 0;
  while (index < count) {
    frozen.push(!growing[index]);
    index = index + 1;
  }
  let remaining = free;
  let settled = false;
  while (!settled) {
    const weight = unfrozenWeight(children, row, frozen);
    settled = true;
    index = 0;
    while (index < count && settled) {
      if (!frozen[index]) {
        const childStyle = children[index].styled;
        const share = shareOf(remaining, growOf(row ? childStyle.width : childStyle.height), weight);
        const clamped = clamp(share, row ? childStyle.minWidth : childStyle.minHeight, row ? childStyle.maxWidth : childStyle.maxHeight);
        if (clamped != share) {
          mains[index] = clamped;
          frozen[index] = true;
          remaining = remaining - clamped;
          settled = false;
        }
      }
      index = index + 1;
    }
  }
  const weight = unfrozenWeight(children, row, frozen);
  index = 0;
  while (index < count) {
    if (!frozen[index]) {
      const childStyle = children[index].styled;
      mains[index] = shareOf(remaining, growOf(row ? childStyle.width : childStyle.height), weight);
    }
    index = index + 1;
  }
}

function unfrozenWeight(in children: Array<Node>, row: boolean, in frozen: Array<boolean>): f32 {
  let weight: f32 = 0;
  let index: usize = 0;
  while (index < frozen.length) {
    if (!frozen[index]) {
      const childStyle = children[index].styled;
      weight = weight + growOf(row ? childStyle.width : childStyle.height);
    }
    index = index + 1;
  }
  return weight;
}

function shareOf(space: f32, grow: f32, weight: f32): f32 {
  if (space <= 0 || weight <= 0) return 0;
  return space * grow / weight;
}

// Sizes each child of an overlay against the inner box.
@thread(main)
function sizeOverlay(
  node: Node,
  innerWidth: Option<f32>,
  innerHeight: Option<f32>,
  inout widths: Array<f32>,
  inout heights: Array<f32>
): void {
  let index: usize = 0;
  while (index < node.laid.length) {
    const child = node.laid[index];
    const size = sizeWithin(child, Proposal({
      width: proposed(child.styled.width, innerWidth),
      height: proposed(child.styled.height, innerHeight),
    }), Proposal({ width: innerWidth, height: innerHeight }));
    widths.push(size.width);
    heights.push(size.height);
    index = index + 1;
  }
}

// Gives the node its frame, then places its children unless the same size
// and pixel phase were placed last time and nothing changed since.
@thread(main)
function place(node: Node, parent: Placement, x: f32, y: f32, size: Size): void {
  const absoluteX = parent.x + x;
  const absoluteY = parent.y + y;
  const scale = parent.scale;
  const left = snap(absoluteX, scale);
  const top = snap(absoluteY, scale);
  const right = snap(absoluteX + size.width, scale);
  const bottom = snap(absoluteY + size.height, scale);
  node.setPlaced(Frame({
    x: left - parent.snappedX,
    y: top - parent.snappedY,
    width: right - left,
    height: bottom - top,
  }));
  const at = Placement({ x: absoluteX, y: absoluteY, snappedX: left, snappedY: top, scale: scale });
  if (isLeaf(node) || node.isArranged(size, at)) {
    node.setClean();
    return;
  }
  const style = node.styled;
  if (style.stack == Stack.overlay) placeOverlay(node, size, at);
  else placeStack(node, style.stack == Stack.row, size, at);
  node.setArranged(size, at);
  node.setClean();
}

@thread(main)
function placeStack(node: Node, row: boolean, size: Size, at: Placement): void {
  const style = node.styled;
  const padding = style.padding;
  const innerWidth = size.width - padding.left - padding.right;
  const innerHeight = size.height - padding.top - padding.bottom;
  const innerMain = row ? innerWidth : innerHeight;
  const innerCross = row ? innerHeight : innerWidth;
  const lines = linesOf(node, Option.some(innerWidth));
  if (lines.length > 1) {
    placeLines(node, lines, innerWidth, innerHeight, at);
    return;
  }
  const count = node.laid.length;
  let mains = Array<f32>();
  let crosses = Array<f32>();
  // A fit stack was sized from its children's content, so its growing
  // children kept their content size; place them that way too. Only a fit
  // stack shrunk below its content shares its size among them, as it was
  // sized. (The tolerance absorbs rounding from taking the padding off.)
  const fitMain = isFit(row ? style.width : style.height);
  if (fitMain) sizeStack(node.laid, style.gap, row, Option.none, Option.some(innerCross), inout mains, inout crosses);
  if (!fitMain || total(mains) + gapTotal(style.gap, count) > innerMain + 0.001) {
    mains.clear();
    crosses.clear();
    sizeStack(node.laid, style.gap, row, Option.some(innerMain), Option.some(innerCross), inout mains, inout crosses);
  }
  const free = innerMain - total(mains) - gapTotal(style.gap, count);
  let offset = alignOffset(row ? style.alignX : style.alignY, free);
  let index: usize = 0;
  while (index < count) {
    const child = node.laid[index];
    const main = mains[index];
    const cross = crosses[index];
    const crossOffset = alignOffset(row ? style.alignY : style.alignX, innerCross - cross);
    if (row) place(child, at, padding.left + offset, padding.top + crossOffset, Size({ width: main, height: cross }));
    else place(child, at, padding.left + crossOffset, padding.top + offset, Size({ width: cross, height: main }));
    offset = offset + main + style.gap;
    index = index + 1;
  }
}

// Places a wrapped row's lines top to bottom: alignX places each line's
// children as a group, and alignY each child in its line, and the lines as a
// group in a row taller than they are.
@thread(main)
function placeLines(node: Node, in lines: Array<Line>, innerWidth: f32, innerHeight: f32, at: Placement): void {
  const style = node.styled;
  let y = style.padding.top + alignOffset(style.alignY, innerHeight - stacked(lines, style.gap));
  let number: usize = 0;
  while (number < lines.length) {
    const height = lines[number].height;
    const count = lines[number].children.length;
    const free = innerWidth - total(lines[number].widths) - gapTotal(style.gap, count);
    let x = style.padding.left + alignOffset(style.alignX, free);
    let index: usize = 0;
    while (index < count) {
      const size = Size({ width: lines[number].widths[index], height: lines[number].heights[index] });
      place(lines[number].children[index], at, x, y + alignOffset(style.alignY, height - size.height), size);
      x = x + size.width + style.gap;
      index = index + 1;
    }
    y = y + height + style.gap;
    number = number + 1;
  }
}

@thread(main)
function placeOverlay(node: Node, size: Size, at: Placement): void {
  const style = node.styled;
  const padding = style.padding;
  const innerWidth = size.width - padding.left - padding.right;
  const innerHeight = size.height - padding.top - padding.bottom;
  let widths = Array<f32>();
  let heights = Array<f32>();
  sizeOverlay(node, Option.some(innerWidth), Option.some(innerHeight), inout widths, inout heights);
  let index: usize = 0;
  while (index < node.laid.length) {
    const child = node.laid[index];
    const width = widths[index];
    const height = heights[index];
    const x = padding.left + alignOffset(style.alignX, innerWidth - width);
    const y = padding.top + alignOffset(style.alignY, innerHeight - height);
    place(child, at, x, y, Size({ width: width, height: height }));
    index = index + 1;
  }
}

function isLeaf(node: Node): boolean {
  return match (in node.measure) {
    some(measure) => true;
    none => false;
  };
}

// The proposal a parent makes for one axis of a child: a fixed length, the
// parent's space for grow, and none (the ideal size) for fit.
function proposed(length: Length, space: Option<f32>): Option<f32> {
  return match (length) {
    fit => Option.none;
    fixed(value) => Option.some(value);
    grow(weight) => space;
  };
}

// A node's own fixed length overrides what its parent proposed.
function own(length: Length, proposal: Option<f32>): Option<f32> {
  return match (length) {
    fixed(value) => Option.some(value);
    _ => proposal;
  };
}

function isFit(length: Length): boolean {
  return match (length) {
    fit => true;
    _ => false;
  };
}

// A fit axis takes at least its content, even when proposed less.
function atLeast(length: Length, proposed: f32, content: f32): f32 {
  if (isFit(length) && content > proposed) return content;
  return proposed;
}

// The space a fit axis is offered when its size overflows it, else none.
function overflowed(length: Length, size: f32, space: Option<f32>): Option<f32> {
  if (isFit(length) && size > (space ?? size)) return space;
  return Option.none;
}

function either(first: Option<f32>, second: Option<f32>): Option<f32> {
  if (isSet(first)) return first;
  return second;
}

function isGrow(length: Length): boolean {
  return match (length) {
    grow(weight) => true;
    _ => false;
  };
}

function growOf(length: Length): f32 {
  return match (length) {
    grow(weight) => weight;
    _ => f32(0);
  };
}

function oriented(row: boolean, main: Option<f32>, cross: Option<f32>): Proposal {
  if (row) return Proposal({ width: main, height: cross });
  return Proposal({ width: cross, height: main });
}

function isSet(value: Option<f32>): boolean {
  return match (value) {
    some(number) => true;
    none => false;
  };
}

function sameAxis(first: Option<f32>, second: Option<f32>): boolean {
  const set = isSet(first);
  if (set != isSet(second)) return false;
  return !set || (first ?? 0) == (second ?? 0);
}

function sameProposal(first: Proposal, second: Proposal): boolean {
  return sameAxis(first.width, second.width) && sameAxis(first.height, second.height);
}

function shrink(size: Option<f32>, by: f32): Option<f32> {
  return match (size) {
    some(value) => Option.some(value - by);
    none => Option.none;
  };
}

function clampSet(value: Option<f32>, min: f32, max: Option<f32>): Option<f32> {
  return match (value) {
    some(number) => Option.some(clamp(number, min, max));
    none => Option.none;
  };
}

function clamp(value: f32, min: f32, max: Option<f32>): f32 {
  let result = value;
  match (max) {
    some(limit) => {
      if (result > limit) result = limit;
    }
    none => {}
  }
  if (result < min) result = min;
  return result;
}

// Content that overflows stays at the start, so its end is what overflows.
function alignOffset(align: Align, space: f32): f32 {
  if (space <= 0) return 0;
  return match (align) {
    start => f32(0);
    center => space / 2;
    end => space;
  };
}

function gapTotal(gap: f32, count: usize): f32 {
  if (count < 2) return 0;
  return gap * f32(count - 1);
}

function total(in values: Array<f32>): f32 {
  let sum: f32 = 0;
  let index: usize = 0;
  while (index < values.length) {
    sum = sum + values[index];
    index = index + 1;
  }
  return sum;
}

function largest(in values: Array<f32>): f32 {
  let result: f32 = 0;
  let index: usize = 0;
  while (index < values.length) {
    if (values[index] > result) result = values[index];
    index = index + 1;
  }
  return result;
}

// The children, with each fragment's children in its place.
function collectLaid(node: Node, inout into: Array<Node>): void {
  let index: usize = 0;
  while (index < node.children.length) {
    const child = node.children[index];
    if (child.isFragment) collectLaid(child, inout into);
    else into.push(child);
    index = index + 1;
  }
}

// Rounds to the nearest device pixel, and half of one up. The little more is
// for f32 error: at 125% many edges are at half a pixel, and a view whose top
// rounds up and bottom down is a pixel short of its last line of text.
function snap(value: f32, scale: f32): f32 {
  return math.floor(value * scale + 0.51) / scale;
}

// How far a point sits past a device-pixel boundary. Shifting a subtree by
// whole pixels keeps the phase, so its snapped child frames stay the same.
function phase(value: f32, scale: f32): f32 {
  const scaled = value * scale;
  return scaled - math.floor(scaled);
}
