// A page's cookies, which WebView2 keeps per profile and gives only from a page
// that's open.
@thread(main);

import { Cookie, CookieAnswer, CookieStep, SameSite, givenDomain, keptDomain, lastsFor } from "../cookies.zs";
import host from "./pages.h";
import { WindowsPage, later, pageAt, whenOpen } from "./pages.zs";
import WebView2 from "./webview2.h";

type Told = @thread(main) (answer: CookieAnswer) => void;

const TURN: u64 = 25;       // milliseconds between looks at whether a cookie is gone,
const TURNS: i32 = 80;      // and how many

// WebView2's numbers for SameSite.
const LAX: i32 = 1;
const STRICT: i32 = 2;

export function askCookies(window: i32, view: i32, in url: String, in step: CookieStep, done: Told): void {
  match (pageAt(window, view)) {
    some(page) => {
      const at = copy url;
      const asked = copy step;
      whenOpen(page, move (): void => answer(attempt ask(page, in at, in asked, done), done));
    }
    none => done(failed("No page is showing."));
  }
}

// Tells of a call that failed; one that didn't tells by itself.
function answer(result: Result<void, WebView2.HRESULT>, done: Told): void {
  match (result) {
    success => {}
    failure(status) => {
      host.win_page_failed("reach a page's cookies", status);
      done(failed("WebView2 couldn't reach the cookies."));
    }
  }
}

// "" for nothing.
function failed(trouble: String): CookieAnswer {
  return CookieAnswer({ found: Array<Cookie>(), trouble: trouble });
}

function ask(page: WindowsPage, in url: String, in step: CookieStep, done: Told): void throws WebView2.HRESULT {
  const core = page.core;
  if (core == null) {
    done(failed("The page couldn't open."));
    return;
  }
  if (!(core instanceof WebView2.ICoreWebView2_13)) {
    done(failed("This PC's WebView2 is too old for it."));
    return;
  }
  const jar = try core.get_CookieManager();
  match (in step) {
    read => try jar.GetCookies(url, move (status, list) => {
      match (attempt read(list)) {
        success(found) => done(CookieAnswer({ found: found, trouble: "" }));
        failure(trouble) => answer(Result.failure(trouble), done);
      }
    });
    set(cookie) => {
      const domain = keptDomain(in url, in cookie.domain);
      const made = try jar.CreateCookie(cookie.name, cookie.value, domain, cookie.path);
      try made.put_IsSecure(cookie.secure);
      try made.put_IsHttpOnly(cookie.httpOnly);
      try made.put_SameSite(match (cookie.sameSite) { none => 0; lax => LAX; strict => STRICT; });
      match (lastsFor(in cookie)) {
        some(seconds) => try made.put_Expires(host.win_page_now() + f64(seconds));
        none => {}
      }
      try jar.AddOrUpdateCookie(made);
      try jar.GetCookies(url, move (status, list) => done(failed("")));   // which answers once it's in
    }
    drop(name) => try drop(page, jar, in url, in name, 0, done);
  }
}

// WebView2 doesn't say when a cookie is gone, and lists it for a moment after.
function drop(page: WindowsPage, in jar: WebView2.ICoreWebView2CookieManager, in url: String, in name: String, turn: i32, done: Told): void throws WebView2.HRESULT {
  const at = copy url;
  const wanted = copy name;
  const own = copy jar;
  try jar.GetCookies(url, move (status, list) => {
    match (attempt dropIn(own, list, in wanted)) {
      success(left) => {
        if (!left) done(failed(""));
        else if (turn == TURNS) done(failed(`WebView2 didn't delete the cookie ${wanted}.`));
        else {
          const url = copy at;
          const name = copy wanted;
          later(TURN, move (): void => answer(attempt dropAgain(page, in url, in name, turn + 1, done), done));
        }
      }
      failure(trouble) => answer(Result.failure(trouble), done);
    }
  });
}

function dropAgain(page: WindowsPage, in url: String, in name: String, turn: i32, done: Told): void throws WebView2.HRESULT {
  const core = page.core;
  if (core == null || !(core instanceof WebView2.ICoreWebView2_13)) {
    done(failed("The page went before it answered."));
    return;
  }
  const jar = try core.get_CookieManager();
  try drop(page, jar, in url, in name, turn, done);
}

// Deletes those called `name`; whether there were any.
function dropIn(in jar: WebView2.ICoreWebView2CookieManager, in list: WebView2.ICoreWebView2CookieList | null, in name: String): boolean throws WebView2.HRESULT {
  let any = false;
  if (list == null) return any;
  const count = try list.get_Count();
  let index: u32 = 0;
  while (index < count) {
    const one = try list.GetValueAtIndex(index);
    const called = try one.get_Name();
    if (called == name) {
      try jar.DeleteCookie(one);
      any = true;
    }
    index = index + 1;
  }
  return any;
}

function read(in list: WebView2.ICoreWebView2CookieList | null): Array<Cookie> throws WebView2.HRESULT {
  let found = Array<Cookie>();
  if (list == null) return found;
  const count = try list.get_Count();
  let index: u32 = 0;
  while (index < count) {
    const one = try list.GetValueAtIndex(index);
    found.push(try given(one));
    index = index + 1;
  }
  return found;
}

function given(in cookie: WebView2.ICoreWebView2Cookie): Cookie throws WebView2.HRESULT {
  const name = try cookie.get_Name();
  const value = try cookie.get_Value();
  const domain = try cookie.get_Domain();
  const path = try cookie.get_Path();
  const secure = try cookie.get_IsSecure();
  const hidden = try cookie.get_IsHttpOnly();
  const policy = try cookie.get_SameSite();
  let lasts: Option<f64> = Option.none;
  if (!(try cookie.get_IsSession())) lasts = Option.some(try cookie.get_Expires() - host.win_page_now());
  const same = policy == STRICT ? SameSite.strict : policy == LAX ? SameSite.lax : SameSite.none;
  return Cookie({ name: name, value: value, domain: givenDomain(in domain), path: path, secure: secure, httpOnly: hidden, sameSite: same, maxAge: lasts });
}
