import math from "std/math";
import { expect } from "std/test";
import { App, PointerEvent } from "zapp";
import { Bytes } from "zapp/bridge";
import { Bars, EdgeMap, Glide, Spread } from "../minimap.zs";

class Page {
  told: String;   // where its text has to go
}

// A file of `rows` lines in a pane 700 high, `scroll` from its top.
@thread(main)
function show(in app: App, map: EdgeMap, rows: i32, scroll: f64): void {
  let to = map;
  to.high = 700;
  to.spread.set(Spread({ sheet: 1, scroll, tall: f64(rows) * 21 + 20, before: 10, row: 21, rows, cursor: 0, ratio: 2 }));
  turn(app);
}

@thread(main)
function turn(in app: App): void {
  const runtime = app.runtime();
  runtime.flush();
}

@thread(main)
function at(y: f32, pressed: boolean = true): PointerEvent {
  return PointerEvent({ x: 50, y, button: 0, pressed, shift: false, command: false, option: false, control: false });
}

@thread(main)
function boxOf(map: EdgeMap): String {
  const spread = map.spread.peek();
  const shape = map.shape(in spread, map.hand.peek());
  return `${math.floor(shape.top)} to ${math.floor(shape.top + shape.tall)}, slid ${math.floor(shape.offset)}`;
}

// One test, as there can be only one app.
@thread(main)
test "a long file slides along, a click or a drag says where the text goes, and bars come in parts" {
  const app = App.create();
  const map = EdgeMap.create();
  const page = new Page({ told: "" });
  const heard = map.glides.listen(move (in glide: Glide): void => {
    let to = page;
    to.told = `${math.floor(glide.top)}${glide.smooth ? " gliding" : ""}`;
  });

  show(in app, map, 1000, 0);
  expect(boxOf(map)).toEqual("0 to 100, slid 0");
  show(in app, map, 1000, 20320);   // its end
  expect(boxOf(map)).toEqual("600 to 700, slid 2302");
  show(in app, map, 20, 0);         // all of it shows
  expect(boxOf(map)).toEqual("0 to 100, slid 0");

  // The line at 400 goes to the middle of the pane, and no box is at the pointer.
  show(in app, map, 1000, 0);
  map.down(at(400));
  map.move(at(402));
  map.up(at(402, false));
  turn(app);
  expect(page.told).toEqual("2450 gliding");
  expect(map.hand.peek() < 0).toEqual(true);

  // The box stays at the pointer while it's dragged, before the page has said so, and stops at the ends.
  map.down(at(50));
  map.move(at(350));
  turn(app);
  expect(page.told).toEqual("10160");
  expect(boxOf(map)).toEqual("300 to 400, slid 1151");
  map.move(at(2000));
  turn(app);
  expect(page.told).toEqual("20320");
  map.up(at(2000, false));
  turn(app);
  expect(boxOf(map)).toEqual("0 to 100, slid 0");
  heard.dispose();

  // Another file's bars take the place of the last one's.
  map.bars.post(Bars({ sheet: 1, at: 2, bars: Bytes.from(Array<u8>(0, 1, 2, 3)) }));
  map.bars.post(Bars({ sheet: 1, at: 0, bars: Bytes.from(Array<u8>(1, 1, 2, 3, 1, 2, 2, 3)) }));
  turn(app);
  expect(map.blocks.length).toEqual(3);
  expect(map.blocks[0].length).toEqual(8);
  expect(map.blocks[1].length).toEqual(0);
  map.bars.post(Bars({ sheet: 2, at: 0, bars: Bytes.from(Array<u8>(1, 1, 2, 3)) }));
  turn(app);
  expect(map.blocks.length).toEqual(1);
  expect(map.blocks[0].length).toEqual(4);
}
