// The keys a window's views ask to hear before the control with the keyboard
// does. AppKit's monitor gives the app each one first, also those of the
// window's sheets and popovers; a window's own sendEvent: would hold the window
// while whatever the event does runs.
import objc from "std/objc";
import { thread } from "std/thread";
import Carbon from "Carbon/Carbon.h";
import WebKit from "WebKit/WebKit.h";
import { KeyPress } from "../host.zs";
import { Key, keyOf } from "../menu.zs";
import { keyCode } from "./hotkey.zs";
import { ShortcutMenu, keyPoint, shortcutRan } from "./menu.zs";

@thread(main)
export class KeyHandler {
  view: usize;             // its ViewId's index
  native: WebKit.NSView;
  pressed: @thread(main) (in press: KeyPress) => boolean;
}

@thread(main)
export class KeyHandlers {
  window: WebKit.NSWindow;
  shortcuts: Option<Weak<ShortcutMenu>>;   // the window's, which come first
  handlers: Array<KeyHandler>;
  monitor: objc.Object | null;             // from the first handler until stop

  function add(inout this, handler: KeyHandler): void {
    this.handlers.push(handler);
    if (this.monitor != null) return;
    const link = weak this;
    this.monitor = WebKit.NSEvent.addLocalMonitorForEventsMatchingMask(WebKit.NSEventMaskKeyDown, move (event: WebKit.NSEvent): WebKit.NSEvent | null => {
      if (keyUsed(in link, event)) return null;
      return event;
    });
  }

  function stop(inout this): void {
    this.handlers = Array<KeyHandler>();
    const monitor = this.monitor;
    if (monitor != null) WebKit.NSEvent.removeMonitor(monitor);
    this.monitor = null;
  }
}

@thread(main)
function keyUsed(in link: Weak<KeyHandlers>, event: WebKit.NSEvent): boolean {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(keys) => {
      const window = event.window;
      if (window == null) return false;
      const heard = around(copy keys.handlers, window);
      if (heard.length == 0) return false;
      // AppKit asks these about keys such as Command's, but only after this,
      // and about the rest only once no view took one.
      if (window == keys.window && shortcutRan(copy keys.shortcuts, event)) return true;
      const press = pressOf(event);
      for (const handler of heard) {
        const run = handler.pressed;
        if (run(in press)) return true;
      }
      return false;
    }
    failure(error) => return false;
  }
}

// The handlers of the view with the keyboard and of those around it, from the
// inside out. None in a page, or while an input method has text underway.
@thread(main)
function around(handlers: Array<KeyHandler>, window: WebKit.NSWindow): Array<KeyHandler> {
  let heard = Array<KeyHandler>();
  const focus = window.firstResponder;
  if (focus == null) return heard;
  if (focus instanceof WebKit.WKWebView) return heard;
  if (focus instanceof WebKit.NSTextView) {
    if (focus.hasMarkedText()) return heard;
  }
  if (!(focus instanceof WebKit.NSView)) return heard;
  let at: WebKit.NSView = focus;
  while (true) {
    for (const handler of handlers) {
      if (handler.native == at) heard.push(handler);
    }
    const outer = at.superview;
    if (outer == null) return heard;
    at = outer;
  }
  return heard;
}

@thread(main)
function pressOf(event: WebKit.NSEvent): KeyPress {
  const flags = event.modifierFlags;
  const command = (flags & WebKit.NSEventModifierFlagCommand) != 0;
  const control = (flags & WebKit.NSEventModifierFlagControl) != 0;
  const typed = event.characters;
  let text = "";
  if (!command && !control && typed != null && prints(firstUnit(typed))) {
    const own: String = typed;
    text = own;
  }
  return KeyPress({
    key: keyIn(event),
    text: text,
    command: command,
    shift: (flags & WebKit.NSEventModifierFlagShift) != 0,
    option: (flags & WebKit.NSEventModifierFlagOption) != 0,
    control: control,
    repeated: event.ARepeat,
  });
}

// By the character on it without modifiers, wherever the keyboard has it. For
// one Key has no name for, by its place where that is a letter's or a digit's:
// a Cyrillic keyboard's letters, a French one's row of digits.
@thread(main)
function keyIn(event: WebKit.NSEvent): Key {
  const code = i32(event.keyCode);
  if (code == Carbon.kVK_ANSI_KeypadEnter) return Key.enter;
  const plain = firstUnit(event.charactersByApplyingModifiers(0));
  if (plain >= 32 && plain < 127) {
    const named = keyOf(plain, (key: Key): i32 => i32(keyPoint(key)));
    if (named != Key.other) return named;
  }
  const placed = keyOf(code, (key: Key): i32 => keyCode(key));
  if (plain < 32 || plain == 127) return placed;
  const sign = i32(keyPoint(placed));
  return (sign >= 97 && sign <= 122) || (sign >= 48 && sign <= 57) ? placed : Key.other;
}

// The first UTF-16 unit; 0 for none.
@thread(main)
function firstUnit(text: WebKit.NSString | null): i32 {
  if (text == null || text.length == 0) return 0;
  return i32(text.characterAtIndex(0));
}

// Whether it's text: AppKit gives Return, arrows and the like as characters too.
function prints(unit: i32): boolean {
  return unit >= 32 && unit != 127 && (unit < 0xF700 || unit > 0xF8FF);
}
