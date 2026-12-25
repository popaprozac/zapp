// How a Split shares its width between its panes, on every platform.
import math from "std/math";
import { expect } from "std/test";
import { dragPane, paneFloor, paneWidths } from "../src/split.zs";

function shown(in widths: Array<f64>): String {
  let text = "";
  for (const width of widths) {
    text = `${text}${text == "" ? "" : " "}${i32(math.floor(width + 0.5))}`;
  }
  return text;
}

function split(panes: Array<f64>, holdsFirst: boolean, least: f64, available: f64): String {
  const widths = paneWidths(in panes, holdsFirst, least, available);
  return shown(in widths);
}

function dragged(panes: Array<f64>, divider: usize, width: f64, least: f64, available: f64): String {
  const widths = dragPane(in panes, divider, width, least, available);
  return shown(in widths);
}

test "panes without a width share the room, and then keep their proportions" {
  expect(split(Array<f64>(0, 0), false, 0, 800)).toEqual("400 400");
  expect(split(Array<f64>(300, 500), false, 0, 400)).toEqual("150 250");
  expect(split(Array<f64>(120), false, 0, 300)).toEqual("300");
  expect(split(Array<f64>(), false, 0, 300)).toEqual("");
}

test "a held first pane keeps its width until the others need it" {
  expect(split(Array<f64>(240, 0, 0), true, 100, 840)).toEqual("240 300 300");
  expect(split(Array<f64>(240, 300, 300), true, 100, 400)).toEqual("200 100 100");
  expect(split(Array<f64>(240), true, 0, 300)).toEqual("300");
}

test "no pane goes under the least width while they all fit" {
  expect(split(Array<f64>(600, 200), false, 200, 500)).toEqual("300 200");
  expect(split(Array<f64>(600, 200), false, 200, 300)).toEqual("150 150");
  expect(split(Array<f64>(600, 200), false, 200, -4)).toEqual("0 0");
  expect(paneFloor(200, 300, 2)).toEqual(150.0);
}

test "a dragged divider moves width between the panes beside it, and stops at the least" {
  expect(dragged(Array<f64>(100, 300, 400), 1, 350, 50, 800)).toEqual("100 350 350");
  expect(dragged(Array<f64>(100, 300, 400), 1, 10, 50, 800)).toEqual("100 50 650");
  expect(dragged(Array<f64>(100, 300, 400), 1, 900, 50, 800)).toEqual("100 650 50");
  expect(dragged(Array<f64>(100, 300), 0, -20, 0, 400)).toEqual("0 400");
  expect(dragged(Array<f64>(100, 300), 1, 200, 0, 400)).toEqual("100 300");   // no divider after the last
}
