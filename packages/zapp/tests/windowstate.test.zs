// The window's state and its state signals, through a RecordingWindow. The
// window starts not full screen, minimized, zoomed, or key.
import { expect } from "std/test";
import { thread } from "std/thread";
import { Runtime, RuntimeOptions } from "signals";
import { WindowState } from "../src/host.zs";
import { WindowTree } from "../src/mount.zs";
import { Log, RecordingWindow } from "./recording.zs";

class Settles {
  count: i32;

  function add(inout this): void {
    this.count = this.count + 1;
  }
}

test "a state change sets each signal that differs from the window, then settles once" on thread.main {
  const rt = new Runtime(RuntimeOptions());
  const fullscreen = rt.signal(true);
  const minimized = rt.signal(true);
  const focused = rt.signal(false);
  const settles = new Settles({ count: 0 });
  const window = new RecordingWindow(new Log({ lines: Array<String>() }), 200, 100);
  let tree = WindowTree.create(window, move (): void => settles.add(), (): void => {});
  tree.bindState(Option.some(fullscreen), Option.some(minimized), Option.none, Option.some(focused));
  tree.stateChanged();
  rt.flush();
  expect(fullscreen.get()).toEqual(false);
  expect(minimized.get()).toEqual(false);
  expect(focused.get()).toEqual(false);
  expect(settles.count).toEqual(1);
  tree.stateChanged();
  rt.flush();
  expect(settles.count).toEqual(1);
}

test "setting a state signal moves the window when it differs, and the window's own change doesn't echo back" on thread.main {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 200, 100);
  const rt = new Runtime(RuntimeOptions());
  const fullscreen = rt.signal(false);
  const zoomed = rt.signal(false);
  let tree = WindowTree.create(window, (): void => {}, (): void => {});
  tree.bindState(Option.some(fullscreen), Option.none, Option.some(zoomed), Option.none);
  tree.listen((closing: WindowTree): void => {});
  tree.start(rt);
  rt.flush();
  tree.update();
  expect(log.take()).toEqual("");
  fullscreen.set(true);
  rt.flush();
  tree.update();
  expect(log.take()).toEqual("fullscreen true");
  window.change(WindowState({ fullscreen: false, minimized: false, zoomed: false, focused: false }));
  rt.flush();
  tree.update();
  expect(fullscreen.get()).toEqual(false);
  expect(log.take()).toEqual("");
}
