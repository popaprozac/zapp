// Where a page may go. The platform reports each place a page would go and does
// what PageRules answers. An app's own page stays on the app's own origin and a
// web site goes where it leads, unless the WebView's onNavigate says otherwise;
// what asks for a new window opens in the default browser or mail app.

// Somewhere a page would go, as onNavigate hears of it.
export struct NavigationRequest {
  url: String;
  scheme: String;               // "https", in lowercase
  host: String;                 // "example.com", in lowercase and without a port
  newWindow: boolean;           // target=_blank or window.open
}

export enum NavigationPolicy {
  allow,          // show it in the page, also what asked for a new window
  openOutside,    // open it in the default browser or mail app
  cancel,
}

// The origin of the app's own pages.
export const appOrigin: String = "zapp://app";

// The frame a move would load in.
export enum MoveTarget {
  mainFrame,
  iframe,
  newWindow,      // target=_blank or window.open: no frame yet
}

// A move as the platform reports it.
export struct PageMove {
  url: String;                  // "" when there is none
  target: MoveTarget;
  download: boolean;            // `<a download>`
}

// What the platform does with one.
export enum PageStep {
  allow,
  load,           // a page in the main frame: refresh its bridge's snapshot, then allow
  here,           // it asked for a new window: load it in the main frame
  download,       // save it to the Downloads folder
  cancel,
  openOutside,    // cancel, and open it in the default browser or mail app
}

// One WebView's rules.
@thread(main)
export class PageRules {
  home: String;                 // the origin the page is for: the app's, or its web site's
  asks: Option<@thread(main) (in going: NavigationRequest) => NavigationPolicy>;
  private sent: String;         // the origin the app itself has just sent it to, or ""

  constructor(asks: Option<@thread(main) (in going: NavigationRequest) => NavigationPolicy>) {
    this.home = copy appOrigin;
    this.asks = asks;
    this.sent = "";
  }

  // The app shows the web site at `origin` now.
  function send(inout this, in origin: String): void {
    this.home = copy origin;
    this.sent = copy origin;
  }

  // It loads the page at `address` again, which it showed: not asked about.
  function again(inout this, in address: String): void {
    this.sent = originOf(in address);
  }

  function step(inout this, in move: PageMove): PageStep {
    const scheme = schemeOf(in move.url);
    if (scheme == "") return PageStep.cancel;
    const web = scheme == "https" || scheme == "http";
    const site = this.home != appOrigin;
    // An iframe can't save files.
    if (move.download) {
      const home = copy this.home;
      return maySave(in home, in move.url) && isMainFrame(move.target) ? PageStep.download : PageStep.cancel;
    }
    let opens = false;
    match (move.target) {
      iframe => return PageStep.allow;    // iframes can't reach the bridge
      mainFrame => {
        const origin = originOf(in move.url);
        if (origin == appOrigin) return site ? PageStep.cancel : PageStep.load;
        const sent = this.sent != "" && origin == this.sent;
        this.sent = "";
        if (sent) return PageStep.load;
      }
      newWindow => opens = true;
    }
    if (!opensOutside(in scheme)) return PageStep.cancel;
    const asks = this.asks;
    match (asks) {
      some(ask) => {
        const going = NavigationRequest({ url: copy move.url, scheme: scheme, host: hostOf(in move.url), newWindow: opens });
        match (ask(in going)) {
          allow => {
            if (!web) return PageStep.openOutside;   // no page shows a mail link
            if (!opens) return PageStep.load;
            this.sent = originOf(in move.url);
            return PageStep.here;
          }
          openOutside => return PageStep.openOutside;
          cancel => return PageStep.cancel;
        }
      }
      none => return site && web && !opens ? PageStep.load : PageStep.openOutside;
    }
  }
}

// Whether a page for `home` may save what an `<a download>` names. WebKit's
// downloader can't fetch zapp:// URLs, and an app's page has no business
// fetching a site's.
export function maySave(in home: String, in address: String): boolean {
  const scheme = schemeOf(in address);
  if (scheme == "blob" || scheme == "data") return true;
  return home != appOrigin && (scheme == "https" || scheme == "http");
}

// Web and mail links go to the user's browser or mail app; others are dropped.
export function opensOutside(in scheme: String): boolean {
  return scheme == "https" || scheme == "http" || scheme == "mailto";
}

// The origin whose page may have the bridge of a page for `home`: its own, but
// not one that anyone between could write to. "" for none.
export function bridgeOrigin(in home: String): String {
  if (!home.startsWith("http://")) return copy home;
  const host = hostOf(in home);
  const here = host == "localhost" || host.endsWith(".localhost") || host == "127.0.0.1" || host == "[::1]";
  return here ? copy home : "";
}

// `address`'s scheme in lowercase; "" when it has none. A single letter is a
// drive, not a scheme.
export function schemeOf(in address: String): String {
  let index: usize = 0;
  while (index < address.byteLength) {
    const byte = address.byteAt(index);
    if (byte == 58) return index > 1 ? lower(address.copyBytes(0, index)) : "";   // ":"
    const letter = (byte | 32) >= 97 && (byte | 32) <= 122;
    const later = (byte >= 48 && byte <= 57) || byte == 43 || byte == 45 || byte == 46;   // digits + - .
    if (!letter && (index == 0 || !later)) return "";
    index = index + 1;
  }
  return "";
}

// `address`'s host in lowercase, without a name, password or port; "" when it
// has none.
export function hostOf(in address: String): String {
  const place = placeIn(in address);
  return place.copyBytes(0, portAt(in place));
}

// `address`'s origin as a page's location.origin has it: scheme, host, and a
// port that isn't the scheme's own. "" for an address without a host.
export function originOf(in address: String): String {
  const scheme = schemeOf(in address);
  const place = placeIn(in address);
  const cut = portAt(in place);
  if (cut == 0) return "";
  const port = cut < place.byteLength ? place.copyBytes(cut + 1, place.byteLength) : "";
  const usual = port == "" || (scheme == "https" && port == "443") || (scheme == "http" && port == "80");
  return usual ? `${scheme}://${place.copyBytes(0, cut)}` : `${scheme}://${place}`;
}

// What's between "//" and the path, in lowercase, without a name and password:
// "example.com:8080".
function placeIn(in address: String): String {
  const start = schemeOf(in address).byteLength + 3;
  if (start == 3 || address.byteLength < start || address.copyBytes(start - 3, start) != "://") return "";
  let first = start;
  let index = start;
  while (index < address.byteLength) {
    const byte = address.byteAt(index);
    if (byte == 47 || byte == 92 || byte == 63 || byte == 35) break;   // / \ ? #
    if (byte == 64) first = index + 1;   // "@": what's before it is a name
    index = index + 1;
  }
  return lower(address.copyBytes(first, index));
}

// Where the port's ":" is in `place`, or its end. An IPv6 host has its own, in
// brackets.
function portAt(in place: String): usize {
  let index = place.byteLength;
  while (index > 0) {
    const byte = place.byteAt(index - 1);
    if (byte == 58) return index - 1;
    if (byte < 48 || byte > 57) break;
    index = index - 1;
  }
  return place.byteLength;
}

export function lower(text: String): String {
  let bytes = Array<u8>();
  let index: usize = 0;
  while (index < text.byteLength) {
    const byte = text.byteAt(index);
    bytes.push(byte >= 65 && byte <= 90 ? byte + 32 : byte);
    index = index + 1;
  }
  match (attempt String.fromBytes(bytes.slice(0, bytes.length))) {
    success(made) => return made;
    failure(error) => return "";
  }
}

function isMainFrame(target: MoveTarget): boolean {
  match (target) {
    mainFrame => return true;
    _ => return false;
  }
}
