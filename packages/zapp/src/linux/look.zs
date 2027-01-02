// How a text, a button and a box look on Linux, as zapp_style takes it:
// "<style classes>|<CSS declarations>". GNOME's own classes and named colors
// follow light, dark and the user's accent by themselves. Plain text, no GTK
// calls.

import { Insets } from "layout";
import { Accent, Box, ButtonKind, Color, ControlSize, Font, FontWeight, Rgb, Shadow, SystemFont, TextStyle, isClear, isLight } from "../host.zs";
import { byteOf } from "../shared/color.zs";

// `dark` picks an adaptive color's side: make the style again when it changes.
// `family` is the app's own, for text without one; "" for the desktop's.
export function textLook(in font: Font, in color: Color, dark: boolean, in family: String): String {
  let classes = "body";
  let css = "";
  match (in font) {
    text(style) => {
      classes = styleName(style);
      css = familyCss(in family);
    }
    system(face) => css = `${familyCss(in family)}${faceCss(face)}`;
    monospaced(face) => css = `font-family: monospace; ${faceCss(face)}`;
    custom(face) => css = `font-family: "${face.family}"; font-size: ${f64(face.size)}px; `;
  }
  return `${classes}|${css}color: ${brush(in color, dark)};`;
}

// A Canvas draws in the desktop's colors: each has a class, for shapes and for
// text, so canvas.zs can ask a widget what it is now.
export function inkRules(): String {
  let rules = "";
  const all = Array<Color>(Color.label, Color.secondaryLabel, Color.tertiaryLabel, Color.accent, Color.onAccent, Color.background, Color.surface, Color.selection, Color.separator, Color.fill, Color.danger, Color.success, Color.warning, Color.link, Color.clear);
  for (const color of all) {
    rules = `${rules}.zapp-ink-${inkOf(in color, false)}{color:${paint(in color, false)};}.zapp-ink-${inkOf(in color, true)}{color:${brush(in color, false)};}`;
  }
  return rules;
}

// The number of its class, or -1 for a color of the app's own.
export function inkOf(in color: Color, words: boolean): i32 {
  const which = match (in color) {
    label => 0;
    secondaryLabel => 2;
    tertiaryLabel => 4;
    accent => 6;
    onAccent => 8;
    background => 10;
    surface => 12;
    selection => 14;
    separator => 16;
    fill => 18;
    danger => 20;
    success => 22;
    warning => 24;
    link => 26;
    clear => 28;
    rgb(value) => -1;
    adaptive(pair) => -1;
  };
  return which >= 0 && words ? which + 1 : which;
}

// An app's own color as the system is, light or dark.
export function rgbOf(in color: Color, dark: boolean): Rgb {
  match (in color) {
    rgb(value) => return value;
    adaptive(pair) => return dark ? pair.dark : pair.light;
    _ => return Rgb({ red: 0, green: 0, blue: 0, alpha: 0 });
  }
}

export function buttonLook(kind: ButtonKind, size: ControlSize): String {
  const name = match (kind) {
    standard => "";
    primary => "suggested-action";
    destructive => "destructive-action";
    plain => "flat";
  };
  return `${name}|${sizeCss(size)}`;
}

// libadwaita's .card.
export const cardCorner: f32 = 12;

// GTK's table has a header of its own.
export const headerHeight: f32 = 0;

// Names in GNOME's icon theme, but for the last two, which views.zs draws.
export const backIcon: String = "go-previous-symbolic";
export const sidebarIcon: String = "sidebar";
export const inspectorIcon: String = "inspector";

// A button that shows one of those, or an icon of icons.zs's.
export function iconButtonLook(): String {
  return "flat image-button|";
}

// An icon beside text in `font`, or `side` wide when that isn't 0. GNOME's
// have one weight.
export function iconLook(in font: Font, in color: Color, dark: boolean, side: f32): String {
  const size = side == 0 ? "1.1em" : `${f64(side)}px`;   // 16 pixels beside GNOME's own text
  return `${textLook(in font, in color, dark, "")} -gtk-icon-size: ${size};`;
}

// GNOME's buttons mark hover and press over whatever color they have.
export function buttonTint(kind: ButtonKind, in color: Color, dark: boolean): String {
  const tint = paint(in color, dark);
  match (kind) {
    plain => return `color: ${tint};`;
    _ => return `background-color: ${tint}; color: ${onTint(in color, dark)};`;
  }
}

// A divider's while the pointer is on it or the user drags it: desk.zs draws
// its line in this color then. Not the text color, which libadwaita makes the
// line at rest from.
export function dividerLook(in color: Color, dark: boolean): String {
  return `zapp-lit|--zapp-light: ${paint(in color, dark)};`;
}

// App.theme's accent, for libadwaita's own controls: a rule by itself. The
// shade for text and focus rings is worked out as libadwaita does its own.
export function accentLook(in accent: Accent, dark: boolean): String {
  const color = rgba(dark ? accent.color.dark : accent.color.light);
  const on = rgba(dark ? accent.on.dark : accent.on.light);
  return `:root{--accent-bg-color:${color};--accent-fg-color:${on};--accent-color:oklab(from ${color} var(--standalone-color-oklab));}`;
}

export function plainTint(): String {
  return "";
}

function onTint(in color: Color, dark: boolean): String {
  match (in color) {
    rgb(value) => return isLight(value) ? "black" : "white";
    adaptive(pair) => return isLight(dark ? pair.dark : pair.light) ? "black" : "white";
    accent => return "@accent_fg_color";
    danger => return "@error_fg_color";
    success => return "@success_fg_color";
    warning => return "@warning_fg_color";
    label => return "@window_bg_color";
    secondaryLabel => return "@window_bg_color";
    _ => return "@window_fg_color";
  }
}

export function fieldLook(size: ControlSize, password: boolean): String {
  return `|${sizeCss(size)}`;
}

// A field with nothing of GNOME's around its text: desk.zs has the rule.
export function bareLook(in inside: Insets, in color: Color, dark: boolean, in family: String, password: boolean): String {
  return `zapp-bare|${familyCss(in family)}color: ${brush(in color, dark)}; --zapp-inside: ${f64(inside.top)}px ${f64(inside.right)}px ${f64(inside.bottom)}px ${f64(inside.left)}px;`;
}

// Nor around a text area's scroller, which has the frame there.
export function bareTint(in color: Color, dark: boolean): String {
  return "zapp-bare|";
}

export function choiceLook(size: ControlSize): String {
  return `|${sizeCss(size)}`;
}

export function checkboxLook(size: ControlSize): String {
  return `|${sizeCss(size)}`;
}

function sizeCss(size: ControlSize): String {
  match (size) {
    small => return "font-size: 12px; min-height: 20px; padding: 2px 8px;";
    regular => return "";
    large => return "font-size: 16px; min-height: 32px; padding: 6px 16px;";
  }
}

// What a container paints, or "" when it paints nothing.
export function boxLook(in box: Box, dark: boolean): String {
  if (isClear(in box.background) && box.border.width <= 0 && shadowRise(box.shadow) == 0) return "";
  const shadow = match (box.shadow) {
    none => "";
    small => " box-shadow: 0 1px 3px rgba(0,0,0,0.18);";
    medium => " box-shadow: 0 2px 10px rgba(0,0,0,0.22);";
    large => " box-shadow: 0 8px 28px rgba(0,0,0,0.30);";
  };
  const border = box.border.width <= 0 ? "" : ` border: ${f64(box.border.width)}px solid ${paint(in box.border.color, dark)};`;
  return `background-color: ${paint(in box.background, dark)}; border-radius: ${f64(box.radius)}px;${border}${shadow}`;
}

// Only whether it has a shadow: boxLook's CSS draws it.
export function shadowRise(shadow: Shadow): f32 {
  match (shadow) {
    none => return 0;
    _ => return 1;
  }
}

// A color an area is filled with: the accent has another shade for text.
function paint(in color: Color, dark: boolean): String {
  match (in color) {
    accent => return "@accent_bg_color";
    danger => return "@error_bg_color";
    success => return "@success_bg_color";
    warning => return "@warning_bg_color";
    _ => return brush(in color, dark);
  }
}

// A list's rows are as high as Zapp asks; views.zs reads the number.
export function rowLook(height: f32): String {
  return `${f64(height)}`;
}

function styleName(style: TextStyle): String {
  match (style) {
    largeTitle => return "title-1";
    title => return "title-2";
    subtitle => return "title-4";
    headline => return "heading";
    body => return "body";
    callout => return "body";
    caption => return "caption";
  }
}

function familyCss(in family: String): String {
  return family == "" ? "" : `font-family: "${family}"; `;
}

function faceCss(face: SystemFont): String {
  const weight = match (face.weight) {
    regular => "400";
    medium => "500";
    semibold => "600";
    bold => "700";
  };
  return `font-size: ${f64(face.size)}px; font-weight: ${weight}; `;
}

function brush(in color: Color, dark: boolean): String {
  match (in color) {
    label => return "@window_fg_color";
    secondaryLabel => return "alpha(@window_fg_color,0.65)";
    tertiaryLabel => return "alpha(@window_fg_color,0.4)";
    accent => return "@accent_color";
    onAccent => return "@accent_fg_color";
    background => return "@window_bg_color";
    surface => return "@card_bg_color";
    selection => return "alpha(@window_fg_color,0.08)";
    separator => return "alpha(@window_fg_color,0.15)";
    fill => return "alpha(@window_fg_color,0.10)";
    danger => return "@error_color";
    success => return "@success_color";
    warning => return "@warning_color";
    link => return "@accent_color";
    clear => return "transparent";
    rgb(value) => return rgba(value);
    adaptive(pair) => return rgba(dark ? pair.dark : pair.light);
  }
}

function rgba(color: Rgb): String {
  return `rgba(${byteOf(color.red)},${byteOf(color.green)},${byteOf(color.blue)},${f64(color.alpha)})`;
}
