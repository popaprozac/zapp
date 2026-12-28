// The looks the Themes topic offers. Each color has a light and a dark side;
// what a theme leaves unset stays the platform's. The page gets the same colors
// from pageTheme.
@thread(main);

import { Adaptive, Color, Controls, Rgb, Theme, cornerRadius } from "zapp";
import { state } from "./state.zs";

export function themeNames(): Array<String> {
  return Array<String>("Platform", "Violet", "Amber", "Custom");
}

// A name's place in themeNames().
export function themeAt(name: String): usize {
  if (name == "Violet") return 1;
  if (name == "Amber") return 2;
  if (name == "Custom") return 3;
  return 0;
}

export function pickedTheme(): Theme {
  const { themed } = state.get();
  let picked = colors();
  picked.controls = themed.get() ? Controls.themed : Controls.platform;
  return picked;
}

function colors(): Theme {
  const { theme, accent } = state.get();
  if (theme.get() == "Violet") return violet();
  if (theme.get() == "Amber") return amber();
  if (theme.get() == "Custom") return tinted(accent.get());
  return Theme({});
}

// The picked theme as CSS that sets web/style.css's variables; "" for the
// platform's look, which leaves the page its own. Like the native half, it
// gives way when the user asked the system for more contrast.
export function pageTheme(): String {
  const { theme } = state.get();
  if (theme.get() == "Platform") return "";
  const own = pickedTheme();
  const card = css(own.surface);
  return `@media (prefers-contrast: no-preference) { :root {
    --accent: ${css(own.link)}; --fill: ${css(own.accent)}; --on-fill: ${ink(own.accent)};
    --text: ${css(own.label)}; --muted: ${css(own.secondaryLabel)};
    --page: ${css(own.background)}; --card: ${card}; --border: ${css(own.separator)};
    --button: light-dark(${card}, ${css(own.fill)}); --field: light-dark(${card}, ${css(own.background)});
    --corner: ${f64(cornerRadius())}px;
  } }`;
}

function violet(): Theme {
  return Theme({
    accent: pair(rgb(110, 87, 242), rgb(139, 120, 255)),
    onAccent: Color.rgb(rgb(255, 255, 255)),
    background: pair(rgb(246, 244, 255), rgb(22, 19, 38)),
    surface: pair(rgb(255, 255, 255), rgb(33, 29, 54)),
    separator: pair(rgb(224, 219, 246), rgb(62, 55, 96)),
    fill: pair(rgb(233, 228, 255), rgb(52, 45, 86)),
    label: pair(rgb(29, 24, 54), rgb(241, 239, 252)),
    secondaryLabel: pair(rgb(101, 94, 133), rgb(173, 166, 206)),
    link: pair(rgb(92, 69, 224), rgb(167, 152, 255)),
    cornerRadius: 16,
  });
}

// Without an onAccent: Zapp picks black, which reads better on it.
function amber(): Theme {
  return Theme({
    accent: pair(rgb(245, 166, 35), rgb(255, 184, 77)),
    background: pair(rgb(250, 246, 236), rgb(28, 24, 16)),
    surface: pair(rgb(255, 253, 247), rgb(41, 35, 24)),
    separator: pair(rgb(232, 222, 199), rgb(72, 62, 42)),
    fill: pair(rgb(250, 233, 196), rgb(74, 58, 26)),
    label: pair(rgb(45, 36, 16), rgb(250, 243, 228)),
    secondaryLabel: pair(rgb(115, 99, 66), rgb(196, 180, 146)),
    link: pair(rgb(150, 92, 0), rgb(255, 196, 107)),
    cornerRadius: 4,
  });
}

// A whole theme from one color: it tints the backgrounds, and the text is a
// shade of it dark or light enough to read. The corner is the platform's.
function tinted(accent: Rgb): Theme {
  const white = rgb(255, 255, 255);
  const black = rgb(12, 12, 14);
  return Theme({
    accent: Color.rgb(accent),
    background: pair(mix(accent, white, 0.94), mix(accent, black, 0.9)),
    surface: pair(white, mix(accent, black, 0.82)),
    separator: pair(mix(accent, white, 0.8), mix(accent, black, 0.66)),
    fill: pair(mix(accent, white, 0.86), mix(accent, black, 0.7)),
    label: pair(mix(accent, black, 0.85), mix(accent, white, 0.92)),
    secondaryLabel: pair(mix(accent, rgb(90, 90, 96), 0.8), mix(accent, rgb(180, 180, 188), 0.8)),
    link: pair(mix(accent, black, 0.45), mix(accent, white, 0.45)),
  });
}

// `color` with `amount` of `other` in it.
function mix(color: Rgb, other: Rgb, amount: f64): Rgb {
  return Rgb({
    red: color.red + (other.red - color.red) * amount,
    green: color.green + (other.green - color.green) * amount,
    blue: color.blue + (other.blue - color.blue) * amount,
  });
}

function pair(light: Rgb, dark: Rgb): Color {
  return Color.adaptive(Adaptive({ light: light, dark: dark }));
}

function rgb(red: f64, green: f64, blue: f64): Rgb {
  return Rgb({ red: red / 255, green: green / 255, blue: blue / 255 });
}

function css(color: Option<Color>): String {
  match (color ?? Color.clear) {
    rgb(value) => return cssRgb(value);
    adaptive(sides) => return `light-dark(${cssRgb(sides.light)}, ${cssRgb(sides.dark)})`;
    _ => return "transparent";
  }
}

function cssRgb(color: Rgb): String {
  return `rgb(${color.red * 100}% ${color.green * 100}% ${color.blue * 100}%)`;
}

// Black or white, as Zapp picks what's drawn on an accent.
function ink(accent: Option<Color>): String {
  match (accent ?? Color.clear) {
    rgb(value) => return inkOn(value);
    adaptive(sides) => return `light-dark(${inkOn(sides.light)}, ${inkOn(sides.dark)})`;
    _ => return "inherit";
  }
}

function inkOn(color: Rgb): String {
  return color.red * 0.299 + color.green * 0.587 + color.blue * 0.114 > 0.6 ? "#000" : "#fff";
}
