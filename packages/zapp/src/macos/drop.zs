// A drop target on macOS: a view that holds one container, which fills it,
// and takes file URLs dragged onto it. The view forwards drags to a
// DropListener, which MacWindow keeps and the view holds weakly, as a
// pressable does its PressListener.

import objc from "std/objc";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";

@thread(main)
internal class DropListener {
  view: usize;            // its ViewId's index
  over: @thread(main) (over: boolean) => void;
  dropped: @thread(main) (paths: Array<String>) => void;

  function report(over: boolean): void {
    const run = this.over;
    run(over);
  }

  function drop(paths: Array<String>): void {
    const run = this.dropped;
    run(paths);
  }
}

@thread(main)
internal class DropTargetView extends WebKit.NSView {
  private link: Option<Weak<DropListener>>;

  constructor(frame: WebKit.NSRect) {
    super.initWithFrame(frame);
    this.link = Option.none;
  }

  function listen(inout this, listener: DropListener): void {
    this.link = Option.some(weak listener);
  }

  override function isFlipped(): boolean as "isFlipped" {
    return true;
  }

  // Its container fills it.
  override function resizeSubviews(oldSize: WebKit.NSSize): void as "resizeSubviewsWithOldSize:" {
    const children = this.subviews;
    let index: usize = 0;
    while (index < children.count) {
      const child = children.objectAtIndex(index);
      if (child instanceof WebKit.NSView) child.frame = this.bounds;
      index = index + 1;
    }
  }

  // Only a drag with files lights it up; any other drag passes over it.
  override function draggingEntered(in sender: WebKit.NSDraggingInfo): WebKit.NSDragOperation as "draggingEntered:" {
    if (filePaths(in sender.draggingPasteboard).length == 0) return WebKit.NSDragOperationNone;
    match (this.listener()) {
      some(listener) => listener.report(true);
      none => {}
    }
    return WebKit.NSDragOperationCopy;
  }

  override function draggingExited(in sender: objc.Object | null): void as "draggingExited:" {
    match (this.listener()) {
      some(listener) => listener.report(false);
      none => {}
    }
  }

  override function performDragOperation(in sender: WebKit.NSDraggingInfo): boolean as "performDragOperation:" {
    const paths = filePaths(in sender.draggingPasteboard);
    match (this.listener()) {
      some(listener) => {
        listener.report(false);
        if (paths.length > 0) listener.drop(copy paths);
      }
      none => {}
    }
    return paths.length > 0;
  }

  private function listener(): Option<DropListener> {
    match (in this.link) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(listener) => return Option.some(listener);
          failure(error) => return Option.none;
        }
      }
      none => return Option.none;
    }
  }
}

// A drop target for `listener`, taking file URLs.
@thread(main)
internal function makeDropTarget(listener: DropListener): DropTargetView {
  let view = new DropTargetView(WebKit.NSMakeRect(0, 0, 0, 0));
  view.listen(listener);
  view.registerForDraggedTypes(WebKit.NSArray.arrayWithObject(WebKit.NSPasteboardTypeFileURL));
  return view;
}

// The path of each file URL on the pasteboard, in order.
@thread(main)
internal function filePaths(in pasteboard: WebKit.NSPasteboard): Array<String> {
  let found = Array<String>();
  const items = pasteboard.pasteboardItems;
  if (items == null) return found;
  let index: usize = 0;
  while (index < items.count) {
    const item = items.objectAtIndex(index);
    if (item instanceof WebKit.NSPasteboardItem) {
      const link = item.stringForType(WebKit.NSPasteboardTypeFileURL);
      if (link != null) {
        const url = WebKit.NSURL.URLWithString(link);
        if (url != null) {
          const path = url.path;
          if (path != null) {
            const text: String = path;
            found.push(text);
          }
        }
      }
    }
    index = index + 1;
  }
  return found;
}
