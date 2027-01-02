// Where the app's time goes. `zapp dev --trace` writes trace.json in the app's
// folder, and a built app started with ZAPP_TRACE=<file> writes that file: open
// it in Chrome's Performance panel or at ui.perfetto.dev. It has Zapp's own
// parts, by what they're for: the start, the app's handlers, effects, each
// window's layout, pages' loads and calls, and the requests the app answers.
// measure() adds the app's own.

import process from "std/process";
import { thread } from "std/thread";
import console from "./console.zs";
import native from "./watch.h";

// Runs `body`, gives back what it gives, and records how long it took as `name`.
// Without a trace it only runs it, so it can stay in the code.
//   const found = measure("Search", () => search(in words));
//   const notes = await measure("Load", async () => await load());
// A body that waits is the main thread's; any thread may measure the others. Z
// can't yet choose between these in `return measure(…)` for a body that doesn't
// throw: give the answer a name first.
export overload function measure<T>(name: String, in body: () => T): T {
  const from = native.zapp_trace_now();
  const answer = body();
  native.zapp_trace_part("app", name, from, false);
  return answer;
}

export overload function measure<T, E>(name: String, in body: () => T throws E): T throws E {
  const from = native.zapp_trace_now();
  const answer = attempt body();
  native.zapp_trace_part("app", name, from, false);
  match (move answer) {
    success(value) => return value;
    failure(error) => throw error;
  }
}

@thread(main)
export overload async function measure<T>(name: String, body: @thread(main) async () => T): T {
  const from = native.zapp_trace_now();
  const answer = await body();
  native.zapp_trace_part("app", name, from, true);
  return answer;
}

@thread(main)
export overload async function measure<T, E>(name: String, body: @thread(main) async () => T throws E): T throws E {
  const from = native.zapp_trace_now();
  const answer = attempt await body();
  native.zapp_trace_part("app", name, from, true);
  match (move answer) {
    success(value) => return value;
    failure(error) => throw error;
  }
}

// When one of Zapp's own parts begins, or 0 when nothing's recorded.
internal function began(): i64 {
  return native.zapp_trace_now();
}

// One of the app's handlers has run.
internal function handled(in name: String, from: i64): void {
  native.zapp_trace_part("handler", name, from, false);
}

// Zapp's own work is done. It comes after each event, mostly with nothing to
// do: what took under 10 microseconds is left out.
internal function worked(in name: String, from: i64): void {
  if (from != 0 && native.zapp_trace_now() - from >= 10000) native.zapp_trace_part("zapp", name, from, false);
}

// Something a page waited for has come, while the app did other things.
internal function answered(in name: String, from: i64): void {
  native.zapp_trace_part("page", name, from, true);
}

// Before anything that's recorded.
internal function startTrace(app: String): void {
  match (attempt process.environment("ZAPP_TRACE")) {
    success(given) => {
      const file = given ?? "";
      if (file != "" && !native.zapp_trace(file, app)) console.error(`ZAPP_TRACE: ${file} can't be written`);
    }
    failure(_) => {}
  }
}
