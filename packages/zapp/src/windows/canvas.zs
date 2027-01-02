// A Canvas on Windows: a picture WinUI shows, which Direct2D draws, and its
// texts DirectWrite, in the fonts WinUI gives a TextBlock.
@thread(main);

import { Position, Size } from "layout";
import c from "math.h";
import math from "std/math";
import { Once, OnceLifetime, OnceState } from "std/sync";
import console from "../console.zs";
import { CanvasLine, CanvasPicture, CanvasStep, Color, DrawnImage, DrawnText, Font, FontWeight, ImageSource, LineCap, LineJoin, Matrix, Outline, Paint, PathArc, PathPart, StrokedPath, TextMetrics, TextStyle } from "../host.zs";
import native from "../shared/native.h";
import win from "./canvas.h";
import { iconText } from "./icons.zs";
import { inkLook, textSize } from "./look.zs";

struct Ink {
  look: String;
  color: win.win_d2d_color;
}

struct Bitmap {
  path: String;
  pixels: Option<win.ID2D1Bitmap>;   // none for an image that can't be read
  drawing: Option<win.ID2D1SvgDocument>;   // an SVG's, in their place
  width: f32;
  height: f32;
  used: boolean;
}

// A font at a size, for texts of one line whose baseline is `ascent` down.
struct Face {
  name: String;
  format: win.IDWriteTextFormat3;
  ascent: f32;
  descent: f32;
}

struct Wanted {
  family: String;
  weight: f32;
}

struct Pen {
  kind: i32;
  style: win.ID2D1StrokeStyle;
}

// What the app's canvases share.
class Tools {
  shapes: win.ID2D1Factory;
  letters: win.IDWriteFactory6;
  fonts: Array<win.IDWriteFontCollection>;   // in the order they're looked in
  grown: f32;              // how much larger the user has texts
  faces: Array<Face>;
  pens: Array<Pen>;
  device: Option<win.ID2D1Device>;
  devices: i32;            // how many there were: what one made is no good to the next
  life: Option<OnceLifetime<Tools>>;   // as long as the process
}

const root = Once<Tools>();

export class CanvasView {
  private window: i32;
  private view: i32;
  private family: String;        // text's without one of its own; "" for the system's
  private picture: CanvasPicture;
  private dark: boolean;
  private inks: Array<Ink>;
  private bitmaps: Array<Bitmap>;   // the picture's images, each read once
  private surface: Option<win.ISurfaceImageSourceNativeWithD2D>;
  private across: i32;           // its size in pixels
  private down: i32;
  private device: i32;           // which of Tools' it and the bitmaps are from

  constructor(window: i32, view: i32, in family: String) {
    this.window = window;
    this.view = view;
    this.family = copy family;
    this.picture = CanvasPicture({ size: Size({ width: 0, height: 0 }), steps: Array<CanvasStep>(), parts: Array<PathPart>() });
    this.dark = false;
    this.inks = Array<Ink>();
    this.bitmaps = Array<Bitmap>();
    this.surface = Option.none;
    this.across = 0;
    this.down = 0;
    this.device = 0;
  }

  // For a view zapp_add made.
  static function create(window: i32, view: i32, in family: String): CanvasView {
    return new CanvasView(window, view, in family);
  }

  function show(inout this, picture: CanvasPicture, dark: boolean): void {
    this.picture = move picture;
    this.dark = dark;
    this.draw();
  }

  // Its colors, or how many pixels a point is, may not be what they were.
  function again(inout this, dark: boolean): void {
    this.dark = dark;
    this.inks = Array<Ink>();
    match (tools()) {
      some(found) => {
        let all = found;
        all.grown = win.win_canvas_grown();
      }
      none => {}
    }
    this.draw();
  }

  function drop(inout this): void {
    this.surface = Option.none;
    this.bitmaps = Array<Bitmap>();
  }

  private function draw(inout this): void {
    const scale = native.zapp_scale(this.window);
    const across = i32(c.ceil(f64(this.picture.size.width) * f64(scale)));
    const down = i32(c.ceil(f64(this.picture.size.height) * f64(scale)));
    if (across < 1 || down < 1) return;
    match (tools()) {
      some(found) => {
        let all = found;
        if (this.drew(all, across, down, scale)) return;
        // A new driver, or a remote session, takes the graphics processor
        // away: then once more, with the next one.
        all.device = Option.none;
        if (this.drew(all, across, down, scale)) return;
      }
      none => {}
    }
    console.error("zapp: a canvas isn't drawn: Direct2D can't here");
  }

  private function drew(inout this, all: Tools, across: i32, down: i32, scale: f32): boolean {
    let own = all;
    const ready = match (in own.device) {
      some(device) => true;
      none => false;
    };
    if (!ready) {
      const made = win.win_canvas_device(own.shapes);
      if (made == null) return false;
      own.device = Option.some(made);
      own.devices = own.devices + 1;
    }
    if (this.device != own.devices) {
      this.device = own.devices;
      this.surface = Option.none;
      this.bitmaps = Array<Bitmap>();
    }
    const fits = this.across == across && this.down == down && match (in this.surface) {
      some(surface) => true;
      none => false;
    };
    if (!fits) {
      match (in own.device) {
        some(device) => {
          const made = win.win_canvas_surface(device, across, down);
          if (made == null) return false;
          this.surface = Option.some(made);
        }
        none => return false;
      }
      this.across = across;
      this.down = down;
    }
    match (copy this.surface) {
      some(surface) => {
        const painted = this.paint(own, surface, scale);
        match (attempt surface.EndDraw()) {
          success => {}
          failure(status) => return false;
        }
        if (painted && !fits) win.win_canvas_show(this.window, this.view, surface, f32(across) / scale, f32(down) / scale);
        return painted;
      }
      none => return false;
    }
  }

  private function paint(inout this, all: Tools, in surface: win.ISurfaceImageSourceNativeWithD2D, scale: f32): boolean {
    let left: i32 = 0;
    let top: i32 = 0;
    const to = win.win_canvas_begin(surface, this.across, this.down, out left, out top);
    if (to == null) return false;
    // It may be one part of a larger picture that others are in.
    to.SetTransform(win.win_d2d_matrix({ m11: 1, m12: 0, m21: 0, m22: 1, dx: 0, dy: 0 }));
    to.PushAxisAlignedClip(win.win_d2d_rect({ left: f32(left), top: f32(top), right: f32(left + this.across), bottom: f32(top + this.down) }), 1);
    to.Clear(win.win_d2d_color({ r: 0, g: 0, b: 0, a: 0 }));
    to.SetTextAntialiasMode(2);   // gray: colored edges need to know what's behind them
    const screen = Matrix({ a: scale, d: scale, x: f32(left), y: f32(top) });
    match (attempt this.replay(all, to, screen)) {
      success => {}
      failure(status) => console.error(`zapp: a canvas isn't all drawn: Direct2D answered ${status}`);
    }
    to.PopAxisAlignedClip();
    return true;
  }

  private function replay(inout this, all: Tools, in to: win.ID2D1DeviceContext, screen: Matrix): void throws win.HRESULT {
    const brush = try to.CreateSolidColorBrush(win.win_d2d_color({ r: 0, g: 0, b: 0, a: 1 }), null);
    to.SetTransform(through(screen, Matrix({})));
    const family = copy this.family;
    let index: usize = 0;
    while (index < this.picture.steps.length) {
      const step = copy this.picture.steps[index];
      match (in step) {
        rect(filled) => {
          this.ink(brush, in filled.paint, false);
          to.FillRectangle(win.win_d2d_rect({ left: filled.frame.x, top: filled.frame.y, right: filled.frame.x + filled.frame.width, bottom: filled.frame.y + filled.frame.height }), brush);
        }
        fill(filled) => {
          this.ink(brush, in filled.paint, false);
          match (this.circle(filled.outline)) {
            some(round) => to.FillEllipse(round, brush);
            none => {
              const shape = try this.shape(all, filled.outline);
              to.FillGeometry(shape, brush, null);
            }
          }
        }
        stroke(drawn) => {
          this.ink(brush, in drawn.paint, false);
          const pen = try penFor(all, drawn.line);
          const round = this.circle(drawn.outline);
          match (drawn.stretch) {
            some(matrix) => {
              const shape = try this.shape(all, drawn.outline);
              const before = try all.shapes.CreateTransformedGeometry(shape, through(inverse(matrix), Matrix({})));
              to.SetTransform(through(screen, matrix));
              to.DrawGeometry(before, brush, drawn.line.width, pen);
              to.SetTransform(through(screen, Matrix({})));
            }
            none => {
              match (round) {
                some(whole) => to.DrawEllipse(whole, brush, drawn.line.width, pen);
                none => {
                  const shape = try this.shape(all, drawn.outline);
                  to.DrawGeometry(shape, brush, drawn.line.width, pen);
                }
              }
            }
          }
        }
        clip(outline) => {
          const shape = try this.shape(all, outline);
          win.win_canvas_clip(to, shape);
        }
        unclip => to.PopLayer();
        text(drawn) => {
          const face = try faceFor(all, in drawn.font, in family);
          this.ink(brush, in drawn.paint, true);
          to.SetTransform(through(screen, drawn.matrix));
          const line = try lineOf(all, in drawn.text, face);
          to.DrawTextLayout(win.win_d2d_point({ x: drawn.x, y: drawn.y - face.ascent }), line, brush, 4);   // with an emoji's colors
          to.SetTransform(through(screen, Matrix({})));
        }
        image(drawn) => {
          try this.image(all, to, brush, in drawn, screen);
          to.SetTransform(through(screen, Matrix({})));
        }
      }
      index = index + 1;
    }
    let left = Array<Bitmap>();
    for (const one of this.bitmaps) {
      if (!one.used) continue;
      let kept = copy one;
      kept.used = false;
      left.push(move kept);
    }
    this.bitmaps = move left;
  }

  private function ink(inout this, in brush: win.ID2D1SolidColorBrush, in paint: Paint, words: boolean): void {
    const color = this.colorNow(in paint.color, words);
    brush.SetColor(win.win_d2d_color({ r: color.r, g: color.g, b: color.b, a: color.a * paint.opacity }));
  }

  private function colorNow(inout this, in color: Color, words: boolean): win.win_d2d_color {
    match (in color) {
      rgb(value) => return win.win_d2d_color({ r: math.toF32(value.red), g: math.toF32(value.green), b: math.toF32(value.blue), a: math.toF32(value.alpha) });
      adaptive(pair) => {
        const value = this.dark ? pair.dark : pair.light;
        return win.win_d2d_color({ r: math.toF32(value.red), g: math.toF32(value.green), b: math.toF32(value.blue), a: math.toF32(value.alpha) });
      }
      clear => return win.win_d2d_color({ r: 0, g: 0, b: 0, a: 0 });
      _ => {}
    }
    const look = inkLook(in color, words, this.dark);
    for (const one of this.inks) {
      if (one.look == look) return one.color;
    }
    let red: f32 = 0;
    let green: f32 = 0;
    let blue: f32 = 0;
    let alpha: f32 = 1;
    win.win_canvas_ink(this.window, this.view, look, out red, out green, out blue, out alpha);
    const found = win.win_d2d_color({ r: red, g: green, b: blue, a: alpha });
    this.inks.push(Ink({ look, color: found }));
    return found;
  }

  // The outline when it's one whole circle, which Direct2D draws much faster
  // than a path.
  private function circle(outline: Outline): Option<win.win_d2d_ellipse> {
    const count = outline.end - outline.start;
    if (count < 2 || count > 3) return Option.none;
    if (count == 3) {
      const closes = match (this.picture.parts[outline.start + 2]) {
        close => true;
        _ => false;
      };
      if (!closes) return Option.none;
    }
    match (this.picture.parts[outline.start + 1]) {
      arc(given) => {
        if (c.fabs(f64(given.sweep)) < turn - 0.00001) return Option.none;
        return Option.some(win.win_d2d_ellipse({ point: point(given.center), radiusX: given.radius, radiusY: given.radius }));
      }
      _ => return Option.none;
    }
  }

  private function shape(all: Tools, outline: Outline): win.ID2D1PathGeometry throws win.HRESULT {
    const made = try all.shapes.CreatePathGeometry();
    const sink = try made.Open();
    sink.SetFillMode(1);   // as the web fills: a part two outlines go around the same way is in it
    let open = false;
    let index = outline.start;
    while (index < outline.end) {
      match (this.picture.parts[index]) {
        move(to) => {
          if (open) sink.EndFigure(0);
          sink.BeginFigure(point(to), 0);
          open = true;
        }
        line(to) => sink.AddLine(point(to));
        curve(bend) => sink.AddBezier(win.win_d2d_bezier({ point1: point(bend.first), point2: point(bend.second), point3: point(bend.end) }));
        arc(given) => turnAlong(sink, given);
        close => {
          sink.EndFigure(1);
          open = false;
        }
      }
      index = index + 1;
    }
    if (open) sink.EndFigure(0);
    try sink.Close();
    return made;
  }

  private function image(inout this, all: Tools, in to: win.ID2D1DeviceContext, in brush: win.ID2D1SolidColorBrush, in drawn: DrawnImage, screen: Matrix): void throws win.HRESULT {
    match (in drawn.source) {
      file(path) => {
        const at = this.bitmap(to, in path);
        const found = copy this.bitmaps[at];
        const size = drawn.size ?? Size({ width: found.width, height: found.height });
        match (in found.pixels) {
          some(pixels) => {
            to.SetTransform(through(screen, drawn.matrix));
            to.DrawBitmap(pixels, win.win_d2d_rect({ left: drawn.x, top: drawn.y, right: drawn.x + size.width, bottom: drawn.y + size.height }), drawn.paint.opacity, 3, null, null);   // smooth, also much smaller
          }
          none => {}
        }
        match (in found.drawing) {
          some(drawing) => {
            const place = Matrix({ a: size.width / found.width, d: size.height / found.height, x: drawn.x, y: drawn.y });
            to.SetTransform(through(screen, within(drawn.matrix, place)));
            win.win_canvas_draw(to, drawing, drawn.paint.opacity);
          }
          none => {}
        }
      }
      _ => {
        const own = iconText(in drawn.source);
        if (own == "") return;
        const side = grown(sizeOf(in drawn.font) * 8 / 7, all.grown);   // as an icon beside a text
        const face = try iconFace(all, side);
        const size = drawn.size ?? Size({ width: side, height: side });
        this.ink(brush, in drawn.paint, true);
        const place = Matrix({ a: size.width / side, d: size.height / side, x: drawn.x, y: drawn.y });
        to.SetTransform(through(screen, within(drawn.matrix, place)));
        const line = try lineOf(all, in own, face);
        to.DrawTextLayout(win.win_d2d_point({ x: 0, y: 0 }), line, brush, 4);
      }
    }
  }

  // Where in `bitmaps` a file is.
  private function bitmap(inout this, in to: win.ID2D1DeviceContext, in path: String): usize {
    let index: usize = 0;
    while (index < this.bitmaps.length) {
      if (this.bitmaps[index].path == path) {
        this.bitmaps[index].used = true;
        return index;
      }
      index = index + 1;
    }
    let width: f32 = 1;
    let height: f32 = 1;
    const drawing = win.win_canvas_svg(to, path, out width, out height);
    if (drawing != null) {
      this.bitmaps.push(Bitmap({ path: copy path, pixels: Option.none, drawing: Option.some(drawing), width, height, used: true }));
      return index;
    }
    const read = win.win_canvas_image(to, path, out width, out height);
    const pixels = read == null ? Option<win.ID2D1Bitmap>.none : Option.some(read);
    this.bitmaps.push(Bitmap({ path: copy path, pixels, drawing: Option.none, width, height, used: true }));
    return index;
  }
}

const turn: f64 = 6.283185307179586;

function point(at: Position): win.win_d2d_point {
  return win.win_d2d_point({ x: at.x, y: at.y });
}

// Part of a circle, a sixth of a turn at most at once: of a longer one the ends
// don't say which way around it goes.
function turnAlong(in sink: win.ID2D1GeometrySink, arc: PathArc): void {
  const pieces = i32(c.ceil(c.fabs(f64(arc.sweep))));
  let index = 1;
  while (index <= pieces) {
    const angle = f64(arc.from) + f64(arc.sweep) * f64(index) / f64(pieces);
    const end = win.win_d2d_point({ x: arc.center.x + arc.radius * math.toF32(c.cos(angle)), y: arc.center.y + arc.radius * math.toF32(c.sin(angle)) });
    sink.AddArc(win.win_d2d_arc({ point: end, width: arc.radius, height: arc.radius, rotationAngle: 0, sweepDirection: arc.sweep > 0 ? 1 : 0, arcSize: 0 }));
    index = index + 1;
  }
}

// What's in `inner` seen through `outer`.
function within(outer: Matrix, inner: Matrix): Matrix {
  return Matrix({
    a: outer.a * inner.a + outer.c * inner.b,
    b: outer.b * inner.a + outer.d * inner.b,
    c: outer.a * inner.c + outer.c * inner.d,
    d: outer.b * inner.c + outer.d * inner.d,
    x: outer.a * inner.x + outer.c * inner.y + outer.x,
    y: outer.b * inner.x + outer.d * inner.y + outer.y,
  });
}

function through(outer: Matrix, inner: Matrix): win.win_d2d_matrix {
  const all = within(outer, inner);
  return win.win_d2d_matrix({ m11: all.a, m12: all.b, m21: all.c, m22: all.d, dx: all.x, dy: all.y });
}

// Of one that takes up room: canvas.zs leaves out what has none.
function inverse(matrix: Matrix): Matrix {
  const room = matrix.a * matrix.d - matrix.b * matrix.c;
  const a = matrix.d / room;
  const b = 0 - matrix.b / room;
  const across = 0 - matrix.c / room;
  const d = matrix.a / room;
  return Matrix({ a, b, c: across, d, x: 0 - (a * matrix.x + across * matrix.y), y: 0 - (b * matrix.x + d * matrix.y) });
}

// How a font's faces make families, in DirectWrite's numbers: "Segoe UI Variable"
// has every weight and size, "Segoe UI Variable Display" only its own.
const models: i32[2] = [0, 1];

// None: Direct2D or DirectWrite can't be loaded.
function tools(): Option<Tools> {
  if (root.state() == OnceState.initialized) return Option.some(root.get());
  const shapes = win.win_canvas_shapes();
  const letters = win.win_canvas_letters();
  if (shapes == null || letters == null) return Option.none;
  let fonts = match (attempt ownFonts(letters)) {
    success(found) => found;
    failure(status) => Array<win.IDWriteFontCollection>();
  };
  for (const model of models) {
    let installed: win.IDWriteFontCollection | null = null;
    letters.GetSystemFontCollection(false, model, out installed);
    if (installed != null) fonts.push(installed);
  }
  const made = new Tools({ shapes, letters, fonts, grown: win.win_canvas_grown(), faces: Array<Face>(), pens: Array<Pen>(), device: Option.none, devices: 0, life: Option.none });
  let kept = made;
  kept.life = Option.some(root.initialize(move made));
  return Option.some(root.get());
}

function ownFonts(in letters: win.IDWriteFactory6): Array<win.IDWriteFontCollection> throws win.HRESULT {
  let found = Array<win.IDWriteFontCollection>();
  let index: i32 = 0;
  let path = String.from(win.win_canvas_font(0));
  if (path == "") return found;
  const all = try letters.CreateFontSetBuilder();
  while (path != "") {
    const file = try letters.CreateFontFileReference(path, null);
    try all.AddFontFile(file);
    index = index + 1;
    path = String.from(win.win_canvas_font(index));
  }
  const set = try all.CreateFontSet();
  for (const model of models) {
    found.push(try letters.CreateFontCollectionFromFontSet(set, model));
  }
  return found;
}

function penFor(all: Tools, line: CanvasLine): win.ID2D1StrokeStyle throws win.HRESULT {
  const cap = match (line.cap) {   // Direct2D's own numbers
    butt => 0;
    square => 1;
    round => 2;
  };
  const join = match (line.join) {
    bevel => 1;
    round => 2;
    miter => 3;   // or a bevel, past the limit
  };
  const kind = cap * 4 + join;
  let own = all;
  for (const pen of own.pens) {
    if (pen.kind == kind) return pen.style;
  }
  const style = try own.shapes.CreateStrokeStyle(win.win_d2d_stroke({ startCap: cap, endCap: cap, dashCap: cap, lineJoin: join, miterLimit: 10, dashStyle: 0, dashOffset: 0 }), null, 0);
  own.pens.push(Pen({ kind, style }));
  return style;
}

function sizeOf(in font: Font): f32 {
  return match (in font) {
    text(style) => textSize(style);
    system(face) => face.size;
    monospaced(face) => face.size;
    custom(face) => face.size;
  };
}

// `family` is the app's own, for text without one; "" for Windows'.
function faceFor(all: Tools, in font: Font, in family: String): Face throws win.HRESULT {
  const size = sizeOf(in font);
  let wanted = Array<Wanted>();
  let weight: f32 = 400;
  match (in font) {
    text(style) => {
      weight = match (style) {
        body => 400;
        callout => 400;
        caption => 400;
        _ => 600;
      };
      if (family != "") wanted.push(Wanted({ family: copy family, weight }));
    }
    system(face) => {
      weight = weightOf(face.weight);
      if (family != "") wanted.push(Wanted({ family: copy family, weight }));
    }
    monospaced(face) => {
      weight = weightOf(face.weight);
      wanted.push(Wanted({ family: "Cascadia Mono", weight }));
      wanted.push(Wanted({ family: "Consolas", weight }));
    }
    custom(face) => {
      wanted.push(Wanted({ family: copy face.family, weight }));
      match (weightInName(in face.family)) {
        some(named) => wanted.push(move named);
        none => {}
      }
    }
  }
  wanted.push(Wanted({ family: "Segoe UI Variable", weight }));
  wanted.push(Wanted({ family: "Segoe UI", weight }));   // Windows 10's
  return try face(all, in wanted, grown(size, all.grown));
}

// "Segoe UI Semibold" is Segoe UI at 600: DirectWrite knows it only so.
function weightInName(in family: String): Option<Wanted> {
  const names = Array<String>(" Thin", " ExtraLight", " Light", " Semilight", " SemiLight", " Medium", " Semibold", " SemiBold", " Bold", " ExtraBold", " Black");
  const weights = Array<f32>(100, 200, 300, 350, 350, 500, 600, 600, 700, 800, 900);
  let index: usize = 0;
  while (index < names.length) {
    const name = copy names[index];
    if (family.endsWith(name)) return Option.some(Wanted({ family: family.copyBytes(0, family.byteLength - name.byteLength), weight: weights[index] }));
    index = index + 1;
  }
  return Option.none;
}

// As WinUI grows a text by the PC's own text size: a small one more than a
// large one.
function grown(size: f32, scale: f32): f32 {
  const more = c.fmax(18 - 2.718281828459045 * c.log(f64(size)), 0);
  return size + math.toF32(more) * (scale - 1);
}

// A character of it is a square as large as the font.
function iconFace(all: Tools, side: f32): Face throws win.HRESULT {
  const wanted = Array<Wanted>(Wanted({ family: "Segoe Fluent Icons", weight: 400 }), Wanted({ family: "Segoe MDL2 Assets", weight: 400 }));
  return try face(all, in wanted, side);
}

function weightOf(weight: FontWeight): f32 {
  return match (weight) {
    regular => 400;
    medium => 500;
    semibold => 600;
    bold => 700;
  };
}

function has(in fonts: win.IDWriteFontCollection, in family: String): boolean {
  let index: u32 = 0;
  let exists = false;
  fonts.FindFamilyName(family, out index, out exists);
  return exists;
}

// The first of `wanted` the app or the PC has.
function face(all: Tools, in wanted: Array<Wanted>, size: f32): Face throws win.HRESULT {
  const name = `${wanted[0].family} ${f64(wanted[0].weight)} ${f64(size)}`;
  let own = all;
  for (const each of own.faces) {
    if (each.name == name) return copy each;
  }
  const format = try formatFor(all, in wanted, size);
  try format.SetAutomaticFontAxes(1);   // the design for its size, as WinUI
  try format.SetWordWrapping(1);   // never
  const sample = try own.letters.CreateTextLayout(" ", 1, format, 0, 0);
  let line: win.DWRITE_LINE_METRICS;
  let lines: u32 = 0;
  sample.GetLineMetrics(out line, 1, out lines);
  // Or a line with another font's characters in it would have its baseline elsewhere.
  try format.SetLineSpacing(1, line.height, line.baseline);
  const made = Face({ name, format, ascent: line.baseline, descent: line.height - line.baseline });
  own.faces.push(copy made);
  return made;
}

function formatFor(all: Tools, in wanted: Array<Wanted>, size: f32): win.IDWriteTextFormat3 throws win.HRESULT {
  for (const one of wanted) {
    const axis = win.win_font_axis({ tag: 0x74686777, value: one.weight });   // "wght"
    for (const fonts of all.fonts) {
      if (has(fonts, in one.family)) return try all.letters.CreateTextFormat(one.family, fonts, in axis, 1, size, "");
    }
  }
  const plain = win.win_font_axis({ tag: 0x74686777, value: 400 });
  return try all.letters.CreateTextFormat("Segoe UI", null, in plain, 1, size, "");
}

function lineOf(all: Tools, in text: String, in face: Face): win.IDWriteTextLayout throws win.HRESULT {
  return try all.letters.CreateTextLayout(text, u32(text.byteToUtf16(text.byteLength)), face.format, 0, 0);
}

export function measureLine(in text: String, in font: Font, in family: String): TextMetrics {
  match (tools()) {
    some(all) => {
      match (attempt measured(all, in text, in font, in family)) {
        success(found) => return found;
        failure(status) => {}
      }
    }
    none => {}
  }
  return TextMetrics({ width: 0, fontBoundingBoxAscent: 0, fontBoundingBoxDescent: 0 });
}

function measured(all: Tools, in text: String, in font: Font, in family: String): TextMetrics throws win.HRESULT {
  const face = try faceFor(all, in font, in family);
  const line = try lineOf(all, in text, face);
  const about = try line.GetMetrics();
  return TextMetrics({ width: about.widthIncludingTrailingWhitespace, fontBoundingBoxAscent: face.ascent, fontBoundingBoxDescent: face.descent });
}
