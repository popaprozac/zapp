// A page's web requests on Windows, by WinHTTP.
@thread(main);

import { Once, OnceLifetime, OnceState } from "std/sync";
import { Bytes } from "../bridge.zs";
import { hostOf, originOf } from "../navigation.zs";
import { WebEvent, WebHead, WebRequest, WebTask } from "../platform.zs";
import { PageHeader, sameName } from "../requests.zs";
import win from "./web.h";

type Heard = @thread(main) (event: WebEvent) => void;

// WinHTTP's numbers, which Z can't read from its header.
const AUTOMATIC_PROXY: u32 = 4;
const ASYNC: u32 = 268435456;
const SECURE: u32 = 8388608;
const AS_WRITTEN: u32 = 192;             // the address: the page's browser wrote it
const ADD: u32 = 536870912;
const RESPONSE_TIMEOUT: u32 = 7;         // options
const TURNED_OFF: u32 = 63;
const DECOMPRESSION: u32 = 118;
const PROTOCOLS: u32 = 133;
const SENT: u32 = 4194304;               // what it tells
const ANSWERED: u32 = 131072;
const READY: u32 = 262144;
const CAME: u32 = 524288;
const FAILED: u32 = 2097152;
const LOST: u32 = 12030;                 // an error

// What asks, kept so that one connection to a site does for many requests.
class Web {
  session: win.HINTERNET;
  life: Option<OnceLifetime<Web>>;       // its own: it stays for as long as the app runs
}

const root = Once<Web>();

class Trip {
  heard: Heard;
  server: Option<win.HINTERNET>;
  request: Option<win.HINTERNET>;        // none once it's over
  hasBody: boolean;                      // not asked for with HEAD
  held: boolean;
  reading: boolean;                      // WinHTTP is to tell when the next piece has come
  left: Option<f64>;                     // how much is to come, where the server said
}

export function sendRequest(in request: WebRequest, heard: Heard): WebTask throws String {
  if (root.state() != OnceState.initialized) try openWeb();
  const web = root.get();
  const origin = originOf(in request.url);
  const secure = origin.startsWith("https://");
  const server = win.WinHttpConnect(web.session, hostOf(in origin), portOf(in origin, secure));
  if (server == null) throw reasonOf(win.GetLastError());
  const rest = request.url.copyBytes(origin.byteLength, request.url.byteLength);
  const asked = win.WinHttpOpenRequest(server, request.method, rest == "" ? "/" : rest, null, null, null, secure ? SECURE | AS_WRITTEN : AS_WRITTEN);
  if (asked == null) throw reasonOf(win.GetLastError());
  // Cookies, redirects, which the page follows, and the user's own log-in.
  win.win_http_set(asked, TURNED_OFF, 7);
  for (const header of request.headers) {
    if (win.WinHttpAddRequestHeaders(asked, `${header.name}: ${header.value}`, 4294967295, ADD) == 0) throw reasonOf(win.GetLastError());
  }
  const trip = new Trip({ heard: heard, server: Option.none, request: Option.none, hasBody: request.method != "HEAD", held: false, reading: false, left: Option.none });
  win.win_trip_listen(asked, move (what, value) => told(trip, what, value));
  if (win.win_trip_send(asked, request.body) == 0) throw reasonOf(win.GetLastError());
  let own = trip;
  own.server = Option.some(server);
  own.request = Option.some(asked);
  return WebTask({
    hold: move (held: boolean): void => {
      let own = trip;
      own.held = held;
      if (!held) next(own);
    },
    stop: move (): void => close(trip),
  });
}

function openWeb(): void throws String {
  const session = win.WinHttpOpen(null, AUTOMATIC_PROXY, null, null, ASYNC);
  if (session == null) throw reasonOf(win.GetLastError());
  // An answer may have nothing to say for hours, so none ends for that.
  win.WinHttpSetTimeouts(session, 0, 60000, 0, 0);
  win.win_http_set(session, RESPONSE_TIMEOUT, 4294967295);
  win.win_http_set(session, DECOMPRESSION, 3);
  win.win_http_set(session, PROTOCOLS, 1);   // HTTP/2
  const made = new Web({ session: session, life: Option.none });
  let kept = made;
  kept.life = Option.some(root.initialize(move made));
}

function told(trip: Trip, what: u32, value: u32): void {
  let own = trip;
  const tell = own.heard;
  let status = 0;
  let headers = Array<PageHeader>();
  let piece = Array<u8>();
  let trouble: u32 = 0;
  match (in own.request) {
    some(request) => {
      if (what == SENT && win.WinHttpReceiveResponse(request, null) == 0) trouble = win.GetLastError();
      if (what == ANSWERED) {
        status = i32(win.win_http_status(request));
        headers = headersOf(String.from(win.win_http_headers(request)));
      }
      if (what == READY && win.win_trip_read(request, value) == 0) trouble = win.GetLastError();
      if (what == CAME && value > 0) {
        piece.appendRepeated(0, usize(value));
        win.win_trip_take(request, inout piece);
      }
    }
    none => return;
  }
  if (what == FAILED) trouble = value;
  if (trouble != 0) {
    close(own);
    tell(WebEvent.end(reasonOf(trouble)));
  } else if (what == ANSWERED) {
    if (own.hasBody) own.left = lengthIn(in headers);
    tell(WebEvent.head(WebHead({ status: status, headers: headers })));
    next(own);
  } else if (what == CAME) {
    own.reading = false;
    const left = own.left ?? 0;
    if (value == 0) {
      close(own);
      tell(WebEvent.end(left > 0 ? reasonOf(LOST) : ""));   // WinHTTP takes one that breaks off for whole
      return;
    }
    if (left > 0) own.left = Option.some(left - f64(value));
    tell(WebEvent.piece(Bytes.from(in piece)));
    next(own);
  }
}

// Reads the next of a body, unless the page is still to read what there is.
function next(trip: Trip): void {
  let own = trip;
  if (own.held || own.reading) return;
  let trouble: u32 = 0;
  match (in own.request) {
    some(request) => {
      if (win.win_trip_wait(request) == 0) trouble = win.GetLastError();
    }
    none => return;
  }
  own.reading = true;
  if (trouble == 0) return;
  const tell = own.heard;
  close(own);
  tell(WebEvent.end(reasonOf(trouble)));
}

// Ends it, if it goes on: closing a request is how WinHTTP stops one.
function close(trip: Trip): void {
  let own = trip;
  own.request = Option.none;
  own.server = Option.none;
}

// "HTTP/1.1 200 OK" and then a header on each line.
function headersOf(all: String): Array<PageHeader> {
  let headers = Array<PageHeader>();
  const lines = all.split("\r\n");
  for (const line of lines) {
    const colon = line.byteIndexOf(":");
    match (colon) {
      some(at) => headers.push(PageHeader({ name: line.copyBytes(0, at), value: trimmed(line.copyBytes(at + 1, line.byteLength)) }));
      none => {}
    }
  }
  return headers;
}

// How long a body is to be. One that comes packed is counted unpacked, so its
// length says nothing.
function lengthIn(in headers: Array<PageHeader>): Option<f64> {
  let length = 0.0;
  for (const header of headers) {
    if (sameName(in header.name, "Content-Encoding")) return Option.none;
    if (sameName(in header.name, "Content-Length")) length = numberIn(in header.value);
  }
  return length > 0 ? Option.some(length) : Option.none;
}

function numberIn(in text: String): f64 {
  let number = 0.0;
  let index: usize = 0;
  while (index < text.byteLength && text.byteAt(index) >= 48 && text.byteAt(index) <= 57) {
    number = number * 10 + f64(text.byteAt(index)) - 48;
    index = index + 1;
  }
  return number;
}

function trimmed(text: String): String {
  let start: usize = 0;
  while (start < text.byteLength && text.byteAt(start) == 32) { start = start + 1; }
  return text.copyBytes(start, text.byteLength);
}

function portOf(in origin: String, secure: boolean): u16 {
  const from = hostOf(in origin).byteLength + (secure ? 9 : 8);   // after "https://host:"
  if (from >= origin.byteLength) return secure ? 443 : 80;
  const port = origin.copyBytes(from, origin.byteLength);
  return u16(numberIn(in port));
}

function reasonOf(error: u32): String {
  if (error == 12002) return "the server took too long";
  if (error == 12007) return "the server wasn't found";
  if (error == 12029) return "there's no connection to the server";
  if (error == LOST) return "the connection was lost";
  if (error == 12152) return "the server's answer isn't a web answer";
  if (error == 12175) return "the server's certificate isn't valid";
  return `Windows' error ${error}`;
}
