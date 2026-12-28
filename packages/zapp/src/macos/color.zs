// Zapp's colors as AppKit colors. A role is one of AppKit's dynamic system
// colors and an adaptive color is a dynamic color too, so each resolves for
// the appearance it is drawn in: light, dark, or high contrast.

import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { Color, Rgb } from "../host.zs";

@thread(main)
export function nsColor(in color: Color): WebKit.NSColor {
  match (in color) {
    label => return WebKit.NSColor.labelColor;
    secondaryLabel => return WebKit.NSColor.secondaryLabelColor;
    tertiaryLabel => return WebKit.NSColor.tertiaryLabelColor;
    accent => return WebKit.NSColor.controlAccentColor;
    onAccent => return WebKit.NSColor.alternateSelectedControlTextColor;
    background => return WebKit.NSColor.windowBackgroundColor;
    surface => return surfaceColor();
    selection => return WebKit.NSColor.selectedContentBackgroundColor;
    separator => return WebKit.NSColor.separatorColor;
    fill => return WebKit.NSColor.systemFillColor;          // macOS 14+
    danger => return WebKit.NSColor.systemRedColor;
    success => return WebKit.NSColor.systemGreenColor;
    warning => return WebKit.NSColor.systemOrangeColor;
    link => return WebKit.NSColor.linkColor;
    clear => return WebKit.NSColor.clearColor;
    rgb(value) => return srgb(in value);
    adaptive(pair) => {
      const light = srgb(in pair.light);
      const dark = srgb(in pair.dark);
      // AppKit tells such colors apart by name.
      return WebKit.NSColor.colorWithName(`Zapp ${named(in pair.light)} ${named(in pair.dark)}`, dynamicProvider: move (appearance: WebKit.NSAppearance): WebKit.NSColor => isDark(appearance) ? dark : light);
    }
  }
}

function named(in color: Rgb): String {
  return `${color.red},${color.green},${color.blue},${color.alpha}`;
}

// Lighter than the window it's on in both looks, as Windows' and GNOME's cards
// are. AppKit's own content background is darker than a dark window.
@thread(main)
function surfaceColor(): WebKit.NSColor {
  return WebKit.NSColor.colorWithName("ZappSurface", dynamicProvider: (appearance: WebKit.NSAppearance): WebKit.NSColor => isDark(appearance) ? WebKit.NSColor.quaternarySystemFillColor : WebKit.NSColor.textBackgroundColor);
}

// null for the control's own color.
@thread(main)
export function tintColor(in color: Option<Color>): WebKit.NSColor | null {
  match (in color) {
    some(tint) => return nsColor(in tint);
    none => return null;
  }
}

@thread(main)
function srgb(in value: Rgb): WebKit.NSColor {
  return WebKit.NSColor.colorWithSRGBRed(value.red, green: value.green, blue: value.blue, alpha: value.alpha);
}

// Dark and its high-contrast and vibrant variants.
export function isDark(appearance: WebKit.NSAppearance): boolean {
  const names = WebKit.NSArray.arrayWithObject(WebKit.NSAppearanceNameAqua).arrayByAddingObject(WebKit.NSAppearanceNameDarkAqua);
  const best = appearance.bestMatchFromAppearancesWithNames(names);
  return best != null && best.isEqualToString(WebKit.NSAppearanceNameDarkAqua);
}
