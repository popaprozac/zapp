// A sheet's AppKit parts: the window AppKit slides down over its parent, and
// Esc, which AppKit leaves to the app.

import objc from "std/objc";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { FocusReport, focusMoved } from "./focus.zs";
import { putOff } from "./page.zs";

// What a window keeps of a sheet.
@thread(main)
export class NativeSheet {
  sheet: SheetWindow;
  parent: WebKit.NSWindow;   // the window or the sheet it slides over
  cancel: Cancel;            // the sheet holds it weakly
  sized: boolean;            // given its content's size
  presented: boolean;

  // Slides it down once it has a size and its parent shows: a parent off
  // screen has nowhere to show it.
  function present(inout this): void {
    const parent = this.parent;
    if (!this.sized || this.presented || !parent.visible) return;
    parent.beginSheet(this.sheet, completionHandler: move (code: i64): void => {});
    this.presented = true;
  }

  function setSize(inout this, size: WebKit.NSSize): void {
    const sheet = this.sheet;
    sheet.setContentSize(size);
    this.sized = true;
    this.present();
  }

  function close(inout this): void {
    if (this.presented) {
      const parent = this.parent;
      parent.endSheet(this.sheet);
    }
    this.presented = false;
  }
}

@thread(main)
class Cancel {
  run: @thread(main) () => void;
}

// Esc goes up the responder chain as cancelOperation:, which ends here.
@thread(main)
class SheetWindow extends WebKit.NSWindow {
  private cancelled: Option<Weak<Cancel>>;
  private focus: Option<Weak<FocusReport>>;

  constructor(rect: WebKit.NSRect) {
    super.initWithContentRect(
      rect,
      styleMask: WebKit.NSWindowStyleMaskTitled,
      backing: WebKit.NSBackingStoreBuffered,
      defer: false
    );
    this.cancelled = Option.none;
    this.focus = Option.none;
    this.autorecalculatesKeyViewLoop = true;
  }

  function listen(inout this, cancelled: Cancel, focus: FocusReport): void {
    this.cancelled = Option.some(weak cancelled);
    this.focus = Option.some(weak focus);
  }

  // Focus in a sheet reports as the window's. Shared, as the window's: Esc
  // ends the sheet inside cancelOperation, and its views going call this.
  override function makeFirstResponder(in responder: WebKit.NSResponder | null): boolean as "makeFirstResponder:" {
    if (putOff(in responder)) return false;
    const made = super.makeFirstResponder(responder);
    focusMoved(copy this.focus, responder);
    return made;
  }

  override function cancelOperation(in sender: objc.Object | null): void as "cancelOperation:" {
    match (in this.cancelled) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(cancel) => {
            const run = cancel.run;
            run();
          }
          failure(error) => {}
        }
      }
      none => {}
    }
  }
}

@thread(main)
export function makeSheet(content: WebKit.NSView, parent: WebKit.NSWindow, cancelled: @thread(main) () => void, focus: FocusReport): NativeSheet {
  let sheet = new SheetWindow(WebKit.NSMakeRect(0, 0, 0, 0));
  sheet.releasedWhenClosed = false;
  sheet.contentView = content;
  const cancel = new Cancel({ run: cancelled });
  sheet.listen(cancel, focus);
  return new NativeSheet({ sheet: sheet, parent: parent, cancel: cancel, sized: false, presented: false });
}
