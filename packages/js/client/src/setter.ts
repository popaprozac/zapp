// The setter React's and Solid's adapters give: like their own setters, it
// takes a value or a function of the current one. A signal's value is JSON,
// never a function, so a function is always an updater.

import type { ZSignal, ZWritableSignal } from "./index.ts";

export type Setter<T> = (next: T | ((current: T) => T)) => void;

export function setterFor<T>(signal: ZSignal<T> & Partial<ZWritableSignal<T>>): Setter<T> {
  const set = signal.set;
  if (!set) {
    return () => {
      throw new TypeError("this signal is read-only");
    };
  }
  return (next) => set(typeof next === "function" ? (next as (current: T) => T)(signal.get()) : next);
}
