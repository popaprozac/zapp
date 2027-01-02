// A page's web requests, made by the app: the Z half of @zapp/client/web. What
// a site allows other sites (CORS) doesn't hold for them, so the app's own list
// does, and what a page says is checked here. Bodies go both ways in pieces,
// since a message has a limit and a page shouldn't wait for the whole.

import { TaskScope } from "std/async";
import json from "std/json";
import { thread } from "std/thread";
import { BridgeCommand, Bytes, Caller, PageDocument, Reply, Wire, bridgeFailure, respond } from "./bridge.zs";
import console from "./console.zs";
import { bridgeOrigin, originOf } from "./navigation.zs";
import { WebEvent, WebRequest, WebTask } from "./platform.zs";
import { PageHeader, sameName } from "./requests.zs";

// How much of an answer may wait for a page that reads slower than it comes,
// as base64 text: 1 MiB of bytes. Then the server waits too.
const ROOM: usize = 1398104;

// One thing a page asks about a request of its own: "open" makes it, "send" has
// the next piece of its body, "read" waits for the next of the answer's, and
// "stop" gives up on it.
internal struct WebStep {
  step: String;
  id: i32;                                            // the page's number for the request
  method: String = "GET";
  url: String = "";
  headers: Array<PageHeader> = Array<PageHeader>();
  size: f64 = 0;                                      // of its body, in bytes, sent after this
  bytes: Bytes = Bytes();
}

// To "open" the status and headers, to "read" the pieces there are.
internal struct WebAnswer {
  status: i32 = 0;
  headers: Array<PageHeader> = Array<PageHeader>();
  pieces: Array<Bytes> = Array<Bytes>();
  last: boolean = false;
}

internal struct WebError {
  message: String;
}

type Start = @thread(main) (in request: WebRequest, heard: @thread(main) (event: WebEvent) => void) => WebTask throws String;

// A request that a page has open.
@thread(main)
class Transfer {
  document: PageDocument;
  id: i32;
  method: String;
  url: String;
  headers: Array<PageHeader>;
  body: Array<u8>;           // what has come of it
  left: usize;               // and is still to come from the page
  task: Option<WebTask>;
  opening: Option<Reply>;    // waits for the status and headers
  reading: Option<Reply>;    // waits for a piece
  pieces: Array<Bytes>;
  waiting: usize;            // how much is in those
  held: boolean;             // the server waits for the page to read
  over: Option<String>;      // why it ended, "" for a whole answer
}

// Those of every page with the same grant.
@thread(main)
class Transfers {
  origins: Array<String>;
  start: Start;
  all: Array<Transfer>;

  function take(inout this, in step: WebStep, reply: Reply): void {
    const document = reply.document();
    if (step.step == "open") {
      this.open(in step, document, reply);
      return;
    }
    match (this.find(document, step.id)) {
      some(transfer) => {
        if (step.step == "send") this.send(transfer, in step.bytes, reply);
        else if (step.step == "read") this.read(transfer, reply);
        else {
          this.end(transfer);
          reply.send(respond<WebAnswer, WebError>(Result.success(WebAnswer())));
        }
      }
      none => fail(reply, "the request is over");
    }
  }

  private function find(document: PageDocument, id: i32): Option<Transfer> {
    for (const transfer of this.all) {
      if (transfer.document == document && transfer.id == id) return Option.some(transfer);
    }
    return Option.none;
  }

  private function open(inout this, in step: WebStep, document: PageDocument, reply: Reply): void {
    const origin = askedOrigin(in step.url);
    if (origin == "") {
      fail(reply, `a page may ask only for https addresses, and http ones on this computer, not ${step.url}`);
      return;
    }
    if (!this.allows(in origin)) {
      fail(reply, `${origin} isn't in this page's webFetch list`);
      return;
    }
    if (!isToken(in step.method) || step.method == "CONNECT" || step.method == "TRACE") {
      fail(reply, `a page may not ask with ${step.method}`);
      return;
    }
    let headers = Array<PageHeader>();
    for (const header of step.headers) {
      if (!isToken(in header.name) || !isValue(in header.value)) {
        fail(reply, `a header named ${header.name} can't be sent`);
        return;
      }
      if (!isConnection(in header.name)) headers.push(copy header);
    }
    if (!(step.size >= 0 && step.size < 4294967296)) {
      fail(reply, "a body is under 4 GB");
      return;
    }
    const transfer = new Transfer({
      document: document,
      id: step.id,
      method: copy step.method,
      url: copy step.url,
      headers: headers,
      body: Array<u8>(),
      left: usize(step.size),
      task: Option.none,
      opening: Option.some(reply),
      reading: Option.none,
      pieces: Array<Bytes>(),
      waiting: 0,
      held: false,
      over: Option.none,
    });
    if (this.all.length == 0 || !this.has(document)) this.follow(document);
    this.all.push(transfer);
    if (transfer.left == 0) this.begin(transfer);
  }

  private function allows(in origin: String): boolean {
    for (const allowed of this.origins) {
      if (allowed == origin || (allowed == "https://*" && origin.startsWith("https://"))) return true;
    }
    return false;
  }

  private function has(document: PageDocument): boolean {
    for (const transfer of this.all) {
      if (transfer.document == document) return true;
    }
    return false;
  }

  // Ends a page's requests with it.
  private function follow(document: PageDocument): void {
    const own = weak this;
    const leave: @thread(main) () => void = move (): void => {
      match (attempt own.upgrade()) {
        success(transfers) => {
          let live = transfers;
          live.leave(document);
        }
        failure(_) => {}
      }
    };
    let page = document;
    page.whenGone(leave);
  }

  internal function leave(inout this, document: PageDocument): void {
    const all = copy this.all;
    for (const transfer of all) {
      if (transfer.document == document) this.end(transfer);
    }
  }

  // shortcut: a body is held until all of it has come, so one as large as the
  // computer's memory fails; give the three clients a stream when one needs that.
  private function send(inout this, transfer: Transfer, in bytes: Bytes, reply: Reply): void {
    let own = transfer;
    const piece = bytes.toArray();
    if (piece.length > own.left) {
      fail(reply, "that's more than the request said it would send");
      return;
    }
    own.body.append(piece.slice(0, piece.length));
    own.left = own.left - piece.length;
    reply.send(respond<WebAnswer, WebError>(Result.success(WebAnswer())));
    if (own.left == 0) this.begin(own);
  }

  private function begin(inout this, transfer: Transfer): void {
    let own = transfer;
    const start = this.start;
    const transfers = weak this;
    const request = WebRequest({ method: copy own.method, url: copy own.url, headers: copy own.headers, body: copy own.body });
    own.body = Array<u8>();
    const made = attempt start(in request, move (event: WebEvent): void => {
      match (attempt transfers.upgrade()) {
        success(found) => {
          let live = found;
          live.heard(transfer, event);
        }
        failure(_) => {}
      }
    });
    match (made) {
      success(task) => own.task = Option.some(task);
      failure(why) => {
        this.drop(own);
        match (own.opening) {
          some(reply) => fail(reply, why);
          none => {}
        }
      }
    }
  }

  internal function heard(inout this, transfer: Transfer, event: WebEvent): void {
    let own = transfer;
    match (event) {
      head(head) => {
        const opening = copy own.opening;
        own.opening = Option.none;
        match (opening) {
          some(reply) => {
            reply.send(respond<WebAnswer, WebError>(Result.success(WebAnswer({ status: head.status, headers: copy head.headers }))));
          }
          none => {}
        }
      }
      piece(bytes) => {
        own.waiting = own.waiting + bytes.zappBytes.byteLength;
        own.pieces.push(bytes);
        if (own.waiting >= ROOM && !own.held) this.hold(own, true);
        this.give(own);
      }
      end(why) => {
        own.over = Option.some(copy why);
        const opening = copy own.opening;
        own.opening = Option.none;
        match (opening) {
          some(reply) => {
            this.drop(own);
            fail(reply, why == "" ? "the server didn't answer" : why);
          }
          none => this.give(own);
        }
      }
    }
  }

  private function read(inout this, transfer: Transfer, reply: Reply): void {
    let own = transfer;
    own.reading = Option.some(reply);
    this.give(own);
  }

  // Answers a page that waits for the next of it, with all there is.
  private function give(inout this, transfer: Transfer): void {
    let own = transfer;
    const reading = copy own.reading;
    match (reading) {
      some(reply) => {
        const why = copy own.over;
        if (own.pieces.length == 0) {
          match (why) {
            some(trouble) => {
              own.reading = Option.none;
              this.drop(own);
              if (trouble == "") reply.send(respond<WebAnswer, WebError>(Result.success(WebAnswer({ last: true }))));
              else fail(reply, trouble);
            }
            none => {}
          }
          return;
        }
        const whole = match (why) { some(trouble) => trouble == ""; none => false; };
        const pieces = copy own.pieces;
        own.reading = Option.none;
        own.pieces = Array<Bytes>();
        own.waiting = 0;
        if (whole) this.drop(own);
        reply.send(respond<WebAnswer, WebError>(Result.success(WebAnswer({ pieces: pieces, last: whole }))));
        if (own.held) this.hold(own, false);
      }
      none => {}
    }
  }

  private function hold(transfer: Transfer, held: boolean): void {
    let own = transfer;
    own.held = held;
    const running = copy own.task;
    match (running) {
      some(task) => {
        const hold = task.hold;
        hold(held);
      }
      none => {}
    }
  }

  private function end(inout this, transfer: Transfer): void {
    this.drop(transfer);
    const running = copy transfer.task;
    match (running) {
      some(task) => {
        const stop = task.stop;
        stop();
      }
      none => {}
    }
  }

  private function drop(inout this, transfer: Transfer): void {
    let left = Array<Transfer>();
    for (const each of this.all) {
      if (each != transfer) left.push(each);
    }
    this.all = left;
  }
}

@thread(main)
function fail(reply: Reply, why: String): void {
  reply.send(respond<WebAnswer, WebError>(Result.failure(WebError({ message: why }))));
}

// The grant, with what makes the requests: zapp/grants' webFetch has the
// platform's, and tests have their own.
@thread(main)
internal function webCommand(in origins: Array<String>, start: Start): BridgeCommand {
  let allowed = Array<String>();
  for (const origin of origins) {
    const given = origin.endsWith("/") ? origin.copyBytes(0, origin.byteLength - 1) : copy origin;
    if (given == "https://*") allowed.push(given);
    else if (askedOrigin(in given) != "" && !given.copyBytes(8, given.byteLength).contains("/")) allowed.push(askedOrigin(in given));
    else console.error(`webFetch: "${origin}" isn't an https origin, as https://api.example.com is, or an http one on this computer. It's left out.`);
  }
  const transfers = new Transfers({ origins: allowed, start: start, all: Array<Transfer>() });
  return new BridgeCommand({
    name: "zapp.web.fetch",
    call: move (in caller: Caller, in text: String, tasks: TaskScope, reply: Reply) => {
      match (attempt json.decode<Wire<WebStep>>(in text)) {
        success(input) => {
          let live = transfers;
          live.take(in input.value, reply);
        }
        failure(error) => reply.send(bridgeFailure("bad-input", copy error.message));
      }
      return Option.none;
    },
  });
}

// The origin of an address a page asks for; "" for one it may not: only https,
// and http on this computer. A page can send any text, so one that two readers
// of addresses could take for two places is refused. A browser writes none.
internal function askedOrigin(in url: String): String {
  if (!url.startsWith("https://") && !url.startsWith("http://")) return "";
  let index: usize = 0;
  while (index < url.byteLength) {
    const byte = url.byteAt(index);
    if (byte <= 32 || byte >= 127 || byte == 92) return "";   // "\"
    index = index + 1;
  }
  const origin = originOf(in url);
  if (origin == "" || !url.startsWith(origin)) return "";   // capitals, or a name before the host
  return bridgeOrigin(in origin);
}

// RFC 9110's token: a method or a header's name.
function isToken(in text: String): boolean {
  let index: usize = 0;
  while (index < text.byteLength) {
    const byte = text.byteAt(index);
    const letter = ((byte | 32) >= 97 && (byte | 32) <= 122) || (byte >= 48 && byte <= 57);
    if (!letter && !"!#$%&'*+-.^_`|~".contains(text.copyBytes(index, index + 1))) return false;
    index = index + 1;
  }
  return text.byteLength > 0;
}

// Without a line break, which would start another header.
function isValue(in text: String): boolean {
  let index: usize = 0;
  while (index < text.byteLength) {
    const byte = text.byteAt(index);
    if (byte == 10 || byte == 13 || byte == 0) return false;
    index = index + 1;
  }
  return true;
}

// The system's own to say: where the request goes and how long it is.
function isConnection(in name: String): boolean {
  const all = Array<String>("host", "connection", "content-length", "transfer-encoding", "keep-alive", "upgrade", "te", "trailer", "expect");
  for (const one of all) {
    if (sameName(in one, in name)) return true;
  }
  return false;
}
