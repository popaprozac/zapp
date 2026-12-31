import { expect } from "std/test";
import { columnWidths, dragColumn } from "../src/columns.zs";

function said(widths: Array<f32>): String {
  let all = "";
  for (const width of widths) {
    all = all == "" ? `${f64(width)}` : `${all} ${f64(width)}`;
  }
  return all;
}

test "columns take their widths, share what's left, and get narrower when they don't fit" {
  expect(said(columnWidths(Array<f32>(200, 80), 400))).toEqual("200 80");
  expect(said(columnWidths(Array<f32>(0, 80, 0), 401))).toEqual("160 80 161");
  expect(said(columnWidths(Array<f32>(200, 0), 120))).toEqual("100 20");
  expect(said(columnWidths(Array<f32>(200, 80), 0))).toEqual("0 0");
  expect(said(columnWidths(Array<f32>(), 100))).toEqual("");
}

test "a dragged column keeps the table full and never pushes another out" {
  const asked = Array<f32>(0, 80, 60);
  const widths = columnWidths(in asked, 400);
  expect(said(copy widths)).toEqual("260 80 60");
  // The one that took the rest: the next does from now on.
  const narrow = dragColumn(in asked, in widths, 0, 200, 400);
  expect(said(copy narrow)).toEqual("200 0 60");
  expect(said(columnWidths(in narrow, 400))).toEqual("200 140 60");
  // Another: the one that takes the rest gives way, down to its least.
  expect(said(dragColumn(in asked, in widths, 1, 120, 400))).toEqual("0 120 60");
  expect(said(dragColumn(in asked, in widths, 1, 900, 400))).toEqual("0 300 60");
  expect(said(dragColumn(in asked, in widths, 2, 1, 400))).toEqual("0 80 40");
  // None takes the rest: what the table has free.
  const fixed = Array<f32>(200, 80);
  expect(said(dragColumn(in fixed, in fixed, 1, 500, 400))).toEqual("200 200");
}
