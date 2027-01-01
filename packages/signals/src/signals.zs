// Standalone reactive core: signals, memos, effects, ownership, and batching.
// It must not depend on Zapp; see docs/architecture.md#reactivity.
//
// Graph edges live on the internal non-generic Node class: an observer holds
// its sources strongly, a source holds its observers weakly, and an owner holds
// the computations created while it ran. Typed values live in Cell<T> and
// MemoCell<T>, reached through closures stored on the Node.

import { TaskControl, TaskScope } from "std/async";
import { thread } from "std/thread";

// The host's flush trigger. `requestFlush` runs once after the first write
// queued since the last flush; the host answers by calling Runtime.flush()
// later.
@thread(main)
export trait Scheduler {
  function requestFlush(): void;
}

// Never requests a flush; the caller flushes. Zapp and the tests use this.
export struct ManualScheduler implements Scheduler {
  function requestFlush(): void {}
}

export struct RuntimeOptions {
  scheduler: Scheduler = ManualScheduler();
}

enum NodeState {
  clean,
  check,
  dirty,
}

// An observer's subscription from one of its runs. Once that run is over (the
// observer re-ran or was disposed) the link no longer matches and is dropped.
@thread(main)
struct ObserverLink {
  node: Weak<Node>;
  run: usize;
}

@thread(main)
class Node {
  state: NodeState;
  isEffect: boolean;
  disposed: boolean;
  sources: Array<Node>;
  observers: Array<ObserverLink>;
  runs: usize;          // bumped each time it's cleaned, which ends its links
  compactAt: usize;     // observers' length that drops ended links
  owned: Array<Node>;
  // What it ran under: the computation or root that created it.
  parent: Option<Weak<Node>>;
  cleanups: Array<@thread(main) () => void>;
  // Memo: recompute and report whether the value changed. Effect: run, false.
  run: @thread(main) () => boolean;
  boundary: Option<Boundary>;   // a boundary root's: what effects under it report to

  static function create(state: NodeState, isEffect: boolean): Node {
    return new Node({
      state: state,
      isEffect: isEffect,
      disposed: false,
      sources: Array<Node>(),
      observers: Array<ObserverLink>(),
      runs: 0,
      compactAt: 8,
      owned: Array<Node>(),
      parent: Option<Weak<Node>>.none,
      cleanups: Array<@thread(main) () => void>(),
      run: move (): boolean => false,
      boundary: Option<Boundary>.none,
    });
  }

  function hasSource(source: Node): boolean {
    let index: usize = 0;
    while (index < this.sources.length) {
      if (this.sources[index] == source) return true;
      index = index + 1;
    }
    return false;
  }

  function addSource(inout this, source: Node): void {
    this.sources.push(source);
  }

  // A list nothing reads is cleared of ended links when it doubles, so it
  // stays in proportion to the observers still subscribed.
  function addObserver(inout this, observer: Node): void {
    this.observers.push(ObserverLink({ node: weak observer, run: observer.runs }));
    if (this.observers.length >= this.compactAt) {
      const live = this.liveObservers();
    }
  }

  function addOwned(inout this, child: Node): void {
    child.parent = Option.some(weak this);
    this.owned.push(child);
  }

  function addCleanup(inout this, cleanup: @thread(main) () => void): void {
    this.cleanups.push(cleanup);
  }

  // Observers still subscribed, in the order they subscribed, as strong
  // references the caller can iterate while the graph changes underneath.
  // Drops the links that ended or expired.
  function liveObservers(inout this): Array<Node> {
    let live = Array<Node>();
    let kept = Array<ObserverLink>();
    let index: usize = 0;
    while (index < this.observers.length) {
      const upgraded = attempt this.observers[index].node.upgrade();
      match (upgraded) {
        success(observer) => {
          if (observer.runs == this.observers[index].run) {
            kept.push(ObserverLink({ node: weak observer, run: observer.runs }));
            live.push(observer);
          }
        }
        failure(expired) => {}
      }
      index = index + 1;
    }
    this.observers = move kept;
    this.compactAt = 2 * this.observers.length + 8;
    return live;
  }

  function clearSources(inout this): void {
    this.sources.clear();
  }

  function clearOwned(inout this): void {
    this.owned.clear();
  }

  function clearCleanups(inout this): void {
    this.cleanups.clear();
  }
}

@thread(main)
class Cell<T> {
  value: T;
  // The newest write since the last flush; it wins at commit.
  pending: Option<T>;
  equals: @thread(main) (in previous: T, in next: T) => boolean;

  // Stages a write. Returns true for the first write since the last commit.
  function stage(inout this, value: T): boolean {
    const first = match (in this.pending) {
      some(_) => false;
      none => true;
    };
    this.pending = Option.some(value);
    return first;
  }

  // The value an update applies to: the newest staged write, else the value.
  function latest(change: @thread(main) (in current: T) => T): T {
    match (in this.pending) {
      some(staged) => return change(staged);
      none => return change(this.value);
    }
  }

  // Applies the newest staged write. Returns true when the value changed.
  function commit(inout this): boolean {
    const next = copy this.pending;
    this.pending = Option<T>.none;
    match (next) {
      some(value) => return this.take(value);
      none => return false;
    }
  }

  // Replaces the value. Returns true when it changed.
  function take(inout this, value: T): boolean {
    const same = this.equals(this.value, value);
    this.value = value;
    return !same;
  }
}

@thread(main)
class MemoCell<T> {
  value: T;
  compute: @thread(main) () => T;
  equals: @thread(main) (in previous: T, in next: T) => boolean;

  function recompute(inout this): boolean {
    const next = this.compute();
    if (this.equals(this.value, next)) return false;
    this.value = next;
    return true;
  }
}

// What an AsyncMemo shows. `ready` and `become` report whether readers see a
// change: every value is one, a NotReady only when it moves the status
// (loading again is no change).
@thread(main)
class AsyncMemoCell<T> {
  status: Status;
  value: Option<T>;   // the last value computed; shown only while ready

  function ready(inout this, value: T): boolean {
    this.value = Option.some(value);
    this.status = Status.ready;
    return true;
  }

  function become(inout this, reason: NotReady): boolean {
    const next = statusOf(reason);
    const previous = copy this.status;
    const changed = !sameStatus(in previous, in next);
    this.status = next;
    return changed;
  }
}

// One run of a memo that loads: what it loads, and the run it's for.
@thread(main)
class Load<S, T> {
  runtime: Runtime;
  node: Node;
  runs: usize;   // the node's when it started; a later run ends this one
  cell: AsyncMemoCell<T>;
  value: S;
  load: @thread(main) async (value: S) => T throws NotReady;

  function isCurrent(): boolean {
    return !this.node.disposed && this.node.runs == this.runs;
  }

  // Queued like a write, and dropped if the memo has moved on by the flush.
  function finish(outcome: Result<T, NotReady>): void {
    const runtime = this.runtime;
    const cell = this.cell;
    const job = this;
    match (outcome) {
      success(value) => runtime.queueWrite(this.node, move (): boolean => job.isCurrent() && cell.ready(copy value));
      failure(reason) => runtime.queueWrite(this.node, move (): boolean => job.isCurrent() && cell.become(copy reason));
    }
  }
}

@thread(main)
async function runLoad<S, T>(job: Load<S, T>): void {
  if (!job.isCurrent()) return;
  const load = job.load;
  const outcome = attempt await load(copy job.value);
  job.finish(outcome);
}

struct PendingWrite {
  node: Node;
  commit: @thread(main) () => boolean;
}

// shortcut: an effect that keeps writing what it reads stops after this many
// rounds and continues at the next flush; upgrade to a reported error once Z
// has a trap or the runtime grows an error channel.
const maxFlushRounds: i32 = 100;

// Mutable runtime state. Runtime methods reach it through a const binding,
// so a closure the runtime runs can call back into the runtime.
@thread(main)
class RuntimeState {
  scheduler: Scheduler;
  writes: Array<PendingWrite>;
  effects: Array<Node>;
  // Owns computations created outside any root.
  top: Node;
  // The computation reading signals now; `top` means nothing is tracking.
  observer: Node;
  // Where new computations and cleanups are registered.
  owner: Node;
  flushRequested: boolean;
  flushing: boolean;
  holding: i32;   // holdWrites calls in this flush that releaseWrites hasn't ended
  held: Array<@thread(main) () => void>;   // the writes made meanwhile, for the next flush

  function pushWrite(inout this, write: PendingWrite): void {
    this.writes.push(move write);
  }

  function pushHeld(inout this, write: @thread(main) () => void): void {
    this.held.push(write);
  }

  function clearHeld(inout this): void {
    this.held.clear();
  }

  function pushEffect(inout this, effect: Node): void {
    this.effects.push(effect);
  }

  function clearWrites(inout this): void {
    this.writes.clear();
  }

  function clearEffects(inout this): void {
    this.effects.clear();
  }

  function hasWork(): boolean {
    return this.writes.length > 0 || this.effects.length > 0;
  }
}

// The value a watch had last.
@thread(main)
class Watched<T> {
  value: Option<T>;
}

// One reactive graph and its scheduler, bound to the main thread like every
// type here, so effects may touch main-thread state such as views. Work off
// the main thread writes its result back by awaiting a @thread(main) function.
@thread(main)
export class Runtime {
  private state: RuntimeState;
  private tasks: TaskScope;   // what `load` memos are loading

  constructor(options: RuntimeOptions) {
    this.tasks = new TaskScope();
    const { scheduler } = move options;
    const top = Node.create(NodeState.clean, false);
    this.state = new RuntimeState({
      scheduler: move scheduler,
      writes: Array<PendingWrite>(),
      effects: Array<Node>(),
      top: top,
      observer: top,
      owner: top,
      flushRequested: false,
      flushing: false,
      holding: 0,
      held: Array<@thread(main) () => void>(),
    });
  }

  // Every write notifies. Give `equals` to skip writes of an equal value.
  overload function signal<T>(value: T): Signal<T> {
    return this.signal(value, (in previous: T, in next: T): boolean => false);
  }

  overload function signal<T>(value: T, equals: @thread(main) (in previous: T, in next: T) => boolean): Signal<T> {
    const cell = new Cell<T>({ value: value, pending: Option<T>.none, equals: equals });
    return new Signal<T>(this, Node.create(NodeState.clean, false), cell);
  }

  // A signal that starts at `compute`'s value and takes it again whenever what
  // `compute` read changes, such as a pick that resets with the list it's from.
  // A set or update lands as in any signal and never runs `compute`; one made
  // before the same flush as such a change becomes `compute`'s `previous`,
  // which is none the first time. Once its owner goes it only takes writes.
  overload function signal<T>(compute: @thread(main) (in previous: Option<T>) => T): Signal<T> {
    const node = Node.create(NodeState.clean, false);
    const owner = this.state.owner;
    owner.addOwned(node);
    const first = this.runTracked(node, move (): T => compute(Option<T>.none));
    const cell = new Cell<T>({ value: first, pending: Option<T>.none, equals: (in previous: T, in next: T): boolean => false });
    node.run = move (): boolean => {
      const previous = Option.some(copy cell.value);
      return cell.take(compute(in previous));
    };
    return new Signal<T>(this, node, cell);
  }

  // The same, for a compute that doesn't need the value until now.
  overload function signal<T>(compute: @thread(main) () => T): Signal<T> {
    return this.signal<T>(move (in previous: Option<T>): T => compute());
  }

  // Starts loading; resolve or fail it when the work finishes.
  function asyncValue<T>(): AsyncValue<T> {
    return new AsyncValue<T>(this.signal(Status.loading), this.signal(Option<T>.none));
  }

  // Every recompute notifies. Give `equals` to stop at an equal value.
  overload function memo<T>(compute: @thread(main) () => T): Memo<T> {
    return this.memo(compute, (in previous: T, in next: T): boolean => false);
  }

  overload function memo<T>(compute: @thread(main) () => T, equals: @thread(main) (in previous: T, in next: T) => boolean): Memo<T> {
    const node = Node.create(NodeState.clean, false);
    const owner = this.state.owner;
    owner.addOwned(node);
    const first = this.runTracked(node, compute);
    const cell = new MemoCell<T>({ value: first, compute: compute, equals: equals });
    node.run = move (): boolean => cell.recompute();
    return new Memo<T>(this, node, cell);
  }

  // A memo whose compute may throw NotReady, for values derived from async
  // ones: while what it read is loading or failed, so is it, with the same
  // reason. Computes now, like memo; every value it computes notifies.
  function asyncMemo<T>(compute: @thread(main) () => T throws NotReady): AsyncMemo<T> {
    const node = Node.create(NodeState.clean, false);
    const owner = this.state.owner;
    owner.addOwned(node);
    const cell = new AsyncMemoCell<T>({ status: Status.loading, value: Option<T>.none });
    node.run = move (): boolean => {
      const outcome = attempt compute();
      match (outcome) {
        success(value) => return cell.ready(value);
        failure(reason) => return cell.become(reason);
      }
    };
    this.runTracked(node, node.run);
    return new AsyncMemo<T>(this, node, cell);
  }

  // A memo whose value an async function loads. `source` is what it watches,
  // and its value is what `load` gets; `load` itself is never tracked. Loading
  // until `load` returns, and NotReady.failed's reason if it throws one. When
  // `source` changes, or the memo's owner goes, the load still running is
  // cancelled where it waits. A `source` that throws NotReady loads nothing
  // and the memo takes on its status, so one load can wait on another.
  overload function memo<S, T>(source: @thread(main) () => S throws NotReady, load: @thread(main) async (value: S) => T throws NotReady): AsyncMemo<T> {
    const node = Node.create(NodeState.clean, false);
    const owner = this.state.owner;
    owner.addOwned(node);
    const cell = new AsyncMemoCell<T>({ status: Status.loading, value: Option<T>.none });
    const self = weak node;
    const runtime = this;
    node.run = move (): boolean => {
      const outcome = attempt source();
      match (outcome) {
        success(value) => {
          runtime.startLoad(self, cell, value, load);
          return cell.become(NotReady.loading);
        }
        failure(reason) => return cell.become(reason);
      }
    };
    this.runTracked(node, node.run);
    return new AsyncMemo<T>(this, node, cell);
  }

  // Untracked: `schedule` runs the load up to its first wait in the call when
  // no async work is running, and later when some is.
  private function startLoad<S, T>(link: Weak<Node>, cell: AsyncMemoCell<T>, value: S, load: @thread(main) async (value: S) => T throws NotReady): void {
    const upgraded = attempt link.upgrade();
    match (upgraded) {
      success(node) => {
        const job = new Load<S, T>({ runtime: this, node: node, runs: node.runs, cell: cell, value: value, load: load });
        const tasks = this.tasks;
        const control = this.untrack(move (): TaskControl => tasks.schedule(thread.main, async move (): void => await runLoad<S, T>(job)));
        this.onCleanup(move (): void => { control.requestCancel(); });
      }
      failure(_) => {}
    }
  }

  // Runs at the next flush, then again after each flush that changed what it
  // read. A run that throws NotReady stops there and waits: what it read before
  // throwing is tracked, so it runs again when that changes. Under a
  // boundaryRoot, the nearest boundary of that kind hears it until the effect
  // runs again or goes. Owned by the current root or computation, else by the
  // runtime; dispose it through that owner.
  function effect(run: @thread(main) () => void throws NotReady): void {
    const state = this.state;
    const node = Node.create(NodeState.dirty, true);
    const self = weak node;
    node.run = move (): boolean => {
      const outcome = attempt run();
      match (outcome) {
        success => {}
        failure(reason) => report(self, reason);
      }
      return false;
    };
    const owner = state.owner;
    owner.addOwned(node);
    state.pushEffect(node);
    this.requestFlush();
  }

  // Calls `heard` with the value before and the new one, each time what `read`
  // reads changes; not for the first value. An effect that only `read` tracks:
  // what `heard` reads doesn't call it. A value set again counts as a change,
  // unless its signal or memo has an `equals`.
  function watch<T>(read: @thread(main) () => T throws NotReady, heard: @thread(main) (previous: T, next: T) => void): void {
    const runtime = this;
    const last = new Watched<T>({ value: Option<T>.none });
    this.effect(move (): void throws NotReady => {
      const next = try read();
      let kept = last;
      const before = copy kept.value;
      kept.value = Option.some(copy next);
      match (before) {
        some(previous) => runtime.untrack(move (): void => heard(copy previous, copy next));
        none => {}
      }
    });
  }

  // A boundary that hears reads of `kind`; give it to boundaryRoot.
  function boundary(kind: BoundaryKind): Boundary {
    return new Boundary(kind, this.signal<u64>(0));
  }

  // Like root, and an effect under it whose run throws NotReady of
  // `boundary`'s kind reports to it, unless a nearer boundary root of that
  // kind is between them.
  function boundaryRoot(boundary: Boundary, body: @thread(main) () => void): Owner {
    return this.rootOf(Option.some(boundary), body);
  }

  // Runs `body` untracked, owning what it creates until the Owner is disposed.
  function root(body: @thread(main) () => void): Owner {
    return this.rootOf(Option<Boundary>.none, body);
  }

  private function rootOf(boundary: Option<Boundary>, body: @thread(main) () => void): Owner {
    const state = this.state;
    const node = Node.create(NodeState.clean, false);
    node.boundary = boundary;
    const previousObserver = state.observer;
    const previousOwner = state.owner;
    node.parent = Option.some(weak previousOwner);
    state.observer = state.top;
    state.owner = node;
    body();
    state.observer = previousObserver;
    state.owner = previousOwner;
    return new Owner(this, node);
  }

  // Runs when the current computation re-runs or its owner is disposed.
  function onCleanup(cleanup: @thread(main) () => void): void {
    const owner = this.state.owner;
    owner.addCleanup(cleanup);
  }

  function untrack<T>(read: @thread(main) () => T): T {
    const state = this.state;
    const previousObserver = state.observer;
    state.observer = state.top;
    const result = read();
    state.observer = previousObserver;
    return result;
  }

  // Applies queued writes, then runs the effects they made stale. Writes made
  // by those effects are applied in the same flush.
  function flush(): void {
    const state = this.state;
    if (state.flushing) return;
    state.flushing = true;
    state.flushRequested = false;
    let rounds: i32 = 0;
    while (state.hasWork() && rounds < maxFlushRounds) {
      rounds = rounds + 1;
      this.commitWrites();
      this.runEffects();
    }
    state.flushing = false;
    for (const write of state.held) {
      write();
    }
    state.clearHeld();
    if (state.hasWork()) this.requestFlush();
  }

  // From here to releaseWrites, what a watch or an effect writes waits for the
  // next flush, which the first write asks for. Outside a flush both do nothing.
  function holdWrites(): void {
    const state = this.state;
    if (state.flushing) state.holding = state.holding + 1;
  }

  function releaseWrites(): void {
    const state = this.state;
    if (state.flushing) state.holding = state.holding - 1;
  }

  internal function holds(): boolean {
    return this.state.holding > 0;
  }

  internal function hold(write: @thread(main) () => void): void {
    const state = this.state;
    state.pushHeld(write);
    if (state.flushRequested) return;
    state.flushRequested = true;
    state.scheduler.requestFlush();
  }

  internal function track(source: Node): void {
    const observer = this.state.observer;
    if (observer == this.state.top || observer.hasSource(source)) return;
    observer.addSource(source);
    source.addObserver(observer);
  }

  internal function queueWrite(node: Node, commit: @thread(main) () => boolean): void {
    const state = this.state;
    state.pushWrite(PendingWrite({ node: node, commit: commit }));
    this.requestFlush();
  }

  // Brings a memo or effect up to date if anything it read has changed.
  internal function refresh(node: Node): void {
    if (node.disposed) return;
    if (node.state == NodeState.check) {
      let index: usize = 0;
      while (index < node.sources.length && node.state == NodeState.check) {
        this.refresh(node.sources[index]);
        index = index + 1;
      }
      if (node.state == NodeState.check) node.state = NodeState.clean;
    }
    if (node.state == NodeState.dirty) this.recompute(node);
  }

  internal function dispose(node: Node): void {
    if (node.disposed) return;
    this.clean(node);
    node.disposed = true;
  }

  // Asks the scheduler for a flush, as a write does, for a host whose own
  // queued work goes out with the next flush.
  function requestFlush(): void {
    const state = this.state;
    if (state.flushRequested || state.flushing) return;
    state.flushRequested = true;
    state.scheduler.requestFlush();
  }

  private function commitWrites(): void {
    const state = this.state;
    let index: usize = 0;
    while (index < state.writes.length) {
      const node = state.writes[index].node;
      const commit = state.writes[index].commit;
      if (commit()) {
        const observers = node.liveObservers();
        let next: usize = 0;
        while (next < observers.length) {
          this.stale(observers[next], NodeState.dirty);
          next = next + 1;
        }
      }
      index = index + 1;
    }
    state.clearWrites();
  }

  // Effects queued while this runs are appended and run in the same pass.
  private function runEffects(): void {
    const state = this.state;
    let index: usize = 0;
    while (index < state.effects.length) {
      this.runTop(state.effects[index]);
      index = index + 1;
    }
    state.clearEffects();
  }

  // Runs a queued effect once the owners above it are up to date, outermost
  // first. The queue follows subscription order, so an effect can come before
  // the owner that would dispose it (a Show hiding its child); refreshing the
  // owner first disposes it, and then it doesn't run.
  private function runTop(effect: Node): void {
    let chain = Array<Node>();
    chain.push(effect);
    let above = copy effect.parent;
    let climbing = true;
    while (climbing) {
      climbing = false;
      match (copy above) {
        some(link) => {
          const upgraded = attempt link.upgrade();
          match (upgraded) {
            success(owner) => {
              chain.push(owner);
              above = copy owner.parent;
              climbing = true;
            }
            failure(expired) => {}
          }
        }
        none => {}
      }
    }
    let index = chain.length;
    while (index > 0) {
      index = index - 1;
      this.refresh(chain[index]);
    }
  }

  // Marks `node` and everything downstream; queues effects that were clean.
  private function stale(node: Node, state: NodeState): void {
    if (node.state == NodeState.dirty || node.state == state) return;
    if (node.isEffect && node.state == NodeState.clean) {
      const runtimeState = this.state;
      runtimeState.pushEffect(node);
    }
    node.state = state;
    const observers = node.liveObservers();
    let index: usize = 0;
    while (index < observers.length) {
      this.stale(observers[index], NodeState.check);
      index = index + 1;
    }
  }

  private function recompute(node: Node): void {
    this.clean(node);
    // Clean before it runs: a cycle that reads it back gets its last value
    // instead of recomputing it again until the stack runs out.
    node.state = NodeState.clean;
    const changed = this.runTracked(node, node.run);
    if (!changed) return;
    const observers = node.liveObservers();
    let index: usize = 0;
    while (index < observers.length) {
      const observer = observers[index];
      observer.state = NodeState.dirty;
      index = index + 1;
    }
  }

  private function runTracked<T>(node: Node, run: @thread(main) () => T): T {
    const state = this.state;
    const previousObserver = state.observer;
    const previousOwner = state.owner;
    state.observer = node;
    state.owner = node;
    const result = run();
    state.observer = previousObserver;
    state.owner = previousOwner;
    return result;
  }

  // Disposes what `node` owns (newest first), runs its cleanups (newest
  // first), and unsubscribes it from its sources.
  private function clean(node: Node): void {
    // A read in a cleanup must not subscribe whatever computation is running.
    const state = this.state;
    const previousObserver = state.observer;
    state.observer = state.top;
    let owned = node.owned.length;
    while (owned > 0) {
      owned = owned - 1;
      this.dispose(node.owned[owned]);
    }
    node.clearOwned();
    let cleanups = node.cleanups.length;
    while (cleanups > 0) {
      cleanups = cleanups - 1;
      const cleanup = node.cleanups[cleanups];
      cleanup();
    }
    node.clearCleanups();
    state.observer = previousObserver;
    // Ends its links in its sources' lists at once, instead of each source
    // rebuilding its list.
    node.runs = node.runs + 1;
    node.clearSources();
  }
}

@thread(main)
export class Signal<T> {
  internal runtime: Runtime;
  internal node: Node;
  internal cell: Cell<T>;

  internal constructor(runtime: Runtime, node: Node, cell: Cell<T>) {
    this.runtime = runtime;
    this.node = node;
    this.cell = cell;
  }

  // Tracked read: the value as of the last flush.
  function get(): T {
    const runtime = this.runtime;
    runtime.refresh(this.node);
    runtime.track(this.node);
    return copy this.cell.value;
  }

  // Untracked read.
  function peek(): T {
    const runtime = this.runtime;
    runtime.refresh(this.node);
    return copy this.cell.value;
  }

  // Queued until the next flush; the last write wins.
  function set(value: T): void {
    const cell = this.cell;
    const runtime = this.runtime;
    if (runtime.holds()) {
      const signal = this;
      runtime.hold(move (): void => signal.set(copy value));
      return;
    }
    // A signal's own recompute nothing has read yet comes before this write.
    runtime.refresh(this.node);
    if (cell.stage(value)) {
      runtime.queueWrite(this.node, move (): boolean => cell.commit());
    }
  }

  // Queued like set. Updates apply in order, each to the previous one's result.
  function update(change: @thread(main) (in current: T) => T): void {
    const runtime = this.runtime;
    if (runtime.holds()) {
      const signal = this;
      runtime.hold(move (): void => signal.update(change));
      return;
    }
    runtime.refresh(this.node);
    const next = this.cell.latest(change);
    this.set(next);
  }
}

@thread(main)
export class Memo<T> {
  internal runtime: Runtime;
  internal node: Node;
  internal cell: MemoCell<T>;

  internal constructor(runtime: Runtime, node: Node, cell: MemoCell<T>) {
    this.runtime = runtime;
    this.node = node;
    this.cell = cell;
  }

  function get(): T {
    this.runtime.refresh(this.node);
    const runtime = this.runtime;
    runtime.track(this.node);
    return copy this.cell.value;
  }

  function peek(): T {
    const runtime = this.runtime;
    runtime.refresh(this.node);
    return copy this.cell.value;
  }
}

// A value given as a signal, a memo or itself: a signal or memo is read, as
// get() does, so an effect calling read() follows it, and any other value
// comes back as is. zx wraps a prop's value in it, so a prop takes either.
// An AsyncValue or AsyncMemo isn't one of them: its get() throws, and Z wants
// `try` exactly where a call can throw.
@thread(main)
export overload function read<T>(signal: Signal<T>): T {
  return signal.get();
}

@thread(main)
export overload function read<T>(memo: Memo<T>): T {
  return memo.get();
}

export overload function read<T>(value: T): T {
  return value;
}

// Thrown by AsyncValue.get() and AsyncMemo.get() while the value is loading or
// after its load failed. An effect that throws it waits for the value (see
// Runtime.effect); an asyncMemo that throws it takes on its status.
export enum NotReady {
  loading,
  failed String,
}

// Where an AsyncValue is.
export enum Status {
  loading,
  ready,
  failed String,
}

// Which reads a Boundary hears: ones that wait for a value, or ones whose
// load failed.
export enum BoundaryKind {
  loading,
  failed,
}

// What the effects under a boundary root report while a run throws NotReady
// of its kind (Runtime.boundaryRoot): how many wait for a value, and why the
// oldest failed read failed. A report lasts until that effect runs again or
// goes. Its reads see a report at once, even within the flush that made it, so
// an effect created after the ones under it sees what they reported.
@thread(main)
export class Boundary {
  internal kind: BoundaryKind;
  private waiting: i32;
  private failures: Array<BoundaryFailure>;
  private nextId: u64;
  private changed: Signal<u64>;   // bumped by each report, so reads re-run

  internal constructor(kind: BoundaryKind, changed: Signal<u64>) {
    this.kind = kind;
    this.waiting = 0;
    this.failures = Array<BoundaryFailure>();
    this.nextId = 0;
    this.changed = changed;
  }

  // Tracked: whether an effect under it waits for a value.
  function isLoading(): boolean {
    const seen = this.changed.get();
    return this.waiting > 0;
  }

  // Tracked: why the oldest failed read under it failed; none while none has.
  function failure(): Option<String> {
    const seen = this.changed.get();
    if (this.failures.length == 0) return Option<String>.none;
    return Option.some(copy this.failures[0].reason);
  }

  internal function waits(inout this, by: i32): void {
    this.waiting = this.waiting + by;
    this.changed.update((in count: u64): u64 => count + 1);
  }

  internal function fails(inout this, reason: String): u64 {
    this.nextId = this.nextId + 1;
    this.failures.push(BoundaryFailure({ id: this.nextId, reason: reason }));
    this.changed.update((in count: u64): u64 => count + 1);
    return this.nextId;
  }

  internal function recovers(inout this, id: u64): void {
    let kept = Array<BoundaryFailure>();
    for (const failure of this.failures) {
      if (failure.id != id) kept.push(BoundaryFailure({ id: failure.id, reason: copy failure.reason }));
    }
    this.failures = move kept;
    this.changed.update((in count: u64): u64 => count + 1);
  }
}

struct BoundaryFailure {
  id: u64;
  reason: String;
}

// Tells the nearest boundary of the reason's kind above `link`'s effect, and
// takes the report back when that effect next cleans up.
@thread(main)
function report(link: Weak<Node>, reason: NotReady): void {
  const upgraded = attempt link.upgrade();
  match (upgraded) {
    success(effect) => {
      const kind = match (in reason) {
        loading => BoundaryKind.loading;
        failed(_) => BoundaryKind.failed;
      };
      match (nearestBoundary(effect, kind)) {
        some(found) => {
          let boundary = found;
          let node = effect;
          match (in reason) {
            loading => {
              boundary.waits(1);
              const heard = found;
              node.addCleanup(move (): void => {
                let told = heard;
                told.waits(-1);
              });
            }
            failed(why) => {
              const id = boundary.fails(copy why);
              const heard = found;
              node.addCleanup(move (): void => {
                let told = heard;
                told.recovers(id);
              });
            }
          }
        }
        none => {}
      }
    }
    failure(gone) => {}
  }
}

@thread(main)
function nearestBoundary(node: Node, kind: BoundaryKind): Option<Boundary> {
  let above = copy node.parent;
  while (true) {
    match (copy above) {
      some(link) => {
        const upgraded = attempt link.upgrade();
        match (upgraded) {
          success(owner) => {
            match (in owner.boundary) {
              some(boundary) => {
                if (boundary.kind == kind) return Option.some(boundary);
              }
              none => {}
            }
            above = copy owner.parent;
          }
          failure(expired) => return Option<Boundary>.none;
        }
      }
      none => return Option<Boundary>.none;
    }
  }
}

// A value that arrives later, such as a file read or a fetch. Its status and its
// last ready value are each a signal, so a read tracks the one it uses. (Two
// signals because Z has no generic enums.)
@thread(main)
export class AsyncValue<T> {
  internal status: Signal<Status>;
  internal latest: Signal<Option<T>>;

  internal constructor(status: Signal<Status>, latest: Signal<Option<T>>) {
    this.status = status;
    this.latest = latest;
  }

  // Tracked, never throws: for a view that shows a spinner or an error.
  function state(): Status {
    return this.status.get();
  }

  // Tracked: the value once ready. Throws NotReady while loading or failed.
  function get(): T throws NotReady {
    const runtime = this.status.runtime;
    runtime.track(this.status.node);
    runtime.track(this.latest.node);
    return try this.peek();
  }

  // Untracked get().
  function peek(): T throws NotReady {
    const current = this.status.peek();
    match (current) {
      failed(reason) => throw NotReady.failed(reason);
      loading => throw NotReady.loading;
      ready => {}
    }
    const found = this.latest.peek();
    match (found) {
      some(value) => return value;
      none => throw NotReady.loading;
    }
  }

  // Queued like Signal.set.
  function resolve(value: T): void {
    this.latest.set(Option.some(value));
    this.status.set(Status.ready);
  }

  // Queued like Signal.set. get() throws NotReady.failed until a resolve.
  function fail(reason: String): void {
    this.status.set(Status.failed(reason));
  }

  // Tracked: true while loading.
  function isLoading(): boolean {
    const current = this.state();
    return loadingIn(in current);
  }

  // Tracked: why it failed, or none while loading or ready.
  function failure(): Option<String> {
    const current = this.state();
    return failureIn(in current);
  }
}

@thread(main)
export class Owner {
  internal runtime: Runtime;
  internal node: Node;

  internal constructor(runtime: Runtime, node: Node) {
    this.runtime = runtime;
    this.node = node;
  }

  // Disposes everything created under this root, newest first, and runs
  // their cleanups.
  function dispose(): void {
    const runtime = this.runtime;
    runtime.dispose(this.node);
  }
}

// A memo that may not be ready: one over async values (Runtime.asyncMemo), or
// one that loads its own (Runtime.memo with a source and a load). Read it like an AsyncValue.
@thread(main)
export class AsyncMemo<T> {
  internal runtime: Runtime;
  internal node: Node;
  internal cell: AsyncMemoCell<T>;

  internal constructor(runtime: Runtime, node: Node, cell: AsyncMemoCell<T>) {
    this.runtime = runtime;
    this.node = node;
    this.cell = cell;
  }

  // Tracked, never throws.
  function state(): Status {
    const runtime = this.runtime;
    runtime.refresh(this.node);
    runtime.track(this.node);
    return copy this.cell.status;
  }

  // Tracked: the value once ready. Throws NotReady while what it read is
  // loading or failed.
  function get(): T throws NotReady {
    const runtime = this.runtime;
    runtime.refresh(this.node);
    runtime.track(this.node);
    return try this.peek();
  }

  // Untracked get().
  function peek(): T throws NotReady {
    const runtime = this.runtime;
    runtime.refresh(this.node);
    const current = copy this.cell.status;
    match (current) {
      failed(reason) => throw NotReady.failed(reason);
      loading => throw NotReady.loading;
      ready => {}
    }
    const found = copy this.cell.value;
    match (found) {
      some(value) => return value;
      none => throw NotReady.loading;
    }
  }

  // Tracked: true while loading.
  function isLoading(): boolean {
    const current = this.state();
    return loadingIn(in current);
  }

  // Tracked: why it failed, or none while loading or ready.
  function failure(): Option<String> {
    const current = this.state();
    return failureIn(in current);
  }
}

function loadingIn(in status: Status): boolean {
  match (status) {
    loading => return true;
    ready => return false;
    failed(_) => return false;
  }
}

function failureIn(in status: Status): Option<String> {
  match (status) {
    failed(reason) => return Option.some(copy reason);
    loading => return Option<String>.none;
    ready => return Option<String>.none;
  }
}

function statusOf(reason: NotReady): Status {
  match (reason) {
    loading => return Status.loading;
    failed(text) => return Status.failed(text);
  }
}

function sameStatus(in left: Status, in right: Status): boolean {
  match (left) {
    loading => match (right) {
      loading => return true;
      ready => return false;
      failed(_) => return false;
    }
    ready => match (right) {
      loading => return false;
      ready => return true;
      failed(_) => return false;
    }
    failed(was) => match (right) {
      loading => return false;
      ready => return false;
      failed(now) => return was == now;
    }
  }
}
