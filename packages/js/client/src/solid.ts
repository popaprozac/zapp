// Zapp signals as Solid signals. Call useSignal in a component or under
// another owner: it stops listening when that owner is disposed. A change
// reaches the accessor a tick after it arrives, as with any `from` source.

import { createMemo, from, type Accessor } from "solid-js";
import type { ZSignal, ZWritableSignal } from "./index.ts";
import { setterFor, type Setter } from "./setter.ts";

// An accessor for the value and, for a writable signal, a setter, as
// createSignal gives them.
export function useSignal<T>(signal: ZWritableSignal<T>): [Accessor<T>, Setter<T>];
export function useSignal<T>(signal: ZSignal<T>): [Accessor<T>];
export function useSignal<T>(signal: ZSignal<T> & Partial<ZWritableSignal<T>>): [Accessor<T>] | [Accessor<T>, Setter<T>] {
  return [createMemo(() => from(signal.subscribe)), setterFor(signal)];
}
