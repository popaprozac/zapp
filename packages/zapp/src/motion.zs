// How far along a motion is: a curve's part of the way, or a spring's, which
// the platforms have too but not all alike. Worked out here, it's the same on
// all of them.

import c from "math.h";   // C's own, the same everywhere: std/math has no exp, sin, cos or sqrt
import math from "std/math";
import { Animation, Curve } from "./host.zs";

// What has become, after a while, of how far a thing was from its place and of
// the speed it had. Each of a view's x, y, width and height has its own
// distance and speed, and one Swing is right for them all.
internal struct Swing {
  private stays: f64;     // how much of the distance is left
  private carries: f64;   // how far each unit of speed has taken it
  private pulls: f64;     // the speed the distance has turned into
  private keeps: f64;     // how much of the speed is left
  readonly due: boolean;  // its duration is over, by which all but a spring is there

  // How far it is from its place now.
  function away(distance: f32, speed: f32): f32 {
    return math.toF32(f64(distance) * this.stays + f64(speed) * this.carries);
  }

  // How fast it's moving now, a second. Only a spring's is kept.
  function going(distance: f32, speed: f32): f32 {
    return math.toF32(f64(distance) * this.pulls + f64(speed) * this.keeps);
  }

  // `time` seconds on, moving as `how` says.
  static function after(time: f64, how: Animation): Swing {
    const part = how.duration <= 0 ? f32(1) : math.toF32(time / how.duration);
    match (how.curve) {
      spring(bounce) => {
        if (how.duration > 0) return Swing.sprung(time, how.duration, bounce, part >= 1);
      }
      _ => {}
    }
    return Swing({ stays: part >= 1 ? f64(0) : f64(1 - eased(how.curve, part)), carries: 0, pulls: 0, keeps: 0, due: part >= 1 });
  }

  // A weight on a damped spring, which gets there around `duration` and passes
  // it by more the closer `bounce` is to 1. At 1 it would never stop.
  private static function sprung(time: f64, duration: f64, bounce: f64, due: boolean): Swing {
    const damping: f64 = bounce < 0 ? 1.0 : bounce > 0.9 ? 0.1 : 1.0 - bounce;
    const rate = 2.0 * 3.14159265358979 / duration;
    const fades = c.exp(0 - damping * rate * time);
    let stays = fades + rate * fades * time;
    let carries = fades * time;
    if (damping < 1) {
      const turns = rate * c.sqrt(1 - damping * damping);
      carries = fades * c.sin(turns * time) / turns;
      stays = fades * c.cos(turns * time) + damping * rate * carries;
    }
    return Swing({ stays: stays, carries: carries, pulls: 0 - rate * rate * carries, keeps: stays - 2 * damping * rate * carries, due: due });
  }
}

// The most speed towards its place a thing `distance` away can have and not
// pass it, on a spring of that duration that doesn't bounce.
internal function mostSpeed(distance: f32, duration: f64): f32 {
  return math.toF32(f64(distance) * 2.0 * 3.14159265358979 / duration);
}

// How what can't bounce goes with `how`.
internal function plain(how: Animation): Animation {
  match (how.curve) {
    spring(bounce) => return Animation({ duration: how.duration, curve: Curve.easeOut });
    _ => return how;
  }
}

// CoreAnimation's named curves, so a move keeps step with a fade beside it.
function eased(curve: Curve, progress: f32): f32 {
  match (curve) {
    linear => return progress;
    easeIn => return bezier(0.42, 0, 1, 1, progress);
    easeOut => return bezier(0, 0, 0.58, 1, progress);
    _ => return bezier(0.42, 0, 0.58, 1, progress);
  }
}

// y where x is `progress` on the cubic Bézier from 0,0 to 1,1 through x1,y1
// and x2,y2: Newton's method from t = x, then halving should it stall.
function bezier(x1: f64, y1: f64, x2: f64, y2: f64, progress: f32): f32 {
  const x = f64(progress);
  const cx = 3 * x1;
  const bx = 3 * (x2 - x1) - cx;
  const ax = 1 - cx - bx;
  const cy = 3 * y1;
  const by = 3 * (y2 - y1) - cy;
  const ay = 1 - cy - by;
  let t = x;
  let solved = false;
  let steps = 0;
  while (steps < 8 && !solved) {
    const error = ((ax * t + bx) * t + cx) * t - x;
    const slope = (3 * ax * t + 2 * bx) * t + cx;
    if (error < 0.0000001 && error > -0.0000001) solved = true;
    else if (slope < 0.0000001 && slope > -0.0000001) steps = 8;
    else t = t - error / slope;
    steps = steps + 1;
  }
  if (!solved) {
    let low: f64 = 0;
    let high: f64 = 1;
    t = x;
    let halvings = 0;
    while (halvings < 40) {
      if (((ax * t + bx) * t + cx) * t < x) low = t;
      else high = t;
      t = (low + high) / 2;
      halvings = halvings + 1;
    }
  }
  return math.toF32(((ay * t + by) * t + cy) * t);
}
