# signals

Reactive state for Z: signals, memos, and effects in an explicit `Runtime`.
Zapp binds every reactive view prop and window state through it. No UI and no
dependencies.

```z
import console from "std/console";
import { Runtime, RuntimeOptions } from "signals";

const rt = new Runtime(RuntimeOptions());   // manual scheduler: the caller flushes
const count = rt.signal(1);
const doubled = rt.memo(move (): i32 => count.get() * 2);
const view = rt.root(move (): void => {
  rt.effect(move (): void => console.log(`${doubled.get()}`));
});
count.set(2);    // queued; count.get() is still 1
rt.flush();      // count 2, doubled 4, the effect logs 4
view.dispose();  // disposes the effect and runs its cleanups
```

Writes are applied at `rt.flush()`, and the runtime never decides when to
flush: the caller does, or the `Scheduler` in its options. Everything runs on
the main thread (`@thread(main)`), so effects may touch main-only state; work
on another thread writes back by awaiting a `@thread(main)` function.
`rt.signal(compute)` is a signal that resets to its compute's value when what
the compute read changes. `rt.asyncValue<T>()` holds a value that arrives
later; an effect that reads it before it's ready waits and runs again when it
resolves, and `rt.asyncMemo` derives from it the same way. `rt.memo(source,
load)` is a memo that an async function loads, again each time what `source`
read changes. `rt.watch(read, heard)` calls `heard(previous, next)` for each
change of what `read` gives, and not at the start. Under `rt.boundaryRoot`, an
effect that waits also reports what it waits for, or why its read failed, to
the `Boundary` it's given, as a view's loading or error state. `read(x)` reads
a signal or memo as `get()` does and gives any other value as is, so one call
takes either. The full contract is in
[docs/architecture.md](../../docs/architecture.md#reactivity-packagessignals).

## Tests

```sh
cd packages/signals && z test tests/signals.test.zs
```
