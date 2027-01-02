// The app's colors, light and dark, and the spring its parts move on. The page
// has the same colors: it gets them from here before it draws anything.
import { Adaptive, Animation, Color, Curve, Rgb } from "zapp";

struct Shade {
  name: String;   // --paper and so on in the page
  light: u32;
  dark: u32;
}

const paperShade = Shade({ name: "paper", light: 0xf9fcfa, dark: 0x131b1c });   // behind the text
const frameShade = Shade({ name: "frame", light: 0xeaf0ee, dark: 0x0b1213 });   // behind the tabs and the status row
const fieldShade = Shade({ name: "field", light: 0xffffff, dark: 0x1e1e1e });   // macOS's own: in a list it paints that behind what's typed
const lineShade = Shade({ name: "line", light: 0xd8e0dd, dark: 0x232c2d });
const inkShade = Shade({ name: "ink", light: 0x1c2a2e, dark: 0xd9e2e0 });
const quietShade = Shade({ name: "quiet", light: 0x5d6c6e, dark: 0x8f9fa0 });
const accentShade = Shade({ name: "accent", light: 0x007a73, dark: 0x5ccdc0 });
const lampShade = Shade({ name: "lamp", light: 0xe16c10, dark: 0xf59740 });      // unsaved

// The text's own colors are all as light as each other, so none stands out
// but by its hue. Each is at least 4.5:1 on paper.
const selectionShade = Shade({ name: "selection", light: 0xc5e6e1, dark: 0x1f4747 });
const keywordShade = Shade({ name: "keyword", light: 0x00736e, dark: 0x6fd2c6 });
const stringShade = Shade({ name: "string", light: 0x964c1c, dark: 0xe9b17b });
const numberShade = Shade({ name: "number", light: 0x874197, dark: 0xdda9e0 });
const typeShade = Shade({ name: "type", light: 0x2b64a8, dark: 0x91c3f6 });
const callShade = Shade({ name: "call", light: 0x5e589f, dark: 0xb7b6f6 });
const commentShade = Shade({ name: "comment", light: 0x5f7576, dark: 0x7b9191 });

@thread(main)
export function paper(): Color { return tone(paperShade); }
@thread(main)
export function frame(): Color { return tone(frameShade); }
@thread(main)
export function field(): Color { return tone(fieldShade); }
@thread(main)
export function line(): Color { return tone(lineShade); }
@thread(main)
export function ink(): Color { return tone(inkShade); }
@thread(main)
export function quiet(): Color { return tone(quietShade); }
@thread(main)
export function accent(): Color { return tone(accentShade); }
@thread(main)
export function lamp(): Color { return tone(lampShade); }
@thread(main)
export function chosen(): Color { return tone(selectionShade); }
@thread(main)
export function keyword(): Color { return tone(keywordShade); }
@thread(main)
export function string(): Color { return tone(stringShade); }
@thread(main)
export function number(): Color { return tone(numberShade); }
@thread(main)
export function type(): Color { return tone(typeShade); }
@thread(main)
export function call(): Color { return tone(callShade); }
@thread(main)
export function comment(): Color { return tone(commentShade); }

@thread(main)
function tone(in shade: Shade): Color {
  return Color.adaptive(Adaptive({ light: rgb(shade.light), dark: rgb(shade.dark) }));
}

// For the page's startScript.
export function pageColors(): String {
  let light = "";
  let dark = "";
  for (const shade of [paperShade, lineShade, inkShade, quietShade, accentShade, lampShade, selectionShade, keywordShade, stringShade, numberShade, typeShade, callShade, commentShade]) {
    light = `${light}--${shade.name}:${css(shade.light)};`;
    dark = `${dark}--${shade.name}:${css(shade.dark)};`;
  }
  return `const colors=new CSSStyleSheet();colors.replaceSync(':root{${light}}@media(prefers-color-scheme:dark){:root{${dark}}}');document.adoptedStyleSheets=[colors];`;
}

// Tabs, their marks and the notices all move alike.
@thread(main)
export function spring(): Animation {
  return Animation({ duration: 0.32, curve: Curve.spring(0.18) });
}

function css(color: u32): String {
  return `rgb(${color >> 16} ${(color >> 8) & 255} ${color & 255})`;
}

function rgb(color: u32): Rgb {
  return Rgb({ red: f64(color >> 16) / 255, green: f64((color >> 8) & 255) / 255, blue: f64(color & 255) / 255 });
}
