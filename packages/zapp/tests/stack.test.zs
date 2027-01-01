// A NavigationStack: which screens its path asks the platform for, and what the
// macOS window shows of them. Windows are built but never ordered front.
import { expect } from "std/test";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { Runtime, RuntimeOptions } from "signals";
import { Frame, Insets } from "layout";
import { ToolbarGroup, ToolbarKind, ToolbarSlot, ViewId } from "../src/host.zs";
import { MacWindow } from "../src/macos/views.zs";
import { View, WindowTree } from "../src/mount.zs";
import { Sidebar } from "../src/panes.zs";
import { NavigationPath, NavigationScreen, NavigationStack, OpenPlace } from "../src/stack.zs";
import { Show, Spacer, Text, TextField } from "../src/view.zs";
import { Window } from "../src/window.zs";
import { specOf } from "../src/zapp.zs";
import { Log, RecordingWindow } from "./recording.zs";

enum Place {
  folder String,
  note u32,
}

@thread(main)
function screenFor(in place: Place): NavigationScreen {
  match (in place) {
    folder(name) => {
      const title = copy name;
      return NavigationScreen({ title: move () => copy title, padding: () => Insets.all(12), children: Array<View>(Text({ value: () => "notes" })) });
    }
    note(id) => return NavigationScreen({ title: move () => `Note ${id}` });
  }
}

@thread(main)
function stackOf(path: NavigationPath<Place>): View {
  return NavigationStack<Place>({
    path: path,
    root: NavigationScreen({ title: () => "Folders", children: Array<View>(Text({ value: () => "root" })) }),
    screen: (in place) => screenFor(in place),
  });
}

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
test "a push opens a screen over the last, going back closes it, and the ones below stay" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const path = new NavigationPath<Place>(rt.signal(Array<OpenPlace<Place>>()));
  const content = stackOf(path);
  let tree = started(window, log, rt, in content);
  expect(log.take()).toEqual("stack 1 in 0\nscreen 2 in 1\ncontainer 3 in 2\ntext 4 in 3\nscreen title 2 = Folders\ntext 4 = root\nscreens of 1 = 2");
  path.push(Place.folder("Inbox"));
  rt.flush();
  expect(log.take()).toEqual("screen 5 in 1\ncontainer 6 in 5\ntext 7 in 6\nscreens of 1 = 2 5\nscreen title 5 = Inbox\ntext 7 = notes");
  // The screen fills the stack, its padding around what it holds.
  tree.arrange();
  const watched = Array<String>("frame 6 ", "frame 7 ");
  expect(log.takeStarting(in watched)).toEqual("frame 6 = 0,0 400x300\nframe 7 = 12,12 100x20");
  path.push(Place.note(1));
  rt.flush();
  expect(log.take()).toEqual("screen 8 in 1\ncontainer 9 in 8\nscreens of 1 = 2 5 8\nscreen title 8 = Note 1");
  // The user goes back one screen. The path follows; the folder isn't rebuilt.
  window.choose(1, 1);
  rt.flush();
  expect(path.depth()).toEqual(usize(1));
  expect(log.take()).toEqual("settled\nscreens of 1 = 2 5\nremove 8 9");
  path.popTo(0);
  rt.flush();
  expect(log.take()).toEqual("screens of 1 = 2\nremove 5 6 7");
  // Nothing to close.
  path.pop();
  rt.flush();
  expect(path.depth()).toEqual(usize(0));
}

@thread(main)
test "pushes and pops in one handler add up, and the same place can be open twice" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const path = new NavigationPath<Place>(rt.signal(Array<OpenPlace<Place>>()));
  const content = stackOf(path);
  const tree = started(window, log, rt, in content);
  log.clear();
  path.push(Place.note(7));
  path.push(Place.note(7));
  rt.flush();
  expect(path.depth()).toEqual(usize(2));
  expect(log.take()).toEqual("screen 5 in 1\ncontainer 6 in 5\nscreen 7 in 1\ncontainer 8 in 7\nscreens of 1 = 2 5 7\nscreen title 5 = Note 7\nscreen title 7 = Note 7");
  // One closed and one opened in its place is a new screen.
  path.pop();
  path.push(Place.note(7));
  rt.flush();
  expect(log.take()).toEqual("screen 9 in 1\ncontainer 10 in 9\nscreens of 1 = 2 5 9\nremove 7 8\nscreen title 9 = Note 7");
  path.pop();
  path.pop();
  rt.flush();
  expect(log.take()).toEqual("screens of 1 = 2\nremove 9 10\nremove 5 6");
}

@thread(main)
test "a link into the app opens its places in one step, before the first ones show" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const path = new NavigationPath<Place>(rt.signal(Array<OpenPlace<Place>>()));
  path.push(Place.note(9));
  path.set(Array<Place>(Place.folder("Drafts"), Place.note(3)));
  const content = stackOf(path);
  const tree = started(window, log, rt, in content);
  const watched = Array<String>("screens", "screen title");
  expect(log.takeStarting(in watched)).toEqual("screen title 2 = Folders\nscreens of 1 = 2 5 8\nscreen title 5 = Drafts\nscreen title 8 = Note 3");
}

@thread(main)
test "a closed screen's effects stop, and a stack that goes takes its screens" {
  let log = new Log({ lines: Array<String>() });
  const window = new RecordingWindow(log, 400, 300);
  const rt = new Runtime(RuntimeOptions());
  const shown = rt.signal(true);
  const count = rt.signal(1);
  const path = new NavigationPath<Place>(rt.signal(Array<OpenPlace<Place>>()));
  const content: View = Show({
    when: move () => shown.get(),
    child: move (): View => NavigationStack<Place>({
      path: path,
      root: NavigationScreen({ title: () => "Folders" }),
      screen: move (in place) => NavigationScreen({ title: move () => `${count.get()} notes` }),
    }),
  });
  const tree = started(window, log, rt, in content);
  path.push(Place.note(1));
  rt.flush();
  log.clear();
  count.set(2);
  rt.flush();
  expect(log.take()).toEqual("screen title 4 = 2 notes");
  path.pop();
  rt.flush();
  log.clear();
  count.set(3);
  rt.flush();
  expect(log.take()).toEqual("");
  path.push(Place.note(1));
  rt.flush();
  log.clear();
  shown.set(false);
  rt.flush();
  expect(log.take()).toEqual("remove 6 7\nremove 1 2 3");
}

// The identifiers in the window's toolbar, in order.
@thread(main)
function toolbarOf(native: WebKit.NSWindow): String {
  const toolbar = native.toolbar;
  if (toolbar == null) return "none";
  let names = "";
  let index: usize = 0;
  while (index < toolbar.items.count) {
    const item = toolbar.items.objectAtIndex(index);
    if (item instanceof WebKit.NSToolbarItem) {
      const name: String = item.itemIdentifier;
      names = names == "" ? name : `${names}, ${name}`;
    }
    index = index + 1;
  }
  return names;
}

// Whether the toolbar's Back button, its first item here, is enabled.
@thread(main)
function backEnabled(native: WebKit.NSWindow): boolean {
  const toolbar = native.toolbar;
  if (toolbar == null) return false;
  const item = toolbar.items.objectAtIndex(0);
  if (item instanceof WebKit.NSToolbarItem) return item.enabled;
  return false;
}

// Runs what waits for the current event to end.
@thread(main)
function runQueued(): void {
  const last = new Popped({ depths: "" });
  WebKit.NSOperationQueue.mainQueue.addOperationWithBlock(move (): void => {
    last.depths = "run";
  });
  const start = WebKit.NSDate.date();
  while (last.depths == "" && start.timeIntervalSinceNow > -5) {
    WebKit.NSRunLoop.currentRunLoop.runUntilDate(WebKit.NSDate.dateWithTimeIntervalSinceNow(0.01));
  }
}

// ⌘[, as AppKit asks the window about a key equivalent.
@thread(main)
function commandBracket(native: WebKit.NSWindow): boolean {
  const event = WebKit.NSEvent.keyEventWithType(WebKit.NSEventTypeKeyDown, location: WebKit.NSMakePoint(0, 0),
    modifierFlags: WebKit.NSEventModifierFlagCommand, timestamp: 0, windowNumber: native.windowNumber,
    context: null, characters: "[", charactersIgnoringModifiers: "[", isARepeat: false, keyCode: 33);
  if (event == null) return false;
  return native.performKeyEquivalent(event);
}

class Popped {
  depths: String;
}

@thread(main)
test "the macOS window shows the last screen, its title, and a Back button and Command-[ that work once there's a screen to go back to" {
  const options = Window({ title: () => "", width: 600, height: 400, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  window.setTitle("Notes");
  const popped = new Popped({ depths: "" });
  const stack = window.addStack(window.content(), move (depth: usize): void => {
    popped.depths = `${popped.depths}${depth} `;
  });
  const slots = Array<ToolbarSlot>(ToolbarSlot({ group: ToolbarGroup.content, kind: ToolbarKind.button }));
  window.setToolbar(in slots, (index: usize): void => {}, (index: usize, in text: String): void => {}, (index: usize): void => {});
  expect(toolbarOf(native)).toEqual("zapp.back, zapp.item.0");
  const root = window.addStackScreen(stack, (): void => {});
  window.setStackTitle(root, "Folders");
  const first = Array<ViewId>(root);
  window.setStackScreens(stack, in first);
  let title: String = native.title;
  expect(title).toEqual("Folders");
  expect(backEnabled(native)).toEqual(false);
  expect(commandBracket(native)).toEqual(false);

  const field = window.addTextField(root, false, (in text: String): void => {}, Option.none);
  window.setFocus(field, true);
  const note = window.addStackScreen(stack, (): void => {});
  const both = Array<ViewId>(root, note);
  window.setStackScreens(stack, in both);
  // A title set once the screen shows, and one set below it, which doesn't.
  window.setStackTitle(note, "Note 1");
  window.setStackTitle(root, "2 Folders");
  title = native.title;
  expect(title).toEqual("Note 1");
  expect(backEnabled(native)).toEqual(true);
  expect(commandBracket(native)).toEqual(true);
  runQueued();
  expect(popped.depths).toEqual("0 ");

  window.setStackScreens(stack, in first);
  const closed = window.removeView(note);
  expect(closed.length).toEqual(usize(1));
  title = native.title;
  expect(title).toEqual("2 Folders");
  expect(backEnabled(native)).toEqual(false);
  // Without the stack, the window's own title is back.
  const gone = window.removeView(stack);
  expect(gone.length).toEqual(usize(3));
  title = native.title;
  expect(title).toEqual("Notes");
}

@thread(main)
test "a stack added to a window that has a toolbar puts Back over the content, after the sidebar's items" {
  const options = Window({ title: () => "", width: 700, height: 400, sidebar: Sidebar(), content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  const slots = Array<ToolbarSlot>(
    ToolbarSlot({ group: ToolbarGroup.sidebar, kind: ToolbarKind.toggleSidebar }),
    ToolbarSlot({ group: ToolbarGroup.content, kind: ToolbarKind.button })
  );
  window.setToolbar(in slots, (index: usize): void => {}, (index: usize, in text: String): void => {}, (index: usize): void => {});
  window.addStack(window.content(), (depth: usize): void => {});
  expect(toolbarOf(native)).toEqual("NSToolbarToggleSidebarItem, NSToolbarSidebarTrackingSeparatorItemIdentifier, zapp.back, zapp.item.1");
}

// A view outside its parent's bounds still draws, but gets no clicks.
@thread(main)
test "the macOS window keeps the shown screen at its stack's size, one shown before the window's first layout too" {
  const options = Window({ title: () => "", width: 600, height: 400, content: Spacer() });
  let window = new MacWindow(specOf(in options));
  const stack = window.addStack(window.content(), (depth: usize): void => {});
  const resizes = new Popped({ depths: "" });
  const root = window.addStackScreen(stack, move (): void => {
    resizes.depths = `${resizes.depths}resized `;
  });
  const button = window.addButton(root, (): void => {});
  const first = Array<ViewId>(root);
  window.setStackScreens(stack, in first);
  window.setFrame(stack, Frame({ x: 0, y: 0, width: 600, height: 400 }));
  window.setFrame(button, Frame({ x: 100, y: 100, width: 80, height: 24 }));
  expect(window.size(root).width).toEqual(f32(600));
  expect(window.size(root).height).toEqual(f32(400));
  expect(resizes.depths).toEqual("resized ");
  // Where a click on the button goes; hitTest takes a point in the superview.
  const native = WebKit.NSApplication.sharedApplication.windowWithWindowNumber(window.number());
  expect(native != null).toEqual(true);
  if (native == null) return;
  const content = native.contentView;
  expect(content != null).toEqual(true);
  if (content == null) return;
  const above = content.superview;
  expect(above != null).toEqual(true);
  if (above == null) return;
  const hit = content.hitTest(above.convertPoint(WebKit.NSMakePoint(140, 112), fromView: content));
  expect(hit != null).toEqual(true);
  if (hit == null) return;
  expect(hit instanceof WebKit.NSButton).toEqual(true);
  window.setFrame(stack, Frame({ x: 0, y: 0, width: 500, height: 300 }));
  expect(window.size(root).width).toEqual(f32(500));
  expect(window.size(root).height).toEqual(f32(300));

  // One covered while the stack is resized gets its size once it's back.
  const note = window.addStackScreen(stack, (): void => {});
  const both = Array<ViewId>(root, note);
  window.setStackScreens(stack, in both);
  window.setFrame(stack, Frame({ x: 0, y: 0, width: 700, height: 450 }));
  expect(window.size(note).width).toEqual(f32(700));
  window.setStackScreens(stack, in first);
  expect(window.size(root).width).toEqual(f32(700));
  expect(window.size(root).height).toEqual(f32(450));
}
