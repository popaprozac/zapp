import { expect } from "std/test";
import { Length, Position, Style } from "layout";
import { Animation, Box, Curve } from "../src/host.zs";
import { View } from "../src/mount.zs";
import { Column, DragState, Overlay, PressState, Pressable, Row, Show, Text } from "../src/view.zs";
import { Window } from "../src/window.zs";
import { App } from "../src/zapp.zs";
import { Log, RecordingHost, RecordingWindow } from "./recording.zs";

// A card that follows the pointer, and goes home once it's let go.
@thread(main)
class Card {
  app: App;
  host: RecordingHost;
  log: Log;
  at: @thread(main) () => Position;
  presses: @thread(main) () => i32;

  function window(): RecordingWindow {
    return this.host.windows[0];
  }
}

@thread(main)
function card(around: @thread(main) (card: View) => View, home: Animation): Card {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const at = rt.signal(Position({ x: 0, y: 0 }));
  const presses = rt.signal(i32(0));
  const running = app;
  const content = around(Pressable({
    onPress: move (): void => presses.set(presses.peek() + 1),
    onDrag: move (drag: DragState): void => {
      if (!drag.ended) at.set(Position({ x: drag.x, y: drag.y }));
      else running.animate((): void => at.set(Position({ x: 0, y: 0 })), home);
    },
    content: (state: PressState) => Text({ value: () => "Card" }),
    box: move (state: PressState): Box => Box({ x: at.get().x, y: at.get().y, scale: state.dragged() ? 2 : 1 }),
  }));
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  log.clear();
  return new Card({ app: app, host: host, log: log, at: move (): Position => at.peek(), presses: move (): i32 => presses.peek() });
}

@thread(main)
function alone(card: View): View {
  return Column({ children: Array<View>(card) });
}

function home(): Animation {
  return Animation({ duration: 0.4, curve: Curve.linear });
}

@thread(main)
test "a dragged pressable moves whole, is told how far, and isn't pressed; a click that slips still is" {
  const made = card(alone, home());
  let window = made.window();
  window.dragPress(2, 0, 1, false);
  window.dragPress(2, 2, 1.1, false, 1);
  window.press(2);
  window.dragPress(2, 2, 1.2, true, 1);
  expect(made.presses()).toEqual(1);
  expect(made.log.takeStarting(Array<String>("frame", "turn", "above"))).toEqual("");
  window.dragPress(2, 0, 2, false);
  window.dragPress(2, 30, 2.5, false, -10);
  window.press(2);
  window.dragPress(2, 30, 3, true, -10);
  expect(made.presses()).toEqual(1);
  window.tick(4);
  window.tick(4.2);
  window.tick(4.4);
  expect(made.log.takeStarting(Array<String>("frame", "turn", "above", "ticks"))).toEqual("turn 3 = 200%, 0\nframe 2 = 30,-10 100x20\nticks\nturn 3 = 150%, 0\nframe 2 = 15,-5 100x20\nturn 3 = 100%, 0\nframe 2 = 0,0 100x20\nticks end");
}

@thread(main)
test "it leaves with the speed the pointer gave it, and none once that rested" {
  const spring = Animation({ duration: 0.5, curve: Curve.spring(0) });
  const thrown = card(alone, spring);
  let window = thrown.window();
  window.dragPress(2, 0, 9, false);
  window.dragPress(2, 40, 9.02, false);
  window.dragPress(2, 80, 9.04, false);
  window.dragPress(2, 80, 9.05, true);
  window.tick(10);
  window.tick(10.05);
  window.tick(12);
  expect(thrown.log.takeStarting(Array<String>("frame"))).toEqual("frame 2 = 40,0 100x20\nframe 2 = 80,0 100x20\nframe 2 = 123,0 100x20\nframe 2 = 0,0 100x20");
  const rested = card(alone, spring);
  let still = rested.window();
  still.dragPress(2, 0, 9, false);
  still.dragPress(2, 40, 9.02, false);
  still.dragPress(2, 80, 9.04, false);
  still.dragPress(2, 80, 9.5, true);
  still.tick(10);
  still.tick(10.05);
  still.tick(12);
  expect(rested.log.takeStarting(Array<String>("frame"))).toEqual("frame 2 = 40,0 100x20\nframe 2 = 80,0 100x20\nframe 2 = 69,0 100x20\nframe 2 = 0,0 100x20");
}

@thread(main)
test "caught on its way home, it goes on from there" {
  const made = card(alone, home());
  let window = made.window();
  window.dragPress(2, 0, 1, false);
  window.dragPress(2, 100, 1.5, false);
  window.dragPress(2, 100, 2, true);
  window.tick(3);
  window.tick(3.2);
  window.dragPress(2, 0, 3.3, false);
  window.dragPress(2, 6, 3.4, false);
  expect(made.at().x).toEqual(56);
  window.dragPress(2, 10, 3.5, false);
  expect(made.at().x).toEqual(60);
}

@thread(main)
test "off its place, a view goes over those beside it, and what it's in too, but an overlay keeps its order" {
  const made = card((card: View): View => Overlay({ children: Array<View>(
    Column({ children: Array<View>(Row({ children: Array<View>(
      Show({ when: () => true, child: move (): View => Text({ value: () => "Shown" }) }),
      card,
      Text({ value: () => "Beside" })
    ) }), Text({ value: () => "Below" })) }),
    Text({ value: () => "Over" })
  ) }), home());
  let window = made.window();
  window.dragPress(4, 0, 1, false);
  window.dragPress(4, 30, 1.1, false);
  window.dragPress(4, 40, 1.2, false);
  window.dragPress(4, 40, 1.5, true);
  window.tick(2);
  window.tick(2.4);
  expect(made.log.takeStarting(Array<String>("stack"))).toEqual("stack 4 over all\nstack 3 over all\nstack 4 over 10\nstack 3 under 8");
}

@thread(main)
test "aimed again at every frame, a view keeps moving" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const wide = rt.signal(f32(100));
  const content: View = Column({ children: Array<View>(Row({
    style: move () => Style({ width: Length.fixed(wide.get()), height: Length.fixed(20) }),
    box: move (): Box => Box({ rotate: wide.get() - 100 }),
  })) });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  log.clear();
  let window = host.windows[0];
  let frame = 1;
  while (frame < 5) {
    app.animate((): void => wide.set(100 + 20 * f32(frame)), Animation({ duration: 0.2, curve: Curve.spring(0) }));
    host.runLater();
    window.tick(1 + f64(frame) / 60);
    frame = frame + 1;
  }
  expect(log.takeStarting(Array<String>("frame", "turn"))).toEqual("frame 2 = 0,0 100x20\nframe 2 = 0,0 104x20\nturn 2 = 100%, 4\nframe 2 = 0,0 113x20\nturn 2 = 100%, 13\nframe 2 = 0,0 126x20\nturn 2 = 100%, 26");
}
