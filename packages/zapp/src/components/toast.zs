@thread(main);

import { Align, Insets, Length, Style } from "layout";
import { Signal } from "signals";
import { delay } from "std/time";
import { Animation, Border, Box, Button, Color, Column, ControlSize, Curve, DragState, Each, Edge, Enter, Overlay, PressState, Pressable, Row, Shadow, Text, View, animate, announce, cornerRadius, schedule, signal } from "zapp";

struct Shown {
  id: i32;
  message: String;
  action: String;
  onAction: @thread(main) () => void;
}

// The messages a ToastArea shows, newest at the bottom.
export class Toasts {
  internal shown: Signal<Array<Shown>>;
  private all: Array<Shown>;   // what shown gets: a signal's new value can't be read back in the same press
  private last: i32;
  internal held: i32;   // the one the user is dragging, or 0

  constructor() {
    this.shown = signal(Array<Shown>());
    this.all = Array<Shown>();
    this.last = 0;
    this.held = 0;
  }

  // Shows a message for four seconds, or until the user presses it or pulls it
  // down, with a button when `action` names one. A press of that runs
  // `onAction` and takes the message away too.
  function show(message: String, action: String = "", onAction: @thread(main) () => void = () => {}): void {
    let own = this;
    own.last = own.last + 1;
    const id = own.last;
    announce(copy message);
    own.all.push(Shown({ id: id, message: message, action: action, onAction: onAction }));
    this.changed();
    const kept = this;
    schedule(async move (): void => {
      await delay(4000);
      while (kept.held == id) {
        await delay(500);
      }
      kept.hide(id);
    });
  }

  internal function hide(id: i32): void {
    let left = Array<Shown>();
    for (const one of this.all) {
      if (one.id != id) left.push(copy one);
    }
    let own = this;
    own.all = left;
    this.changed();
  }

  private function changed(): void {
    const list = this.shown;
    const now = copy this.all;
    animate(() => list.set(copy now));
  }
}

export struct ToastAreaProps {
  toasts: Toasts;
  children: Array<View>;
}

// Its children, with toasts over them at the bottom: around a window's content,
// or a part of it.
export function ToastArea(props: ToastAreaProps): View {
  const { toasts, children } = move props;
  return (
    Overlay({ style: move () => Style({ width: Length.grow(1), height: Length.grow(1), alignX: Align.center, alignY: Align.end }), box: move () => Box({ clip: true }), children: Array<View>(
      Column({ style: move () => Style({ width: Length.grow(1), height: Length.grow(1) }), children: children }),
      Column({ style: move () => Style({ alignX: Align.center }), children: Array<View>(
        Each<Shown>({ enter: Enter({ opacity: 0, edge: Edge.bottom }), items: move () => zxRead(copy toasts.shown), key: move (in one: Shown) => `${one.id}`, view: move (one) => toast(toasts, one()) }),
      ) }),
    ) })
  );
}

// Each has the space around it itself: macOS gives a click on a view that shows
// nothing to nothing under it, so the column is only as big as its toasts.
function toast(toasts: Toasts, one: Shown): View {
  const { id, message, action, onAction } = move one;
  const y = signal(f32(0));
  const said = copy message;
  let parts = Array<View>(
    Pressable({
      label: move () => zxRead(copy said),
      onPress: move () => toasts.hide(id),
      onDrag: move (drag: DragState) => {
        let own = toasts;
        own.held = drag.ended ? 0 : id;
        if (!drag.ended) y.set(drag.y > 0 ? drag.y : drag.y * 0.2);
        else if (drag.y > 20 || drag.speedY > 300) toasts.hide(id);
        else animate(() => y.set(0), Animation({ duration: 0.4, curve: Curve.spring(0.28) }));
      },
      style: move () => Style({ padding: Insets.axes(14, 9) }),
    content:
      move (state: PressState) => words(copy message),
    })
  );
  if (action != "") {
    parts.push(
      Row({ style: move () => Style({ padding: Insets({ top: 0, right: 14, bottom: 0, left: 0 }) }), children: Array<View>(
        Button({ size: move () => zxRead(ControlSize.small), onPress: move () => {
          onAction();
          toasts.hide(id);
        }, title: move () => zxRead(copy action) }),
      ) })
    );
  }
  // A surface lets some of what's behind it through, so the window's own
  // background goes under it.
  return (
    Row({ style: move () => Style({ padding: Insets({ top: 0, right: 16, bottom: 12, left: 16 }) }), children: Array<View>(
      Row({ box: move () => zxRead(Box({ y: y.get(), background: Color.background, radius: cornerRadius(), shadow: Shadow.medium })), children: Array<View>(
        Row({
          style: move () => Style({ alignY: Align.center }),
          box: move () => Box({ background: Color.surface, border: Border({ width: 1 }), radius: cornerRadius() }),
          children: parts,
        }),
      ) }),
    ) })
  );
}

function words(message: String): View {
  return Text({ value: move () => zxRead(copy message) });
}
import { read as zxRead } from "zapp";
// Generated by zx from toast.zx; edit that file instead.
