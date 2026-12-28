// App.theme over a RecordingHost: what a theme changes, and what it leaves
// to the platform.
import { expect } from "std/test";
import { thread } from "std/thread";
import { View } from "../src/mount.zs";
import { Button, Column, List, Picker, Segmented, Slider, Text } from "../src/view.zs";
import { Adaptive, Border, Box, ButtonKind, Color, Rgb } from "../src/host.zs";
import { App, Theme, cornerRadius, signal } from "../src/zapp.zs";
import { Window } from "../src/window.zs";
import { Log, RecordingHost } from "./recording.zs";

function gray(value: f64): Rgb {
  return Rgb({ red: value, green: value, blue: value });
}

@thread(main)
function open(inout app: App, content: View): void {
  app.open(Window({ title: () => "Main", width: 300, height: 200, content: content }));
}

@thread(main)
test "a theme's colors stand in for Zapp's names, and the rest stay the platform's" {
  let log = new Log({ lines: Array<String>() });
  let app = App.withHost(new RecordingHost(log));
  app.theme(() => Theme({ surface: Color.fill, label: Color.danger, background: Color.selection }));
  expect(log.take()).toEqual("accent the user's");
  open(inout app, Column({
    box: () => Box({ background: Color.surface, border: Border({ width: 1 }) }),
    children: Array<View>(
      Text({ value: () => "Plain" }),
      Text({ value: () => "Faint", color: () => Color.secondaryLabel })
    ),
  }));
  expect(log.takeStarting(Array<String>("box", "color"))).toEqual("box 0 = selection, border 0 separator, radius 0, shadow none\nbox 1 = fill, border 1 separator, radius 0, shadow none\ncolor 2 = danger\ncolor 3 = secondaryLabel");
}

@thread(main)
test "without a theme nothing is looked up: a plain text gets no color" {
  let log = new Log({ lines: Array<String>() });
  let app = App.withHost(new RecordingHost(log));
  open(inout app, Text({ value: () => "Plain" }));
  expect(log.takeStarting(Array<String>("box", "color", "accent", "font"))).toEqual("");
}

@thread(main)
test "a theme follows its signals, and gives way to the system's contrast setting" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const warm = rt.signal(false);
  app.theme(move () => Theme({ accent: Color.rgb(gray(0.2)), surface: warm.get() ? Color.warning : Color.fill, font: "Georgia" }));
  expect(log.take()).toEqual("accent 20-20-20 under 100-100-100, dark 20-20-20 under 100-100-100");
  open(inout app, Column({ box: () => Box({ background: Color.surface }), children: Array<View>() }));
  expect(log.takeStarting(Array<String>("box 1", "font"))).toEqual("font family Georgia\nbox 1 = fill, border 0 separator, radius 0, shadow none");
  warm.set(true);
  app.settle();
  expect(log.takeStarting(Array<String>("box 1"))).toEqual("box 1 = warning, border 0 separator, radius 0, shadow none");
  host.changeContrast(true);
  expect(log.takeStarting(Array<String>("accent", "box 1"))).toEqual("accent the user's\nbox 1 = surface, border 0 separator, radius 0, shadow none");
  host.changeContrast(false);
  expect(log.takeStarting(Array<String>("box 1"))).toEqual("box 1 = warning, border 0 separator, radius 0, shadow none");
}

@thread(main)
test "what's drawn on an accent is black or white, whichever reads better, unless the theme says" {
  let log = new Log({ lines: Array<String>() });
  let app = App.withHost(new RecordingHost(log));
  const accent = Color.adaptive(Adaptive({ light: gray(0.2), dark: gray(0.9) }));
  app.theme(move () => Theme({ accent: accent }));
  expect(log.take()).toEqual("accent 20-20-20 under 100-100-100, dark 90-90-90 under 0-0-0");
  app.theme(move () => Theme({ accent: accent, onAccent: Color.rgb(gray(0.5)) }));
  expect(log.take()).toEqual("accent 20-20-20 under 50-50-50, dark 90-90-90 under 50-50-50");
  // A name isn't an exact color, so the platform's controls keep the user's.
  app.theme(() => Theme({ accent: Color.success }));
  expect(log.take()).toEqual("accent the user's");
}

@thread(main)
test "where controls take no accent for the whole app, primary buttons, sliders and segmented controls are tinted" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let system = host.system;
  system.appAccent = false;
  let app = App.withHost(host);
  const rt = app.runtime();
  const kind = rt.signal(ButtonKind.primary);
  const level = rt.signal<f64>(0);
  const chosen = rt.signal(usize(0));
  app.theme(() => Theme({ accent: Color.success }));
  open(inout app, Column({ children: Array<View>(
    Button({ title: () => "Save", onPress: () => {}, kind: move () => kind.get() }),
    Button({ title: () => "Cancel", onPress: () => {} }),
    Button({ title: () => "Own", onPress: () => {}, kind: () => ButtonKind.primary, tint: () => Color.warning }),
    Slider({ value: level }),
    Segmented({ selection: chosen, options: () => Array<String>("Day", "Week") }),
    Picker({ selection: chosen, options: () => Array<String>("Day", "Week") })
  ) }));
  expect(log.takeStarting(Array<String>("tint"))).toEqual("tint 2 = success\ntint 4 = warning\ntint 5 = success\ntint 6 = success");
  kind.set(ButtonKind.standard);
  app.settle();
  expect(log.takeStarting(Array<String>("tint"))).toEqual("tint 2 = none");
}

@thread(main)
test "a selectable list's rows keep the platform's label colors, which it turns white when selected" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const picked = rt.signal<Option<String>>(Option.none);
  app.theme(() => Theme({ label: Color.danger, secondaryLabel: Color.danger, link: Color.success }));
  open(inout app, List<String>({
    items: () => Array<String>("one"),
    key: (in item: String): String => copy item,
    rowHeight: 20,
    selection: picked,
    row: (item: @thread(main) () => String): View => Column({ children: Array<View>(
      Text({ value: move () => item() }),
      Text({ value: () => "Faint", color: () => Color.secondaryLabel }),
      Text({ value: () => "Link", color: () => Color.link })
    ) }),
  }));
  log.clear();
  let window = host.windows[0];
  window.showRow(1, 0);
  expect(log.takeStarting(Array<String>("color"))).toEqual("color 4 = label\ncolor 5 = secondaryLabel\ncolor 6 = success");
}

@thread(main)
test "a component's corner is the platform's own, or the theme's" {
  let log = new Log({ lines: Array<String>() });
  let app = App.publishing(new RecordingHost(log));
  expect(cornerRadius()).toEqual(f32(7));
  const corner = signal<f32>(12);
  app.theme(move () => Theme({ cornerRadius: corner.get() }));
  open(inout app, Column({ box: () => Box({ radius: cornerRadius() }), children: Array<View>() }));
  expect(log.takeStarting(Array<String>("box 1"))).toEqual("box 1 = clear, border 0 separator, radius 12, shadow none");
  corner.set(4);
  app.settle();
  expect(log.takeStarting(Array<String>("box 1"))).toEqual("box 1 = clear, border 0 separator, radius 4, shadow none");
}
