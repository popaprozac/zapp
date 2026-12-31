// The sample tasks, which one stands out, and whether its time runs.
@thread(main);

import { Signal } from "signals";
import { animate, signal } from "zapp";
import { paperSpring } from "./look.zs";

export class Task {
  id: String;
  title: String;
  minutes: i32;
  tilt: f32;             // degrees, while it's in the queue
  sheet: usize;          // which paper it's on
  left: Signal<i32>;     // seconds
}

export class Deck {
  tasks: Signal<Array<Task>>;
  raised: Signal<String>;     // the id of the one standing out, or ""
  running: Signal<boolean>;

  static function create(): Deck {
    return new Deck({ tasks: signal(samples()), raised: signal(""), running: signal(false) });
  }

  // Whichever was raised goes back to its row, with the time it had left.
  function start(id: String): void {
    const raised = this.raised;
    const running = this.running;
    animate(() => {
      raised.set(copy id);
      running.set(true);
    }, paperSpring());
  }

  // Pauses it, or runs it again. A card on its way back or out still shows its
  // buttons: they do nothing.
  function pause(task: Task): void {
    if (this.raised.peek() != task.id) return;
    const running = this.running;
    animate(() => running.set(!running.peek()), paperSpring());
  }

  // The raised card leaves and the first in the queue takes its place.
  function done(task: Task): void {
    if (this.raised.peek() != task.id) return;
    const tasks = this.tasks;
    const raised = this.raised;
    const running = this.running;
    let rest = Array<Task>();
    const all = tasks.peek();
    for (const other of all) {
      if (other.id != task.id) rest.push(other);
    }
    const next = rest.length == 0 ? "" : copy rest[0].id;
    animate(() => {
      tasks.set(copy rest);
      raised.set(copy next);
      running.set(next != "");
    }, paperSpring());
  }

  function startOver(): void {
    const tasks = this.tasks;
    animate(() => tasks.set(samples()), paperSpring());
  }

  function isFirst(task: Task): boolean {
    const all = this.tasks.peek();
    return all.length > 0 && all[0].id == task.id;
  }

  function isRaised(task: Task): boolean {
    return this.raised.get() == task.id;
  }

  // The card's row, not counting the raised one, which leaves none.
  function row(task: Task): usize {
    const up = this.raised.get();
    const all = this.tasks.get();
    let row: usize = 0;
    for (const other of all) {
      if (other.id == task.id) return row;
      if (other.id != up) row = row + 1;
    }
    return row;
  }

  // shortcut: counts ticks, so it stops while the computer sleeps; store when
  // the task ends once the real countdown comes.
  function tick(): void {
    if (!this.running.peek()) return;
    const up = this.raised.peek();
    const all = this.tasks.peek();
    for (const task of all) {
      const left = task.left.peek();
      if (task.id == up && left > 0) task.left.set(left - 1);
    }
  }
}

export function clock(seconds: i32): String {
  const rest = seconds % 60;
  return `${seconds / 60}:${rest < 10 ? "0" : ""}${rest}`;
}

function samples(): Array<Task> {
  return Array<Task>(
    sample("intro", "Write the intro", 25, -1.3, 0),
    sample("sam", "Reply to Sam", 10, 0.9, 1),
    sample("review", "Review the PR", 25, -0.6, 2),
    sample("slides", "Sketch the slides", 50, 1.4, 0),
    sample("plants", "Water the plants", 10, -1, 1)
  );
}

function sample(id: String, title: String, minutes: i32, tilt: f32, sheet: usize): Task {
  return new Task({ id: id, title: title, minutes: minutes, tilt: tilt, sheet: sheet, left: signal(minutes * 60) });
}
