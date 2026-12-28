// The main window's colors, for light and dark: with a theme, the theme's.
// Without one, a card is lighter than what it's on in both, which AppKit's own
// background colors are not.
@thread(main);

import { Adaptive, Border, Color, Rgb } from "zapp";
import { state } from "./state.zs";

function themed(): boolean {
  const { theme } = state.get();
  return theme.get() != "Platform";
}

// Marks the native half, as orange does the page: a tag's text, and behind it.
export function nativeTag(): Color {
  return themed() ? Color.accent : blue(1);
}

export function nativeTagFill(): Color {
  return themed() ? Color.fill : blue(0.14);
}

function blue(alpha: f64): Color {
  return Color.rgb(Rgb({ red: 0.04, green: 0.48, blue: 1, alpha: alpha }));
}

export function paneColor(): Color {
  return themed() ? Color.background : grays(0.965, 0.122);
}

export function cardColor(): Color {
  return themed() ? Color.surface : grays(1, 0.172);
}

export function hairline(): Color {
  if (themed()) return Color.separator;
  return Color.adaptive(Adaptive({
    light: Rgb({ red: 0, green: 0, blue: 0, alpha: 0.08 }),
    dark: Rgb({ red: 1, green: 1, blue: 1, alpha: 0.09 }),
  }));
}

function grays(light: f64, dark: f64): Color {
  return Color.adaptive(Adaptive({
    light: Rgb({ red: light, green: light, blue: light }),
    dark: Rgb({ red: dark, green: dark, blue: dark }),
  }));
}

export function outline(): Border {
  return Border({ width: 1, color: hairline() });
}
