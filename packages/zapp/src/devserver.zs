// The dev server `zapp dev` names in ZAPP_DEV_URL. A dev build forwards its
// pages' zapp://app requests there, so pages keep the app origin while the
// dev server serves them. Release builds never read it.

// The address without a trailing slash, when it is plain http on this
// machine: localhost, 127.0.0.1, or [::1], with an optional port. Anything
// else, such as another host or a path, is refused, so a dev build never
// forwards a page to another machine.
export function devServer(in value: String): Option<String> {
  const hostEnd = localHostEnd(in value);
  if (hostEnd == 0) return Option.none;
  let end = value.byteLength;
  if (end > hostEnd && value.byteAt(end - 1) == 47) end = end - 1;   // "/"
  let index = hostEnd;
  if (index < end) {
    if (value.byteAt(index) != 58) return Option.none;               // ":"
    index = index + 1;
    if (index == end) return Option.none;
    while (index < end) {
      const byte = value.byteAt(index);
      if (byte < 48 || byte > 57) return Option.none;                // a digit
      index = index + 1;
    }
  }
  return Option.some(value.copyBytes(0, end));
}

// Where the dev server at `server` serves `address`, a zapp://app URL: the
// same path and query on the server.
export function forwardedAddress(in server: String, in address: String): Option<String> {
  const origin = "zapp://app";
  if (!address.startsWith(origin)) return Option.none;
  const rest = address.copyBytes(origin.byteLength, address.byteLength);
  if (!rest.isEmpty && !rest.startsWith("/")) return Option.none;
  return Option.some(`${server}${rest}`);
}

// A document-start script for a page served by the dev server at `server`.
// WebKit can't open a WebSocket or send a beacon to zapp://app, and a dev
// server's page code that does either from the page's address (Bun's does
// both) throws: before the page's own code runs, or into an error overlay.
// So a socket to zapp://app goes to the server, and a beacon goes as a fetch,
// which the server gets like any other request. Vite's page code takes only
// the host from the page's address, so ws://app counts as zapp://app too.
export function devPageScript(in server: String): String {
  const socket = `ws${server.copyBytes(4, server.byteLength)}`;   // "http://…" to "ws://…"
  const onApp = `const o="zapp://app",at=(u)=>{const c=u.charAt(o.length);return u.startsWith(o)&&(c===""||"/?#".includes(c))};`;
  const sockets = `const W=globalThis.WebSocket;globalThis.WebSocket=class extends W{constructor(u,p){u=String(u).replace(/^ws:\\/\\/app:?(?=[/?#]|$)/,o);super(at(u)?"${socket}"+u.slice(o.length):u,p)}};`;
  const beacons = `const B=navigator.sendBeacon.bind(navigator);navigator.sendBeacon=(u,d)=>{const a=new URL(u,location.href).href;if(!at(a))return B(u,d);fetch(a,{method:"POST",body:d,keepalive:true}).catch(()=>{});return true};`;
  return `(()=>{${onApp}${sockets}${beacons}})();`;
}

function localHostEnd(in value: String): usize {
  if (value.startsWith("http://localhost")) return 16;
  if (value.startsWith("http://127.0.0.1")) return 16;
  if (value.startsWith("http://[::1]")) return 12;
  return 0;
}
