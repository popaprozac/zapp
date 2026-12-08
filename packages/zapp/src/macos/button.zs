// Zapp's button kinds, sizes, and tints as AppKit's. A primary button is the
// window's default button: AppKit draws it in the accent color and Return
// presses it. A plain button is borderless.

import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { ButtonKind, ControlSize } from "../host.zs";

export function styleButton(button: WebKit.NSButton, kind: ButtonKind): void on thread.main {
  let hasBezel = true;
  let isDefault = false;
  let isDestructive = false;
  match (kind) {
    standard => {}
    primary => isDefault = true;
    destructive => isDestructive = true;
    plain => hasBezel = false;
  }
  const tint = tintOf(button);
  button.bordered = hasBezel;
  if (isDefault) button.keyEquivalent = "\r";
  else button.keyEquivalent = "";
  button.hasDestructiveAction = isDestructive;
  tintButton(button, tint);
}

// A bordered button takes its tint as its bezel's color, a borderless one as
// its title's: AppKit applies each to only that kind of button.
export function tintButton(button: WebKit.NSButton, tint: WebKit.NSColor | null): void on thread.main {
  if (button.bordered) {
    button.bezelColor = tint;
    button.contentTintColor = null;
  } else {
    button.contentTintColor = tint;
    button.bezelColor = null;
  }
}

// AppKit sizes the title's font to match, as long as no font is set on it.
export function nsControlSize(size: ControlSize): WebKit.NSControlSize {
  match (size) {
    small => return WebKit.NSControlSizeSmall;
    regular => return WebKit.NSControlSizeRegular;
    large => return WebKit.NSControlSizeLarge;
  }
}

// The tint tintButton set, wherever it put it.
function tintOf(button: WebKit.NSButton): WebKit.NSColor | null on thread.main {
  if (button.bordered) return button.bezelColor;
  return button.contentTintColor;
}
