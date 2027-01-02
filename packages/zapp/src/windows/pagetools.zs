// What an app does with a page beyond showing it: find a text in it, save it as
// a PDF, mute it, and show the dev tools for it.
@thread(main);

import { caretBefore, findNothing } from "../find.zs";
import { PageFind, PageMatches } from "../host.zs";
import host from "./pages.h";
import { WindowsPage, afterwards, answerFind, coreAt, environmentNow, pageAt, report, whenOpen } from "./pages.zs";
import WebView2 from "./webview2.h";

// WebView2's own finder, without its bar: it marks every match and counts them.
// One from before 2025 has none, which finds nothing.
export function findInPage(window: i32, view: i32, in text: String, step: PageFind, done: @thread(main) (found: PageMatches) => void): void {
  match (pageAt(window, view)) {
    some(page) => {
      let own = page;
      own.finding = Option.some(done);
      match (attempt look(page, in text, step)) {
        success => {}
        failure(status) => {
          host.win_page_failed("look for a text", status);
          answerFind(page, PageMatches());
        }
      }
    }
    none => done(PageMatches());
  }
}

function look(page: WindowsPage, in text: String, step: PageFind): void throws WebView2.HRESULT {
  let own = page;
  const finder = try finderOf(page);
  if (finder == null) {
    answerFind(page, PageMatches());
    return;
  }
  if (text == "") {
    own.sought = "";
    const core = page.core;
    if (core != null) report("leave a page's match", attempt core.ExecuteScript(findNothing, move (status, said) => {}));
    try finder.Stop();
    answerFind(page, PageMatches());
    return;
  }
  if (text == page.sought) {   // it's there already: where it is now, or a step on
    const now = try matchesOf(finder);
    if (step == PageFind.text || now.count < 2) {
      answerFind(page, now);
      return;
    }
    own.turning = true;
    if (step == PageFind.next) try finder.FindNext();
    else try finder.FindPrevious();
    return;
  }
  const last = copy page.sought;
  const now = last == "" ? PageMatches() : try matchesOf(finder);
  own.sought = copy text;
  own.turning = false;
  own.looks = page.looks + 1;
  const look = page.looks;
  const core = page.core;
  if (now.at == 0 || core == null) {
    try start(page, finder);
    return;
  }
  // WebView2 starts a new text at the caret, or the page's top: a text that grew
  // by a letter would leave the match it's at.
  const caret = caretBefore(in last, now.at);
  const script = `(() => {${caret}})()`;
  try core.ExecuteScript(script, move (status, said) => {
    afterwards(move () => {
      const finder = page.finder;
      if (page.looks != look || page.sought == "" || finder == null) return;   // another text or page came since
      match (attempt start(page, finder)) {
        success => {}
        failure(status) => {
          host.win_page_failed("look for a text", status);
          answerFind(page, PageMatches());
        }
      }
    });
  });
}

// Looks for the text the page has now.
function start(page: WindowsPage, in finder: WebView2.ICoreWebView2Find): void throws WebView2.HRESULT {
  const environment = environmentNow();
  if (environment == null || !(environment instanceof WebView2.ICoreWebView2Environment15)) {
    answerFind(page, PageMatches());
    return;
  }
  const options = try environment.CreateFindOptions();
  const text = copy page.sought;
  try options.put_FindTerm(text);
  try options.put_ShouldHighlightAllMatches(true);
  try options.put_SuppressDefaultFindDialog(true);
  const look = page.looks;
  // Who hears the answer may look for another text at once, and WebView2 never
  // answers a Start made while it still tells of the last: it's done with that first.
  try finder.Start(options, move (status) => {
    afterwards(move () => {
      if (page.looks == look) found(page);   // else another page came since
    });
  });
}

// The page's finder, heard once: a step on answers when it says it's there.
function finderOf(page: WindowsPage): WebView2.ICoreWebView2Find | null throws WebView2.HRESULT {
  let own = page;
  const kept = page.finder;
  if (kept != null) return copy kept;
  const core = page.core;
  if (core == null || !(core instanceof WebView2.ICoreWebView2_28)) return null;
  const finder = try core.get_Find();
  try finder.add_ActiveMatchIndexChanged(move (sender, args) => {
    if (page.turning) found(page);
  });
  own.finder = copy finder;
  return finder;
}

function matchesOf(in finder: WebView2.ICoreWebView2Find): PageMatches throws WebView2.HRESULT {
  return PageMatches({ at: try finder.get_ActiveMatchIndex(), count: try finder.get_MatchCount() });
}

function found(page: WindowsPage): void {
  const finder = page.finder;
  if (finder == null) return;   // who waited has been told
  match (attempt matchesOf(finder)) {
    success(now) => answerFind(page, now);
    failure(status) => answerFind(page, PageMatches());
  }
}

export function savePage(window: i32, view: i32, in path: String, done: @thread(main) (in trouble: String) => void): void {
  const core = coreAt(window, view);
  if (core == null || !(core instanceof WebView2.ICoreWebView2_16)) {
    done("The page isn't open.");
    return;
  }
  const full = String.from(host.win_page_file(path));
  match (attempt core.PrintToPdf(full, null, move (status, saved) => {
    const trouble = status < 0 || !saved ? "WebView2 couldn't write the file." : "";
    done(in trouble);
  })) {
    success => {}
    failure(status) => {
      host.win_page_failed("save a page", status);
      done("WebView2 couldn't save the page.");
    }
  }
}

export function mutePage(window: i32, view: i32, muted: boolean): void {
  match (pageAt(window, view)) {
    some(page) => {
      let own = page;
      own.muted = muted;
      const core = page.core;
      if (core != null && core instanceof WebView2.ICoreWebView2_13) report("mute a page", attempt core.put_IsMuted(muted));
    }
    none => {}
  }
}

export function showTools(window: i32, view: i32): void {
  match (pageAt(window, view)) {
    some(page) => whenOpen(page, move (): void => {
      const core = page.core;
      if (core != null) report("show the dev tools", attempt core.OpenDevToolsWindow());
    });
    none => {}
  }
}
