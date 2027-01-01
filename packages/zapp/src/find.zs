// Finding a text in a page. Each platform's own find marks the matches; here is
// what WebKit doesn't say, and how one find waits for the one before it.

import json from "std/json";
import { thread } from "std/thread";
import { quote } from "./bridge.zs";
import { PageFind, PageMatches } from "./host.zs";

// WebKit's find goes on from the selection's end, so a text that grew by a
// letter would skip the match it's at. This has it start there again.
export const findFromHere: String = "const here = getSelection(); if (here.rangeCount) here.collapseToStart();";

// Ends a find: WebKit leaves its match selected.
export const findNothing: String = "getSelection().removeAllRanges();";

// The body of a function that gives PageMatches as JSON, for the match WebKit's
// find has selected. It reads a page's text as that find does: without regard
// to case or accents, and not across two blocks.
// shortcut: not in iframes, shadow roots or fields, whose matches WebKit finds too; count those if an app's pages need it.
export function countMatches(in text: String): String {
  return walk(in text, 0);
}

// The same walk, which puts the caret before match `number` as well. WebView2's
// find starts at the caret, but doesn't say where its match is.
export function caretBefore(in text: String, number: i32): String {
  return walk(in text, number);
}

function walk(in text: String, caret: i32): String {
  return `const fold = (text) => text.normalize("NFD").replace(/[\\p{M}\\xad]/gu, "").replace(/[‘’]/g, "'").replace(/[“”]/g, '"').replace(/\\s+/g, " ").toLowerCase();
const wanted = fold(${quote(copy text)});
const chosen = getSelection().rangeCount ? getSelection().getRangeAt(0) : null;
let at = 0, count = 0, block = null, text = "", mine = -1, parts = [];
const end = () => {
  const all = fold(text);
  for (let i = all.indexOf(wanted); i >= 0; i = all.indexOf(wanted, i + wanted.length)) {
    count++;
    if (mine >= i && mine < i + wanted.length) at = count;
    if (count == ${caret}) {
      const [node, before] = parts.findLast(([, before]) => fold(before).length <= i);
      let offset = 0;
      while (offset < node.data.length && fold(before + node.data.slice(0, offset + 1)).length <= i) offset++;
      getSelection().collapse(node, offset);
    }
  }
  text = "";
  mine = -1;
  parts = [];
};
const unseen = (node) => node.matches("script,style,noscript,template") || node.checkVisibility?.() === false && getComputedStyle(node).display != "contents";
const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, (node) =>
  node.nodeType == 3 ? (getComputedStyle(node.parentElement).visibility == "visible" ? 1 : 2) : unseen(node) ? 2 : node.localName == "br" ? 1 : 3);
while (wanted && walk.nextNode()) {
  const node = walk.currentNode;
  if (node.nodeType != 3) { end(); continue; }
  let own = node.parentElement;
  while (own.parentElement && getComputedStyle(own).display == "inline") own = own.parentElement;
  if (own != block) end();
  block = own;
  if (chosen && chosen.startContainer == node) mine = fold(text + node.data.slice(0, chosen.startOffset)).length;
  parts.push([node, text]);
  text += node.data;
}
end();
return JSON.stringify({ at, count });`;
}

// What that gave, for a find that did find its text.
export function matchesIn(in said: String): PageMatches {
  const read = attempt json.decode<PageMatches>(in said);
  const counted = match (read) {
    success(matches) => matches;
    failure(error) => PageMatches();
  };
  return counted.count > 0 ? counted : PageMatches({ at: 1, count: 1 });   // where the count doesn't reach
}

// Starts a find in the page, and calls `done` once with where that left it.
type Finder = @thread(main) (in text: String, step: PageFind, done: @thread(main) (found: PageMatches) => void) => void;

type Teller = @thread(main) (found: PageMatches) => void;

struct Search {
  text: String;
  step: PageFind;
  tells: Array<Teller>;
}

// A page's finds, one at a time: each goes on from where the last one ended.
@thread(main)
internal class Searches {
  private finder: Option<Finder>;   // none while no page shows
  private text: String;             // what findNext and findPrevious look for
  private queue: Array<Search>;
  private busy: boolean;            // the queue's first is under way

  constructor(finder: Option<Finder>) {
    this.finder = finder;
    this.text = "";
    this.queue = Array<Search>();
    this.busy = false;
  }

  function lastText(): String {
    return copy this.text;
  }

  // A text typed while another still waits takes its place, and answers both.
  function add(inout this, text: String, step: PageFind, tell: Teller): void {
    const typed = step == PageFind.text;
    if (typed) this.text = copy text;
    const last = this.queue.length;
    if (typed && last > (this.busy ? 1 : 0) && this.queue[last - 1].step == PageFind.text) {
      this.queue[last - 1].text = text;
      this.queue[last - 1].tells.push(tell);
      return;
    }
    this.queue.push(Search({ text: text, step: step, tells: Array<Teller>(tell) }));
  }

  // Starts the queue's first, unless it's under way.
  function next(inout this): boolean {
    if (this.busy || this.queue.length == 0) return false;
    this.busy = true;
    return true;
  }

  function first(): Search {
    return copy this.queue[0];
  }

  // The first has its answer: takes it off the queue and gives who waits.
  function end(inout this): Array<Teller> {
    let tells = Array<Teller>();
    if (!this.busy) return tells;   // the page went before its answer came
    let left = Array<Search>();
    let index: usize = 0;
    while (index < this.queue.length) {
      if (index == 0) tells = copy this.queue[0].tells;
      else left.push(copy this.queue[index]);
      index = index + 1;
    }
    this.queue = left;
    this.busy = false;
    return tells;
  }

  // The page is gone: gives all who wait.
  function stop(inout this): Array<Teller> {
    let tells = Array<Teller>();
    for (const each of this.queue) {
      for (const tell of each.tells) {
        tells.push(tell);
      }
    }
    this.queue = Array<Search>();
    this.busy = false;
    return tells;
  }

  function finds(): Option<Finder> {
    return this.finder;
  }
}

// Starts the next of `searches`, unless one is under way.
@thread(main)
internal function search(searches: Searches): void {
  let all = searches;
  if (!all.next()) return;
  const one = all.first();
  const done: Teller = move (found: PageMatches): void => {
    let ended = searches;
    tellAll(ended.end(), found);
    search(searches);
  };
  match (all.finds()) {
    some(find) => find(in one.text, one.step, done);
    none => done(PageMatches());
  }
}

// Answers all who wait for a page that's gone: it has no matches.
@thread(main)
internal function giveUp(searches: Searches): void {
  let all = searches;
  tellAll(all.stop(), PageMatches());
}

@thread(main)
function tellAll(tells: Array<Teller>, found: PageMatches): void {
  for (const tell of tells) {
    tell(copy found);
  }
}
