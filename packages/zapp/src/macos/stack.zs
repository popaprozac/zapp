// A stack's AppKit parts: the container that shows its top screen, and the
// Back button and ⌘[ its window gives it.

import objc from "std/objc";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { Key, Shortcut } from "../menu.zs";
import { ShortcutMenu, shortcutMenu } from "./menu.zs";

// What a window keeps of a stack.
@thread(main)
export class NativeStack {
  view: WebKit.NSView;
  depth: usize;   // how many screens are over the first
  top: usize;     // the shown screen's ViewId index; 0 before the first
  shown: WebKit.NSView | null;
  popped: @thread(main) (depth: usize) => void;

  // Puts `screen` in the container in place of the one there. A covered
  // screen isn't in the window, so it isn't laid out as the window resizes.
  function show(inout this, screen: WebKit.NSView, id: usize, depth: usize): void {
    this.depth = depth;
    if (this.top == id) return;
    this.top = id;
    const covered = this.shown;
    this.shown = screen;
    if (covered != null) covered.removeFromSuperview();
    screen.frame = this.view.bounds;
    screen.autoresizingMask = WebKit.NSViewWidthSizable | WebKit.NSViewHeightSizable;
    this.view.addSubview(screen);
  }

  // One screen back; false at the first.
  function back(): Option<@thread(main) () => void> {
    if (this.depth == 0) return Option.none;
    const run = this.popped;
    const depth = this.depth - 1;
    return Option.some(move (): void => run(depth));
  }
}

// A window's way back through its stack.
@thread(main)
export class BackControls {
  item: WebKit.NSToolbarItem;
  connection: objc.Connection;
  key: ShortcutMenu;   // ⌘[; the window holds it weakly
}

export const backIdentifier: String = "zapp.back";

// `back` goes back, and says whether there was a screen to go back to.
@thread(main)
export function makeBackControls(back: @thread(main) () => Option<@thread(main) () => void>): BackControls {
  const item = WebKit.NSToolbarItem.alloc().initWithItemIdentifier(backIdentifier);
  item.navigational = true;   // before the title, at the content's edge
  item.bordered = true;
  item.autovalidates = false;
  item.enabled = false;
  item.label = "Back";
  item.paletteLabel = "Back";
  item.toolTip = "Back";
  item.image = WebKit.NSImage.imageWithSystemSymbolName("chevron.backward", accessibilityDescription: "Back");
  const presses = back;
  const connection = objc.connect(item, move (): void => {
    match (presses()) {
      some(run) => run();
      none => {}
    }
  });
  const key = shortcutMenu(Array<Shortcut>(Shortcut({ key: Key.bracketLeft })), move (index: usize): Option<@thread(main) () => void> => back());
  return new BackControls({ item: item, connection: connection, key: key });
}
