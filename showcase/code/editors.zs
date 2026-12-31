// The state: which files are open in which pane, and where the cursor is.
@thread(main);

import process from "std/process";
import { Signal } from "signals";
import { signal, watch } from "zapp";
import { File, files } from "./sample.zs";

// What the page tells about its cursor.
export struct Place {
  line: i32;
  column: i32;
}

export class Pane {
  open: Signal<Array<String>>;   // its tabs, by file name
  shown: Signal<String>;         // the one it shows
  place: Signal<Place>;
  typing: Signal<boolean>;       // its page has the keyboard

  function show(name: String): void {
    const open = this.open.peek();
    let known = false;
    for (const other of open) {
      if (other == name) known = true;
    }
    if (!known) {
      let more = copy open;
      more.push(copy name);
      this.open.set(more);
    }
    this.shown.set(name);
  }
}

export class Editors {
  files: Array<File>;
  panes: Array<Pane>;
  active: Signal<usize>;     // the pane that had the keyboard last
  picked: Signal<Option<String>>;

  // What to start with comes from the environment: CODE_PANES (1 to 3) and
  // CODE_FILE.
  static function create(): Editors {
    const wanted = given("CODE_PANES");
    const count: usize = wanted == "1" ? 1 : wanted == "3" ? 3 : 2;
    const all = files();
    const asked = given("CODE_FILE");
    const first = asked == "" ? copy all[0].name : asked;
    let panes = Array<Pane>();
    while (panes.length < count) {
      panes.push(new Pane({
        open: signal(Array<String>(copy first)),
        shown: signal(copy first),
        place: signal(Place({ line: 1, column: 1 })),
        typing: signal(panes.length == 0),
      }));
    }
    const editors = new Editors({ files: all, panes: panes, active: signal(usize(0)), picked: signal(Option.some(first)) });
    let index: usize = 0;
    while (index < editors.panes.length) {
      const place = index;
      const pane = editors.panes[index];
      watch(move () => pane.typing.get(), move (before, now): void => {
        if (!now) return;
        editors.active.set(place);
        editors.picked.set(Option.some(pane.shown.get()));
      });
      index = index + 1;
    }
    // Only this shows what the list picked. What else shows a file sets picked
    // itself: a second watch, from the tab to the list, could undo this one.
    watch(move () => editors.picked.get(), move (before, now): void => {
      match (now) {
        some(name) => {
          const pane = editors.current();
          pane.show(name);
        }
        none => editors.picked.set(Option.some(editors.shown()));   // a click beside the rows
      }
    });
    return editors;
  }

  function current(): Pane {
    return this.panes[this.active.get()];
  }

  function shown(): String {
    const pane = this.current();
    return pane.shown.get();
  }

  function press(place: usize, name: String): void {
    const pane = this.panes[place];
    this.active.set(place);
    pane.show(copy name);
    pane.typing.set(true);
    this.picked.set(Option.some(name));
  }

  function status(): String {
    const pane = this.current();
    const { line, column } = pane.place.get();
    return `Line ${line}, column ${column}`;
  }
}

function given(in name: String): String {
  match (attempt process.environment(name)) {
    success(value) => {
      match (move value) {
        some(text) => return text;
        none => return "";
      }
    }
    failure(problem) => return "";
  }
}
