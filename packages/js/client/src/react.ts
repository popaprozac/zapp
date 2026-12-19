// Zapp signals as React state. Call useSignal in a component, as any hook:
// the component re-renders when the value changes and stops listening when
// it unmounts.

import { useMemo, useSyncExternalStore } from "react";
import type { ZSignal, ZWritableSignal } from "./index.ts";
import { setterFor, type Setter } from "./setter.ts";

// The value and, for a writable signal, a setter, as useState gives them.
// The setter is the same function on every render.
export function useSignal<T>(signal: ZWritableSignal<T>): [T, Setter<T>];
export function useSignal<T>(signal: ZSignal<T>): [T];
export function useSignal<T>(signal: ZSignal<T> & Partial<ZWritableSignal<T>>): [T] | [T, Setter<T>] {
  const value = useSyncExternalStore(signal.subscribe, signal.get);
  const set = useMemo(() => setterFor(signal), [signal]);
  return [value, set];
}
