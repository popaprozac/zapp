// State the whole app shares. The menu bar, the main window, and the
// Controls window read it with state.get(); nothing passes it to them. Plain
// Z, with no markup, so it's a .zs file.
@thread(main);

import { Once } from "std/sync";
import { Position } from "layout";
import { Signal } from "signals";

export class AppState {
  count: Signal<i32>;
  stickyAt: Signal<Position>;   // the sticky note's top-left corner, kept while it's closed
}

export const state: Once<AppState> = Once<AppState>();
