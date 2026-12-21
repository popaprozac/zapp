// zapp/screen: the displays, and where each one is. A window's position is
// in the same coordinates: points from the primary display's top-left
// corner, x to the right and y down.

import { Once, OnceLifetime } from "std/sync";
import { Frame } from "layout";
import { Screen } from "./host.zs";

export { Screen } from "./host.zs";

// Tracked: the displays, the primary one first. It changes as a display is
// connected, removed, rearranged or rescaled. Calling it before App.create()
// stops the program, as signal() does.
@thread(main)
export function allScreens(): Array<Screen> {
  const link = screening.get();
  return link.all();
}

// Tracked: the display with the menu bar; none when there is no display.
@thread(main)
export function primaryScreen(): Option<Screen> {
  const all = allScreens();
  for (const screen of all) {
    if (screen.primary) return Option.some(copy screen);
  }
  return Option.none;
}

// Whether two lists of displays are the same, display by display.
internal function sameScreens(in a: Array<Screen>, in b: Array<Screen>): boolean {
  if (a.length != b.length) return false;
  let index: usize = 0;
  while (index < a.length) {
    if (a[index].id != b[index].id || a[index].name != b[index].name || a[index].scale != b[index].scale || a[index].primary != b[index].primary) return false;
    if (!sameFrame(a[index].frame, b[index].frame) || !sameFrame(a[index].visibleFrame, b[index].visibleFrame)) return false;
    index = index + 1;
  }
  return true;
}

function sameFrame(a: Frame, b: Frame): boolean {
  return a.x == b.x && a.y == b.y && a.width == b.width && a.height == b.height;
}

// The App App.create() made, which allScreens() reaches through this link:
// zapp.zs imports this module, so this one can't name App.
@thread(main)
internal class Screening {
  all: @thread(main) () => Array<Screen>;
}

const screening = Once<Screening>();

// Makes `link` the one allScreens() uses, until the lifetime is dropped.
@thread(main)
internal function publishScreening(link: Screening): OnceLifetime<Screening> {
  return screening.initialize(move link);
}
