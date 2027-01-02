// What a page asks of the app, as a WebView's onRequest hears it, and what the
// app answers.
import { TaskScope } from "std/async";
import { thread } from "std/thread";
import { appOrigin } from "./navigation.zs";
import { answered, began } from "./trace.zs";

export struct PageHeader {
  name: String;
  value: String;
}

export struct PageRequest {
  method: String;               // "GET", "POST"
  path: String;                 // "/covers/12.png", as the page wrote it: %20 stays
  query: String;                // what follows the "?", or ""
  headers: Array<PageHeader>;
  body: Array<u8>;

  // The header named `name`, however it's cased.
  function header(in name: String): Option<String> {
    for (const header of this.headers) {
      if (sameName(in header.name, in name)) return Option.some(copy header.value);
    }
    return Option.none;
  }
}

export struct PageResponse {
  status: i32 = 200;
  type: String = "text/plain; charset=utf-8";   // the Content-Type
  headers: Array<PageHeader> = Array<PageHeader>();
  body: Array<u8> = Array<u8>();
}

// The headers of an answer: its type, then its own. One with a line break in it
// would start another, so it's left out.
export function answerHeaders(in answer: PageResponse): Array<PageHeader> {
  let all = Array<PageHeader>();
  if (isLine(in answer.type)) all.push(PageHeader({ name: "Content-Type", value: copy answer.type }));
  for (const header of answer.headers) {
    if (header.name != "" && isLine(in header.name) && isLine(in header.value)) all.push(copy header);
  }
  return all;
}

function isLine(in text: String): boolean {
  let index: usize = 0;
  while (index < text.byteLength) {
    const byte = text.byteAt(index);
    if (byte == 10 || byte == 13 || byte == 0) return false;
    index = index + 1;
  }
  return true;
}

// A WebView's onRequest. What it hasn't answered stops when this goes.
@thread(main)
export class PageAnswers {
  private run: @thread(main) async (in request: PageRequest) => Option<PageResponse>;
  private settle: @thread(main) () => void;
  private tasks: TaskScope;

  constructor(run: @thread(main) async (in request: PageRequest) => Option<PageResponse>, settle: @thread(main) () => void) {
    this.run = run;
    this.settle = settle;
    this.tasks = new TaskScope();
  }

  // Asks the app, then gives `done` its answer: none for the app's own file.
  function ask(inout this, request: PageRequest, done: @thread(main) (answer: Option<PageResponse>) => void): void {
    const job = new Asked({ run: this.run, request: request, done: done, settle: this.settle });
    const control = this.tasks.schedule(thread.main, async move (): void => await answerLater(job));
  }
}

@thread(main)
class Asked {
  run: @thread(main) async (in request: PageRequest) => Option<PageResponse>;
  request: PageRequest;
  done: @thread(main) (answer: Option<PageResponse>) => void;
  settle: @thread(main) () => void;
}

@thread(main)
async function answerLater(job: Asked): void {
  const run = job.run;
  const request = copy job.request;
  const from = began();
  const answer = await run(in request);
  if (from != 0) answered(`request for ${request.path}`, from);
  const done = job.done;
  done(answer);
  job.settle();
}

// The request for `address`, the app's own; its parts as the platform has them.
export function requestFor(in address: String, method: String, given: Array<PageHeader>, body: Array<u8>): PageRequest {
  const mark = copy wholeMark;
  let headers = Array<PageHeader>();
  let marked = false;
  let named = false;
  for (const header of given) {
    if (sameName(in header.name, in mark)) marked = true;
    else headers.push(copy header);
    if (sameName(in header.name, "Origin")) named = true;
  }
  // Another site can't send a header of its own without asking first, and the app
  // refuses that. WebKitGTK says nothing itself for an XMLHttpRequest.
  if (marked && !named) headers.push(PageHeader({ name: "Origin", value: copy appOrigin }));
  let end = appOrigin.byteLength;
  while (end < address.byteLength && address.byteAt(end) != 63 && address.byteAt(end) != 35) {   // ? #
    end = end + 1;
  }
  let last = end;
  while (last < address.byteLength && address.byteAt(last) != 35) {
    last = last + 1;
  }
  const query = last > end ? address.copyBytes(end + 1, last) : "";
  return PageRequest({ method: method, path: address.copyBytes(appOrigin.byteLength, end), query: query, headers: headers, body: body });
}

// WebKit gives the app no body for one with a Blob or a file in it, as an upload
// has: on a Mac it's empty, and WebKitGTK 2.52 crashes the app that asks for it.
// So the page sends the bytes, to its app and to a dev server, and a header says
// that it did. It runs in each frame; a worker has none of it. shortcut:
// XMLHttpRequest sends a Blob without its type; add it when an app needs it. See
// https://bugs.webkit.org/show_bug.cgi?id=205685
export const wholeMark: String = "Zapp-Whole";
export const wholeBodies: String = "if(origin.startsWith('zapp:')){const ask=globalThis.fetch,X=XMLHttpRequest.prototype,open=X.open,send=X.send,app=Symbol(),mine=(to)=>{try{return new URL(to,document.baseURI).protocol==='zapp:'}catch{return false}};globalThis.fetch=async(what,how)=>{const q=new Request(what,how);if(q.method==='GET'||q.method==='HEAD'||!q.url.startsWith('zapp:'))return ask(q);const headers=new Headers(q.headers);headers.set('Zapp-Whole','1');return ask(q,{headers,body:await q.arrayBuffer()})};X.open=function(how,to,...more){this[app]=mine(to);return open.call(this,how,to,...more)};X.send=function(body){if(!this[app])return send.call(this,body);this.setRequestHeader('Zapp-Whole','1');const form=body instanceof FormData;if(!form&&!(body instanceof Blob))return send.call(this,body);const all=new Response(body);all.arrayBuffer().then((bytes)=>{if(form)this.setRequestHeader('Content-Type',all.headers.get('Content-Type'));send.call(this,bytes)})}};";

// Whether the app may answer it: any site in a frame can ask for the app's
// addresses too. A request that says where it's from has to be from the app's
// own pages. WebKit says nothing for an <img> or a <script>, so those pass, as
// they do on the web; one that could change something has to say.
export function asksForApp(in request: PageRequest): boolean {
  const origin = said(in request, "Origin");
  const page = said(in request, "Referer");
  if (origin != "" && origin != appOrigin) return false;
  if (page != "" && !ofApp(in page)) return false;
  return origin != "" || page != "" || request.method == "GET" || request.method == "HEAD";
}

function said(in request: PageRequest, in name: String): String {
  match (request.header(in name)) {
    some(value) => return value;
    none => return "";
  }
}

// A worker's page is "blob:zapp://app/…".
function ofApp(in page: String): boolean {
  const start: usize = page.startsWith("blob:") ? 5 : 0;
  const rest = page.copyBytes(start, page.byteLength);
  return rest == appOrigin || rest.startsWith(`${appOrigin}/`);
}

internal function sameName(in left: String, in right: String): boolean {
  if (left.byteLength != right.byteLength) return false;
  let index: usize = 0;
  while (index < left.byteLength) {
    const a = left.byteAt(index);
    const b = right.byteAt(index);
    const letter = (a | 32) >= 97 && (a | 32) <= 122;
    if (a != b && !(letter && (a | 32) == (b | 32))) return false;
    index = index + 1;
  }
  return true;
}
