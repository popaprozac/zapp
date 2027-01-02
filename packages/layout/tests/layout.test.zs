@thread(main);

import { expect } from "std/test";
import { Align, Insets, Length, Measure, Node, Proposal, Size, Stack, Style, layout, leastWidth } from "../src/layout.zs";

// Measure closures own their captures, so they read sizes from and count
// calls on a shared class.
class Probe {
  width: f32;
  height: f32;
  calls: i32;

  static function create(width: f32, height: f32): Probe {
    return new Probe({ width: width, height: height, calls: 0 });
  }

  function resize(inout this, height: f32): void {
    this.height = height;
  }

  function count(inout this): void {
    this.calls = this.calls + 1;
  }

  function take(inout this): i32 {
    const calls = this.calls;
    this.calls = 0;
    return calls;
  }
}

// A leaf of the probe's size.
function box(style: Style, probe: Probe): Node {
  return Node.leaf(style, Measure.create(move (proposal: Proposal): Size => {
    probe.count();
    return Size({ width: probe.width, height: probe.height });
  }));
}

// A leaf as wide as proposed, or the probe's width when not proposed.
function stretchy(style: Style, probe: Probe): Node {
  return Node.leaf(style, Measure.create(move (proposal: Proposal): Size => {
    probe.count();
    return Size({ width: proposal.width ?? probe.width, height: probe.height });
  }));
}

// A leaf like text: one line `ideal` wide, wrapped into as many lines as a
// narrower proposal needs. Zero, like none, asks for one line.
function wrapping(ideal: f32, line: f32): Node {
  return Node.leaf(Style(), Measure.create(move (proposal: Proposal): Size => {
    const width = proposal.width ?? ideal;
    if (width <= 0 || width >= ideal) return Size({ width: ideal, height: line });
    let lines: f32 = 1;
    while (lines * width < ideal) {
      lines = lines + 1;
    }
    return Size({ width: width, height: line * lines });
  }));
}

function fixed(width: f32, height: f32): Node {
  return Node.container(Style({ width: Length.fixed(width), height: Length.fixed(height) }));
}

function framed(node: Node): String {
  const placed = node.frame();
  return `${f64(placed.x)},${f64(placed.y)},${f64(placed.width)},${f64(placed.height)}`;
}

// The pane both layout spikes laid out: a toolbar row, a content row
// (sidebar and webview) that takes the remaining height, and a status line.
class Pane {
  root: Node;
  toolbar: Node;
  spacer: Node;
  search: Node;
  content: Node;
  sidebar: Node;
  webview: Node;
  label: Node;
  status: Probe;
  probe: Probe;
}

function pane(): Pane {
  const probe = Probe.create(60, 24);
  const status = Probe.create(0, 16);
  const root = Node.container(Style({
    stack: Stack.column,
    width: Length.grow(1),
    height: Length.grow(1),
    padding: Insets.all(8),
    gap: 8,
  }));
  const toolbar = Node.container(Style({ stack: Stack.row, width: Length.grow(1), gap: 8, alignY: Align.center }));
  const button = Node.leaf(Style(), Measure.create(move (proposal: Proposal): Size => {
    probe.count();
    return Size({ width: 60, height: 24 });
  }));
  const spacer = Node.container(Style({ width: Length.grow(1) }));
  const search = Node.leaf(Style({ width: Length.grow(1), maxWidth: 200 }), Measure.create(move (proposal: Proposal): Size => {
    probe.count();
    return Size({ width: proposal.width ?? 0, height: 22 });
  }));
  const content = Node.container(Style({ stack: Stack.row, width: Length.grow(1), height: Length.grow(1) }));
  const sidebar = Node.container(Style({ width: Length.fixed(120), height: Length.grow(1) }));
  const webview = Node.container(Style({ width: Length.grow(1), height: Length.grow(1) }));
  const label = Node.leaf(Style({ width: Length.grow(1) }), Measure.create(move (proposal: Proposal): Size => {
    probe.count();
    return Size({ width: proposal.width ?? 0, height: status.height });
  }));
  toolbar.append(button);
  toolbar.append(spacer);
  toolbar.append(search);
  content.append(sidebar);
  content.append(webview);
  root.append(toolbar);
  root.append(content);
  root.append(label);
  return new Pane({
    root: root,
    toolbar: toolbar,
    spacer: spacer,
    search: search,
    content: content,
    sidebar: sidebar,
    webview: webview,
    label: label,
    status: status,
    probe: probe,
  });
}

test "the pane gets the frames Yoga gave it" {
  const view = pane();
  const size = layout(view.root, Proposal({ width: 400, height: 300 }), 1);
  expect(size.width).toEqual(400);
  expect(size.height).toEqual(300);
  const probe = view.probe;
  const calls = probe.take();
  expect(calls).toEqual(3);
  const got = `${framed(view.toolbar)} ${framed(view.spacer)} ${framed(view.search)} ${framed(view.content)} ${framed(view.sidebar)} ${framed(view.webview)} ${framed(view.label)}`;
  expect(got).toEqual("8,8,384,24 68,12,154,0 230,1,154,22 8,40,384,228 0,0,120,228 120,0,264,228 8,276,384,16");
}

test "an unchanged pass does nothing and a resize measures only what it changes" {
  const view = pane();
  const probe = view.probe;
  const root = view.root;
  layout(root, Proposal({ width: 400, height: 300 }), 1);
  probe.take();
  root.takeRecomputed();
  layout(root, Proposal({ width: 400, height: 300 }), 1);
  const unchangedCalls = probe.take();
  expect(unchangedCalls).toEqual(0);
  const unchangedWork = root.takeRecomputed();
  expect(unchangedWork).toEqual(0);
  layout(root, Proposal({ width: 800, height: 300 }), 1);
  const resizedCalls = probe.take();
  expect(resizedCalls).toEqual(2);
  const got = `${framed(view.toolbar)} ${framed(view.spacer)} ${framed(view.search)} ${framed(view.webview)} ${framed(view.label)}`;
  expect(got).toEqual("8,8,784,24 68,12,508,0 584,1,200,22 120,0,664,228 8,276,784,16");
}

test "an invalidated leaf is measured again and the column reflows" {
  const view = pane();
  const probe = view.probe;
  layout(view.root, Proposal({ width: 800, height: 300 }), 1);
  probe.take();
  const status = view.status;
  status.resize(32);
  const label = view.label;
  label.invalidate();
  layout(view.root, Proposal({ width: 800, height: 300 }), 1);
  const calls = probe.take();
  expect(calls).toEqual(1);
  const got = `${framed(view.content)} ${framed(view.sidebar)} ${framed(view.label)}`;
  expect(got).toEqual("8,40,784,212 0,0,120,212 8,260,784,32");
}

test "growing children share free space by weight" {
  const row = Node.container(Style({ stack: Stack.row, width: Length.fixed(300), height: Length.fixed(10) }));
  const one = Node.container(Style({ width: Length.grow(1) }));
  const two = Node.container(Style({ width: Length.grow(2) }));
  row.append(one);
  row.append(two);
  layout(row, Proposal(), 1);
  const got = `${framed(one)} ${framed(two)}`;
  expect(got).toEqual("0,0,100,0 100,0,200,0");
}

test "a share clamped by max or min is frozen and the rest is shared again" {
  const row = Node.container(Style({ stack: Stack.row, width: Length.fixed(300), height: Length.fixed(10) }));
  const capped = Node.container(Style({ width: Length.grow(1), maxWidth: 50 }));
  const free = Node.container(Style({ width: Length.grow(1) }));
  row.append(capped);
  row.append(free);
  layout(row, Proposal(), 1);
  const cappedGot = `${framed(capped)} ${framed(free)}`;
  expect(cappedGot).toEqual("0,0,50,0 50,0,250,0");
  capped.setStyle(Style({ width: Length.grow(1), minWidth: 200 }));
  layout(row, Proposal(), 1);
  const floorGot = `${framed(capped)} ${framed(free)}`;
  expect(floorGot).toEqual("0,0,200,0 200,0,100,0");
}

test "alignment positions the group along the stack and each child across it" {
  const column = Node.container(Style({
    stack: Stack.column,
    width: Length.fixed(100),
    height: Length.fixed(100),
    alignX: Align.center,
    alignY: Align.end,
  }));
  const narrow = fixed(20, 10);
  const wide = fixed(40, 10);
  column.append(narrow);
  column.append(wide);
  layout(column, Proposal(), 1);
  const got = `${framed(narrow)} ${framed(wide)}`;
  expect(got).toEqual("40,80,20,10 30,90,40,10");
}

test "an overlay aligns each child in its padded box" {
  const overlay = Node.container(Style({
    stack: Stack.overlay,
    width: Length.fixed(100),
    height: Length.fixed(50),
    padding: Insets.all(10),
    alignX: Align.end,
    alignY: Align.center,
  }));
  const badge = fixed(20, 10);
  const fill = Node.container(Style({ width: Length.grow(1), height: Length.grow(1) }));
  overlay.append(fill);
  overlay.append(badge);
  layout(overlay, Proposal(), 1);
  const got = `${framed(fill)} ${framed(badge)}`;
  expect(got).toEqual("10,10,80,30 70,20,20,10");
}

test "a fit row gives growing children their content size" {
  const row = Node.container(Style({ stack: Stack.row, padding: Insets.axes(4, 2) }));
  const grower = box(Style({ width: Length.grow(1) }), Probe.create(30, 10));
  const other = fixed(20, 6);
  row.append(grower);
  row.append(other);
  const size = layout(row, Proposal({ width: 500 }), 1);
  expect(size.width).toEqual(58);
  expect(size.height).toEqual(14);
  const got = `${framed(grower)} ${framed(other)}`;
  expect(got).toEqual("4,2,30,10 34,2,20,6");
}

test "a fit row places its growing children at their content size, as it sized them" {
  const row = Node.container(Style({ stack: Stack.row }));
  const wide = box(Style({ width: Length.grow(1) }), Probe.create(30, 10));
  const narrow = box(Style({ width: Length.grow(3) }), Probe.create(10, 10));
  row.append(wide);
  row.append(narrow);
  const size = layout(row, Proposal({ width: 500 }), 1);
  expect(size.width).toEqual(40);
  const got = `${framed(wide)} ${framed(narrow)}`;
  expect(got).toEqual("0,0,30,10 30,0,10,10");
}

test "a fit row shrunk below its content shares its width among its growing children" {
  const outer = Node.container(Style({ stack: Stack.row, width: Length.fixed(60) }));
  const row = Node.container(Style({ stack: Stack.row }));
  const left = stretchy(Style({ width: Length.grow(1) }), Probe.create(50, 10));
  const right = stretchy(Style({ width: Length.grow(1) }), Probe.create(50, 10));
  row.append(left);
  row.append(right);
  outer.append(row);
  layout(outer, Proposal(), 1);
  const got = `${framed(row)} ${framed(left)} ${framed(right)}`;
  expect(got).toEqual("0,0,60,10 0,0,30,10 30,0,30,10");
}

test "content larger than the box overflows at the end" {
  const row = Node.container(Style({
    stack: Stack.row,
    width: Length.fixed(100),
    height: Length.fixed(10),
    alignX: Align.end,
    alignY: Align.end,
  }));
  const first = fixed(80, 20);
  const grower = Node.container(Style({ width: Length.grow(1), minWidth: 30 }));
  const last = fixed(10, 10);
  row.append(first);
  row.append(grower);
  row.append(last);
  layout(row, Proposal(), 1);
  const got = `${framed(first)} ${framed(grower)} ${framed(last)}`;
  expect(got).toEqual("0,0,80,20 80,10,30,0 110,0,10,10");
}

test "fit children that overflow a row shrink by their size, and text wraps to its share" {
  const row = Node.container(Style({ stack: Stack.row, width: Length.fixed(100) }));
  const long = wrapping(150, 10);
  const short = wrapping(50, 10);
  row.append(long);
  row.append(short);
  const size = layout(row, Proposal(), 1);
  expect(size.height).toEqual(20);
  const got = `${framed(long)} ${framed(short)}`;
  expect(got).toEqual("0,0,75,20 75,0,25,20");
}

test "a child that can't shrink keeps its size, a growing child its minimum, and text takes the rest" {
  const row = Node.container(Style({ stack: Stack.row, width: Length.fixed(100) }));
  const button = box(Style(), Probe.create(60, 10));
  const text = wrapping(120, 10);
  const grower = Node.container(Style({ width: Length.grow(1), minWidth: 20 }));
  row.append(button);
  row.append(text);
  row.append(grower);
  layout(row, Proposal(), 1);
  const got = `${framed(button)} ${framed(text)} ${framed(grower)}`;
  expect(got).toEqual("0,0,60,10 60,0,20,60 80,0,20,0");
}

test "a fit row in an overflowing row shrinks its own children" {
  const outer = Node.container(Style({ stack: Stack.row, width: Length.fixed(100) }));
  const inner = Node.container(Style({ stack: Stack.row }));
  const text = wrapping(150, 10);
  const button = box(Style(), Probe.create(30, 10));
  inner.append(text);
  outer.append(inner);
  outer.append(button);
  layout(outer, Proposal(), 1);
  const got = `${framed(inner)} ${framed(text)} ${framed(button)}`;
  expect(got).toEqual("0,0,70,30 0,0,70,30 70,0,30,10");
}

test "a container that keeps its size doesn't give way, also in a fit row; its maximum still cuts it" {
  const outer = Node.container(Style({ stack: Stack.row, width: Length.fixed(100) }));
  const inner = Node.container(Style({ stack: Stack.row }));
  let button = Node.container(Style({ stack: Stack.row, padding: Insets.axes(5, 0) }));
  const title = wrapping(50, 10);
  const text = wrapping(120, 10);
  button.append(title);
  inner.append(button);
  outer.append(inner);
  outer.append(text);
  layout(outer, Proposal(), 1);
  const before = `${framed(button)} ${framed(text)}`;
  expect(before).toEqual("0,0,33,30 33,0,67,20");
  button.keepSize();
  layout(outer, Proposal(), 1);
  const kept = `${framed(button)} ${framed(text)}`;
  expect(kept).toEqual("0,0,60,10 60,0,40,30");
  button.setStyle(Style({ stack: Stack.row, padding: Insets.axes(5, 0), maxWidth: 35 }));
  layout(outer, Proposal(), 1);
  expect(framed(button)).toEqual("0,0,35,20");
}

test "a leaf that keeps its shape is scaled by the side it's given, gives way on both, and fits in two" {
  const column = Node.container(Style({ stack: Stack.column, width: Length.fixed(100), height: Length.fixed(200) }));
  let picture = Node.leaf(Style(), Measure.create((proposal: Proposal): Size => Size({ width: 200, height: 50 })));
  column.append(picture);
  layout(column, Proposal(), 1);
  const cut = framed(picture);
  expect(cut).toEqual("0,0,200,50");
  picture.keepShape(true);
  layout(column, Proposal(), 1);
  const wide = framed(picture);
  expect(wide).toEqual("0,0,100,25");
  picture.setStyle(Style({ width: Length.fixed(40) }));
  layout(column, Proposal(), 1);
  const byWidth = framed(picture);
  expect(byWidth).toEqual("0,0,40,10");
  picture.setStyle(Style({ height: Length.fixed(20) }));
  layout(column, Proposal(), 1);
  const byHeight = framed(picture);
  expect(byHeight).toEqual("0,0,80,20");
  picture.setStyle(Style({ maxWidth: 60 }));
  layout(column, Proposal(), 1);
  const most = framed(picture);
  expect(most).toEqual("0,0,60,15");
  picture.setStyle(Style({ width: Length.grow(1), height: Length.fixed(20) }));
  layout(column, Proposal(), 1);
  const both = framed(picture);
  expect(both).toEqual("0,0,100,20");
  // In a row too short for it, it gives up its share.
  const row = Node.container(Style({ stack: Stack.row, width: Length.fixed(150) }));
  const text = Node.leaf(Style(), Measure.create((proposal: Proposal): Size => Size({ width: 50, height: 10 })));
  let beside = Node.leaf(Style(), Measure.create((proposal: Proposal): Size => Size({ width: 200, height: 50 })));
  beside.keepShape(true);
  row.append(text);
  row.append(beside);
  layout(row, Proposal(), 1);
  const shared = `${framed(text)} ${framed(beside)}`;
  expect(shared).toEqual("0,0,50,10 50,0,100,25");
}

test "a fit child wider than its column wraps to the column's width" {
  const column = Node.container(Style({ stack: Stack.column, width: Length.fixed(100) }));
  const long = wrapping(250, 10);
  const short = wrapping(40, 10);
  column.append(long);
  column.append(short);
  layout(column, Proposal(), 1);
  const got = `${framed(long)} ${framed(short)}`;
  expect(got).toEqual("0,0,100,30 0,30,40,10");
}

test "a leaf its max width clamps is measured again at that width" {
  const text = Node.leaf(Style({ maxWidth: 150 }), Measure.create(move (proposal: Proposal): Size => {
    const width = proposal.width ?? 300;
    if (width >= 300) return Size({ width: width, height: 20 });
    return Size({ width: width, height: 40 });
  }));
  const size = layout(text, Proposal(), 1);
  expect(size.width).toEqual(150);
  expect(size.height).toEqual(40);
}

test "edges snap to device pixels without gaps or overlaps" {
  const row = Node.container(Style({ stack: Stack.row, width: Length.fixed(100), height: Length.fixed(10) }));
  const first = Node.container(Style({ width: Length.grow(1) }));
  const second = Node.container(Style({ width: Length.grow(1) }));
  const third = Node.container(Style({ width: Length.grow(1) }));
  row.append(first);
  row.append(second);
  row.append(third);
  layout(row, Proposal(), 2);
  const retina = `${framed(first)} ${framed(second)} ${framed(third)}`;
  expect(retina).toEqual("0,0,33.5,0 33.5,0,33,0 66.5,0,33.5,0");
  layout(row, Proposal(), 1);
  const standard = `${framed(first)} ${framed(second)} ${framed(third)}`;
  expect(standard).toEqual("0,0,33,0 33,0,34,0 67,0,33,0");
}

test "insert, remove, append, and setStyle change the next layout" {
  const column = Node.container(Style({ stack: Stack.column }));
  const other = Node.container(Style({ stack: Stack.column }));
  const a = fixed(10, 10);
  const b = fixed(10, 20);
  const c = fixed(10, 30);
  column.append(a);
  column.append(b);
  column.insert(c, 0);
  layout(column, Proposal(), 1);
  const inserted = `${framed(c)} ${framed(a)} ${framed(b)}`;
  expect(inserted).toEqual("0,0,10,30 0,30,10,10 0,40,10,20");
  other.append(a);
  column.remove(other);
  column.setStyle(Style({ stack: Stack.column, gap: 5 }));
  const size = layout(column, Proposal(), 1);
  expect(size.height).toEqual(55);
  const moved = `${framed(c)} ${framed(b)}`;
  expect(moved).toEqual("0,0,10,30 0,35,10,20");
  column.insert(a, 1);
  layout(column, Proposal(), 1);
  const back = `${framed(c)} ${framed(a)} ${framed(b)}`;
  expect(back).toEqual("0,0,10,30 0,35,10,10 0,50,10,20");
  const empty = layout(other, Proposal(), 1);
  expect(empty.height).toEqual(0);
}

test "what fill gives a node's fit axes stays when its style changes" {
  const root = Node.container(Style({ stack: Stack.overlay, width: Length.fixed(100), height: Length.fixed(50) }));
  const child = Node.container(Style({ stack: Stack.column, gap: 4 }));
  child.fill(Length.grow(1), Length.grow(1));
  root.append(child);
  layout(root, Proposal(), 1);
  const filled = framed(child);
  expect(filled).toEqual("0,0,100,50");
  child.setStyle(Style({ stack: Stack.column, gap: 8, height: Length.fixed(20) }));
  layout(root, Proposal(), 1);
  const fixedHeight = framed(child);
  expect(fixedHeight).toEqual("0,0,100,20");
  child.setStyle(Style({ stack: Stack.column, width: Length.fixed(30) }));
  layout(root, Proposal(), 1);
  const fixedWidth = framed(child);
  expect(fixedWidth).toEqual("0,0,30,50");
  child.fill(Length.grow(1), Length.grow(1), true);
  layout(root, Proposal(), 1);
  const whole = framed(child);
  expect(whole).toEqual("0,0,100,50");
}

test "a child measured in whole pixels keeps them from a half pixel down, where f32 can err either way" {
  // At 150%, 5 points are 7.5 pixels, and this child is 17.
  const column = Node.container(Style({ stack: Stack.column, padding: Insets.axes(0, 5) }));
  const scale: f32 = 1.5;
  const child = fixed(30, 17 / scale);
  column.append(child);
  layout(column, Proposal(), scale);
  const pixels = child.frame().height * scale;
  expect(pixels > 16.9 && pixels < 17.1).toEqual(true);
}

test "a subtree moved by whole pixels keeps its placement" {
  const column = Node.container(Style({ stack: Stack.column, width: Length.fixed(100) }));
  const header = fixed(100, 10);
  const body = Node.container(Style({ stack: Stack.row, width: Length.grow(1), gap: 4 }));
  const left = fixed(30, 20);
  const right = fixed(30, 20);
  body.append(left);
  body.append(right);
  column.append(header);
  column.append(body);
  layout(column, Proposal(), 2);
  body.takeRecomputed();
  header.setStyle(Style({ width: Length.fixed(100), height: Length.fixed(11) }));
  layout(column, Proposal(), 2);
  const wholeWork = body.takeRecomputed();
  expect(wholeWork).toEqual(0);
  const whole = `${framed(body)} ${framed(right)}`;
  expect(whole).toEqual("0,11,100,20 34,0,30,20");
  header.setStyle(Style({ width: Length.fixed(100), height: Length.fixed(11.25) }));
  layout(column, Proposal(), 2);
  const partWork = body.takeRecomputed();
  expect(partWork).toEqual(1);
  const part = `${framed(body)} ${framed(right)}`;
  expect(part).toEqual("0,11.5,100,20 34,0,30,20");
}

test "changing one leaf of 1,111 nodes recomputes only its ancestors" {
  const root = Node.container(Style({ stack: Stack.column, width: Length.fixed(1000) }));
  const shared = Probe.create(10, 10);
  const changing = Probe.create(10, 10);
  let containers = Array<Node>();
  let target = root;
  let section: usize = 0;
  while (section < 10) {
    const group = Node.container(Style({ stack: Stack.column, width: Length.grow(1) }));
    let line: usize = 0;
    while (line < 10) {
      const row = Node.container(Style({ stack: Stack.row, width: Length.grow(1) }));
      let cell: usize = 0;
      while (cell < 10) {
        if (section == 4 && line == 5 && cell == 6) {
          const leaf = box(Style(), changing);
          row.append(leaf);
          target = leaf;
        } else {
          row.append(box(Style(), shared));
        }
        cell = cell + 1;
      }
      group.append(row);
      containers.push(row);
      line = line + 1;
    }
    root.append(group);
    containers.push(group);
    section = section + 1;
  }
  const first = layout(root, Proposal(), 2);
  expect(first.height).toEqual(1000);
  const sharedCalls = shared.take();
  expect(sharedCalls).toEqual(999);
  changing.take();
  root.takeRecomputed();
  let index: usize = 0;
  while (index < containers.length) {
    const node = containers[index];
    node.takeRecomputed();
    index = index + 1;
  }
  changing.resize(20);
  target.invalidate();
  const second = layout(root, Proposal(), 2);
  expect(second.height).toEqual(1010);
  const remeasured = changing.take();
  expect(remeasured).toEqual(1);
  const unchanged = shared.take();
  expect(unchanged).toEqual(0);
  let work = root.takeRecomputed();
  index = 0;
  while (index < containers.length) {
    const node = containers[index];
    work = work + node.takeRecomputed();
    index = index + 1;
  }
  // Root, section, and row each size their content and place their children.
  expect(work).toEqual(6);
}

test "a fragment's children lay out as the row's own, and an empty one adds no gap" {
  let row = Node.container(Style({ stack: Stack.row, gap: 10 }));
  const first = fixed(20, 10);
  let fragment = Node.fragment();
  const inner = fixed(30, 10);
  const last = fixed(40, 10);
  let empty = Node.fragment();
  row.append(first);
  row.append(fragment);
  row.append(empty);
  row.append(last);
  fragment.append(inner);
  const size = layout(row, Proposal({ width: Option.none, height: Option.none }), 1);
  expect(size.width).toEqual(110.0);
  expect(`${framed(first)} ${framed(inner)} ${framed(last)}`).toEqual("0,0,20,10 30,0,30,10 70,0,40,10");
}

test "adding to, removing from, and changing a fragment's children reflow its row" {
  let row = Node.container(Style({ stack: Stack.row, gap: 10 }));
  let fragment = Node.fragment();
  let nested = Node.fragment();
  const before = fixed(20, 10);
  const probe = Probe.create(30, 10);
  let leaf = box(Style(), probe);
  row.append(before);
  row.append(fragment);
  fragment.append(nested);
  layout(row, Proposal({ width: Option.none, height: Option.none }), 1);
  nested.append(leaf);
  const added = layout(row, Proposal({ width: Option.none, height: Option.none }), 1);
  expect(added.width).toEqual(60.0);
  expect(framed(leaf)).toEqual("30,0,30,10");
  probe.width = 50;
  leaf.invalidate();
  layout(row, Proposal({ width: Option.none, height: Option.none }), 1);
  probe.width = 70;
  leaf.invalidate();
  const changed = layout(row, Proposal({ width: Option.none, height: Option.none }), 1);
  expect(changed.width).toEqual(100.0);
  nested.remove(leaf);
  const removed = layout(row, Proposal({ width: Option.none, height: Option.none }), 1);
  expect(removed.width).toEqual(20.0);
}

// A row that wraps, in a column `width` wide and as high as the row, laid
// out. Its frame, then the children's.
function wrap(width: f32, style: Style, one: Node, two: Node, three: Node): String {
  const column = Node.container(Style({ width: Length.fixed(width) }));
  const row = Node.container(Style({ ...style, stack: Stack.row, wrap: true }));
  row.append(one);
  row.append(two);
  row.append(three);
  column.append(row);
  layout(column, Proposal(), 1);
  return `${framed(row)}: ${framed(one)} ${framed(two)} ${framed(three)}`;
}

test "a wrapping row's children that don't fit start a new line, a gap below" {
  // 60 + 10 + 60 fits the 140 inside the padding; the third is under the
  // taller of them.
  const got = wrap(150, Style({ gap: 10, padding: Insets.all(5) }), fixed(60, 20), fixed(60, 30), fixed(60, 20));
  expect(got).toEqual("0,0,150,70: 5,5,60,20 75,5,60,30 5,45,60,20");
}

test "a wrapping row its children fit is laid out as any row" {
  const style = Style({ width: Length.grow(1), height: Length.fixed(50), gap: 10, alignY: Align.center });
  const growing = Node.container(Style({ width: Length.grow(1), height: Length.grow(1) }));
  const got = wrap(220, style, fixed(60, 20), growing, fixed(60, 30));
  expect(got).toEqual("0,0,220,50: 0,15,60,20 70,0,80,50 160,10,60,30");
}

test "alignment places each line, each child in its line, and the lines in a taller row" {
  // The lines are 30 + 10 + 20 high, so they start 20 down.
  const style = Style({ width: Length.grow(1), height: Length.fixed(100), gap: 10, alignX: Align.end, alignY: Align.center });
  const got = wrap(150, style, fixed(60, 20), fixed(60, 30), fixed(60, 20));
  expect(got).toEqual("0,0,150,100: 20,25,60,20 90,20,60,30 90,60,60,20");
}

test "a growing child wraps at its least width and shares its line's space and height" {
  const field = Style({ width: Length.grow(1), height: Length.grow(1), minWidth: 80 });
  const style = Style({ width: Length.grow(1), gap: 10 });
  const beside = wrap(160, style, Node.container(field), fixed(60, 20), fixed(60, 20));
  expect(beside).toEqual("0,0,160,50: 0,0,90,20 100,0,60,20 0,30,60,20");
  const above = wrap(149, style, Node.container(Style({ ...field, height: Length.fixed(20) })), fixed(60, 20), fixed(60, 20));
  expect(above).toEqual("0,0,149,50: 0,0,149,20 0,30,60,20 70,30,60,20");
}

test "a child wider than its wrapping row has a line of its own, and text wraps in it" {
  const got = wrap(100, Style({ gap: 5 }), fixed(60, 20), wrapping(250, 10), fixed(60, 20));
  expect(got).toEqual("0,0,100,80: 0,0,60,20 0,25,100,30 0,60,60,20");
}

test "a row wraps and unwraps as its space changes, and has one line without a width to fit" {
  const column = Node.container(Style({ width: Length.grow(1) }));
  const row = Node.container(Style({ stack: Stack.row, gap: 10, wrap: true }));
  const second = fixed(60, 20);
  row.append(fixed(60, 20));
  row.append(second);
  column.append(row);
  layout(column, Proposal({ width: 130 }), 2);
  const wide = `${framed(row)}: ${framed(second)}`;
  expect(wide).toEqual("0,0,130,20: 70,0,60,20");
  layout(column, Proposal({ width: 129 }), 2);
  const narrow = `${framed(row)}: ${framed(second)}`;
  expect(narrow).toEqual("0,0,129,50: 0,30,60,20");
  layout(column, Proposal(), 2);
  const free = `${framed(row)}: ${framed(second)}`;
  expect(free).toEqual("0,0,130,20: 70,0,60,20");
}

// A row's least width with these children in it, in a row 26 tall.
function least(style: Style, children: Array<Node>): f32 {
  const row = Node.container(Style({ ...style, stack: Stack.row }));
  for (const child of children) {
    row.append(child);
  }
  return leastWidth(row, Option.some(f32(26)));
}

test "a row's least width has what fits at its own size, and what grows at its minWidth, or at what's in it" {
  const tab = Style({ width: Length.grow(1), minWidth: 120, maxWidth: 200 });
  const long = Node.container(tab);
  long.append(fixed(300, 20));
  expect(least(Style({ gap: 4, padding: Insets.axes(8, 0) }), Array<Node>(long, Node.container(tab), wrapping(250, 10)))).toEqual(f32(514));
  const holding = Node.container(Style({ width: Length.grow(1) }));
  holding.append(fixed(70, 20));
  expect(least(Style(), Array<Node>(holding, fixed(30, 20)))).toEqual(f32(100));
  expect(least(Style(), Array<Node>())).toEqual(f32(0));
}

test "growing children that share a row's least width all have room for what's in them" {
  const wide = Node.container(Style({ width: Length.grow(1) }));
  wide.append(fixed(90, 20));
  const narrow = Node.container(Style({ width: Length.grow(2) }));
  narrow.append(fixed(20, 20));
  const row = Node.container(Style({ stack: Stack.row }));
  row.append(wide);
  row.append(narrow);
  const width = leastWidth(row, Option.none);
  expect(width).toEqual(f32(270));
  layout(row, Proposal({ width: width }), 2);
  expect(wide.frame().width).toEqual(f32(90));
}

test "a picture that keeps its shape counts as wide as the row's height makes it" {
  const picture = box(Style(), Probe.create(400, 260));
  picture.keepShape(true);
  expect(least(Style(), Array<Node>(picture))).toEqual(f32(40));
}

test "a least width is worked out again once something in it changes" {
  const inside = fixed(40, 20);
  const row = Node.container(Style({ stack: Stack.row }));
  row.append(inside);
  expect(leastWidth(row, Option.none)).toEqual(f32(40));
  layout(row, Proposal({ width: 40 }), 1);
  inside.setStyle(Style({ width: Length.fixed(60) }));
  expect(leastWidth(row, Option.none)).toEqual(f32(60));
}
