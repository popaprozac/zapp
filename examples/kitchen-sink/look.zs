// The main window's colors, for light and dark. A card is lighter than what
// it's on in both, which AppKit's own background colors are not.
@thread(main);

import { Adaptive, Border, Color, Rgb } from "zapp";

// Marks the native half, as orange does the page.
export function nativeBlue(alpha: f64): Color {
  return Color.rgb(Rgb({ red: 0.04, green: 0.48, blue: 1, alpha: alpha }));
}

export function paneColor(): Color {
  return grays(0.965, 0.122);
}

export function cardColor(): Color {
  return grays(1, 0.172);
}

export function hairline(): Color {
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
