// The queue as the window shows it: its rules are queue.zs's, and what changes
// moves on one spring.
@thread(main);

import { delay } from "std/time";
import { Signal } from "signals";
import { animate, schedule, setting, signal } from "zapp";
import { Notification, notify, removeNotification, requestPermission } from "zapp/notification";
import { paperSpring, tilt } from "./look.zs";
import { now } from "./now.zs";
import { Queue, Task, isTitle, minute, minutesOf, newTask, none, stepFrom } from "./queue.zs";

const timeUp = "time-up";   // the notification's id: one at a time

export const perPage: usize = 4;   // the cards the panel has room for
export const rowPitch: f32 = 54;   // from one card's top to the next's

export class Deck {
  queue: Signal<Queue>;  // saved: it's as it was when the app opens again
  onTop: Signal<boolean>;  // saved: the window stays over other apps' windows
  time: Signal<i64>;     // now, to the second, while a task runs
  page: Signal<usize>;   // of the cards in the queue; pageOf() has the one that shows
  editor: Signal<boolean>;   // the card that adds or changes a task is there
  editing: Signal<i32>;      // the task it changes, or none for a new one
  title: Signal<String>;     // what's typed in it
  length: Signal<String>;
  typing: Signal<boolean>;   // the keyboard is in its title
  told: Signal<i64>;         // the end the user was last told of
  picked: Signal<i32>;       // by the arrow keys; pick() has it while its card shows
  held: Signal<i32>;         // the card being dragged, or going to its place after
  heldAt: Signal<f32>;       // its top, below the first row's
  heldTurn: Signal<f32>;     // straight while it's dragged
  drags: Signal<i32>;        // counted, so a drag's end doesn't let go of the next one's card
  grabbedAt: f32;            // heldAt as the drag began
  dragging: boolean;
  focusTaken: boolean;       // by the first card, as the app opened

  static function create(): Deck {
    const queue = setting("queue", samples());
    let read = queue.peek();
    read.mend();
    // One that ended while the app was closed shows as it opens.
    const told: i64 = read.isUp(now()) ? read.endsAt : 0;
    queue.set(move read);
    return new Deck({
      queue: queue,
      onTop: setting("onTop", false),
      time: signal(now()),
      page: signal(usize(0)),
      editor: signal(false),
      editing: signal(none),
      title: signal(""),
      length: signal("25"),
      typing: signal(false),
      told: signal(told),
      picked: signal(none),
      held: signal(none),
      heldAt: signal(f32(0)),
      heldTurn: signal(f32(0)),
      drags: signal(0),
      grabbedAt: 0,
      dragging: false,
      focusTaken: false,
    });
  }

  function start(id: i32): void {
    let queue = this.queue.peek();
    const at = now();
    queue.start(id, at);
    const upAlready: i64 = queue.isUp(at) ? queue.endsAt : 0;
    this.show(move queue, at);
    if (upAlready != 0) this.told.set(upAlready);
    // The system asks the user once: now, since they may be away when time's up.
    schedule(async (): void => {
      const answer = await requestPermission();
    });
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

  // The card follows the pointer, `y` from where it was caught, and the others
  // make room as it passes their middle.
  function drag(inout this, id: i32, y: f32, ended: boolean): void {
    if (this.isRaised(id) || this.editor.peek()) return;
    if (!this.dragging || this.held.peek() != id) {
      this.dragging = true;
      this.drags.set(this.drags.peek() + 1);
      this.grabbedAt = f32(this.row(id)) * rowPitch;
      this.held.set(id);
      this.heldTurn.set(0);
    }
    const last = f32(this.rows() - 1) * rowPitch;
    const pulled = this.grabbedAt + y;
    const at = pulled < -rowPitch / 2 ? -rowPitch / 2 : pulled > last + rowPitch / 2 ? last + rowPitch / 2 : pulled;
    this.heldAt.set(at);
    let row: usize = 0;
    while (row + 1 < this.rows() && at > (f32(row) + 0.5) * rowPitch) {
      row = row + 1;
    }
    if (row != this.row(id)) this.place(id, this.pageOf() * perPage + row);
    if (ended) this.drop(f32(row) * rowPitch);
  }

  // One place up or down, onto another page too.
  function moveUp(id: i32): void {
    this.shift(id, false);
  }

  function moveDown(id: i32): void {
    this.shift(id, true);
  }

  function canMoveUp(id: i32): boolean {
    return this.pageOf() * perPage + this.row(id) > 0;
  }

  function canMoveDown(id: i32): boolean {
    const queue = this.queue.get();
    return this.pageOf() * perPage + this.row(id) + 1 < waitingIn(in queue);
  }

  // What the arrow keys picked in the queue, while it shows.
  function pick(): i32 {
    const id = this.picked.get();
    if (id == none || this.isRaised(id)) return none;
    const shown = this.shown();
    for (const task of shown) {
      if (task.id == id) return id;
    }
    return none;
  }

  function pickNext(down: boolean): void {
    const queue = this.queue.peek();
    const waiting = queue.waiting();
    if (waiting.length == 0) return;
    const first = this.pageOf() * perPage;
    const id = this.pick();
    const place: Option<usize> = id == none ? Option.none : Option.some(first + this.row(id));
    const to = stepFrom(place, down, first, first + this.rows() - 1, waiting.length);
    this.picked.set(waiting[to]);
    if (to / perPage != this.pageOf()) this.turnTo(to / perPage);
  }

  function unpick(): void {
    this.picked.set(none);
  }

  // Not while someone types a task or drags a card.
  function takesKeys(): boolean {
    return !this.editor.get() && !this.dragging;
  }

  private function shift(id: i32, down: boolean): void {
    if (down ? !this.canMoveDown(id) : !this.canMoveUp(id)) return;
    const place = this.pageOf() * perPage + this.row(id);
    const to = down ? place + 1 : place - 1;
    this.place(id, to);
    this.turnTo(to / perPage);
  }

  private function place(id: i32, place: usize): void {
    let queue = this.queue.peek();
    queue.move(id, place);
    this.show(move queue, now());
  }

  // The held card goes to its row, and then the one in the queue shows again.
  private function drop(inout this, top: f32): void {
    this.dragging = false;
    const at = this.heldAt;
    const turn = this.heldTurn;
    const rest = tilt(this.held.peek());
    animate(() => {
      at.set(top);
      turn.set(rest);
    }, paperSpring());
    const held = this.held;
    const drags = this.drags;
    const own = drags.peek();
    schedule(async move (): void => {
      await delay(600);
      if (drags.peek() == own) held.set(none);
    });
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
    // What was told of is dealt with.
    if (this.told.peek() != 0 && queue.endsAt != this.told.peek()) {
      this.told.set(0);
      const id = copy timeUp;   // Z can't build `in timeUp`, a file's own constant, yet
      removeNotification(in id);
    }
    const picked = this.picked.peek();
    if (picked == queue.current || !queue.holds(picked)) this.unpick();
    animate(() => {
      time.set(at);
      shown.set(copy queue);
    }, paperSpring());
  }

  function tick(): void {
    const queue = this.queue.peek();
    if (!queue.runs()) return;
    const at = now();
    this.time.set(at);
    if (!queue.rings(this.told.peek(), at)) return;
    this.told.set(queue.endsAt);
    const note = Notification({ id: copy timeUp, title: "Time's up", body: this.titleOf(queue.current) });
    schedule(async move (): void => {
      // Without the user's leave, the card alone shows it.
      const shown = attempt await notify(in note);
    });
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

  // The cards in the queue on the page that shows.
  private function rows(): usize {
    const queue = this.queue.get();
    const rest = waitingIn(in queue) - this.pageOf() * perPage;
    return rest > perPage ? perPage : rest;
  }

  // The drag that holds a card, if one does: a list, so each drag has a view of
  // its own, and none leaves with the last one's motion.
  function holding(): Array<i32> {
    let holds = Array<i32>();
    if (this.held.get() != none) holds.push(this.drags.get());
    return holds;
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

  function isUp(): boolean {
    const queue = this.queue.get();
    return queue.isUp(this.time.get());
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

function waitingIn(in queue: Queue): usize {
  return queue.current == none ? queue.tasks.length : queue.tasks.length - 1;
}

function lastPage(in queue: Queue): usize {
  const waiting = waitingIn(in queue);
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
