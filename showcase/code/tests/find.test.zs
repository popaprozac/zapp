import { expect } from "std/test";
import { App } from "zapp";
import { Find, Found } from "../find.zs";

// Signals read as they were at the last flush, which an app's loop does.
@thread(main)
function flush(in app: App): void {
  const runtime = app.runtime();
  runtime.flush();
}

// The text the bar has after Find was chosen with `selected` selected.
@thread(main)
function startWith(in app: App, find: Find, selected: String): String {
  find.start(selected, false);
  flush(app);
  return find.text.get();
}

@thread(main)
function after(in app: App, find: Find, count: i32, at: i32, failed: boolean): String {
  find.found.set(Found({ count: count, at: at, failed: failed }));
  flush(app);
  return find.outcome();
}

// One test, as a process makes one app.
@thread(main)
test "the find bar takes what's selected, and says how the search went" {
  const app = App.create();
  const find = Find.create();
  expect(after(app, find, 3, 1, false)).toEqual("");   // nothing to look for

  expect(startWith(app, find, "tide")).toEqual("tide");
  expect(find.open.get()).toEqual(true);
  expect(startWith(app, find, "berth")).toEqual("tide");   // the bar has the keyboard
  find.typing.set(false);
  flush(app);
  expect(startWith(app, find, "")).toEqual("tide");   // nothing selected
  find.typing.set(false);
  flush(app);
  expect(startWith(app, find, "berth")).toEqual("berth");
  find.typing.set(false);
  find.pattern.set(true);
  flush(app);
  expect(startWith(app, find, "a.b")).toEqual("berth");   // selected text isn't a pattern

  expect(after(app, find, -1, 0, false)).toEqual("");   // the page hasn't looked
  expect(after(app, find, 17, 3, false)).toEqual("3 of 17");
  expect(after(app, find, 17, 0, false)).toEqual("17");
  expect(after(app, find, 10000, 2, false)).toEqual("2 of 10,000+");
  expect(find.missed()).toEqual(false);
  expect(after(app, find, 0, 0, false)).toEqual("None");
  expect(find.missed()).toEqual(true);
  expect(after(app, find, 0, 0, true)).toEqual("Not a pattern");
}
