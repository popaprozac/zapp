import { expect } from "std/test";
import { thread } from "std/thread";
import { Memo, Provision, Runtime, RuntimeOptions, Scheduler, Scope, provided } from "../src/signals.zs";

// Closures stored in the runtime own their captures, so tests record through
// a shared class instead of a local.
class Log {
  entries: Array<i32>;

  static function create(): Log {
    return new Log({ entries: Array<i32>() });
  }

  function add(inout this, entry: i32): void {
    this.entries.push(entry);
  }

  function count(): usize {
    return this.entries.length;
  }

  function last(): i32 {
    return this.entries[this.entries.length - 1];
  }

  function at(index: usize): i32 {
    return this.entries[index];
  }
}

// Counts flush requests.
class CountingScheduler implements Scheduler {
  log: Log;

  function requestFlush(): void {
    let log = this.log;
    log.add(1);
  }
}

struct Note {
  title: String;
  pinned: boolean;
}

function manual(): Runtime on thread.main {
  return new Runtime(RuntimeOptions());
}

test "writes are batched until flush" on thread.main {
  const rt = manual();
  const count = rt.signal(1);
  count.set(2);
  expect(count.get()).toEqual(1);
  rt.flush();
  expect(count.get()).toEqual(2);
}

test "the last write before a flush wins" on thread.main {
  const rt = manual();
  const count = rt.signal(1);
  count.set(2);
  count.set(3);
  rt.flush();
  expect(count.get()).toEqual(3);
}

test "updates apply in order at flush" on thread.main {
  const rt = manual();
  const count = rt.signal(1);
  count.update((in current: i32): i32 => current + 1);
  count.update((in current: i32): i32 => current * 10);
  expect(count.get()).toEqual(1);
  rt.flush();
  expect(count.get()).toEqual(20);
}

test "a memo follows its signals after flush" on thread.main {
  const rt = manual();
  const count = rt.signal(2);
  const doubled = rt.memo(move (): i32 => count.get() * 2);
  expect(doubled.get()).toEqual(4);
  count.set(5);
  expect(doubled.get()).toEqual(4);
  rt.flush();
  expect(doubled.get()).toEqual(10);
}

test "an effect runs at flush and again when what it read changes" on thread.main {
  const rt = manual();
  const log = Log.create();
  const count = rt.signal(1);
  const other = rt.signal(0);
  const view = rt.root(move (): void => {
    rt.effect(move (): void => log.add(count.get()));
  });
  expect(log.count()).toEqual(0);
  rt.flush();
  expect(log.count()).toEqual(1);
  count.set(2);
  rt.flush();
  expect(log.count()).toEqual(2);
  expect(log.last()).toEqual(2);
  other.set(9);
  rt.flush();
  expect(log.count()).toEqual(2);
  view.dispose();
}

test "a diamond runs its effect once with consistent values" on thread.main {
  const rt = manual();
  const log = Log.create();
  const base = rt.signal(1);
  const left = rt.memo(move (): i32 => base.get() + 1);
  const right = rt.memo(move (): i32 => base.get() * 10);
  const view = rt.root(move (): void => {
    rt.effect(move (): void => log.add(left.get() + right.get()));
  });
  rt.flush();
  base.set(2);
  rt.flush();
  expect(log.count()).toEqual(2);
  expect(log.at(0)).toEqual(12);
  expect(log.at(1)).toEqual(23);
  view.dispose();
}

test "signalWith skips a write of an equal value" on thread.main {
  const rt = manual();
  const log = Log.create();
  const count = rt.signalWith(1, (in previous: i32, in next: i32): boolean => previous == next);
  const view = rt.root(move (): void => {
    rt.effect(move (): void => log.add(count.get()));
  });
  rt.flush();
  count.set(1);
  rt.flush();
  expect(log.count()).toEqual(1);
  view.dispose();
}

test "memoWith stops propagation at an equal value" on thread.main {
  const rt = manual();
  const log = Log.create();
  const count = rt.signal(1);
  const parity = rt.memoWith(
    move (): i32 => count.get() % 2,
    (in previous: i32, in next: i32): boolean => previous == next
  );
  const view = rt.root(move (): void => {
    rt.effect(move (): void => log.add(parity.get()));
  });
  rt.flush();
  count.set(3);
  rt.flush();
  expect(log.count()).toEqual(1);
  count.set(4);
  rt.flush();
  expect(log.count()).toEqual(2);
  expect(log.last()).toEqual(0);
  view.dispose();
}

test "disposing a root stops its effects and runs cleanups newest first" on thread.main {
  const rt = manual();
  const log = Log.create();
  const count = rt.signal(1);
  const view = rt.root(move (): void => {
    rt.onCleanup(move (): void => log.add(100));
    rt.effect(move (): void => {
      count.get();
      rt.onCleanup(move (): void => log.add(200));
    });
  });
  rt.flush();
  view.dispose();
  expect(log.count()).toEqual(2);
  expect(log.at(0)).toEqual(200);
  expect(log.at(1)).toEqual(100);
  count.set(2);
  rt.flush();
  expect(log.count()).toEqual(2);
}

test "a re-run disposes what the previous run created" on thread.main {
  const rt = manual();
  const log = Log.create();
  const count = rt.signal(1);
  const view = rt.root(move (): void => {
    rt.effect(move (): void => {
      const seen = count.get();
      rt.onCleanup(move (): void => log.add(seen));
    });
  });
  rt.flush();
  count.set(2);
  rt.flush();
  expect(log.count()).toEqual(1);
  expect(log.at(0)).toEqual(1);
  view.dispose();
  expect(log.last()).toEqual(2);
}

test "untrack reads without subscribing" on thread.main {
  const rt = manual();
  const log = Log.create();
  const tracked = rt.signal(1);
  const ignored = rt.signal(10);
  const view = rt.root(move (): void => {
    rt.effect(move (): void => {
      log.add(tracked.get() + rt.untrack(move (): i32 => ignored.get()));
    });
  });
  rt.flush();
  ignored.set(20);
  rt.flush();
  expect(log.count()).toEqual(1);
  tracked.set(2);
  rt.flush();
  expect(log.last()).toEqual(22);
  view.dispose();
}

test "dependencies follow the branch the last run took" on thread.main {
  const rt = manual();
  const log = Log.create();
  const useLeft = rt.signal(1);
  const left = rt.signal(10);
  const right = rt.signal(20);
  const view = rt.root(move (): void => {
    rt.effect(move (): void => {
      if (useLeft.get() == 1) log.add(left.get());
      else log.add(right.get());
    });
  });
  rt.flush();
  useLeft.set(0);
  rt.flush();
  expect(log.last()).toEqual(20);
  left.set(11);
  rt.flush();
  expect(log.count()).toEqual(2);
  right.set(21);
  rt.flush();
  expect(log.last()).toEqual(21);
  view.dispose();
}

test "a write from an effect is applied in the same flush" on thread.main {
  const rt = manual();
  const source = rt.signal(1);
  const mirror = rt.signal(0);
  const view = rt.root(move (): void => {
    rt.effect(move (): void => mirror.set(source.get()));
  });
  rt.flush();
  expect(mirror.get()).toEqual(1);
  source.set(5);
  rt.flush();
  expect(mirror.get()).toEqual(5);
  view.dispose();
}

test "the scheduler is asked once per batch of writes" on thread.main {
  const log = Log.create();
  const rt = new Runtime(RuntimeOptions({
    scheduler: new CountingScheduler({ log: log }),
  }));
  const count = rt.signal(1);
  count.set(2);
  count.set(3);
  expect(log.count()).toEqual(1);
  rt.flush();
  count.set(4);
  expect(log.count()).toEqual(2);
}

test "struct values with owned fields copy out and replace on flush" on thread.main {
  const rt = manual();
  const note = rt.signalWith(
    Note({ title: "Draft", pinned: false }),
    (in previous: Note, in next: Note): boolean => previous.title == next.title && previous.pinned == next.pinned
  );
  const title = rt.memo(move (): String => {
    const current = note.get();
    return copy current.title;
  });
  note.update((in current: Note): Note => Note({ title: copy current.title, pinned: true }));
  note.set(Note({ title: "Published", pinned: true }));
  rt.flush();
  const current = note.get();
  expect(current.title).toEqual("Published");
  expect(current.pinned).toEqual(true);
  const derived = title.get();
  expect(derived).toEqual("Published");
}

struct Size {
  points: i32;
}

test "context finds the innermost provided value of its type, else the fallback" on thread.main {
  const rt = new Runtime(RuntimeOptions());
  const log = Log.create();
  const outside = rt.context(i32(0));
  const logs = log;
  rt.provide(Array<Provision>(provided(i32(1)), provided(Size({ points: 12 }))), move (): void => {
    let into = logs;
    into.add(rt.context(i32(0)));
    const size = rt.context(Size({ points: 0 }));
    into.add(size.points);
    const inner = logs;
    rt.provide(Array<Provision>(provided(i32(2))), move (): void => {
      let entry = inner;
      entry.add(rt.context(i32(0)));
      const kept = rt.context(Size({ points: 0 }));
      entry.add(kept.points);
    });
    into.add(rt.context(i32(0)));
  });
  expect(outside).toEqual(0);
  expect(rt.context(i32(0))).toEqual(0);
  expect(log.count()).toEqual(5);
  expect(log.at(0)).toEqual(1);
  expect(log.at(1)).toEqual(12);
  expect(log.at(2)).toEqual(2);
  expect(log.at(3)).toEqual(12);
  expect(log.at(4)).toEqual(1);
}

// Carries what a body made out of it.
class Holder {
  saved: Option<Scope>;
  memo: Option<Memo<i32>>;
}

test "an effect and a memo see the context they were created in whenever they run" on thread.main {
  const rt = new Runtime(RuntimeOptions());
  const count = rt.signal(i32(0));
  const log = Log.create();
  const holder = new Holder({ saved: Option.none, memo: Option.none });
  const reads = count;
  const logs = log;
  const holds = holder;
  rt.provide(Array<Provision>(provided(i32(10))), move (): void => {
    const effectReads = reads;
    const into = logs;
    rt.effect(move (): void => {
      let entry = into;
      entry.add(effectReads.get() + rt.context(i32(0)));
    });
    const memoReads = reads;
    let kept = holds;
    kept.memo = Option.some(rt.memo(move (): i32 => memoReads.get() + rt.context(i32(0))));
  });
  rt.flush();
  count.set(5);
  rt.flush();
  expect(log.count()).toEqual(2);
  expect(log.at(0)).toEqual(10);
  expect(log.at(1)).toEqual(15);
  match (holder.memo) {
    some(total) => expect(total.get()).toEqual(15);
    none => expect(true).toEqual(false);
  }
  expect(rt.context(i32(0))).toEqual(0);
}

test "a scope saved with currentScope gives its values to within, later" on thread.main {
  const rt = new Runtime(RuntimeOptions());
  const log = Log.create();
  const holder = new Holder({ saved: Option.none, memo: Option.none });
  const holds = holder;
  rt.provide(Array<Provision>(provided(i32(7))), move (): void => {
    let kept = holds;
    kept.saved = Option.some(rt.currentScope());
  });
  expect(rt.context(i32(0))).toEqual(0);
  const logs = log;
  match (holder.saved) {
    some(saved) => rt.within(saved, move (): void => {
      let into = logs;
      into.add(rt.context(i32(0)));
    });
    none => {}
  }
  expect(log.count()).toEqual(1);
  expect(log.at(0)).toEqual(7);
  expect(rt.context(i32(0))).toEqual(0);
}
