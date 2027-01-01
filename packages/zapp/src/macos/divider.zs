// The light of a divider between two panes, over AppKit's own line while the
// pointer is on it or the user drags it.
//
// AppKit draws and drags the divider as ever: a split view that draws its own,
// or hears the mouse itself, loses the look or the gestures AppKit gives it. So
// the light is a view of its own, below the panes, where it takes no click, and
// its layer is above theirs, where it shows. (Z can't yet override hitTest:.)

import { thread } from "std/thread";
import QuartzCore from "QuartzCore/CALayer.h";
import WebKit from "WebKit/WebKit.h";

const reach: f64 = 5;       // how wide AppKit lets the user grab a thin divider
const lineWidth: f64 = 3;

@thread(main)
internal class DividerLight extends WebKit.NSView {
  private line: WebKit.NSBox;
  private item: WebKit.NSSplitViewItem | null;   // the window pane it resizes; null in a Split
  private over: boolean;
  private held: boolean;   // the user drags it, and the pointer may be elsewhere

  constructor(line: WebKit.NSBox, item: WebKit.NSSplitViewItem | null) {
    super.initWithFrame(WebKit.NSMakeRect(0, 0, reach, 0));
    this.line = line;
    this.item = item;
    this.over = false;
    this.held = false;
    this.addSubview(line);
  }

  function setColor(color: WebKit.NSColor): void {
    const line = this.line;
    line.fillColor = color;
  }

  function lit(): boolean {
    return !this.line.hidden;
  }

  // A pane whose least and most widths are the same can't be dragged.
  function refresh(): void {
    const item = this.item;
    const drags = item == null || item.minimumThickness != item.maximumThickness;
    const line = this.line;
    line.hidden = !(drags && (this.over || this.held));
  }

  // `held`: the user still drags the divider, though the pointer has left it, as
  // the divider stops at a pane's limits, or the drag has closed the pane, which
  // it may open again.
  function follow(inout this, over: boolean, held: boolean): void {
    this.over = over;
    this.held = held;
    this.refresh();
  }

  // AppKit says so only while no button is down, or as one comes up.
  override function mouseEntered(inout this, in event: WebKit.NSEvent): void as "mouseEntered:" {
    this.follow(true, false);
  }

  override function mouseExited(inout this, in event: WebKit.NSEvent): void as "mouseExited:" {
    this.leave();
  }

  // The pointer isn't on what's hidden, and AppKit doesn't say it left.
  override function viewDidHide(inout this): void as "viewDidHide" {
    super.viewDidHide();
    this.leave();
  }

  private function leave(inout this): void {
    const held = this.lit() && dragging();
    if (held && !this.held) unlightAfterDrag(this);
    this.follow(false, held);
  }

  // The pointer may be on the divider as the button comes up.
  function letGo(inout this): void {
    this.follow(this.over, false);
  }
}

// The button is down, or is up again while AppKit still handles the drag.
@thread(main)
function dragging(): boolean {
  if ((WebKit.NSEvent.pressedMouseButtons & 1) != 0) return true;
  const event = WebKit.NSApplication.sharedApplication.currentEvent;
  return event != null && event.type == WebKit.NSEventTypeLeftMouseDragged;
}

// Once the button is up. AppKit may drag in a loop of its own, which keeps the
// button's event from a monitor; the timer waits until that loop is over.
@thread(main)
function unlightAfterDrag(light: DividerLight): void {
  WebKit.NSTimer.scheduledTimerWithTimeInterval(0.03, repeats: true, block: move (timer: WebKit.NSTimer): void => {
    if ((WebKit.NSEvent.pressedMouseButtons & 1) != 0) return;
    timer.invalidate();
    let own = light;
    own.letGo();
  });
}

@thread(main)
function makeLight(item: WebKit.NSSplitViewItem | null): DividerLight {
  const line = WebKit.NSBox.alloc().initWithFrame(WebKit.NSMakeRect((reach - lineWidth) / 2, 0, lineWidth, 0));
  line.boxType = WebKit.NSBoxCustom;
  line.borderWidth = 0;
  line.autoresizingMask = WebKit.NSViewHeightSizable;
  line.hidden = true;
  const light = new DividerLight(line, item);
  light.wantsLayer = true;
  const layer = light.layer;
  if (layer != null) layer.zPosition = 1;
  const options = WebKit.NSTrackingMouseEnteredAndExited | WebKit.NSTrackingActiveInActiveApp | WebKit.NSTrackingInVisibleRect;
  light.addTrackingArea(WebKit.NSTrackingArea.alloc().initWithRect(WebKit.NSMakeRect(0, 0, 0, 0), options: options, owner: light, userInfo: null));
  return light;
}

// A light for the divider at `edge`, the side of a window's pane that faces the
// content. It comes and goes with the pane.
@thread(main)
internal function lightPane(controller: WebKit.NSSplitViewController, item: WebKit.NSSplitViewItem, edge: WebKit.NSLayoutXAxisAnchor): DividerLight {
  const light = makeLight(item);
  light.translatesAutoresizingMaskIntoConstraints = false;
  const around = controller.view;
  around.addSubview(light, positioned: WebKit.NSWindowBelow, relativeTo: controller.splitView);
  light.topAnchor.constraintEqualToAnchor(around.topAnchor).active = true;
  light.bottomAnchor.constraintEqualToAnchor(around.bottomAnchor).active = true;
  light.widthAnchor.constraintEqualToConstant(reach).active = true;
  light.centerXAnchor.constraintEqualToAnchor(edge).active = true;
  light.bind(WebKit.NSHiddenBinding, toObject: item, withKeyPath: "collapsed", options: null);
  return light;
}

// A light in `color` for each divider of a Split, which has its panes.
@thread(main)
internal function lightDividers(split: WebKit.NSSplitView, color: WebKit.NSColor): void {
  let lights = split.subviews.count - split.arrangedSubviews.count;
  while (lights + 1 < split.arrangedSubviews.count) {
    const light = makeLight(null);
    split.addSubview(light, positioned: WebKit.NSWindowBelow, relativeTo: null);
    lights = lights + 1;
  }
  let index: usize = 0;
  while (index < split.subviews.count) {
    const light = split.subviews.objectAtIndex(index);
    if (light instanceof DividerLight) light.setColor(color);
    index = index + 1;
  }
  placeLights(split);
}

// Each of a Split's lights on its divider: at the right edge of a pane that has
// another after it. A split without lights has nothing to place.
@thread(main)
internal function placeLights(split: WebKit.NSSplitView): void {
  const panes = split.arrangedSubviews;
  let index: usize = 0;
  let divider: usize = 0;
  while (index < split.subviews.count && divider + 1 < panes.count) {
    const light = split.subviews.objectAtIndex(index);
    const pane = panes.objectAtIndex(divider);
    if (light instanceof DividerLight && pane instanceof WebKit.NSView) {
      const middle = pane.frame.origin.x + pane.frame.size.width + split.dividerThickness / 2;
      light.frame = WebKit.NSMakeRect(middle - reach / 2, 0, reach, split.bounds.size.height);
      divider = divider + 1;
    }
    index = index + 1;
  }
}
