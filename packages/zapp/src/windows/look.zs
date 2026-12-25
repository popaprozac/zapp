// How a text and a button look on Windows, as the WinUI <Style> win_style
// takes. A style names Windows' own fonts and colors, so what it draws
// follows light, dark and contrast themes by itself. Plain text, no Windows
// calls.

import math from "std/math";
import { ButtonKind, Color, Font, FontWeight, Rgb, SystemFont, TextStyle } from "../host.zs";

// `dark` picks an adaptive color's side: make the style again when it changes.
export function textXaml(in font: Font, in color: Color, dark: boolean): String {
  let base = "BodyTextBlockStyle";
  let setters = "";
  match (in font) {
    text(style) => base = styleName(style);
    system(face) => setters = faceSetters(face);
    monospaced(face) => setters = `${setter("FontFamily", "Cascadia Mono, Consolas")}${faceSetters(face)}`;
    custom(face) => setters = `${setter("FontFamily", escaped(in face.family))}${setter("FontSize", `${f64(face.size)}`)}`;
  }
  return style("TextBlock", base, `${setters}${setter("Foreground", brush(in color, dark))}`);
}

export function buttonXaml(kind: ButtonKind): String {
  match (kind) {
    standard => return style("Button", "DefaultButtonStyle", "");
    primary => {
      // The accent style leaves these to the default one, which a button
      // only gets once its window shows; without them it measures too small.
      return style("Button", "AccentButtonStyle", `${setter("Padding", "{StaticResource ButtonPadding}")}${setter("BorderThickness", "{ThemeResource ButtonBorderThemeThickness}")}`);
    }
    destructive => return style("Button", "DefaultButtonStyle", setter("Foreground", "{ThemeResource SystemFillColorCriticalBrush}"));
    plain => return style("Button", "DefaultButtonStyle", `${setter("Background", "Transparent")}${setter("BorderBrush", "Transparent")}`);
  }
}

export function fieldXaml(): String {
  return style("TextBox", "DefaultTextBoxStyle", "");
}

export function isAdaptive(in color: Color): boolean {
  match (in color) {
    adaptive(value) => return true;
    _ => return false;
  }
}

function style(target: String, base: String, setters: String): String {
  return `<Style xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" TargetType="${target}" BasedOn="{StaticResource ${base}}">${setters}</Style>`;
}

function setter(property: String, value: String): String {
  return `<Setter Property="${property}" Value="${value}"/>`;
}

// Windows 11's type ramp has no size between body and caption.
function styleName(style: TextStyle): String {
  match (style) {
    largeTitle => return "TitleLargeTextBlockStyle";
    title => return "TitleTextBlockStyle";
    subtitle => return "SubtitleTextBlockStyle";
    headline => return "BodyStrongTextBlockStyle";
    body => return "BodyTextBlockStyle";
    callout => return "BodyTextBlockStyle";
    caption => return "CaptionTextBlockStyle";
  }
}

function faceSetters(face: SystemFont): String {
  const weight = match (face.weight) {
    regular => "Normal";
    medium => "Medium";
    semibold => "SemiBold";
    bold => "Bold";
  };
  return `${setter("FontSize", `${f64(face.size)}`)}${setter("FontWeight", weight)}`;
}

function brush(in color: Color, dark: boolean): String {
  match (in color) {
    label => return theme("TextFillColorPrimaryBrush");
    secondaryLabel => return theme("TextFillColorSecondaryBrush");
    tertiaryLabel => return theme("TextFillColorTertiaryBrush");
    accent => return theme("AccentTextFillColorPrimaryBrush");
    onAccent => return theme("TextOnAccentFillColorPrimaryBrush");
    background => return theme("SolidBackgroundFillColorBaseBrush");
    surface => return theme("CardBackgroundFillColorDefaultBrush");
    selection => return theme("SubtleFillColorSecondaryBrush");
    separator => return theme("DividerStrokeColorDefaultBrush");
    fill => return theme("ControlFillColorDefaultBrush");
    danger => return theme("SystemFillColorCriticalBrush");
    success => return theme("SystemFillColorSuccessBrush");
    warning => return theme("SystemFillColorCautionBrush");
    link => return theme("AccentTextFillColorPrimaryBrush");
    clear => return "Transparent";
    rgb(value) => return hex(value);
    adaptive(pair) => return hex(dark ? pair.dark : pair.light);
  }
}

function theme(name: String): String {
  return `{ThemeResource ${name}}`;
}

// #AARRGGBB.
function hex(color: Rgb): String {
  return `#${hexByte(color.alpha)}${hexByte(color.red)}${hexByte(color.green)}${hexByte(color.blue)}`;
}

// A color's part from 0 to 1, as one from 0 to 255.
export function byteOf(part: f64): u32 {
  return part <= 0 ? 0 : part >= 1 ? 255 : u32(math.floor(part * 255 + 0.5));
}

function hexByte(part: f64): String {
  const digits = "0123456789ABCDEF";
  const whole = byteOf(part);
  const high = usize(whole / 16);
  const low = usize(whole % 16);
  return `${digits.copyBytes(high, high + 1)}${digits.copyBytes(low, low + 1)}`;
}

// A name the app gives, safe inside an attribute's quotes. A leading "{"
// would start a XAML expression, so "{}" goes before the text.
function escaped(in name: String): String {
  let text = "{}";
  let index: usize = 0;
  let start: usize = 0;
  while (index < name.byteLength) {
    const byte = name.byteAt(index);
    const entity = byte == 38 ? "&amp;" : byte == 60 ? "&lt;" : byte == 34 ? "&quot;" : "";
    if (entity != "") {
      text = `${text}${name.copyBytes(start, index)}${entity}`;
      start = index + 1;
    }
    index = index + 1;
  }
  return `${text}${name.copyBytes(start, name.byteLength)}`;
}
