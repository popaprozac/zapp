// State the whole app shares: the menu bar, the windows and the main window's
// topics read it with state.get(); nothing passes it to them. The main window
// builds a topic each time it's picked, so what a topic must keep is here too.
// Plain Z, with no markup, so it's a .zs file.
@thread(main);

import { Once } from "std/sync";
import { delay } from "std/time";
import { Position, Size } from "layout";
import { AsyncMemo, NotReady, Signal } from "signals";
import { Rgb, WebViewRef, memo, setting, signal } from "zapp";
import { Database } from "zapp/database";
import { WindowRef } from "zapp/window";
import { primaryScreen } from "zapp/screen";

export struct Month {
  name: String;
  sold: i32;   // from 0 to 100
}

export class AppState {
  count: Signal<i32>;
  note: Signal<String>;
  submits: Signal<i32>;
  notes: Database;              // the Database topic's
  sales: Signal<Array<Month>>;  // the Canvas topic's chart
  // The sidebar's selection, and the topic it shows: a click on an empty spot
  // selects nothing, and the topic stays.
  picked: Signal<Option<String>>;
  topic: Signal<String>;
  // The page sets the first name; Z loads the full one, and both show it.
  person: Signal<String>;
  fullName: AsyncMemo<String>;
  // The main window and its page.
  window: WindowRef;
  page: WebViewRef;
  size: Signal<Size>;
  fullscreen: Signal<boolean>;
  minimized: Signal<boolean>;
  zoomed: Signal<boolean>;
  focused: Signal<boolean>;
  pageZoom: Signal<f64>;
  muted: Signal<boolean>;       // whether the page makes no sound
  stickyAt: Signal<Position>;   // the sticky note's top-left corner, kept while it's closed
  glass: Signal<usize>;         // what's behind the glass window, by glassNames()
  passes: Signal<boolean>;      // whether the mouse goes through it
  link: Signal<String>;         // the last link opened with the app's scheme
  clicked: Signal<String>;      // the last notification clicked, with its button and text
  arguments: Signal<String>;    // what the app was last started with in a terminal
  asks: Signal<boolean>;        // whether it asks before it quits
  wakes: Signal<i32>;           // how many times the computer woke since launch
  posted: Signal<i32>;          // how many notifications Z has posted
  working: Signal<boolean>;     // whether the app's icon has a bar, and how full it is
  done: Signal<f64>;
  updates: Signal<String>;      // how the last look for an update went
  newer: Signal<String>;        // the version it found, "" for none
  last: Signal<String>;         // the page's last line, sent over a channel
  // Settings, so the next run starts with them.
  theme: Signal<String>;        // one of themes.zs's names
  accent: Signal<Rgb>;          // the Custom theme's, picked in the page
  themed: Signal<boolean>;      // whether Zapp draws the controls, in the theme's look

  // Call it once, after App.create().
  static function create(notes: Database): AppState {
    const picked = signal(Option<String>.some("Overview"));
    const person = signal("Ada");
    return new AppState({
      count: signal(i32(0)),
      note: signal(""),
      submits: signal(i32(0)),
      notes: notes,
      sales: signal(firstYear()),
      picked: picked,
      topic: signal(move (in previous: Option<String>): String => picked.get() ?? copy previous ?? "Overview"),
      person: person,
      fullName: memo(move () => person.get(), async move (name) => try await fetchFullName(name)),
      window: new WindowRef(),
      page: new WebViewRef(),
      size: signal(Size({ width: 1080, height: 700 })),
      fullscreen: signal(false),
      minimized: signal(false),
      zoomed: signal(false),
      focused: signal(false),
      pageZoom: signal(f64(1)),
      muted: signal(false),
      stickyAt: signal(stickyCorner(false)),
      glass: signal(usize(1)),
      passes: signal(false),
      link: signal(""),
      clicked: signal(""),
      arguments: signal("None"),
      asks: signal(false),
      wakes: signal(i32(0)),
      posted: signal(i32(0)),
      working: signal(false),
      done: signal(f64(40)),
      updates: signal("Not checked yet"),
      newer: signal(""),
      last: signal("What the page does shows here"),
      theme: setting("theme", "Platform"),
      accent: setting("accent", Rgb({ red: 0.05, green: 0.58, blue: 0.53 })),
      themed: setting("themed", false),
    });
  }
}

export const state: Once<AppState> = Once<AppState>();

function firstYear(): Array<Month> {
  return Array<Month>(
    Month({ name: "Jan", sold: 42 }), Month({ name: "Feb", sold: 55 }), Month({ name: "Mar", sold: 38 }),
    Month({ name: "Apr", sold: 61 }), Month({ name: "May", sold: 74 }), Month({ name: "Jun", sold: 15 }),
    Month({ name: "Jul", sold: 49 }), Month({ name: "Aug", sold: 83 }), Month({ name: "Sep", sold: 67 }),
    Month({ name: "Oct", sold: 90 }), Month({ name: "Nov", sold: 58 }), Month({ name: "Dec", sold: 72 })
  );
}

// A pretend server, for a value the page waits for.
async function fetchFullName(name: String): String throws NotReady {
  await delay(1200);
  if (name == "Nobody") throw NotReady.failed("nobody by that name");
  return name == "Ada" ? "Ada Lovelace" : "Grace Hopper";
}

// The sticky note's spot 24 points in from a top corner of the primary
// display's area outside the menu bar and Dock.
export function stickyCorner(left: boolean): Position {
  match (primaryScreen()) {
    some(screen) => {
      const area = screen.visibleFrame;
      const x = left ? area.x + 24 : area.x + area.width - 300 - 24;
      return Position({ x: x, y: area.y + 24 });
    }
    none => return Position({ x: 100, y: 100 });
  }
}
