// What a Canvas draws, when, and what it hears of the pointer.

import { thread } from "std/thread";
import { expect } from "std/test";
import math from "math.h";
import { Length, Size } from "layout";
import { App, Canvas, CanvasContext, Color, Column, ImageSource, LineCap, LineJoin, PointerEvent, Show, TextAlign, Theme, View } from "../src/zapp.zs";
import { Window } from "../src/window.zs";
import { PointerMove } from "../src/host.zs";
import { Log, RecordingHost } from "./recording.zs";

const pi: f32 = 3.1415927;

// What a window logs for a canvas that `draw` draws.
@thread(main)
function drawn(draw: @thread(main) (ctx: CanvasContext, size: Size) => void): String {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const canvas: View = Canvas({ draw: draw });   // 300 by 150 in a column, as before it's laid out
  app.open(Window({ title: () => "Main", width: 400, height: 300, content: Column({ children: Array<View>(canvas) }) }));
  host.runLater();
  return log.takeStarting(Array<String>("picture"));
}

@thread(main)
test "a picture has what was drawn, in the canvas' points, each in the style it had then" {
  const seen = drawn((ctx, size) => {
    ctx.fillRect(10, 20, 30, 40);
    ctx.fillStyle = Color.accent;
    ctx.globalAlpha = 0.5;
    ctx.fillRect(40, 60, -30, -40);
    ctx.globalAlpha = 1;
    ctx.beginPath();
    ctx.moveTo(0, 0);
    ctx.lineTo(size.width, 0);
    ctx.quadraticCurveTo(300, 90, 0, 90);
    ctx.closePath();
    ctx.fill();
    ctx.strokeStyle = Color.danger;
    ctx.lineWidth = 2;
    ctx.lineCap = LineCap.round;
    ctx.lineJoin = LineJoin.bevel;
    ctx.stroke();
  });
  expect(seen).toEqual("picture 2:\n  rect 10,20 30x40 label\n  rect 10,20 30x40 accent 0.5\n  fill accent: move 0,0 line 300,0 curve 300,60 200,90 0,90 close\n  stroke 2 round bevel danger: move 0,0 line 300,0 curve 300,60 200,90 0,90 close");
}

@thread(main)
test "a transform is in what's drawn after it, until restore" {
  const seen = drawn((ctx, size) => {
    ctx.save();
    ctx.translate(100, 50);
    ctx.scale(2, 2);
    ctx.fillRect(1, 1, 10, 10);
    ctx.rotate(pi / 2);
    ctx.beginPath();
    ctx.arc(10, 0, 5, 0, pi * 2);
    ctx.stroke();
    ctx.fillStyle = Color.danger;
    ctx.restore();
    ctx.fillRect(1, 1, 10, 10);
  });
  expect(seen).toEqual("picture 2:\n  rect 102,52 20x20 label\n  stroke 2 butt miter label: move 100,80 arc 100,70 10 1.57 6.28\n  rect 1,1 10x10 label");
}

// A circle drawn twice as wide is an ellipse, and so is the pen.
@thread(main)
test "stretched one way, an arc is curves and a line keeps its pen's shape" {
  const seen = drawn((ctx, size) => {
    ctx.scale(2, 1);
    ctx.beginPath();
    ctx.arc(10, 10, 10, 0, pi / 2);
    ctx.stroke();
  });
  expect(seen).toEqual("picture 2:\n  stroke 1 butt miter [2 0 0 1 0,0] label: move 40,10 curve 40,15.52 31.05,20 20,20");
}

@thread(main)
test "an arc goes the web's way around" {
  const seen = drawn((ctx, size) => {
    ctx.arc(0, 0, 10, 0, pi * 5);
    ctx.fill();
    ctx.beginPath();
    ctx.arc(0, 0, 10, pi / 2, 0);
    ctx.fill();
    ctx.beginPath();
    ctx.arc(0, 0, 10, 0, pi / 2, true);
    ctx.fill();
    ctx.beginPath();
    ctx.moveTo(50, 0);
    ctx.arc(0, 0, 10, 0, pi);
    ctx.fill();
  });
  expect(seen).toEqual("picture 2:\n  fill label: move 10,0 arc 0,0 10 0 6.28\n  fill label: move 0,10 arc 0,0 10 1.57 4.71\n  fill label: move 10,0 arc 0,0 10 0 -4.71\n  fill label: move 50,0 line 10,0 arc 0,0 10 0 3.14");
}

@thread(main)
test "rounded corners fit in half the shorter side" {
  const seen = drawn((ctx, size) => {
    ctx.roundRect(0, 0, 40, 20, 99);
    ctx.fill();
    ctx.beginPath();
    ctx.roundRect(0, 0, 40, 20, 0);
    ctx.fill();
  });
  expect(seen).toEqual("picture 2:\n  fill label: move 10,0 line 30,0 arc 30,10 10 -1.57 1.57 line 40,10 arc 30,10 10 0 1.57 line 10,20 arc 10,10 10 1.57 1.57 line 0,10 arc 10,10 10 3.14 1.57 close\n  fill label: move 0,0 line 40,0 line 40,20 line 0,20 close");
}

@thread(main)
test "a clip ends with its restore, or with the picture" {
  const seen = drawn((ctx, size) => {
    ctx.save();
    ctx.rect(0, 0, 10, 10);
    ctx.clip();
    ctx.clip();
    ctx.restore();
    ctx.restore();   // one too many does nothing
    ctx.save();
    ctx.clip();
  });
  expect(seen).toEqual("picture 2:\n  clip: move 0,0 line 10,0 line 10,10 line 0,10 close\n  clip: move 0,0 line 10,0 line 10,10 line 0,10 close\n  unclip\n  unclip\n  clip: move 0,0 line 10,0 line 10,10 line 0,10 close\n  unclip");
}

@thread(main)
test "texts start, center and end at their place, and images take a size or their own" {
  const seen = drawn((ctx, size) => {
    ctx.fillText("four", 100, 20);
    ctx.textAlign = TextAlign.center;
    ctx.fillText("four", 100, 20);
    ctx.textAlign = TextAlign.trailing;
    ctx.fillText("four", 100, 20);
    ctx.drawImage(ImageSource.file("cat.png"), 1, 2);
    ctx.drawImage(ImageSource.file("cat.png"), 1, 2, 30, 40);
    ctx.fillRect(0, 0, ctx.measureText("four").width, 1);
  });
  expect(seen).toEqual("picture 2:\n  text four at 100,20 label\n  text four at 80,20 label\n  text four at 60,20 label\n  image cat.png at 1,2 label\n  image cat.png at 1,2 30x40 label\n  rect 0,0 40x1 label");
}

// Cairo draws nothing more once it was given one of those.
@thread(main)
test "what isn't finite, or flat, is left out" {
  const seen = drawn((ctx, size) => {
    const none: f32 = 0;
    const nan = none / none;
    ctx.fillRect(nan, 0, 10, 10);
    ctx.translate(nan, 0);
    ctx.moveTo(0, 0);
    ctx.lineTo(1 / none, 0);
    ctx.fill();
    ctx.lineWidth = 0;
    ctx.strokeRect(0, 0, 10, 10);
    ctx.lineWidth = 1;
    ctx.save();
    ctx.scale(0, 1);
    ctx.strokeRect(0, 0, 10, 10);
    ctx.fillText("four", 0, 0);
    ctx.restore();
    ctx.fillRect(1, 2, 3, 4);
  });
  expect(seen).toEqual("picture 2:\n  rect 1,2 3x4 label");
}

@thread(main)
test "it draws again when a signal it read changes, and for the size layout gives it" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const tall = rt.signal(f32(50));
  const shade = rt.signal(Color.accent);
  const content: View = Canvas({
    height: move () => Length.fixed(tall.get()),
    draw: move (ctx, size) => {
      ctx.fillStyle = shade.get();
      ctx.fillRect(0, 0, size.width, size.height);
    },
  });
  app.open(Window({ title: () => "Main", width: 400, height: 300, content: Column({ children: Array<View>(content) }) }));
  host.runLater();
  expect(log.takeStarting(Array<String>("picture"))).toEqual("picture 2:\n  rect 0,0 300x150 accent\npicture 2:\n  rect 0,0 300x50 accent");
  shade.set(Color.danger);
  host.runLater();
  expect(log.takeStarting(Array<String>("picture"))).toEqual("picture 2:\n  rect 0,0 300x50 danger");
  tall.set(80);
  host.runLater();
  expect(log.takeStarting(Array<String>("picture"))).toEqual("picture 2:\n  rect 0,0 300x80 danger");
  tall.set(0);   // nothing to draw in
  host.runLater();
  expect(log.takeStarting(Array<String>("picture"))).toEqual("");
}

@thread(main)
test "its colors are the theme's, also when that changes" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const warm = rt.signal(false);
  app.theme(move () => Theme({ accent: warm.get() ? Color.warning : Color.success }));
  const content: View = Canvas({
    draw: (ctx, size) => {
      ctx.fillStyle = Color.accent;
      ctx.strokeStyle = Color.danger;
      ctx.fillRect(0, 0, 10, 10);
      ctx.strokeRect(0, 0, 10, 10);
    },
  });
  app.open(Window({ title: () => "Main", width: 400, height: 300, content: Column({ children: Array<View>(content) }) }));
  host.runLater();
  const first = log.takeStarting(Array<String>("picture"));
  expect(first.contains("rect 0,0 10x10 success")).toEqual(true);
  expect(first.contains("danger")).toEqual(true);   // one the theme doesn't set
  warm.set(true);
  host.runLater();
  expect(log.takeStarting(Array<String>("picture")).contains("rect 0,0 10x10 warning")).toEqual(true);
}

@thread(main)
test "animating, it draws at every tick with the seconds since, and with Reduce Motion on too" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const plays = rt.signal(false);
  const content: View = Canvas({
    animating: move () => plays.get(),
    draw: (ctx, size) => ctx.fillRect(f32(ctx.time), 0, 1, 1),
  });
  app.open(Window({ title: () => "Main", width: 400, height: 300, content: content }));
  host.runLater();
  let window = host.windows[0];
  window.cover();
  log.clear();
  plays.set(true);
  host.runLater();
  window.tick(10);
  window.tick(10.5);
  window.tick(12);
  expect(log.takeStarting(Array<String>("picture", "ticks"))).toEqual("ticks\npicture 1:\n  rect 0,0 1x1 label\npicture 1:\n  rect 0.5,0 1x1 label\npicture 1:\n  rect 2,0 1x1 label");
  plays.set(false);
  host.runLater();
  window.tick(13);
  window.tick(14);
  expect(log.takeStarting(Array<String>("picture", "ticks"))).toEqual("picture 1:\n  rect 0,0 1x1 label\nticks end");
}

@thread(main)
test "one taken out while it animates ends the ticks" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const shown = rt.signal(true);
  const show: View = Show({ when: move () => shown.get(), child: () => playing() });
  app.open(Window({ title: () => "Main", width: 400, height: 300, content: Column({ children: Array<View>(show) }) }));
  host.runLater();
  let window = host.windows[0];
  window.tick(1);
  shown.set(false);
  host.runLater();
  log.clear();
  window.tick(2);
  window.tick(3);
  expect(log.takeStarting(Array<String>("picture", "ticks"))).toEqual("ticks end");
}

@thread(main)
function playing(): View {
  return Canvas({ animating: () => true, draw: (ctx, size) => ctx.fillRect(f32(ctx.time), 0, 1, 1) });
}

@thread(main)
class Heard {
  lines: String;

  function add(in what: String, event: PointerEvent): void {
    let own = this;
    own.lines = `${this.lines}${what} ${f64(event.x)},${f64(event.y)}${event.pressed ? " held" : ""}; `;
  }
}

@thread(main)
test "the pointer leaves once it's let go, however far it went" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const heard = new Heard({ lines: "" });
  const content: View = Canvas({
    draw: (ctx, size) => {},
    onPointerDown: move (event) => heard.add("down", event),
    onPointerMove: move (event) => heard.add("move", event),
    onPointerUp: move (event) => heard.add("up", event),
    onPointerLeave: move (event) => heard.add("leave", event),
  });
  app.open(Window({ title: () => "Main", width: 400, height: 300, content: content }));
  host.runLater();
  const window = host.windows[0];
  const at = PointerEvent({ x: 5, y: 5, button: 0, pressed: false, shift: false, command: false, option: false, control: false });
  const past = PointerEvent({ ...at, x: -5 });
  window.hover(1, PointerMove.move, at);
  window.hover(1, PointerMove.down, PointerEvent({ ...at, pressed: true }));
  window.hover(1, PointerMove.leave, past);
  window.hover(1, PointerMove.move, PointerEvent({ ...past, pressed: true }));
  window.hover(1, PointerMove.up, past);
  window.hover(1, PointerMove.leave, past);
  window.hover(1, PointerMove.move, at);
  window.hover(1, PointerMove.leave, past);
  expect(heard.lines).toEqual("move 5,5; down 5,5 held; move -5,5 held; up -5,5; leave -5,5; move 5,5; leave -5,5; ");
}
