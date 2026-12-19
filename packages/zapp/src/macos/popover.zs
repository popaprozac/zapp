// A popover's AppKit parts: the NSPopover around its content's view, and the
// delegate that tells core code the user closed it.

import objc from "std/objc";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { PopoverEdge } from "../host.zs";

// What a window keeps of a popover. AppKit holds the delegate weakly.
@thread(main)
export class NativePopover {
  popover: WebKit.NSPopover;
  anchor: WebKit.NSView;
  edge: PopoverEdge;
  events: PopoverEvents;
  delegate: objc.Adapter<WebKit.NSPopoverDelegate>;
  sized: boolean;   // given its content's size

  // Opens it against its anchor once it has a size and the anchor's window
  // shows: AppKit shows nothing for a window off screen.
  function present(): void {
    const popover = this.popover;
    if (!this.sized || popover.shown) return;
    const anchor = this.anchor;
    const window = anchor.window;
    if (window == null || !window.visible) return;
    popover.showRelativeToRect(anchor.bounds, ofView: anchor, preferredEdge: nsEdge(this.edge, anchor));
  }

  function setSize(inout this, size: WebKit.NSSize): void {
    const popover = this.popover;
    popover.contentSize = size;
    this.sized = true;
    this.present();
  }

  // Closes it without telling core code, which asked for it.
  function close(): void {
    let events = this.events;
    events.quiet = true;
    const popover = this.popover;
    popover.close();
  }
}

@thread(main)
class PopoverEvents implements WebKit.NSPopoverDelegate {
  closed: @thread(main) () => void;
  quiet: boolean;   // Zapp closed it

  function didClose(in notification: WebKit.NSNotification): void as "popoverDidClose:" {
    if (this.quiet) return;
    const run = this.closed;
    run();
  }
}

// Transient, as AppKit's popovers usually are: a click outside it or Esc
// closes it.
@thread(main)
export function makePopover(content: WebKit.NSView, anchor: WebKit.NSView, edge: PopoverEdge, closed: @thread(main) () => void): NativePopover {
  const controller = WebKit.NSViewController.alloc().init();
  controller.view = content;
  const popover = WebKit.NSPopover.alloc().init();
  popover.contentViewController = controller;
  popover.behavior = WebKit.NSPopoverBehaviorTransient;
  const events = new PopoverEvents({ closed: closed, quiet: false });
  const delegate = objc.adapt<WebKit.NSPopoverDelegate>(events);
  popover.delegate = delegate;
  return new NativePopover({ popover: popover, anchor: anchor, edge: edge, events: events, delegate: delegate, sized: false });
}

// AppKit's edge in the anchor's own coordinates: a flipped view's bottom is
// its max Y; leading and trailing follow its layout direction.
@thread(main)
function nsEdge(edge: PopoverEdge, anchor: WebKit.NSView): WebKit.NSRectEdge {
  const rightToLeft = anchor.userInterfaceLayoutDirection == WebKit.NSUserInterfaceLayoutDirectionRightToLeft;
  match (edge) {
    bottom => return anchor.flipped ? WebKit.NSRectEdgeMaxY : WebKit.NSRectEdgeMinY;
    top => return anchor.flipped ? WebKit.NSRectEdgeMinY : WebKit.NSRectEdgeMaxY;
    leading => return rightToLeft ? WebKit.NSRectEdgeMaxX : WebKit.NSRectEdgeMinX;
    trailing => return rightToLeft ? WebKit.NSRectEdgeMinX : WebKit.NSRectEdgeMaxX;
  }
}
