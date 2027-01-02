// A pressable on macOS: a view that holds one container, which fills it. A
// click on its content reaches it, since a container or label passes a click
// it doesn't handle up to its superview; a control inside would keep its own
// (Z can't yet override hitTest:, which returns an object). The view forwards
// events to a PressListener, which MacWindow keeps; the listener holds the
// state and calls core code.

import math from "std/math";
import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { Interaction, PointerStep, PressableRole } from "../host.zs";

// What a PressListener changes from calls that aren't inout, so a callback it
// makes can call it again: a press that disables the pressable, say.
@thread(main)
class Pressing {
  state: Interaction;     // what it last reported
  tracking: boolean;      // the mouse went down on it and isn't up yet
  enabled: boolean;
  primary: boolean;       // Return presses it, as the window's default button
  moved: Option<@thread(main) (step: PointerStep) => void>;
  began: WebKit.NSPoint;  // where in the window the mouse went down
  last: PointerStep;      // where it is since
}

@thread(main)
internal class PressListener {
  view: usize;            // its ViewId's index
  focuses: boolean;   // Tab stops at it, with Keyboard navigation on
  pressed: @thread(main) () => void;
  changed: @thread(main) (state: Interaction) => void;
  now: Pressing;

  static function create(view: usize, focuses: boolean, pressed: @thread(main) () => void, changed: @thread(main) (state: Interaction) => void): PressListener {
    return new PressListener({
      view: view,
      focuses: focuses,
      pressed: pressed,
      changed: changed,
      now: new Pressing({ state: Interaction({ hovered: false, pressed: false, focused: false }), tracking: false, enabled: true, primary: false, moved: Option.none, began: WebKit.NSMakePoint(0, 0), last: PointerStep({ x: 0, y: 0, time: 0, ended: true }) }),
    });
  }

  function enabled(): boolean {
    return this.now.enabled;
  }

  function setPrimary(primary: boolean): void {
    let now = this.now;
    now.primary = primary;
  }

  function primary(): boolean {
    return this.now.primary;
  }

  function enter(): void {
    if (this.now.enabled) this.report(true, this.now.state.pressed, this.now.state.focused);
  }

  function exit(): void {
    this.report(false, this.now.state.pressed, this.now.state.focused);
  }

  function follow(moved: @thread(main) (step: PointerStep) => void): void {
    let now = this.now;
    now.moved = Option.some(moved);
  }

  function down(at: WebKit.NSPoint, time: f64): void {
    if (!this.now.enabled) return;
    let now = this.now;
    now.tracking = true;
    now.began = at;
    this.report(this.now.state.hovered, true, this.now.state.focused);
    this.step(at, time, false);
  }

  // Pressed only while the mouse is inside, as a button highlights.
  function drag(inside: boolean, at: WebKit.NSPoint, time: f64): void {
    if (!this.now.tracking) return;
    this.report(this.now.state.hovered, inside, this.now.state.focused);
    this.step(at, time, false);
  }

  function up(inside: boolean, at: WebKit.NSPoint, time: f64): void {
    if (!this.now.tracking) return;
    let now = this.now;
    now.tracking = false;
    this.report(this.now.state.hovered, false, this.now.state.focused);
    if (inside) this.press();
    this.step(at, time, true);
  }

  // A window's y goes up.
  private function step(at: WebKit.NSPoint, time: f64, ended: boolean): void {
    const began = this.now.began;
    this.tell(PointerStep({ x: math.toF32(at.x - began.x), y: math.toF32(began.y - at.y), time: time, ended: ended }));
  }

  private function tell(step: PointerStep): void {
    let now = this.now;
    now.last = step;
    const moved = now.moved;
    match (moved) {
      some(run) => run(step);
      none => {}
    }
  }

  function focus(focused: boolean): void {
    this.report(this.now.state.hovered, this.now.state.pressed, focused);
  }

  function press(): void {
    if (!this.now.enabled) return;
    const run = this.pressed;
    run();
  }

  // Disabled, it drops its hover, its press and what it's following.
  function enable(enabled: boolean): void {
    let now = this.now;
    now.enabled = enabled;
    if (enabled) return;
    const held = now.tracking;
    now.tracking = false;
    this.report(false, false, this.now.state.focused);
    const last = now.last;
    if (held) this.tell(PointerStep({ ...last, ended: true }));
  }

  private function report(hovered: boolean, pressed: boolean, focused: boolean): void {
    const last = this.now.state;
    if (last.hovered == hovered && last.pressed == pressed && last.focused == focused) return;
    let now = this.now;
    now.state = Interaction({ hovered: hovered, pressed: pressed, focused: focused });
    const run = this.changed;
    run(Interaction({ hovered: hovered, pressed: pressed, focused: focused }));
  }
}

@thread(main)
internal class PressableView extends WebKit.NSView {
  private link: Option<Weak<PressListener>>;

  constructor(frame: WebKit.NSRect) {
    super.initWithFrame(frame);
    this.link = Option.none;
  }

  function listen(inout this, listener: PressListener): void {
    this.link = Option.some(weak listener);
  }

  override function isFlipped(): boolean as "isFlipped" {
    return true;
  }

  // Like a button: dragging it doesn't move a window dragged by its background.
  override function mouseDownCanMoveWindow(): boolean as "mouseDownCanMoveWindow" {
    return false;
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

  override function mouseDown(in event: WebKit.NSEvent): void as "mouseDown:" {
    match (this.listener()) {
      some(listener) => listener.down(event.locationInWindow, event.timestamp);
      none => {}
    }
  }

  override function mouseDragged(in event: WebKit.NSEvent): void as "mouseDragged:" {
    const inside = this.contains(event);
    match (this.listener()) {
      some(listener) => listener.drag(inside, event.locationInWindow, event.timestamp);
      none => {}
    }
  }

  override function mouseUp(in event: WebKit.NSEvent): void as "mouseUp:" {
    const inside = this.contains(event);
    match (this.listener()) {
      some(listener) => listener.up(inside, event.locationInWindow, event.timestamp);
      none => {}
    }
  }

  override function mouseEntered(in event: WebKit.NSEvent): void as "mouseEntered:" {
    match (this.listener()) {
      some(listener) => listener.enter();
      none => {}
    }
  }

  override function mouseExited(in event: WebKit.NSEvent): void as "mouseExited:" {
    match (this.listener()) {
      some(listener) => listener.exit();
      none => {}
    }
  }

  // Like a button: focusable with Keyboard navigation on, while enabled.
  override function acceptsFirstResponder(): boolean as "acceptsFirstResponder" {
    return this.focusable();
  }

  override function canBecomeKeyView(): boolean as "canBecomeKeyView" {
    return this.focusable();
  }

  override function becomeFirstResponder(): boolean as "becomeFirstResponder" {
    const became = super.becomeFirstResponder();
    if (became) {
      match (this.listener()) {
        some(listener) => listener.focus(true);
        none => {}
      }
    }
    return became;
  }

  override function resignFirstResponder(): boolean as "resignFirstResponder" {
    const resigned = super.resignFirstResponder();
    if (resigned) {
      match (this.listener()) {
        some(listener) => listener.focus(false);
        none => {}
      }
    }
    return resigned;
  }

  // Space presses it, as it does a button.
  override function keyDown(in event: WebKit.NSEvent): void as "keyDown:" {
    const typed = event.charactersIgnoringModifiers;
    if (typed != null) {
      const text: String = typed;
      if (text == " ") {
        match (this.listener()) {
          some(listener) => listener.press();
          none => {}
        }
        return;
      }
    }
    super.keyDown(event);
  }

  // Return presses a primary one, as it does AppKit's default button.
  override function performKeyEquivalent(in event: WebKit.NSEvent): boolean as "performKeyEquivalent:" {
    match (this.listener()) {
      some(listener) => {
        if (listener.primary() && listener.enabled() && !this.hiddenOrHasHiddenAncestor && isReturn(event)) {
          listener.press();
          return true;
        }
      }
      none => {}
    }
    return super.performKeyEquivalent(event);
  }

  override function accessibilityPerformPress(): boolean as "accessibilityPerformPress" {
    match (this.listener()) {
      some(listener) => listener.press();
      none => {}
    }
    return true;
  }

  // The focus ring follows the corners of the box painted on its container.
  override function drawFocusRingMask(): void as "drawFocusRingMask" {
    const corner = this.cornerRadius();
    const inset = this.ringInset();
    const radius: f64 = corner > inset ? corner - inset : 0;
    WebKit.NSBezierPath.bezierPathWithRoundedRect(this.focusRingMaskBounds(), xRadius: radius, yRadius: radius).fill();
  }

  override function focusRingMaskBounds(): WebKit.NSRect as "focusRingMaskBounds" {
    const all = this.bounds;
    const inset = this.ringInset();
    return WebKit.NSMakeRect(all.origin.x + inset, all.origin.y + inset, all.size.width - 2 * inset, all.size.height - 2 * inset);
  }

  // AppKit draws the ring around the mask, 3 points wide. A sideways scroll, the
  // one without a bar down its side, is often no higher than its tabs and would
  // cut it off above and below: there it goes inside.
  private function ringInset(): f64 {
    const scroll = this.enclosingScrollView;
    if (scroll == null || scroll.hasVerticalScroller) return 0;
    return 3;
  }

  private function listener(): Option<PressListener> {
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

  private function focusable(): boolean {
    match (this.listener()) {
      some(listener) => return listener.focuses && listener.enabled() && WebKit.NSApplication.sharedApplication.fullKeyboardAccessEnabled;
      none => return false;
    }
  }

  private function contains(in event: WebKit.NSEvent): boolean {
    const point = this.convertPoint(event.locationInWindow, fromView: null);
    return this.mouse(point, inRect: this.bounds);
  }

  // A painted container's backdrop is its first subview.
  private function cornerRadius(): f64 {
    const children = this.subviews;
    if (children.count == 0) return 0;
    const surface = children.objectAtIndex(0);
    if (surface instanceof WebKit.NSView) {
      const painted = surface.subviews;
      if (painted.count > 0) {
        const backdrop = painted.objectAtIndex(0);
        if (backdrop instanceof WebKit.NSBox) return backdrop.cornerRadius;
      }
    }
    return 0;
  }
}

// Return, or Enter on the number pad, by itself.
@thread(main)
internal function isReturn(event: WebKit.NSEvent): boolean {
  if (event.type != WebKit.NSEventTypeKeyDown) return false;
  const held = event.modifierFlags & (WebKit.NSEventModifierFlagCommand | WebKit.NSEventModifierFlagOption | WebKit.NSEventModifierFlagControl | WebKit.NSEventModifierFlagShift);
  return held == 0 && (event.keyCode == 36 || event.keyCode == 76);
}

// A pressable for `listener`: hovered across its visible part while the app
// is active and while the mouse is dragged, and to accessibility what `role` says.
@thread(main)
internal function makePressable(listener: PressListener, role: PressableRole): PressableView {
  let view = new PressableView(WebKit.NSMakeRect(0, 0, 0, 0));
  view.listen(listener);
  const options = WebKit.NSTrackingMouseEnteredAndExited | WebKit.NSTrackingActiveInActiveApp | WebKit.NSTrackingInVisibleRect | WebKit.NSTrackingEnabledDuringMouseDrag;
  const area = WebKit.NSTrackingArea.alloc().initWithRect(WebKit.NSMakeRect(0, 0, 0, 0), options: options, owner: view, userInfo: null);
  view.addTrackingArea(area);
  view.accessibilityElement = true;
  if (role == PressableRole.button) {
    view.accessibilityRole = WebKit.NSAccessibilityButtonRole;
    return view;
  }
  view.accessibilityRole = role == PressableRole.disclosure || role == PressableRole.arrow ? WebKit.NSAccessibilityDisclosureTriangleRole : WebKit.NSAccessibilityCheckBoxRole;
  if (role == PressableRole.toggle) view.accessibilitySubrole = WebKit.NSAccessibilitySwitchSubrole;
  view.accessibilityValue = WebKit.NSNumber.numberWithBool(false);
  return view;
}
