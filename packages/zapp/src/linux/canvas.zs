// A Canvas on Linux: a GtkDrawingArea that draws its picture with cairo, and
// its texts with Pango in the fonts GTK gives a label.

import { Size } from "layout";
import c from "math.h";
import math from "std/math";
import { CanvasPicture, CanvasStep, Color, DrawnImage, DrawnText, Font, ImageSource, LineCap, LineJoin, Matrix, Outline, Paint, PathPart, StrokedPath, TextMetrics } from "../host.zs";
import names from "../shared/names.h";
import { appImage } from "./app.zs";
import { LinuxFace, LinuxView, desk, dress, tellNumber, viewAt } from "./desk.zs";
import gnome from "./gnome.h";
import { iconText } from "./icons.zs";
import { inkOf, rgbOf, textLook } from "./look.zs";
import { modifiersFrom } from "./menus.zs";

@thread(main)
struct Surface {
  name: String;
  pixels: Option<gnome.cairo_surface_t>;   // none for an image that can't be read
  width: f64;
  height: f64;
  used: boolean;
}

@thread(main)
export class CanvasView {
  private window: i32;
  private view: i32;
  private family: String;        // text's without one of its own; "" for the system's
  private picture: CanvasPicture;
  private dark: boolean;
  private surfaces: Array<Surface>;   // the picture's images, each read once

  constructor(window: i32, view: i32, in family: String, picture: CanvasPicture) {
    this.window = window;
    this.view = view;
    this.family = copy family;
    this.picture = move picture;
    this.dark = false;
    this.surfaces = Array<Surface>();
  }

  // For a view zapp_add made.
  static function create(window: i32, view: i32, in family: String): CanvasView {
    const made = new CanvasView(window, view, in family, CanvasPicture({ size: Size({ width: 0, height: 0 }), steps: Array<CanvasStep>(), parts: Array<PathPart>() }));
    const link = weak made;
    match (viewAt(window, view)) {
      some(own) => {
        gnome.gtk_drawing_area_set_draw_func(own.outer, move (self, cairo, width, height) => {
          const scale = f64(gnome.gtk_widget_get_scale_factor(self));
          match (attempt link.upgrade()) {
            success(canvas) => {
              let drawn = canvas;
              drawn.draw(cairo, scale);
            }
            failure(error) => {}
          }
        });
      }
      none => {}
    }
    return made;
  }

  function show(inout this, picture: CanvasPicture, dark: boolean): void {
    this.picture = move picture;
    this.again(dark);
  }

  function again(inout this, dark: boolean): void {
    this.dark = dark;
    match (viewAt(this.window, this.view)) {
      some(own) => gnome.gtk_widget_queue_draw(own.outer);
      none => {}
    }
  }

  function drop(): void {}   // GTK lets go of the view's

  private function draw(inout this, in cairo: gnome.cairo_t, scale: f64): void {
    let index: usize = 0;
    while (index < this.picture.steps.length) {
      const step = copy this.picture.steps[index];
      match (in step) {
        rect(filled) => {
          this.ink(cairo, in filled.paint, false);
          gnome.cairo_new_path(cairo);
          gnome.cairo_rectangle(cairo, f64(filled.frame.x), f64(filled.frame.y), f64(filled.frame.width), f64(filled.frame.height));
          gnome.cairo_fill(cairo);
        }
        fill(filled) => {
          this.ink(cairo, in filled.paint, false);
          this.follow(cairo, filled.outline);
          gnome.cairo_fill(cairo);
        }
        stroke(drawn) => this.stroke(cairo, in drawn);
        clip(outline) => {
          gnome.cairo_save(cairo);
          this.follow(cairo, outline);
          gnome.cairo_clip(cairo);
        }
        unclip => gnome.cairo_restore(cairo);
        text(drawn) => this.text(cairo, in drawn);
        image(drawn) => this.image(cairo, in drawn, scale);
      }
      index = index + 1;
    }
    let left = Array<Surface>();
    for (const one of this.surfaces) {
      if (!one.used) continue;
      let kept = copy one;
      kept.used = false;
      left.push(move kept);
    }
    this.surfaces = move left;
  }

  private function ink(in cairo: gnome.cairo_t, in paint: Paint, words: boolean): void {
    const color = colorNow(in paint.color, words, this.dark);
    gnome.cairo_set_source_rgba(cairo, f64(color.red), f64(color.green), f64(color.blue), f64(color.alpha) * f64(paint.opacity));
  }

  private function follow(in cairo: gnome.cairo_t, outline: Outline): void {
    gnome.cairo_new_path(cairo);
    let index = outline.start;
    while (index < outline.end) {
      match (this.picture.parts[index]) {
        move(to) => gnome.cairo_move_to(cairo, f64(to.x), f64(to.y));
        line(to) => gnome.cairo_line_to(cairo, f64(to.x), f64(to.y));
        curve(bend) => gnome.cairo_curve_to(cairo, f64(bend.first.x), f64(bend.first.y), f64(bend.second.x), f64(bend.second.y), f64(bend.end.x), f64(bend.end.y));
        arc(given) => {
          const from = f64(given.from);
          const to = from + f64(given.sweep);
          if (given.sweep < 0) gnome.cairo_arc_negative(cairo, f64(given.center.x), f64(given.center.y), f64(given.radius), from, to);
          else gnome.cairo_arc(cairo, f64(given.center.x), f64(given.center.y), f64(given.radius), from, to);
        }
        close => gnome.cairo_close_path(cairo);
      }
      index = index + 1;
    }
  }

  private function stroke(in cairo: gnome.cairo_t, in drawn: StrokedPath): void {
    gnome.cairo_save(cairo);
    this.ink(cairo, in drawn.paint, false);
    gnome.cairo_set_line_width(cairo, f64(drawn.line.width));
    gnome.cairo_set_line_cap(cairo, match (drawn.line.cap) {   // cairo's own numbers
      butt => 0;
      round => 1;
      square => 2;
    });
    gnome.cairo_set_line_join(cairo, match (drawn.line.join) {
      miter => 0;
      round => 1;
      bevel => 2;
    });
    this.follow(cairo, drawn.outline);
    match (drawn.stretch) {
      some(matrix) => through(cairo, matrix);
      none => {}
    }
    gnome.cairo_stroke(cairo);
    gnome.cairo_restore(cairo);
  }

  private function text(in cairo: gnome.cairo_t, in drawn: DrawnText): void {
    const family = copy this.family;
    const label = labelWith(in drawn.font, in family);
    const layout = gnome.gtk_widget_create_pango_layout(label, drawn.text);
    const line = gnome.pango_layout_get_line_readonly(layout, 0);
    if (line == null) return;
    gnome.cairo_save(cairo);
    through(cairo, drawn.matrix);
    this.ink(cairo, in drawn.paint, true);
    gnome.cairo_move_to(cairo, f64(drawn.x), f64(drawn.y));
    gnome.pango_cairo_show_layout_line(cairo, line);
    gnome.cairo_restore(cairo);
  }

  private function image(inout this, in cairo: gnome.cairo_t, in drawn: DrawnImage, scale: f64): void {
    const isFile = match (in drawn.source) {
      file(path) => true;
      _ => false;
    };
    let side: f64 = 0;
    let pixels: f64 = 0;
    if (!isFile) {
      const family = copy this.family;
      side = emOf(in drawn.font, in family) * 1.1;   // as an icon beside a text
      const largest = match (drawn.size) {
        some(size) => f64(size.width > size.height ? size.width : size.height);
        none => side;
      };
      pixels = c.ceil(largest * scale * grows(drawn.matrix));
    }
    const at = this.surface(in drawn.source, pixels);
    const surface = copy this.surfaces[at];
    let width = isFile ? surface.width : side;
    let height = isFile ? surface.height : side;
    match (drawn.size) {
      some(size) => {
        width = f64(size.width);
        height = f64(size.height);
      }
      none => {}
    }
    gnome.cairo_save(cairo);
    through(cairo, drawn.matrix);
    gnome.cairo_translate(cairo, f64(drawn.x), f64(drawn.y));
    gnome.cairo_scale(cairo, width / surface.width, height / surface.height);
    match (in surface.pixels) {
      some(pixels) => {
        if (isFile) {
          gnome.cairo_set_source_surface(cairo, pixels, 0, 0);
          gnome.cairo_paint_with_alpha(cairo, f64(drawn.paint.opacity));
        } else {
          this.ink(cairo, in drawn.paint, true);
          gnome.cairo_mask_surface(cairo, pixels, 0, 0);
        }
      }
      none => {}
    }
    gnome.cairo_restore(cairo);
  }

  // Where in `surfaces` an image is: a file at its own size, or an icon that
  // many pixels wide.
  private function surface(inout this, in source: ImageSource, pixels: f64): usize {
    const own = match (in source) {
      file(path) => copy path;
      _ => iconText(in source);
    };
    const name = `${pixels} ${own}`;
    let index: usize = 0;
    while (index < this.surfaces.length) {
      if (this.surfaces[index].name == name) {
        this.surfaces[index].used = true;
        return index;
      }
      index = index + 1;
    }
    if (pixels == 0) this.surfaces.push(surfaceOf(name, appImage(in own), 0));
    else this.surfaces.push(surfaceOf(name, iconAt(in own, i32(pixels)), pixels));
    return index;
  }
}

// The image drawn once, at its own size when `side` is 0.
@thread(main)
function surfaceOf(name: String, image: gnome.GObject | null, side: f64): Surface {
  if (image == null) return Surface({ name, pixels: Option.none, width: 1, height: 1, used: true });
  const width = side == 0 ? f64(gnome.gdk_paintable_get_intrinsic_width(image)) : side;
  const height = side == 0 ? f64(gnome.gdk_paintable_get_intrinsic_height(image)) : side;
  const shot = gnome.gtk_snapshot_new();
  gnome.gdk_paintable_snapshot(image, shot, width, height);
  const node = gnome.gtk_snapshot_to_node(shot);
  if (node == null) return Surface({ name, pixels: Option.none, width: 1, height: 1, used: true });
  const pixels = gnome.cairo_image_surface_create(0, i32(width), i32(height));   // CAIRO_FORMAT_ARGB32
  const cairo = gnome.cairo_create(pixels);
  gnome.gsk_render_node_draw(node, cairo);
  return Surface({ name, pixels: Option.some(pixels), width, height, used: true });
}

// What `iconText` gave, for a square that many pixels wide.
@thread(main)
function iconAt(in text: String, side: i32): gnome.GObject | null {
  const display = gnome.gdk_display_get_default();
  if (text == "" || display == null) return null;
  if (text.startsWith("/")) {
    const file = gnome.g_file_new_for_path(text);
    return gnome.gtk_icon_paintable_new_for_file(file, side, 1);
  }
  const theme = gnome.gtk_icon_theme_get_for_display(display);
  return gnome.gtk_icon_theme_lookup_icon(theme, text, null, side, 1, gnome.gtk_widget_get_default_direction(), 0);
}

@thread(main)
function through(in cairo: gnome.cairo_t, matrix: Matrix): void {
  gnome.cairo_transform_by(cairo, f64(matrix.a), f64(matrix.b), f64(matrix.c), f64(matrix.d), f64(matrix.x), f64(matrix.y));
}

// How much larger the matrix makes something, the way it does most.
function grows(matrix: Matrix): f64 {
  const along = c.sqrt(f64(matrix.a) * f64(matrix.a) + f64(matrix.b) * f64(matrix.b));
  const down = c.sqrt(f64(matrix.c) * f64(matrix.c) + f64(matrix.d) * f64(matrix.d));
  return along > down ? along : down;
}

// The desktop's colors are its stylesheets', so a widget with the color's class
// says what it is now.
@thread(main)
function colorNow(in color: Color, words: boolean, dark: boolean): gnome.GdkRGBA {
  const which = inkOf(in color, words);
  if (which < 0) {
    const own = rgbOf(in color, dark);
    return gnome.GdkRGBA({ red: math.toF32(own.red), green: math.toF32(own.green), blue: math.toF32(own.blue), alpha: math.toF32(own.alpha) });
  }
  let all = desk();
  const index = usize(which);
  while (all.inks.length <= index) {
    all.inks.push(Option.none);
  }
  match (all.inks[index]) {
    some(found) => return found;
    none => {}
  }
  const shown = gnome.gtk_label_new("");
  gnome.gtk_widget_add_css_class(shown, `zapp-ink-${which}`);
  let found;
  gnome.gtk_widget_get_color(shown, out found);
  all.inks[index] = Option.some(found);
  return found;
}

// A label GTK gives the font to: it isn't in any window.
@thread(main)
function labelWith(in font: Font, in family: String): gnome.GObject {
  const look = textLook(in font, Color.label, false, in family);
  let all = desk();
  for (const face of all.faces) {
    if (face.look == look) return face.label;
  }
  const label = gnome.gtk_label_new("");
  const classes = dress(label, Array<String>(), in look);
  all.faces.push(LinuxFace({ look, label }));
  return label;
}

@thread(main)
function emOf(in given: Font, in family: String): f64 {
  const label = labelWith(in given, in family);
  const context = gnome.gtk_widget_get_pango_context(label);
  const font = gnome.pango_context_get_font_description(context);
  return font == null ? 16 : f64(gnome.pango_font_description_get_size(font)) / 1024;   // GTK's are in pixels
}

@thread(main)
export function measureLine(in text: String, in font: Font, in family: String): TextMetrics {
  const label = labelWith(in font, in family);
  const layout = gnome.gtk_widget_create_pango_layout(label, text);
  let width: i32 = 0;
  let height: i32 = 0;
  gnome.pango_layout_get_size(layout, out width, out height);
  const context = gnome.gtk_widget_get_pango_context(label);
  const metrics = gnome.pango_context_get_metrics(context, null, null);
  return TextMetrics({
    width: f32(width) / 1024,
    fontBoundingBoxAscent: f32(gnome.pango_font_metrics_get_ascent(metrics)) / 1024,
    fontBoundingBoxDescent: f32(gnome.pango_font_metrics_get_descent(metrics)) / 1024,
  });
}

// The widget a canvas is. One with `keys` takes the keyboard when it's clicked.
@thread(main)
internal function canvasArea(keys: boolean): gnome.GObject {
  const made = gnome.gtk_drawing_area_new_with_role(gnome.GTK_ACCESSIBLE_ROLE_IMG);
  if (!keys) return made;
  gnome.gtk_widget_set_focusable(made, 1);
  const click = gnome.gtk_gesture_click_new();
  gnome.gtk_gesture_single_set_button(click, 0);
  gnome.gtk_gesture_click_on_pressed(click, move (self, times, x, y) => {
    const around = gnome.gtk_event_controller_get_widget(self);
    if (around != null) {
      const took = gnome.gtk_widget_grab_focus(around);
    }
  });
  gnome.gtk_widget_add_controller(made, move click);
  return made;
}

// Has a canvas tell ZAPP_HOVERED, with `presses` also of a button, which is
// then its own: nothing around it is pressed, chosen or dragged by one.
@thread(main)
internal function hearPointer(window: i32, view: i32, in area: gnome.GObject, presses: boolean): void {
  const over = gnome.gtk_event_controller_motion_new();
  gnome.gtk_event_controller_motion_on_enter(over, move (self, x, y) => hovered(window, view, self, names.ZAPP_POINTER_MOVE, x, y));
  gnome.gtk_event_controller_motion_on_motion(over, move (self, x, y) => hovered(window, view, self, names.ZAPP_POINTER_MOVE, x, y));
  gnome.gtk_event_controller_motion_on_leave(over, move (self) => hovered(window, view, self, names.ZAPP_POINTER_LEAVE, 0, 0));
  gnome.gtk_widget_add_controller(area, move over);
  if (!presses) return;
  const drag = gnome.gtk_gesture_drag_new();
  gnome.gtk_gesture_single_set_button(drag, 0);
  gnome.gtk_gesture_drag_on_drag_begin(drag, move (self, x, y) => {
    const button = i32(gnome.gtk_gesture_single_get_current_button(self));
    match (viewAt(window, view)) {
      some(found) => {
        let own = found;
        if (button > 3 || (button == 3 && own.menu)) {   // its menu opens in place of this
          gnome.gtk_gesture_set_state(self, gnome.GTK_EVENT_SEQUENCE_DENIED);
          return;
        }
        gnome.gtk_gesture_set_state(self, gnome.GTK_EVENT_SEQUENCE_CLAIMED);
        own.side = button;
        own.fromX = x;
        own.fromY = y;
        hovered(window, view, self, names.ZAPP_POINTER_DOWN, x, y);
      }
      none => {}
    }
  });
  gnome.gtk_gesture_drag_on_drag_end(drag, move (self, x, y) => {
    match (viewAt(window, view)) {
      some(own) => if (own.side != 0) hovered(window, view, self, names.ZAPP_POINTER_UP, own.fromX + x, own.fromY + y);
      none => {}
    }
  });
  gnome.gtk_widget_add_controller(area, move drag);
}

// `side` is the button that's down there, as GTK counts them from 1, or 0, and
// `goneX` and `goneY` are where the pointer was last: a leave doesn't say.
@thread(main)
function hovered(window: i32, view: i32, in from: gnome.GObject, step: i32, x: f64, y: f64): void {
  match (viewAt(window, view)) {
    some(found) => {
      let own = found;
      const state = gnome.gtk_event_controller_get_current_event_state(from);
      const button = own.side > 0 ? own.side : (state & gnome.GDK_BUTTON2_MASK) != 0 ? 2 : (state & gnome.GDK_BUTTON3_MASK) != 0 ? 3 : 1;
      if (step == names.ZAPP_POINTER_MOVE && x == own.goneX && y == own.goneY) return;   // it says so as it comes, and again
      if (step == names.ZAPP_POINTER_UP) own.side = 0;
      const down = own.side > 0 || (step == names.ZAPP_POINTER_MOVE && (state & (gnome.GDK_BUTTON1_MASK | gnome.GDK_BUTTON2_MASK | gnome.GDK_BUTTON3_MASK)) != 0);
      const leaves = step == names.ZAPP_POINTER_LEAVE;
      const right = leaves ? own.goneX : x;
      let all = desk();
      all.place = leaves ? own.goneY : y;
      own.goneX = leaves ? -1 : x;
      own.goneY = y;
      all.time = f64(step + (button - 1) * 4 + (down ? 16 : 0) + modifiersFrom(state) * 32);
      tellNumber(names.ZAPP_HOVERED, window, view, right);
    }
    none => {}
  }
}
