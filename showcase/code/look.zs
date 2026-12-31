// The app's colors, light and dark. The page has the same ones in
// web/colors.ts.
@thread(main);

import { Adaptive, Color, Rgb } from "zapp";

export function editor(): Color {
  return pair(rgb(250, 251, 249), rgb(23, 29, 31));
}

// Behind the tabs and the status row.
export function frame(): Color {
  return pair(rgb(233, 238, 235), rgb(15, 20, 22));
}

export function ink(): Color {
  return pair(rgb(31, 42, 46), rgb(219, 228, 227));
}

export function quiet(): Color {
  return pair(rgb(92, 108, 110), rgb(139, 158, 160));
}

// Under the tab that shows, in the pane with the keyboard.
export function mark(): Color {
  return pair(rgb(11, 110, 105), rgb(92, 200, 188));
}

function pair(light: Rgb, dark: Rgb): Color {
  return Color.adaptive(Adaptive({ light: light, dark: dark }));
}

function rgb(red: f64, green: f64, blue: f64): Rgb {
  return Rgb({ red: red / 255, green: green / 255, blue: blue / 255 });
}
