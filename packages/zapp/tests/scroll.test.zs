// A Scroll that goes sideways, as an editor's row of tabs does, and views that
// come into view.
import { expect } from "std/test";
import { Length, Style } from "layout";
import { Signal } from "signals";
import { Animation, Curve } from "../src/host.zs";
import { View } from "../src/mount.zs";
import { Column, Each, Overlay, Row, Scroll, ScrollAnchor, ScrollAxis, Show, Text } from "../src/view.zs";
import { App } from "../src/zapp.zs";
import { Window } from "../src/window.zs";
import { Log, RecordingHost, RecordingWindow } from "./recording.zs";

const least: f32 = 120;
const most: f32 = 200;

// As wide as the tabs before the shown one, or after it.
@thread(main)
function space(tabs: Signal<Array<i32>>, shown: Signal<i32>, after: boolean): View {
  return Row({
    style: move () => {
      const all = tabs.get();
      let before: usize = 0;
      while (before < all.length && all[before] != shown.get()) {
        before = before + 1;
      }
      const count: usize = after ? (before < all.length ? all.length - before - 1 : 0) : before;
      return Style({ width: Length.grow(f32(count)), minWidth: least * f32(count), maxWidth: most * f32(count) });
    },
  });
}

// The row of tabs, over the one that lights the shown tab when it's `lit`.
@thread(main)
function over(row: View, light: View, lit: boolean): View {
  if (!lit) return row;
  const fills = Style({ width: Length.grow(1), height: Length.grow(1) });
  return Overlay({ style: move () => fills, children: Array<View>(light, row) });
}

// A window 400 wide with tabs 1 to `count` in it, 26 high. Each shares the row,
// from 120 to 200 wide, and the one `shown` names comes into view.
@thread(main)
class Tabs {
  log: Log;
  host: RecordingHost;
  app: App;
  tabs: Signal<Array<i32>>;
  shown: Signal<i32>;
  title: Signal<String>;   // every tab's, which the tabs read with `shown`

  static function open(count: i32, shown: i32, lit: boolean = false, anchor: ScrollAnchor = ScrollAnchor.top): Tabs {
    const log = new Log({ lines: Array<String>() });
    const host = new RecordingHost(log);
    let app = App.withHost(host);
    const rt = app.runtime();
    let first = Array<i32>();
    let number: i32 = 1;
    while (number <= count) {
      first.push(number);
      number = number + 1;
    }
    const tabs = rt.signal(move first);
    const at = rt.signal(shown);
    const title = rt.signal("tab");
    const row: View = Row({
      style: () => Style({ width: Length.grow(1), height: Length.grow(1) }),
      children: Array<View>(Each<i32>({
        items: move () => tabs.get(),
        key: (in tab: i32) => `${tab}`,
        view: move (tab: @thread(main) () => i32): View => Row({
          style: () => Style({ width: Length.grow(1), minWidth: least, maxWidth: most, height: Length.grow(1) }),
          scrollIntoView: move () => title.get() != "" && at.get() == tab(),
          children: Array<View>(Text({ value: move () => title.get() })),
        }),
      })),
    });
    const light: View = Row({
      style: () => Style({ width: Length.grow(1), height: Length.grow(1) }),
      children: Array<View>(
        space(tabs, at, false),
        Row({ style: () => Style({ width: Length.grow(1), minWidth: least, maxWidth: most, height: Length.grow(1) }) }),
        space(tabs, at, true),
      ),
    });
    const content: View = Scroll({
      axis: ScrollAxis.horizontal,
      anchor: anchor,
      height: () => Length.fixed(26),
      content: over(row, light, lit),
    });
    app.open(Window({ title: () => "Main", width: 400, height: 300, content: content }));
    host.runLater();
    return new Tabs({ log: log, host: host, app: app, tabs: tabs, shown: at, title: title });
  }

  function window(): RecordingWindow {
    return this.host.windows[0];
  }

  function scroll(view: usize, place: f32): void {
    const window = this.window();
    window.scroll(view, place);
  }

  function resize(width: f32, height: f32): void {
    const window = this.window();
    window.resize(width, height);
  }

  // What was asked of the scroll, and its content's frames.
  function took(): String {
    let log = this.log;
    return log.takeStarting(Array<String>("scroll 1", "frame 1 ", "frame 2 "));
  }
}

function numbers(from: i32, to: i32): Array<i32> {
  let all = Array<i32>();
  let number = from;
  while (number <= to) {
    all.push(number);
    number = number + 1;
  }
  return all;
}

@thread(main)
test "a sideways scroll's content fills it, and overflows once what grows is down to its minWidth" {
  let few = Tabs.open(3, 1);
  expect(few.log.takeStarting(Array<String>("scroll", "frame"))).toEqual("scroll 1 in 0 across\nscroll content 2 in 1\nframe 1 = 0,0 400x26\nframe 2 = 0,0 400x26\nframe 3 = 0,0 400x26\nframe 4 = 0,0 133x26\nframe 5 = 0,0 100x20\nframe 6 = 133,0 134x26\nframe 7 = 0,0 100x20\nframe 8 = 267,0 133x26\nframe 9 = 0,0 100x20");
  few.tabs.set(numbers(1, 5));
  few.host.runLater();
  expect(few.took()).toEqual("frame 2 = 0,0 600x26");
  few.resize(700, 300);
  expect(few.took()).toEqual("frame 1 = 0,0 700x26\nframe 2 = 0,0 700x26");
}

@thread(main)
test "views that fit their content keep its width in a sideways scroll" {
  const log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  let texts = Array<View>();
  while (texts.length < 6) {
    texts.push(Text({ value: () => "a name" }));
  }
  const content: View = Scroll({ axis: ScrollAxis.horizontal, content: Row({ gap: () => f32(10), children: texts }) });
  app.open(Window({ title: () => "Main", width: 400, height: 300, content: content }));
  host.runLater();
  let all = log;
  expect(all.takeStarting(Array<String>("frame 2 ", "frame 4 ", "frame 9 "))).toEqual("frame 2 = 0,0 650x300\nframe 4 = 0,0 100x20\nframe 9 = 550,0 100x20");
}

@thread(main)
test "scrolled sideways, what shows stays put as tabs come and go before it, over a second row too" {
  const rows = Array<boolean>(false, true);
  for (const lit of rows) {
    let tabs = Tabs.open(8, 1, lit);
    tabs.scroll(1, 300);
    tabs.log.clear();
    tabs.tabs.set(numbers(0, 8));
    tabs.host.runLater();
    expect(tabs.took()).toEqual("frame 2 = 0,0 1080x26\nscroll 1 to 420");
    tabs.tabs.set(numbers(1, 8));
    tabs.host.runLater();
    expect(tabs.took()).toEqual("frame 2 = 0,0 960x26\nscroll 1 to 300");
    tabs.tabs.set(numbers(1, 12));
    tabs.host.runLater();
    expect(tabs.took()).toEqual("frame 2 = 0,0 1440x26");
  }
}

@thread(main)
test "a sideways scroll anchored at its end starts there and stays there" {
  let tabs = Tabs.open(5, 0, false, ScrollAnchor.bottom);
  expect(tabs.took()).toEqual("scroll 1 in 0 across\nframe 1 = 0,0 400x26\nframe 2 = 0,0 600x26\nscroll 1 to 200");
  tabs.tabs.set(numbers(1, 6));
  tabs.host.runLater();
  expect(tabs.took()).toEqual("frame 2 = 0,0 720x26\nscroll 1 to 320");
}

@thread(main)
test "a view comes into view as its scrollIntoView turns true, by as little as it takes, and then the user can scroll away" {
  let tabs = Tabs.open(8, 5);
  expect(tabs.took()).toEqual("scroll 1 in 0 across\nframe 1 = 0,0 400x26\nframe 2 = 0,0 960x26\nscroll 1 to 200");
  tabs.shown.set(4);   // 360 to 480 shows
  tabs.host.runLater();
  expect(tabs.took()).toEqual("");
  tabs.shown.set(2);
  tabs.host.runLater();
  expect(tabs.took()).toEqual("scroll 1 to 120");
  tabs.shown.set(8);
  tabs.host.runLater();
  expect(tabs.took()).toEqual("scroll 1 to 560");
  tabs.scroll(1, 0);
  tabs.title.set("another");   // it reads this too, and is still true
  tabs.host.runLater();
  expect(tabs.took()).toEqual("");
}

@thread(main)
test "a tab that opens comes into view once it has its place" {
  let tabs = Tabs.open(4, 1);
  tabs.log.clear();
  tabs.tabs.set(numbers(1, 9));
  tabs.shown.set(9);
  tabs.host.runLater();
  expect(tabs.took()).toEqual("frame 2 = 0,0 1080x26\nscroll 1 to 680");
}

@thread(main)
test "what's to come into view waits until the scroll has room to show it" {
  let tabs = Tabs.open(8, 1);
  tabs.resize(0, 300);
  tabs.shown.set(6);
  tabs.host.runLater();
  tabs.log.clear();
  tabs.resize(400, 300);
  expect(tabs.took()).toEqual("frame 1 = 0,0 400x26\nscroll 1 to 320");
}

@thread(main)
test "under an animation a scroll glides to what comes into view, with the animation's own steps" {
  let tabs = Tabs.open(8, 1);
  tabs.log.clear();
  const shown = tabs.shown;
  tabs.app.animate((): void => shown.set(8), Animation({ duration: 0.4, curve: Curve.linear }));
  tabs.host.runLater();
  expect(tabs.took()).toEqual("");
  let window = tabs.window();
  window.tick(10);
  window.tick(10.1);
  tabs.title.set("another");   // a settle on the way leaves it going
  tabs.host.runLater();
  window.tick(10.2);
  window.tick(10.4);
  expect(tabs.log.takeStarting(Array<String>("scroll 1", "ticks"))).toEqual("scroll 1 to 0\nscroll 1 to 140\nscroll 1 to 280\nscroll 1 to 560\nticks end");
}

@thread(main)
test "the user scrolling ends a glide where they are" {
  let tabs = Tabs.open(8, 1);
  const shown = tabs.shown;
  tabs.app.animate((): void => shown.set(8), Animation({ duration: 0.4, curve: Curve.linear }));
  tabs.host.runLater();
  let window = tabs.window();
  window.tick(10);
  window.tick(10.1);
  window.tick(10.2);
  tabs.log.clear();
  window.scroll(1, 30);
  window.tick(10.3);
  expect(tabs.log.takeStarting(Array<String>("scroll 1", "ticks"))).toEqual("ticks end");
}

@thread(main)
test "tabs that close at the end under an animation leave the scroll room to glide back" {
  let tabs = Tabs.open(8, 8);
  tabs.log.clear();
  const all = tabs.tabs;
  tabs.app.animate((): void => all.set(numbers(1, 7)), Animation({ duration: 0.4, curve: Curve.linear }));
  tabs.host.runLater();
  let window = tabs.window();
  expect(tabs.took()).toEqual("");   // still 960 long
  window.tick(10);
  window.tick(10.2);
  window.tick(10.4);
  expect(tabs.took()).toEqual("scroll 1 to 560\nscroll 1 to 500\nscroll 1 to 440\nframe 2 = 0,0 840x26");
}

@thread(main)
test "under an animation what shows stays put at each step as a tab comes before it" {
  let tabs = Tabs.open(8, 99);
  tabs.scroll(1, 300);
  tabs.log.clear();
  const all = tabs.tabs;
  tabs.app.animate((): void => all.set(numbers(0, 8)), Animation({ duration: 0.4, curve: Curve.easeInOut }));
  tabs.host.runLater();
  let window = tabs.window();
  window.tick(10);
  window.tick(10.1);
  window.tick(10.3);
  window.tick(10.4);
  // Tab 4's view stays 60 from the scroll's left.
  expect(tabs.log.takeStarting(Array<String>("scroll 1", "frame 10 "))).toEqual("frame 10 = 360,0 120x26\nscroll 1 to 300\nframe 10 = 375,0 120x26\nscroll 1 to 315\nframe 10 = 465,0 120x26\nscroll 1 to 405\nframe 10 = 480,0 120x26\nscroll 1 to 420");
}

@thread(main)
function sized(wanted: Signal<i32>, height: f32, number: i32): View {
  return Row({ height: move () => Length.fixed(height), width: () => Length.fixed(300), scrollIntoView: move () => wanted.get() == number });
}

@thread(main)
test "a view in a vertical scroll comes into view, and the scroll it's in does too" {
  const log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const wanted = rt.signal(i32(0));
  const content: View = Scroll({ content: Column({ children: Array<View>(
    sized(wanted, 250, 1),
    sized(wanted, 500, 2),
    Scroll({ axis: ScrollAxis.horizontal, height: () => Length.fixed(40), content: Row({ children: Array<View>(sized(wanted, 40, 3), sized(wanted, 40, 4)) }) }),
  ) }) });
  app.open(Window({ title: () => "Main", width: 400, height: 300, content: content }));
  host.runLater();
  let all = log;
  const watched = Array<String>("scroll 1 to", "scroll 6 to");
  all.clear();
  wanted.set(2);   // longer than what shows: its start
  host.runLater();
  expect(all.takeStarting(in watched)).toEqual("scroll 1 to 250");
  wanted.set(4);
  host.runLater();
  expect(all.takeStarting(in watched)).toEqual("scroll 6 to 200\nscroll 1 to 490");
  wanted.set(1);
  host.runLater();
  expect(all.takeStarting(in watched)).toEqual("scroll 1 to 0");
}

// A scroll beside what comes and goes, 240 wide or 100 high.
@thread(main)
function besides(scroll: View, comes: Signal<boolean>, across: boolean): View {
  const shows: View = Show({ when: move () => comes.get(), child: () => Row({ width: () => Length.fixed(240), height: () => Length.fixed(100) }) });
  const all = Array<View>(scroll, shows);
  if (across) return Row({ children: all });
  return Column({ children: all });
}

@thread(main)
test "under an animation a scroll's content goes to its new width along with it, as what's beside it comes and goes" {
  const log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const comes = rt.signal(false);
  const tab: View = Row({ style: () => Style({ width: Length.grow(1), minWidth: least, height: Length.grow(1) }) });
  app.open(Window({ title: () => "Main", width: 400, height: 300, content: besides(Scroll({ axis: ScrollAxis.horizontal, content: tab }), comes, true) }));
  host.runLater();
  let window = host.windows[0];
  let all = log;
  const watched = Array<String>("frame 2 ", "frame 3 ", "frame 4 ");   // the scroll, its content and the tab
  all.clear();
  app.animate((): void => comes.set(true), Animation({ duration: 0.4, curve: Curve.linear }));
  host.runLater();
  window.tick(10);
  window.tick(10.2);
  host.runLater();
  window.tick(10.4);
  expect(all.takeStarting(in watched)).toEqual("frame 3 = 0,0 160x300\nframe 2 = 0,0 400x300\nframe 4 = 0,0 400x300\nframe 2 = 0,0 280x300\nframe 4 = 0,0 280x300\nframe 2 = 0,0 160x300\nframe 4 = 0,0 160x300");
  app.animate((): void => comes.set(false), Animation({ duration: 0.4, curve: Curve.linear }));
  host.runLater();
  window.tick(20);
  window.tick(20.2);
  window.tick(20.4);
  expect(all.takeStarting(in watched)).toEqual("frame 3 = 0,0 400x300\nframe 2 = 0,0 160x300\nframe 4 = 0,0 160x300\nframe 2 = 0,0 280x300\nframe 4 = 0,0 280x300\nframe 2 = 0,0 400x300\nframe 4 = 0,0 400x300");
}

@thread(main)
test "a scroll at its end stays there at each step as it gets lower and higher under an animation" {
  const log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const comes = rt.signal(false);
  const long: View = Row({ width: () => Length.fixed(300), height: () => Length.fixed(500) });
  app.open(Window({ title: () => "Main", width: 400, height: 300, content: besides(Scroll({ anchor: ScrollAnchor.bottom, content: long }), comes, false) }));
  host.runLater();
  let window = host.windows[0];
  let all = log;
  const watched = Array<String>("frame 2 ", "scroll 2 ");
  expect(all.takeStarting(in watched)).toEqual("scroll 2 in 1\nframe 2 = 0,0 400x300\nscroll 2 to 200");
  app.animate((): void => comes.set(true), Animation({ duration: 0.4, curve: Curve.linear }));
  host.runLater();
  window.tick(10);
  window.tick(10.2);
  window.tick(10.4);
  expect(all.takeStarting(in watched)).toEqual("frame 2 = 0,0 400x300\nscroll 2 to 200\nframe 2 = 0,0 400x250\nscroll 2 to 250\nframe 2 = 0,0 400x200\nscroll 2 to 300");
  app.animate((): void => comes.set(false), Animation({ duration: 0.4, curve: Curve.linear }));
  host.runLater();
  window.tick(20);
  window.tick(20.2);
  window.tick(20.4);
  expect(all.takeStarting(in watched)).toEqual("frame 2 = 0,0 400x200\nscroll 2 to 300\nframe 2 = 0,0 400x250\nscroll 2 to 250\nframe 2 = 0,0 400x300\nscroll 2 to 200");
}
