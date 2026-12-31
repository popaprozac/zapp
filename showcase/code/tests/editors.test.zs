import { expect } from "std/test";
import { App } from "zapp";
import { Editors } from "../editors.zs";

// The list's row, then each pane's tabs, with the one it shows in brackets.
@thread(main)
function seen(editors: Editors): String {
  const picked = editors.picked.peek();
  let all = `${picked ?? "none"}`;
  for (const pane of editors.panes) {
    const open = pane.open.peek();
    const shown = pane.shown.peek();
    all = `${all} |`;
    for (const name of open) {
      all = name == shown ? `${all} [${name}]` : `${all} ${name}`;
    }
  }
  return all;
}

// One app for the whole test: the signals are from the app's runtime.
@thread(main)
test "the list, the tabs and the keyboard agree on the open file" {
  let app = App.create();
  const runtime = app.runtime();
  const editors = Editors.create();   // two panes, unless CODE_PANES is set
  runtime.flush();
  expect(seen(editors)).toEqual("ferry.ts | [ferry.ts] | [ferry.ts]");

  editors.picked.set(Option.some("crew.ts"));
  runtime.flush();
  expect(seen(editors)).toEqual("crew.ts | ferry.ts [crew.ts] | [ferry.ts]");

  // A tab in the other pane, while the list still has the first pane's file.
  editors.press(1, "harbor.ts");
  runtime.flush();
  expect(seen(editors)).toEqual("harbor.ts | ferry.ts [crew.ts] | ferry.ts [harbor.ts]");

  editors.press(0, "ferry.ts");
  runtime.flush();
  expect(seen(editors)).toEqual("ferry.ts | [ferry.ts] crew.ts | ferry.ts [harbor.ts]");

  // A click in the other pane's page.
  editors.panes[0].typing.set(false);
  editors.panes[1].typing.set(true);
  runtime.flush();
  expect(seen(editors)).toEqual("harbor.ts | [ferry.ts] crew.ts | ferry.ts [harbor.ts]");

  // A click beside the list's rows.
  editors.picked.set(Option.none);
  runtime.flush();
  expect(seen(editors)).toEqual("harbor.ts | [ferry.ts] crew.ts | ferry.ts [harbor.ts]");
}
