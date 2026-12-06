// Mounting a window's views through a RecordingWindow: what core code asks
// of the platform, with no AppKit.
import { expect } from "std/test";
import { thread } from "std/thread";
import { Length, Style } from "layout";
import { Runtime, RuntimeOptions } from "signals";
import { MenuItem } from "../src/menu.zs";
import { View, WindowTree } from "../src/mount.zs";
import { Button, Column, Row, Sidebar, Spacer, Split, Text, TextField } from "../src/view.zs";
import { Log, RecordingWindow } from "./recording.zs";

// What mounting `content` asks of a new window.
function adds(in content: View): String on thread.main {
  let log = new Log({ lines: Array<String>() });
  let tree = WindowTree.create(new RecordingWindow(log, 400, 300), (): void => {}, (): void => {});
  tree.mountContent(in content);
  return log.take();
}

// Mounts `content` as App.open does, without showing it, and lays it out.
function mount(window: RecordingWindow, rt: Runtime, in content: View, settle: () => void on thread.main): WindowTree on thread.main {
  let tree = WindowTree.create(window, settle, (): void => {});
  tree.mountContent(in content);
  tree.listen((closing: WindowTree): void => {});
  tree.start(rt);
  rt.flush();
  tree.update();
  tree.arrange();
  return tree;
}

test "views are made in order, each in its parent; a spacer makes none" on thread.main {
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

test "props reach their views when the effects run, and again when a signal changes" on thread.main {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const name = rt.signal("Ada");
  const ready = rt.signal(false);
  const shown = name;
  const content: View = Column({
    children: Array<View>(
      Text({ value: move () => shown.get() }),
      Button({ title: () => "Go", onPress: (): void => {}, enabled: move () => ready.get() })
    ),
  });
  let tree = WindowTree.create(window, (): void => {}, (): void => {});
  tree.mountContent(in content);
  log.clear();
  tree.start(rt);
  rt.flush();
  tree.update();
  expect(log.take()).toEqual("text 2 = Ada\ntext 3 = Go\nenabled 3 = false");
  name.set("Grace");
  rt.flush();
  tree.update();
  expect(log.take()).toEqual("text 2 = Grace");
}

test "a pass sets only the frames that changed" on thread.main {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const content: View = Column({
    children: Array<View>(Text({ value: () => "Hello", style: Style({ width: Length.fixed(120), height: Length.fixed(20) }) })),
  });
  let tree = mount(window, rt, in content, (): void => {});
  expect(log.take()).toEqual("container 1 in 0\ntext 2 in 1\ntext 2 = Hello\nframe 1 = 0,0 400x300\nframe 2 = 0,0 120x20");
  tree.arrange();
  expect(log.take()).toEqual("");
  window.resize(500, 300);
  expect(log.take()).toEqual("frame 1 = 0,0 500x300");
}

test "a press runs onPress, then settles" on thread.main {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const presses = log;
  const settles = log;
  const content: View = Button({
    title: () => "Go",
    onPress: move (): void => {
      let into = presses;
      into.add("pressed");
    },
  });
  let tree = mount(window, rt, in content, move (): void => {
    let into = settles;
    into.add("settled");
  });
  log.clear();
  window.press(1);
  expect(log.take()).toEqual("pressed\nsettled");
}

test "a field's edits set its signal and settle; setting the signal shows in the field" on thread.main {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const draft = rt.signal("draft");
  const submits = log;
  const settles = log;
  const content: View = TextField({
    value: draft,
    onSubmit: move (): void => {
      let into = submits;
      into.add("submitted");
    },
  });
  let tree = mount(window, rt, in content, move (): void => {
    let into = settles;
    into.add("settled");
  });
  log.clear();
  window.edit(1, "hi");
  rt.flush();
  expect(draft.get()).toEqual("hi");
  tree.update();
  window.submit(1);
  expect(log.take()).toEqual("settled\nfield 1 = hi\nsubmitted\nsettled");
  draft.set("bye");
  rt.flush();
  tree.update();
  expect(log.take()).toEqual("field 1 = bye");
}

test "a split's leading sidebar starts at its fixed width, else 200; other panes start at 0" on thread.main {
  const plain: View = Split({ panes: Array<View>(Sidebar(), Column()) });
  const plainAdds = adds(in plain);
  expect(plainAdds).toEqual("split 1 in 0, holds first\npane 2 in 1, 200 wide\nsidebar 3 in 2\npane 4 in 1, 0 wide\ncontainer 5 in 4");
  const fixed: View = Split({ panes: Array<View>(Sidebar({ style: Style({ width: Length.fixed(240) }) }), Column()) });
  const fixedAdds = adds(in fixed);
  expect(fixedAdds).toEqual("split 1 in 0, holds first\npane 2 in 1, 240 wide\nsidebar 3 in 2\npane 4 in 1, 0 wide\ncontainer 5 in 4");
  const none: View = Split({ panes: Array<View>(Column(), Column()) });
  const noneAdds = adds(in none);
  expect(noneAdds).toEqual("split 1 in 0\npane 2 in 1, 0 wide\ncontainer 3 in 2\npane 4 in 1, 0 wide\ncontainer 5 in 4");
}
