// The layout a view takes as attributes of its own, beside its style:
// <Row width={Length.grow(1)} gap={8}>. Each has the name and the type it has
// in Style.

import { thread } from "std/thread";
import { Align, Insets, Length, Style } from "layout";
import { NotReady } from "signals";

@thread(main)
export struct Attributes {
  width?: @thread(main) () => Length throws NotReady;
  height?: @thread(main) () => Length throws NotReady;
  gap?: @thread(main) () => f32 throws NotReady;
  padding?: @thread(main) () => Insets throws NotReady;
  alignX?: @thread(main) () => Align throws NotReady;
  alignY?: @thread(main) () => Align throws NotReady;
  wrap?: @thread(main) () => boolean throws NotReady;
}

// The view's style with each attribute it has over the same thing in it. A
// view without a style keeps what `unset` says in the rest.
@thread(main)
export function withAttributes(style: Option<@thread(main) () => Style throws NotReady>, attributes: Attributes, unset: Style = Style()): Option<@thread(main) () => Style throws NotReady> {
  if (!isGiven(in attributes.width) && !isGiven(in attributes.height) && !isGiven(in attributes.gap) && !isGiven(in attributes.padding) && !isGiven(in attributes.alignX) && !isGiven(in attributes.alignY) && !isGiven(in attributes.wrap)) return style;
  return Option.some(move (): Style => {
    let all = unset;
    match (in style) {
      some(read) => all = try read();
      none => {}
    }
    match (in attributes.width) {
      some(read) => all.width = try read();
      none => {}
    }
    match (in attributes.height) {
      some(read) => all.height = try read();
      none => {}
    }
    match (in attributes.gap) {
      some(read) => all.gap = try read();
      none => {}
    }
    match (in attributes.padding) {
      some(read) => all.padding = try read();
      none => {}
    }
    match (in attributes.alignX) {
      some(read) => all.alignX = try read();
      none => {}
    }
    match (in attributes.alignY) {
      some(read) => all.alignY = try read();
      none => {}
    }
    match (in attributes.wrap) {
      some(read) => all.wrap = try read();
      none => {}
    }
    return all;
  });
}

internal function isGiven<T>(in value: Option<T>): boolean {
  return match (value) {
    some(read) => true;
    none => false;
  };
}
