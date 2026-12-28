// The looks the Themes topic offers. Each color has a light and a dark side;
// what a theme leaves unset stays the platform's. The page's half of each is in
// web/style.css.
@thread(main);

import { Adaptive, Color, Rgb, Theme } from "zapp";
import { state } from "./state.zs";

export function themeNames(): Array<String> {
  return Array<String>("Platform", "Violet", "Amber");
}

// A name's place in themeNames().
export function themeAt(name: String): usize {
  if (name == "Violet") return 1;
  if (name == "Amber") return 2;
  return 0;
}

export function pickedTheme(): Theme {
  const { theme } = state.get();
  if (theme.get() == "Violet") return violet();
  if (theme.get() == "Amber") return amber();
  return Theme({});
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

function pair(light: Rgb, dark: Rgb): Color {
  return Color.adaptive(Adaptive({ light: light, dark: dark }));
}

function rgb(red: f64, green: f64, blue: f64): Rgb {
  return Rgb({ red: red / 255, green: green / 255, blue: blue / 255 });
}
