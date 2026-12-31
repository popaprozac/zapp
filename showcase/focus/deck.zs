// The queue as the window shows it: its rules are queue.zs's, and what changes
// moves on one spring.
@thread(main);

import { Signal } from "signals";
import { animate, setting, signal } from "zapp";
import { paperSpring } from "./look.zs";
import { now } from "./now.zs";
import { Queue, Task, minute, newTask, none } from "./queue.zs";

export class Deck {
  queue: Signal<Queue>;  // saved: it's as it was when the app opens again
  time: Signal<i64>;     // now, to the second, while a task runs

  static function create(): Deck {
    const queue = setting("queue", samples());
    let read = queue.peek();
    read.mend();
    queue.set(move read);
    return new Deck({ queue: queue, time: signal(now()) });
  }

  function start(id: i32): void {
    let queue = this.queue.peek();
    const at = now();
    queue.start(id, at);
    this.show(move queue, at);
  }

  // These are for the raised card. One on its way back or out still shows its
  // buttons: they do nothing.
  function pause(id: i32): void {
    let queue = this.queue.peek();
    if (queue.current != id) return;
    const at = now();
    queue.pause(at);
    this.show(move queue, at);
  }

  function extend(id: i32): void {
    let queue = this.queue.peek();
    if (queue.current != id) return;
    const at = now();
    queue.extend(5 * minute, at);
    this.show(move queue, at);
  }

  function skip(id: i32): void {
    let queue = this.queue.peek();
    if (queue.current != id) return;
    const at = now();
    queue.skip(at);
    this.show(move queue, at);
  }

  function done(id: i32): void {
    let queue = this.queue.peek();
    if (queue.current != id) return;
    const at = now();
    queue.done(at);
    this.show(move queue, at);
  }

  function startOver(): void {
    this.show(samples(), now());
  }

  private function show(queue: Queue, at: i64): void {
    const shown = this.queue;
    const time = this.time;
    animate(() => {
      time.set(at);
      shown.set(copy queue);
    }, paperSpring());
  }

  function tick(): void {
    const queue = this.queue.peek();
    if (queue.runs()) this.time.set(now());
  }

  function current(): i32 {
    const queue = this.queue.get();
    return queue.current;
  }

  function tasks(): Array<Task> {
    const queue = this.queue.get();
    return copy queue.tasks;
  }

  function isFirst(id: i32): boolean {
    const queue = this.queue.peek();
    return queue.tasks.length > 0 && queue.tasks[0].id == id;
  }

  function isRaised(id: i32): boolean {
    return this.current() == id;
  }

  function isPaused(): boolean {
    const queue = this.queue.get();
    return queue.current != none && !queue.runs();
  }

  function left(id: i32): i64 {
    const queue = this.queue.get();
    return queue.left(id, this.time.get());
  }

  // The card's row, not counting the raised one, which leaves none.
  function row(id: i32): usize {
    const queue = this.queue.get();
    let row: usize = 0;
    for (const task of queue.tasks) {
      if (task.id == id) return row;
      if (task.id != queue.current) row = row + 1;
    }
    return row;
  }
}

function samples(): Queue {
  return Queue({ tasks: Array<Task>(
    newTask(1, "Write the intro", 25),
    newTask(2, "Reply to Sam", 10),
    newTask(3, "Review the PR", 25),
    newTask(4, "Sketch the slides", 50),
    newTask(5, "Water the plants", 10)
  ) });
}
