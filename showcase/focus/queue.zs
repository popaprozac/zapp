// The rules: a queue of tasks, the one being done, and when its time is up.
// Plain values with no views and no clock: each call is told the time, in
// seconds since 1970.

export const minute: i64 = 60;
export const none: i32 = 0;   // no task's id

export struct Task {
  id: i32;
  title: String;
  minutes: i32;
  left: i64;       // seconds, as it last stopped
}

export struct Queue {
  tasks: Array<Task>;
  current: i32 = none;   // the id of the one being done
  // When the current one's time is up; 0 while it's paused. A time and not a
  // count, so it stays right while the computer sleeps or the app is closed.
  // shortcut: it follows the computer's clock, so setting that moves the end too;
  // use a clock that counts sleep and can't be set once Z has one.
  endsAt: i64 = 0;

  function runs(): boolean {
    return this.endsAt != 0;
  }

  // The time a task has left, in seconds.
  function left(id: i32, now: i64): i64 {
    if (id == this.current && this.runs()) return this.endsAt > now ? this.endsAt - now : 0;
    for (const task of this.tasks) {
      if (task.id == id) return task.left;
    }
    return 0;
  }

  // The current one's time is up: it waits for done or more time.
  function isUp(now: i64): boolean {
    return this.current != none && this.left(this.current, now) == 0;
  }

  // Whether to tell that the current one's time is up: not when `told` has this
  // end already.
  function rings(told: i64, now: i64): boolean {
    return this.runs() && this.isUp(now) && this.endsAt != told;
  }

  // The current one, if another is, stops with the time it has left.
  function start(inout this, id: i32, now: i64): void {
    if (id == this.current || !this.holds(id)) return;
    this.stop(now);
    this.current = id;
    this.endsAt = now + this.left(id, now);
  }

  // Pauses the current one or runs it again. Once its time is up there's
  // nothing to pause.
  function pause(inout this, now: i64): void {
    if (this.current == none || this.isUp(now)) return;
    if (this.runs()) this.stop(now);
    else this.endsAt = now + this.left(this.current, now);
  }

  // More time for the current one; once it's up, from now.
  function extend(inout this, time: i64, now: i64): void {
    if (this.current == none) return;
    const left = this.left(this.current, now) + time;
    if (this.runs()) this.endsAt = now + left;
    else this.keep(this.current, left);
  }

  // The current one leaves, and the first in the queue starts.
  function done(inout this, now: i64): void {
    const gone = this.current;
    if (gone == none) return;
    this.tasks = this.without(gone);
    this.current = none;
    this.endsAt = 0;
    this.startFirst(now);
  }

  // The current one goes to the end with the time it has left, and the next
  // starts. The only one stays.
  function skip(inout this, now: i64): void {
    const skipped = this.current;
    if (skipped == none || this.tasks.length < 2) return;
    this.stop(now);
    let tasks = this.without(skipped);
    for (const task of this.tasks) {
      if (task.id == skipped) tasks.push(copy task);
    }
    this.tasks = move tasks;
    this.current = none;
    this.startFirst(now);
  }

  // At the end of the queue.
  function add(inout this, title: String, minutes: i32): void {
    let id: i32 = 1;
    for (const task of this.tasks) {
      if (task.id >= id) id = task.id + 1;
    }
    this.tasks.push(newTask(id, title, minutes));
  }

  // Another length gives the task all of it again; another title alone leaves
  // its time as it is.
  function change(inout this, id: i32, title: String, minutes: i32, now: i64): void {
    let index: usize = 0;
    while (index < this.tasks.length) {
      if (this.tasks[index].id == id) {
        this.tasks[index].title = copy title;
        if (this.tasks[index].minutes != minutes) {
          this.tasks[index].minutes = minutes;
          this.tasks[index].left = i64(minutes) * minute;
          if (id == this.current && this.runs()) this.endsAt = now + i64(minutes) * minute;
        }
      }
      index = index + 1;
    }
  }

  // Puts a waiting task at `place` among those that wait, the last at most. The
  // current one keeps its own place.
  function move(inout this, id: i32, place: usize): void {
    if (id == this.current || !this.holds(id)) return;
    let moved = Array<Task>();
    let waiting = Array<Task>();
    for (const task of this.tasks) {
      if (task.id == id) moved.push(copy task);
      else if (task.id != this.current) waiting.push(copy task);
    }
    let order = Array<Task>();
    let index: usize = 0;
    while (index < waiting.length) {
      if (index == place) order.push(copy moved[0]);
      order.push(copy waiting[index]);
      index = index + 1;
    }
    if (place >= waiting.length) order.push(copy moved[0]);
    let tasks = Array<Task>();
    let next: usize = 0;
    for (const task of this.tasks) {
      if (task.id == this.current) {
        tasks.push(copy task);
        continue;
      }
      tasks.push(copy order[next]);
      next = next + 1;
    }
    this.tasks = move tasks;
  }

  // The ids of those that wait, in order.
  function waiting(): Array<i32> {
    let ids = Array<i32>();
    for (const task of this.tasks) {
      if (task.id != this.current) ids.push(task.id);
    }
    return ids;
  }

  // The current one leaves as if it were done.
  function remove(inout this, id: i32, now: i64): void {
    if (id == this.current) this.done(now);
    else this.tasks = this.without(id);
  }

  // For a queue read from a file, which someone may have edited: a current task
  // it doesn't hold would leave nothing to press.
  function mend(inout this): void {
    if (this.holds(this.current)) return;
    this.current = none;
    this.endsAt = 0;
  }

  private function startFirst(inout this, now: i64): void {
    if (this.tasks.length == 0) return;
    const first = this.tasks[0].id;
    this.start(first, now);
  }

  // The current one's time stands still.
  private function stop(inout this, now: i64): void {
    if (!this.runs()) return;
    const left = this.left(this.current, now);
    this.keep(this.current, left);
    this.endsAt = 0;
  }

  private function keep(inout this, id: i32, left: i64): void {
    let index: usize = 0;
    while (index < this.tasks.length) {
      if (this.tasks[index].id == id) this.tasks[index].left = left;
      index = index + 1;
    }
  }

  function holds(id: i32): boolean {
    for (const task of this.tasks) {
      if (task.id == id) return true;
    }
    return false;
  }

  private function without(id: i32): Array<Task> {
    let rest = Array<Task>();
    for (const task of this.tasks) {
      if (task.id != id) rest.push(copy task);
    }
    return rest;
  }
}

// Where an arrow key goes from `place`, or with none from outside the places
// `first` to `last` that show, of `count`.
export function stepFrom(place: Option<usize>, down: boolean, first: usize, last: usize, count: usize): usize {
  match (place) {
    some(at) => {
      if (down) return at + 1 < count ? at + 1 : at;
      return at > 0 ? at - 1 : 0;
    }
    none => return down ? first : last;
  }
}

export function newTask(id: i32, title: String, minutes: i32): Task {
  return Task({ id: id, title: title, minutes: minutes, left: i64(minutes) * minute });
}

export function clock(left: i64): String {
  const rest = left % 60;
  return `${left / 60}:${rest < 10 ? "0" : ""}${rest}`;
}

// What someone typed as a length: 1 to 999 minutes, or 0 when it isn't one.
export function minutesOf(text: String): i32 {
  if (text.byteLength == 0 || text.byteLength > 3) return 0;
  let minutes: i32 = 0;
  let index: usize = 0;
  while (index < text.byteLength) {
    const digit = text.byteAt(index);
    if (digit < 48 || digit > 57) return 0;
    minutes = minutes * 10 + i32(digit) - 48;
    index = index + 1;
  }
  return minutes;
}

// Whether there's more to a title than spaces.
export function isTitle(text: String): boolean {
  let index: usize = 0;
  while (index < text.byteLength) {
    if (text.byteAt(index) != 32) return true;
    index = index + 1;
  }
  return false;
}
