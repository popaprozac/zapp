// A Canvas on macOS: a view that draws its picture with Core Graphics whenever
// AppKit asks, in the colors light or dark mode has then. MacWindow keeps its
// CanvasFace, which has the picture and who hears the pointer.

import math from "std/math";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { CanvasStep, DrawnImage, DrawnText, Font, ImageSource, LineCap, LineJoin, Matrix, Outline, Paint, PathPart, CanvasPicture, PointerEvent, PointerMove, StrokedPath, TextMetrics } from "../host.zs";
import { nsColor } from "./color.zs";
import { inFamily, nsFont, symbolConfiguration } from "./font.zs";
import { iconName } from "./icons.zs";
import { nsImage } from "./image.zs";

@thread(main)
internal class CanvasFace {
  view: usize;       // its ViewId's index
  focuses: boolean;
  family: String;    // text's without one of its own; "" for the system's
  picture: CanvasPicture;
  images: LoadedImages;
  heard: Option<@thread(main) (how: PointerMove, event: PointerEvent) => void>;
  presses: boolean;   // and a press there is its own

  function tell(how: PointerMove, event: PointerEvent): void {
    const heard = this.heard;
    match (heard) {
      some(run) => run(how, event);
      none => {}
    }
  }
}

@thread(main)
struct LoadedImage {
  name: String;
  image: WebKit.NSImage | null;
  used: boolean;
}

// A picture's files and icons, each read once.
@thread(main)
internal class LoadedImages {
  private images: Array<LoadedImage>;

  constructor() {
    this.images = Array<LoadedImage>();
  }

  // A source's image, null for one that can't be read.
  function find(inout this, in source: ImageSource): WebKit.NSImage | null {
    const name = match (in source) {
      file(path) => `file ${path}`;
      icon(which) => `icon ${iconName(which)}`;
      symbol(own) => `icon ${own.apple}`;
    };
    let index: usize = 0;
    while (index < this.images.length) {
      if (this.images[index].name == name) {
        this.images[index].used = true;
        return this.images[index].image;
      }
      index = index + 1;
    }
    const image = nsImage(in source);
    this.images.push(LoadedImage({ name: name, image: image, used: true }));
    return image;
  }

  // Drops what the picture just drawn had no use for.
  function forget(inout this): void {
    let left = Array<LoadedImage>();
    for (const loaded of this.images) {
      if (loaded.used) left.push(LoadedImage({ name: copy loaded.name, image: loaded.image, used: false }));
    }
    this.images = move left;
  }
}

@thread(main)
internal class CanvasView extends WebKit.NSView {
  private link: Option<Weak<CanvasFace>>;

  constructor() {
    super.initWithFrame(WebKit.NSMakeRect(0, 0, 0, 0));
    this.link = Option.none;
    this.clipsToBounds = true;
  }

  function show(inout this, face: CanvasFace): void {
    this.link = Option.some(weak face);
  }

  override function isFlipped(): boolean as "isFlipped" {
    return true;
  }

  override function drawRect(dirty: WebKit.NSRect): void as "drawRect:" {
    const graphics = WebKit.NSGraphicsContext.currentContext;
    if (graphics == null) return;
    const context = graphics.CGContext;
    match (this.face()) {
      some(face) => if (context != null) drawPicture(context, face);
      none => {}
    }
  }

  // One that hears a press keeps it, as a button does.
  override function mouseDownCanMoveWindow(): boolean as "mouseDownCanMoveWindow" {
    return !this.presses();
  }

  override function acceptsFirstResponder(): boolean as "acceptsFirstResponder" {
    match (this.face()) {
      some(face) => return face.focuses;
      none => return false;
    }
  }

  override function mouseDown(in event: WebKit.NSEvent): void as "mouseDown:" {
    if (!this.presses()) super.mouseDown(event);
    else this.tell(PointerMove.down, event, 0, true);
  }

  override function mouseDragged(in event: WebKit.NSEvent): void as "mouseDragged:" {
    this.tell(PointerMove.move, event, 0, true);
    if (!this.presses()) super.mouseDragged(event);
  }

  override function mouseUp(in event: WebKit.NSEvent): void as "mouseUp:" {
    if (!this.presses()) super.mouseUp(event);
    else this.tell(PointerMove.up, event, 0, false);
  }

  // Its own menu, or one around it, opens in place of this.
  override function rightMouseDown(in event: WebKit.NSEvent): void as "rightMouseDown:" {
    if (!this.presses() || this.menu != null) super.rightMouseDown(event);
    else this.tell(PointerMove.down, event, 2, true);
  }

  override function rightMouseDragged(in event: WebKit.NSEvent): void as "rightMouseDragged:" {
    this.tell(PointerMove.move, event, 2, true);
    if (!this.presses() || this.menu != null) super.rightMouseDragged(event);
  }

  override function rightMouseUp(in event: WebKit.NSEvent): void as "rightMouseUp:" {
    if (!this.presses() || this.menu != null) super.rightMouseUp(event);
    else this.tell(PointerMove.up, event, 2, false);
  }

  override function otherMouseDown(in event: WebKit.NSEvent): void as "otherMouseDown:" {
    if (!this.presses() || event.buttonNumber != 2) super.otherMouseDown(event);
    else this.tell(PointerMove.down, event, 1, true);
  }

  override function otherMouseDragged(in event: WebKit.NSEvent): void as "otherMouseDragged:" {
    this.tell(PointerMove.move, event, 1, true);
    if (!this.presses() || event.buttonNumber != 2) super.otherMouseDragged(event);
  }

  override function otherMouseUp(in event: WebKit.NSEvent): void as "otherMouseUp:" {
    if (!this.presses() || event.buttonNumber != 2) super.otherMouseUp(event);
    else this.tell(PointerMove.up, event, 1, false);
  }

  // AppKit has no mouseMoved for the event that brought it here.
  override function mouseEntered(in event: WebKit.NSEvent): void as "mouseEntered:" {
    this.tell(PointerMove.move, event, 0, false);
  }

  override function mouseMoved(in event: WebKit.NSEvent): void as "mouseMoved:" {
    this.tell(PointerMove.move, event, 0, false);
  }

  override function mouseExited(in event: WebKit.NSEvent): void as "mouseExited:" {
    this.tell(PointerMove.leave, event, 0, false);
  }

  private function presses(): boolean {
    match (this.face()) {
      some(face) => return face.presses;
      none => return false;
    }
  }

  private function tell(how: PointerMove, in event: WebKit.NSEvent, button: u32, pressed: boolean): void {
    const at = this.convertPoint(event.locationInWindow, fromView: null);
    const held = event.modifierFlags;
    const told = PointerEvent({
      x: math.toF32(at.x),
      y: math.toF32(at.y),
      button: button,
      pressed: pressed,
      shift: (held & WebKit.NSEventModifierFlagShift) != 0,
      command: (held & WebKit.NSEventModifierFlagCommand) != 0,
      option: (held & WebKit.NSEventModifierFlagOption) != 0,
      control: (held & WebKit.NSEventModifierFlagControl) != 0,
    });
    match (this.face()) {
      some(face) => face.tell(how, told);
      none => {}
    }
  }

  private function face(): Option<CanvasFace> {
    match (in this.link) {
      some(link) => {
        match (attempt link.upgrade()) {
          success(face) => return Option.some(face);
          failure(error) => return Option.none;
        }
      }
      none => return Option.none;
    }
  }
}

@thread(main)
internal function makeCanvas(face: CanvasFace): CanvasView {
  let view = new CanvasView();
  view.show(face);
  view.accessibilityRole = WebKit.NSAccessibilityImageRole;
  view.accessibilityElement = false;   // until it has a label
  return view;
}

// Has `view` told of the pointer over its visible part while its app is active.
@thread(main)
internal function watchPointer(view: WebKit.NSView): void {
  const options = WebKit.NSTrackingMouseEnteredAndExited | WebKit.NSTrackingMouseMoved | WebKit.NSTrackingActiveInActiveApp | WebKit.NSTrackingInVisibleRect;
  view.addTrackingArea(WebKit.NSTrackingArea.alloc().initWithRect(WebKit.NSMakeRect(0, 0, 0, 0), options: options, owner: view, userInfo: null));
}

@thread(main)
internal function measureText(in text: String, in font: Font, in family: String): TextMetrics {
  const face = fontFor(in font, in family);
  const size = WebKit.NSString.stringWithString(copy text).sizeWithAttributes(WebKit.NSDictionary.dictionaryWithObject(face, forKey: WebKit.NSFontAttributeName));
  return TextMetrics({ width: math.toF32(size.width), fontBoundingBoxAscent: math.toF32(face.ascender), fontBoundingBoxDescent: math.toF32(0 - face.descender) });
}

// The font in the theme's family, unless it names its own.
@thread(main)
internal function fontFor(in font: Font, in family: String): WebKit.NSFont {
  const own = nsFont(in font);
  if (family == "") return own;
  match (in font) {
    text(style) => return inFamily(own, in family);
    system(face) => return inFamily(own, in family);
    _ => return own;
  }
}

@thread(main)
function drawPicture(context: WebKit.CGContextRef, face: CanvasFace): void {
  const family = copy face.family;
  let images = face.images;
  for (const step of face.picture.steps) {
    match (in step) {
      rect(filled) => {
        fillWith(context, in filled.paint);
        WebKit.CGContextFillRect(context, WebKit.CGRectMake(f64(filled.frame.x), f64(filled.frame.y), f64(filled.frame.width), f64(filled.frame.height)));
      }
      fill(filled) => {
        fillWith(context, in filled.paint);
        follow(context, face, filled.outline);
        WebKit.CGContextFillPath(context);
      }
      stroke(drawn) => strokePath(context, face, in drawn);
      clip(outline) => {
        WebKit.CGContextSaveGState(context);
        follow(context, face, outline);
        if (outline.start == outline.end) WebKit.CGContextClipToRect(context, WebKit.CGRectMake(0, 0, 0, 0));
        else WebKit.CGContextClip(context);
      }
      unclip => WebKit.CGContextRestoreGState(context);
      text(drawn) => drawText(context, in drawn, in family);
      image(drawn) => {
        const image = images.find(in drawn.source);
        if (image != null) drawImage(context, in drawn, image);
      }
    }
  }
  images.forget();
}

@thread(main)
function fillWith(context: WebKit.CGContextRef, in paint: Paint): void {
  WebKit.CGContextSetAlpha(context, f64(paint.opacity));
  nsColor(in paint.color).setFill();
}

@thread(main)
function follow(context: WebKit.CGContextRef, face: CanvasFace, outline: Outline): void {
  WebKit.CGContextBeginPath(context);
  let index = outline.start;
  while (index < outline.end) {
    match (face.picture.parts[index]) {
      move(to) => WebKit.CGContextMoveToPoint(context, f64(to.x), f64(to.y));
      line(to) => WebKit.CGContextAddLineToPoint(context, f64(to.x), f64(to.y));
      curve(bend) => WebKit.CGContextAddCurveToPoint(context, f64(bend.first.x), f64(bend.first.y), f64(bend.second.x), f64(bend.second.y), f64(bend.end.x), f64(bend.end.y));
      arc(given) => WebKit.CGContextAddArc(context, f64(given.center.x), f64(given.center.y), f64(given.radius), f64(given.from), f64(given.from) + f64(given.sweep), given.sweep < 0 ? 1 : 0);
      close => WebKit.CGContextClosePath(context);
    }
    index = index + 1;
  }
}

@thread(main)
function strokePath(context: WebKit.CGContextRef, face: CanvasFace, in drawn: StrokedPath): void {
  WebKit.CGContextSaveGState(context);
  WebKit.CGContextSetAlpha(context, f64(drawn.paint.opacity));
  nsColor(in drawn.paint.color).setStroke();
  WebKit.CGContextSetLineWidth(context, f64(drawn.line.width));
  WebKit.CGContextSetLineCap(context, match (drawn.line.cap) {
    butt => WebKit.kCGLineCapButt;
    round => WebKit.kCGLineCapRound;
    square => WebKit.kCGLineCapSquare;
  });
  WebKit.CGContextSetLineJoin(context, match (drawn.line.join) {
    miter => WebKit.kCGLineJoinMiter;
    round => WebKit.kCGLineJoinRound;
    bevel => WebKit.kCGLineJoinBevel;
  });
  follow(context, face, drawn.outline);
  match (drawn.stretch) {
    some(matrix) => through(context, matrix);
    none => {}
  }
  WebKit.CGContextStrokePath(context);
  WebKit.CGContextRestoreGState(context);
}

@thread(main)
function through(context: WebKit.CGContextRef, matrix: Matrix): void {
  WebKit.CGContextConcatCTM(context, WebKit.CGAffineTransformMake(f64(matrix.a), f64(matrix.b), f64(matrix.c), f64(matrix.d), f64(matrix.x), f64(matrix.y)));
}

// Without NSStringDrawingUsesLineFragmentOrigin, a text's place is its baseline's.
@thread(main)
function drawText(context: WebKit.CGContextRef, in drawn: DrawnText, in family: String): void {
  WebKit.CGContextSaveGState(context);
  WebKit.CGContextSetAlpha(context, f64(drawn.paint.opacity));
  through(context, drawn.matrix);
  const looks = WebKit.NSMutableDictionary.new();
  looks.setObject(fontFor(in drawn.font, in family), forKey: WebKit.NSFontAttributeName);
  looks.setObject(nsColor(in drawn.paint.color), forKey: WebKit.NSForegroundColorAttributeName);
  WebKit.NSString.stringWithString(copy drawn.text).drawWithRect(WebKit.NSMakeRect(f64(drawn.x), f64(drawn.y), 0, 0), options: 0, attributes: looks, context: null);
  WebKit.CGContextRestoreGState(context);
}

@thread(main)
function drawImage(context: WebKit.CGContextRef, in drawn: DrawnImage, image: WebKit.NSImage): void {
  const shown = match (in drawn.source) {
    file(path) => image;
    _ => iconWith(image, in drawn);
  };
  const own = shown.size;
  const size = match (drawn.size) {
    some(given) => WebKit.NSMakeSize(f64(given.width), f64(given.height));
    none => own;
  };
  WebKit.CGContextSaveGState(context);
  through(context, drawn.matrix);
  const place = WebKit.NSMakeRect(f64(drawn.x), f64(drawn.y), size.width, size.height);
  shown.drawInRect(place, fromRect: WebKit.NSMakeRect(0, 0, 0, 0), operation: WebKit.NSCompositingOperationSourceOver, fraction: f64(drawn.paint.opacity), respectFlipped: true, hints: null);
  WebKit.CGContextRestoreGState(context);
}

@thread(main)
function iconWith(image: WebKit.NSImage, in drawn: DrawnImage): WebKit.NSImage {
  const colored = WebKit.NSImageSymbolConfiguration.configurationWithPaletteColors(WebKit.NSArray.arrayWithObject(nsColor(in drawn.paint.color)));
  const look = symbolConfiguration(in drawn.font).configurationByApplyingConfiguration(colored);
  const made = image.imageWithSymbolConfiguration(look);
  return made == null ? image : made;
}
