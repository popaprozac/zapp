import json from "std/json";
import { expect } from "std/test";
import { Queue, Task, clock, isTitle, minute, minutesOf, newTask, none, stepFrom } from "../queue.zs";

const noon: i64 = 1800000000;

function sample(): Queue {
  return Queue({ tasks: Array<Task>(newTask(1, "Intro", 25), newTask(2, "Sam", 10), newTask(3, "Slides", 50)) });
}

function order(in queue: Queue): String {
  let ids = "";
  for (const task of queue.tasks) {
    ids = `${ids}${task.id}`;
  }
  return ids;
}

test "nothing runs until a task starts" {
  let queue = sample();
  expect(queue.current).toEqual(none);
  expect(queue.isUp(noon)).toEqual(false);
  queue.pause(noon);
  queue.extend(5 * minute, noon);
  queue.done(noon);
  queue.skip(noon);
  queue.start(9, noon);
  expect(queue.current).toEqual(none);
  expect(queue.runs()).toEqual(false);
  expect(order(in queue)).toEqual("123");
}

test "a started task counts down" {
  let queue = sample();
  queue.start(2, noon);
  expect(queue.left(2, noon)).toEqual(10 * minute);
  expect(queue.left(2, noon + 3 * minute)).toEqual(7 * minute);
  expect(queue.left(1, noon + 3 * minute)).toEqual(25 * minute);
}

test "starting it again doesn't give it its time back" {
  let queue = sample();
  queue.start(2, noon);
  queue.start(2, noon + 3 * minute);
  expect(queue.left(2, noon + 3 * minute)).toEqual(7 * minute);
}

test "a paused task keeps its time, however long the pause" {
  let queue = sample();
  queue.start(1, noon);
  queue.pause(noon + 5 * minute);
  expect(queue.runs()).toEqual(false);
  expect(queue.left(1, noon + 90 * minute)).toEqual(20 * minute);
  queue.pause(noon + 90 * minute);
  expect(queue.runs()).toEqual(true);
  expect(queue.left(1, noon + 91 * minute)).toEqual(19 * minute);
}

test "starting another keeps the first one's time and place" {
  let queue = sample();
  queue.start(1, noon);
  queue.start(3, noon + 5 * minute);
  expect(queue.current).toEqual(3);
  expect(queue.left(1, noon + 30 * minute)).toEqual(20 * minute);
  expect(order(in queue)).toEqual("123");
}

test "starting another over a paused one runs it" {
  let queue = sample();
  queue.start(1, noon);
  queue.pause(noon + 5 * minute);
  queue.start(2, noon + 6 * minute);
  expect(queue.runs()).toEqual(true);
  expect(queue.left(1, noon + 7 * minute)).toEqual(20 * minute);
  expect(queue.left(2, noon + 7 * minute)).toEqual(9 * minute);
}

test "a task whose time is up waits, also when it ended while the computer slept" {
  let queue = sample();
  queue.start(2, noon);
  expect(queue.isUp(noon + 10 * minute - 1)).toEqual(false);
  expect(queue.isUp(noon + 10 * minute)).toEqual(true);
  const morning = noon + 900 * minute;
  expect(queue.isUp(morning)).toEqual(true);
  expect(queue.left(2, morning)).toEqual(0);
  queue.pause(morning);
  expect(queue.current).toEqual(2);
  expect(order(in queue)).toEqual("123");
}

test "more time adds to what's left, and once it's up counts from now" {
  let queue = sample();
  queue.start(2, noon);
  queue.extend(5 * minute, noon + minute);
  expect(queue.left(2, noon + minute)).toEqual(14 * minute);
  queue.extend(5 * minute, noon + 900 * minute);
  expect(queue.isUp(noon + 900 * minute)).toEqual(false);
  expect(queue.left(2, noon + 901 * minute)).toEqual(4 * minute);
}

test "more time for a paused task leaves it paused" {
  let queue = sample();
  queue.start(2, noon);
  queue.pause(noon + minute);
  queue.extend(5 * minute, noon + 2 * minute);
  expect(queue.runs()).toEqual(false);
  expect(queue.left(2, noon + 60 * minute)).toEqual(14 * minute);
}

test "done takes the task out and starts the first in the queue" {
  let queue = sample();
  queue.start(2, noon);
  queue.done(noon + minute);
  expect(order(in queue)).toEqual("13");
  expect(queue.current).toEqual(1);
  expect(queue.left(1, noon + 2 * minute)).toEqual(24 * minute);
  queue.done(noon + 2 * minute);
  queue.done(noon + 3 * minute);
  expect(queue.tasks.length).toEqual(0);
  expect(queue.current).toEqual(none);
  expect(queue.runs()).toEqual(false);
}

test "skip sends the task to the end with the time it has left" {
  let queue = sample();
  queue.start(1, noon);
  queue.skip(noon + 5 * minute);
  expect(order(in queue)).toEqual("231");
  expect(queue.current).toEqual(2);
  expect(queue.left(1, noon + 60 * minute)).toEqual(20 * minute);
}

test "the only task can't be skipped" {
  let queue = Queue({ tasks: Array<Task>(newTask(1, "Intro", 25)) });
  queue.start(1, noon);
  queue.skip(noon + minute);
  expect(queue.current).toEqual(1);
  expect(queue.left(1, noon + minute)).toEqual(24 * minute);
}

// As the app's settings file keeps it.
function reopened(in queue: Queue): Queue throws String {
  const text = match (attempt json.encode(in queue)) {
    success(written) => copy written;
    failure(error) => "";
  };
  match (attempt json.decode<Queue>(text)) {
    success(read) => return copy read;
    failure(error) => throw "the queue can't be read back";
  }
}

test "a running task goes on while the app is closed" {
  let queue = sample();
  queue.start(2, noon);
  let later = try reopened(in queue);
  later.mend();
  expect(order(in later)).toEqual("123");
  expect(later.left(2, noon + 4 * minute)).toEqual(6 * minute);
  expect(later.isUp(noon + 10 * minute)).toEqual(true);
}

test "a paused task is still paused after the app was closed" {
  let queue = sample();
  queue.start(1, noon);
  queue.pause(noon + 5 * minute);
  let later = try reopened(in queue);
  later.mend();
  expect(later.current).toEqual(1);
  expect(later.runs()).toEqual(false);
  expect(later.left(1, noon + 900 * minute)).toEqual(20 * minute);
}

test "a file whose current task is gone opens with none" {
  let queue = sample();
  queue.start(2, noon);
  queue.current = 9;
  queue.mend();
  expect(queue.current).toEqual(none);
  expect(queue.runs()).toEqual(false);
}

test "the clock pads its seconds" {
  expect(clock(25 * minute)).toEqual("25:00");
  expect(clock(61)).toEqual("1:01");
  expect(clock(59)).toEqual("0:59");
  expect(clock(0)).toEqual("0:00");
}

test "a new task goes to the end with an id of its own, and starts nothing" {
  let queue = sample();
  queue.start(3, noon);
  queue.done(noon);
  queue.add("Plants", 15);
  expect(order(in queue)).toEqual("123");
  expect(queue.left(3, noon)).toEqual(15 * minute);
  expect(queue.current).toEqual(1);
  let empty = Queue({ tasks: Array<Task>() });
  empty.add("First", 10);
  expect(order(in empty)).toEqual("1");
  expect(empty.current).toEqual(none);
}

test "a new title leaves the time a task has left, and a new length gives it all of it" {
  let queue = sample();
  queue.start(1, noon);
  queue.start(2, noon + 5 * minute);
  queue.change(1, "Opening", 25, noon);
  expect(queue.tasks[0].title).toEqual("Opening");
  expect(queue.left(1, noon)).toEqual(20 * minute);
  queue.change(1, "Opening", 50, noon);
  expect(queue.left(1, noon)).toEqual(50 * minute);
}

test "a new length for a running task counts from now" {
  let queue = sample();
  queue.start(2, noon);
  queue.change(2, "Sam", 25, noon + 4 * minute);
  expect(queue.left(2, noon + 5 * minute)).toEqual(24 * minute);
}

test "a removed task leaves the current one alone" {
  let queue = sample();
  queue.start(2, noon);
  queue.remove(1, noon);
  expect(order(in queue)).toEqual("23");
  expect(queue.current).toEqual(2);
  queue.remove(2, noon);
  expect(order(in queue)).toEqual("3");
  expect(queue.current).toEqual(3);
}

test "a length is 1 to 999 minutes" {
  expect(minutesOf("25")).toEqual(25);
  expect(minutesOf("999")).toEqual(999);
  expect(minutesOf("0")).toEqual(0);
  expect(minutesOf("")).toEqual(0);
  expect(minutesOf("1000")).toEqual(0);
  expect(minutesOf("-5")).toEqual(0);
  expect(minutesOf("1h")).toEqual(0);
}

test "spaces aren't a title" {
  expect(isTitle("")).toEqual(false);
  expect(isTitle("  ")).toEqual(false);
  expect(isTitle(" a")).toEqual(true);
}

test "a task moves among those that wait" {
  let queue = sample();
  queue.move(1, 2);
  expect(order(in queue)).toEqual("231");
  queue.move(1, 0);
  expect(order(in queue)).toEqual("123");
  queue.move(1, 1);
  expect(order(in queue)).toEqual("213");
  queue.move(2, 99);
  expect(order(in queue)).toEqual("132");
  queue.move(9, 0);
  expect(order(in queue)).toEqual("132");
}

test "the current task keeps its place and its time as others move, and can't be moved" {
  let queue = sample();
  queue.start(2, noon);
  queue.move(3, 0);
  expect(order(in queue)).toEqual("321");
  expect(queue.left(2, noon + minute)).toEqual(9 * minute);
  queue.move(2, 0);
  expect(order(in queue)).toEqual("321");
}

test "the current task isn't among those that wait" {
  let queue = sample();
  queue.start(2, noon);
  const waiting = queue.waiting();
  expect(waiting.length).toEqual(2);
  expect(waiting[0]).toEqual(1);
  expect(waiting[1]).toEqual(3);
}

test "an arrow key enters at the end it comes from, goes on past what shows, and stops at the ends" {
  expect(stepFrom(Option.none, true, 4, 6, 7)).toEqual(4);
  expect(stepFrom(Option.none, false, 4, 6, 7)).toEqual(6);
  expect(stepFrom(Option.some(3), true, 0, 3, 7)).toEqual(4);
  expect(stepFrom(Option.some(4), false, 4, 6, 7)).toEqual(3);
  expect(stepFrom(Option.some(6), true, 4, 6, 7)).toEqual(6);
  expect(stepFrom(Option.some(0), false, 0, 3, 7)).toEqual(0);
}

test "a task's time being up is told once, and again after more time" {
  let queue = sample();
  expect(queue.rings(0, noon)).toEqual(false);
  queue.start(2, noon);
  expect(queue.rings(0, noon + 9 * minute)).toEqual(false);
  const late = noon + 60 * minute;   // the computer slept
  expect(queue.rings(0, late)).toEqual(true);
  const told = queue.endsAt;
  expect(queue.rings(told, late + 1)).toEqual(false);
  queue.extend(5 * minute, late);
  expect(queue.rings(told, late + 1)).toEqual(false);
  expect(queue.rings(told, late + 5 * minute)).toEqual(true);
}
