// A view whose picture the app draws, with the web canvas' names. `draw` only
// records: its steps go to the platform in one picture, which draws them
// whenever it needs to. Transforms and arcs are worked out here, so a platform
// only fills, strokes and cuts to outlines in the canvas' own points.

import c from "math.h";
import math from "std/math";
import { thread } from "std/thread";
import { Frame, Length, Measure, Node, Position, Proposal, Size, Style } from "layout";
import { NotReady, Signal } from "signals";
import { Attributes, isGiven, withAttributes } from "./attributes.zs";
import { CanvasLine, CanvasStep, Color, DrawnImage, DrawnText, FilledPath, FilledRect, Font, ImageSource, KeyPress, LineCap, LineJoin, Matrix, Outline, Paint, PathArc, PathCurve, PathPart, CanvasPicture, PointerEvent, PointerMove, StrokedPath, TextAlign, TextMetrics, TextStyle, ViewId } from "./host.zs";
import { MenuItem } from "./menu.zs";
import { View, WindowTree } from "./mount.zs";
import { Theme, themeColor } from "./theme.zs";
import { began, handled } from "./trace.zs";

const turn: f64 = 6.283185307179586;      // radians all around
const quarter: f64 = 1.5707963267948966;

// What save() keeps and restore() brings back.
struct Saved {
  fillStyle: Color;
  strokeStyle: Color;
  lineWidth: f32;
  lineCap: LineCap;
  lineJoin: LineJoin;
  font: Font;
  textAlign: TextAlign;
  globalAlpha: f32;
  matrix: Matrix;
  clips: usize;
}

// What a Canvas' `draw` draws with: the web's CanvasRenderingContext2D, by its
// names, with Zapp's colors, fonts and images. Angles are in radians. As on the
// web, a number that isn't finite leaves out what it's in.
@thread(main)
export class CanvasContext {
  fillStyle: Color;
  strokeStyle: Color;
  lineWidth: f32;
  lineCap: LineCap;
  lineJoin: LineJoin;
  font: Font;
  textAlign: TextAlign;    // where a text's x is in it
  globalAlpha: f32;        // 0 to 1, over each color's own
  time: f64;               // seconds since the canvas began animating; 0 while it isn't
  private measure: @thread(main) (in text: String, in font: Font) => TextMetrics;
  private theme: Option<Theme>;      // App.theme's
  private picture: Array<CanvasPicture>;   // one; an array gives it away at the end
  private path: Array<PathPart>;     // the current one, in the canvas' points
  private kept: Option<Outline>;     // where it is in `parts`, once something was drawn with it
  private begun: boolean;            // it has a point to go on from: `at`
  private moves: boolean;            // `at` isn't a part of it yet
  private at: Position;
  private from: Position;            // where closePath goes back to
  private matrix: Matrix;
  private clips: usize;              // since the last save
  private saved: Array<Saved>;

  internal constructor(size: Size, time: f64, measure: @thread(main) (in text: String, in font: Font) => TextMetrics, theme: Option<Theme>) {
    this.fillStyle = Color.label;
    this.strokeStyle = Color.label;
    this.lineWidth = 1;
    this.lineCap = LineCap.butt;
    this.lineJoin = LineJoin.miter;
    this.font = Font.text(TextStyle.body);
    this.textAlign = TextAlign.leading;
    this.globalAlpha = 1;
    this.time = time;
    this.measure = measure;
    this.theme = move theme;
    this.picture = Array<CanvasPicture>(CanvasPicture({ size, steps: Array<CanvasStep>(), parts: Array<PathPart>() }));
    this.path = Array<PathPart>();
    this.kept = Option.none;
    this.begun = false;
    this.moves = false;
    this.at = Position({ x: 0, y: 0 });
    this.from = Position({ x: 0, y: 0 });
    this.matrix = Matrix();
    this.clips = 0;
    this.saved = Array<Saved>();
  }

  // Keeps the styles, the transform and the clip until restore brings them
  // back. Not the path.
  function save(inout this): void {
    this.saved.push(Saved({
      fillStyle: copy this.fillStyle,
      strokeStyle: copy this.strokeStyle,
      lineWidth: this.lineWidth,
      lineCap: this.lineCap,
      lineJoin: this.lineJoin,
      font: copy this.font,
      textAlign: this.textAlign,
      globalAlpha: this.globalAlpha,
      matrix: this.matrix,
      clips: this.clips,
    }));
    this.clips = 0;
  }

  function restore(inout this): void {
    match (this.saved.pop()) {
      some(last) => {
        this.unclip();
        this.fillStyle = copy last.fillStyle;
        this.strokeStyle = copy last.strokeStyle;
        this.lineWidth = last.lineWidth;
        this.lineCap = last.lineCap;
        this.lineJoin = last.lineJoin;
        this.font = copy last.font;
        this.textAlign = last.textAlign;
        this.globalAlpha = last.globalAlpha;
        this.matrix = last.matrix;
        this.clips = last.clips;
      }
      none => {}
    }
  }

  function translate(inout this, x: f32, y: f32): void {
    this.transform(Matrix({ x, y }));
  }

  // Clockwise, around the corner translate put there.
  function rotate(inout this, angle: f32): void {
    const cos = math.toF32(c.cos(f64(angle)));
    const sin = math.toF32(c.sin(f64(angle)));
    this.transform(Matrix({ a: cos, b: sin, c: 0 - sin, d: cos }));
  }

  function scale(inout this, x: f32, y: f32): void {
    this.transform(Matrix({ a: x, d: y }));
  }

  private function transform(inout this, by: Matrix): void {
    if (!finite(by.a, by.b, by.c, by.d, by.x, by.y)) return;
    this.matrix = within(this.matrix, by);
  }

  function beginPath(inout this): void {
    this.path.clear();
    this.kept = Option.none;
    this.begun = false;
  }

  function moveTo(inout this, x: f32, y: f32): void {
    if (!finite(x, y)) return;
    this.start(through(this.matrix, x, y));
  }

  function lineTo(inout this, x: f32, y: f32): void {
    if (!finite(x, y)) return;
    const to = through(this.matrix, x, y);
    if (!this.begun) this.start(to);
    else this.add(PathPart.line(to), to);
  }

  function quadraticCurveTo(inout this, controlX: f32, controlY: f32, x: f32, y: f32): void {
    if (!finite(controlX, controlY, x, y)) return;
    const control = through(this.matrix, controlX, controlY);
    if (!this.begun) this.start(control);
    const to = through(this.matrix, x, y);
    this.add(PathPart.curve(PathCurve({ first: toward(this.at, control, math.toF32(2.0 / 3.0)), second: toward(to, control, math.toF32(2.0 / 3.0)), end: to })), to);
  }

  function bezierCurveTo(inout this, firstX: f32, firstY: f32, secondX: f32, secondY: f32, x: f32, y: f32): void {
    if (!finite(firstX, firstY, secondX, secondY, x, y)) return;
    const first = through(this.matrix, firstX, firstY);
    if (!this.begun) this.start(first);
    const to = through(this.matrix, x, y);
    this.add(PathPart.curve(PathCurve({ first: first, second: through(this.matrix, secondX, secondY), end: to })), to);
  }

  // From one angle to another around a point, after a line to where it starts.
  // 0 is to the right, and it goes clockwise, or the other way.
  function arc(inout this, x: f32, y: f32, radius: f32, startAngle: f32, endAngle: f32, counterclockwise: boolean = false): void {
    if (!finite(x, y, radius, startAngle, endAngle) || radius < 0) return;
    const sweep = swept(startAngle, endAngle, counterclockwise);
    const first = around(x, y, radius, startAngle);
    if (this.begun) this.lineTo(first.x, first.y);
    else this.moveTo(first.x, first.y);
    if (radius == 0 || sweep == 0) return;
    const given = PathArc({ center: Position({ x, y }), radius, from: startAngle, sweep });
    const last = around(x, y, radius, startAngle + sweep);
    const end = through(this.matrix, last.x, last.y);
    const size = evenly(this.matrix);
    if (size > 0) {
      const turned = math.toF32(c.atan2(f64(this.matrix.b), f64(this.matrix.a)));
      this.add(PathPart.arc(PathArc({ center: through(this.matrix, x, y), radius: radius * size, from: startAngle + turned, sweep })), end);
      return;
    }
    const curves = curvesOf(given);
    for (const curve of curves) {
      const to = through(this.matrix, curve.end.x, curve.end.y);
      this.add(PathPart.curve(PathCurve({ first: through(this.matrix, curve.first.x, curve.first.y), second: through(this.matrix, curve.second.x, curve.second.y), end: to })), to);
    }
  }

  function rect(inout this, x: f32, y: f32, width: f32, height: f32): void {
    if (!finite(x, y, width, height)) return;
    this.moveTo(x, y);
    this.lineTo(x + width, y);
    this.lineTo(x + width, y + height);
    this.lineTo(x, y + height);
    this.closePath();
  }

  // Each corner a quarter of a circle, as large as half the shorter side at most.
  function roundRect(inout this, x: f32, y: f32, width: f32, height: f32, radius: f32): void {
    if (!finite(x, y, width, height, radius)) return;
    const wide = width < 0 ? 0 - width : width;
    const tall = height < 0 ? 0 - height : height;
    const half = (wide < tall ? wide : tall) / 2;
    const corner = radius < 0 ? f32(0) : radius < half ? radius : half;
    if (corner == 0) {
      this.rect(x, y, width, height);
      return;
    }
    const left = width < 0 ? x + width : x;
    const top = height < 0 ? y + height : y;
    const right = math.toF32(quarter);
    this.moveTo(left + corner, top);
    this.arc(left + wide - corner, top + corner, corner, 0 - right, 0);
    this.arc(left + wide - corner, top + tall - corner, corner, 0, right);
    this.arc(left + corner, top + tall - corner, corner, right, right * 2);
    this.arc(left + corner, top + corner, corner, right * 2, right * 3);
    this.closePath();
    this.moveTo(x, y);
  }

  function closePath(inout this): void {
    if (!this.begun || this.moves) return;
    this.path.push(PathPart.close);
    this.kept = Option.none;
    this.at = this.from;
    this.moves = true;
  }

  function fill(inout this): void {
    if (this.path.length == 0) return;
    const outline = this.keep();
    this.picture[0].steps.push(CanvasStep.fill(FilledPath({ outline, paint: this.filling() })));
  }

  function stroke(inout this): void {
    if (this.path.length == 0) return;
    const outline = this.keep();
    this.strokeAlong(outline);
  }

  // What follows shows only inside the path too, until restore goes back to
  // before it.
  function clip(inout this): void {
    const outline = this.keep();   // none of it, for a path with nothing in it
    this.picture[0].steps.push(CanvasStep.clip(outline));
    this.clips = this.clips + 1;
  }

  function fillRect(inout this, x: f32, y: f32, width: f32, height: f32): void {
    if (!finite(x, y, width, height)) return;
    const first = through(this.matrix, x, y);
    const last = through(this.matrix, x + width, y + height);
    if (isSquare(this.matrix)) {
      this.picture[0].steps.push(CanvasStep.rect(FilledRect({ frame: between(first, last), paint: this.filling() })));
      return;
    }
    const outline = this.keepRect(x, y, width, height);
    this.picture[0].steps.push(CanvasStep.fill(FilledPath({ outline, paint: this.filling() })));
  }

  function strokeRect(inout this, x: f32, y: f32, width: f32, height: f32): void {
    if (!finite(x, y, width, height)) return;
    const outline = this.keepRect(x, y, width, height);
    this.strokeAlong(outline);
  }

  // In one line, with its baseline at `y`.
  function fillText(inout this, in text: String, x: f32, y: f32): void {
    if (!finite(x, y) || flat(this.matrix) || text == "") return;
    const line = oneLine(in text);
    const left = match (this.textAlign) {
      leading => x;
      center => x - this.measureText(in line).width / 2;
      trailing => x - this.measureText(in line).width;
    };
    this.picture[0].steps.push(CanvasStep.text(DrawnText({ text: line, font: copy this.font, paint: this.filling(), x: left, y, matrix: this.matrix })));
  }

  // In `font`, before any transform.
  function measureText(in text: String): TextMetrics {
    const measure = this.measure;
    const font = copy this.font;
    const line = oneLine(in text);
    return measure(in line, in font);
  }

  // A file at its own size, or an icon at the font's and in fillStyle's color.
  overload function drawImage(inout this, image: ImageSource, x: f32, y: f32): void {
    if (finite(x, y)) this.show(in image, x, y, Option.none);
  }

  // Stretched to that size.
  overload function drawImage(inout this, image: ImageSource, x: f32, y: f32, width: f32, height: f32): void {
    if (finite(x, y, width, height) && width > 0 && height > 0) this.show(in image, x, y, Option.some(Size({ width, height })));
  }

  private function show(inout this, in image: ImageSource, x: f32, y: f32, size: Option<Size>): void {
    if (flat(this.matrix)) return;
    this.picture[0].steps.push(CanvasStep.image(DrawnImage({ source: copy image, font: copy this.font, paint: this.filling(), x, y, size, matrix: this.matrix })));
  }

  // What was drawn, once `draw` is through.
  internal function finish(inout this): CanvasPicture {
    while (this.saved.length > 0) {
      this.restore();
    }
    this.unclip();
    return this.picture.pop() ?? CanvasPicture({ size: Size({ width: 0, height: 0 }), steps: Array<CanvasStep>(), parts: Array<PathPart>() });
  }

  private function unclip(inout this): void {
    while (this.clips > 0) {
      this.picture[0].steps.push(CanvasStep.unclip);
      this.clips = this.clips - 1;
    }
  }

  private function filling(): Paint {
    return Paint({ color: this.themed(copy this.fillStyle), opacity: part(this.globalAlpha) });
  }

  // App.theme's color for a name it sets.
  private function themed(color: Color): Color {
    match (in this.theme) {
      some(theme) => return themeColor(in theme, in color);
      none => return color;
    }
  }

  private function strokeAlong(inout this, outline: Outline): void {
    if (!(this.lineWidth > 0) || !finite(this.lineWidth, 0) || flat(this.matrix)) return;
    const size = evenly(this.matrix);
    const line = CanvasLine({ width: size > 0 ? this.lineWidth * size : this.lineWidth, cap: this.lineCap, join: this.lineJoin });
    const paint = Paint({ color: this.themed(copy this.strokeStyle), opacity: part(this.globalAlpha) });
    let pen = StrokedPath({ outline, paint, line });
    if (size == 0) pen.stretch = Option.some(this.matrix);
    this.picture[0].steps.push(CanvasStep.stroke(pen));
  }

  // Begins another outline at a place.
  private function start(inout this, at: Position): void {
    this.begun = true;
    this.moves = true;
    this.at = at;
    this.from = at;
  }

  private function add(inout this, next: PathPart, end: Position): void {
    if (this.moves) this.path.push(PathPart.move(this.at));
    this.moves = false;
    this.path.push(next);
    this.at = end;
    this.kept = Option.none;
  }

  // Where the path is among the picture's parts, which it's put in once for a
  // fill and a stroke of it.
  private function keep(inout this): Outline {
    match (this.kept) {
      some(outline) => return outline;
      none => {}
    }
    const start = this.picture[0].parts.length;
    let index: usize = 0;
    while (index < this.path.length) {
      this.picture[0].parts.push(this.path[index]);
      index = index + 1;
    }
    const outline = Outline({ start, end: this.picture[0].parts.length });
    this.kept = Option.some(outline);
    return outline;
  }

  private function keepRect(inout this, x: f32, y: f32, width: f32, height: f32): Outline {
    const start = this.picture[0].parts.length;
    this.picture[0].parts.push(PathPart.move(through(this.matrix, x, y)));
    this.picture[0].parts.push(PathPart.line(through(this.matrix, x + width, y)));
    this.picture[0].parts.push(PathPart.line(through(this.matrix, x + width, y + height)));
    this.picture[0].parts.push(PathPart.line(through(this.matrix, x, y + height)));
    this.picture[0].parts.push(PathPart.close);
    return Outline({ start, end: this.picture[0].parts.length });
  }
}

function finite(a: f32, b: f32, c: f32 = 0, d: f32 = 0, e: f32 = 0, f: f32 = 0): boolean {
  return (a + b + c + d + e + f) * 0 == 0;
}

function part(of: f32): f32 {
  return of > 0 ? of < 1 ? of : f32(1) : f32(0);
}

internal function through(matrix: Matrix, x: f32, y: f32): Position {
  return Position({ x: matrix.a * x + matrix.c * y + matrix.x, y: matrix.b * x + matrix.d * y + matrix.y });
}

// `next`, in what `matrix` leads to.
internal function within(matrix: Matrix, next: Matrix): Matrix {
  const corner = through(matrix, next.x, next.y);
  return Matrix({
    a: matrix.a * next.a + matrix.c * next.b,
    b: matrix.b * next.a + matrix.d * next.b,
    c: matrix.a * next.c + matrix.c * next.d,
    d: matrix.b * next.c + matrix.d * next.d,
    x: corner.x,
    y: corner.y,
  });
}

// How many times bigger `matrix` makes everything, or 0 when that isn't the
// same both ways, or it mirrors.
function evenly(matrix: Matrix): f32 {
  const across = c.hypot(f64(matrix.a), f64(matrix.b));
  const little = across * 0.0001;
  if (across == 0 || c.fabs(f64(matrix.a - matrix.d)) > little || c.fabs(f64(matrix.b + matrix.c)) > little) return 0;
  return math.toF32(across);
}

// It leaves nothing of anything.
function flat(matrix: Matrix): boolean {
  return matrix.a * matrix.d == matrix.b * matrix.c;
}

// A rectangle is still one, upright.
function isSquare(matrix: Matrix): boolean {
  return matrix.b == 0 && matrix.c == 0 || matrix.a == 0 && matrix.d == 0;
}

function between(a: Position, b: Position): Frame {
  const left = a.x < b.x ? a.x : b.x;
  const top = a.y < b.y ? a.y : b.y;
  return Frame({ x: left, y: top, width: (a.x < b.x ? b.x : a.x) - left, height: (a.y < b.y ? b.y : a.y) - top });
}

function toward(from: Position, to: Position, much: f32): Position {
  return Position({ x: from.x + (to.x - from.x) * much, y: from.y + (to.y - from.y) * much });
}

function around(x: f32, y: f32, radius: f32, angle: f32): Position {
  return Position({ x: x + radius * math.toF32(c.cos(f64(angle))), y: y + radius * math.toF32(c.sin(f64(angle))) });
}

// How far an arc goes, as the web has it: all around at most, and from one
// angle to one behind it, the rest of the way around.
function swept(from: f32, to: f32, back: boolean): f32 {
  const given = back ? f64(from) - f64(to) : f64(to) - f64(from);
  if (given >= turn - 0.000001) return math.toF32(back ? 0 - turn : turn);
  const left = c.fmod(given, turn);
  const sweep = left < 0 ? left + turn : left;
  return math.toF32(back ? 0 - sweep : sweep);
}

// An arc as curves, each a quarter of a circle at most: within 1/3000 of its
// radius.
internal function curvesOf(arc: PathArc): Array<PathCurve> {
  const pieces = c.ceil(c.fabs(f64(arc.sweep)) / quarter - 0.0001);
  const each = f64(arc.sweep) / pieces;
  const reach = math.toF32(4.0 / 3.0 * c.tan(each / 4));
  let curves = Array<PathCurve>();
  let angle = f64(arc.from);
  let index: f64 = 0;
  while (index < pieces) {
    const start = around(0, 0, arc.radius, math.toF32(angle));
    const end = around(0, 0, arc.radius, math.toF32(angle + each));
    curves.push(PathCurve({
      first: Position({ x: arc.center.x + start.x - start.y * reach, y: arc.center.y + start.y + start.x * reach }),
      second: Position({ x: arc.center.x + end.x + end.y * reach, y: arc.center.y + end.y - end.x * reach }),
      end: Position({ x: arc.center.x + end.x, y: arc.center.y + end.y }),
    }));
    angle = angle + each;
    index = index + 1;
  }
  return curves;
}

// A view whose picture the app draws. `draw` runs again when a signal it read
// changes and when the canvas' size does, and starts from an empty picture each
// time, sharp on every screen. It only says what to draw: what it takes long
// for, or writes to a signal, belongs elsewhere. 300 by 150 points unless it's
// given a size, as an HTML canvas is, and `draw` runs once with that before the
// first layout.
@thread(main)
export struct Canvas implements View {
  draw: @thread(main) (ctx: CanvasContext, size: Size) => void throws NotReady;
  // While it's true, `draw` runs at every refresh of the screen, with the
  // seconds since in ctx.time. Not while the window is hidden, but with the
  // user's Reduce Motion on too, as a page's requestAnimationFrame.
  animating?: @thread(main) () => boolean throws NotReady;
  onPointerDown?: @thread(main) (event: PointerEvent) => void;
  onPointerMove?: @thread(main) (event: PointerEvent) => void;    // held down, outside the canvas too
  onPointerUp?: @thread(main) (event: PointerEvent) => void;
  onPointerLeave?: @thread(main) (event: PointerEvent) => void;
  label?: @thread(main) () => String throws NotReady;     // what a screen reader says of it; unset, it skips the canvas
  focused?: Signal<boolean>;   // two-way, as a TextField's
  onKey?: @thread(main) (in press: KeyPress) => boolean;   // as a TextField's; the canvas takes the keyboard for it
  tooltip?: @thread(main) () => String throws NotReady;   // shows while the pointer rests on it
  style?: @thread(main) () => Style throws NotReady;
  width?: @thread(main) () => Length throws NotReady;   // over the one in style
  height?: @thread(main) () => Length throws NotReady;   // over the one in style
  opacity?: @thread(main) () => f32 throws NotReady;   // 0 to 1: how much of it shows
  contextMenu?: @thread(main) () => Array<MenuItem>;   // the right button's, in place of onPointerDown
  scrollIntoView?: @thread(main) () => boolean throws NotReady;   // as it turns true, the scrolls around it move to show it

  function mount(inout tree: WindowTree, parent: ViewId): Node {
    const focuses = isGiven(in this.focused) || isGiven(in this.onKey);
    const view = tree.native.addCanvas(parent, focuses);
    tree.attachMenu(view, this.contextMenu);
    tree.bindKeys(view, this.onKey);
    tree.bindTooltip(view, this.tooltip);
    tree.bindOpacity(view, this.opacity);
    match (this.label) {
      some(label) => tree.bindLabel(view, label);
      none => {}
    }
    this.hear(inout tree, view);
    const draw = this.draw;
    const measure = tree.measuring();
    tree.bindPicture(view, move (size: Size, time: f64, theme: Option<Theme>): CanvasPicture => {
      let ctx = new CanvasContext(size, time, measure, move theme);
      try draw(ctx, size);
      return ctx.finish();
    }, this.animating);
    const node = tree.leaf(view, Measure.create((proposal: Proposal): Size => Size({ width: 300, height: 150 })), withAttributes(this.style, Attributes({ width: this.width, height: this.height })));
    tree.bindIntoView(node, this.scrollIntoView);
    tree.bindFocus(view, this.focused);
    return node;
  }

  private function hear(inout tree: WindowTree, view: ViewId): void {
    const down = this.onPointerDown;
    const moved = this.onPointerMove;
    const up = this.onPointerUp;
    const left = this.onPointerLeave;
    if (!isGiven(in down) && !isGiven(in moved) && !isGiven(in up) && !isGiven(in left)) return;
    const settle = tree.settle;
    const pointing = new Pointing({ over: false, held: false });
    const link = weak tree;
    const presses = isGiven(in down) || isGiven(in up);
    tree.native.hearPointer(view, presses, move (how: PointerMove, event: PointerEvent): void => {
      let own = pointing;
      if (how == PointerMove.leave) {
        if (own.leaves() && tell("onPointerLeave", in left, event)) settle();
        return;
      }
      own.held = presses && event.pressed;   // or nothing says when it ends
      own.over = true;
      const told = match (how) {
        down => tell("onPointerDown", in down, event);
        up => tell("onPointerUp", in up, event);
        _ => tell("onPointerMove", in moved, event);
      };
      // Some systems say that it left while it's held, and not again.
      const gone = how == PointerMove.up && isOutside(in link, view, event) && own.leaves() && tell("onPointerLeave", in left, event);
      if (told || gone) settle();
    });
  }
}

@thread(main)
function isOutside(in link: Weak<WindowTree>, view: ViewId, event: PointerEvent): boolean {
  match (attempt link.upgrade()) {
    success(tree) => {
      const size = tree.native.size(view);
      return event.x < 0 || event.y < 0 || event.x >= size.width || event.y >= size.height;
    }
    failure(error) => return false;
  }
}

// A new line or a tab is a space, as in an HTML canvas.
function oneLine(in text: String): String {
  let index: usize = 0;
  while (index < text.byteLength && text.byteAt(index) >= 32) {
    index = index + 1;
  }
  if (index == text.byteLength) return copy text;
  let bytes = text.copyBytes(0, index);
  while (index < text.byteLength) {
    const end = index + 1;
    bytes = text.byteAt(index) < 32 ? `${bytes} ` : `${bytes}${text.copyBytes(index, end)}`;
    index = end;
  }
  return bytes;
}

// Whether the pointer is over a canvas. Held down, it stays until it's let go.
@thread(main)
class Pointing {
  over: boolean;
  held: boolean;

  function leaves(): boolean {
    if (this.held || !this.over) return false;
    let own = this;
    own.over = false;
    return true;
  }
}

@thread(main)
function tell(in name: String, in handler: Option<@thread(main) (event: PointerEvent) => void>, event: PointerEvent): boolean {
  match (in handler) {
    some(run) => {
      const from = began();
      run(event);
      handled(in name, from);
      return true;
    }
    none => return false;
  }
}
