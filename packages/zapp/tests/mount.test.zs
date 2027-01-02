// Mounting a window's views through a RecordingWindow: what core code asks
// of the platform, with no AppKit.
import Foundation from "Foundation/Foundation.h";
import { TaskScope } from "std/async";
import { expect } from "std/test";
import { thread } from "std/thread";
import { Align, Insets, Length, Style } from "layout";
import { Runtime, RuntimeOptions, Signal, Status } from "signals";
import { Cookie, CookieError, SameSite } from "../src/cookies.zs";
import { Border, Box, ButtonKind, CalendarDate, Color, ControlSize, Font, ImageScaling, ImageSource, KeyPress, PopoverEdge, RowSpan, ScriptAnswer, Shadow, SystemFont, TextAlign, TextStyle, ViewId, scriptAnswer } from "../src/host.zs";
import { Icon } from "../src/icon.zs";
import { Key, MenuItem } from "../src/menu.zs";
import { View, WindowTree } from "../src/mount.zs";
import { Async, Button, Checkbox, Column, DatePicker, DatePickerKind, DropState, DropTarget, Each, Errored, FieldKind, FieldState, Image, List, Loading, Overlay, Picker, Popover, PressState, Pressable, Progress, ProgressKind, Row, Scroll, ScrollAnchor, Segmented, Sheet, Show, Slider, Spacer, Split, Stepper, Switch, Tab, Tabs, Text, TextArea, TextField, WebView, WebViewRef } from "../src/view.zs";
import { Log, RecordingWindow } from "./recording.zs";
import { focusOnIn } from "../src/zapp.zs";

// What mounting `content` asks of a new window.
@thread(main)
function adds(in content: View): String {
  let log = new Log({ lines: Array<String>() });
  let tree = WindowTree.create(new RecordingWindow(log, 400, 300), new Runtime(RuntimeOptions()), (): void => {}, (): void => {});
  tree.mountContent(in content);
  return log.take();
}

// Mounts `content` as App.open does, without showing it, and lays it out.
@thread(main)
function mount(window: RecordingWindow, rt: Runtime, in content: View, settle: @thread(main) () => void): WindowTree {
  let tree = WindowTree.create(window, rt, settle, (): void => {});
  tree.mountContent(in content);
  tree.listen((closing: WindowTree): void => {}, Option.none, Option.none);
  tree.start();
  rt.flush();
  tree.arrange();
  return tree;
}

@thread(main)
test "views are made in order, each in its parent; a spacer makes none" {
  const rt = new Runtime(RuntimeOptions());
  const draft = rt.signal("draft");
  const content: View = Column({
    children: Array<View>(
      Text({ value: () => "Hello" }),
      Row({
        children: Array<View>(Spacer(), Button({ title: () => "Go", onPress: (): void => {} })),
        contextMenu: (): Array<MenuItem> => Array<MenuItem>(),
      }),
      TextField({ value: draft })
    ),
  });
  const made = adds(in content);
  expect(made).toEqual("container 1 in 0\ntext 2 in 1\ncontainer 3 in 1\ncontext menu on 3\nbutton 4 in 3\nfield 5 in 1");
}

@thread(main)
test "a layout attribute goes over the same thing in the style, and the rest stays as it was" {
  let log = new Log({ lines: Array<String>() });
  const rt = new Runtime(RuntimeOptions());
  const frames = "frame 1 = 0,0 400x400\nframe 2 = 0,0 400x40\nframe 3 = 0,45 400x60\nframe 4 = 150,110 250x30\nframe 5 = 8,10 100x20\nframe 6 = 118,10 100x20\nframe 7 = 250,145 150x40\nframe 8 = 0,0 100x20\nframe 9 = 0,20 100x20\nframe 10 = 280,190 120x40\nframe 11 = 10,20 100x20";
  const name = rt.signal("");
  const notes = rt.signal("");
  const narrow = rt.signal(false);
  const content: View = Column({
    width: () => Length.grow(1),
    alignX: () => Align.end,
    gap: () => 5,
    children: Array<View>(
      // No style: a field's width stays its own, and so does a text area's.
      TextField({ value: name, height: () => Length.fixed(40) }),
      TextArea({ value: notes, height: () => Length.fixed(60) }),
      Row({
        style: () => Style({ width: Length.grow(1), height: Length.fixed(30), gap: 10, padding: Insets.all(4) }),
        width: move () => narrow.get() ? Length.fixed(120) : Length.fixed(250),
        padding: () => Insets({ left: 8 }),
        alignY: () => Align.end,
        children: Array<View>(Text({ value: () => "one" }), Text({ value: () => "two" })),
      }),
      Row({ width: () => Length.fixed(150), wrap: () => true, children: Array<View>(Text({ value: () => "one" }), Text({ value: () => "two" })) }),
      Overlay({ width: () => Length.fixed(120), height: () => Length.fixed(40), alignX: () => Align.center, alignY: () => Align.end, children: Array<View>(Text({ value: () => "one" })) })
    ),
  });
  let tree = WindowTree.create(new RecordingWindow(log, 400, 400), rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  tree.start();
  rt.flush();
  log.clear();
  tree.arrange();
  expect(log.take()).toEqual(frames);
  narrow.set(true);
  rt.flush();
  tree.arrange();
  expect(log.take()).toEqual("frame 4 = 280,110 120x30");
}

@thread(main)
test "props reach their views when the effects run, and again when a signal changes" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const name = rt.signal("Ada");
  const ready = rt.signal(false);
  const content: View = Column({
    children: Array<View>(
      Text({ value: move () => name.get() }),
      Button({ title: () => "Go", onPress: (): void => {}, enabled: move () => ready.get() })
    ),
  });
  let tree = WindowTree.create(window, rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  log.clear();
  tree.start();
  rt.flush();
  expect(log.take()).toEqual("text 2 = Ada\ntext 3 = Go\nenabled 3 = false");
  name.set("Grace");
  rt.flush();
  expect(log.take()).toEqual("text 2 = Grace");
}

@thread(main)
test "a container's box is painted when the effects run, and again when a signal changes; no box paints nothing" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const selected = rt.signal(false);
  const content: View = Column({
    box: () => Box({ background: Color.surface, border: Border({ width: 1 }), radius: 10, shadow: Shadow.small }),
    children: Array<View>(
      Row({ box: move () => Box({ background: selected.get() ? Color.selection : Color.clear }) }),
      Overlay(),
    ),
  });
  let tree = WindowTree.create(window, rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  log.clear();
  tree.start();
  rt.flush();
  expect(log.take()).toEqual("box 1 = surface, border 1 separator, radius 10, shadow small\nbox 2 = clear, border 0 separator, radius 0, shadow none");
  selected.set(true);
  rt.flush();
  expect(log.take()).toEqual("box 2 = selection, border 0 separator, radius 0, shadow none");
}

@thread(main)
test "a style follows the signals it reads: only what moved gets a frame, and what a parent fills stays filled" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const wide = rt.signal(false);
  const gap = rt.signal(f32(4));
  const content: View = Column({
    style: move () => Style({ gap: gap.get() }),
    children: Array<View>(
      Row({ style: move () => Style({ width: wide.get() ? Length.fixed(200) : Length.fixed(100), height: Length.fixed(20) }) }),
      Button({ title: () => "Go", onPress: (): void => {}, style: move () => wide.get() ? Style({ width: Length.grow(1) }) : Style() })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  const first = log.takeStarting(Array<String>("frame"));
  expect(first).toEqual("frame 1 = 0,0 400x300\nframe 2 = 0,0 100x20\nframe 3 = 0,24 100x20");
  wide.set(true);
  rt.flush();
  tree.arrange();
  const widened = log.takeStarting(Array<String>("frame"));
  expect(widened).toEqual("frame 2 = 0,0 200x20\nframe 3 = 0,24 400x20");
  // The column still fills the window: its button is as wide as it.
  gap.set(12);
  rt.flush();
  tree.arrange();
  const apart = log.takeStarting(Array<String>("frame"));
  expect(apart).toEqual("frame 3 = 0,32 400x20");
}

@thread(main)
test "a text's font and color reach it when the effects run, and again when a signal changes" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const late = rt.signal(false);
  const content: View = Column({
    children: Array<View>(
      Text({
        value: () => "Inbox",
        font: () => Font.text(TextStyle.title),
        color: move () => late.get() ? Color.danger : Color.secondaryLabel,
      }),
      Text({ value: () => "12:00", font: () => Font.monospaced(SystemFont({ size: 11 })) }),
    ),
  });
  let tree = WindowTree.create(window, rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  log.clear();
  tree.start();
  rt.flush();
  expect(log.take()).toEqual("text 2 = Inbox\nfont 2 = title\ncolor 2 = secondaryLabel\ntext 3 = 12:00\nfont 3 = monospaced 11");
  late.set(true);
  rt.flush();
  expect(log.take()).toEqual("color 2 = danger");
}

@thread(main)
test "a text's alignment, line limit, and selectability reach it when the effects run, and again when a signal changes" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const expanded = rt.signal(false);
  const content: View = Column({
    children: Array<View>(
      Text({ value: () => "Title", align: () => TextAlign.center, selectable: () => true }),
      Text({ value: () => "A long summary", lines: move () => expanded.get() ? u32(0) : u32(2) }),
    ),
  });
  let tree = WindowTree.create(window, rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  log.clear();
  tree.start();
  rt.flush();
  expect(log.take()).toEqual("text 2 = Title\nalign 2 = center\nselectable 2 = true\ntext 3 = A long summary\nlines 3 = 2");
  expanded.set(true);
  rt.flush();
  expect(log.take()).toEqual("lines 3 = 0");
}

@thread(main)
test "a button's kind, size, and tint reach it when the effects run, and again when a signal changes" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const armed = rt.signal(false);
  const content: View = Column({
    children: Array<View>(
      Button({ title: () => "Save", onPress: (): void => {}, kind: () => ButtonKind.primary, size: () => ControlSize.large }),
      Button({
        title: () => "Delete",
        onPress: (): void => {},
        kind: move () => armed.get() ? ButtonKind.destructive : ButtonKind.plain,
        tint: move () => armed.get() ? Color.danger : Color.accent,
      }),
    ),
  });
  let tree = WindowTree.create(window, rt, (): void => {}, (): void => {});
  tree.mountContent(in content);
  log.clear();
  tree.start();
  rt.flush();
  expect(log.take()).toEqual("text 2 = Save\nenabled 2 = true\nkind 2 = primary\nsize 2 = large\ntext 3 = Delete\nenabled 3 = true\nkind 3 = plain\ntint 3 = accent");
  armed.set(true);
  rt.flush();
  expect(log.take()).toEqual("kind 3 = destructive\ntint 3 = danger");
}

@thread(main)
test "a pass sets only the frames that changed" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const content: View = Column({
    children: Array<View>(Text({ value: () => "Hello", style: () => Style({ width: Length.fixed(120), height: Length.fixed(20) }) })),
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.take()).toEqual("container 1 in 0\ntext 2 in 1\ntext 2 = Hello\nframe 1 = 0,0 400x300\nframe 2 = 0,0 120x20");
  tree.arrange();
  expect(log.take()).toEqual("");
  window.resize(500, 300);
  expect(log.take()).toEqual("frame 1 = 0,0 500x300");
}

@thread(main)
test "a press runs onPress, then settles" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const content: View = Button({
    title: () => "Go",
    onPress: move (): void => {
      log.add("pressed");
    },
  });
  let tree = mount(window, rt, in content, move (): void => {
    log.add("settled");
  });
  log.clear();
  window.press(1);
  expect(log.take()).toEqual("pressed\nsettled");
}

@thread(main)
function inbox(log: Log): View {
  return Pressable({
    onPress: move (): void => {
      log.add("pressed");
    },
    label: () => "Inbox",
    box: (state: PressState) => Box({ background: state.pressed() ? Color.accent : state.hovered() ? Color.selection : Color.surface }),
    content: (state: PressState) => Text({ value: () => "Inbox", color: move () => state.pressed() ? Color.onAccent : Color.label }),
  });
}

@thread(main)
test "a pressable holds a container, which holds its content" {
  const content = inbox(new Log({ lines: Array<String>() }));
  expect(adds(in content)).toEqual("pressable 1 in 0\ncontainer 2 in 1\ntext 3 in 2");
}

@thread(main)
test "a pressable's box and content follow its state; a change settles, and a press runs onPress, then settles" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const content = inbox(log);
  let tree = mount(window, rt, in content, move (): void => {
    log.add("settled");
  });
  log.clear();
  window.interact(1, true, false, false);
  rt.flush();
  expect(log.take()).toEqual("settled\nbox 2 = selection, border 0 separator, radius 0, shadow none");
  window.interact(1, true, true, false);
  rt.flush();
  expect(log.take()).toEqual("settled\ncolor 3 = onAccent\nbox 2 = accent, border 0 separator, radius 0, shadow none");
  window.interact(1, true, true, false);
  rt.flush();
  expect(log.take()).toEqual("");
  window.press(1);
  expect(log.take()).toEqual("pressed\nsettled");
}

@thread(main)
function attachments(log: Log): View {
  return DropTarget({
    onDrop: move (paths: Array<String>): void => {
      log.add(`dropped ${paths.length}: ${paths[0]}`);
    },
    box: (state: DropState) => Box({ background: state.over() ? Color.selection : Color.surface }),
    content: (state: DropState) => Text({ value: move () => state.over() ? "Release to attach" : "Drop files here" }),
  });
}

@thread(main)
test "a drop target holds a container, which holds its content" {
  const content = attachments(new Log({ lines: Array<String>() }));
  expect(adds(in content)).toEqual("drop target 1 in 0\ncontainer 2 in 1\ntext 3 in 2");
}

@thread(main)
test "a drop target's box and content follow a drag over it; a drop runs onDrop with the paths, then settles" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const content = attachments(log);
  let tree = mount(window, rt, in content, move (): void => {
    log.add("settled");
  });
  log.clear();
  window.dragOver(1, true);
  rt.flush();
  expect(log.take()).toEqual("settled\nbox 2 = selection, border 0 separator, radius 0, shadow none\ntext 3 = Release to attach");
  window.dragOver(1, true);
  rt.flush();
  expect(log.take()).toEqual("");
  window.drop(1, Array<String>("/tmp/a b.txt", "/tmp/c.png"));
  rt.flush();
  expect(log.take()).toEqual("settled\ndropped 2: /tmp/a b.txt\nsettled\nbox 2 = surface, border 0 separator, radius 0, shadow none\ntext 3 = Drop files here");
}

@thread(main)
test "a field's edits set its signal and settle; setting the signal shows in the field" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const draft = rt.signal("draft");
  const content: View = TextField({
    value: draft,
    onSubmit: move (): void => {
      log.add("submitted");
    },
  });
  let tree = mount(window, rt, in content, move (): void => {
    log.add("settled");
  });
  log.clear();
  window.edit(1, "hi");
  rt.flush();
  expect(draft.get()).toEqual("hi");
  window.submit(1);
  expect(log.take()).toEqual("settled\nfield 1 = hi\nsubmitted\nsettled");
  draft.set("bye");
  rt.flush();
  expect(log.take()).toEqual("field 1 = bye");
}

@thread(main)
test "a focused signal gives its view focus; the window's moves set it; false gives focus back to the window" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const nameFocused = rt.signal(true);
  const notesFocused = rt.signal(false);
  const content: View = Column({
    children: Array<View>(
      TextField({ value: rt.signal(""), focused: nameFocused }),
      TextArea({ value: rt.signal(""), focused: notesFocused })
    ),
  });
  let tree = mount(window, rt, in content, move (): void => {
    log.add("settled");
  });
  expect(window.isFocused(ViewId({ index: 2 }))).toEqual(true);
  log.clear();
  window.moveFocus(Option.some(3));    // the user presses Tab
  rt.flush();
  expect(nameFocused.get()).toEqual(false);
  expect(notesFocused.get()).toEqual(true);
  expect(log.take()).toEqual("settled");
  notesFocused.set(false);
  rt.flush();
  expect(log.take()).toEqual("focus 3 false");
  window.moveFocus(Option.none);
  rt.flush();
  expect(log.take()).toEqual("");
  nameFocused.set(true);
  rt.flush();
  expect(log.take()).toEqual("focus 2 true");
}

@thread(main)
test "a field with a box of its own that appears with the focus has its text by then, for the focus to select" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const focused = rt.signal(true);
  const content: View = Column({
    children: Array<View>(
      TextField({ value: rt.signal("name"), focused: focused, box: (state: FieldState) => Box({ background: Color.clear }) }),
      TextArea({ value: rt.signal("notes"), focused: focused, box: (state: FieldState) => Box({ background: Color.clear }) })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  let seen = "";
  for (const line of log.lines) {
    if (line.startsWith("field 3 =") || line.startsWith("field 5 =") || line.startsWith("focus ")) seen = `${seen}${line}, `;
  }
  expect(seen).toEqual("field 3 = name, focus 3 true, field 5 = notes, focus 5 true, ");
}

@thread(main)
test "two focused signals turned true at once: the one set last takes focus, and the window's report turns the other false" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const first = rt.signal(false);
  const second = rt.signal(false);
  const content: View = Column({
    children: Array<View>(
      TextField({ value: rt.signal(""), focused: first }),
      TextField({ value: rt.signal(""), focused: second })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  log.clear();
  second.set(true);
  first.set(true);
  rt.flush();
  expect(log.take()).toEqual("focus 3 true\nfocus 2 true");
  window.moveFocus(Option.some(2));    // what the window reports after the event
  rt.flush();
  expect(first.get()).toEqual(true);
  expect(second.get()).toEqual(false);
  expect(log.take()).toEqual("");
}

@thread(main)
test "a view that goes keeps its focused signal, and takes focus when it comes back with the signal true" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const open = rt.signal(true);
  const focused = rt.signal(true);
  const content: View = Column({
    children: Array<View>(
      Show({ when: move () => open.get(), child: move (): View => TextField({ value: rt.signal(""), focused: focused }) })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  log.clear();
  open.set(false);
  rt.flush();
  window.moveFocus(Option.none);    // the window took focus back from the removed field
  rt.flush();
  expect(focused.get()).toEqual(true);
  expect(log.take()).toEqual("remove 2");
  open.set(true);
  rt.flush();
  expect(log.take()).toEqual("field 3 in 1\nfield 3 = \nenabled 3 = true\nfocus 3 true");
}

enum Field {
  name,
  email,
}

@thread(main)
function nameOf(in focus: Signal<Option<Field>>): String {
  match (focus.get()) {
    some(field) => {
      return field == Field.name ? "name" : "email";
    }
    none => {
      return "none";
    }
  }
}

@thread(main)
test "one signal names the field with focus: setting it moves focus, none gives it back, and the window's moves set it" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const editing = rt.signal<Option<Field>>(Option.some(Field.name));
  const content: View = Column({
    children: Array<View>(
      TextField({ value: rt.signal(""), focused: focusOnIn(rt, editing, Field.name) }),
      TextField({ value: rt.signal(""), focused: focusOnIn(rt, editing, Field.email) })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(window.isFocused(ViewId({ index: 2 }))).toEqual(true);
  log.clear();
  editing.set(Option.some(Field.email));
  rt.flush();
  expect(log.take()).toEqual("focus 2 false\nfocus 3 true");
  window.moveFocus(Option.some(2));    // the user presses Shift-Tab
  rt.flush();
  expect(nameOf(in editing)).toEqual("name");
  expect(log.take()).toEqual("");
  editing.set(Option.none);
  rt.flush();
  expect(log.take()).toEqual("focus 2 false");
  window.moveFocus(Option.some(3));    // the user clicks the second field
  rt.flush();
  expect(nameOf(in editing)).toEqual("email");
  window.moveFocus(Option.none);
  rt.flush();
  expect(nameOf(in editing)).toEqual("none");
  expect(log.take()).toEqual("");
}

@thread(main)
test "focusOn settles when the window moves focus before its effects have run" {
  const rt = new Runtime(RuntimeOptions());
  const editing = rt.signal<Option<Field>>(Option.some(Field.name));
  const name = focusOnIn(rt, editing, Field.name);
  name.set(false);
  rt.flush();
  expect(name.peek()).toEqual(false);
  expect(nameOf(in editing)).toEqual("none");
}

@thread(main)
test "a split's first pane holds firstWidth; other panes start at 0" {
  const held: View = Split({ firstWidth: 240, panes: Array<View>(Column(), Column()) });
  const heldAdds = adds(in held);
  expect(heldAdds).toEqual("split 1 in 0, holds first\npane 2 in 1, 240 wide\ncontainer 3 in 2\npane 4 in 1, 0 wide\ncontainer 5 in 4");
  const shared: View = Split({ panes: Array<View>(Column(), Column()) });
  const sharedAdds = adds(in shared);
  expect(sharedAdds).toEqual("split 1 in 0\npane 2 in 1, 0 wide\ncontainer 3 in 2\npane 4 in 1, 0 wide\ncontainer 5 in 4");
  const limited: View = Split({ minPaneWidth: 120, panes: Array<View>(Column()) });
  const limitedAdds = adds(in limited);
  expect(limitedAdds).toEqual("split 1 in 0, panes at least 120\npane 2 in 1, 0 wide\ncontainer 3 in 2");
}

@thread(main)
test "a split's dividers get their highlight once the split has its panes" {
  const lit: View = Split({ dividerHighlight: () => Color.accent, panes: Array<View>(Column(), Column()) });
  let log = new Log({ lines: Array<String>() });
  const rt = new Runtime(RuntimeOptions());
  const tree = mount(new RecordingWindow(log, 400, 300), rt, in lit, (): void => {});
  expect(log.take().contains("container 5 in 4\ndivider highlight 1 = accent")).toEqual(true);
}

@thread(main)
test "a shown child mounts in its parent's stack; hidden, its views go and its effects stop" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const open = rt.signal(false);
  const label = rt.signal("B");
  const content: View = Column({
    children: Array<View>(
      Text({ value: () => "A" }),
      Show({ when: move () => open.get(), child: move (): View => Text({ value: move () => label.get() }) }),
      Text({ value: () => "C" })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  log.clear();
  open.set(true);
  rt.flush();
  tree.arrange();
  expect(log.take()).toEqual("text 4 in 1\nstack 4 over 2\ntext 4 = B\nframe 3 = 0,40 100x20\nframe 4 = 0,20 100x20");
  label.set("B2");
  rt.flush();
  expect(log.take()).toEqual("text 4 = B2");
  open.set(false);
  rt.flush();
  tree.arrange();
  expect(log.take()).toEqual("remove 4\nframe 3 = 0,20 100x20");
  label.set("B3");
  rt.flush();
  expect(log.take()).toEqual("");
  open.set(true);
  rt.flush();
  tree.arrange();
  expect(log.take()).toEqual("text 5 in 1\nstack 5 over 2\ntext 5 = B3\nframe 3 = 0,40 100x20\nframe 5 = 0,20 100x20");
}

@thread(main)
test "a window's content that a Show shows fills the window, as the content itself would" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const content: View = Show({ when: () => true, child: (): View => Column({ children: Array<View>(Text({ value: () => "A" })) }) });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.take()).toEqual("container 1 in 0\ntext 2 in 1\ntext 2 = A\nframe 1 = 0,0 400x300\nframe 2 = 0,0 100x20");
}

@thread(main)
test "a shown child never runs with what hides it, even after its Show re-ran alone" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const ready = rt.signal(true);
  const notes = rt.signal(Array<String>("a", "b"));
  const selected = rt.signal(usize(1));
  const content: View = Column({
    children: Array<View>(
      Show({
        when: move () => ready.get() && selected.get() < notes.get().length,
        child: move (): View => Text({ value: move (): String => {
          const all = notes.get();
          return copy all[selected.get()];
        } }),
      }),
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  log.clear();
  ready.set(true);   // every write notifies: the Show's effect re-runs alone, after its child
  rt.flush();
  notes.set(Array<String>("a"));   // the selected note goes; the child would read past the end
  rt.flush();
  expect(log.take()).toEqual("remove 2");
}

@thread(main)
test "an async view shows loading, then ready, keeps ready while it reloads, and shows each failure" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const status = rt.signal(Status.loading);
  const content: View = Column({
    children: Array<View>(
      Async({
        status: move () => status.get(),
        loading: (): View => Text({ value: () => "loading" }),
        failed: (reason: String): View => Text({ value: move () => `failed: ${reason}` }),
        ready: (): View => Text({ value: () => "ready" }),
      })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.takeStarting(Array<String>("text", "remove"))).toEqual("text 2 in 1\ntext 2 = loading");
  status.set(Status.ready);
  rt.flush();
  expect(log.takeStarting(Array<String>("text", "remove"))).toEqual("remove 2\ntext 3 in 1\ntext 3 = ready");
  status.set(Status.loading);   // a reload: ready stays up
  rt.flush();
  expect(log.takeStarting(Array<String>("text", "remove"))).toEqual("");
  status.set(Status.failed("offline"));
  rt.flush();
  expect(log.takeStarting(Array<String>("text", "remove"))).toEqual("remove 3\ntext 4 in 1\ntext 4 = failed: offline");
  status.set(Status.failed("offline"));   // the same reason: nothing to rebuild
  rt.flush();
  expect(log.takeStarting(Array<String>("text", "remove"))).toEqual("");
  status.set(Status.failed("timed out"));
  rt.flush();
  expect(log.takeStarting(Array<String>("text", "remove"))).toEqual("remove 4\ntext 5 in 1\ntext 5 = failed: timed out");
}

// Keeps the retry an Errored's fallback was given.
@thread(main)
class Retry {
  run: Option<@thread(main) () => void>;

  function call(): void {
    match (in this.run) {
      some(retry) => retry();
      none => {}
    }
  }
}

@thread(main)
test "a Loading builds its child hidden, shows its fallback until all the child reads has loaded, then shows the child and sets pending while it loads again" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const first = rt.asyncValue<String>();
  const second = rt.asyncValue<String>();
  const which = rt.signal(0);
  const page = rt.asyncMemo(move (): String => {
    if (which.get() == 0) return try first.get();
    return try second.get();
  });
  const name = rt.asyncValue<String>();
  const pending = rt.signal(false);
  const content: View = Column({
    children: Array<View>(
      Loading({
        child: move (): View => Column({
          children: Array<View>(
            Text({ value: move () => try page.get() }),
            Show({ when: () => true, child: move (): View => Text({ value: move () => try name.get() }) }),
          ),
        }),
        fallback: (): View => Text({ value: () => "loading" }),
        pending: pending,
      })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  const kinds = Array<String>("text", "remove", "layer", "container");
  expect(log.takeStarting(in kinds)).toEqual("container 1 in 0\nlayer 2 in 1\nlayer 2 hidden = true\ncontainer 3 in 2\ntext 4 in 3\ntext 5 in 3\ntext 6 in 1\ntext 6 = loading");
  first.resolve("one");   // the name, in a Show, still waits
  rt.flush();
  expect(log.takeStarting(in kinds)).toEqual("text 4 = one");
  name.resolve("Ada");
  rt.flush();
  expect(log.takeStarting(in kinds)).toEqual("text 5 = Ada\nremove 6\nlayer 2 hidden = false");
  expect(pending.peek()).toEqual(false);
  which.set(1);   // loads again: the child stays, pending says so
  rt.flush();
  expect(log.takeStarting(in kinds)).toEqual("");
  expect(pending.peek()).toEqual(true);
  second.resolve("two");
  rt.flush();
  expect(log.takeStarting(in kinds)).toEqual("text 4 = two");
  expect(pending.peek()).toEqual(false);
}

@thread(main)
test "a Loading whose child reads nothing that waits shows the child in the same flush, with no fallback" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const content: View = Loading({
    child: (): View => Text({ value: () => "here" }),
    fallback: (): View => Text({ value: () => "loading" }),
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.takeStarting(Array<String>("text", "remove", "layer"))).toEqual("layer 1 in 0\nlayer 1 hidden = true\ntext 2 in 1\ntext 2 = here\nlayer 1 hidden = false");
}

@thread(main)
test "an Errored shows its fallback with the reason when a read in it fails, and retry builds its child again" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const value = rt.asyncValue<String>();
  const saved = new Retry({ run: Option.none });
  const content: View = Column({
    children: Array<View>(
      Errored({
        child: move (): View => Text({ value: move () => try value.get() }),
        fallback: move (reason: String, retry: @thread(main) () => void): View => {
          let keep = saved;
          keep.run = Option.some(retry);
          return Text({ value: move () => `failed: ${reason}` });
        },
      })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  const kinds = Array<String>("text", "remove");
  expect(log.takeStarting(in kinds)).toEqual("text 2 in 1");
  value.fail("offline");
  rt.flush();
  expect(log.takeStarting(in kinds)).toEqual("remove 2\ntext 3 in 1\ntext 3 = failed: offline");
  saved.call();   // still failed: the child is built, fails again, and the fallback comes back
  rt.flush();
  expect(log.takeStarting(in kinds)).toEqual("remove 3\ntext 4 in 1\nremove 4\ntext 5 in 1\ntext 5 = failed: offline");
  value.resolve("back");   // the fallback stays until a retry
  rt.flush();
  expect(log.takeStarting(in kinds)).toEqual("");
  saved.call();
  rt.flush();
  expect(log.takeStarting(in kinds)).toEqual("remove 5\ntext 6 in 1\ntext 6 = back");
}

@thread(main)
test "a read that fails in a Loading passes it for the Errored around it, which removes the Loading's views" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const value = rt.asyncValue<String>();
  const content: View = Column({
    children: Array<View>(
      Errored({
        child: move (): View => Loading({
          child: move (): View => Text({ value: move () => try value.get() }),
          fallback: (): View => Text({ value: () => "loading" }),
        }),
        fallback: (reason: String, retry: @thread(main) () => void): View => Text({ value: move () => `failed: ${reason}` }),
      })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  const kinds = Array<String>("text", "remove", "layer");
  expect(log.takeStarting(in kinds)).toEqual("layer 2 in 1\nlayer 2 hidden = true\ntext 3 in 2\ntext 4 in 1\ntext 4 = loading");
  value.fail("offline");
  rt.flush();
  expect(log.takeStarting(in kinds)).toEqual("remove 4\nremove 3\nremove 2\ntext 5 in 1\ntext 5 = failed: offline");
}

@thread(main)
test "a Loading's until holds its child too, whatever comes first, and only until the child first shows" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const name = rt.asyncValue<String>();
  const ready = rt.signal(true);
  const content: View = Column({
    children: Array<View>(
      Loading({
        until: move () => ready.get(),
        child: move (): View => Text({ value: move () => try name.get() }),
        fallback: (): View => Text({ value: () => "loading" }),
      })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  const kinds = Array<String>("text", "remove", "layer");
  expect(log.takeStarting(in kinds)).toEqual("layer 2 in 1\nlayer 2 hidden = true\ntext 3 in 2\ntext 4 in 1\ntext 4 = loading");
  ready.set(false);
  name.resolve("Ada");   // loaded, but not ready
  rt.flush();
  expect(log.takeStarting(in kinds)).toEqual("text 3 = Ada");
  ready.set(true);
  rt.flush();
  expect(log.takeStarting(in kinds)).toEqual("remove 4\nlayer 2 hidden = false");
  ready.set(false);
  rt.flush();
  expect(log.takeStarting(in kinds)).toEqual("");
}

@thread(main)
test "a page that waits in a Loading has the size it will show at, beside the fallback's own" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const ready = rt.signal(false);
  const content: View = Loading({
    until: move () => ready.get(),
    child: (): View => Column({ children: Array<View>(WebView({ entry: "web/index.html" })) }),
    fallback: (): View => Row({ style: () => Style({ width: Length.fixed(50), height: Length.fixed(20) }) }),
  });
  let tree = mount(window, rt, in content, (): void => {});
  tree.arrange();
  const frames = Array<String>("frame", "layer 1 hidden");
  expect(log.takeStarting(in frames)).toEqual("layer 1 hidden = true\nframe 2 = 0,0 400x300\nframe 3 = 0,0 400x300\nframe 4 = 0,0 50x20");
  window.resize(500, 200);
  tree.arrange();
  expect(log.takeStarting(in frames)).toEqual("frame 2 = 0,0 500x200\nframe 3 = 0,0 500x200");
  ready.set(true);
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in frames)).toEqual("layer 1 hidden = false");
}

@thread(main)
test "a WebView's onLoad runs and settles once its page has loaded and drawn" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const loads = rt.signal(0);
  const counts = loads;
  const content: View = WebView({ entry: "web/index.html", onLoad: move () => counts.update((in was: i32) => was + 1) });
  const settles = log;
  let tree = mount(window, rt, in content, move (): void => {
    let lines = settles;
    lines.add("settle");
  });
  log.clear();
  window.loadPage(1);
  rt.flush();
  expect(loads.peek()).toEqual(1);
  expect(log.takeStarting(Array<String>("settle"))).toEqual("settle");
  window.loadPage(1);   // loaded again
  rt.flush();
  expect(loads.peek()).toEqual(2);
}

@thread(main)
test "a page that can't load fails into the Errored around it, and retry makes it again; one that has loaded stays" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const saved = new Retry({ run: Option.none });
  const kept = saved;
  const content: View = Column({
    children: Array<View>(
      Errored({
        child: (): View => Loading({
          until: () => false,
          child: (): View => WebView({ entry: "web/index.html" }),
          fallback: (): View => Text({ value: () => "loading" }),
        }),
        fallback: move (reason: String, retry: @thread(main) () => void): View => {
          let keeps = kept;
          keeps.run = Option.some(retry);
          return Text({ value: move () => `failed: ${reason}` });
        },
      })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  const kinds = Array<String>("text", "page", "remove");
  expect(log.takeStarting(in kinds)).toEqual("page 3 in 2: web/index.html\ntext 4 in 1\ntext 4 = loading");
  window.failPage(3, "It isn't there");
  rt.flush();
  expect(log.takeStarting(in kinds)).toEqual("remove 4\nremove 3\nremove 2\ntext 5 in 1\ntext 5 = failed: It isn't there");
  saved.call();
  rt.flush();
  expect(log.takeStarting(in kinds)).toEqual("remove 5\npage 7 in 6: web/index.html\ntext 8 in 1\ntext 8 = loading");
  window.loadPage(7);
  window.failPage(7, "Gone since");
  rt.flush();
  expect(log.takeStarting(in kinds)).toEqual("");
}

@thread(main)
test "an async view's ready branch reads with try and keeps its text while it reloads" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const first = rt.asyncValue<String>();
  const second = rt.asyncValue<String>();
  const which = rt.signal(0);
  const page = rt.asyncMemo(move (): String => {
    if (which.get() == 0) return try first.get();
    return try second.get();
  });
  const content: View = Column({
    children: Array<View>(
      Async({
        status: move () => page.state(),
        loading: (): View => Text({ value: () => "loading" }),
        failed: (reason: String): View => Text({ value: move () => `failed: ${reason}` }),
        ready: move (): View => Text({ value: move () => try page.get() }),
      })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.takeStarting(Array<String>("text", "remove"))).toEqual("text 2 in 1\ntext 2 = loading");
  first.resolve("one");
  rt.flush();
  expect(log.takeStarting(Array<String>("text", "remove"))).toEqual("remove 2\ntext 3 in 1\ntext 3 = one");
  which.set(1);   // reloads: ready stays, and its text keeps "one"
  rt.flush();
  expect(log.takeStarting(Array<String>("text", "remove"))).toEqual("");
  second.resolve("two");
  rt.flush();
  expect(log.takeStarting(Array<String>("text", "remove"))).toEqual("text 3 = two");
}

@thread(main)
test "hiding a child hides what it shows; closing the window takes shown children out" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const outer = rt.signal(true);
  const inner = rt.signal(true);
  const content: View = Column({
    children: Array<View>(
      Show({
        when: move () => outer.get(),
        child: move (): View => Row({
          children: Array<View>(Show({ when: move () => inner.get(), child: (): View => Text({ value: () => "inner" }) })),
        }),
      }),
      Show({ when: () => true, child: (): View => Text({ value: () => "kept" }) })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.take()).toEqual("container 1 in 0\ncontainer 2 in 1\ntext 3 in 1\ntext 4 in 2\ntext 3 = kept\ntext 4 = inner\nframe 1 = 0,0 400x300\nframe 2 = 0,0 100x20\nframe 3 = 0,20 100x20\nframe 4 = 0,0 100x20");
  outer.set(false);
  rt.flush();
  expect(log.take()).toEqual("remove 4\nremove 2");
  tree.dispose();
  expect(log.take()).toEqual("remove 3\nrelease");
}

@thread(main)
test "a popover builds its content against its anchor while shown; the user closing it sets shown false" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const shown = rt.signal(false);
  const label = rt.signal("B");
  const content: View = Column({
    children: Array<View>(
      Popover({ anchor: Text({ value: () => "A" }), open: shown, content: move (): View => Text({ value: move () => label.get() }) })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  log.clear();
  shown.set(true);
  rt.flush();
  tree.arrange();
  expect(log.take()).toEqual("popover 3 at 2 bottom\ntext 4 in 3\ntext 4 = B\nsize 3 = 100x20\nframe 4 = 0,0 100x20");
  window.dismiss(3);
  rt.flush();
  tree.arrange();
  expect(shown.get()).toEqual(false);
  expect(log.take()).toEqual("close 3\nremove 3 4");
  label.set("B2");
  rt.flush();
  expect(log.take()).toEqual("");
  shown.set(true);
  rt.flush();
  tree.arrange();
  expect(log.take()).toEqual("popover 5 at 2 bottom\ntext 6 in 5\ntext 6 = B2\nsize 5 = 100x20\nframe 6 = 0,0 100x20");
  tree.dispose();
  expect(log.take()).toEqual("close 5\nremove 5 6\nrelease");
}

@thread(main)
test "a popover is its width and height where given; an anchor with no view points it from the parent" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const shown = rt.signal(true);
  const content: View = Column({
    children: Array<View>(
      Popover({
        anchor: Spacer(),
        open: shown,
        edge: PopoverEdge.trailing,
        width: 240,
        content: (): View => Column({ children: Array<View>(Text({ value: () => "A" }), Text({ value: () => "B" })) }),
      })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.take()).toEqual("container 1 in 0\npopover 2 at 1 trailing\ncontainer 3 in 2\ntext 4 in 3\ntext 5 in 3\ntext 4 = A\ntext 5 = B\nframe 1 = 0,0 400x300\nsize 2 = 240x40\nframe 3 = 0,0 240x40\nframe 4 = 0,0 100x20\nframe 5 = 0,20 100x20");
}

@thread(main)
test "a sheet adds nothing in place, builds its content over the window while shown, and Esc sets shown false" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const shown = rt.signal(false);
  const name = rt.signal("Inbox");
  const content: View = Column({
    children: Array<View>(
      Text({ value: () => "A" }),
      Sheet({ open: shown, width: 320, content: move (): View => Text({ value: move () => name.get() }) }),
      Text({ value: () => "B" })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.take()).toEqual("container 1 in 0\ntext 2 in 1\ntext 3 in 1\ntext 2 = A\ntext 3 = B\nframe 1 = 0,0 400x300\nframe 2 = 0,0 100x20\nframe 3 = 0,20 100x20");
  shown.set(true);
  rt.flush();
  tree.arrange();
  expect(log.take()).toEqual("sheet 4 over 1\ntext 5 in 4\ntext 5 = Inbox\nsize 4 = 320x20\nframe 5 = 0,0 320x20");
  window.dismiss(4);
  rt.flush();
  tree.arrange();
  expect(shown.get()).toEqual(false);
  expect(log.take()).toEqual("close 4\nremove 4 5");
  shown.set(true);
  rt.flush();
  tree.arrange();
  expect(log.take()).toEqual("sheet 6 over 1\ntext 7 in 6\ntext 7 = Inbox\nsize 6 = 320x20\nframe 7 = 0,0 320x20");
  tree.dispose();
  expect(log.take()).toEqual("close 6\nremove 6 7\nrelease");
}

@thread(main)
test "a sheet in a sheet slides over it, and closing the outer one closes the inner one first" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const outer = rt.signal(true);
  const inner = rt.signal(true);
  const content: View = Sheet({
    open: outer,
    content: move (): View => Column({
      children: Array<View>(
        Text({ value: () => "outer" }),
        Sheet({ open: inner, content: (): View => Text({ value: () => "inner" }) })
      ),
    }),
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.take()).toEqual("sheet 1 over 0\ncontainer 2 in 1\ntext 3 in 2\ntext 3 = outer\nsheet 4 over 2\ntext 5 in 4\ntext 5 = inner\nsize 1 = 100x20\nframe 2 = 0,0 100x20\nframe 3 = 0,0 100x20\nsize 4 = 100x20\nframe 5 = 0,0 100x20");
  outer.set(false);
  rt.flush();
  tree.arrange();
  expect(log.take()).toEqual("close 4\nremove 4 5\nclose 1\nremove 1 2 3");
}

@thread(main)
test "tabs show the tab at selection, build its content the first time it's selected, and keep it after" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const selection = rt.signal(usize(1));
  const content: View = Tabs({
    selection: selection,
    tabs: Array<Tab>(
      Tab({ label: () => "General", content: (): View => Text({ value: () => "general" }) }),
      Tab({ label: () => "Advanced", content: (): View => Text({ value: () => "advanced" }) }),
    ),
  });
  let tree = started(window, log, rt, in content);
  expect(log.take()).toEqual("tabs 1 in 0\ntab 2 in 1\ntab 3 in 1\ntab label 2 = General\ntab label 3 = Advanced\nselection 1 = 1\ntext 4 in 3\ntext 4 = advanced");
  window.choose(1, 0);
  rt.flush();
  tree.arrange();
  expect(selection.get()).toEqual(usize(0));
  expect(log.take()).toEqual("settled\nselection 1 = 0\ntext 5 in 2\ntext 5 = general\nframe 1 = 0,0 400x300\nframe 4 = 0,0 400x300\nframe 5 = 0,0 400x300");
  window.choose(1, 1);
  rt.flush();
  tree.arrange();
  expect(log.take()).toEqual("settled\nselection 1 = 1");
  // Past the tabs: the tab view keeps its tab.
  selection.set(5);
  rt.flush();
  expect(log.take()).toEqual("selection 1 = 5");
}

@thread(main)
test "when tabs go, what their tabs show stops and goes first" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const shown = rt.signal(true);
  const selection = rt.signal(usize(0));
  const content: View = Show({
    when: move () => shown.get(),
    child: move (): View => Tabs({
      selection: selection,
      tabs: Array<Tab>(
        Tab({ label: () => "One", content: (): View => Text({ value: () => "one" }) }),
        Tab({ label: () => "Two", content: (): View => Text({ value: () => "two" }) }),
      ),
    }),
  });
  let tree = started(window, log, rt, in content);
  selection.set(1);
  rt.flush();
  expect(log.take()).toEqual("tabs 1 in 0\ntab 2 in 1\ntab 3 in 1\ntab label 2 = One\ntab label 3 = Two\nselection 1 = 0\ntext 4 in 2\ntext 4 = one\nselection 1 = 1\ntext 5 in 3\ntext 5 = two");
  shown.set(false);
  rt.flush();
  expect(log.take()).toEqual("remove 4\nremove 5\nremove 1 2 3");
}

// Twenty texts, each 20 tall, under an "older" text shown while `older` is.
@thread(main)
function history(older: Signal<boolean>): Array<View> {
  let children = Array<View>(Show({ when: move () => older.get(), child: (): View => Text({ value: () => "older" }) }));
  let index = 0;
  while (index < 20) {
    children.push(Text({ value: () => "message" }));
    index = index + 1;
  }
  return children;
}

@thread(main)
test "a scroll's content is as wide as the scroll and as tall as it needs; scrolled down, what's on screen stays put when content comes above it" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const older = rt.signal(false);
  const content: View = Scroll({ content: Column({ children: history(older) }) });
  let tree = mount(window, rt, in content, (): void => {});
  const watched = Array<String>("scroll", "frame 1 ", "frame 2 ", "frame 3 ", "frame 4 ");
  expect(log.takeStarting(in watched)).toEqual("scroll 1 in 0\nscroll content 2 in 1\nframe 1 = 0,0 400x300\nframe 2 = 0,0 400x400\nframe 3 = 0,0 400x400\nframe 4 = 0,0 100x20");
  window.scroll(1, 100);
  older.set(true);
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in watched)).toEqual("frame 2 = 0,0 400x420\nframe 3 = 0,0 400x420\nframe 4 = 0,20 100x20\nscroll 1 to 120");
  window.scroll(1, 0);
  older.set(false);
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in watched)).toEqual("frame 2 = 0,0 400x400\nframe 3 = 0,0 400x400\nframe 4 = 0,0 100x20");
  older.set(true);
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in watched)).toEqual("frame 2 = 0,0 400x420\nframe 3 = 0,0 400x420\nframe 4 = 0,20 100x20");
}

@thread(main)
test "a layout leaves a scroll that bounces where it is, past either edge" {
  const anchors = Array<ScrollAnchor>(ScrollAnchor.top, ScrollAnchor.bottom);
  for (const anchor of anchors) {
    let log = new Log({ lines: Array<String>() });
    const window = new RecordingWindow(log, 400, 300);
    const rt = new Runtime(RuntimeOptions());
    const content: View = Scroll({ anchor: anchor, content: Column({ children: history(rt.signal(false)) }) });
    let tree = mount(window, rt, in content, (): void => {});
    const watched = Array<String>("scroll 1 to");
    const mounted = log.takeStarting(in watched);
    window.scroll(1, 0);
    window.bounce(-30);
    tree.arrange();
    expect(log.takeStarting(in watched)).toEqual("");
    window.scroll(1, 100);
    window.bounce(40);
    tree.arrange();
    expect(log.takeStarting(in watched)).toEqual("");
  }
}

@thread(main)
test "a scroll's content leaves room for a scroll bar beside it while there's more than fits" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 390);
  window.showScrollBars(24);
  const rt = new Runtime(RuntimeOptions());
  const older = rt.signal(true);
  const content: View = Scroll({ content: Column({ children: history(older) }) });
  let tree = mount(window, rt, in content, (): void => {});
  const watched = Array<String>("frame 3 ");
  expect(log.takeStarting(in watched)).toEqual("frame 3 = 0,0 376x420");
  window.resize(400, 420);
  tree.arrange();
  expect(log.takeStarting(in watched)).toEqual("frame 3 = 0,0 400x420");
  window.resize(400, 300);
  tree.arrange();
  expect(log.takeStarting(in watched)).toEqual("frame 3 = 0,0 376x420");
}

// Up to 25 messages, the first `count` shown, under an "older" text shown
// while `older` is.
@thread(main)
function chat(older: Signal<boolean>, count: Signal<i32>): Array<View> {
  let children = Array<View>(Show({ when: move () => older.get(), child: (): View => Text({ value: () => "older" }) }));
  let index: i32 = 1;
  while (index <= 25) {
    const at = index;
    children.push(Show({ when: move () => count.get() >= at, child: (): View => Text({ value: () => "message" }) }));
    index = index + 1;
  }
  return children;
}

@thread(main)
test "a bottom-anchored scroll starts at the end and stays there; scrolled up, new messages and older ones don't move what's on screen" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const older = rt.signal(false);
  const count = rt.signal(i32(3));
  const content: View = Scroll({ anchor: ScrollAnchor.bottom, content: Column({ children: chat(older, count) }) });
  let tree = mount(window, rt, in content, (): void => {});
  const watched = Array<String>("scroll 1", "frame 2 ", "frame 3 ");
  expect(log.takeStarting(in watched)).toEqual("scroll 1 in 0\nframe 2 = 0,0 400x300\nframe 3 = 0,240 400x60");
  count.set(20);
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in watched)).toEqual("frame 2 = 0,0 400x400\nframe 3 = 0,0 400x400\nscroll 1 to 100");
  window.scroll(1, 40);
  count.set(21);
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in watched)).toEqual("frame 2 = 0,0 400x420\nframe 3 = 0,0 400x420");
  older.set(true);
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in watched)).toEqual("frame 2 = 0,0 400x440\nframe 3 = 0,0 400x440\nscroll 1 to 60");
  window.scroll(1, 140);
  window.resize(400, 200);
  expect(log.takeStarting(in watched)).toEqual("scroll 1 to 240");
}

@thread(main)
test "a window measures its views again on a display with another scale" {
  const log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const content: View = Column({ children: Array<View>(Text({ value: () => "One" }), Text({ value: () => "Two" })) });
  let tree = mount(window, rt, in content, (): void => {});
  const watched = Array<String>("frame 3 ");
  expect(log.takeStarting(in watched)).toEqual("frame 3 = 0,20 100x20");
  window.rescale(2);
  expect(log.takeStarting(in watched)).toEqual("frame 3 = 0,40 200x40");
}

// Mounts `content` in `window` with a settle that logs, and runs its
// effects: the log has what mounting asked, then what the effects did.
@thread(main)
function started(window: RecordingWindow, log: Log, rt: Runtime, in content: View): WindowTree {
  let tree = WindowTree.create(window, rt, move (): void => {
    log.add("settled");
  }, (): void => {});
  tree.mountContent(in content);
  tree.start();
  rt.flush();
  return tree;
}

@thread(main)
test "a checkbox's and a switch's clicks set their signal and settle; setting the signal shows in them" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const agreed = rt.signal(false);
  const live = rt.signal(true);
  const content: View = Column({
    children: Array<View>(
      Checkbox({ value: agreed, title: () => "I agree" }),
      Switch({ value: live, label: () => "Live", size: () => ControlSize.small }),
    ),
  });
  let tree = started(window, log, rt, in content);
  expect(log.take()).toEqual("container 1 in 0\ncheckbox 2 in 1\nswitch 3 in 1\ntext 2 = I agree\non 2 = false\nenabled 2 = true\nlabel 3 = Live\non 3 = true\nenabled 3 = true\nsize 3 = small");
  window.toggle(2, true);
  rt.flush();
  expect(agreed.get()).toEqual(true);
  expect(log.take()).toEqual("settled\non 2 = true");
  live.set(false);
  rt.flush();
  expect(log.take()).toEqual("on 3 = false");
}

@thread(main)
test "a slider starts in its range; dragging sets its signal and settles, and setting the signal moves it" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const volume = rt.signal(f64(2.5));
  const top = rt.signal(f64(10));
  const content: View = Slider({ value: volume, max: move () => top.get() });
  let tree = started(window, log, rt, in content);
  expect(log.take()).toEqual("slider 1 in 0\nrange 1 = 0 to 10\nvalue 1 = 2.5\nenabled 1 = true");
  window.slide(1, 7.5);
  rt.flush();
  expect(volume.get()).toEqual(7.5);
  expect(log.take()).toEqual("settled\nvalue 1 = 7.5");
  volume.set(1.0);
  rt.flush();
  expect(log.take()).toEqual("value 1 = 1");
  // A range that moves past the value clamps the signal, so what a text
  // shows of it matches the slider; growing the range again keeps it.
  top.set(0.5);
  rt.flush();
  expect(log.take()).toEqual("range 1 = 0 to 0.5\nvalue 1 = 0.5");
  expect(volume.get()).toEqual(0.5);
  top.set(10.0);
  rt.flush();
  expect(log.take()).toEqual("range 1 = 0 to 10");
  expect(volume.get()).toEqual(0.5);
}

@thread(main)
test "a text area shows its signal; typing sets it and settles; disabling it shows" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const notes = rt.signal("first line");
  const editable = rt.signal(true);
  const content: View = TextArea({ value: notes, enabled: move () => editable.get() });
  let tree = started(window, log, rt, in content);
  expect(log.take()).toEqual("text area 1 in 0\nfield 1 = first line\nenabled 1 = true");
  window.edit(1, "first line\nsecond");
  rt.flush();
  expect(notes.get()).toEqual("first line\nsecond");
  expect(log.take()).toEqual("settled\nfield 1 = first line\nsecond");
  editable.set(false);
  rt.flush();
  expect(log.take()).toEqual("enabled 1 = false");
}

@thread(main)
test "a stepper starts in its range with its step; a click sets its signal and settles, and setting the signal shows" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const copies = rt.signal(f64(2));
  const by = rt.signal(f64(2));
  const content: View = Stepper({ value: copies, min: () => 1.0, max: () => 10.0, step: move () => by.get() });
  let tree = started(window, log, rt, in content);
  expect(log.take()).toEqual("stepper 1 in 0\nrange 1 = 1 to 10\nstep 1 = 2\nvalue 1 = 2\nenabled 1 = true");
  window.slide(1, 4.0);
  rt.flush();
  expect(copies.get()).toEqual(4.0);
  expect(log.take()).toEqual("settled\nvalue 1 = 4");
  copies.set(9.0);
  rt.flush();
  expect(log.take()).toEqual("value 1 = 9");
  by.set(3.0);
  rt.flush();
  expect(log.take()).toEqual("step 1 = 3");
}

@thread(main)
test "a text field's placeholder, a tab's label and a page's zoom change with the signals they read" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const count = rt.signal(i32(3));
  const zoom = rt.signal(f64(1));
  const content: View = Column({
    children: Array<View>(
      TextField({ value: rt.signal(""), placeholder: move () => `Search ${count.get()} notes` }),
      Tabs({
        selection: rt.signal(usize(0)),
        tabs: Array<Tab>(Tab({ label: move () => `Inbox (${count.get()})`, content: (): View => Text({ value: () => "inbox" }) })),
      }),
      WebView({ entry: "web/index.html", zoom: move () => zoom.get() }),
    ),
  });
  let tree = started(window, log, rt, in content);
  const watched = Array<String>("placeholder", "tab label", "zoom");
  expect(log.takeStarting(in watched)).toEqual("placeholder 2 = Search 3 notes\ntab label 4 = Inbox (3)\nzoom 5 = 1");
  count.set(4);
  zoom.set(1.25);
  rt.flush();
  expect(log.takeStarting(in watched)).toEqual("placeholder 2 = Search 4 notes\ntab label 4 = Inbox (4)\nzoom 5 = 1.25");
}

@thread(main)
test "a control is called by its own label, or by the row's around it, also when it's mounted later" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const name = rt.signal("Volume");
  const more = rt.signal(false);
  const level = rt.signal(f64(1));
  const content: View = Column({
    children: Array<View>(
      Row({
        label: Option.some(move (): String => name.get()),
        children: Array<View>(
          Slider({ value: level }),
          Stepper({ value: level, label: Option.some((): String => "Fine volume") }),
          Show({ when: move () => more.get(), child: move (): View => TextField({ value: rt.signal("") }) }),
        ),
      }),
      Slider({ value: level }),
    ),
  });
  let tree = started(window, log, rt, in content);
  const watched = Array<String>("label");
  expect(log.takeStarting(in watched)).toEqual("label 3 = Volume\nlabel 4 = Fine volume");
  more.set(true);
  rt.flush();
  expect(log.takeStarting(in watched)).toEqual("label 6 = Volume");
  name.set("Loudness");
  rt.flush();
  expect(log.takeStarting(in watched)).toEqual("label 3 = Loudness\nlabel 6 = Loudness");
}

@thread(main)
function pressing(key: Key, text: String = ""): KeyPress {
  return KeyPress({ key: key, text: text, command: false, shift: false, option: false, control: false, repeated: false });
}

@thread(main)
test "a key goes to the view with the keyboard, then outward, until one uses it; each that hears it settles" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const draft = rt.signal("");
  const content: View = Column({
    onKey: move (in press: KeyPress): boolean => {
      log.add(`column ${press.text}`);
      return press.key == Key.escape;
    },
    children: Array<View>(
      TextField({
        value: draft,
        onKey: move (in press: KeyPress): boolean => {
          log.add(`field ${press.text}`);
          if (press.key == Key.a) draft.set("typed");
          return press.key == Key.a;
        },
      }),
      Button({ title: () => "Go", onPress: () => {} }),
    ),
  });
  let tree = mount(window, rt, in content, move (): void => {
    log.add("settled");
  });
  log.clear();
  expect(window.key(2, pressing(Key.a, "a"))).toEqual(true);
  expect(log.take()).toEqual("field a\nsettled");
  rt.flush();
  expect(draft.get()).toEqual("typed");
  log.clear();
  expect(window.key(2, pressing(Key.b, "b"))).toEqual(false);
  expect(log.take()).toEqual("field b\nsettled\ncolumn b\nsettled");
  expect(window.key(3, pressing(Key.escape))).toEqual(true);
  expect(log.take()).toEqual("column \nsettled");
}

@thread(main)
test "every kind of view with a tooltip shows it, also as Zapp draws it, and follows its signals" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const on = rt.signal(false);
  const at = rt.signal(usize(0));
  const level = rt.signal(f64(0));
  const hint = rt.signal("first");
  const day = rt.signal(CalendarDate({ year: 2026, month: 12, day: 31 }));
  const options = Array<String>("One");
  const others = Array<String>("One");
  const content: View = Column({
    tooltip: (): String => "column",
    children: Array<View>(
      Row({ tooltip: (): String => "row" }),
      Overlay({ tooltip: (): String => "overlay" }),
      Text({ value: () => "", tooltip: move (): String => hint.get() }),
      Image({ source: () => ImageSource.icon(Icon.check), tooltip: (): String => "image" }),
      Button({ title: () => "", onPress: () => {}, tooltip: (): String => "button" }),
      Button({ title: () => "", onPress: () => {}, box: (state: PressState): Box => Box(), tooltip: (): String => "drawn button" }),
      Pressable({ onPress: () => {}, content: (state: PressState): View => Text({ value: () => "" }), tooltip: (): String => "pressable" }),
      DropTarget({ onDrop: (paths: Array<String>): void => {}, content: (state: DropState): View => Text({ value: () => "" }), tooltip: (): String => "drop target" }),
      TextField({ value: rt.signal(""), tooltip: (): String => "field" }),
      TextArea({ value: rt.signal(""), tooltip: (): String => "area" }),
      Checkbox({ value: on, title: () => "", tooltip: (): String => "checkbox" }),
      Checkbox({ value: on, title: () => "", tint: (): Color => Color.accent, tooltip: (): String => "drawn checkbox" }),
      Switch({ value: on, label: () => "", tooltip: (): String => "switch" }),
      Switch({ value: on, label: () => "", tint: (): Color => Color.accent, tooltip: (): String => "drawn switch" }),
      Slider({ value: level, tooltip: (): String => "slider" }),
      Stepper({ value: level, tooltip: (): String => "stepper" }),
      DatePicker({ value: day, tooltip: (): String => "date picker" }),
      Picker({ selection: at, options: move () => copy options, tooltip: (): String => "picker" }),
      Segmented({ selection: at, options: move () => copy others, tooltip: (): String => "segmented" }),
      Progress({ tooltip: (): String => "progress" }),
    ),
  });
  let tree = started(window, log, rt, in content);
  const watched = Array<String>("tooltip");
  let shown = "";
  const lines = log.takeStarting(in watched).split("\n");
  for (const line of lines) {
    shown = `${shown}${line.split(" = ")[1]}, `;
  }
  expect(shown).toEqual("drawn button, drawn checkbox, drawn switch, column, row, overlay, first, image, button, pressable, drop target, field, area, checkbox, switch, slider, stepper, date picker, picker, segmented, progress, ");
  hint.set("second");
  rt.flush();
  expect(log.takeStarting(in watched)).toEqual("tooltip 4 = second");
}

@thread(main)
test "a password field is another control, and a field can be turned off" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const open = rt.signal(false);
  const content: View = Column({
    children: Array<View>(
      TextField({ value: rt.signal("ada"), enabled: move () => open.get() }),
      TextField({ value: rt.signal("secret"), kind: FieldKind.password }),
    ),
  });
  let tree = started(window, log, rt, in content);
  const watched = Array<String>("password", "enabled");
  expect(log.takeStarting(in watched)).toEqual("password 3\nenabled 2 = false\nenabled 3 = true");
  open.set(true);
  rt.flush();
  expect(log.takeStarting(in watched)).toEqual("enabled 2 = true");
}

@thread(main)
test "a date picker shows its day; picking one sets it and settles; a calendar is the other kind" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const due = rt.signal(CalendarDate({ year: 2026, month: 12, day: 18 }));
  const content: View = Column({
    children: Array<View>(
      DatePicker({ value: due }),
      DatePicker({ value: due, kind: DatePickerKind.calendar })
    ),
  });
  let tree = started(window, log, rt, in content);
  expect(log.take()).toEqual("container 1 in 0\ndate field 2 in 1\ncalendar 3 in 1\ndate 2 = 2026-12-18\nenabled 2 = true\ndate 3 = 2026-12-18\nenabled 3 = true");
  window.pick(3, CalendarDate({ year: 2027, month: 1, day: 4 }));
  rt.flush();
  expect(due.get().day).toEqual(4);
  expect(log.take()).toEqual("settled\ndate 2 = 2027-1-4\ndate 3 = 2027-1-4");
}

@thread(main)
test "a picker's selection resets when the option it's on goes, and the picker shows that" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const more = rt.signal(true);
  const chosen = rt.signal(move (in previous: Option<usize>): usize => {
    const count: usize = more.get() ? 3 : 2;
    const kept = previous ?? 1;
    return kept < count ? kept : 1;
  });
  const content: View = Picker({
    selection: chosen,
    options: move (): Array<String> => {
      if (more.get()) return Array<String>("Small", "Medium", "Huge");
      return Array<String>("Small", "Medium");
    },
  });
  let tree = started(window, log, rt, in content);
  window.choose(1, 2);
  rt.flush();
  expect(chosen.get()).toEqual(usize(2));
  log.clear();
  more.set(false);
  rt.flush();
  expect(log.take()).toEqual("options 1 = Small, Medium\nselection 1 = 1");
}

@thread(main)
test "a picker and a segmented control show their options and the selection; picking sets it and settles; new options show" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const chosen = rt.signal(usize(1));
  const more = rt.signal(false);
  const content: View = Column({
    children: Array<View>(
      Picker({
        selection: chosen,
        options: move (): Array<String> => {
          if (more.get()) return Array<String>("Small", "Medium", "Large", "Huge");
          return Array<String>("Small", "Medium", "Large");
        },
      }),
      Segmented({ selection: chosen, options: () => Array<String>("S", "M", "L") }),
    ),
  });
  let tree = started(window, log, rt, in content);
  expect(log.take()).toEqual("container 1 in 0\npopup 2 in 1\nsegmented 3 in 1\noptions 2 = Small, Medium, Large\nselection 2 = 1\nenabled 2 = true\noptions 3 = S, M, L\nselection 3 = 1\nenabled 3 = true");
  window.choose(3, 2);
  rt.flush();
  expect(chosen.get()).toEqual(usize(2));
  expect(log.take()).toEqual("settled\nselection 2 = 2\nselection 3 = 2");
  more.set(true);
  rt.flush();
  expect(log.take()).toEqual("options 2 = Small, Medium, Large, Huge\nselection 2 = 2");
  // Past the segmented control's options: it shows none, and the signal keeps 3.
  // The picker's effect re-ran last, so it runs last now.
  chosen.set(3);
  rt.flush();
  expect(log.take()).toEqual("selection 3 = 3\nselection 2 = 3");
  expect(chosen.get()).toEqual(usize(3));
}

@thread(main)
test "a progress shows its value, or is indeterminate without one; a bar grows across and a spinner takes its own size" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const done = rt.signal(f64(0.5));
  const content: View = Column({
    children: Array<View>(
      Progress({ value: move () => done.get() }),
      Progress({ kind: ProgressKind.spinner }),
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  const watched = Array<String>("bar", "indeterminate", "value", "frame 2 ", "frame 3 ");
  expect(log.takeStarting(in watched)).toEqual("bar 2 in 1\nindeterminate spinner 3 in 1\nvalue 2 = 0.5\nframe 2 = 0,0 400x20\nframe 3 = 0,20 100x20");
  done.set(0.75);
  rt.flush();
  expect(log.take()).toEqual("value 2 = 0.75");
}

@thread(main)
test "an image shows its source and fills its frame by its scaling; an icon takes its font, color, and label; a new source shows" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const cover = rt.signal(ImageSource.file("images/cover.png"));
  const starred = rt.signal(false);
  const content: View = Column({
    children: Array<View>(
      Image({ source: move () => cover.get(), scaling: ImageScaling.fill, style: () => Style({ width: Length.fixed(120), height: Length.fixed(80) }) }),
      Image({
        source: () => ImageSource.icon(Icon.star),
        font: () => Font.text(TextStyle.title),
        color: move () => starred.get() ? Color.accent : Color.secondaryLabel,
        label: () => "Favorite",
      }),
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  const watched = Array<String>("image", "font", "tint", "label", "frame 2 ", "frame 3 ");
  expect(log.takeStarting(in watched)).toEqual("image 2 in 1, fill\nimage 3 in 1, fit\nimage 2 = file images/cover.png\nimage 3 = symbol star\nfont 3 = title\ntint 3 = secondaryLabel\nlabel 3 = Favorite\nframe 2 = 0,0 120x80\nframe 3 = 0,80 100x20");
  cover.set(ImageSource.file("images/back.png"));
  rt.flush();
  expect(log.take()).toEqual("image 2 = file images/back.png");
  starred.set(true);
  rt.flush();
  expect(log.take()).toEqual("tint 3 = accent");
}

@thread(main)
test "an image given one side keeps its shape, and one too wide shrinks; an icon and one at its own size don't" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 60, 300);
  const rt = new Runtime(RuntimeOptions());
  const shown = rt.signal(ImageSource.file("images/a.png"));
  const content: View = Column({
    children: Array<View>(
      Image({ source: () => ImageSource.file("images/a.png"), height: () => Length.fixed(10) }),
      Image({ source: () => ImageSource.file("images/a.png"), scaling: ImageScaling.none, height: () => Length.fixed(10) }),
      Image({ source: move () => shown.get() }),
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  const frames = Array<String>("frame 2 ", "frame 3 ", "frame 4 ");
  expect(log.takeStarting(in frames)).toEqual("frame 2 = 0,0 50x10\nframe 3 = 0,10 100x10\nframe 4 = 0,20 60x12");
  shown.set(ImageSource.icon(Icon.star));
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in frames)).toEqual("frame 4 = 0,20 100x20");
}

struct Todo {
  id: String;
  title: String;
}

@thread(main)
test "each item gets a child in order; a kept key keeps its views and takes the new item; a gone key's views go" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const todos = rt.signal(Array<Todo>(Todo({ id: "a", title: "A" }), Todo({ id: "b", title: "B" })));
  const content: View = Column({
    children: Array<View>(
      Text({ value: () => "head" }),
      Each<Todo>({
        items: move () => todos.get(),
        key: (in todo: Todo): String => copy todo.id,
        view: (todo: @thread(main) () => Todo): View => Text({ value: move (): String => {
          const current = todo();
          return copy current.title;
        } }),
      }),
      Text({ value: () => "foot" })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.take()).toEqual("container 1 in 0\ntext 2 in 1\ntext 3 in 1\ntext 2 = head\ntext 4 in 1\nstack 4 over 2\ntext 5 in 1\nstack 5 over 4\ntext 3 = foot\ntext 4 = A\ntext 5 = B\nframe 1 = 0,0 400x300\nframe 2 = 0,0 100x20\nframe 3 = 0,60 100x20\nframe 4 = 0,20 100x20\nframe 5 = 0,40 100x20");
  todos.set(Array<Todo>(Todo({ id: "b", title: "B2" }), Todo({ id: "c", title: "C" }), Todo({ id: "a", title: "A" })));
  rt.flush();
  tree.arrange();
  expect(log.take()).toEqual("text 6 in 1\nstack 6 over 5\nstack 4 over 6\ntext 6 = C\ntext 5 = B2\ntext 4 = A\nframe 3 = 0,80 100x20\nframe 4 = 0,60 100x20\nframe 5 = 0,20 100x20\nframe 6 = 0,40 100x20");
  todos.set(Array<Todo>(Todo({ id: "c", title: "C" })));
  rt.flush();
  tree.arrange();
  expect(log.take()).toEqual("remove 5\nremove 4\ntext 6 = C\nframe 3 = 0,40 100x20\nframe 6 = 0,20 100x20");
  tree.dispose();
  expect(log.take()).toEqual("remove 6\nrelease");
}

@thread(main)
test "a repeated key gets a child of its own, and the first one stays when the other goes" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const names = rt.signal(Array<String>("x", "x"));
  const content: View = Column({
    children: Array<View>(
      Each<String>({
        items: move () => names.get(),
        key: (in name: String): String => copy name,
        view: (name: @thread(main) () => String): View => Text({ value: move () => name() }),
      })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.takeStarting(Array<String>("text", "remove"))).toEqual("text 2 in 1\ntext 3 in 1\ntext 2 = x\ntext 3 = x");
  names.set(Array<String>("x"));
  rt.flush();
  expect(log.takeStarting(Array<String>("text", "remove"))).toEqual("remove 3\ntext 2 = x");
}

@thread(main)
test "a list makes a row only once it's on screen, keeps it by key, and drops it when it goes" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const todos = rt.signal(Array<Todo>(Todo({ id: "a", title: "A" }), Todo({ id: "b", title: "B" }), Todo({ id: "c", title: "C" })));
  const content: View = List<Todo>({
    items: move () => todos.get(),
    key: (in todo: Todo): String => copy todo.id,
    row: (todo: @thread(main) () => Todo): View => Text({ value: move (): String => {
      const current = todo();
      return copy current.title;
    } }),
    rowHeight: 30,
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.take()).toEqual("list 1 in 0, rows 30 tall\nrows 1: insert 0+3\nframe 1 = 0,0 400x300");
  const first = window.showRow(1, 0);
  expect(log.take()).toEqual("row 2 in 1 for 0\ntext 3 in 2\ntext 3 = A\nframe 3 = 0,0 400x30");
  // b goes, c moves above a, and d is new; a's row stays and shows its new title.
  todos.set(Array<Todo>(Todo({ id: "c", title: "C" }), Todo({ id: "a", title: "A2" }), Todo({ id: "d", title: "D" })));
  rt.flush();
  expect(log.take()).toEqual("rows 1: remove 1+1, move 1 to 0, insert 2+1\ntext 3 = A2");
  window.showRow(1, 2);
  expect(log.take()).toEqual("row 4 in 1 for 2\ntext 5 in 4\ntext 5 = D\nframe 5 = 0,0 400x30");
  window.resizeRow(1, first, 250);
  expect(log.take()).toEqual("frame 3 = 0,0 250x30");
  window.dropRow(1, first);
  expect(log.take()).toEqual("remove 2 3");
  todos.set(Array<Todo>(Todo({ id: "c", title: "C" }), Todo({ id: "a", title: "A3" }), Todo({ id: "d", title: "D2" })));
  rt.flush();
  expect(log.take()).toEqual("text 5 = D2");
  tree.dispose();
  expect(log.take()).toEqual("remove 4 5\nrelease");
}

@thread(main)
test "a list's selection holds the selected row's key, and setting the key selects its row" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const names = rt.signal(Array<String>("a", "b", "c"));
  const selected = rt.signal<Option<String>>(Option.none);
  const content: View = List<String>({
    items: move () => names.get(),
    key: (in name: String): String => copy name,
    row: (name: @thread(main) () => String): View => Text({ value: move () => name() }),
    selection: selected,
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.takeStarting(Array<String>("list", "rows", "selection"))).toEqual("list 1 in 0, rows as tall as their content, selectable\nrows 1: insert 0+3\nselection 1 = none\nselection 1 = none");
  window.pickRows(1, Array<RowSpan>(RowSpan({ at: 1, count: 1 })));
  rt.flush();
  expect(keyOf(selected)).toEqual("b");
  expect(log.take()).toEqual("selection 1 = 1");
  selected.set(Option.some("c"));
  rt.flush();
  expect(log.take()).toEqual("selection 1 = 2");
  // The selected row moves with its key.
  names.set(Array<String>("c", "a", "b"));
  rt.flush();
  expect(log.take()).toEqual("rows 1: move 2 to 0\nselection 1 = 0");
  window.pickRows(1, Array<RowSpan>());
  rt.flush();
  expect(keyOf(selected)).toEqual("none");
  expect(log.take()).toEqual("selection 1 = none");
  // A key with no row yet stays; one whose row goes doesn't.
  selected.set(Option.some("d"));
  rt.flush();
  names.set(Array<String>("c", "d"));
  rt.flush();
  expect(keyOf(selected)).toEqual("d");
  names.set(Array<String>("c"));
  rt.flush();
  expect(keyOf(selected)).toEqual("none");
}

@thread(main)
test "a list scrolls to the row the app selects, once both are there, and not to one the user picks" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 0);
  const rt = new Runtime(RuntimeOptions());
  const names = rt.signal(Array<String>("a", "b", "c", "d"));
  const selected = rt.signal<Option<String>>(Option.some("d"));
  const content: View = List<String>({
    items: move () => names.get(),
    key: (in name: String): String => copy name,
    row: (name: @thread(main) () => String): View => Text({ value: move () => name() }),
    selection: selected,
  });
  let tree = mount(window, rt, in content, (): void => {});
  const shows = Array<String>("show", "go");
  // The one it starts with waits for the list to have a size.
  expect(log.takeStarting(in shows)).toEqual("");
  window.resize(400, 300);
  tree.arrange();
  expect(log.takeStarting(in shows)).toEqual("show 3 in 1");
  // Once: the user can scroll away, and new items don't bring it back.
  names.set(Array<String>("z", "a", "b", "c", "d"));
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in shows)).toEqual("");
  // The user's pick, which an app may set again as it follows it.
  window.pickRows(1, Array<RowSpan>(RowSpan({ at: 2, count: 1 })));
  rt.flush();
  tree.arrange();
  selected.set(Option.some("b"));
  rt.flush();
  tree.arrange();
  expect(keyOf(selected)).toEqual("b");
  expect(log.takeStarting(in shows)).toEqual("");
  // The app's, back to one the list has shown before.
  selected.set(Option.some("d"));
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in shows)).toEqual("show 4 in 1");
  // One whose item is on its way.
  selected.set(Option.some("e"));
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in shows)).toEqual("");
  names.set(Array<String>("a", "b", "c", "d", "e"));
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in shows)).toEqual("show 4 in 1");
  // Another selection takes its place, by the app or by the user.
  selected.set(Option.some("f"));
  rt.flush();
  tree.arrange();
  selected.set(Option.some("a"));
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(in shows)).toEqual("show 0 in 1");
  selected.set(Option.some("g"));
  rt.flush();
  tree.arrange();
  window.pickRows(1, Array<RowSpan>(RowSpan({ at: 1, count: 1 })));
  rt.flush();
  tree.arrange();
  names.set(Array<String>("a", "b", "c", "d", "e", "f", "g"));
  rt.flush();
  tree.arrange();
  expect(keyOf(selected)).toEqual("b");
  expect(log.takeStarting(in shows)).toEqual("");
  tree.dispose();
}

@thread(main)
test "a list's selections hold the keys of all the selected rows, in the rows' order, without the ones that go" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const names = rt.signal(Array<String>("a", "b", "c", "d", "e"));
  const selected = rt.signal(Array<String>("e", "a"));
  const content: View = List<String>({
    items: move () => names.get(),
    key: (in name: String): String => copy name,
    row: (name: @thread(main) () => String): View => Text({ value: move () => name() }),
    selections: selected,
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.takeStarting(Array<String>("list", "selection"))).toEqual("list 1 in 0, rows as tall as their content, several selectable\nselection 1 = 0, 4\nselection 1 = 0, 4");
  window.pickRows(1, Array<RowSpan>(RowSpan({ at: 0, count: 1 }), RowSpan({ at: 2, count: 2 })));
  rt.flush();
  expect(joined(selected)).toEqual("a c d");
  expect(log.take()).toEqual("selection 1 = 0, 2+2");
  names.set(Array<String>("d", "b", "a"));
  rt.flush();
  expect(joined(selected)).toEqual("a d");
  expect(log.takeStarting(Array<String>("selection"))).toEqual("selection 1 = 0, 2\nselection 1 = 0, 2");
  // The app's don't scroll it, as `selection` does.
  selected.set(Array<String>("b"));
  rt.flush();
  tree.arrange();
  expect(log.take()).toEqual("selection 1 = 1");
}

@thread(main)
test "a list's rows are as tall as their content, again when it or the list's width changes, and 24 while empty" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const tall = rt.signal<f32>(40);
  const names = rt.signal(Array<String>("a", "b"));
  const content: View = List<String>({
    items: move () => names.get(),
    key: (in name: String): String => copy name,
    row: move (name: @thread(main) () => String): View => {
      if (name() == "b") return Row({ children: Array<View>() });
      return Row({ style: move () => Style({ width: Length.grow(1), height: Length.fixed(tall.get()) }), children: Array<View>() });
    },
  });
  let tree = mount(window, rt, in content, (): void => {});
  const before = log.take();
  const first = window.showRow(1, 0);
  expect(log.takeStarting(Array<String>("row", "frame"))).toEqual("row 2 in 1 for 0\nrow 2 is 40 tall\nframe 3 = 0,0 400x40");
  window.showRow(1, 1);
  expect(log.takeStarting(Array<String>("row"))).toEqual("row 4 in 1 for 1\nrow 4 is 24 tall");
  tall.set(60);
  rt.flush();
  tree.arrange();
  expect(log.takeStarting(Array<String>("row", "frame"))).toEqual("row 2 is 60 tall\nframe 3 = 0,0 400x60");
  window.resizeRow(1, first, 250);
  expect(log.takeStarting(Array<String>("row", "frame"))).toEqual("frame 3 = 0,0 250x60");
}

@thread(main)
test "a row grows and shrinks as a Show in it does, each time" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const names = rt.signal(Array<String>("a"));
  const noted = rt.signal(false);
  const content: View = List<String>({
    items: move () => names.get(),
    key: (in name: String): String => copy name,
    row: move (name: @thread(main) () => String): View => Column({
      children: Array<View>(
        Row({ style: () => Style({ height: Length.fixed(20) }), children: Array<View>() }),
        Show({ when: move () => noted.get(), child: (): View => Row({ style: () => Style({ height: Length.fixed(15) }), children: Array<View>() }) })
      ),
    }),
  });
  let tree = mount(window, rt, in content, (): void => {});
  window.showRow(1, 0);
  log.clear();
  let times: i32 = 0;
  while (times < 4) {
    noted.set(times % 2 == 0);
    rt.flush();
    tree.arrange();
    times = times + 1;
  }
  expect(log.takeStarting(Array<String>("row"))).toEqual("row 2 is 35 tall\nrow 2 is 20 tall\nrow 2 is 35 tall\nrow 2 is 20 tall");
}

@thread(main)
test "a list's onOpen gets the key of the row the user opens, then settles" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const names = rt.signal(Array<String>("a", "b"));
  const content: View = List<String>({
    items: move () => names.get(),
    key: (in name: String): String => copy name,
    row: (name: @thread(main) () => String): View => Text({ value: move () => name() }),
    onOpen: move (in name: String): void => log.add(`opened ${name}`),
  });
  let tree = mount(window, rt, in content, move (): void => log.add("settled"));
  expect(log.takeStarting(Array<String>("list"))).toEqual("list 1 in 0, rows as tall as their content, rows open");
  window.openRow(1, 1);
  window.openRow(1, 2);   // gone since
  expect(log.takeStarting(Array<String>("opened", "settled"))).toEqual("opened b\nsettled");
}

@thread(main)
test "a list with onMove lets its rows drag: a drag runs onMove, then settles, and the rows follow the new order" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const names = rt.signal(Array<String>("a", "b", "c"));
  const content: View = List<String>({
    items: move () => names.get(),
    key: (in name: String): String => copy name,
    row: (name: @thread(main) () => String): View => Text({ value: move () => name() }),
    onMove: move (index: usize, to: usize): void => {
      log.add(`moved ${index} to ${to}`);
      names.set(Array<String>("b", "c", "a"));
    },
  });
  let tree = mount(window, rt, in content, move (): void => {
    log.add("settled");
  });
  expect(log.takeStarting(Array<String>("list", "rows"))).toEqual("list 1 in 0, rows as tall as their content, rows drag\nrows 1: insert 0+3");
  window.moveRow(1, 0, 2);
  rt.flush();
  // The moves apply in order: a, b, c to b, a, c to b, c, a.
  expect(log.takeStarting(Array<String>("moved", "settled", "rows"))).toEqual("moved 0 to 2\nsettled\nrows 1: move 1 to 0, move 2 to 1");
}

@thread(main)
test "a list gives a repeated key's items a row each, and selecting the key selects the first" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const names = rt.signal(Array<String>("x", "y", "x"));
  const selected = rt.signal<Option<String>>(Option.some("x"));
  const content: View = List<String>({
    items: move () => names.get(),
    key: (in name: String): String => copy name,
    row: (name: @thread(main) () => String): View => Text({ value: move () => name() }),
    selection: selected,
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.takeStarting(Array<String>("rows", "selection"))).toEqual("rows 1: insert 0+3\nselection 1 = 0\nselection 1 = 0");
  names.set(Array<String>("y", "x"));
  rt.flush();
  expect(log.takeStarting(Array<String>("rows", "selection"))).toEqual("rows 1: remove 2+1, move 1 to 0\nselection 1 = 1");
}

@thread(main)
function joined(names: Signal<Array<String>>): String {
  const each = names.peek();
  let all = "";
  for (const name of each) {
    all = `${all}${all == "" ? "" : " "}${name}`;
  }
  return all;
}

// A selection's key, or "none".
@thread(main)
function keyOf(selection: Signal<Option<String>>): String {
  const current = selection.peek();
  match (current) {
    some(name) => return name;
    none => return "none";
  }
}

@thread(main)
test "a WebView's onProcessEnded runs and settles when its web process ends" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const stopped = rt.signal(false);
  const marks = stopped;
  const content: View = Column({
    children: Array<View>(
      WebView({ entry: "web/index.html", onProcessEnded: move () => marks.set(true) }),
      Text({ value: move () => stopped.get() ? "The page stopped." : "" })
    ),
  });
  const settles = log;
  let tree = mount(window, rt, in content, move (): void => {
    let lines = settles;
    lines.add("settle");
  });
  log.clear();
  window.endProcess(2);
  expect(log.take()).toEqual("settle");
  rt.flush();
  expect(log.take()).toEqual("text 3 = The page stopped.");
}

@thread(main)
test "a WebView's ref reaches its page while it shows, nothing once it goes, and the new page when it comes back" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const open = rt.signal(true);
  const page = new WebViewRef();
  const given = page;
  const content: View = Column({
    children: Array<View>(
      Show({ when: move () => open.get(), child: move (): View => WebView({ entry: "web/index.html", ref: given }) })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  log.clear();
  page.reload();
  page.goBack();
  page.goForward();
  expect(log.take()).toEqual("page 2 reload\npage 2 back\npage 2 forward");
  open.set(false);
  rt.flush();
  log.clear();
  page.reload();
  expect(log.take()).toEqual("");
  open.set(true);
  rt.flush();
  log.clear();
  page.goBack();
  expect(log.take()).toEqual("page 3 back");
}

@thread(main)
test "a ref's script answers with the page's value, throws what the page threw, and throws with no page" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const page = new WebViewRef();
  const content: View = Column({ children: Array<View>(WebView({ entry: "web/index.html", ref: page })) });
  let tree = mount(window, rt, in content, (): void => {});
  log.clear();
  let answers = new Answers({ lines: Array<String>() });
  const unshown = new WebViewRef();
  const tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => {
    const title = attempt await page.evaluate("\"Notes\"");
    match (title) {
      success(json) => answers.add(`value ${json}`);
      failure(error) => answers.add(`error ${error.message}`);
    }
    const thrown = attempt await page.evaluate("throw ReferenceError: nope");
    match (thrown) {
      success(json) => answers.add(`value ${json}`);
      failure(error) => answers.add(`error ${error.message}`);
    }
    const none = attempt await unshown.evaluate("1");
    match (none) {
      success(json) => answers.add(`value ${json}`);
      failure(error) => answers.add(`error ${error.message}`);
    }
  });
  expect(answers.take()).toEqual("value \"Notes\"\nerror ReferenceError: nope\nerror No page is showing.");
  expect(log.take()).toEqual("script 2: \"Notes\"\nscript 2: throw ReferenceError: nope");
}

@thread(main)
test "a page's finds run one at a time, and a text typed meanwhile takes the place of the one that waits" {
  let log = new Log({ lines: Array<String>() });
  let window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const open = rt.signal(true);
  const page = new WebViewRef();
  const given = page;
  const content: View = Column({
    children: Array<View>(
      Show({ when: move () => open.get(), child: move (): View => WebView({ entry: "web/index.html", ref: given }) })
    ),
  });
  let tree = mount(window, rt, in content, (): void => {});
  log.clear();
  let answers = new Answers({ lines: Array<String>() });
  const tasks = new TaskScope();
  const texts = Array<String>("f", "fo", "fox");
  for (const text of texts) {
    const wanted = copy text;
    tasks.schedule(thread.main, async move (): void => {
      const found = await page.find(copy wanted);
      answers.add(`${wanted} ${found.at} of ${found.count}`);
    });
  }
  tasks.schedule(thread.main, async move (): void => {
    const found = await page.findNext();
    answers.add(`next ${found.at} of ${found.count}`);
  });
  expect(log.take()).toEqual("find 2: f");
  window.answerFind(1, 9);
  expect(log.take()).toEqual("find 2: fox");
  settleTasks();
  expect(answers.take()).toEqual("f 1 of 9");
  window.answerFind(1, 3);
  expect(log.take()).toEqual("next 2: fox");
  settleTasks();
  const both = answers.take();   // in no order
  expect(both.contains("fo 1 of 3") && both.contains("fox 1 of 3")).toEqual(true);
  window.answerFind(2, 3);
  settleTasks();
  expect(answers.take()).toEqual(`${both}\nnext 2 of 3`);
  page.stopFinding();
  expect(log.take()).toEqual("find 2: ");
  // A page that goes has no matches, and the next one starts afresh.
  tasks.schedule(thread.main, async move (): void => {
    const found = await page.find("cat");
    answers.add(`cat ${found.at} of ${found.count}`);
  });
  open.set(false);
  rt.flush();
  settleTasks();
  expect(answers.take()).toEqual(`${both}\nnext 2 of 3\ncat 0 of 0`);
  log.clear();
  open.set(true);
  rt.flush();
  log.clear();
  page.stopFinding();
  expect(log.take()).toEqual("find 3: ");
}

@thread(main)
test "a page prints, saves itself as a PDF or says why not, and is muted by a signal" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const quiet = rt.signal(false);
  const page = new WebViewRef();
  const content: View = Column({ children: Array<View>(WebView({ entry: "web/index.html", ref: page, muted: move () => quiet.get() })) });
  let tree = mount(window, rt, in content, (): void => {});
  log.clear();
  quiet.set(true);
  rt.flush();
  page.print();
  let answers = new Answers({ lines: Array<String>() });
  const unshown = new WebViewRef();
  const tasks = new TaskScope();
  tasks.schedule(thread.main, async move (): void => {
    const saved = attempt await page.savePDF("/tmp/page.pdf");
    answers.add(match (saved) { success => "saved"; failure(error) => copy error.message; });
    const refused = attempt await page.savePDF("/gone/page.pdf");
    answers.add(match (refused) { success => "saved"; failure(error) => copy error.message; });
    const none = attempt await unshown.savePDF("/tmp/page.pdf");
    answers.add(match (none) { success => "saved"; failure(error) => copy error.message; });
  });
  expect(answers.take()).toEqual("saved\nThere's no such folder.\nNo page is showing.");
  expect(log.take()).toEqual("muted 2 = true\npage 2 print\nsave 2: /tmp/page.pdf\nsave 2: /gone/page.pdf");
}

@thread(main)
test "a page's cookies are read, set and deleted, and the browser's rules are kept" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const page = new WebViewRef();
  const content: View = Column({ children: Array<View>(WebView({ entry: "web/index.html", ref: page })) });
  let tree = mount(window, rt, in content, (): void => {});
  log.clear();
  let answers = new Answers({ lines: Array<String>() });
  const unshown = new WebViewRef();
  const tasks = new TaskScope();
  const say: @thread(main) (result: Result<void, CookieError>) => void = move (result: Result<void, CookieError>): void => {
    let all = answers;
    all.add(match (result) { success => "done"; failure(error) => copy error.message; });
  };
  tasks.schedule(thread.main, async move (): void => {
    const site = "https://app.example.com/in";
    say(attempt await page.setCookie(copy site, Cookie({ name: "session", value: "a=1, b", domain: "example.com", httpOnly: true, maxAge: Option.some(60) })));
    say(attempt await page.setCookie(copy site, Cookie({ name: "theme", value: "dark" })));
    say(attempt await page.deleteCookie(copy site, "theme"));
    const all = attempt await page.cookies(copy site);
    match (all) {
      success(found) => {
        for (const one of found) {
          answers.add(`${one.name}=${one.value} ${one.domain} ${one.httpOnly}`);
        }
      }
      failure(error) => answers.add(copy error.message);
    }
    say(attempt await page.setCookie(copy site, Cookie({ name: "a b", value: "" })));
    say(attempt await page.setCookie(copy site, Cookie({ name: "a", value: "x; Domain=evil.com" })));
    say(attempt await page.setCookie(copy site, Cookie({ name: "a", value: "", path: "in" })));
    say(attempt await page.setCookie(copy site, Cookie({ name: "a", value: "", domain: "ample.com" })));
    say(attempt await page.setCookie("http://example.com", Cookie({ name: "a", value: "", secure: true })));
    say(attempt await page.setCookie(copy site, Cookie({ name: "a", value: "", sameSite: SameSite.none })));
    say(attempt await page.deleteCookie("example.com", "a"));
    say(attempt await page.deleteCookie("https://gone.test", "a"));
    say(attempt await unshown.deleteCookie(copy site, "a"));
  });
  settleTasks();
  page.openDevTools();
  unshown.openDevTools();
  expect(answers.take()).toEqual("done\ndone\ndone\nsession=a=1, b example.com true\n\"a b\" can't be a cookie's name: it takes letters, digits and signs, but no space, comma, ; or =.\nThe value of the cookie a has a ; or a line break, which cookies can't.\n\"in\" can't be the path of the cookie a: it starts with / and has no ;.\nhttps://app.example.com/in can't set the cookie a for ample.com.\nThe cookie a is secure, which needs an https address.\nThe cookie a has SameSite.none, which needs secure: true.\n\"example.com\" isn't a web site's address, as https://example.com is.\nThere's no store.\nNo page is showing.");
  expect(log.take()).toEqual("set cookie 2: https://app.example.com/in session=a=1, b\nset cookie 2: https://app.example.com/in theme=dark\ndelete cookie 2: https://app.example.com/in theme\ncookies 2: https://app.example.com/in\ndelete cookie 2: https://gone.test a\ndev tools 2");
}

// Lets the tasks that wait for an answer go on.
@thread(main)
function settleTasks(): void {
  Foundation.NSRunLoop.currentRunLoop.runUntilDate(Foundation.NSDate.dateWithTimeIntervalSinceNow(0.05));
}

// What each script call answered, in order.
@thread(main)
class Answers {
  lines: Array<String>;

  function add(inout this, line: String): void {
    this.lines.push(line);
  }

  function take(): String {
    let text = "";
    for (const line of this.lines) {
      if (text.byteLength > 0) text = `${text}\n`;
      text = `${text}${line}`;
    }
    return text;
  }
}

test "a page's script answer is its JSON after =, or what it threw after !" {
  expect(answerText(scriptAnswer("=42"))).toEqual("returned 42");
  expect(answerText(scriptAnswer("=null"))).toEqual("returned null");
  expect(answerText(scriptAnswer("!TypeError: x is undefined"))).toEqual("failed TypeError: x is undefined");
  expect(answerText(scriptAnswer(""))).toEqual("failed The page gave no answer.");
}

function answerText(answer: ScriptAnswer): String {
  return match (answer) {
    returned(json) => `returned ${json}`;
    failed(message) => `failed ${message}`;
  };
}
