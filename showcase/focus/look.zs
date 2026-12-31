// The paper look: warm solid colors with a light and a dark side, and the one
// spring everything moves on.
@thread(main);

import { Adaptive, Animation, Color, Curve, Rgb, Theme } from "zapp";

// Text takes these without naming them. They give way when the user asks the
// system for more contrast.
export function paperTheme(): Theme {
  return Theme({
    label: ink(),
    secondaryLabel: pair(rgb(112, 88, 60), rgb(210, 190, 162)),
  });
}

export function ink(): Color {
  return pair(rgb(56, 42, 28), rgb(247, 236, 218));
}

// What's written on ink.
export function onInk(): Color {
  return pair(rgb(255, 250, 238), rgb(56, 42, 28));
}

export function board(): Color {
  return pair(rgb(214, 193, 161), rgb(48, 40, 33));
}

export function edge(): Color {
  return pair(rgb(190, 166, 130), rgb(104, 87, 70));
}

// A task keeps its paper and its angle wherever it goes.
export function sheet(id: i32): Color {
  if (id % 3 == 2) return pair(rgb(253, 236, 220), rgb(88, 67, 56));
  if (id % 3 == 0) return pair(rgb(250, 241, 208), rgb(84, 74, 50));
  return pair(rgb(255, 250, 238), rgb(78, 67, 56));
}

// Degrees, in the queue.
export function tilt(id: i32): f32 {
  const turn = id % 5;
  if (turn == 1) return -1.3;
  if (turn == 2) return 0.9;
  if (turn == 3) return -0.6;
  if (turn == 4) return 1.4;
  return -1;
}

// Pressed again on the way, a card turns back with the speed it has.
export function paperSpring(): Animation {
  return Animation({ duration: 0.45, curve: Curve.spring(0.25) });
}

function pair(light: Rgb, dark: Rgb): Color {
  return Color.adaptive(Adaptive({ light: light, dark: dark }));
}

function rgb(red: f64, green: f64, blue: f64): Rgb {
  return Rgb({ red: red / 255, green: green / 255, blue: blue / 255 });
}
