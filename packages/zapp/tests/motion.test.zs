// The spring by itself, against the same spring worked out a millionth of a
// second at a time, and what moves under one in a window.
import { expect } from "std/test";
import math from "std/math";
import { Length, Style } from "layout";
import { View } from "../src/mount.zs";
import { Column, Each, Row, Show, Text } from "../src/view.zs";
import { Animation, Box, Curve, Enter, ImageSource } from "../src/host.zs";
import { Icon } from "../src/icon.zs";
import { Signal } from "signals";
import { App, Tray } from "../src/zapp.zs";
import { Window } from "../src/window.zs";
import { Swing } from "../src/motion.zs";
import { Log, RecordingHost } from "./recording.zs";

function shown(bounce: f64, time: f64): String {
  const swing = Swing.after(time, Animation({ duration: 0.3, curve: Curve.spring(bounce) }));
  return `${i32(math.trunc(swing.away(100, 250) * 10))} ${i32(math.trunc(swing.going(100, 250)))}`;
}

test "a spring is where a real one would be, as fast as it would be" {
  expect(shown(0, 0)).toEqual("1000 250");
  expect(shown(0, 0.1)).toEqual("411 -573");
  expect(shown(0, 0.3)).toEqual("15 -27");
  expect(shown(0.5, 0.1)).toEqual("159 -894");
  expect(shown(0.5, 0.2)).toEqual("-150 120");
  expect(shown(0.9, 0.2)).toEqual("-464 1113");
  // No bounce below 0, and one that ends above 0.9.
  expect(shown(-1, 0.1)).toEqual(shown(0, 0.1));
  expect(shown(1, 0.2)).toEqual(shown(0.9, 0.2));
  expect(`${f64(Swing.after(0, Animation({ duration: 0, curve: Curve.spring(0.5) })).away(100, 250))}`).toEqual("0");
}

@thread(main)
test "under a spring, a view passes its place, comes back, and stays" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const wide = rt.signal(false);
  const content: View = Column({
    children: Array<View>(Row({ style: move () => Style({ width: wide.get() ? Length.fixed(200) : Length.fixed(100), height: Length.fixed(20) }) })),
  });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  log.clear();
  app.animate((): void => wide.set(true), Animation({ duration: 0.4, curve: Curve.spring(0.5) }));
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.1);
  window.tick(10.25);
  window.tick(10.4);
  window.tick(12);
  expect(log.takeStarting(Array<String>("frame", "ticks"))).toEqual("ticks\nframe 2 = 0,0 100x20\nframe 2 = 0,0 165x20\nframe 2 = 0,0 216x20\nframe 2 = 0,0 199x20\nframe 2 = 0,0 200x20\nticks end");
}

@thread(main)
test "turned back on its way, a spring keeps its speed" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const wide = rt.signal(false);
  const content: View = Column({
    children: Array<View>(Row({ style: move () => Style({ width: wide.get() ? Length.fixed(200) : Length.fixed(100), height: Length.fixed(20) }) })),
  });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  const how = Animation({ duration: 0.4, curve: Curve.spring(0) });
  app.animate((): void => wide.set(true), how);
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.1);
  log.clear();
  app.animate((): void => wide.set(false), how);
  host.runLater();
  window.tick(10.1);
  window.tick(10.12);
  window.tick(10.2);
  window.tick(12);
  // It goes on growing for a moment, as a thing with some speed does.
  expect(log.takeStarting(Array<String>("frame", "ticks"))).toEqual("frame 2 = 0,0 147x20\nframe 2 = 0,0 153x20\nframe 2 = 0,0 136x20\nframe 2 = 0,0 100x20\nticks end");
}

@thread(main)
test "under a spring, a box's scale and turn step to it, and its opacity and colors ease" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const on = rt.signal(false);
  const content: View = Column({
    box: move (): Box => Box({ opacity: on.get() ? 0.5 : 1, scale: on.get() ? 2 : 1, rotate: on.get() ? 90 : 0, transition: Animation({ duration: 0.4, curve: Curve.spring(0.5) }) }),
    children: Array<View>(Text({ value: () => "Hello" })),
  });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  log.clear();
  on.set(true);
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.1);
  window.tick(10.25);
  on.set(false);
  host.runLater();
  window.tick(10.25);
  window.tick(10.3);
  window.tick(12);
  expect(log.takeStarting(Array<String>("box", "turn", "ticks"))).toEqual("box 1 = clear, border 0 separator, radius 0, shadow none, opacity 50%, animated 400ms ease out\nticks\nturn 1 = 165%, 58\nturn 1 = 216%, 104\nbox 1 = clear, border 0 separator, radius 0, shadow none, animated 400ms ease out\nturn 1 = 187%, 78\nturn 1 = 100%, 0\nticks end");
}

@thread(main)
test "what shrinks out under a spring is gone the first time it shuts" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const open = rt.signal(true);
  const content: View = Column({
    children: Array<View>(
      Show({ when: move () => open.get(), child: (): View => Column({ children: Array<View>(Text({ value: () => "Details" })) }) }),
      Text({ value: () => "Below" })
    ),
  });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  log.clear();
  app.animate((): void => open.set(false), Animation({ duration: 0.4, curve: Curve.spring(0.5) }));
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.1);
  window.tick(10.25);
  window.tick(10.4);
  window.tick(12);
  expect(log.takeStarting(Array<String>("frame", "remove", "ticks"))).toEqual("ticks\nframe 3 = 0,0 100x20\nframe 2 = 0,20 100x20\nframe 3 = 0,0 100x7\nframe 2 = 0,7 100x20\nframe 3 = 0,0 100x0\nframe 2 = 0,-3 100x20\nremove 3 4\nframe 2 = 0,0 100x20\nframe 2 = 0,0 100x20\nticks end");
}

@thread(main)
test "a covered window's spring is there at once" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const on = rt.signal(false);
  const content: View = Column({
    box: move (): Box => Box({ scale: on.get() ? 2 : 1, transition: Animation({ duration: 0.4, curve: Curve.spring(0.5) }) }),
    children: Array<View>(Text({ value: () => "Hello" })),
  });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  host.runLater();
  host.windows[0].cover();
  log.clear();
  on.set(true);
  host.runLater();
  expect(log.takeStarting(Array<String>("box", "turn", "ticks"))).toEqual("box 1 = clear, border 0 separator, radius 0, shadow none, animated 400ms ease out\nturn 1 = 200%, 0");
}

// A row 100 wide, 200 once `wide`.
@thread(main)
function widens(wide: Signal<boolean>): View {
  return Row({ style: move () => Style({ width: wide.get() ? Length.fixed(200) : Length.fixed(100), height: Length.fixed(20) }) });
}

function linear(duration: f64): Animation {
  return Animation({ duration: duration, curve: Curve.linear });
}

@thread(main)
function inSteps(watched: boolean): String {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const asked = rt.signal(false);
  const wide = rt.signal(false);
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: Column({ children: Array<View>(widens(wide)) }) }));
  const live = app;
  if (watched) rt.watch<boolean>(move () => asked.get(), move (before: boolean, now: boolean): void => live.animate((): void => wide.set(now), linear(0.4)));
  else rt.effect(move (): void => {
    const now = asked.get();
    live.animate((): void => wide.set(now), linear(0.4));
  });
  host.runLater();
  host.runLater();
  log.clear();
  asked.set(true);
  host.runLater();
  log.add("next settle");
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.2);
  window.tick(10.4);
  return log.takeStarting(Array<String>("next settle", "frame", "ticks"));
}

@thread(main)
test "animate in a watch or an effect moves what it writes in steps, from the next settle" {
  const steps = "next settle\nticks\nframe 2 = 0,0 100x20\nframe 2 = 0,0 150x20\nframe 2 = 0,0 200x20\nticks end";
  expect(inSteps(true)).toEqual(steps);
  expect(inSteps(false)).toEqual(steps);
}

// `asked` widens the first row. A watch of it widens the second with a plain
// write, and the third with animate() over 0.2 s.
@thread(main)
function besideWatch(animated: boolean): String {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const asked = rt.signal(false);
  const plain = rt.signal(false);
  const moved = rt.signal(false);
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: Column({ children: Array<View>(widens(asked), widens(plain), widens(moved)) }) }));
  const live = app;
  rt.watch<boolean>(move () => asked.get(), move (before: boolean, now: boolean): void => {
    live.animate((): void => moved.set(now), linear(0.2));
    plain.set(now);
  });
  host.runLater();
  log.clear();
  if (animated) app.animate((): void => asked.set(true), linear(0.4));
  else asked.set(true);
  host.runLater();
  host.runLater();
  let window = host.windows[0];
  window.tick(10);
  window.tick(10.1);
  window.tick(10.2);
  window.tick(10.4);
  return log.takeStarting(Array<String>("frame", "ticks"));
}

@thread(main)
test "what else changes as a watch animates shows as it would without it" {
  // At once, both the row `asked` widens and the one the watch does.
  expect(besideWatch(false)).toEqual("frame 2 = 0,0 200x20\nframe 3 = 0,20 200x20\nticks\nframe 4 = 0,40 100x20\nframe 4 = 0,40 150x20\nframe 4 = 0,40 200x20\nticks end");
  // Over the settle's own 0.4 s.
  expect(besideWatch(true)).toEqual("ticks\nframe 2 = 0,0 100x20\nframe 3 = 0,20 100x20\nframe 4 = 0,40 100x20\nframe 2 = 0,0 125x20\nframe 3 = 0,20 125x20\nframe 4 = 0,40 150x20\nframe 2 = 0,0 150x20\nframe 3 = 0,20 150x20\nframe 4 = 0,40 200x20\nframe 2 = 0,0 200x20\nframe 3 = 0,20 200x20\nticks end");
}

@thread(main)
test "animate in a watch moves every window and the tray's panel, and in them only what it writes" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const asked = rt.signal(false);
  const wide = rt.signal(false);
  const inPanel = wide;
  const shown = rt.signal(false);
  app.open(Window({ title: () => "One", width: 300, height: 200, content: Column({ children: Array<View>(widens(wide), widens(asked)) }) }));
  app.open(Window({ title: () => "Two", width: 300, height: 200, content: Column({ children: Array<View>(widens(wide), widens(asked)) }) }));
  app.tray(Tray({ icon: () => ImageSource.icon(Icon.bolt), panel: move () => widens(inPanel), panelOpen: shown }));
  host.trays[0].click(false);
  const live = app;
  rt.watch<boolean>(move () => asked.get(), move (before: boolean, now: boolean): void => live.animate((): void => wide.set(now), linear(0.4)));
  host.runLater();
  log.clear();
  asked.set(true);
  host.runLater();
  host.runLater();
  const looks = Array<String>("frame", "size", "ticks");
  expect(log.takeStarting(in looks)).toEqual("frame 3 = 0,20 200x20\nframe 3 = 0,20 200x20\nticks\nticks\nsize 2 = 200x20\nticks");
  for (const each of host.windows) {
    let window = each;
    window.tick(10);
    window.tick(10.2);
    window.tick(10.4);
    expect(log.takeStarting(in looks)).toEqual("frame 2 = 0,0 100x20\nframe 2 = 0,0 150x20\nframe 2 = 0,0 200x20\nticks end");
  }
  match (host.trays[0].window) {
    some(found) => {
      let panel = found;
      panel.tick(10);
      panel.tick(10.2);
      panel.tick(10.4);
      expect(log.takeStarting(in looks)).toEqual("frame 3 = 0,0 100x20\nframe 3 = 0,0 150x20\nframe 3 = 0,0 200x20\nticks end");
    }
    none => expect("no window").toEqual("the panel's");
  }
}

@thread(main)
test "animate in a watch has what Show and Each add come in, and leave, by their enter" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const asked = rt.signal(false);
  const open = rt.signal(false);
  const items = rt.signal(Array<String>());
  const content: View = Column({
    children: Array<View>(
      Show({ when: move () => open.get(), enter: Enter({ opacity: 0, y: 8 }), child: (): View => Text({ value: () => "Details" }) }),
      Each<String>({ items: move () => items.get(), enter: Enter({ opacity: 0, x: 8 }), key: (in item) => copy item, view: (item) => Text({ value: move () => item() }) })
    ),
  });
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
  const live = app;
  rt.watch<boolean>(move () => asked.get(), move (before: boolean, now: boolean): void => live.animate((): void => {
    open.set(now);
    items.set(now ? Array<String>("One") : Array<String>());
  }, linear(0.4)));
  host.runLater();
  const looks = Array<String>("frame", "opacity", "remove", "ticks");
  log.clear();
  let window = host.windows[0];
  asked.set(true);
  host.runLater();
  host.runLater();
  window.tick(10);
  window.tick(10.2);
  window.tick(10.4);
  expect(log.takeStarting(in looks)).toEqual("opacity 2 = 0%\nopacity 3 = 0%\nframe 2 = 0,8 100x20\nframe 3 = 8,20 100x20\nticks\nopacity 2 = 100%, animated 400ms linear\nframe 2 = 0,8 100x20\nopacity 3 = 100%, animated 400ms linear\nframe 3 = 8,20 100x20\nframe 2 = 0,4 100x20\nframe 3 = 4,20 100x20\nframe 2 = 0,0 100x20\nframe 3 = 0,20 100x20\nticks end");
  asked.set(false);
  host.runLater();
  host.runLater();
  window.tick(11);
  window.tick(11.2);
  window.tick(11.4);
  expect(log.takeStarting(in looks)).toEqual("ticks\nopacity 2 = 0%, animated 400ms linear\nopacity 3 = 0%, animated 400ms linear\nframe 2 = 0,0 100x20\nframe 3 = 0,20 100x20\nframe 2 = 0,4 100x20\nframe 3 = 4,20 100x20\nframe 2 = 0,8 100x20\nframe 3 = 8,20 100x20\nremove 2\nremove 3\nticks end");
}
