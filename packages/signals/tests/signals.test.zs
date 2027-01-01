import { expect } from "std/test";
import { Channel, OneshotSender, Receiver } from "std/channel";
import { thread } from "std/thread";
import { AsyncMemo, BoundaryKind, Memo, NotReady, Owner, Runtime, RuntimeOptions, Scheduler, Signal, read } from "../src/signals.zs";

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

// Keeps a nested root alive past the body that made it, as a view keeps
// what it mounts.
class Kept {
  owners: Array<Owner>;
}

// Keeps a signal alive past the root that made it.
class Reach {
  signals: Array<Signal<i32>>;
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

@thread(main)
function manual(): Runtime {
  return new Runtime(RuntimeOptions());
}

@thread(main)
test "writes are batched until flush" {
  const rt = manual();
  const count = rt.signal(1);
  count.set(2);
  expect(count.get()).toEqual(1);
  rt.flush();
  expect(count.get()).toEqual(2);
}

@thread(main)
test "the last write before a flush wins" {
  const rt = manual();
  const count = rt.signal(1);
  count.set(2);
  count.set(3);
  rt.flush();
  expect(count.get()).toEqual(3);
}

@thread(main)
test "updates apply in order at flush" {
  const rt = manual();
  const count = rt.signal(1);
  count.update((in current: i32): i32 => current + 1);
  count.update((in current: i32): i32 => current * 10);
  expect(count.get()).toEqual(1);
  rt.flush();
  expect(count.get()).toEqual(20);
}

@thread(main)
test "a memo follows its signals after flush" {
  const rt = manual();
  const count = rt.signal(2);
  const doubled = rt.memo(move (): i32 => count.get() * 2);
  expect(doubled.get()).toEqual(4);
  count.set(5);
  expect(doubled.get()).toEqual(4);
  rt.flush();
  expect(doubled.get()).toEqual(10);
}

@thread(main)
test "read gives a signal's or memo's value, followed by an effect, and a plain value as is" {
  const rt = manual();
  const log = Log.create();
  const count = rt.signal(1);
  const doubled = rt.memo(move (): i32 => count.get() * 2);
  const view = rt.root(move (): void => {
    rt.effect(move (): void => log.add(read(count) + read(doubled) + read(100)));
  });
  rt.flush();
  expect(log.last()).toEqual(103);
  count.set(2);
  rt.flush();
  expect(log.count()).toEqual(2);
  expect(log.last()).toEqual(106);
}

@thread(main)
test "an effect runs at flush and again when what it read changes" {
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

@thread(main)
test "a diamond runs its effect once with consistent values" {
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

@thread(main)
test "a signal with equals skips a write of an equal value" {
  const rt = manual();
  const log = Log.create();
  const count = rt.signal(1, (in previous: i32, in next: i32): boolean => previous == next);
  const view = rt.root(move (): void => {
    rt.effect(move (): void => log.add(count.get()));
  });
  rt.flush();
  count.set(1);
  rt.flush();
  expect(log.count()).toEqual(1);
  view.dispose();
}

@thread(main)
test "a memo with equals stops propagation at an equal value" {
  const rt = manual();
  const log = Log.create();
  const count = rt.signal(1);
  const parity = rt.memo(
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

@thread(main)
test "a computed signal keeps a write, which doesn't run its compute, until what the compute read changes" {
  const rt = manual();
  const runs = Log.create();
  const list = rt.signal(1);
  const pick = rt.signal(move (in previous: Option<i32>): i32 => {
    runs.add(1);
    list.get();
    return 0;
  });
  pick.set(3);
  expect(pick.get()).toEqual(0);   // queued, as in any signal
  rt.flush();
  expect(pick.get()).toEqual(3);
  rt.flush();
  expect(pick.get()).toEqual(3);
  expect(runs.count()).toEqual(1);
  list.set(2);
  rt.flush();
  expect(pick.get()).toEqual(0);   // reset, to the value it gave before too
}

@thread(main)
test "a computed signal's compute needs no previous value" {
  const rt = manual();
  const list = rt.signal(1);
  const pick = rt.signal(move (): i32 => list.get() * 10);
  pick.set(5);
  rt.flush();
  expect(pick.get()).toEqual(5);
  list.set(2);
  rt.flush();
  expect(pick.get()).toEqual(20);
}

@thread(main)
test "a computed signal's compute wins over a write in the same flush, whichever came first, and an effect sees only that" {
  const rt = manual();
  const log = Log.create();
  const list = rt.signal(1);
  const tens = rt.memo(move (): i32 => list.get() * 10);
  const pick = rt.signal(move (in previous: Option<i32>): i32 => tens.get());
  const view = rt.root(move (): void => {
    rt.effect(move (): void => log.add(pick.get()));
  });
  rt.flush();
  list.set(2);
  pick.set(99);
  rt.flush();
  pick.set(99);
  list.set(3);
  rt.flush();
  expect(log.count()).toEqual(3);
  expect(log.at(1)).toEqual(20);
  expect(log.at(2)).toEqual(30);
  view.dispose();
}

@thread(main)
test "a computed signal's compute can keep the previous value, a write from the same flush included" {
  const rt = manual();
  const last = rt.signal(3);
  const pick = rt.signal(move (in previous: Option<i32>): i32 => {
    const kept = previous ?? 1;
    return kept <= last.get() ? kept : 0;
  });
  expect(pick.get()).toEqual(1);   // none the first time
  pick.set(2);
  rt.flush();
  last.set(2);
  rt.flush();
  expect(pick.get()).toEqual(2);
  last.set(1);
  rt.flush();
  expect(pick.get()).toEqual(0);
  pick.set(5);
  last.set(6);
  rt.flush();
  expect(pick.get()).toEqual(5);
}

@thread(main)
test "a write or update after a computed signal's reset that nothing has read yet applies to the reset value" {
  const rt = manual();
  const list = rt.signal(1);
  const pick = rt.signal(move (in previous: Option<i32>): i32 => list.get());
  list.set(2);
  rt.flush();
  pick.set(7);
  rt.flush();
  expect(pick.get()).toEqual(7);
  list.set(3);
  rt.flush();
  pick.update((in current: i32): i32 => current + 100);
  rt.flush();
  expect(pick.get()).toEqual(103);
}

@thread(main)
test "an effect that writes a computed signal when what it reads changes has the last word" {
  const rt = manual();
  const list = rt.signal(1);
  const pick = rt.signal(move (in previous: Option<i32>): i32 => list.get());
  const view = rt.root(move (): void => {
    rt.effect(move (): void => {
      if (list.get() == 2) pick.set(50);
    });
  });
  rt.flush();
  list.set(2);
  rt.flush();
  expect(pick.get()).toEqual(50);
  view.dispose();
}

@thread(main)
test "one computed signal over another resets in the same flush, and an effect never sees a mix" {
  const rt = manual();
  const log = Log.create();
  const country = rt.signal(1);
  const state = rt.signal(move (in previous: Option<i32>): i32 => country.get() * 10);
  const city = rt.signal(move (in previous: Option<i32>): i32 => state.get() * 10);
  const view = rt.root(move (): void => {
    rt.effect(move (): void => log.add(state.get() * 1000 + city.get()));
  });
  rt.flush();
  city.set(7);
  rt.flush();
  state.set(15);
  rt.flush();
  city.set(8);
  country.set(2);
  rt.flush();
  expect(log.count()).toEqual(4);
  expect(log.at(1)).toEqual(10007);
  expect(log.at(2)).toEqual(15150);
  expect(log.at(3)).toEqual(20200);
  view.dispose();
}

@thread(main)
test "a computed signal over an async value resets when it resolves, and its compute keeps the pick when it fails" {
  const rt = manual();
  const list = rt.asyncValue<i32>();
  const pick = rt.signal(move (in previous: Option<i32>): i32 => {
    const loaded = attempt list.get();
    match (loaded) {
      success(first) => return first;
      failure(_) => return previous ?? -1;
    }
  });
  expect(pick.get()).toEqual(-1);
  list.resolve(20);
  rt.flush();
  expect(pick.get()).toEqual(20);
  pick.set(21);
  rt.flush();
  list.fail("offline");
  rt.flush();
  expect(pick.get()).toEqual(21);
}

@thread(main)
test "a computed signal stops resetting when its owner goes, and still takes writes" {
  const rt = manual();
  const list = rt.signal(1);
  const reach = new Reach({ signals: Array<Signal<i32>>() });
  const view = rt.root(move (): void => {
    let kept = reach;
    kept.signals.push(rt.signal(move (in previous: Option<i32>): i32 => list.get()));
  });
  const pick = reach.signals[0];
  view.dispose();
  list.set(2);
  rt.flush();
  expect(pick.get()).toEqual(1);
  pick.set(9);
  rt.flush();
  expect(pick.get()).toEqual(9);
}

@thread(main)
test "disposing a root stops its effects and runs cleanups newest first" {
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

@thread(main)
test "a re-run disposes what the previous run created" {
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

@thread(main)
test "untrack reads without subscribing" {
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

@thread(main)
test "dependencies follow the branch the last run took" {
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

@thread(main)
test "a watch hears each change with the value before, not the first value, until its owner goes" {
  const rt = manual();
  const names = rt.signal(Array<String>("a"));
  const count = rt.signal(1);
  const other = rt.signal(7);
  const log = rt.signal("");
  const list = names;
  const doubled = rt.memo(move (): i32 => count.get() * 2);
  const heard = log;
  const view = rt.root(move (): void => {
    rt.watch(move (): Array<String> => list.get(), move (previous: Array<String>, next: Array<String>): void => heard.set(`${previous.length} names, then ${next.length}`));
    rt.watch(move (): i32 => doubled.get(), move (previous: i32, next: i32): void => heard.set(`${previous}, then ${next}, at ${other.get()}`));
  });
  rt.flush();
  expect(log.get()).toEqual("");
  names.set(Array<String>("a", "b"));
  rt.flush();
  expect(log.get()).toEqual("1 names, then 2");
  count.set(2);
  rt.flush();
  expect(log.get()).toEqual("2, then 4, at 7");
  other.set(8);   // only `heard` reads it
  rt.flush();
  expect(log.get()).toEqual("2, then 4, at 7");
  count.set(2);   // the same value again
  rt.flush();
  expect(log.get()).toEqual("4, then 4, at 8");
  view.dispose();
  count.set(3);
  rt.flush();
  expect(log.get()).toEqual("4, then 4, at 8");
}

@thread(main)
test "a watch with equals below it hears only another value, and one that loads starts at what it loaded" {
  const rt = manual();
  const count = rt.signal(1, (in previous: i32, in next: i32): boolean => previous == next);
  const loaded = rt.asyncValue<i32>();
  const calls = rt.signal(0);
  const heard = calls;
  const answer = loaded;
  rt.watch(move (): i32 => count.get(), move (previous: i32, next: i32): void => heard.update((in all: i32): i32 => all + 1));
  rt.watch(move (): i32 throws NotReady => try answer.get(), move (previous: i32, next: i32): void => heard.update((in all: i32): i32 => all + 10));
  rt.flush();
  count.set(1);
  rt.flush();
  expect(calls.get()).toEqual(0);
  count.set(2);
  loaded.resolve(5);
  rt.flush();
  expect(calls.get()).toEqual(1);
  loaded.resolve(6);
  rt.flush();
  expect(calls.get()).toEqual(11);
}

@thread(main)
test "a write from an effect is applied in the same flush" {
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

@thread(main)
test "what an effect writes between holdWrites and releaseWrites waits for the next flush, in order" {
  const requests = Log.create();
  const seen = Log.create();
  const rt = new Runtime(RuntimeOptions({
    scheduler: new CountingScheduler({ log: requests }),
  }));
  const asked = rt.signal(0);
  const held = rt.signal(0);
  const plain = rt.signal(0);
  const view = rt.root(move (): void => {
    rt.effect(move (): void => seen.add(held.get() * 10 + plain.get()));
    rt.watch<i32>(move () => asked.get(), move (before: i32, now: i32): void => {
      held.set(7);
      rt.holdWrites();
      held.set(now);
      held.update((in current: i32): i32 => current + 1);
      rt.releaseWrites();
      plain.set(now);
    });
  });
  rt.flush();
  // Outside a flush they change nothing.
  rt.holdWrites();
  asked.set(1);
  rt.releaseWrites();
  expect(requests.count()).toEqual(2);
  rt.flush();
  expect(seen.last()).toEqual(71);
  expect(requests.count()).toEqual(3);   // the held writes ask once
  rt.flush();
  expect(seen.last()).toEqual(21);
  expect(seen.count()).toEqual(3);
  expect(requests.count()).toEqual(3);
  view.dispose();
}

@thread(main)
test "the scheduler is asked once per batch of writes" {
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

@thread(main)
test "struct values with owned fields copy out and replace on flush" {
  const rt = manual();
  const note = rt.signal(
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

@thread(main)
test "an effect that reads an unready value waits, then runs when it is ready" {
  const rt = manual();
  const log = Log.create();
  const total = rt.asyncValue<i32>();
  const count = rt.signal(1);
  rt.effect(move (): void => log.add(count.get() + try total.get()));
  rt.flush();
  expect(log.count()).toEqual(0);
  count.set(2);  // read before the throw, so tracked: the effect runs and waits again
  rt.flush();
  expect(log.count()).toEqual(0);
  total.resolve(40);
  rt.flush();
  expect(log.count()).toEqual(1);
  expect(log.last()).toEqual(42);
  total.fail("offline");
  rt.flush();
  expect(log.count()).toEqual(1);
  total.resolve(10);
  rt.flush();
  expect(log.count()).toEqual(2);
  expect(log.last()).toEqual(12);
}

@thread(main)
test "an async value's state tracks loading, ready, and failed without throwing" {
  const rt = manual();
  const log = Log.create();
  const user = rt.asyncValue<String>();
  rt.effect(move (): void => {
    const current = user.state();
    match (current) {
      loading => log.add(0);
      ready => log.add(1);
      failed(_) => log.add(2);
    }
  });
  rt.flush();
  user.resolve("Ada");
  rt.flush();
  user.fail("offline");
  rt.flush();
  expect(log.count()).toEqual(3);
  expect(log.at(0)).toEqual(0);
  expect(log.at(1)).toEqual(1);
  expect(log.at(2)).toEqual(2);
  const outcome = attempt user.get();
  match (outcome) {
    success(_) => expect(true).toEqual(false);
    failure(reason) => match (reason) {
      failed(text) => expect(text).toEqual("offline");
      loading => expect(true).toEqual(false);
    }
  }
}

@thread(main)
test "an async memo over an unready value is pending, then derives once it resolves" {
  const rt = manual();
  const values = Log.create();
  const runs = Log.create();
  const total = rt.asyncValue<i32>();
  const count = rt.signal(1);
  const sum = rt.asyncMemo(move (): i32 => count.get() + try total.get());
  rt.effect(move (): void => values.add(try sum.get()));
  rt.effect(move (): void => {
    const status = sum.state();   // read only to subscribe
    runs.add(1);
  });
  rt.flush();
  expect(values.count()).toEqual(0);
  expect(runs.count()).toEqual(1);
  count.set(2);   // still loading: no change for readers, so neither effect runs
  rt.flush();
  expect(values.count()).toEqual(0);
  expect(runs.count()).toEqual(1);
  total.resolve(40);
  rt.flush();
  expect(values.last()).toEqual(42);
  expect(runs.count()).toEqual(2);
  count.set(3);
  rt.flush();
  expect(values.last()).toEqual(43);
  expect(values.count()).toEqual(2);
}

@thread(main)
test "a failure flows through an async memo with its reason" {
  const rt = manual();
  const user = rt.asyncValue<String>();
  const greeting = rt.asyncMemo(move (): String => `Hi ${try user.get()}`);
  const loud = rt.asyncMemo(move (): String => `${try greeting.get()}!`);
  user.fail("offline");
  rt.flush();
  const failed = attempt loud.get();
  match (failed) {
    success(_) => expect(true).toEqual(false);
    failure(reason) => match (reason) {
      failed(text) => expect(text).toEqual("offline");
      loading => expect(true).toEqual(false);
    }
  }
  user.resolve("Ada");
  rt.flush();
  const ready = attempt loud.get();
  match (ready) {
    success(text) => expect(text).toEqual("Hi Ada!");
    failure(_) => expect(true).toEqual(false);
  }
}

@thread(main)
test "an async memo over plain values is ready at once" {
  const rt = manual();
  const count = rt.signal(2);
  const doubled = rt.asyncMemo(move (): i32 => count.get() * 2);
  const status = doubled.state();
  match (status) {
    ready => {}
    loading => expect(true).toEqual(false);
    failed(_) => expect(true).toEqual(false);
  }
  const value = attempt doubled.get();
  match (value) {
    success(number) => expect(number).toEqual(4);
    failure(_) => expect(true).toEqual(false);
  }
}

// The failure reason, or "" for none.
function reasonOf(found: Option<String>): String {
  match (found) {
    some(reason) => return reason;
    none => return "";
  }
}

@thread(main)
test "isLoading and failure read an async value and memo without throwing" {
  const rt = manual();
  const user = rt.asyncValue<String>();
  const greeting = rt.asyncMemo(move (): String => `Hi ${try user.get()}`);
  expect(user.isLoading()).toEqual(true);
  expect(greeting.isLoading()).toEqual(true);
  expect(reasonOf(greeting.failure())).toEqual("");
  user.fail("offline");
  rt.flush();
  expect(greeting.isLoading()).toEqual(false);
  expect(reasonOf(greeting.failure())).toEqual("offline");
  user.resolve("Ada");
  rt.flush();
  expect(greeting.isLoading()).toEqual(false);
  expect(reasonOf(user.failure())).toEqual("");
}

// Answers loads when the test says, oldest first; "" fails one.
@thread(main)
class Server {
  asked: i32;
  answered: usize;
  waiting: Array<OneshotSender<String>>;

  static function create(): Server {
    return new Server({ asked: 0, answered: 0, waiting: Array<OneshotSender<String>>() });
  }

  function hold(inout this, sender: OneshotSender<String>): void {
    this.asked = this.asked + 1;
    this.waiting.push(sender);
  }

  // Whether the load was still there to hear it. z test doesn't run main's
  // loop, and starting any load on the runtime runs the ones that can go on.
  function answer(inout this, rt: Runtime, text: String): boolean {
    const next = this.answered;
    this.answered = next + 1;
    const sent = attempt this.waiting[next].send(move text);
    const turn = rt.memo((): i32 => 0, async move (none: i32): i32 throws NotReady => {
      if (none == 0) throw NotReady.loading;
      return none;
    });
    match (sent) {
      success => return true;
      failure(_) => return false;
    }
  }
}

@thread(main)
async function ask(server: Server, place: String): String throws NotReady {
  const { sender, receiver } = Channel<String>.oneshot();
  server.hold(sender);
  const got = await receiver.receive();
  const text = match (got) {
    some(answer) => answer;
    none => "";
  };
  if (text == "") throw NotReady.failed(`no answer for ${place}`);
  return `${text} in ${place}`;
}

// What an async memo shows: its value, its failure, or "loading".
@thread(main)
function shown(memo: AsyncMemo<String>): String {
  const outcome = attempt memo.get();
  match (outcome) {
    success(text) => return text;
    failure(reason) => match (reason) {
      loading => return "loading";
      failed(text) => return `failed: ${text}`;
    }
  }
}

@thread(main)
test "a load gets its source's value, and shows what it returns at the next flush" {
  const rt = manual();
  const server = Server.create();
  const place = rt.signal("Ohio");
  const cities = rt.memo(move () => place.get(), async move (name: String): String throws NotReady => try await ask(server, name));
  expect(shown(cities)).toEqual("loading");
  expect(server.answer(rt, "Columbus")).toEqual(true);
  expect(shown(cities)).toEqual("loading");   // queued, like any write
  rt.flush();
  expect(shown(cities)).toEqual("Columbus in Ohio");
}

@thread(main)
async function greet(name: String): String {
  return `Hi ${name}`;
}

@thread(main)
test "a load that can't fail needs no throws, whether it awaits or not" {
  const rt = manual();
  const name = rt.signal("Ada");
  const greeting = rt.memo(move () => name.get(), async move (who) => await greet(who));
  const shout = rt.memo(move () => name.get(), async move (who: String): String => `${who}!`);
  rt.flush();
  expect(shown(greeting)).toEqual("Hi Ada");
  expect(shown(shout)).toEqual("Ada!");
  name.set("Lin");
  rt.flush();
  expect(shown(greeting)).toEqual("loading");
  expect(shown(shout)).toEqual("loading");
  rt.flush();
  expect(shown(greeting)).toEqual("Hi Lin");
  expect(shown(shout)).toEqual("Lin!");
}

@thread(main)
test "a load's source and result can be different types" {
  const rt = manual();
  const server = Server.create();
  const person = rt.signal(usize(2));
  const name = rt.memo(move () => person.get(), async move (index: usize): String throws NotReady => try await ask(server, `room ${index}`));
  expect(server.answer(rt, "Ada")).toEqual(true);
  rt.flush();
  expect(shown(name)).toEqual("Ada in room 2");
}

@thread(main)
test "a changed source cancels the load still running and starts another" {
  const rt = manual();
  const server = Server.create();
  const place = rt.signal("Ohio");
  const cities = rt.memo(move () => place.get(), async move (name: String): String throws NotReady => try await ask(server, name));
  const seen = Log.create();
  rt.effect(move (): void => {
    const text = try cities.get();
    seen.add(i32(text.byteLength));
  });
  rt.flush();
  place.set("Iowa");
  rt.flush();
  expect(server.asked).toEqual(2);
  const late = server.answer(rt, "Columbus");   // Ohio's, for nobody
  rt.flush();
  expect(shown(cities)).toEqual("loading");
  expect(seen.count()).toEqual(0);
  expect(server.answer(rt, "Ames")).toEqual(true);
  rt.flush();
  expect(shown(cities)).toEqual("Ames in Iowa");
  expect(seen.count()).toEqual(1);
}

@thread(main)
test "an answer queued before its source changes isn't shown after" {
  const rt = manual();
  const server = Server.create();
  const place = rt.signal("Ohio");
  const cities = rt.memo(move () => place.get(), async move (name: String): String throws NotReady => try await ask(server, name));
  expect(server.answer(rt, "Columbus")).toEqual(true);   // queued first
  place.set("Iowa");
  rt.flush();
  expect(shown(cities)).toEqual("loading");
  rt.flush();
  expect(shown(cities)).toEqual("loading");
  expect(server.answer(rt, "Ames")).toEqual(true);
  rt.flush();
  expect(shown(cities)).toEqual("Ames in Iowa");
}

@thread(main)
test "an answer still queued when its load is replaced is dropped" {
  const rt = manual();
  const server = Server.create();
  const place = rt.signal("Ohio");
  const cities = rt.memo(move () => place.get(), async move (name: String): String throws NotReady => try await ask(server, name));
  place.set("Iowa");
  rt.flush();   // nothing reads the memo, so Ohio's load goes on
  expect(server.asked).toEqual(1);
  expect(server.answer(rt, "Columbus")).toEqual(true);
  expect(shown(cities)).toEqual("loading");   // this read starts Iowa's
  expect(server.asked).toEqual(2);
  rt.flush();
  expect(shown(cities)).toEqual("loading");
}

@thread(main)
test "a load that throws has failed with its reason, until its source changes" {
  const rt = manual();
  const server = Server.create();
  const place = rt.signal("Mars");
  const cities = rt.memo(move () => place.get(), async move (name: String): String throws NotReady => try await ask(server, name));
  expect(server.answer(rt, "")).toEqual(true);
  rt.flush();
  expect(shown(cities)).toEqual("failed: no answer for Mars");
  place.set("Ohio");
  rt.flush();
  expect(shown(cities)).toEqual("loading");
  expect(server.answer(rt, "Columbus")).toEqual(true);
  rt.flush();
  expect(shown(cities)).toEqual("Columbus in Ohio");
}

@thread(main)
test "a load whose source waits on another starts once that one is ready" {
  const rt = manual();
  const server = Server.create();
  const place = rt.signal("Ohio");
  const city = rt.memo(move () => place.get(), async move (name: String): String throws NotReady => try await ask(server, name));
  const weather = rt.memo(move () => try city.get(), async move (name: String): String throws NotReady => try await ask(server, name));
  rt.effect(move (): void => {
    const text = try weather.get();
  });
  rt.flush();
  expect(server.asked).toEqual(1);
  expect(shown(weather)).toEqual("loading");
  expect(server.answer(rt, "Columbus")).toEqual(true);
  rt.flush();
  expect(server.asked).toEqual(2);
  expect(server.answer(rt, "Rain")).toEqual(true);
  rt.flush();
  expect(shown(weather)).toEqual("Rain in Columbus in Ohio");
  place.set("Mars");
  rt.flush();
  expect(server.answer(rt, "")).toEqual(true);
  rt.flush();
  expect(shown(weather)).toEqual("failed: no answer for Mars");
  expect(server.asked).toEqual(3);   // nothing to ask the weather of
}

@thread(main)
test "what a load reads isn't tracked" {
  const rt = manual();
  const server = Server.create();
  const place = rt.signal("Ohio");
  const metric = rt.signal(true);
  const cities = rt.memo(move () => place.get(), async move (name: String): String throws NotReady => {
    const unit = metric.get() ? "C" : "F";
    const text = try await ask(server, name);
    return `${text}, ${unit}`;
  });
  rt.effect(move (): void => {
    const text = try cities.get();
  });
  expect(server.answer(rt, "21")).toEqual(true);
  rt.flush();
  expect(shown(cities)).toEqual("21 in Ohio, C");
  metric.set(false);
  rt.flush();
  expect(shown(cities)).toEqual("21 in Ohio, C");
  expect(server.asked).toEqual(1);
}

@thread(main)
test "disposing a load's owner cancels it" {
  const rt = manual();
  const server = Server.create();
  const place = rt.signal("Ohio");
  const finished = Log.create();
  const view = rt.root(move (): void => {
    const cities = rt.memo(move () => place.get(), async move (name: String): String throws NotReady => {
      const text = try await ask(server, name);
      finished.add(1);
      return text;
    });
  });
  expect(server.asked).toEqual(1);
  view.dispose();
  const late = server.answer(rt, "Columbus");
  rt.flush();
  expect(finished.count()).toEqual(0);
}

// Reads a memo made after the one reading it, to close a cycle.
@thread(main)
class Later {
  memo: Option<Memo<i32>>;

  function read(): i32 {
    match (in this.memo) {
      some(memo) => return memo.get();
      none => return 0;
    }
  }
}

@thread(main)
test "an effect's owner runs before it, so a child never runs with what removes it" {
  const rt = manual();
  const log = Log.create();
  const sel = rt.signal(0);
  const mode = rt.signal(1);
  const ok = rt.memo(move (): boolean => sel.get() >= 0 && mode.get() > 0, move (in previous: boolean, in next: boolean): boolean => previous == next);
  const view = rt.root(move (): void => {
    rt.effect(move (): void => {
      if (ok.get()) rt.effect(move (): void => log.add(sel.get()));
    });
  });
  rt.flush();
  mode.set(2);   // ok stays true, but recomputes and subscribes to sel again, after the child
  rt.flush();
  sel.set(-1);
  rt.flush();
  expect(log.count()).toEqual(1);
  expect(log.last()).toEqual(0);
  view.dispose();
}

@thread(main)
test "a memo cycle reads the last value instead of recomputing forever" {
  const rt = manual();
  const source = rt.signal(1);
  const later = new Later({ memo: Option<Memo<i32>>.none });
  const first = rt.memo(move (): i32 => source.get() + later.read());
  const second = rt.memo(move (): i32 => first.get() * 10);
  let link = later;
  link.memo = Option.some(second);
  source.set(2);
  rt.flush();
  expect(second.get()).toEqual(120);
}

@thread(main)
test "a read in a cleanup doesn't subscribe the computation running it" {
  const rt = manual();
  const runs = Log.create();
  const seen = Log.create();
  const show = rt.signal(true);
  const draft = rt.signal(1);
  const child = rt.root(move (): void => {
    rt.effect(move (): void => rt.onCleanup(move (): void => seen.add(draft.get())));
  });
  const parent = rt.root(move (): void => {
    rt.effect(move (): void => {
      runs.add(1);
      if (!show.get()) child.dispose();
    });
  });
  rt.flush();
  show.set(false);
  rt.flush();
  expect(seen.count()).toEqual(1);
  draft.set(2);
  rt.flush();
  expect(runs.count()).toEqual(2);
  parent.dispose();
}

@thread(main)
test "an effect that keeps writing what it reads stops after 100 rounds and asks for another flush" {
  const requests = Log.create();
  const runs = Log.create();
  const rt = new Runtime(RuntimeOptions({
    scheduler: new CountingScheduler({ log: requests }),
  }));
  const count = rt.signal(0);
  const view = rt.root(move (): void => {
    rt.effect(move (): void => {
      const seen = count.get();
      runs.add(seen);
      count.set(seen + 1);
    });
  });
  expect(requests.count()).toEqual(1);
  rt.flush();
  expect(runs.count()).toEqual(100);
  expect(requests.count()).toEqual(2);
  view.dispose();
}

@thread(main)
test "an effect that re-runs often for one signal still runs once for another, after the effects that read it first" {
  const rt = manual();
  const log = Log.create();
  const shared = rt.signal(0);
  const tick = rt.signal(0);
  const first = rt.root(move (): void => {
    rt.effect(move (): void => log.add(100 + shared.get()));
  });
  const second = rt.root(move (): void => {
    rt.effect(move (): void => {
      if (tick.get() >= 0) log.add(200 + shared.get());
    });
  });
  rt.flush();
  let round: i32 = 0;
  while (round < 50) {
    round = round + 1;
    tick.set(round);
    rt.flush();
  }
  expect(log.count()).toEqual(usize(52));
  shared.set(1);
  rt.flush();
  expect(log.count()).toEqual(usize(54));
  expect(log.at(52)).toEqual(101);
  expect(log.at(53)).toEqual(201);
  second.dispose();
  shared.set(2);
  rt.flush();
  expect(log.count()).toEqual(usize(55));
  expect(log.last()).toEqual(102);
  first.dispose();
}

@thread(main)
test "effects under a boundary root report their waits until each runs with its value or goes, and an effect made after them sees that at once" {
  const rt = manual();
  const log = Log.create();
  const total = rt.asyncValue<i32>();
  const name = rt.asyncValue<String>();
  const boundary = rt.boundary(BoundaryKind.loading);
  const owner = rt.boundaryRoot(boundary, move (): void => {
    rt.effect(move (): void => {
      const value = try total.get();
    });
    rt.effect(move (): void => {
      const value = try name.get();
    });
  });
  rt.effect(move (): void => log.add(boundary.isLoading() ? 1 : 0));
  rt.flush();
  expect(log.at(0)).toEqual(1);   // its first run, in the flush that made the reports
  total.resolve(5);
  rt.flush();
  expect(log.last()).toEqual(1);  // name still waits
  owner.dispose();                // the waiting effect goes, and its report with it
  rt.flush();
  expect(log.last()).toEqual(0);
}

@thread(main)
test "a failed read passes a loading boundary for the nearest failed one, and goes from it with its effect" {
  const rt = manual();
  const log = Log.create();
  const total = rt.asyncValue<i32>();
  const failures = rt.boundary(BoundaryKind.failed);
  const loading = rt.boundary(BoundaryKind.loading);
  const kept = new Kept({ owners: Array<Owner>() });
  const outer = rt.boundaryRoot(failures, move (): void => {
    let keeps = kept;
    keeps.owners.push(rt.boundaryRoot(loading, move (): void => {
      rt.effect(move (): void => {
        const value = try total.get();
      });
    }));
  });
  rt.effect(move (): void => {
    log.add(loading.isLoading() ? 1 : 0);
    match (failures.failure()) {
      some(reason) => log.add(reason == "offline" ? 2 : 3);
      none => {}
    }
  });
  rt.flush();
  expect(log.last()).toEqual(1);
  total.fail("offline");
  rt.flush();
  expect(log.at(log.count() - 2)).toEqual(0);   // no longer waiting
  expect(log.last()).toEqual(2);                 // and the failed boundary has the reason
  kept.owners[0].dispose();   // a root made inside another goes on its own, as a view's mounted child does
  rt.flush();
  expect(log.last()).toEqual(0);                 // the failure went with the effect
}

@thread(main)
test "an effect with no boundary root above it reports nowhere" {
  const rt = manual();
  const log = Log.create();
  const total = rt.asyncValue<i32>();
  const boundary = rt.boundary(BoundaryKind.loading);
  rt.effect(move (): void => {
    const value = try total.get();
  });
  rt.effect(move (): void => log.add(boundary.isLoading() ? 1 : 0));
  rt.flush();
  expect(log.last()).toEqual(0);
}

@thread(main)
test "peek on a value that loads doesn't track it" {
  const rt = manual();
  const log = Log.create();
  const total = rt.asyncValue<i32>();
  const doubled = rt.asyncMemo(move (): i32 => try total.get() * 2);
  rt.effect(move (): void => {
    const one = attempt total.peek();
    const two = attempt doubled.peek();
    log.add(1);
  });
  rt.flush();
  total.resolve(4);
  rt.flush();
  expect(log.count()).toEqual(1);
  const later = attempt doubled.peek();
  expect(match (later) { success(value) => value; failure(reason) => 0; }).toEqual(8);
}
