// A page's cookies, which WebKit keeps per store. It has no way to ask for one
// address's: what goes there is picked from all of them.

import { thread } from "std/thread";
import WebKit from "WebKit/WebKit.h";
import { Cookie, CookieAnswer, CookieStep, SameSite, givenDomain, goesTo, lastsFor } from "../cookies.zs";

type Told = @thread(main) (answer: CookieAnswer) => void;

@thread(main)
internal function askCookies(page: WebKit.WKWebView, in url: String, in step: CookieStep, done: Told): void {
  const jar = page.configuration.websiteDataStore.httpCookieStore;
  const at = copy url;
  match (in step) {
    read => jar.getAllCookies(move (all): void => {
      let found = Array<Cookie>();
      let index: usize = 0;
      while (index < all.count) {
        const one = all.objectAtIndex(index);
        if (one instanceof WebKit.NSHTTPCookie && goes(one, in at)) found.push(given(one));
        index = index + 1;
      }
      done(CookieAnswer({ found: found, trouble: "" }));
    });
    set(cookie) => {
      const made = makeCookie(in url, in cookie);
      if (made == null) done(failed(`macOS couldn't make the cookie ${cookie.name}.`));
      else jar.setCookie(made, completionHandler: move (): void => done(failed("")));
    }
    drop(name) => {
      const wanted = copy name;
      jar.getAllCookies(move (all): void => dropNext(jar, all, 0, in at, in wanted, done));
    }
  }
}

// "" for nothing.
function failed(trouble: String): CookieAnswer {
  return CookieAnswer({ found: Array<Cookie>(), trouble: trouble });
}

// Deletes the next of them from `first` on, one after the other.
@thread(main)
function dropNext(jar: WebKit.WKHTTPCookieStore, all: WebKit.NSArray, first: usize, in url: String, in name: String, done: Told): void {
  let index = first;
  while (index < all.count) {
    const one = all.objectAtIndex(index);
    index = index + 1;
    if (!(one instanceof WebKit.NSHTTPCookie)) continue;
    const called: String = one.name;
    if (called != name || !goes(one, in url)) continue;
    const next = index;
    const at = copy url;
    const wanted = copy name;
    jar.deleteCookie(one, completionHandler: move (): void => dropNext(jar, all, next, in at, in wanted, done));
    return;
  }
  done(failed(""));
}

@thread(main)
function goes(cookie: WebKit.NSHTTPCookie, in url: String): boolean {
  const domain: String = cookie.domain;
  const path: String = cookie.path;
  return goesTo(in url, in domain, in path, cookie.secure);
}

@thread(main)
function given(cookie: WebKit.NSHTTPCookie): Cookie {
  const name: String = cookie.name;
  const value: String = cookie.value;
  const domain: String = cookie.domain;
  const path: String = cookie.path;
  const ends = cookie.expiresDate;
  let lasts: Option<f64> = Option.none;
  if (ends != null) lasts = Option.some(ends.timeIntervalSinceNow);
  const policy = cookie.sameSitePolicy;
  let same = SameSite.none;   // WebKit's word for a cookie that doesn't say
  if (policy != null) {
    if (policy.isEqualToString(WebKit.NSHTTPCookieSameSiteLax)) same = SameSite.lax;
    if (policy.isEqualToString(WebKit.NSHTTPCookieSameSiteStrict)) same = SameSite.strict;
  }
  return Cookie({ name: name, value: value, domain: givenDomain(in domain), path: path, secure: cookie.secure, httpOnly: cookie.HTTPOnly, sameSite: same, maxAge: lasts });
}

// Only the line a server would send can make a hidden cookie. A comma in such
// a line can begin another cookie, so the texts go in afterwards.
@thread(main)
function makeCookie(in url: String, in cookie: Cookie): WebKit.NSHTTPCookie | null {
  let line = "zapp=x";
  if (cookie.domain != "") line = `${line}; Domain=${cookie.domain}`;
  if (cookie.secure) line = `${line}; Secure`;
  if (cookie.httpOnly) line = `${line}; HttpOnly`;
  const same = match (cookie.sameSite) { none => "None"; lax => "Lax"; strict => "Strict"; };
  line = `${line}; SameSite=${same}`;
  match (lastsFor(in cookie)) {
    some(seconds) => line = `${line}; Max-Age=${seconds}`;
    none => {}
  }
  const address = WebKit.NSURL.URLWithString(copy url);
  if (address == null) return null;
  const fields = WebKit.NSMutableDictionary.new();
  const header: WebKit.NSString = copy line;
  const field: WebKit.NSString = "Set-Cookie";
  fields.setObject(header, forKey: field);
  const made = WebKit.NSHTTPCookie.cookiesWithResponseHeaderFields(fields, forURL: address);
  if (made.count == 0) return null;
  const first = made.objectAtIndex(0);
  if (!(first instanceof WebKit.NSHTTPCookie)) return null;
  const properties = first.properties;
  if (properties == null) return null;
  const all = WebKit.NSMutableDictionary.dictionaryWithDictionary(properties);
  const name: WebKit.NSString = copy cookie.name;
  const value: WebKit.NSString = copy cookie.value;
  const path: WebKit.NSString = copy cookie.path;
  all.setObject(name, forKey: WebKit.NSHTTPCookieName);
  all.setObject(value, forKey: WebKit.NSHTTPCookieValue);
  all.setObject(path, forKey: WebKit.NSHTTPCookiePath);
  return WebKit.NSHTTPCookie.cookieWithProperties(all);
}
