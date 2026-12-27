// How a text and a button look on Windows, as the WinUI <Style> zapp_style
// takes. A style names Windows' own fonts and colors, so what it draws
// follows light, dark and contrast themes by itself. Plain text, no Windows
// calls.

import { Box, ButtonKind, Color, ControlSize, Font, FontWeight, Rgb, Shadow, SystemFont, TextStyle } from "../host.zs";
import { byteOf } from "../shared/color.zs";

// `dark` picks an adaptive color's side: make the style again when it changes.
export function textLook(in font: Font, in color: Color, dark: boolean): String {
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

export function buttonLook(kind: ButtonKind, size: ControlSize): String {
  const sized = sizeSetters(size);
  match (kind) {
    standard => return style("Button", "DefaultButtonStyle", sized);
    primary => {
      // The accent style leaves these to the default one, which a button
      // only gets once its window shows; without them it measures too small.
      const padding = sized == "" ? setter("Padding", "{StaticResource ButtonPadding}") : "";
      return style("Button", "AccentButtonStyle", `${sized}${padding}${setter("BorderThickness", "{ThemeResource ButtonBorderThemeThickness}")}`);
    }
    destructive => return style("Button", "DefaultButtonStyle", `${sized}${setter("Foreground", "{ThemeResource SystemFillColorCriticalBrush}")}`);
    plain => return style("Button", "DefaultButtonStyle", `${sized}${setter("Background", "Transparent")}${setter("BorderBrush", "Transparent")}`);
  }
}

// Letters of Windows' icon font: U+E72B Back, U+E90C DockLeft, U+E90D DockRight.
export const backIcon: String = "";
export const sidebarIcon: String = "";
export const inspectorIcon: String = "";

// Windows 11's, then Windows 10's.
const iconFont: String = "Segoe Fluent Icons, Segoe MDL2 Assets";

// A button that shows one of those, or an icon of icons.zs's.
export function iconButtonLook(): String {
  return style("Button", "DefaultButtonStyle", `${setter("FontFamily", iconFont)}${setter("FontSize", "16")}${setter("Background", "Transparent")}${setter("BorderBrush", "Transparent")}`);
}

// An icon beside text in `font`, or `side` wide when that isn't 0. The icon
// font has one weight.
export function iconLook(in font: Font, in color: Color, dark: boolean, side: f32): String {
  const size = match (in font) {
    text(style) => textSize(style);
    system(face) => face.size;
    monospaced(face) => face.size;
    custom(face) => face.size;
  };
  // Windows draws a 16 pixel icon beside its 14 pixel text.
  const own = f64(size) * 8 / 7;
  const sized = side == 0 ? setter("FontSize", `${own}`) : `${setter("FontSize", `${f64(side)}`)}${setter("IsTextScaleFactorEnabled", "False")}`;
  return style("TextBlock", "BodyTextBlockStyle", `${setter("FontFamily", iconFont)}${sized}${setter("Foreground", brush(in color, dark))}`);
}

// The colors WinUI's button templates look up, in place of its own: a plain
// button's title, or another's background and what's on it.
export function buttonTint(kind: ButtonKind, in color: Color, dark: boolean): String {
  const tint = paint(in color, dark);
  const ink = onTint(in color, dark);
  match (kind) {
    plain => return dictionary(`${unboxed()}${states("ButtonForeground", in tint)}`);
    primary => return dictionary(`${states("AccentButtonBackground", in tint)}${states("AccentButtonForeground", in ink)}`);
    _ => return dictionary(`${states("ButtonBackground", in tint)}${states("ButtonForeground", in ink)}`);
  }
}

// A plain button's: no box when it's off either.
export function plainTint(): String {
  return dictionary(unboxed());
}

function unboxed(): String {
  return `<SolidColorBrush x:Key="ButtonBackgroundDisabled" Color="Transparent"/><SolidColorBrush x:Key="ButtonBorderBrushDisabled" Color="Transparent"/>`;
}

function dictionary(entries: String): String {
  return `<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">${entries}</ResourceDictionary>`;
}

// The brush for each state, fainter under the mouse and when pressed.
function states(name: String, in color: String): String {
  return `${solid(copy name, in color, "1")}${solid(`${name}PointerOver`, in color, "0.9")}${solid(`${name}Pressed`, in color, "0.8")}`;
}

function solid(name: String, in color: String, opacity: String): String {
  // Another resource's brush can't have an opacity of its own here.
  if (color.startsWith("{ThemeResource ")) return `<StaticResource x:Key="${name}" ResourceKey="${color.copyBytes(15, color.byteLength - 1)}"/>`;
  return `<SolidColorBrush x:Key="${name}" Color="${color}" Opacity="${opacity}"/>`;
}

// Black or white, whichever reads better on the tint.
export function onTint(in color: Color, dark: boolean): String {
  match (in color) {
    rgb(value) => return isLight(value) ? "#FF000000" : "#FFFFFFFF";
    adaptive(pair) => return isLight(dark ? pair.dark : pair.light) ? "#FF000000" : "#FFFFFFFF";
    accent => return theme("TextOnAccentFillColorPrimaryBrush");
    danger => return dark ? "#FF000000" : "#FFFFFFFF";
    success => return dark ? "#FF000000" : "#FFFFFFFF";
    warning => return dark ? "#FF000000" : "#FFFFFFFF";
    link => return theme("TextOnAccentFillColorPrimaryBrush");
    label => return dark ? "#FF000000" : "#FFFFFFFF";
    secondaryLabel => return dark ? "#FF000000" : "#FFFFFFFF";
    _ => return theme("TextFillColorPrimaryBrush");
  }
}

function isLight(color: Rgb): boolean {
  return color.red * 0.299 + color.green * 0.587 + color.blue * 0.114 > 0.6;
}

export function fieldLook(size: ControlSize): String {
  return controlLook("TextBox", size);
}

export function choiceLook(size: ControlSize): String {
  return controlLook("ComboBox", size);
}

export function checkboxLook(size: ControlSize): String {
  return controlLook("CheckBox", size);
}

function controlLook(control: String, size: ControlSize): String {
  const base = `Default${control}Style`;
  return style(control, base, sizeSetters(size));
}

// WinUI has one size of control, 32 high. The others keep its looks.
function sizeSetters(size: ControlSize): String {
  match (size) {
    small => return `${setter("FontSize", "12")}${setter("MinHeight", "24")}${setter("Padding", "8,2,8,3")}`;
    regular => return "";
    large => return `${setter("FontSize", "16")}${setter("MinHeight", "40")}${setter("Padding", "14,8,14,9")}`;
  }
}

// What a container paints: a Border's style, or "" when it paints nothing.
export function boxLook(in box: Box, dark: boolean): String {
  if (isClear(in box.background) && box.border.width <= 0 && shadowRise(box.shadow) == 0) return "";
  const shadow = shadowRise(box.shadow) == 0 ? "" : `<Setter Property="Shadow"><Setter.Value><ThemeShadow/></Setter.Value></Setter>`;
  const border = box.border.width <= 0 ? "" : `${setter("BorderThickness", `${f64(box.border.width)}`)}${setter("BorderBrush", paint(in box.border.color, dark))}`;
  return `<Style xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" TargetType="Border">${setter("Background", paint(in box.background, dark))}${setter("CornerRadius", `${f64(box.radius)}`)}${border}${shadow}</Style>`;
}

// How far above its shadow a box sits, in points.
export function shadowRise(shadow: Shadow): f32 {
  match (shadow) {
    none => return 0;
    small => return 8;
    medium => return 16;
    large => return 32;
  }
}

function isClear(in color: Color): boolean {
  match (in color) {
    clear => return true;
    _ => return false;
  }
}

// A color an area is filled with: the accent has another shade for text.
function paint(in color: Color, dark: boolean): String {
  match (in color) {
    accent => return theme("AccentFillColorDefaultBrush");
    _ => return brush(in color, dark);
  }
}

// A list's rows. WinUI's own are at least 40 points tall.
export function rowLook(height: f32): String {
  const tall = `${f64(height)}`;
  return `<Style xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" TargetType="ListViewItem" BasedOn="{StaticResource DefaultListViewItemStyle}">${setter("MinHeight", copy tall)}${setter("Height", tall)}${setter("HorizontalContentAlignment", "Stretch")}${setter("VerticalContentAlignment", "Stretch")}</Style>`;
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

// What those styles' sizes are.
function textSize(style: TextStyle): f32 {
  return match (style) {
    largeTitle => 40;
    title => 28;
    subtitle => 20;
    caption => 12;
    _ => 14;
  };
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
