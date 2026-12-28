// What the pointer does while it's held down on a view: a press, until it has
// gone far enough to be a drag.

import math from "std/math";
import { thread } from "std/thread";
import { Position } from "layout";
import { PointerStep } from "./host.zs";

@thread(main)
internal class Drag {
  private held: boolean;
  private pulled: boolean;
  private trail: Array<PointerStep>;   // its last tenth of a second
  ahead: Position;                     // how far from its place the view was when it was caught

  constructor() {
    this.held = false;
    this.pulled = false;
    this.trail = Array<PointerStep>();
    this.ahead = Position({ x: 0, y: 0 });
  }

  // Takes the pointer's next step. Whether it's dragging, or was until now.
  function follow(step: PointerStep): boolean {
    let own = this;
    let recent = Array<PointerStep>();
    if (this.held) {
      for (const past of this.trail) {
        if (step.time - past.time <= 0.1) recent.push(past);
      }
    }
    recent.push(step);
    own.trail = move recent;
    if (step.x * step.x + step.y * step.y >= 16) own.pulled = true;   // 4 points: a click seldom goes that far
    const drags = this.pulled;
    own.held = !step.ended;
    if (step.ended) own.pulled = false;
    return drags;
  }

  // Letting go now doesn't press the view.
  function dragging(): boolean {
    return this.pulled;
  }

  // How fast it was going when it last moved, in points a second: 0 once it
  // has rested a tenth of one.
  function speed(): Position {
    const first = this.trail[0];
    const last = this.trail[this.trail.length - 1];
    const took = math.toF32(last.time - first.time);
    return took > 0 ? Position({ x: (last.x - first.x) / took, y: (last.y - first.y) / took }) : Position({ x: 0, y: 0 });
  }
}
