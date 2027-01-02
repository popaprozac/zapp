// A page's cookies, which WebKitGTK keeps per network session.
@thread(main);

import { Cookie, CookieAnswer, CookieStep, SameSite, givenDomain, keptDomain, lastsFor } from "../cookies.zs";
import gnome from "./gnome.h";
import { webAt } from "./pages.zs";

type Told = @thread(main) (answer: CookieAnswer) => void;

export function askCookies(window: i32, view: i32, in url: String, in step: CookieStep, done: Told): void {
  const web = webAt(window, view);
  if (web == null) {
    done(failed("No page is showing."));
    return;
  }
  const session = gnome.webkit_web_view_get_network_session(web);
  const jar = gnome.webkit_network_session_get_cookie_manager(session);
  match (in step) {
    read => gnome.webkit_cookie_manager_get_cookies_then(jar, url, null, move (source, result) => {
      const all = gnome.webkit_cookie_manager_get_cookies_finish(source, result, null);
      let found = Array<Cookie>();
      if (all != null) {
        let index: u32 = 0;
        while (true) {
          const one = gnome.gnome_cookies_nth(all, index);
          if (one == null) break;
          found.push(given(in one));
          index = index + 1;
        }
      }
      done(CookieAnswer({ found: found, trouble: "" }));
    });
    set(cookie) => {
      const made = makeCookie(in url, in cookie);
      gnome.webkit_cookie_manager_add_cookie_then(jar, made, null, move (source, result) => {
        const kept = gnome.webkit_cookie_manager_add_cookie_finish(source, result, null);
        done(failed(kept != 0 ? "" : "WebKit didn't keep the cookie."));
      });
    }
    drop(name) => {
      const wanted = copy name;
      gnome.webkit_cookie_manager_get_cookies_then(jar, url, null, move (source, result) => {
        const all = gnome.webkit_cookie_manager_get_cookies_finish(source, result, null);
        const dropping = new Dropping({ left: 1, trouble: "", done: done });
        if (all != null) dropAll(source, in all, in wanted, dropping);
        dropping.one("");
      });
    }
  }
}

// "" for nothing.
function failed(trouble: String): CookieAnswer {
  return CookieAnswer({ found: Array<Cookie>(), trouble: trouble });
}

// Cookies being deleted, and who waits for the last.
class Dropping {
  left: i32;
  trouble: String;
  done: Told;

  function one(inout this, trouble: String): void {
    if (trouble != "") this.trouble = copy trouble;
    this.left = this.left - 1;
    const done = this.done;
    if (this.left == 0) done(failed(copy this.trouble));
  }
}

function dropAll(in jar: gnome.GObject, in all: gnome.GList, in name: String, dropping: Dropping): void {
  let index: u32 = 0;
  while (true) {
    const one = gnome.gnome_cookies_nth(all, index);
    if (one == null) return;
    index = index + 1;
    const called = gnome.soup_cookie_get_name(one);
    if (String.from(called) != name) continue;
    let waits = dropping;
    waits.left = waits.left + 1;
    gnome.webkit_cookie_manager_delete_cookie_then(jar, one, null, move (source, result) => {
      const gone = gnome.webkit_cookie_manager_delete_cookie_finish(source, result, null);
      let told = dropping;
      told.one(gone != 0 ? "" : "WebKit didn't delete a cookie.");
    });
  }
}

function given(in cookie: gnome.SoupCookie): Cookie {
  const name = gnome.soup_cookie_get_name(cookie);
  const value = gnome.soup_cookie_get_value(cookie);
  const kept = gnome.soup_cookie_get_domain(cookie);
  const path = gnome.soup_cookie_get_path(cookie);
  const ends = gnome.soup_cookie_get_expires(cookie);
  let lasts: Option<f64> = Option.none;
  if (ends != null) lasts = Option.some(f64(gnome.g_date_time_to_unix(ends)) - f64(gnome.g_get_real_time()) / 1000000);
  const policy = gnome.soup_cookie_get_same_site_policy(cookie);
  const same = policy == gnome.SOUP_SAME_SITE_POLICY_STRICT ? SameSite.strict : policy == gnome.SOUP_SAME_SITE_POLICY_LAX ? SameSite.lax : SameSite.none;
  const domain = String.from(kept);
  return Cookie({ name: String.from(name), value: String.from(value), domain: givenDomain(in domain), path: String.from(path), secure: gnome.soup_cookie_get_secure(cookie) != 0, httpOnly: gnome.soup_cookie_get_http_only(cookie) != 0, sameSite: same, maxAge: lasts });
}

function makeCookie(in url: String, in cookie: Cookie): gnome.SoupCookie {
  const domain = keptDomain(in url, in cookie.domain);
  const lasts = i32(lastsFor(in cookie) ?? -1);   // -1 until the app quits
  const made = gnome.soup_cookie_new(cookie.name, cookie.value, domain, cookie.path, lasts);
  gnome.soup_cookie_set_secure(made, cookie.secure ? 1 : 0);
  gnome.soup_cookie_set_http_only(made, cookie.httpOnly ? 1 : 0);
  gnome.soup_cookie_set_same_site_policy(made, match (cookie.sameSite) { none => gnome.SOUP_SAME_SITE_POLICY_NONE; lax => gnome.SOUP_SAME_SITE_POLICY_LAX; strict => gnome.SOUP_SAME_SITE_POLICY_STRICT; });
  return made;
}
