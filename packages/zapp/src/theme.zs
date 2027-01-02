// An app's own look (App.theme): new values for Zapp's color names, a corner,
// and a font family. What a theme leaves unset stays the platform's.
@thread(main);

import { Memo, Signal } from "signals";
import { Accent, Adaptive, Border, Box, Color, Rgb, isLight } from "./host.zs";

// Who draws the controls that Zapp can draw too: buttons, text fields and
// areas, checkboxes and switches.
export enum Controls {
  platform,   // the platform, in the theme's accent
  themed,     // Zapp, from the theme's colors and corner, nearly the same on every platform
}

// Everything Zapp paints by one of these names takes the theme's color: a box,
// a text, an icon, a canvas. Color.adaptive gives a color a light and a dark
// side; the platform's own controls keep following the system's, so give each
// one both. A name given as a value, like `surface: Color.fill`, is the
// platform's.
export struct Theme {
  accent?: Color;          // also the platform's own controls', when it's Color.rgb or Color.adaptive
  onAccent?: Color;        // unset, with an accent of the theme's: black or white, whichever reads better on it
  background?: Color;      // behind each window's content too
  surface?: Color;
  label?: Color;           // also a text's without a color
  secondaryLabel?: Color;
  tertiaryLabel?: Color;
  selection?: Color;
  separator?: Color;
  fill?: Color;
  danger?: Color;
  success?: Color;
  warning?: Color;
  link?: Color;
  cornerRadius?: f32;      // what cornerRadius() gives an app's cards and components
  // The family of text without one of its own, in the platform's sizes and
  // weights; the platform's own controls keep its font. Read as a window
  // opens.
  font?: String;
  controls: Controls = Controls.platform;
}

internal function themeColor(in own: Theme, in color: Color): Color {
  match (in color) {
    accent => return own.accent ?? Color.accent;
    onAccent => return own.onAccent ?? inkOn(own.accent ?? Color.accent);
    background => return own.background ?? Color.background;
    surface => return own.surface ?? Color.surface;
    label => return own.label ?? Color.label;
    secondaryLabel => return own.secondaryLabel ?? Color.secondaryLabel;
    tertiaryLabel => return own.tertiaryLabel ?? Color.tertiaryLabel;
    selection => return own.selection ?? Color.selection;
    separator => return own.separator ?? Color.separator;
    fill => return own.fill ?? Color.fill;
    danger => return own.danger ?? Color.danger;
    success => return own.success ?? Color.success;
    warning => return own.warning ?? Color.warning;
    link => return own.link ?? Color.link;
    _ => return copy color;
  }
}

// What a window looks its colors up in, from App.theme.
internal class Theming {
  chosen: Memo<Theme>;
  contrast: Signal<boolean>;   // the user asked the system for more contrast
  tints: boolean;              // the platform has no accent for a whole app, so controls take it one by one

  // Tracked. With more contrast the system's colors win over the app's.
  function theme(): Theme {
    const own = this.chosen.get();
    if (!this.contrast.get()) return own;
    return Theme({ cornerRadius: own.cornerRadius, font: copy own.font });
  }

  // Tracked: the theme's color for a name it sets, any other as it is.
  function color(in color: Color): Color {
    const own = this.theme();
    return themeColor(in own, in color);
  }

  // Tracked: behind a window's content; clear without one of the theme's, to
  // show the platform's.
  function windowBackground(): Color {
    const own = this.theme();
    return own.background ?? Color.clear;
  }

  function box(own: Box): Box {
    return Box({
      ...own,
      background: this.color(in own.background),
      border: Border({ width: own.border.width, color: this.color(in own.border.color) }),
    });
  }

  // Tracked: the accent for the platform's own controls; none for the user's.
  function accent(): Option<Accent> {
    const color = this.color(Color.accent);
    const ink = pairOf(this.color(Color.onAccent));
    match (pairOf(color)) {
      some(pair) => {
        const on = ink ?? Adaptive({ light: inkFor(pair.light), dark: inkFor(pair.dark) });
        return Option.some(Accent({ color: pair, on: on }));
      }
      none => return Option.none;
    }
  }
}

// What a control follows in one window, to draw it or leave it to the platform.
internal class ControlLook {
  theming: Option<Theming>;
  contrast: Signal<boolean>;   // as Theming's, for an app without a theme too
  corner: f32;                 // the platform's, for a card

  // Tracked: whether Zapp draws a control, which may have a look of its `own`.
  // With more contrast the platform does, in the user's colors.
  function draws(own: boolean): boolean {
    if (this.contrast.get()) return false;
    if (own) return true;
    match (this.theming) {
      some(theming) => {
        const theme = theming.theme();
        return theme.controls == Controls.themed;
      }
      none => return false;
    }
  }

  // Tracked: the theme's corner, or else the platform's.
  function cornerRadius(): f32 {
    match (this.theming) {
      some(theming) => {
        const theme = theming.theme();
        return theme.cornerRadius ?? this.corner;
      }
      none => return this.corner;
    }
  }
}

// Black or white, whichever reads better on `color`; the platform's on a name.
internal function inkOn(color: Color): Color {
  match (pairOf(color)) {
    some(pair) => return Color.adaptive(Adaptive({ light: inkFor(pair.light), dark: inkFor(pair.dark) }));
    none => return Color.onAccent;
  }
}

function inkFor(color: Rgb): Rgb {
  return isLight(color) ? Rgb({ red: 0, green: 0, blue: 0 }) : Rgb({ red: 1, green: 1, blue: 1 });
}

// An exact color's light and dark sides; none for a name.
function pairOf(color: Color): Option<Adaptive> {
  match (color) {
    rgb(value) => return Option.some(Adaptive({ light: value, dark: value }));
    adaptive(pair) => return Option.some(pair);
    _ => return Option.none;
  }
}
