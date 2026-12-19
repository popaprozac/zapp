// Zapp signals as Vue refs. Call useSignal in setup() or another effect scope:
// the ref stops listening when that scope ends.

import { customRef, getCurrentScope, onScopeDispose, type Ref } from "vue";
import type { ZSignal, ZWritableSignal } from "./index.ts";

// A ref that reads the signal; assigning it sets a writable signal.
export function useSignal<T>(signal: ZWritableSignal<T>): Ref<T>;
export function useSignal<T>(signal: ZSignal<T>): Readonly<Ref<T>>;
export function useSignal<T>(signal: ZSignal<T> & Partial<ZWritableSignal<T>>): Ref<T> {
  return customRef((track, trigger) => {
    const stop = signal.subscribe(trigger);
    if (getCurrentScope()) onScopeDispose(stop);
    return {
      get() {
        track();
        return signal.get();
      },
      set(value) {
        if (!signal.set) throw new TypeError("this signal is read-only");
        signal.set(value);
      },
    };
  });
}
