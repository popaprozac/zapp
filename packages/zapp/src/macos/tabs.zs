// A tab view's AppKit parts: the NSTabView, and its delegate, which reports
// the tabs the user selects.

import objc from "std/objc";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";

// What a window keeps of a tab view.
@thread(main)
export class NativeTabs {
  view: WebKit.NSTabView;
  events: TabEvents;
  delegate: objc.Adapter<WebKit.NSTabViewDelegate>;   // the tab view holds it weakly

  // An unlabeled tab known by `identifier` that shows `content`, at the end.
  // AppKit selects the first tab it gets; that isn't the user's doing.
  function add(in identifier: String, content: WebKit.NSView): void {
    const item = WebKit.NSTabViewItem.alloc().initWithIdentifier(WebKit.NSString.stringWithString(identifier));
    item.view = content;
    let events = this.events;
    events.quiet = true;
    const view = this.view;
    view.addTabViewItem(item);
    events.quiet = false;
  }

  // Labels the tab known by `identifier`, if it's one of these.
  function setLabel(in identifier: String, in label: String): void {
    const view = this.view;
    const at = view.indexOfTabViewItemWithIdentifier(WebKit.NSString.stringWithString(identifier));
    if (at < 0 || at >= view.numberOfTabViewItems) return;
    const item = view.tabViewItemAtIndex(at);
    const shown: String = item.label;
    if (shown != label) item.label = copy label;
  }

  // Selects the tab at `index`; past the tabs, keeps the selected one.
  function show(index: usize): void {
    const view = this.view;
    if (index >= usize(view.numberOfTabViewItems)) return;
    let events = this.events;
    events.quiet = true;
    view.selectTabViewItemAtIndex(isize(index));
    events.quiet = false;
  }
}

@thread(main)
class TabEvents implements WebKit.NSTabViewDelegate {
  selected: @thread(main) (index: usize) => void;
  quiet: boolean;   // Zapp is adding or selecting a tab

  function didSelect(in tabView: WebKit.NSTabView, in item: WebKit.NSTabViewItem | null): void as "tabView:didSelectTabViewItem:" {
    if (this.quiet) return;
    if (item != null) {
      const index = tabView.indexOfTabViewItem(item);
      const run = this.selected;
      if (index >= 0) run(usize(index));
    }
  }
}

@thread(main)
export function makeTabs(selected: @thread(main) (index: usize) => void): NativeTabs {
  const view = WebKit.NSTabView.alloc().initWithFrame(WebKit.NSMakeRect(0, 0, 0, 0));
  const events = new TabEvents({ selected: selected, quiet: false });
  const delegate = objc.adapt<WebKit.NSTabViewDelegate>(events);
  view.delegate = delegate;
  return new NativeTabs({ view: view, events: events, delegate: delegate });
}
