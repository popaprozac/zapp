// zapp/components over a RecordingHost. They call signal(), animate() and
// cornerRadius(), which find the App that published, and a process publishes
// once, so this is one test.
import { expect } from "std/test";
import { thread } from "std/thread";
import { Insets } from "layout";
import { Badge, BadgeProps, Card, CardProps, Disclosure, DisclosureProps, FormRow, FormRowProps, ToastArea, ToastAreaProps, Toasts } from "../src/components.zs";
import { View } from "../src/mount.zs";
import { Button, Column, Text } from "../src/view.zs";
import { Color } from "../src/host.zs";
import { App, Theme, signal } from "../src/zapp.zs";
import { Window } from "../src/window.zs";
import { Log, RecordingHost } from "./recording.zs";

@thread(main)
function text(value: String): View {
  return Text({ value: move () => copy value });
}

@thread(main)
test "each component draws its parts in the theme's look" {
  let log = new Log({ lines: Array<String>() });
  const host = new RecordingHost(log);
  let app = App.publishing(host);
  app.theme(() => Theme({ surface: Color.selection, cornerRadius: 12 }));

  const cards: View = Column({
    children: Array<View>(
      Card(CardProps({ title: Option.some((): String => "Profile"), detail: Option.some((): String => "What others see."), children: Array<View>(text("Inside")) })),
      Card(CardProps({ children: Array<View>(
        FormRow(FormRowProps({ label: () => "Name", children: Array<View>(text("Ada")) })),
        Badge(BadgeProps({ text: () => "Pro" })),
        Badge(BadgeProps({ text: () => "Live", tint: Option.some((): Color => Color.success) }))
      ) }))
    ),
  });
  log.clear();
  app.open(Window({ title: () => "Cards", width: 300, height: 400, content: cards }));
  expect(log.takeStarting(Array<String>("box 2", "text 3", "text 4", "color 4", "box 7", "box 13", "color 14", "box 15", "color 16"))).toEqual("text 3 in 2\ntext 4 in 2\nbox 2 = selection, border 1 separator, radius 12, shadow none\ntext 3 = Profile\ntext 4 = What others see.\ncolor 4 = secondaryLabel\nbox 7 = selection, border 1 separator, radius 12, shadow none\nbox 13 = fill, border 0 separator, radius 99, shadow none\ncolor 14 = label\nbox 15 = success, border 0 separator, radius 99, shadow none\ncolor 16 = onAccent");

  const open = signal(false);
  const made = signal(i32(0));
  const disclosure = Disclosure(DisclosureProps({ title: () => "Advanced", open: Option.some(open), content: move (): View => {
    made.set(made.peek() + 1);
    return text("Handle");
  } }));
  app.open(Window({ title: () => "Disclosure", width: 300, height: 200, content: disclosure }));
  expect(log.takeStarting(Array<String>("pressable", "label", "on", "text"))).toEqual("pressable disclosure 2 in 1\ntext 7 in 4\nlabel 2 = Advanced\non 2 = false\ntext 7 = Advanced");
  host.windows[1].press(2);
  host.runLater();
  expect(log.takeStarting(Array<String>("on", "text", "box", "remove"))).toEqual("on 2 = true\nbox 5 = clear, border 0 separator, radius 0, shadow none, animated 250ms ease in out\ntext 8 in 1\ntext 8 = Handle");
  expect(open.peek()).toEqual(true);
  host.windows[1].tick(1);
  host.windows[1].tick(1.3);
  expect(log.takeStarting(Array<String>("turn 5"))).toEqual("turn 5 = 100%, 90");   // its arrow
  open.set(false);
  host.runLater();
  expect(log.takeStarting(Array<String>("on", "text", "box", "remove"))).toEqual("on 2 = false\nbox 5 = clear, border 0 separator, radius 0, shadow none\nremove 8");
  host.windows[1].press(2);
  expect(made.peek()).toEqual(2);   // its content is made again each time it opens

  const toasts = new Toasts();
  const undone = signal(i32(0));
  const area = ToastArea(ToastAreaProps({ toasts: toasts, children: Array<View>(text("Content")) }));
  app.open(Window({ title: () => "Toasts", width: 300, height: 200, content: area }));
  host.runLater();
  // With no toast, the view that holds them covers nothing.
  expect(log.takeStarting(Array<String>("frame 1", "frame 4"))).toEqual("frame 1 = 0,0 300x200\nframe 4 = 150,200 0x0");
  toasts.show("Saved");
  toasts.show("Deleted 3 files", "Undo", move (): void => undone.set(undone.peek() + 1));
  host.runLater();
  expect(log.takeStarting(Array<String>("announce", "text 10 =", "text 16 =", "button", "box 6", "box 7", "frame 5", "frame 11"))).toEqual("announce Saved\nannounce Deleted 3 files\nbutton 18 in 17\nbox 6 = background, border 0 separator, radius 12, shadow medium\nbox 7 = selection, border 1 separator, radius 12, shadow none\ntext 10 = Saved\ntext 16 = Deleted 3 files\nframe 5 = -80,-50 160x50\nframe 11 = -137,0 274x50");
  let window = host.windows[2];
  window.press(18);
  host.runLater();
  window.tick(10);
  window.tick(11);
  expect(undone.peek()).toEqual(1);
  expect(log.takeStarting(Array<String>("remove"))).toEqual("remove 11 12 13 14 15 16 17 18");
  // Pulled up it hardly moves, and let go it stays; pulled down it goes.
  window.dragPress(8, 0, 20, false);
  window.dragPress(8, 0, 20.5, false, -30);
  expect(log.takeStarting(Array<String>("frame 6"))).toEqual("frame 6 = 16,-6 128x38");
  window.dragPress(8, 0, 21, true, -30);
  window.tick(22);
  window.tick(24);
  expect(log.takeStarting(Array<String>("remove"))).toEqual("");
  window.dragPress(8, 0, 30, false);
  window.dragPress(8, 0, 30.5, false, 30);
  window.dragPress(8, 0, 31, true, 30);
  window.tick(32);
  window.tick(34);
  expect(log.takeStarting(Array<String>("remove"))).toEqual("remove 5 6 7 8 9 10");
  // One that comes after its window closed shows nowhere.
  window.close();
  toasts.show("Late");
  host.runLater();
  expect(log.takeStarting(Array<String>("text"))).toEqual("");
}
