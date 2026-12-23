// Zapp signals as Solid signals. Call useSignal in a component or under
// another owner: it stops listening when that owner is disposed. A change
// reaches the accessor a tick after it arrives, as with any `from` source.

import { createMemo, from, type Accessor } from "solid-js";
import type { ZAsyncSignal, ZSignal, ZWritableSignal } from "./index.ts";
import { setterFor, type Setter } from "./setter.ts";

// An accessor for the value and, for a writable signal, a setter, as
// createSignal gives them. A value Z is still loading reads as an async memo
// does: <Loading> waits for it, <Errored> gets its failure, and isPending is
// true while it loads again.
export function useSignal<T>(signal: ZWritableSignal<T>): [Accessor<T>, Setter<T>];
export function useSignal<T>(signal: ZAsyncSignal<T>): [Accessor<T>];
export function useSignal<T>(signal: ZSignal<T>): [Accessor<T>];
export function useSignal<T>(signal: ZSignal<T> & Partial<ZWritableSignal<T>>): [Accessor<T>] | [Accessor<T>, Setter<T>] {
  const value = createMemo(() => from(signal.subscribe));
  // A memo waits for a promise it returns, but not for one `from` gives it.
  return [signal.get() instanceof Promise ? createMemo(() => value()) : value, setterFor(signal)];
}
