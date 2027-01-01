import { SearchQuery, closeSearchPanel, getSearchQuery, openSearchPanel, search, searchPanelOpen, setSearchQuery } from "@codemirror/search";
import type { SelectionRange } from "@codemirror/state";
import { EditorView, type ViewUpdate } from "@codemirror/view";
import { connect } from "@zapp/client";
import type { Query } from "../zapp.gen.d.ts";

// The page's half of the find bar. The bar is native, in findbar.zx: it says what
// to look for, and hears how many there are.

const zapp = connect("editor");

const most = 10_000;   // the page counts no further
const covered = 100;   // points at the bottom, by the bar

let starts: number[] = [];   // where each match is
let counting = 0;            // a timer

// Always a pattern to CodeMirror. Its search for plain text goes letter by
// letter, which takes 20 times as long in a big file.
export function searchFor({ text, replacement, matchCase, wholeWord, pattern }: Query): SearchQuery {
  return new SearchQuery({
    search: pattern ? text : text.replace(/[\\^$.*+?()[\]{}|]/g, "\\$&"),
    replace: pattern ? replacement : replacement.replaceAll("$", "$$$$"),
    literal: !pattern,   // else \n in the replacement is a new line
    regexp: true,
    caseSensitive: matchCase,
    wholeWord,
  });
}

// A match that shows already leaves the text still. Others come to the middle,
// and sideways no further than they have to.
export function scrollTo(range: SelectionRange, view: EditorView): ReturnType<typeof EditorView.scrollIntoView> {
  const at = view.coordsAtPos(range.from);
  const seen = at && at.top > 0 && at.bottom < innerHeight - covered;
  view.scrollDOM.scrollLeft = 0;
  return EditorView.scrollIntoView(range, { y: seen ? "nearest" : "center" });
}

export const finding = [
  search({ createPanel: () => ({ dom: document.createElement("div") }), scrollToMatch: scrollTo }),
  EditorView.scrollMargins.of(({ state }) => (searchPanelOpen(state) ? { bottom: covered } : null)),
  EditorView.updateListener.of((update: ViewUpdate) => {
    if (!searchPanelOpen(update.state)) return;
    if (update.docChanged) {
      clearTimeout(counting);
      counting = setTimeout(count, 100, update.view);
    } else if (update.selectionSet) tell(update.view);
  }),
];

// Looks for what the bar has now. `seek` goes to the nearest match too, as
// while the user types in the bar.
export function find(view: EditorView, seek: boolean): void {
  const open = zapp.signals.finding.get();
  const query = searchFor(zapp.signals.query.get());
  const before = getSearchQuery(view.state);
  const same = query.search === before.search && query.caseSensitive === before.caseSensitive && query.wholeWord === before.wholeWord;
  // Opening it takes the selection for a query, so the query comes after.
  if (open !== searchPanelOpen(view.state)) (open ? openSearchPanel : closeSearchPanel)(view);
  view.dispatch({ effects: setSearchQuery.of(query) });
  if (!open) return;
  if (seek && !same && query.valid) {
    const from = query.getCursor(view.state, view.state.selection.main.from).next();
    const { done, value } = from.done ? query.getCursor(view.state).next() : from;
    if (!done) {
      view.dispatch({ selection: { anchor: value.from, head: value.to }, userEvent: "select.search" });
      view.dispatch({ effects: scrollTo(view.state.selection.main, view) });
    }
  }
  count(view);
}

function count(view: EditorView): void {
  clearTimeout(counting);
  const query = getSearchQuery(view.state);
  starts = [];
  if (query.valid) {
    const matches = query.getCursor(view.state);
    for (let match = matches.next(); !match.done && starts.length < most; match = matches.next()) starts.push(match.value.from);
  }
  tell(view);
}

function tell(view: EditorView): void {
  const { search: text, valid } = getSearchQuery(view.state);
  const { from, empty } = view.state.selection.main;
  const now = { count: text ? starts.length : -1, at: empty ? 0 : starts.indexOf(from) + 1, failed: text !== "" && !valid };
  const before = zapp.signals.found.get();
  if (now.count !== before.count || now.at !== before.at || now.failed !== before.failed) zapp.signals.found.set(now);
}
