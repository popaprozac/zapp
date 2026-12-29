import { expect } from "std/test";
import { Frame, Position, Size } from "layout";
import { Screen } from "../src/host.zs";
import { reachable } from "../src/placement.zs";
import { testScreen } from "./recording.zs";

function put(x: f32, y: f32, width: f32, height: f32, in screens: Array<Screen>): String {
  const at = reachable(Position({ x: x, y: y }), Size({ width: width, height: height }), in screens);
  return `${i32(at.width)}x${i32(at.height)} at ${i32(at.x)},${i32(at.y)}`;
}

test "a window opens where it was while its title bar shows, half off the display too" {
  const one = Array<Screen>(testScreen(1, "Built-in", 0, 0, 1440, 900, true));
  expect(put(200, 100, 800, 600, in one)).toEqual("800x600 at 200,100");
  expect(put(-7, 25, 720, 835, in one)).toEqual("720x835 at -7,25");      // Windows' snapped ones start a little outside
  expect(put(1340, 500, 800, 600, in one)).toEqual("800x600 at 1340,500");
  expect(put(-900, 100, 1000, 600, in one)).toEqual("1000x600 at -900,100");
}

test "a window whose display is gone, or whose title bar is out of reach, moves onto the nearest one" {
  const one = Array<Screen>(testScreen(1, "Built-in", 0, 0, 1440, 900, true));
  expect(put(2000, 100, 800, 600, in one)).toEqual("800x600 at 640,100");
  expect(put(5000, 4000, 500, 350, in one)).toEqual("500x350 at 940,518");
  expect(put(100, -400, 800, 600, in one)).toEqual("800x600 at 100,25");
  expect(put(1420, 100, 800, 600, in one)).toEqual("800x600 at 640,100");
  const two = Array<Screen>(testScreen(1, "Built-in", 0, 0, 1440, 900, true), testScreen(2, "Left", -1920, 0, 1920, 1080, false));
  expect(put(-3000, 200, 800, 600, in two)).toEqual("800x600 at -1920,200");
}

test "a window larger than the display it's on gets that much, unless it reaches over two" {
  const one = Array<Screen>(testScreen(1, "Built-in", 0, 0, 1440, 900, true));
  expect(put(100, 100, 2400, 1300, in one)).toEqual("1440x843 at 0,25");
  const two = Array<Screen>(testScreen(1, "Built-in", 0, 0, 1440, 900, true), testScreen(2, "Right", 1440, 0, 1920, 1080, false));
  expect(put(100, 100, 2400, 700, in two)).toEqual("2400x700 at 100,100");
  const none = Array<Screen>();
  expect(put(100, 100, 2400, 1300, in none)).toEqual("2400x1300 at 100,100");
}
