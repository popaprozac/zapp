// The computer's clock. C's own: std/time can wait but doesn't tell the time.
import c from "time.h";

// Seconds since 1970.
export function now(): i64 {
  let seconds: i64;
  c.time(out seconds);
  return seconds;
}
