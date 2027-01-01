// What the find bar looks for, and what the page found. The page does the
// looking, as it draws the matches.
@thread(main);

import { Signal } from "signals";
import { animate, signal } from "zapp";
import { spring } from "./look.zs";

// What the page looks for, and what goes in its place.
export struct Query {
  text: String;
  replacement: String;
  matchCase: boolean;
  wholeWord: boolean;
  pattern: boolean;   // the text is a regular expression
}

export struct Found {
  count: i32;        // -1 before the page has looked; it stops at 10,000
  at: i32;           // which of them is selected, from 1, or 0 for none
  failed: boolean;   // the pattern isn't a regular expression
}

const most: i32 = 10000;

export class Find {
  open: Signal<boolean>;
  replacing: Signal<boolean>;   // the bar has its second row
  typing: Signal<boolean>;      // its field has the keyboard
  text: Signal<String>;
  replacement: Signal<String>;
  matchCase: Signal<boolean>;
  wholeWord: Signal<boolean>;
  pattern: Signal<boolean>;
  found: Signal<Found>;

  static function create(): Find {
    return new Find({
      open: signal(false), replacing: signal(false), typing: signal(false), text: signal(""), replacement: signal(""),
      matchCase: signal(false), wholeWord: signal(false), pattern: signal(false),
      found: signal(Found({ count: -1, at: 0, failed: false })),
    });
  }

  function query(): Query {
    return Query({
      text: this.text.get(), replacement: this.replacement.get(),
      matchCase: this.matchCase.get(), wholeWord: this.wholeWord.get(), pattern: this.pattern.get(),
    });
  }

  // `selected` is what the user selected in the text. It isn't a pattern, and
  // it isn't news while the user types in the bar.
  function start(selected: String, replacing: boolean): void {
    if (selected != "" && !this.pattern.get() && !this.typing.get()) this.text.set(selected);
    const find = this;
    animate(() => {
      find.replacing.set(replacing);
      find.open.set(true);
    }, spring());
    this.typing.set(true);
  }

  function close(): void {
    const find = this;
    animate(() => find.open.set(false), spring());
  }

  function toggleReplacing(): void {
    const find = this;
    animate(() => find.replacing.set(!find.replacing.get()), spring());
  }

  // How the search went, for the bar.
  function outcome(): String {
    const { count, at, failed } = this.found.get();
    if (this.text.get() == "" || count < 0) return "";
    if (failed) return "Not a pattern";
    if (count == 0) return "None";
    const all = count == most ? "10,000+" : `${count}`;
    return at == 0 ? copy all : `${at} of ${all}`;
  }

  function missed(): boolean {
    const { count, failed } = this.found.get();
    return this.text.get() != "" && (failed || count == 0);
  }
}
