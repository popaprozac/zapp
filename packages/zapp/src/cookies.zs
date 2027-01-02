// A web site's cookies, as WebViewRef gives and sets them, and the rules a
// browser has for them that not every platform checks.

import math from "std/math";
import { hostOf, lower, schemeOf } from "./navigation.zs";

// Whether a cookie goes along when another site's page makes the request.
export enum SameSite {
  none,      // always; only for a secure one
  lax,       // only as the user follows a link there
  strict,    // never
}

export struct Cookie {
  name: String;
  value: String;
  domain: String = "";          // "example.com" for the sites under it too; "" for the address's own host alone
  path: String = "/";           // it goes along to what's under that
  secure: boolean = false;      // only over https
  httpOnly: boolean = false;    // hidden from the page's scripts
  sameSite: SameSite = SameSite.lax;
  maxAge: Option<f64> = Option.none;   // the seconds it lasts; none until the app quits
}

// Why a page's cookies couldn't be read or set.
export struct CookieError {
  message: String;
}

// What WebViewRef asks of a page's store.
export enum CookieStep {
  read,
  set Cookie,
  drop String,     // the one with this name
}

export struct CookieAnswer {
  found: Array<Cookie>;    // for read
  trouble: String;         // "" for none
}

const LONGEST: f64 = 34560000;   // 400 days, which is as long as browsers keep one

// What's wrong with asking for the cookies of `url`, or with setting `cookie`
// there; "" for nothing.
export function refusedAddress(in url: String): String {
  const scheme = schemeOf(in url);
  if ((scheme == "https" || scheme == "http") && hostOf(in url) != "") return "";
  return `"${url}" isn't a web site's address, as https://example.com is.`;
}

export function refusedCookie(in url: String, in cookie: Cookie): String {
  const address = refusedAddress(in url);
  if (address != "") return address;
  if (cookie.name == "" || cookie.name.contains("=") || !fits(in cookie.name, true)) return `"${cookie.name}" can't be a cookie's name: it takes letters, digits and signs, but no space, comma, ; or =.`;
  if (!fits(in cookie.value, false)) return `The value of the cookie ${cookie.name} has a ; or a line break, which cookies can't.`;
  if (!cookie.path.startsWith("/") || !fits(in cookie.path, false)) return `"${cookie.path}" can't be the path of the cookie ${cookie.name}: it starts with / and has no ;.`;
  const domain = plainDomain(in cookie.domain);
  const host = hostOf(in url);
  if (domain != "" && host != domain && !host.endsWith(`.${domain}`)) return `${url} can't set the cookie ${cookie.name} for ${domain}.`;
  const secured = schemeOf(in url) == "https";
  if (cookie.secure && !secured) return `The cookie ${cookie.name} is secure, which needs an https address.`;
  if (cookie.sameSite == SameSite.none && !cookie.secure) return `The cookie ${cookie.name} has SameSite.none, which needs secure: true.`;
  return "";
}

// Whether a cookie's text can hold it. The name's rules are the stricter.
function fits(in text: String, name: boolean): boolean {
  let at: usize = 0;
  while (at < text.byteLength) {
    const byte = text.byteAt(at);
    if (byte < 32 || byte == 127 || byte == 59) return false;   // ;
    if (name && (byte == 32 || byte == 44)) return false;
    at = at + 1;
  }
  return true;
}

// The domain as an app gives it, without the dot browsers once wanted before it.
function plainDomain(in domain: String): String {
  return lower(domain.startsWith(".") ? domain.copyBytes(1, domain.byteLength) : copy domain);
}

// The domain as the platforms keep it: a dot first when it's for the sites
// under it too.
export function keptDomain(in url: String, in domain: String): String {
  const plain = plainDomain(in domain);
  return plain == "" ? hostOf(in url) : `.${plain}`;
}

// And the other way: "" for a host alone.
export function givenDomain(in kept: String): String {
  return kept.startsWith(".") ? kept.copyBytes(1, kept.byteLength) : "";
}

// How long it lasts, in whole seconds, if it outlives the app.
export function lastsFor(in cookie: Cookie): Option<i64> {
  match (cookie.maxAge) {
    some(age) => {
      if (age < 1) return Option.some(0);
      return Option.some(i64(math.floor(age > LONGEST ? LONGEST : age)));
    }
    none => return Option.none;
  }
}

// Whether a request to `url` carries a cookie that's kept with these. For a
// platform that only gives all of them.
export function goesTo(in url: String, in kept: String, in path: String, secure: boolean): boolean {
  if (secure && schemeOf(in url) != "https") return false;
  const host = hostOf(in url);
  const domain = lower(copy kept);
  if (host != domain && !(domain.startsWith(".") && `.${host}`.endsWith(domain))) return false;
  const asked = pathOf(in url);
  if (!asked.startsWith(path)) return false;
  return asked.byteLength == path.byteLength || path.endsWith("/") || asked.byteAt(path.byteLength) == 47;   // "/app" has "/app/x" and not "/apple"
}

function pathOf(in url: String): String {
  let at = schemeOf(in url).byteLength + 3;
  while (at < url.byteLength && !ends(url.byteAt(at)) && url.byteAt(at) != 47) {
    at = at + 1;
  }
  let end = at;
  while (end < url.byteLength && !ends(url.byteAt(end))) {
    end = end + 1;
  }
  return at == end ? "/" : url.copyBytes(at, end);
}

// A "?" or a "#".
function ends(byte: u8): boolean {
  return byte == 63 || byte == 35;
}
