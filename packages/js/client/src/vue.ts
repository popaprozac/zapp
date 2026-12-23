// Zapp signals as Vue refs. Call useSignal in setup() or another effect scope:
// the ref stops listening when that scope ends.

import { customRef, getCurrentScope, onScopeDispose, ref, shallowRef, type Ref, type ShallowRef } from "vue";
import type { ZAsyncSignal, ZSignal, ZWritableSignal } from "./index.ts";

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

// Refs for a value Z may still be loading. `data` keeps the last value while
// it loads again; `error` is why the last load failed.
export function useAsync<T>(signal: ZAsyncSignal<T>): {
  data: Readonly<ShallowRef<T | undefined>>;
  error: Readonly<ShallowRef<Error | undefined>>;
  loading: Readonly<Ref<boolean>>;
} {
  const data = shallowRef<T>();
  const error = shallowRef<Error>();
  const loading = ref(true);
  const stop = signal.subscribe((promise) => {
    loading.value = true;
    const settle = (failure: Error | undefined, value?: T) => {
      if (signal.get() !== promise) return;   // a newer load has started
      if (!failure) data.value = value;
      error.value = failure;
      loading.value = false;
    };
    promise.then((value) => settle(undefined, value), settle);
  });
  if (getCurrentScope()) onScopeDispose(stop);
  return { data, error, loading };
}
