// The queue as the window shows it: its rules are queue.zs's, and what changes
// moves on one spring.
@thread(main);

import { Signal } from "signals";
import { animate, setting, signal } from "zapp";
import { paperSpring } from "./look.zs";
import { now } from "./now.zs";
import { Queue, Task, isTitle, minute, minutesOf, newTask, none } from "./queue.zs";

export const perPage: usize = 4;   // the cards the panel has room for

export class Deck {
  queue: Signal<Queue>;  // saved: it's as it was when the app opens again
  time: Signal<i64>;     // now, to the second, while a task runs
  page: Signal<usize>;   // of the cards in the queue; pageOf() has the one that shows
  editor: Signal<boolean>;   // the card that adds or changes a task is there
  editing: Signal<i32>;      // the task it changes, or none for a new one
  title: Signal<String>;     // what's typed in it
  length: Signal<String>;
  typing: Signal<boolean>;   // the keyboard is in its title
  focusTaken: boolean;       // by the first card, as the app opened

  static function create(): Deck {
    const queue = setting("queue", samples());
    let read = queue.peek();
    read.mend();
    queue.set(move read);
    return new Deck({
      queue: queue,
      time: signal(now()),
      page: signal(usize(0)),
      editor: signal(false),
      editing: signal(none),
      title: signal(""),
      length: signal("25"),
      typing: signal(false),
      focusTaken: false,
    });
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

  // The card that changes a task, or with `none` one that adds a task.
  function edit(id: i32): void {
    let title = "";
    let length = "25";
    const queue = this.queue.peek();
    for (const task of queue.tasks) {
      if (task.id == id) {
        title = copy task.title;
        length = `${task.minutes}`;
      }
    }
    this.title.set(title);
    this.length.set(length);
    this.editing.set(id);
    this.toggleEditor(true);
    this.typing.set(true);
  }

  function cancel(): void {
    this.toggleEditor(false);
  }

  function canSave(): boolean {
    return isTitle(this.title.get()) && minutesOf(this.length.get()) > 0;
  }

  function save(): void {
    if (!this.editor.peek() || !this.canSave()) return;
    let queue = this.queue.peek();
    const at = now();
    const id = this.editing.peek();
    const minutes = minutesOf(this.length.peek());
    if (id == none) queue.add(this.title.peek(), minutes);
    else queue.change(id, this.title.peek(), minutes, at);
    this.toggleEditor(false);
    // Where a new one can be seen.
    if (id == none) this.turnTo(lastPage(in queue));
    this.show(move queue, at);
  }

  function remove(): void {
    if (!this.editor.peek()) return;
    let queue = this.queue.peek();
    const at = now();
    queue.remove(this.editing.peek(), at);
    this.toggleEditor(false);
    this.show(move queue, at);
  }

  // The next cards of the queue, and after the last the first ones again.
  function turn(): void {
    const queue = this.queue.peek();
    const page = this.pageOf();
    this.turnTo(page >= lastPage(in queue) ? 0 : page + 1);
  }

  private function turnTo(to: usize): void {
    const page = this.page;
    animate(() => page.set(to), paperSpring());
  }

  private function toggleEditor(open: boolean): void {
    const editor = this.editor;
    animate(() => editor.set(open), paperSpring());
  }

  private function show(queue: Queue, at: i64): void {
    const shown = this.queue;
    const time = this.time;
    // A task that's gone, as when the raised one is done, can't be changed.
    const editing = this.editing.peek();
    if (editing != none && !queue.holds(editing)) this.toggleEditor(false);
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

  // The raised task and the page of the queue that shows.
  function shown(): Array<Task> {
    const queue = this.queue.get();
    const first = this.pageOf() * perPage;
    let shown = Array<Task>();
    let place: usize = 0;
    for (const task of queue.tasks) {
      if (task.id == queue.current) {
        shown.push(copy task);
        continue;
      }
      if (place >= first && place < first + perPage) shown.push(copy task);
      place = place + 1;
    }
    return shown;
  }

  // How many wait where they can't be seen.
  function hidden(): usize {
    const queue = this.queue.get();
    const shown = this.shown();
    return queue.tasks.length - shown.length;
  }

  // The page that shows: the last one once the queue is too short for `page`.
  function pageOf(): usize {
    const queue = this.queue.get();
    const page = this.page.get();
    const last = lastPage(in queue);
    return page > last ? last : page;
  }

  // The keyboard starts on the first card, and not on what closes the app.
  function takesFocus(inout this, id: i32): boolean {
    const queue = this.queue.peek();
    if (this.focusTaken || queue.tasks.length == 0 || queue.tasks[0].id != id) return false;
    this.focusTaken = true;
    return true;
  }

  function isRaised(id: i32): boolean {
    return this.current() == id;
  }

  function isPaused(): boolean {
    const queue = this.queue.get();
    return queue.current != none && !queue.runs();
  }

  function titleOf(id: i32): String {
    const queue = this.queue.get();
    for (const task of queue.tasks) {
      if (task.id == id) return copy task.title;
    }
    return "";
  }

  function lengthOf(id: i32): i32 {
    const queue = this.queue.get();
    for (const task of queue.tasks) {
      if (task.id == id) return task.minutes;
    }
    return 0;
  }

  function left(id: i32): i64 {
    const queue = this.queue.get();
    return queue.left(id, this.time.get());
  }

  // The card's row on its page, not counting the raised one, which leaves none.
  function row(id: i32): usize {
    const queue = this.queue.get();
    let row: usize = 0;
    for (const task of queue.tasks) {
      if (task.id == id) return row % perPage;
      if (task.id != queue.current) row = row + 1;
    }
    return 0;
  }
}

function lastPage(in queue: Queue): usize {
  let waiting = queue.tasks.length;
  if (queue.current != none) waiting = waiting - 1;
  return waiting == 0 ? 0 : (waiting - 1) / perPage;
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
