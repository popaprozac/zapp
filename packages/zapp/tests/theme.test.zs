// App.theme over a RecordingHost: what a theme changes, and what it leaves
// to the platform.
import { expect } from "std/test";
import { thread } from "std/thread";
import { Insets, Length, Style } from "layout";
import { View } from "../src/mount.zs";
import { Button, Checkbox, Column, FieldState, List, Picker, Popover, PressState, Row, Segmented, Slider, Switch, Text, TextArea, TextField } from "../src/view.zs";
import { Adaptive, Border, Box, ButtonKind, Color, Rgb } from "../src/host.zs";
import { App, Controls, Theme, cornerRadius, signal } from "../src/zapp.zs";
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

@thread(main)
test "a button with a box is Zapp's own: its title in a pressable, which looks as the box says" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const ready = rt.signal(true);
  const saved = rt.signal(0);
  open(inout app, Column({ children: Array<View>(Button({
    title: () => "Save",
    onPress: move () => saved.update((in count: i32): i32 => count + 1),
    enabled: move () => ready.get(),
    kind: () => ButtonKind.primary,
    box: (state: PressState) => Box({ background: Color.success, radius: 9 }),
    color: () => Color.warning,
  })) }));
  expect(log.takeStarting(Array<String>("button", "pressable", "label", "kind", "color", "box"))).toEqual("pressable 2 in 1\nbox 3 = success, border 0 separator, radius 9, shadow none\nlabel 2 = Save\ncolor 4 = warning\nkind 2 = primary");
  let window = host.windows[0];
  window.interact(2, true, true, false);
  expect(log.takeStarting(Array<String>("box"))).toEqual("");
  window.press(2);
  expect(saved.get()).toEqual(1);
  window.interact(2, false, false, false);
  ready.set(false);
  app.settle();
  expect(log.takeStarting(Array<String>("box", "enabled"))).toEqual("box 3 = success, border 0 separator, radius 9, shadow none, opacity 40%\nenabled 2 = false");
}

@thread(main)
test "a button's box can follow the state and an app's signal" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const failed = rt.signal(false);
  open(inout app, Column({ children: Array<View>(Button({
    title: () => "Go",
    onPress: move () => failed.set(true),
    box: move (state: PressState) => Box({ background: failed.get() ? Color.danger : state.pressed() ? Color.fill : Color.success }),
  })) }));
  log.clear();
  let window = host.windows[0];
  let turn: i32 = 0;
  while (turn < 3) {   // each reads the app's closure again
    window.interact(2, true, true, false);
    window.interact(2, true, false, false);
    turn = turn + 1;
  }
  log.clear();
  window.press(2);
  expect(log.takeStarting(Array<String>("box"))).toEqual("box 3 = danger, border 0 separator, radius 0, shadow none");
}

@thread(main)
test "a theme with Controls.themed draws the buttons, live, and the platform does while the user wants contrast" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const own = rt.signal(false);
  app.theme(move () => Theme({ cornerRadius: 20, controls: own.get() ? Controls.themed : Controls.platform }));
  open(inout app, Column({ children: Array<View>(
    Button({ title: () => "Save", onPress: () => {}, kind: () => ButtonKind.primary }),
    Button({ title: () => "Cancel", onPress: () => {} })
  ) }));
  expect(log.takeStarting(Array<String>("button", "pressable"))).toEqual("button 2 in 1\nbutton 3 in 1");
  own.set(true);
  app.settle();
  expect(log.takeStarting(Array<String>("button", "pressable", "box 5", "box 8", "remove"))).toEqual("remove 2\npressable 4 in 1\nremove 3\npressable 7 in 1\nbox 5 = accent, border 0 separator, radius 12, shadow none\nbox 8 = surface, border 1 separator, radius 12, shadow none");
  let window = host.windows[0];
  window.interact(4, true, false, false);
  window.interact(4, true, true, false);
  window.interact(7, true, false, false);
  window.interact(7, true, true, false);
  expect(log.takeStarting(Array<String>("box"))).toEqual("box 5 = accent, border 0 separator, radius 12, shadow none, opacity 88%, animated 120ms ease in out\nbox 5 = accent, border 0 separator, radius 12, shadow none, opacity 75%, animated 120ms ease in out\nbox 8 = fill, border 1 separator, radius 12, shadow none, animated 120ms ease in out\nbox 8 = fill, border 1 separator, radius 12, shadow none, opacity 75%, animated 120ms ease in out");
  host.changeContrast(true);
  expect(log.takeStarting(Array<String>("button", "pressable", "box 1", "remove"))).toEqual("remove 4 5 6\nbutton 10 in 1\nremove 7 8 9\nbutton 11 in 1");
}

@thread(main)
test "a button that Zapp draws keeps its title whole in a row too narrow for it, as the platform's does" {
  let log = new Log({ lines: Array<String>() });
  let app = App.withHost(new RecordingHost(log));
  app.theme(() => Theme({ controls: Controls.themed }));
  open(inout app, Row({ children: Array<View>(
    Button({ title: () => "Next", onPress: () => {} }),
    Button({ title: () => "Edit", onPress: () => {} }),
    Text({ value: () => "Beside them" })
  ) }));
  expect(log.takeStarting(Array<String>("pressable", "frame 2 ", "frame 5 "))).toEqual("pressable 2 in 1\npressable 5 in 1\nframe 2 = 0,0 128x32\nframe 5 = 128,0 128x32");
}

@thread(main)
test "a popover points at a button that Zapp draws" {
  let log = new Log({ lines: Array<String>() });
  let app = App.withHost(new RecordingHost(log));
  const rt = app.runtime();
  const shown = rt.signal(true);
  app.theme(() => Theme({ controls: Controls.themed }));
  open(inout app, Column({ children: Array<View>(
    Text({ value: () => "Above" }),
    Popover({ open: shown, content: () => Text({ value: () => "Inside" }), anchor: Button({ title: () => "More", onPress: () => {} }) })
  ) }));
  expect(log.takeStarting(Array<String>("popover"))).toEqual("popover 6 at 3 bottom");
}

@thread(main)
test "a themed field keeps the platform's own inside a box, whose edge follows the focus" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const name = rt.signal("Ada");
  const focused = rt.signal(false);
  app.theme(() => Theme({ cornerRadius: 10, controls: Controls.themed }));
  open(inout app, TextField({ value: name, focused: focused, placeholder: () => "Name" }));
  expect(log.takeStarting(Array<String>("field 2 in", "bare", "color", "box 1", "placeholder"))).toEqual("field 2 in 1\nbare 2 inside 6 10 6 10\nbox 1 = surface, border 1 separator, radius 6, shadow none\ncolor 2 = label\nplaceholder 2 = Name");
  focused.set(true);
  app.settle();
  expect(log.takeStarting(Array<String>("box 1"))).toEqual("box 1 = surface, border 2 accent, radius 6, shadow none, animated 120ms ease in out");
  let window = host.windows[0];
  window.edit(2, "Grace");
  expect(name.peek()).toEqual("Grace");
}

@thread(main)
test "a field's own box is all it gets, with the style's padding, and none while the user wants contrast" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const notes = rt.signal("");
  const enabled = rt.signal(true);
  open(inout app, TextArea({
    value: notes,
    enabled: move () => enabled.get(),
    box: (field: FieldState) => Box({ background: field.focused() ? Color.fill : Color.clear, radius: 3 }),
    style: () => Style({ width: Length.fixed(120), height: Length.fixed(80), padding: Insets.axes(4, 2) }),
  }));
  expect(log.takeStarting(Array<String>("text area", "bare", "box 1", "frame 2"))).toEqual("text area 2 in 1\nbare 2 inside 8 10 8 10\nbox 1 = clear, border 0 separator, radius 3, shadow none\nbare 2 inside 2 4 2 4\nframe 2 = 0,0 120x80");
  enabled.set(false);
  app.settle();
  expect(log.takeStarting(Array<String>("box 1", "enabled"))).toEqual("box 1 = clear, border 0 separator, radius 3, shadow none, opacity 40%\nenabled 2 = false");
  host.changeContrast(true);
  expect(log.takeStarting(Array<String>("text area", "bare"))).toEqual("text area 3 in 0");
}

@thread(main)
test "a themed switch and checkbox turn on when pressed, and say so to a screen reader" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const beta = rt.signal(false);
  const mail = rt.signal(true);
  app.theme(() => Theme({ controls: Controls.themed }));
  open(inout app, Column({ children: Array<View>(
    Switch({ value: beta, label: () => "Beta" }),
    Checkbox({ value: mail, title: () => "Mail", tint: () => Color.success })
  ) }));
  expect(log.takeStarting(Array<String>("pressable", "on ", "label", "frame 4", "box 3", "box 8"))).toEqual("pressable switch 2 in 1\npressable checkbox 5 in 1\nbox 3 = tertiaryLabel, border 0 separator, radius 99, shadow none\nlabel 2 = Beta\non 2 = false\nlabel 5 = Mail\nbox 8 = success, border 1 success, radius 3, shadow none\non 5 = true\nframe 4 = 2,2 18x18");
  let window = host.windows[0];
  window.press(2);
  expect(beta.peek()).toEqual(true);
  expect(log.takeStarting(Array<String>("on ", "box 3", "frame 4"))).toEqual("box 3 = accent, border 0 separator, radius 99, shadow none, animated 150ms ease in out\non 2 = true");
  window.tick(1);
  window.tick(1.05);
  window.tick(1.15);
  window.tick(2);
  expect(log.takeStarting(Array<String>("frame 4"))).toEqual("frame 4 = 2,2 18x18\nframe 4 = 5,2 18x18\nframe 4 = 15,2 18x18\nframe 4 = 20,2 18x18");   // the knob slides
}

@thread(main)
test "a themed switch's knob follows the pointer, and goes on to the end it was thrown to, or the nearer one" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.withHost(host);
  const rt = app.runtime();
  const beta = rt.signal(false);
  const enabled = rt.signal(true);
  app.theme(() => Theme({ controls: Controls.themed }));
  open(inout app, Column({ children: Array<View>(Switch({ value: beta, label: () => "Beta", enabled: move () => enabled.get() })) }));
  log.clear();
  let window = host.windows[0];
  // A click that slips a little is still a click.
  window.dragPress(2, 0, 1, false);
  window.dragPress(2, 2, 1.05, false);
  window.press(2);
  window.dragPress(2, 2, 1.1, true);
  expect(beta.peek()).toEqual(true);
  window.press(2);   // by key
  expect(beta.peek()).toEqual(false);
  window.tick(2);
  window.tick(4);
  log.clear();
  // Let go at rest past the middle, it goes on, and the release isn't a press too.
  window.dragPress(2, 0, 5, false);
  window.dragPress(2, 5, 5.1, false);
  window.dragPress(2, 12, 5.2, false);
  expect(log.takeStarting(Array<String>("frame 4", "box 3", "ticks"))).toEqual("box 3 = tertiaryLabel, border 0 separator, radius 99, shadow none, opacity 75%, animated 150ms ease in out\nframe 4 = 7,2 18x18\nbox 3 = accent, border 0 separator, radius 99, shadow none, opacity 75%, animated 150ms ease in out\nframe 4 = 14,2 18x18");
  window.press(2);
  window.dragPress(2, 12, 5.5, true);
  expect(beta.peek()).toEqual(true);
  window.tick(6);
  window.tick(6.05);
  window.tick(8);
  expect(log.takeStarting(Array<String>("frame 4", "on "))).toEqual("on 2 = true\nframe 4 = 14,2 18x18\nframe 4 = 15,2 18x18\nframe 4 = 20,2 18x18");
  // Short of the middle it goes back.
  window.dragPress(2, 0, 9, false);
  window.dragPress(2, -8, 9.2, false);
  window.dragPress(2, -8, 9.5, true);
  expect(beta.peek()).toEqual(true);
  window.tick(10);
  window.tick(12);
  log.clear();
  // Thrown, it goes that way from anywhere, at that speed but never off its track.
  window.dragPress(2, 0, 13, false);
  window.dragPress(2, -5, 13.01, false);
  window.dragPress(2, -5, 13.01, true);
  expect(beta.peek()).toEqual(false);
  window.tick(14);
  window.tick(14.01);
  window.tick(14.05);
  window.tick(14.1);
  window.tick(16);
  expect(log.takeStarting(Array<String>("frame 4"))).toEqual("frame 4 = 15,2 18x18\nframe 4 = 15,2 18x18\nframe 4 = 14,2 18x18\nframe 4 = 9,2 18x18\nframe 4 = 5,2 18x18\nframe 4 = 2,2 18x18");
  // It can't go past an end, and a key works after it.
  window.dragPress(2, 0, 17, false);
  window.dragPress(2, -40, 17.1, false);
  window.dragPress(2, 60, 17.3, false);
  window.dragPress(2, 60, 17.5, true);
  expect(log.takeStarting(Array<String>("frame 4"))).toEqual("frame 4 = 20,2 18x18");
  window.press(2);
  expect(beta.peek()).toEqual(false);
  // Disabled while it's held, it goes back.
  window.dragPress(2, 0, 20, false);
  window.dragPress(2, 18, 20.1, false);
  enabled.set(false);
  app.settle();
  window.dragPress(2, 18, 20.5, true);
  expect(beta.peek()).toEqual(false);
}
