// What every platform asks of a color. Plain values.

import math from "std/math";
import { Color } from "../host.zs";

export function isAdaptive(in color: Color): boolean {
  match (in color) {
    adaptive(value) => return true;
    _ => return false;
  }
}

// A color's part from 0 to 1, as one from 0 to 255.
export function byteOf(part: f64): u32 {
  return part <= 0 ? 0 : part >= 1 ? 255 : u32(math.floor(part * 255 + 0.5));
}
