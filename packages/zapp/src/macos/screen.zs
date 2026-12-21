// The displays, and the conversion between AppKit's coordinates (from the
// primary display's bottom-left, y up) and Zapp's (from its top-left, y down).

import math from "std/math";
import { Frame, Position } from "layout";
import WebKit from "WebKit/WebKit.h";
import { Appearance, Screen } from "../host.zs";
import { isDark } from "./color.zs";

// The primary display first, as NSScreen.screens lists them.
@thread(main)
export function screens(): Array<Screen> {
  let all = Array<Screen>();
  const list = WebKit.NSScreen.screens;
  const top = primaryTop();
  let index: usize = 0;
  while (index < list.count) {
    const item = list.objectAtIndex(index);
    if (item instanceof WebKit.NSScreen) {
      const name: String = item.localizedName;
      all.push(Screen({
        id: screenId(item),
        name: name,
        frame: flipped(item.frame, top),
        visibleFrame: flipped(item.visibleFrame, top),
        scale: math.toF32(item.backingScaleFactor),
        primary: index == 0,
      }));
    }
    index = index + 1;
  }
  return all;
}

// The display's number, which stays the same while it's connected.
@thread(main)
export function screenId(screen: WebKit.NSScreen): u32 {
  const key: WebKit.NSString = "NSScreenNumber";
  const number = screen.deviceDescription.objectForKey(key);
  if (number instanceof WebKit.NSNumber) return number.unsignedIntValue;
  return 0;
}

// The primary display's top edge in AppKit's coordinates: y 0 in Zapp's.
@thread(main)
export function primaryTop(): f64 {
  const list = WebKit.NSScreen.screens;
  if (list.count == 0) return 0;
  const first = list.objectAtIndex(0);
  if (first instanceof WebKit.NSScreen) {
    const frame = first.frame;
    return frame.origin.y + frame.size.height;
  }
  return 0;
}

// A window frame's top-left corner, in Zapp's coordinates.
@thread(main)
export function topLeft(frame: WebKit.NSRect): Position {
  return Position({ x: math.toF32(frame.origin.x), y: math.toF32(primaryTop() - (frame.origin.y + frame.size.height)) });
}

// `point` in AppKit's coordinates, for setFrameTopLeftPoint.
@thread(main)
export function appKitPoint(point: Position): WebKit.NSPoint {
  return WebKit.NSMakePoint(f64(point.x), primaryTop() - f64(point.y));
}

@thread(main)
export function appearance(): Appearance {
  return isDark(WebKit.NSApplication.sharedApplication.effectiveAppearance) ? Appearance.dark : Appearance.light;
}

function flipped(frame: WebKit.NSRect, top: f64): Frame {
  return Frame({
    x: math.toF32(frame.origin.x),
    y: math.toF32(top - (frame.origin.y + frame.size.height)),
    width: math.toF32(frame.size.width),
    height: math.toF32(frame.size.height),
  });
}
